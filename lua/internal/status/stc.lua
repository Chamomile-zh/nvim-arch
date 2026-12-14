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

local git_ns_ids = nil

---@return integer[]
local function get_git_ns_ids()
  if git_ns_ids and #git_ns_ids > 0 then
    return git_ns_ids
  end
  local found = {}
  for name, id in pairs(api.nvim_get_namespaces()) do
    if name:find('gitsigns', 1, true) and name:find('sign', 1, true) then
      found[#found + 1] = id
    end
  end
  if #found > 0 then
    git_ns_ids = found
  end
  return found
end

---@param bufnr integer
---@param lnum integer 0-based line number
---@return string
local function get_git_signs(bufnr, lnum)
  if not vim.b[bufnr].gitsigns_status_dict then
    return '  '
  end

  local ns_ids = get_git_ns_ids()
  for _, ns_id in ipairs(ns_ids) do
    local marks = api.nvim_buf_get_extmarks(
      bufnr,
      ns_id,
      { lnum, 0 },
      { lnum, -1 },
      { details = true, type = 'sign', limit = 1 }
    )
    local mark = marks[1]
    if mark and mark[4] and mark[4].sign_hl_group and mark[4].sign_text then
      return ('%%#%s#%s%%*'):format(mark[4].sign_hl_group, mark[4].sign_text)
    end
  end

  return '  '
end

local function stc()
  local winid = vim.g.statusline_winid
  local bufnr = api.nvim_win_get_buf(winid)
  local lnum, virtnum = vim.v.lnum, vim.v.virtnum
  return ('%s%%=%s %s'):format(
    get_diagnostic_signs(bufnr, lnum - 1),
    show_lnum(winid, bufnr, lnum, virtnum),
    get_git_signs(bufnr, lnum - 1)
  )
end

return { stc = stc }
