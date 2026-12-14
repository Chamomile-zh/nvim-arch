local api = vim.api

local DIAG_GROUPS = {
  [vim.diagnostic.severity.ERROR] = 'DiagnosticError',
  [vim.diagnostic.severity.WARN] = 'DiagnosticWarn',
  [vim.diagnostic.severity.INFO] = 'DiagnosticInfo',
  [vim.diagnostic.severity.HINT] = 'DiagnosticHint',
}

local FALLBACK_SIGNS = {
  [vim.diagnostic.severity.ERROR] = 'E',
  [vim.diagnostic.severity.WARN] = 'W',
  [vim.diagnostic.severity.INFO] = 'I',
  [vim.diagnostic.severity.HINT] = 'H',
}

---@param bufnr integer
---@param lnum integer 0-based line number
---@return string
local function get_diagnostic_signs(bufnr, lnum)
  local diags = vim.diagnostic.get(bufnr, { lnum = lnum })
  if #diags == 0 then
    return '  '
  end

  -- Pick highest severity on this line (ERROR=1 < WARN=2 < INFO=3 < HINT=4).
  local top = diags[1].severity
  for i = 2, #diags do
    if diags[i].severity < top then
      top = diags[i].severity
    end
  end

  local signs = _G.diagnostic_signs or FALLBACK_SIGNS
  local text = vim.trim(signs[top] or FALLBACK_SIGNS[top] or '')
  return ('%%#%s#%s %%*'):format(DIAG_GROUPS[top] or 'DiagnosticInfo', text ~= '' and text or ' ')
end

---@param winid integer
---@param bufnr integer
---@param lnum integer 1-based line number
---@param virtnum integer
---@return string
local function show_lnum(winid, bufnr, lnum, virtnum)
  if virtnum < 0 then
    return ''
  end

  local has_number = vim.wo[winid].number
  local has_relnum = vim.wo[winid].relativenumber
  if not has_number and not has_relnum then
    return ''
  end

  local total_line = api.nvim_buf_line_count(bufnr)
  local num_width = math.max(1, #tostring(total_line))

  if virtnum > 0 then
    return string.rep(' ', num_width - 1) .. '%#NonText#┆%*'
  end

  local num_text
  if has_relnum then
    local cursor_lnum = api.nvim_win_get_cursor(winid)[1]
    local rel = math.abs(lnum - cursor_lnum)
    num_text = (rel == 0 and has_number) and tostring(lnum) or tostring(rel)
  else
    num_text = tostring(lnum)
  end

  return string.format('%' .. num_width .. 's', num_text)
end

---@param bufnr integer
---@param lnum integer 0-based line number
---@return string
local function get_git_signs(bufnr, lnum)
  local marks = api.nvim_buf_get_extmarks(
    bufnr,
    -1,
    { lnum, 0 },
    { lnum, -1 },
    { details = true, type = 'sign' }
  )

  local best_hl, best_text
  local best_prio = -1
  for _, mark in ipairs(marks) do
    local details = mark[4]
    if
      mark[2] == lnum
      and details
      and details.sign_hl_group
      and details.sign_text
      and details.sign_hl_group:find('GitSign', 1, true)
    then
      local prio = details.priority or 0
      if prio >= best_prio then
        best_prio = prio
        best_hl = details.sign_hl_group
        best_text = details.sign_text
      end
    end
  end

  if not best_hl then
    return '  '
  end
  return ('%%#%s#%s%%*'):format(best_hl, best_text)
end

local function stc()
  local winid = vim.g.statusline_winid
  local bufnr = api.nvim_win_get_buf(winid)
  local lnum, virtnum = vim.v.lnum, vim.v.virtnum
  local diag = virtnum == 0 and get_diagnostic_signs(bufnr, lnum - 1) or '  '
  local git = virtnum >= 0 and get_git_signs(bufnr, lnum - 1) or '  '
  return ('%s%%=%s %s'):format(diag, show_lnum(winid, bufnr, lnum, virtnum), git)
end

return { stc = stc }
