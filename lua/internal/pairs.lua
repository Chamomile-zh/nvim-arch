local global_keys = {
  ['('] = { pair = '()' },
  ['['] = { pair = '[]' },
  ['{'] = { pair = '{}' },

  [')'] = { close = true },
  [']'] = { close = true },
  ['}'] = { close = true },

  ['"'] = { pair = '""', close = true },
  ["'"] = { pair = "''", close = true },
  ['`'] = { pair = '``', close = true },

  ['<cr>'] = {},
  ['<bs>'] = {},
}

-- Filetype-specific pairs
local ft_keys = {
  typst = {
    ['$'] = { pair = '$$', close = true },
  },
}

---Get text slices before and after the cursor
---@param mode string
---@return string before, string after
local function get_context(mode)
  if mode == 'i' then
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2] -- 0-indexed
    local before = col > 0 and line:sub(1, col) or ''
    local after = line:sub(col + 1)
    return before, after
  else
    local line = vim.fn.getcmdline()
    local pos = vim.fn.getcmdpos() -- 1-indexed
    local before = pos > 1 and line:sub(1, pos - 1) or ''
    local after = line:sub(pos)
    return before, after
  end
end

---Check if the surrounding two characters form a registered pair
---@param pair string
---@param active_keys table
---@return boolean
local function is_pair(pair, active_keys)
  for _, val in pairs(active_keys) do
    if val.pair and pair == val.pair then
      return true
    end
  end
  return false
end

---Compute the resulting key sequence to feed
---@param key string
---@param val table
---@param active_keys table
---@return string
local function update_pairs(key, val, active_keys)
  local mode = vim.fn.mode()
  local before, after = get_context(mode)
  local prev_char = before:sub(-1)
  local next_char = after:sub(1, 1)
  local pair = prev_char .. next_char

  if key == '`' and mode == 'i' then
    if after:sub(1, 3) == '```' then
      return '<Right><Right><Right>'
    end
    if before:sub(-2) == '``' and next_char ~= '`' then
      return '````<Left><Left><Left>'
    end
  end

  if key == '<cr>' and mode == 'i' and is_pair(pair, active_keys) then
    return '<cr><c-o>O'
  end

  if key == '<bs>' then
    if mode == 'i' and before:sub(-3) == '```' and after:sub(1, 3) == '```' then
      return '<bs><bs><bs><del><del><del>'
    end
    if is_pair(pair, active_keys) then
      return '<bs><del>'
    end
  end

  if val.close and next_char == key then
    return '<Right>'
  end

  if val.pair and not (val.close and prev_char == '\\') then
    return val.pair .. '<Left>'
  end

  return key
end

---Bind keymap for a pair rule
---@param modes string|table
---@param key string
---@param val table
---@param buf? integer
local function bind_key(modes, key, val, buf)
  local opts = { noremap = true, expr = true }
  if buf then
    opts.buffer = buf
  end

  vim.keymap.set(modes, key, function()
    local mode = vim.fn.mode()
    local active_keys = global_keys
    if mode == 'i' and ft_keys[vim.bo.filetype] then
      active_keys = vim.tbl_extend('force', global_keys, ft_keys[vim.bo.filetype])
    end

    local res = update_pairs(key, val, active_keys)

    if mode == 'c' and res ~= key then
      vim.schedule(function()
        vim.cmd('redraw')
      end)
    end

    return res
  end, opts)
end

-- Register global pairs
for key, val in pairs(global_keys) do
  bind_key({ 'i', 'c' }, key, val)
end

-- Register buffer-local insert-mode pairs for specific filetypes
local function apply_ft_keys(buf)
  local keys = ft_keys[vim.bo[buf].filetype]
  if not keys then
    return
  end
  for key, val in pairs(keys) do
    bind_key('i', key, val, buf)
  end
end

vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('CustomAutoPairsFt', { clear = true }),
  pattern = vim.tbl_keys(ft_keys),
  callback = function(ev)
    apply_ft_keys(ev.buf)
  end,
})

for _, buf in ipairs(vim.api.nvim_list_bufs()) do
  if vim.api.nvim_buf_is_loaded(buf) then
    apply_ft_keys(buf)
  end
end
