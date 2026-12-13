local win = require('internal.util.window')
local command = require('internal.code_running.code_running_commands').get_commands()
local api = vim.api

local active_jobs = {}

---Find the directory containing `marker` by searching upward from `start_dir`.
---@param marker string
---@param start_dir string
---@return string?
local function find_root(marker, start_dir)
  if start_dir == '' then
    return nil
  end
  local found = vim.fs.find(marker, { path = start_dir, upward = true, type = 'file' })[1]
  return found and vim.fs.dirname(found) or nil
end

---Expand placeholders and resolve project-level build commands & working directory.
---@param args string
---@param ctx table {filename: string, runfile: string, dir: string, workspace: string, browser: string}
---@return table? opt {command: string, modus?: string, cwd: string}
local function get_commands(args, ctx)
  local opt = vim.deepcopy(command[args])

  if not opt then
    return nil
  end

  local cmd = type(opt.command) == 'table' and table.concat(opt.command, ' && ') or opt.command
  opt.cwd = ctx.dir

  -- zig: prefer the build system when the project has one
  if args == 'zig' or args == 'zig_build' then
    local root = find_root('build.zig', ctx.dir)
    if root then
      opt.cwd = root
      if args == 'zig' then
        cmd = 'zig build run'
      end
    end
  end

  -- rust: Cargo projects go through cargo, single files fall back to rustc
  if args == 'rust' or args == 'rust_build' then
    local root = find_root('Cargo.toml', ctx.dir)
    if root then
      opt.cwd = root
      cmd = args == 'rust' and 'cargo run' or 'cargo build --release'
    end
  end

  -- cpp: prefer the build system when the project has one
  if args == 'cpp' or args == 'cpp_build' then
    local cmake_root = find_root('CMakeLists.txt', ctx.dir)
    if cmake_root then
      opt.cwd = cmake_root
      cmd = 'cmake -B build -DCMAKE_BUILD_TYPE=Debug && cmake --build build'
      opt.modus = 'center'
    else
      local make_root = find_root('Makefile', ctx.dir)
      if make_root then
        opt.cwd = make_root
        cmd = args == 'cpp' and 'make test' or 'make'
        opt.modus = 'center'
      end
    end
  end

  if args == 'make' then
    opt.cwd = find_root('Makefile', ctx.dir) or (ctx.workspace ~= '' and ctx.workspace or ctx.dir)
  end

  -- function replacements keep '%' and other magic chars from paths intact
  opt.command = cmd
    :gsub('%$filename', function()
      return ctx.filename
    end)
    :gsub('%$runfile', function()
      return ctx.runfile
    end)
    :gsub('%$workspace', function()
      return ctx.workspace ~= '' and ctx.workspace or ctx.dir
    end)
    :gsub('%$browser', function()
      return ctx.browser
    end)

  return opt
end

---Get the float terminal geometry.
---@param center boolean
---@return table
local function get_float_opt(center)
  return {
    width = center and 0.7 or 0.25,
    height = center and 0.5 or 0.9,
    relative = 'editor',
    row = center and 'c' or 't',
    col = center and 'c' or 'r',
  }
end

---Create a floating terminal window to run `cmd` in `cwd`.
---@param cmd string
---@param center boolean
---@param cwd string
local function running_window(cmd, center, cwd)
  local float_opt = get_float_opt(center)

  local bufnr, winid =
    win:new_float(float_opt, true, true):bufopt('bufhidden', 'hide'):wininfo()

  local function close_runner()
    if api.nvim_win_is_valid(winid) then
      pcall(api.nvim_win_close, winid, true)
    end
    if api.nvim_buf_is_valid(bufnr) then
      pcall(api.nvim_buf_delete, bufnr, { force = true })
    end
  end

  api.nvim_create_autocmd('WinClosed', {
    pattern = tostring(winid),
    once = true,
    callback = function()
      vim.schedule(function()
        if api.nvim_buf_is_valid(bufnr) then
          pcall(api.nvim_buf_delete, bufnr, { force = true })
        end
      end)
    end,
  })

  api.nvim_create_autocmd('TermClose', {
    buffer = bufnr,
    once = true,
    callback = function()
      vim.schedule(function()
        if api.nvim_win_is_valid(winid) and api.nvim_get_current_win() == winid then
          vim.cmd('stopinsert')
        end
      end)
      if api.nvim_buf_is_valid(bufnr) then
        vim.keymap.set('n', 'q', close_runner, {
          buffer = bufnr,
          silent = true,
          noremap = true,
        })
      end
    end,
  })

  local chan_id = vim.fn.jobstart(cmd, {
    term = true,
    cwd = cwd,
  })

  if chan_id <= 0 then
    close_runner()
    vim.notify('Code Runner: failed to start terminal command: ' .. cmd, vim.log.levels.ERROR)
    return
  end

  local ok, pid = pcall(vim.fn.jobpid, chan_id)
  if ok and api.nvim_win_is_valid(winid) then
    api.nvim_win_set_config(winid, {
      title = string.format(' Code Runner: %d ', pid),
    })
  end
end

---Run a background job without opening a terminal window, reporting errors and avoiding duplicates.
---@param cmd string
---@param cwd string
local function running_job(cmd, cwd)
  local key = cwd .. '\0' .. cmd
  local existing = active_jobs[key]
  if existing and vim.fn.jobwait({ existing }, 0)[1] == -1 then
    vim.notify('Code Runner: job already running: ' .. cmd, vim.log.levels.WARN)
    return
  end

  local stderr_lines = {}
  local job_id = vim.fn.jobstart(cmd, {
    cwd = cwd,
    stderr_buffered = true,
    on_stderr = function(_, data)
      if not data then
        return
      end
      for _, line in ipairs(data) do
        if line ~= '' then
          stderr_lines[#stderr_lines + 1] = line
        end
      end
    end,
    on_exit = function(_, code)
      active_jobs[key] = nil
      vim.schedule(function()
        if code ~= 0 then
          local detail = #stderr_lines > 0 and ('\n' .. table.concat(stderr_lines, '\n')) or ''
          vim.notify(
            string.format('Code Runner failed (%d): %s%s', code, cmd, detail),
            vim.log.levels.ERROR
          )
        else
          vim.notify('Code Runner finished: ' .. cmd, vim.log.levels.INFO)
        end
      end)
    end,
  })

  if job_id <= 0 then
    vim.notify('Code Runner: failed to start job: ' .. cmd, vim.log.levels.ERROR)
    return
  end

  active_jobs[key] = job_id
end

---Split a trimmed string by its last whitespace to detect a trailing `center` flag.
---@param str string
---@return string
---@return boolean
local function split_by_last_space(str)
  str = vim.trim(str or '')
  local last_space = str:match('.*()%s')

  if not last_space then
    if str == 'center' then
      return '', true
    else
      return str, false
    end
  end

  local first_part = vim.trim(str:sub(1, last_space - 1))
  local second_part = str:sub(last_space + 1) == 'center'

  return first_part, second_part
end

---Quick code runner entrypoint.
---@param args string
local function running(args)
  if api.nvim_buf_get_name(0) ~= '' and vim.bo.buftype == '' then
    vim.cmd('silent! w')
  end

  local center = false
  args, center = split_by_last_space(args)
  args = #args == 0 and vim.bo.filetype or args

  -- resolve everything against the source buffer before the prompt/float shows up
  local name = api.nvim_buf_get_name(0)
  local has_file = name ~= ''
  local ctx = {
    filename = has_file and vim.fn.fnamemodify(name, ':t') or '',
    runfile = has_file and vim.fn.fnamemodify(name, ':t:r') or '',
    dir = has_file and vim.fn.fnamemodify(name, ':p:h') or vim.fn.getcwd(),
    workspace = vim.lsp.buf.list_workspace_folders()[1] or '',
    browser = vim.g.browser or 'firefox',
  }

  local opt = get_commands(args, ctx)
  local modus = opt and opt.modus or nil
  local cwd = opt and opt.cwd or ctx.dir
  center = center or modus == 'center'

  -- pre-filled prompt so the command can be edited in place: <CR> runs, <Esc> cancels
  vim.ui.input({
    prompt = ' Code Runner: ',
    default = opt and opt.command or '',
  }, function(input)
    if input == nil then
      return
    end

    input = vim.trim(input)
    if input == '' then
      return
    end

    if modus == 'job' then
      running_job(input, cwd)
    elseif modus == 'cmd' then
      local ok, err = pcall(vim.cmd, input)
      if not ok then
        vim.notify('Code Runner cmd failed: ' .. tostring(err), vim.log.levels.ERROR)
      end
    else
      running_window(input, center, cwd)
    end
  end)
end

return { running = running }
