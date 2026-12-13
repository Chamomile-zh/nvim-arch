local api, fn = vim.api, vim.fn

local M = {}

local supported = fn.has('nvim-0.13') == 1
local mc_ns = api.nvim_create_namespace('nvim.multicursor')

---Move the primary cursor onto a position and remove any extra cursor in a range.
---@param lnum integer 1-based line
---@param col integer 0-based byte column
---@param end_lnum? integer 1-based end line
---@param end_col? integer 0-based end byte column
local function take_primary(lnum, col, end_lnum, end_col)
  api.nvim_win_set_cursor(0, { lnum, col })
  local marks = api.nvim_buf_get_extmarks(
    0,
    mc_ns,
    { lnum - 1, col },
    { (end_lnum or lnum) - 1, end_col or col },
    {}
  )
  for _, mark in ipairs(marks) do
    api.nvim_buf_del_extmark(0, mc_ns, mark[1])
  end
end

---Resolve the current `<cword>`, its exact whole-word search pattern, and its start position.
---@return string? word
---@return string? pattern
---@return integer[]? pos 1-based { lnum, col }
local function current_word()
  local word = fn.expand('<cword>')
  if word == '' then
    return nil
  end

  local pat = [[\V\C\<]] .. fn.escape(word, [[\]]) .. [[\>]]
  local line = fn.line('.')
  local col = fn.col('.')
  local on_word = fn.match(api.nvim_get_current_line(), [[\%]] .. col .. [[c\k]]) ~= -1
  local pos = fn.searchpos(pat, on_word and 'bcn' or 'cn', line)
  if pos[1] == 0 then
    return nil
  end

  return word, pat, pos
end

---Set `/` register to the exact literal text of the current Visual selection.
---@return integer[] start_pos
---@return integer[] end_pos
---@return string pattern
local function select_pattern()
  local mode = fn.mode()
  local s, e = fn.getpos('v'), fn.getpos('.')
  if s[2] > e[2] or (s[2] == e[2] and s[3] > e[3]) then
    s, e = e, s
  end

  local text = fn.getregion(s, e, { type = mode })
  if mode == 'V' then
    s[3] = 1
    local end_line = api.nvim_buf_get_lines(0, e[2] - 1, e[2], true)[1] or ''
    e[3] = math.max(1, #end_line)
  end

  local escaped = vim.tbl_map(function(line)
    return fn.escape(line, [[\]])
  end, text)

  local pat = [[\V\C]] .. table.concat(escaped, [[\n]])
  fn.setreg('/', pat)
  vim.cmd('nohlsearch')
  vim.bo.follow = false
  return s, e, pat
end

---Exit Visual mode if currently active.
local function leave_visual()
  local mode = fn.mode()
  if mode == 'v' or mode == 'V' or mode == '\22' then
    vim.cmd('normal! \27')
  end
end

---Place an extra cursor with its cursor-local Visual selection covering `[sl,sc0]..[el,ec0]`.
---@param sl integer 1-based start line
---@param sc0 integer 0-based start byte col
---@param el integer 1-based end line
---@param ec0 integer 0-based end byte col
local function add_cursor_selection(sl, sc0, el, ec0)
  leave_visual()
  api.nvim_win_set_cursor(0, { sl, sc0 })
  vim.cmd('normal! v')
  api.nvim_win_set_cursor(0, { el, ec0 })
  vim.cmd('normal! zqgn')
end

---Prepare primary cursor's Visual selection on a match at `[lnum, col]` and deduplicate any extra cursor on it.
---@param lnum integer 1-based line
---@param col integer 0-based byte col
local function focus_match_selection(lnum, col)
  api.nvim_win_set_cursor(0, { lnum, col })
  vim.cmd('normal! gn\27')
  local s_mark = api.nvim_buf_get_mark(0, '<')
  local e_mark = api.nvim_buf_get_mark(0, '>')
  if s_mark[1] > 0 and e_mark[1] > 0 then
    take_primary(s_mark[1], s_mark[2], e_mark[1], e_mark[2])
  else
    take_primary(lnum, col)
  end
end

---Re-enter Visual mode after the current mapping's clock edge so the mapping itself is not cascaded.
local function reenter_visual()
  vim.schedule(function()
    vim.bo.follow = M.has_cursors()
    api.nvim_feedkeys('gv', 'n', false)
  end)
end

---@param buf? integer
---@return boolean
function M.has_cursors(buf)
  if not supported then
    return false
  end
  return #api.nvim_buf_get_extmarks(buf or 0, mc_ns, 0, -1, { limit = 1 }) > 0
end

---@param buf? integer
function M.clear(buf)
  if not supported then
    return
  end
  buf = buf or 0
  api.nvim_buf_clear_namespace(buf, mc_ns, 0, -1)
  vim.bo[buf].follow = false
end

---Clear multicursors if active, otherwise clear search highlight.
function M.clear_or_nohl()
  if M.has_cursors() then
    M.clear()
  else
    vim.cmd('nohlsearch')
  end
end

---Normal: move to next/previous whole-word match, optionally placing a cursor at the current match.
---@param backward boolean
---@param add boolean
local function step_word(backward, add)
  if not supported or vim.v.cascading then
    return
  end

  local pat, pos
  if add or not M.has_cursors() then
    local _, p, word_pos = current_word()
    if not word_pos then
      return
    end
    pat, pos = p, word_pos
    vim.bo.follow = false
    if add then
      api.nvim_buf_set_extmark(0, mc_ns, pos[1] - 1, pos[2] - 1, {})
    end
    api.nvim_win_set_cursor(0, { pos[1], pos[2] - 1 })
    fn.setreg('/', pat)
  else
    pat = fn.getreg('/')
    if pat == '' then
      return
    end
    vim.bo.follow = false
  end

  vim.cmd('nohlsearch')
  local m = fn.searchpos(pat, backward and 'bw' or 'w')
  if m[1] ~= 0 then
    take_primary(m[1], m[2] - 1)
  elseif pos then
    take_primary(pos[1], pos[2] - 1)
  end

  vim.bo.follow = M.has_cursors()
end

---Visual: move primary selection to next/previous exact match, optionally adding a cursor on the current selection.
---@param backward boolean
---@param add boolean
local function step_selection(backward, add)
  if not supported or vim.v.cascading then
    return
  end

  local s, e, pat = select_pattern()
  local anchor = backward and s or e
  api.nvim_win_set_cursor(0, { anchor[2], anchor[3] - 1 })

  local m = fn.searchpos(pat, backward and 'bw' or 'w')
  if add then
    if m[1] == 0 or (m[1] == s[2] and m[2] == s[3]) then
      leave_visual()
      focus_match_selection(s[2], s[3] - 1)
      reenter_visual()
      return
    end
    add_cursor_selection(s[2], s[3] - 1, e[2], e[3] - 1)
    focus_match_selection(m[1], m[2] - 1)
  else
    leave_visual()
    if m[1] ~= 0 then
      focus_match_selection(m[1], m[2] - 1)
    else
      focus_match_selection(s[2], s[3] - 1)
    end
  end

  reenter_visual()
end

---Normal: add cursor at current word start and jump to next whole-word match.
function M.next_word()
  step_word(false, true)
end

---Normal: add cursor at current word start and jump to previous whole-word match.
function M.prev_word()
  step_word(true, true)
end

---Normal: skip current match and move only the primary cursor to the next match.
function M.skip_word()
  step_word(false, false)
end

---Normal: skip current match and move only the primary cursor to the previous match.
function M.skip_prev_word()
  step_word(true, false)
end

---Normal: add cursors on every whole-word match of the word under cursor (stays in Normal mode).
function M.all_word()
  if not supported or vim.v.cascading then
    return
  end

  local _, pat, pos = current_word()
  if not pos then
    return
  end

  fn.setreg('/', pat)
  vim.cmd('nohlsearch')
  vim.bo.follow = false

  local view = fn.winsaveview()
  vim.cmd('normal! ggVGzqgn')
  fn.winrestview(view)

  focus_match_selection(pos[1], pos[2] - 1)
  vim.bo.follow = M.has_cursors()
end

---Visual: add a cursor for current selection and select the next exact match (wrapping around).
function M.next_selection()
  step_selection(false, true)
end

---Visual: add a cursor for current selection and select the previous exact match (wrapping around).
function M.prev_selection()
  step_selection(true, true)
end

---Visual: skip current match and move primary selection to the next exact match (wrapping around).
function M.skip_selection()
  step_selection(false, false)
end

---Visual: skip current match and move primary selection to the previous exact match (wrapping around).
function M.skip_prev_selection()
  step_selection(true, false)
end

---Visual: add a cursor on every exact match of the current selection.
function M.all_selection()
  if not supported or vim.v.cascading then
    return
  end

  local s = select_pattern()
  leave_visual()

  local view = fn.winsaveview()
  vim.cmd('normal! ggVGzqgn')
  fn.winrestview(view)

  focus_match_selection(s[2], s[3] - 1)
  reenter_visual()
end

return M
