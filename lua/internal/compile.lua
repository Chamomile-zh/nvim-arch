local api = vim.api

local DEFAULT_COMPILE_CMD = 'g++ -std=c++23 -Wall -Wextra -g %s -o /tmp/a.out && /tmp/a.out'

local ansi_ns = api.nvim_create_namespace('compile_ansi_colors')
local qf_augroup = api.nvim_create_augroup('CompileQf', { clear = true })

local last_cmd = nil ---@type string?
local last_silent = false
local qf_id = nil ---@type integer?
local chan_id = nil ---@type integer?
local run_seq = 0

--- Strip OSC, CSI (ANSI), and other ESC sequences from a string.
---@param s string
---@return string
local function strip_ansi(s)
  -- OSC sequences: ESC ] ... (BEL | ST)
  s = s:gsub('\27%].-\7', '')
  s = s:gsub('\27%].-\27\\', '')
  -- CSI sequences: ESC [ <params> <intermediates> <final>
  s = s:gsub('\27%[[%d;:?]*[ -/]*[@-~]', '')
  -- Remaining 2-byte ESC sequences
  s = s:gsub('\27[@-Z\\-_]', '')
  return s
end

--- Strip carriage-returns injected by the PTY line-discipline.
---@param s string
---@return string
local function strip_cr(s)
  return (s:gsub('\r', ''))
end

--- Apply backspace erasure (e.g. `a\b` -> ``).
---@param s string
---@return string
local function strip_bs(s)
  local prev
  repeat
    prev = s
    s = s:gsub('[^\8]\8', '')
  until s == prev
  return (s:gsub('\8', ''))
end

--- Strip control characters, backspaces, CR, and ANSI sequences for plain matching.
---@param s string
---@return string
local function clean(s)
  s = strip_cr(s)
  s = strip_bs(s)
  s = strip_ansi(s)
  s = s:gsub('[%z\1-\8\11-\31\127]', '')
  return s
end

--- Match a compiler diagnostic header line.
--- Supports:
---   - `file:line:col: type: msg` (Unix & Windows drive-letter paths)
---   - `file:line: type: msg` (no column)
---   - Rust/Cargo pointer: `--> file:line:col`
---   - Python traceback: `File "path", line N`
---@param line string
---@return string? filename
---@return integer? lnum
---@return integer? col
---@return string? type_str
---@return string? msg
local function match_diag(line)
  -- file:line:col: type: msg (Windows drive path first)
  local f, l, c, t, m = line:match('^(%a:[/\\][^:]+):(%d+):(%d+):%s*(%w+):%s*(.*)$')
  if not f then
    f, l, c, t, m = line:match('^([^:%s][^:]*):(%d+):(%d+):%s*(%w+):%s*(.*)$')
  end
  if f then
    return f, tonumber(l), tonumber(c), t, m
  end

  -- file:line: type: msg (no column)
  f, l, t, m = line:match('^(%a:[/\\][^:]+):(%d+):%s*(%w+):%s*(.*)$')
  if not f then
    f, l, t, m = line:match('^([^:%s][^:]*):(%d+):%s*(%w+):%s*(.*)$')
  end
  if f then
    return f, tonumber(l), 1, t, m
  end

  -- Rust / Cargo: ` --> src/main.rs:10:5`
  f, l, c = line:match('^%s*%-%->%s+(%a:[/\\][^:]+):(%d+):(%d+)%s*$')
  if not f then
    f, l, c = line:match('^%s*%-%->%s+([^:]+):(%d+):(%d+)%s*$')
  end
  if f then
    return f, tonumber(l), tonumber(c), 'error', ''
  end

  -- Python traceback: `  File "/path/foo.py", line 12, in <module>`
  local py_f, py_l, py_rest = line:match('^%s*File "([^"]+)", line (%d+)(.*)$')
  if py_f then
    return py_f, tonumber(py_l), 1, 'error', vim.trim((py_rest:gsub('^,%s*', '')))
  end

  return nil
end

--- Check whether a stripped line is a compiler diagnostic snippet/caret context line.
---@param line string
---@return boolean is_ctx
---@return boolean ends_block
local function is_diag_context(line)
  if
    line:match('^%s*%d+%s*|')
    or line:match('^%s*|')
    or line:match('^%s*%^')
    or line:match('^%s*~+')
  then
    return true, false
  end
  if line:match('^%d+%s+warnings?.*generated%.?$') or line:match('^%d+%s+errors?.*generated%.?$') then
    return true, true
  end
  return false, false
end

--- Resolve a possibly relative diagnostic path against `cwd`.
---@param filename string
---@param cwd string
---@return string
local function resolve_diag_path(filename, cwd)
  if filename:match('^/') or filename:match('^%a:[/\\]') then
    return filename
  end
  local joined = vim.fs.joinpath(cwd, filename)
  if vim.uv.fs_stat(joined) then
    return joined
  end
  return filename
end

--- Parse a single raw output line sequentially, preserving order and diagnostic context.
---@param raw string
---@param state table { diag_ctx: table?, cwd: string }
---@return table item
local function parse_line(raw, state)
  if raw == '' then
    state.diag_ctx = nil
    return { text = ' ', user_data = 'compile_info' }
  end

  local stripped = clean(raw)
  local filename, lnum, col, type_str, msg = match_diag(stripped)
  if filename and lnum and col then
    local resolved = resolve_diag_path(filename, state.cwd)
    local item = {
      filename = resolved,
      lnum = lnum,
      col = col,
      type = type_str:sub(1, 1):upper(),
      text = msg ~= '' and (type_str:lower() .. ': ' .. msg) or type_str:lower(),
    }
    state.diag_ctx = {
      filename = resolved,
      lnum = lnum,
      col = col,
    }
    return item
  end

  if state.diag_ctx then
    local is_ctx, ends_block = is_diag_context(stripped)
    if is_ctx then
      local ctx = state.diag_ctx
      if ends_block then
        state.diag_ctx = nil
      end
      return {
        filename = ctx.filename,
        lnum = ctx.lnum,
        col = ctx.col,
        text = raw,
        user_data = 'compile_info',
      }
    end
    state.diag_ctx = nil
  end

  return { text = raw, user_data = 'compile_info' }
end

local ansi_hl_cache = {}

--- Define theme-aware Quickfix highlight groups in the global namespace.
local function setup_qf_highlights()
  ansi_hl_cache = {}
  local links = {
    CompileQfFileName = 'qfFileName',
    CompileQfLineCol = 'qfLineNr',
    CompileQfError = 'DiagnosticError',
    CompileQfWarning = 'DiagnosticWarn',
    CompileQfNote = 'DiagnosticHint',
    CompileQfFinish = 'DiagnosticOk',
    CompileQfExit = 'ErrorMsg',
    CompileQfCode = 'ErrorMsg',
    CompileQfDuration = 'Number',
    CompileQfTime = 'Comment',
    CompileQfCaret = 'DiagnosticWarn',
    CompileQfTilde = 'DiagnosticWarn',
  }
  for group, target in pairs(links) do
    api.nvim_set_hl(0, group, { link = target })
  end
end

setup_qf_highlights()
api.nvim_create_autocmd('ColorScheme', {
  group = qf_augroup,
  callback = setup_qf_highlights,
})

local function apply_qf_syntax()
  vim.cmd([[
    syntax clear
    syntax match CompileQfFileName /^[^ ]*\ze:\d\+:\d\+/
    syntax match CompileQfLineCol  /^[^ ]*:\zs\d\+:\d\+/
    syntax match CompileQfError    /\<error:/
    syntax match CompileQfWarning  /\<warning:/
    syntax match CompileQfNote     /\<note:/
    syntax match CompileQfFinish   /\<finished\>/
    syntax match CompileQfExit     /\<exited abnormally\>/
    syntax match CompileQfCode     /\vcode\s+\zs\d+/
    syntax match CompileQfDuration /duration\s\+\zs[0-9.]\+s/
    syntax match CompileQfTime     /\d\d:\d\d:\d\d/
    syntax match CompileQfCaret    /\s\+\^\~*/
    syntax match CompileQfTilde    /\~\+/
  ]])
end

-- Fallback 16-color ANSI palette; prefers colorscheme's `vim.g.terminal_color_*` when defined.
local default_ansi_hex = {
  [0] = '#073642',
  [1] = '#dc322f',
  [2] = '#859900',
  [3] = '#b58900',
  [4] = '#268bd2',
  [5] = '#d33682',
  [6] = '#2aa198',
  [7] = '#eee8d5',
  [8] = '#586e75',
  [9] = '#cb4b16',
  [10] = '#586e75',
  [11] = '#657b83',
  [12] = '#839496',
  [13] = '#6c71c4',
  [14] = '#93a1a1',
  [15] = '#fdf6e3',
}

---@param idx integer 0..255
---@return string hex
local function xterm256_to_hex(idx)
  if idx < 16 then
    return vim.g['terminal_color_' .. idx] or default_ansi_hex[idx] or '#ffffff'
  elseif idx < 232 then
    local n = idx - 16
    local b = n % 6
    local g = math.floor(n / 6) % 6
    local r = math.floor(n / 36)
    local levels = { [0] = 0, 95, 135, 175, 215, 255 }
    return string.format('#%02x%02x%02x', levels[r], levels[g], levels[b])
  else
    local v = 8 + (idx - 232) * 10
    return string.format('#%02x%02x%02x', v, v, v)
  end
end

--- Resolve or create a global highlight group for an ANSI style state.
---@param style table { fg?: string, ctermfg?: integer, bold?: boolean, italic?: boolean, underline?: boolean }
---@return string?
local function get_ansi_hl(style)
  if not style.fg and not style.bold and not style.italic and not style.underline then
    return nil
  end
  local key = string.format(
    'CompileAnsi_%s_%s_%s_%s',
    (style.fg or 'none'):gsub('#', ''),
    style.bold and 'b' or '',
    style.italic and 'i' or '',
    style.underline and 'u' or ''
  )
  if not ansi_hl_cache[key] then
    api.nvim_set_hl(0, key, {
      fg = style.fg,
      ctermfg = style.ctermfg,
      bold = style.bold or nil,
      italic = style.italic or nil,
      underline = style.underline or nil,
    })
    ansi_hl_cache[key] = true
  end
  return key
end

--- Apply an SGR parameter string (e.g. "", "0", "1;31", "38;5;208", "38;2;255;0;0") to `style`.
---@param params string
---@param style table
local function apply_sgr(params, style)
  if params == '' then
    style.fg, style.ctermfg, style.bold, style.italic, style.underline = nil, nil, false, false, false
    return
  end

  local nums = {}
  for n in params:gmatch('%d+') do
    nums[#nums + 1] = tonumber(n)
  end
  if #nums == 0 then
    style.fg, style.ctermfg, style.bold, style.italic, style.underline = nil, nil, false, false, false
    return
  end

  local idx = 1
  while idx <= #nums do
    local v = nums[idx]
    if v == 0 then
      style.fg, style.ctermfg, style.bold, style.italic, style.underline = nil, nil, false, false, false
    elseif v == 1 then
      style.bold = true
    elseif v == 3 then
      style.italic = true
    elseif v == 4 then
      style.underline = true
    elseif v == 22 then
      style.bold = false
    elseif v == 23 then
      style.italic = false
    elseif v == 24 then
      style.underline = false
    elseif v >= 30 and v <= 37 then
      local c = v - 30
      style.fg = xterm256_to_hex(c)
      style.ctermfg = c
    elseif v == 39 then
      style.fg, style.ctermfg = nil, nil
    elseif v >= 90 and v <= 97 then
      local c = v - 90 + 8
      style.fg = xterm256_to_hex(c)
      style.ctermfg = c
    elseif v == 38 then
      if nums[idx + 1] == 5 and nums[idx + 2] then
        local c = math.max(0, math.min(255, nums[idx + 2]))
        style.fg = xterm256_to_hex(c)
        style.ctermfg = c
        idx = idx + 2
      elseif nums[idx + 1] == 2 and nums[idx + 4] then
        local r = math.max(0, math.min(255, nums[idx + 2]))
        local g = math.max(0, math.min(255, nums[idx + 3]))
        local b = math.max(0, math.min(255, nums[idx + 4]))
        style.fg = string.format('#%02x%02x%02x', r, g, b)
        style.ctermfg = nil
        idx = idx + 4
      end
    elseif v == 48 then
      -- Consume extended background params so they aren't misinterpreted as fg codes.
      if nums[idx + 1] == 5 and nums[idx + 2] then
        idx = idx + 2
      elseif nums[idx + 1] == 2 and nums[idx + 4] then
        idx = idx + 4
      end
    end
    idx = idx + 1
  end
end

-- Build LPeg ANSI grammar once: handles SGR, other CSI, OSC (BEL/ST), 2-byte ESC, and plain text.
local ansi_grammar = (function()
  local lpeg = vim.lpeg
  local P, R, C, Ct = lpeg.P, lpeg.R, lpeg.C, lpeg.Ct

  local esc = P('\27')
  local sgr = esc * '[' * C((R('09') + P(';')) ^ 0) * 'm' / function(params)
    return { type = 'sgr', value = params }
  end
  local csi = esc * '[' * R('0?') ^ 0 * R(' /') ^ 0 * R('@~') / function()
    return { type = 'skip' }
  end
  local osc_st = esc * '\\'
  local osc = esc * ']' * (1 - P('\7') - osc_st) ^ 0 * (P('\7') + osc_st) / function()
    return { type = 'skip' }
  end
  local other_esc = esc * P(1) ^ -1 / function()
    return { type = 'skip' }
  end
  local text_seg = C((1 - esc) ^ 1) / function(t)
    return { type = 'text', value = t }
  end

  return Ct((sgr + csi + osc + other_esc + text_seg) ^ 0)
end)()

--- Build a `quickfixtextfunc` bound to a specific compilation quickfix `target_id` and `base_cwd`.
---@param target_id_ref table { id: integer? }
---@param base_cwd string
---@return function
local function make_qf_textfunc(target_id_ref, base_cwd)
  return function(info)
    local lines = {}
    local marks = {}

    local res = vim.fn.getqflist({ id = info.id, items = 1, winid = 0 })
    local items = res.items or {}

    for i = info.start_idx, info.end_idx do
      local item = items[i]
      if not item then
        lines[#lines + 1] = ''
      elseif item.user_data == 'compile_info' then
        local segs = ansi_grammar:match(strip_bs(strip_cr(item.text or ''))) or {}
        local plain = {}
        local col = 0
        local style = {}

        for _, seg in ipairs(segs) do
          if seg.type == 'sgr' then
            apply_sgr(seg.value, style)
          elseif seg.type == 'text' and seg.value ~= '' then
            local len = #seg.value
            local hl = get_ansi_hl(style)
            if hl then
              marks[#marks + 1] = {
                lnum = i,
                start_col = col,
                end_col = col + len,
                hl = hl,
              }
            end
            plain[#plain + 1] = seg.value
            col = col + len
          end
        end

        lines[#lines + 1] = table.concat(plain)
      elseif item.bufnr ~= 0 then
        local fname = vim.fn.bufname(item.bufnr)
        if fname == '' then
          fname = item.filename or ''
        end
        if base_cwd ~= '' then
          local norm_cwd = base_cwd:gsub('[/\\]+$', '')
          if fname:sub(1, #norm_cwd + 1) == norm_cwd .. '/' then
            fname = fname:sub(#norm_cwd + 2)
          end
        end
        local lnum_s = tostring(item.lnum)
        local col_s = tostring(item.col)
        local line_text = string.format('%s:%s:%s %s', fname, lnum_s, col_s, item.text or '')
        lines[#lines + 1] = line_text

        marks[#marks + 1] = {
          lnum = i,
          start_col = 0,
          end_col = #fname,
          hl = 'CompileQfFileName',
        }
        marks[#marks + 1] = {
          lnum = i,
          start_col = #fname + 1,
          end_col = #fname + 1 + #lnum_s + 1 + #col_s,
          hl = 'CompileQfLineCol',
        }
      else
        lines[#lines + 1] = item.text or ''
      end
    end

    if res.winid ~= 0 then
      local winid = res.winid
      local start_row = info.start_idx - 1
      local end_row = info.end_idx
      vim.schedule(function()
        if not api.nvim_win_is_valid(winid) then
          return
        end
        if target_id_ref.id and vim.fn.getqflist({ id = 0 }).id ~= target_id_ref.id then
          return
        end
        local buf = api.nvim_win_get_buf(winid)
        if not api.nvim_buf_is_valid(buf) then
          return
        end
        local line_count = api.nvim_buf_line_count(buf)
        api.nvim_buf_clear_namespace(buf, ansi_ns, start_row, math.min(end_row, line_count))
        for _, m in ipairs(marks) do
          local row = m.lnum - 1
          if row >= 0 and row < line_count then
            local line_len = #(api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or '')
            local sc = math.min(m.start_col, line_len)
            local ec = math.min(m.end_col, line_len)
            if ec > sc then
              api.nvim_buf_set_extmark(buf, ansi_ns, row, sc, {
                end_col = ec,
                hl_group = m.hl,
              })
            end
          end
        end
      end)
    end

    return lines
  end
end

---@param cmd_text string
---@param base_cwd string
---@return integer new_qf_id
local function open_qf_now(cmd_text, base_cwd)
  local start_text = ('Compilation started at %s'):format(os.date('%a %b %H:%M:%S'))
  local id_ref = { id = nil }

  vim.fn.setqflist({}, ' ', {
    title = 'Compiling',
    items = {
      { user_data = 'compile_info', text = start_text },
      { user_data = 'compile_info', text = ' ' },
      { user_data = 'compile_info', text = cmd_text },
    },
    quickfixtextfunc = make_qf_textfunc(id_ref, base_cwd),
  })

  local new_qf_id = vim.fn.getqflist({ nr = '$', id = 0 }).id
  id_ref.id = new_qf_id
  qf_id = new_qf_id

  local curwin
  local qf_win = vim.fn.getqflist({ winid = 0 }).winid
  local qf_height = math.max(5, math.floor(vim.o.lines * 0.3))
  if qf_win == 0 then
    curwin = api.nvim_get_current_win()
    vim.cmd('copen ' .. qf_height)
    qf_win = api.nvim_get_current_win()
    vim.opt_local.number = false
    vim.opt_local.signcolumn = 'no'
    vim.opt_local.list = false
    vim.opt_local.listchars = ''
    vim.bo.textwidth = 0
  end

  local qf_buf = api.nvim_win_get_buf(qf_win)
  api.nvim_buf_clear_namespace(qf_buf, ansi_ns, 0, -1)
  api.nvim_win_set_cursor(qf_win, { api.nvim_buf_line_count(qf_buf), 0 })

  if curwin and api.nvim_win_is_valid(curwin) then
    api.nvim_set_current_win(curwin)
  end

  api.nvim_win_call(qf_win, function()
    apply_qf_syntax()
  end)

  return new_qf_id
end

---@param target_qf_id integer
---@param qf_list table[]
---@param over? boolean
local function update_qf(target_qf_id, qf_list, over)
  -- Snapshot "was tailing" BEFORE setqflist changes count.
  local qf_win = vim.fn.getqflist({ winid = 0 }).winid
  local was_tailing = false
  if qf_win ~= 0 and api.nvim_win_is_valid(qf_win) then
    local buf = api.nvim_win_get_buf(qf_win)
    local old_count = api.nvim_buf_line_count(buf)
    local cursor = api.nvim_win_get_cursor(qf_win)
    was_tailing = cursor[1] >= old_count
  end

  vim.fn.setqflist({}, 'a', {
    id = target_qf_id,
    items = qf_list,
    title = over and 'Compilation' or 'Compiling',
  })

  qf_win = vim.fn.getqflist({ winid = 0 }).winid
  if qf_win ~= 0 and api.nvim_win_is_valid(qf_win) then
    api.nvim_win_call(qf_win, function()
      if was_tailing or over then
        local count = api.nvim_buf_line_count(0)
        api.nvim_win_set_cursor(qf_win, { count, 0 })
        if over then
          local save = vim.wo[qf_win].scrolloff
          vim.wo[qf_win].scrolloff = 999
          vim.cmd('normal! zz')
          vim.wo[qf_win].scrolloff = save
        end
      end
      apply_qf_syntax()
    end)
  end
end

local function make_cmd(compile_cmd)
  if vim.fn.has('win32') == 1 then
    return compile_cmd
  end
  -- jobstart with pty=true handles PTY allocation, no need for script(1).
  return { 'sh', '-c', compile_cmd }
end

--- Expand `%s` placeholders to a relative (when under `cwd`) and safely quoted path.
---@param cmd_template string
---@param bufname string
---@param cwd string
---@return string
local function expand_placeholder(cmd_template, bufname, cwd)
  if not cmd_template:find('%%s') or bufname == '' then
    return cmd_template
  end

  local rel = bufname
  local norm_cwd = (cwd or ''):gsub('[/\\]+$', '')
  if norm_cwd ~= '' then
    local sep = bufname:sub(#norm_cwd + 1, #norm_cwd + 1)
    if bufname:sub(1, #norm_cwd) == norm_cwd and (sep == '/' or sep == '\\') then
      rel = bufname:sub(#norm_cwd + 2)
    end
  end

  local needs_quote = rel:find('[%s"\'\\$`!&;|<>()?*~#]') ~= nil
  -- Preserve already-quoted `"%s"` / `'%s'`, otherwise shellescape unsafe paths.
  local out = cmd_template:gsub('(["\']?)%%s(["\']?)', function(lq, rq)
    if lq ~= '' and lq == rq then
      return lq .. rel .. rq
    end
    local val = needs_quote and vim.fn.shellescape(rel) or rel
    return lq .. val .. rq
  end)
  return out
end

--- Find the project root by walking up from the current buffer.
--- Falls back to the current working directory.
---@return string
local function find_root()
  local root = vim.fs.root(0, {
    '.git',
    '.svn',
    'Makefile',
    'CMakeLists.txt',
    'compile_commands.json',
    '.env',
  })
  return root or vim.uv.cwd() or vim.fn.getcwd()
end

---@param cmd_template string
---@param bufname string
---@param opts? { silent?: boolean, ondone?: fun(code: integer), cwd?: string }
local function compiler(cmd_template, bufname, opts)
  opts = opts or {}
  local job_cwd = opts.cwd or vim.uv.cwd() or vim.fn.getcwd()
  local compile_cmd = expand_placeholder(cmd_template, bufname or '', job_cwd)

  run_seq = run_seq + 1
  local my_seq = run_seq
  local my_qf_id = nil

  if not opts.silent then
    my_qf_id = open_qf_now(compile_cmd, job_cwd)
  end

  if not vim.uv.fs_stat(job_cwd) then
    vim.notify('Invalid working directory: ' .. job_cwd, vim.log.levels.ERROR)
    return
  end

  local start_time = vim.uv.hrtime()
  local out_buffer = ''
  local parse_state = { diag_ctx = nil, cwd = job_cwd }
  local job_id ---@type integer?

  job_id = vim.fn.jobstart(make_cmd(compile_cmd), {
    pty = true,
    cwd = job_cwd,
    on_stdout = function(_, data, _)
      if not data or (#data == 1 and data[1] == '') then
        return
      end
      local raw = table.concat(data, '\n')
      local ended_with_nl = data[#data] == ''

      vim.schedule(function()
        if my_seq ~= run_seq then
          return
        end

        out_buffer = out_buffer .. strip_cr(raw)
        local lines = vim.split(out_buffer, '\n', { plain = true })
        if ended_with_nl then
          -- Trailing empty element after final '\n' is not an extra blank line.
          table.remove(lines, #lines)
          out_buffer = ''
        else
          out_buffer = lines[#lines]
          table.remove(lines, #lines)
        end

        if opts.silent or not my_qf_id or #lines == 0 then
          return
        end

        local batch = {}
        for _, line in ipairs(lines) do
          batch[#batch + 1] = parse_line(line, parse_state)
        end
        if #batch > 0 then
          update_qf(my_qf_id, batch, false)
        end
      end)
    end,

    on_exit = function(_, exit_code, _)
      local duration = (vim.uv.hrtime() - start_time) / 1e9
      vim.schedule(function()
        if chan_id == job_id then
          chan_id = nil
        end
        -- A previously stopped job must not pollute a newer run's quickfix.
        if my_seq ~= run_seq then
          return
        end

        if not opts.silent and my_qf_id then
          local list = {}
          if clean(out_buffer) ~= '' then
            list[#list + 1] = parse_line(strip_cr(out_buffer), parse_state)
          end
          out_buffer = ''
          list[#list + 1] = { user_data = 'compile_info', text = ' ' }
          list[#list + 1] = {
            user_data = 'compile_info',
            text = ('Compilation %s at %s, duration %.3fs'):format(
              exit_code ~= 0 and 'exited abnormally with code ' .. exit_code or 'finished',
              os.date('%a %b %H:%M:%S'),
              duration
            ),
          }
          update_qf(my_qf_id, list, true)
        end

        if opts.ondone then
          opts.ondone(exit_code)
        end
      end)
    end,
  })

  chan_id = job_id

  if not job_id or job_id <= 0 then
    vim.notify('Failed to start job: ' .. compile_cmd, vim.log.levels.ERROR)
    if chan_id == job_id then
      chan_id = nil
    end
  end
end

--- Parse `COMPILE_COMMAND=<value>` from project-root `.env`.
---@return string?
local function read_compile_command()
  local env_file = vim.fs.joinpath(find_root(), '.env')

  local stat = vim.uv.fs_stat(env_file)
  if not stat or stat.size == 0 then
    return nil
  end

  local fd = vim.uv.fs_open(env_file, 'r', 438)
  if not fd then
    return nil
  end

  local data = vim.uv.fs_read(fd, stat.size, 0)
  vim.uv.fs_close(fd)
  if not data then
    return nil
  end

  for _, line in ipairs(vim.split(strip_cr(data), '\n', { plain = true })) do
    local val = line:match('^%s*COMPILE_COMMAND%s*=%s*(.-)%s*$')
    if val then
      -- Strip optional matching outer quotes (`"..."` or `'...'`).
      local unquoted = val:match('^"(.*)"$') or val:match("^'(.*)'$")
      val = vim.trim(unquoted or val)
      return val ~= '' and val or nil
    end
  end
  return nil
end

--- Write (or update) COMPILE_COMMAND in the project-root .env file.
--- Preserves any other lines already present. Returns the path on success.
---@param cmd string
---@return string?
local function write_compile_command(cmd)
  cmd = vim.trim(cmd)
  local env_file = vim.fs.joinpath(find_root(), '.env')

  local lines = {}
  local replaced = false

  local stat = vim.uv.fs_stat(env_file)
  if stat and stat.size > 0 then
    local fd = vim.uv.fs_open(env_file, 'r', 438)
    if fd then
      local data = vim.uv.fs_read(fd, stat.size, 0) or ''
      vim.uv.fs_close(fd)
      for _, line in ipairs(vim.split(strip_cr(data), '\n', { plain = true })) do
        if line:match('^%s*COMPILE_COMMAND%s*=') then
          lines[#lines + 1] = 'COMPILE_COMMAND=' .. cmd
          replaced = true
        else
          lines[#lines + 1] = line
        end
      end
    end
  end

  if not replaced then
    while #lines > 0 and lines[#lines] == '' do
      table.remove(lines)
    end
    lines[#lines + 1] = 'COMPILE_COMMAND=' .. cmd
  end

  local fd = vim.uv.fs_open(env_file, 'w', tonumber('644', 8))
  if not fd then
    vim.notify('Failed to write ' .. env_file, vim.log.levels.ERROR)
    return nil
  end
  vim.uv.fs_write(fd, table.concat(lines, '\n') .. '\n', 0)
  vim.uv.fs_close(fd)
  vim.notify('Saved COMPILE_COMMAND -> ' .. env_file, vim.log.levels.INFO)
  return env_file
end

--- Pull an inline `++silent` flag out of a command string.
---@param cmd string
---@return string
---@return boolean
local function strip_silent(cmd)
  if cmd:find('++silent', 1, true) then
    return vim.trim((cmd:gsub('%+%+silent', ''))), true
  end
  return cmd, false
end

local function chan_alive()
  if not chan_id then
    return false
  end
  local ok, info = pcall(api.nvim_get_chan_info, chan_id)
  return ok and info and next(info) ~= nil
end

local function close_running()
  if chan_alive() then
    vim.fn.jobstop(chan_id)
    vim.notify('stopped compile job', vim.log.levels.WARN)
  end
  chan_id = nil
end

local function save_if_modified()
  if vim.bo.buftype == '' and api.nvim_buf_get_name(0) ~= '' and vim.bo.modified then
    vim.cmd('silent! update')
  end
end

local function is_compile_qf()
  return qf_id ~= nil and vim.fn.getqflist({ id = 0 }).id == qf_id
end

-- Quickfix buffer-local keymaps for stdin interaction (active only on our compile qf).
api.nvim_create_autocmd('FileType', {
  group = qf_augroup,
  pattern = 'qf',
  callback = function(ev)
    vim.keymap.set('n', 'i', function()
      if not is_compile_qf() then
        return
      end
      if not chan_alive() then
        vim.notify('No running compile job', vim.log.levels.WARN)
        return
      end
      vim.ui.input({ prompt = 'stdin> ' }, function(input)
        if input ~= nil and chan_alive() then
          api.nvim_chan_send(chan_id, input .. '\n')
        end
      end)
    end, { buffer = ev.buf, nowait = true, desc = 'Send stdin to compile job' })

    vim.keymap.set('n', 'E', function()
      if not is_compile_qf() then
        return
      end
      if not chan_alive() then
        vim.notify('No running compile job', vim.log.levels.WARN)
        return
      end
      api.nvim_chan_send(chan_id, '\x04')
    end, { buffer = ev.buf, nowait = true, desc = 'Send EOF to compile job' })

    vim.keymap.set('n', '<C-c>', function()
      if not is_compile_qf() then
        return
      end
      if not chan_alive() then
        vim.notify('No running job to interrupt', vim.log.levels.WARN)
        return
      end
      api.nvim_chan_send(chan_id, '\x03')
    end, { buffer = ev.buf, nowait = true, desc = 'Send SIGINT (Ctrl+C) to job' })
  end,
})

api.nvim_create_user_command('Compile', function(args)
  save_if_modified()
  close_running()
  local cmd = #args.args > 0 and args.args or read_compile_command()
  if not cmd then
    local ok, input =
      pcall(vim.fn.input, { prompt = 'No COMPILE_COMMAND. Set one: ', default = DEFAULT_COMPILE_CMD })
    input = ok and vim.trim(input) or ''
    if input == '' then
      vim.notify('No COMPILE_COMMAND found in .env', vim.log.levels.WARN)
      return
    end
    write_compile_command(input)
    cmd = input
  end
  local silent
  cmd, silent = strip_silent(cmd)
  last_cmd = cmd
  last_silent = silent
  compiler(cmd, api.nvim_buf_get_name(0), { silent = silent, cwd = find_root() })
  -- NOTE: no `complete = 'file'` so `%s` is not expanded by Vim cmdline-special.
end, { nargs = '?' })

api.nvim_create_user_command('Recompile', function()
  if not last_cmd then
    vim.notify('No previous compile command', vim.log.levels.WARN)
    return
  end
  save_if_modified()
  close_running()
  compiler(last_cmd, api.nvim_buf_get_name(0), { silent = last_silent, cwd = find_root() })
end, {})

-- Prompt for a compile command and save it to the project-root .env.
-- Usage: `:CompileSet g++ -g %s -o /tmp/a.out && /tmp/a.out`
--        `:CompileSet` (opens a prompt prefilled with the current value)
api.nvim_create_user_command('CompileSet', function(args)
  local cmd = vim.trim(args.args)
  if cmd == '' then
    local default = read_compile_command() or DEFAULT_COMPILE_CMD
    local ok, input = pcall(vim.fn.input, { prompt = 'COMPILE_COMMAND= ', default = default })
    cmd = ok and vim.trim(input) or ''
  end
  if cmd == '' then
    return
  end
  if write_compile_command(cmd) then
    local clean_cmd, silent = strip_silent(cmd)
    last_cmd = clean_cmd
    last_silent = silent
  end
end, { nargs = '?' })

api.nvim_create_user_command('Shell', function(args)
  close_running()
  local cmd = vim.trim(args.args)
  if cmd == '' then
    local ok, input = pcall(vim.fn.input, { prompt = '<M-x> ', completion = 'shellcmd' })
    cmd = ok and vim.trim(input) or ''
  end
  if cmd == '' then
    return
  end
  local silent
  cmd, silent = strip_silent(cmd)
  last_cmd = cmd
  last_silent = silent
  compiler(cmd, api.nvim_buf_get_name(0), { silent = silent, cwd = vim.uv.cwd() })
end, {
  nargs = '?',
  complete = 'shellcmd',
  desc = 'Run an async shell command and pipe output to Quickfix',
})

return {
  custom = function(opts)
    close_running()
    compiler(opts.cmd, opts.fname or api.nvim_buf_get_name(0), {
      silent = opts.silent,
      ondone = opts.ondone,
      cwd = opts.cwd,
    })
  end,
}
