local au = vim.api.nvim_create_autocmd
local uc = vim.api.nvim_create_user_command
local function augroup(name)
  return vim.api.nvim_create_augroup(name, { clear = true })
end

local init_group = augroup('Chamomile.init')
local edit_group = augroup('Chamomile.edit')
local lsp_group = augroup('Chamomile.lsp')
local ui_group = augroup('Chamomile.ui')
local misc_group = augroup('Chamomile.misc')

------------ auto commands ------------

-- initialization
local function startuptime()
  if vim.g.strive_startup_time ~= nil then
    return
  end
  vim.g.strive_startup_time = 0
  local usage = vim.uv.getrusage()
  if usage then
    -- Calculate time in milliseconds (user + system time)
    local user_time = (usage.utime.sec * 1000) + (usage.utime.usec / 1000)
    local sys_time = (usage.stime.sec * 1000) + (usage.stime.usec / 1000)
    vim.g.nvim_startup_time = user_time + sys_time
  end
end

au('UIEnter', {
  group = init_group,
  once = true,
  callback = function()
    startuptime()
    -- colorscheme use this instead of use :colorscheme
    vim.cmd.colorscheme('solarized') -- solarized  tokyonight gruvbox nord mariana
    vim.schedule(function()
      -- dashboard
      require('internal.dashboard').show()

      -- Agenda
      require('internal.agenda')

      -- status ui
      require('internal.status')

      -- lsp
      require('internal.lsp')

      -- compile commands
      require('internal.compile')

      -- keymap
      require('keymap')

      require('internal.template').setup()

      require('internal.rainbow').setup()
      require('internal.cursor_word')
      require('internal.todo').setup()

      -- if vim.version().minor >= 12 then -- conflict with noice cmdline
      --   require('vim._core.ui2').enable({ msg = { target = 'cmd' } })
      -- end
      vim.lsp.log.set_level(vim.log.levels.OFF)
      uc('LspLog', function()
        vim.cmd(string.format('tabnew %s', vim.lsp.log.get_filename()))
      end, {
        desc = 'Opens the Nvim LSP client log.',
      })

      uc('LspDebug', function()
        vim.lsp.log.set_level(vim.log.levels.WARN)
      end, { desc = 'enable lsp log' })
      vim.cmd.packadd('nvim.undotree')
    end)
  end,
  desc = 'Initializer',
})

-- quickfix
au('FileType', {
  pattern = 'qf',
  callback = function(ev)
    vim.keymap.set('n', 'p', '<CR><C-w>p', { buffer = ev.buf, silent = true })
  end,
})

-- remove margins,maybe have another better solution
au({ 'UIEnter', 'ColorScheme' }, {
  group = vim.api.nvim_create_augroup('SyncTerminalBg', { clear = true }),
  callback = function()
    vim.schedule(function()
      local normal = vim.api.nvim_get_hl(0, { name = 'Normal' })
      if normal.bg then
        local bg_hex = string.format('#%06x', normal.bg)
        io.write(string.format('\27]11;%s\7', bg_hex))
      end
    end)
  end,
})

au('VimLeave', {
  group = vim.api.nvim_create_augroup('RestoreTerminalBg', { clear = true }),
  callback = function()
    io.write('\27]111\7')
  end,
})

-- im_switch
au('InsertLeave', {
  group = misc_group,
  callback = function()
    require('internal.im_switch').change_to_en()
  end,
})
au('InsertEnter', {
  group = misc_group,
  pattern = { '*.md', '*.txt' },
  callback = function()
    if require('internal.im_switch').filetype_checke() then
      require('internal.im_switch').change_to_zh()
    end
  end,
})

-- image
au('FileType', {
  group = ui_group,
  pattern = { 'typst', 'markdown' },
  callback = function(ev)
    local img = require('internal.image')
    vim.keymap.set(
      'n',
      '<leader>ip',
      img.paste,
      { buffer = ev.buf, desc = 'Paste image from clipboard' }
    )
    vim.keymap.set(
      'i',
      '<M-v>',
      img.paste,
      { buffer = ev.buf, desc = 'Paste image from clipboard' }
    )
    vim.keymap.set(
      'n',
      '<leader>id',
      img.delete,
      { buffer = ev.buf, desc = 'Delete image markup and file' }
    )
    vim.keymap.set(
      'n',
      '<leader>ic',
      img.clean_unused,
      { buffer = ev.buf, desc = 'Clean unused asset images' }
    )
  end,
})

-- relativenumber toogle insert
au({ 'InsertEnter' }, {
  desc = 'Disable the relative line number when enter insert mode',
  group = edit_group,
  callback = function()
    local buftype = vim.bo.buftype

    if buftype == '' then
      vim.wo.relativenumber = false
    end
  end,
})

au({ 'InsertLeave' }, {
  desc = 'Enable relative line number when leave insert mode',
  group = edit_group,
  callback = function()
    local buftype = vim.bo.buftype

    if buftype == '' then
      vim.wo.relativenumber = true
    end
  end,
})

-- make zsh files recognized as sh for bash-ls & treesitter
vim.filetype.add({
  extension = {
    zsh = 'sh',
    sh = 'sh', -- force sh-files with zsh-shebang to still get sh as filetype
  },
  filename = {
    ['.zshrc'] = 'sh',
    ['zshrc'] = 'sh',
    ['.zshenv'] = 'sh',
  },
})

-- Auto-resize splits when window is resized
au('VimResized', {
  group = ui_group,
  pattern = '*',
  command = 'wincmd =',
  desc = 'Auto-resize splits',
})

-- not undo for temp file
au('BufWritePre', {
  group = edit_group,
  pattern = { '/tmp/*', 'COMMIT_EDITMSG', 'MERGE_MSG', '*.tmp', '*.bak' },
  command = 'setlocal noundofile',
})

-- markdown_table_format
au('InsertLeave', {
  group = edit_group,
  pattern = '*.md',
  callback = function()
    require('internal.markdown_table_format').format_markdown_table()
  end,
})

au('TextChangedI', {
  group = edit_group,
  pattern = '*.md',
  callback = function()
    require('internal.markdown_table_format').format_markdown_table_lines()
  end,
})

-- auto pairs
au({ 'InsertEnter', 'CmdlineEnter' }, {
  group = edit_group,
  once = true,
  callback = function()
    require('internal.pairs')
  end,
})

-- hlsearch
au('CursorMoved', {
  group = edit_group,
  callback = function()
    require('internal.hlsearch').start_hl()
  end,
})
au('InsertEnter', {
  group = edit_group,
  callback = function()
    require('internal.hlsearch').stop_hl()
  end,
})

-- open term then insert
au('TermOpen', {
  group = ui_group,
  callback = function()
    vim.opt_local.stc = ''
    vim.wo.number = false
    vim.cmd.startinsert()
  end,
})

local has_wl_copy = vim.fn.executable('wl-copy') == 1

-- highlight yank & put operations, and persist '+' register on Wayland
au({ 'TextYankPost', 'TextPutPost' }, {
  group = edit_group,
  callback = function(ev)
    vim.hl.hl_op({
      higroup = ev.event == 'TextYankPost' and 'Visual' or 'DiffAdd',
      timeout = 200,
    })

    if has_wl_copy and ev.event == 'TextYankPost' and vim.v.event.regname == '+' then
      local content = vim.fn.getreg('+')
      if content ~= '' then
        vim.system({ 'wl-copy' }, {
          stdin = content,
          stdout = false,
          stderr = false,
          detach = true,
        })
      end
    end
  end,
})

-- last place
au('BufReadPost', {
  group = edit_group,
  callback = function()
    local pos = vim.fn.getpos('\'"')
    if pos[2] > 0 and pos[2] <= vim.fn.line('$') then
      pcall(vim.api.nvim_win_set_cursor, 0, { pos[2], pos[3] - 1 })
    end
  end,
})

-- dont automatically comment for the next line
au('BufEnter', {
  group = edit_group,
  callback = function()
    vim.cmd.setlocal('formatoptions-=cro')
  end,
})

au('BufWritePre', {
  group = edit_group,
  pattern = '*',
  callback = function(args)
    local fname = vim.api.nvim_buf_get_name(args.buf)
    if vim.bo[args.buf].filetype == 'vim' and fname:find('test') then
      return
    end
    local view = vim.fn.winsaveview()
    vim.cmd([[silent! keepjumps keeppatterns %s/\s\+$//e]])
    vim.fn.winrestview(view)
  end,
  desc = 'remove tail space',
})

au('LspAttach', {
  group = lsp_group,
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if client and client.server_capabilities then
      client.server_capabilities.semanticTokensProvider = nil
    end
  end,
})

local timer = nil --[[uv_timer_t]]
local function reset_timer()
  if timer then
    timer:stop()
    timer:close()
  end
  timer = nil
end

au('LspDetach', {
  group = lsp_group,
  callback = function(args)
    local client_id = args.data.client_id
    local client = vim.lsp.get_clients({ client_id = client_id })[1]
    if not client or not vim.tbl_isempty(client.attached_buffers) then
      return
    end
    reset_timer()
    timer = assert(vim.uv.new_timer())
    timer:start(200, 0, function()
      reset_timer()
      vim.schedule(function()
        local current_client = vim.lsp.get_clients({ client_id = client_id })[1]
        if current_client then
          current_client:stop(true) -- true here means force stop
        end
      end)
    end)
  end,
  desc = 'Auto stop client when no buffer atttached',
})

au('BufLeave', {
  group = edit_group,
  callback = function()
    if vim.bo.modified then
      vim.cmd('silent! write')
    end
  end,
})

-- -- Chdir always in current buffer directory
-- au("BufEnter", {
--   callback = function()
--     if vim.api.nvim_buf_get_name(0) ~= "" then
--       vim.cmd("Chdir silent")
--     end
--   end
-- })
--
-- treesitter
local ensure_installed = {
  'bash',
  'c',
  'cpp',
  'go',
  'html',
  'javascript',
  'lua',
  'markdown',
  'markdown_inline',
  'python',
  'typescript',
  'rust',
  'vim',
  'json',
  'vimdoc',
  'typst',
}

au('PackChanged', {
  group = lsp_group,
  once = true,
  pattern = ensure_installed,
  callback = function(ev)
    local name, active, kind = ev.data.spec.name, ev.data.spec.active, ev.data.spec.kind
    if name == 'nvim-treesitter' then
      if not active then
        vim.cmd.packadd(name)
      end
      if kind == 'install' or kind == 'update' then
        require(name).install(ensure_installed, { summary = true })
      end
    end
  end,
})

au('FileType', {
  group = lsp_group,
  pattern = ensure_installed,
  callback = function(args)
    local buf = args.buf
    if not vim.api.nvim_buf_is_loaded(buf) then
      return
    end

    if vim.treesitter.highlighter.active[buf] then
      return
    end

    local bufname = vim.api.nvim_buf_get_name(buf)
    local max_filesize = 300 * 1024
    local ok, stats = pcall(vim.uv.fs_stat, bufname)
    if ok and stats and stats.size > max_filesize then
      return
    end

    pcall(vim.treesitter.start, buf)
  end,
  desc = 'Auto start treesitter highlight when filetype is set',
})

------------ user commands ------------

-- vim.pack
-- Get the list of all installed plugin names
local function get_plugin_names(arg_lead)
  local installed = vim.pack.get(nil, { info = false })
  local names = {}
  for _, p in ipairs(installed) do
    local name = p.spec.name
    -- Only add plugins matching the leading string
    if name:lower():find(arg_lead:lower(), 1, true) == 1 then
      table.insert(names, name)
    end
  end
  -- Sort to keep the completion list tidy
  table.sort(names)
  return names
end

uc('PackUpdate', function(opts)
  local targets = #opts.fargs > 0 and opts.fargs or nil
  local force = opts.bang -- opts.bang is true when PackUpdate! is used
  if targets then
    vim.notify('Checking updates for: ' .. table.concat(targets, ', '), vim.log.levels.INFO)
  else
    vim.notify('Checking updates for all plugins...', vim.log.levels.INFO)
  end
  vim.pack.update(targets, { force = force })
end, {
  nargs = '*',
  bang = true, -- Allow the ! bang
  complete = get_plugin_names,
  desc = 'Update plugins (use ! to skip confirmation)',
})

-- :PackStatus checks plugin status and version
uc('PackStatus', function(opts)
  local targets = #opts.fargs > 0 and opts.fargs or nil
  vim.pack.update(targets, { offline = true })
end, {
  nargs = '*',
  complete = get_plugin_names,
  desc = 'Check plugin status without downloading',
})

uc('PackLoaded', function()
  local plugins = vim.pack.get()
  local rtp_set = {}
  for _, path in ipairs(vim.opt.rtp:get()) do
    rtp_set[path] = true
  end
  local loaded_now = vim
    .iter(plugins)
    :filter(function(p)
      return rtp_set[p.path] ~= nil
    end)
    :totable()

  local result = {}
  for _, p in ipairs(loaded_now) do
    table.insert(result, p.spec.name)
  end
  vim.notify(
    string.format(
      'Plugin status：loaded %d / total %d\nloaded plugins： %s',
      #result,
      #plugins,
      vim.inspect(result)
    )
  )
end, { desc = 'find vim.pack plugin load' })

uc('PackDelete', function(opts)
  if #opts.fargs == 0 then
    vim.notify('Please input the plugin name', vim.log.levels.WARN)
    return
  end

  local targets = opts.fargs
  vim.notify('deleting: ' .. table.concat(targets, ', '), vim.log.levels.INFO)
  local ok, err = pcall(vim.pack.del, targets)
  if ok then
    vim.notify('delete finished！(restart Neovim to see)', vim.log.levels.INFO)
  else
    vim.notify('delete failed: ' .. tostring(err), vim.log.levels.ERROR)
  end
end, {
  nargs = '+', -- Accept one or more args (space-separated, supports bulk delete)
  complete = get_plugin_names,
  desc = 'delete the Neovim plugin',
})

-- code_running
uc('Run', function(args)
  require('internal.code_running.code_running').running(args.args)
end, {
  nargs = '?',
  complete = function(arg)
    local list = vim.tbl_extend(
      'force',
      require('internal.code_running.code_running_commands').commands_list(),
      { 'center' }
    )
    return vim.tbl_filter(function(s)
      return string.match(s, '^' .. arg)
    end, list)
  end,
})
uc('Build', function(args)
  -- If no arg given, auto-append '_build', e.g. cpp -> cpp_build
  local target = args.args
  if target == '' then
    target = vim.bo.filetype .. '_build'
  elseif target == 'center' then
    target = vim.bo.filetype .. '_build center'
  end
  require('internal.code_running.code_running').running(target)
end, {
  nargs = '?',
  complete = function(arg)
    -- Filter out commands ending with '_build' for completion
    local list = require('internal.code_running.code_running_commands').commands_list()
    local build_list = vim.tbl_filter(function(s)
      return s:match('_build$')
    end, list)
    return vim.tbl_filter(function(s)
      return string.match(s, '^' .. arg)
    end, build_list)
  end,
})

-- change directory
uc('Chdir', function(args)
  local old_dir = vim.fn.getcwd()
  vim.cmd('silent! lcd %:p:h')
  if args.args == 'silent' then
    return
  end
  vim.notify(('From: %s\nTo: %s'):format(old_dir, vim.fn.expand('%:p:h')))
end, { nargs = '?' })
