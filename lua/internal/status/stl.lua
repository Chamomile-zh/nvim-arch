local api, fn, lsp = vim.api, vim.fn, vim.lsp
local pd = {}

local has_mc = fn.has('nvim-0.13') == 1
local mc_ns = has_mc and api.nvim_create_namespace('nvim.multicursor') or nil

-- Escape literal '%' so dynamic text (branch names, LSP progress %, etc.) never breaks statusline syntax.
---@param s string
---@return string
local function escape_stl(s)
  return (s:gsub('%%', '%%%%'))
end

---@param group string
---@param text string
---@return string
local function hl(group, text)
  if text == '' then
    return ''
  end
  return '%#' .. group .. '#' .. text .. '%*'
end

local stl_bg = nil

---@param groups string[]
---@param fallback? string|integer
---@return string|integer
local function fg_of(groups, fallback)
  for _, name in ipairs(groups) do
    local ok, h = pcall(api.nvim_get_hl, 0, { name = name, link = false })
    if ok and h and h.fg then
      return h.fg
    end
  end
  return fallback or 'NONE'
end

---@param groups string[]
---@param fallback? string|integer
---@return string|integer
local function bg_of(groups, fallback)
  for _, name in ipairs(groups) do
    local ok, h = pcall(api.nvim_get_hl, 0, { name = name, link = false })
    if ok and h and h.bg then
      return h.bg
    end
  end
  return fallback or 'NONE'
end

---Recompute and register all Status* highlight groups from the active colorscheme.
function pd.refresh_highlights()
  local ok, sl = pcall(api.nvim_get_hl, 0, { name = 'StatusLine', link = false })
  stl_bg = (ok and sl and sl.bg) or 'NONE'

  local accent_mc = bg_of({ 'MCursor' }, nil) or fg_of({ 'StatusLineBranch', 'Special' })

  local defs = {
    -- Mode accents (harmonized across all 6 themes)
    StatusModeNormal = { fg = fg_of({ 'Function', 'DiagnosticInfo', 'StatusLineMode' }), bg = stl_bg, bold = true },
    StatusModeInsert = { fg = fg_of({ 'GitSignsAdd', 'Keyword', 'String' }), bg = stl_bg, bold = true },
    StatusModeVisual = { fg = accent_mc, bg = stl_bg, bold = true },
    StatusModeSelect = { fg = fg_of({ 'StatusLineBranch', 'Special' }), bg = stl_bg, bold = true },
    StatusModeReplace = { fg = fg_of({ 'DiagnosticError', 'ErrorMsg' }), bg = stl_bg, bold = true },
    StatusModeCommand = { fg = fg_of({ 'DiagnosticWarn', 'Type' }), bg = stl_bg, bold = true },
    StatusModeTerminal = { fg = fg_of({ 'DiagnosticHint', 'Constant' }), bg = stl_bg, bold = true },
    StatusModeOperator = { fg = fg_of({ 'GitSignsChange', 'PreProc' }), bg = stl_bg, bold = true },

    -- Structural separators
    StatusSep = { fg = fg_of({ 'Comment', 'NonText' }), bg = stl_bg },

    -- File info
    StatusFileInfo = { fg = fg_of({ 'StatusLineFileInfo', 'Normal' }), bg = stl_bg, bold = true },
    StatusFileMuted = { fg = fg_of({ 'Comment', 'StatusLine' }), bg = stl_bg, italic = true },
    StatusModified = { fg = fg_of({ 'GitSignsChange', 'PreProc', 'DiagnosticWarn' }), bg = stl_bg, bold = true },
    StatusReadOnly = { fg = fg_of({ 'StatusLineReadOnly', 'DiagnosticError' }), bg = stl_bg, bold = true },

    -- Git
    StatusGitBranch = { fg = fg_of({ 'StatusLineBranch', 'Special' }), bg = stl_bg, italic = true },
    StatusGitAdd = { fg = fg_of({ 'GitSignsAdd', 'DiffAdd', 'String' }), bg = stl_bg },
    StatusGitChange = { fg = fg_of({ 'GitSignsChange', 'DiffChange', 'DiagnosticWarn' }), bg = stl_bg },
    StatusGitDelete = { fg = fg_of({ 'GitSignsDelete', 'DiffDelete', 'DiagnosticError' }), bg = stl_bg },

    -- LSP
    StatusLspSpinner = { fg = fg_of({ 'DiagnosticHint', 'Constant', 'String' }), bg = stl_bg, bold = true },
    StatusLsp = { fg = fg_of({ 'StatusLineLsp', 'Comment' }), bg = stl_bg, italic = true },

    -- Diagnostics (prefer muted statusline tones when theme provides them)
    StatusDiagError = { fg = fg_of({ 'DiagnosticERROR', 'DiagnosticError' }), bg = stl_bg, bold = true },
    StatusDiagWarn = { fg = fg_of({ 'DiagnosticWARN', 'DiagnosticWarn' }), bg = stl_bg, bold = true },
    StatusDiagInfo = { fg = fg_of({ 'DiagnosticINFO', 'DiagnosticInfo' }), bg = stl_bg },
    StatusDiagHint = { fg = fg_of({ 'DiagnosticHINT', 'DiagnosticHint' }), bg = stl_bg },

    -- Active indicators
    StatusMultiCursor = { fg = accent_mc, bg = stl_bg, bold = true },
    StatusRecording = { fg = fg_of({ 'DiagnosticError', 'WarningMsg' }), bg = stl_bg, bold = true },
    StatusVNumber = { fg = fg_of({ 'GitSignsAdd', 'String' }), bg = stl_bg, bold = true },

    -- Right metadata
    StatusFileType = { fg = fg_of({ 'StatusLineFileType', 'Comment' }), bg = stl_bg, italic = true },
    StatusFileSize = { fg = fg_of({ 'StatusLineFilesize', 'Comment' }), bg = stl_bg, italic = true },
    StatusEncoding = { fg = fg_of({ 'StatusLineEncoding', 'Comment' }), bg = stl_bg, italic = true },
    StatusEncodingWarn = { fg = fg_of({ 'DiagnosticWarn', 'WarningMsg' }), bg = stl_bg, bold = true },
    StatusLnum = { fg = fg_of({ 'StatusLineLnum', 'Normal' }), bg = stl_bg },
  }

  for group, attr in pairs(defs) do
    api.nvim_set_hl(0, group, attr)
  end
end

function pd.pad()
  return {
    stl = '%=',
    name = 'pad',
  }
end

function pd.space()
  return {
    stl = ' ',
    name = 'space',
  }
end

local MODE_MAP = {
  ['n'] = { 'NORMAL', 'StatusModeNormal' },
  ['no'] = { 'O-PENDING', 'StatusModeOperator' },
  ['nov'] = { 'O-PENDING', 'StatusModeOperator' },
  ['noV'] = { 'O-PENDING', 'StatusModeOperator' },
  ['no\x16'] = { 'O-PENDING', 'StatusModeOperator' },
  ['niI'] = { 'NORMAL', 'StatusModeNormal' },
  ['niR'] = { 'NORMAL', 'StatusModeNormal' },
  ['niV'] = { 'NORMAL', 'StatusModeNormal' },
  ['nt'] = { 'NORMAL', 'StatusModeNormal' },
  ['ntT'] = { 'NORMAL', 'StatusModeNormal' },
  ['v'] = { 'VISUAL', 'StatusModeVisual' },
  ['vs'] = { 'VISUAL', 'StatusModeVisual' },
  ['V'] = { 'V-LINE', 'StatusModeVisual' },
  ['Vs'] = { 'V-LINE', 'StatusModeVisual' },
  ['\x16'] = { 'V-BLOCK', 'StatusModeVisual' },
  ['\x16s'] = { 'V-BLOCK', 'StatusModeVisual' },
  ['s'] = { 'SELECT', 'StatusModeSelect' },
  ['S'] = { 'S-LINE', 'StatusModeSelect' },
  ['\x13'] = { 'S-BLOCK', 'StatusModeSelect' },
  ['i'] = { 'INSERT', 'StatusModeInsert' },
  ['ic'] = { 'INSERT', 'StatusModeInsert' },
  ['ix'] = { 'INSERT', 'StatusModeInsert' },
  ['R'] = { 'REPLACE', 'StatusModeReplace' },
  ['Rc'] = { 'REPLACE', 'StatusModeReplace' },
  ['Rx'] = { 'REPLACE', 'StatusModeReplace' },
  ['Rv'] = { 'V-REPLACE', 'StatusModeReplace' },
  ['Rvc'] = { 'V-REPLACE', 'StatusModeReplace' },
  ['Rvx'] = { 'V-REPLACE', 'StatusModeReplace' },
  ['c'] = { 'COMMAND', 'StatusModeCommand' },
  ['cv'] = { 'EX', 'StatusModeCommand' },
  ['ce'] = { 'EX', 'StatusModeCommand' },
  ['r'] = { 'PROMPT', 'StatusModeCommand' },
  ['rm'] = { 'MORE', 'StatusModeCommand' },
  ['r?'] = { 'CONFIRM', 'StatusModeCommand' },
  ['!'] = { 'SHELL', 'StatusModeTerminal' },
  ['t'] = { 'TERMINAL', 'StatusModeTerminal' },
}

function pd.mode()
  local function render_mode()
    local m = api.nvim_get_mode().mode
    local info = MODE_MAP[m] or MODE_MAP[m:sub(1, 1)] or { 'NORMAL', 'StatusModeNormal' }
    return hl(info[2], '▎ ' .. info[1])
  end

  return {
    name = 'mode',
    stl = render_mode,
    default = render_mode(),
    event = { 'ModeChanged', 'BufEnter', 'TermEnter', 'TermLeave' },
  }
end

function pd.fileinfo()
  local function render_file()
    local ft = vim.bo.filetype
    if ft == 'dashboard' then
      return ''
    end

    local bt = vim.bo.buftype
    local name = api.nvim_buf_get_name(0)
    local display
    local group = 'StatusFileInfo'

    if name == '' then
      if bt ~= '' then
        return ''
      end
      display = '[No Name]'
      group = 'StatusFileMuted'
    elseif bt == 'terminal' then
      display = fn.fnamemodify(name, ':t')
    else
      display = fn.fnamemodify(name, ':t')
    end

    local parts = {
      hl('StatusSep', '  ╲  '),
      hl(group, escape_stl(display)),
    }

    if vim.bo.modified then
      parts[#parts + 1] = hl('StatusModified', ' ●')
    end
    if vim.bo.readonly then
      parts[#parts + 1] = hl('StatusReadOnly', ' 󰌾')
    end

    return table.concat(parts)
  end

  return {
    name = 'fileinfo',
    stl = render_file,
    default = render_file(),
    event = { 'BufEnter', 'BufFilePost', 'BufWritePost', 'OptionSet modified', 'OptionSet readonly', 'FileType' },
  }
end

local default_branch_cache = nil
local default_branch_fetching = false

function pd.git()
  local function render_git(args)
    local buf = (args and args.buf and api.nvim_buf_is_valid(args.buf)) and args.buf or 0
    local ok, dict = pcall(api.nvim_buf_get_var, buf, 'gitsigns_status_dict')
    if not ok or type(dict) ~= 'table' or vim.tbl_isempty(dict) then
      return ''
    end

    local head = dict.head
    if head == '' then
      if not default_branch_cache and not default_branch_fetching then
        default_branch_fetching = true
        vim.system({ 'git', 'config', '--get', 'init.defaultBranch' }, { text = true }, function(obj)
          default_branch_fetching = false
          if obj.code == 0 and obj.stdout and #obj.stdout > 0 then
            default_branch_cache = vim.trim(obj.stdout)
            vim.schedule(function()
              api.nvim_exec_autocmds('User', { pattern = 'StatusLineGitRefresh', modeline = false })
            end)
          end
        end)
      end
      head = default_branch_cache
    end

    local parts = {}
    if head and head ~= '' then
      parts[#parts + 1] = hl('StatusGitBranch', ' ' .. escape_stl(head))
    end
    if type(dict.added) == 'number' and dict.added > 0 then
      parts[#parts + 1] = hl('StatusGitAdd', '+' .. dict.added)
    end
    if type(dict.changed) == 'number' and dict.changed > 0 then
      parts[#parts + 1] = hl('StatusGitChange', '~' .. dict.changed)
    end
    if type(dict.removed) == 'number' and dict.removed > 0 then
      parts[#parts + 1] = hl('StatusGitDelete', '-' .. dict.removed)
    end

    if #parts == 0 then
      return ''
    end
    return hl('StatusSep', '  ╲  ') .. table.concat(parts, ' ')
  end

  return {
    name = 'git',
    stl = render_git,
    default = '',
    event = { 'User GitSignsUpdate', 'User StatusLineGitRefresh', 'BufEnter', 'BufWritePost' },
  }
end

function pd.lsp()
  local spinner = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }
  local spin_idx = 1

  local function truncate(str, max_len)
    if fn.strdisplaywidth(str) <= max_len then
      return str
    end
    return fn.strcharpart(str, 0, max_len - 1) .. '…'
  end

  local function render_lsp(args)
    local buf = (args and args.buf and api.nvim_buf_is_valid(args.buf)) and args.buf or 0
    local clients = lsp.get_clients({ bufnr = buf })
    if args and args.event == 'LspDetach' and args.data and args.data.client_id then
      local detached_id = args.data.client_id
      clients = vim.tbl_filter(function(c)
        return c.id ~= detached_id
      end, clients)
    end

    if #clients == 0 then
      return ''
    end

    -- Active LSP progress message (with nil-safe title/message/percentage handling)
    if args and args.event == 'LspProgress' and args.data and args.data.params then
      local val = args.data.params.value
      if type(val) == 'table' and val.kind ~= 'end' then
        local segs = {}
        if val.title and val.title ~= '' then
          segs[#segs + 1] = val.title
        end
        if val.message and val.message ~= '' then
          segs[#segs + 1] = val.message
        end
        if val.percentage then
          segs[#segs + 1] = tostring(val.percentage) .. '%'
        end
        if #segs > 0 then
          local frame = spinner[spin_idx]
          spin_idx = (spin_idx % #spinner) + 1
          local text = truncate(table.concat(segs, ' '), 36)
          return hl('StatusLspSpinner', frame .. ' ') .. hl('StatusLsp', escape_stl(text))
        end
      end
    end

    local names = {}
    local seen = {}
    for _, c in ipairs(clients) do
      if c.name and not seen[c.name] then
        seen[c.name] = true
        names[#names + 1] = c.name
      end
    end

    if #names == 0 then
      return ''
    end
    return hl('StatusLsp', ' ' .. escape_stl(table.concat(names, ', ')))
  end

  return {
    name = 'lsp',
    stl = render_lsp,
    default = '',
    event = { 'LspProgress', 'LspAttach', 'LspDetach', 'BufEnter' },
  }
end

function pd.diagnostics()
  local order = {
    { sev = vim.diagnostic.severity.ERROR, group = 'StatusDiagError', fallback = 'E' },
    { sev = vim.diagnostic.severity.WARN, group = 'StatusDiagWarn', fallback = 'W' },
    { sev = vim.diagnostic.severity.INFO, group = 'StatusDiagInfo', fallback = 'I' },
    { sev = vim.diagnostic.severity.HINT, group = 'StatusDiagHint', fallback = 'H' },
  }

  local function render_diag()
    if not vim.diagnostic.is_enabled({ bufnr = 0 }) then
      return ''
    end
    local signs = vim.tbl_get(vim.diagnostic.config(), 'signs', 'text') or _G.diagnostic_signs or {}
    local counts = vim.diagnostic.count(0)
    local parts = {}

    for _, item in ipairs(order) do
      local n = counts[item.sev] or 0
      if n > 0 then
        local icon = signs[item.sev] or item.fallback
        parts[#parts + 1] = hl(item.group, icon .. n)
      end
    end

    if #parts == 0 then
      return ''
    end
    return table.concat(parts, ' ') .. '  '
  end

  return {
    name = 'diagnostics',
    stl = render_diag,
    default = '',
    event = { 'DiagnosticChanged', 'BufEnter' },
  }
end

function pd.multicursor()
  if not has_mc or not mc_ns then
    return { name = 'multicursor', stl = '' }
  end

  local function render_mc()
    local marks = api.nvim_buf_get_extmarks(0, mc_ns, 0, -1, {})
    local extra = #marks
    if extra == 0 then
      return ''
    end
    local total = extra + 1
    local suffix = vim.bo.follow and '' or ' 󰏤'
    return hl('StatusMultiCursor', ('󰇀 %d%s  '):format(total, suffix))
  end

  return {
    name = 'multicursor',
    stl = render_mc,
    default = '',
    event = { 'CmdAtom', 'OptionSet follow', 'CursorMoved', 'ModeChanged', 'BufEnter' },
  }
end

function pd.recording()
  local function render_rec()
    local reg = fn.reg_recording()
    if reg == '' then
      return ''
    end
    return hl('StatusRecording', '󰑋 @' .. escape_stl(reg) .. '  ')
  end

  return {
    name = 'recording',
    stl = render_rec,
    default = '',
    event = { 'RecordingEnter', 'RecordingLeave' },
  }
end

function pd.vnumber()
  local function render_vnum()
    local mode = api.nvim_get_mode().mode
    if mode ~= 'v' and mode ~= 'V' and mode ~= '\x16' then
      return ''
    end

    local s = fn.getpos('v')
    local e = fn.getpos('.')
    local sl, sc = s[2], s[3]
    local el, ec = e[2], e[3]
    local line_count = math.abs(sl - el) + 1

    local label
    if mode == 'V' then
      label = line_count .. 'L'
    elseif mode == '\x16' then
      local svcol = fn.virtcol('v')
      local evcol = fn.virtcol('.')
      local col_count = math.abs(svcol - evcol) + 1
      label = ('%d×%d'):format(line_count, col_count)
    elseif sl == el then
      local line = api.nvim_buf_get_lines(0, sl - 1, sl, false)[1] or ''
      local b1 = math.max(0, math.min(sc, ec) - 1)
      local b2 = math.max(0, math.max(sc, ec) - 1)
      local c1 = fn.charidx(line, b1)
      local c2 = fn.charidx(line, b2)
      local chars = (c1 >= 0 and c2 >= 0) and (c2 - c1 + 1) or (b2 - b1 + 1)
      label = chars .. 'C'
    else
      label = line_count .. 'L'
    end

    return hl('StatusVNumber', '󰈈 ' .. label .. '  ')
  end

  return {
    name = 'vnumber',
    stl = render_vnum,
    default = '',
    event = { 'CursorMoved', 'ModeChanged' },
  }
end

function pd.filetype()
  local function render_ft()
    local ft = vim.bo.filetype
    if ft == '' or ft == 'dashboard' then
      return ''
    end
    return hl('StatusSep', ' ╱ ') .. hl('StatusFileType', escape_stl(ft))
  end

  return {
    name = 'filetype',
    stl = render_ft,
    default = render_ft(),
    event = { 'BufEnter', 'FileType' },
  }
end

function pd.filesize()
  local units = { 'b', 'k', 'm', 'g' }

  local function render_size()
    if vim.bo.buftype ~= '' then
      return ''
    end
    local name = api.nvim_buf_get_name(0)
    if name == '' then
      return ''
    end
    local size = fn.getfsize(name)
    if size <= 0 then
      return ''
    end

    local idx = 1
    while size >= 1024 and idx < #units do
      size = size / 1024
      idx = idx + 1
    end
    local text = idx == 1 and ('%d%s'):format(size, units[idx]) or ('%.1f%s'):format(size, units[idx])
    return hl('StatusSep', ' ╱ ') .. hl('StatusFileSize', text)
  end

  return {
    name = 'filesize',
    stl = render_size,
    default = render_size(),
    event = { 'BufEnter', 'BufWritePost' },
  }
end

function pd.encoding()
  local function render_enc()
    if vim.bo.buftype ~= '' or vim.bo.filetype == 'dashboard' then
      return ''
    end
    local ff = vim.bo.fileformat
    local fenc = vim.bo.fileencoding
    if fenc == '' then
      fenc = vim.o.encoding
    end
    local unusual = (ff ~= 'unix') or (fenc:lower() ~= 'utf-8')
    local group = unusual and 'StatusEncodingWarn' or 'StatusEncoding'
    return hl('StatusSep', ' ╱ ') .. hl(group, escape_stl(ff .. ' ' .. fenc))
  end

  return {
    name = 'encoding',
    stl = render_enc,
    default = render_enc(),
    event = { 'BufEnter', 'BufWritePost', 'OptionSet fileformat', 'OptionSet fileencoding' },
  }
end

function pd.lnumcol()
  return {
    name = 'lnumcol',
    stl = function()
      if vim.bo.filetype == 'dashboard' then
        return ''
      end
      return hl('StatusSep', ' ╱ ')
        .. hl('StatusLnum', '%l:%c')
        .. hl('StatusSep', ' · ')
        .. hl('StatusLnum', '%P')
    end,
    default = hl('StatusSep', ' ╱ ')
      .. hl('StatusLnum', '%l:%c')
      .. hl('StatusSep', ' · ')
      .. hl('StatusLnum', '%P'),
    event = { 'BufEnter', 'FileType' },
  }
end

return pd
