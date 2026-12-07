local api, expand = vim.api, vim.fn.expand
local buffer = require('internal.util.buffer')
local ns = api.nvim_create_namespace('cursor_word')
local infos = {}

--- Closure that finds positions of a specific word
---@param str string
---@param pattern string
---@return function
local function find_pos(str, pattern)
  local start_pos = 1
  local pattern_len = #pattern -- byte length is enough

  return function()
    while start_pos <= #str do
      -- true means plain-text match, faster than regex
      local found_pos = str:find(pattern, start_pos, true)

      if not found_pos then
        return nil
      end

      -- Get prev/next chars for word-boundary detection
      local char_before_str = str:sub(found_pos - 1, found_pos - 1)
      local char_after_str = str:sub(found_pos + pattern_len, found_pos + pattern_len)

      start_pos = found_pos + 1
      -- Check if it's a standalone word
      if (char_before_str == '' or char_before_str:match('[^%w_]'))
         and (char_after_str == '' or char_after_str:match('[^%w_]'))
      then
        -- str:find returns 1-based byte indices
        -- extmark needs 0-based byte indices, so subtract 1 
        return found_pos - 1
      end
    end
  end
end

local function on_win(_, winid, bufnr)
  if
    bufnr ~= api.nvim_get_current_buf()
    -- Comment out the line below to highlight beyond lsp_fts
    -- or not vim.iter(lsp_fts):any(function(v) return v == vim.bo[bufnr].ft end)
    or api.nvim_get_mode().mode:find('i')
  then
    return false
  end

  infos.cword = expand('<cword>')

  local cursor_pos = api.nvim_win_get_cursor(winid)
  local current_line = buffer.get_current_line(cursor_pos[1] - 1)
  if
    not infos.cword:find('[%w%z\192-\255]')
    or not current_line:sub(cursor_pos[2] + 1, cursor_pos[2] + 1):match('[%w_]')
  then
    infos.cword = nil
    return false
  end

  api.nvim_win_set_hl_ns(winid, ns)
  infos.len = #infos.cword
end

local function on_line(_, _, bufnr, row)
  for col in find_pos(buffer.get_current_line(row), infos.cword) do
    api.nvim_buf_set_extmark(bufnr, ns, row, col, {
      end_col = col + infos.len,
      end_row = row,
      hl_group = 'CursorWord',
      ephemeral = true,
    })
  end
end

api.nvim_set_decoration_provider(ns, { on_win = on_win, on_line = on_line })
