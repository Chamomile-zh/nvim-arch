local get_surround = require('internal.util.get_surround')
local pchar = { '/', '#' }

local function check(oldword, newword)
  if oldword == '' or newword == '' then
    vim.cmd('normal! v')
    return true
  end
  return false
end

--- Extract all unique standalone words in the visual selection
local function get_visual_words(sl, sr, el, er)
  local seen = {}
  local words = {}
  local pattern = '[%w_]+' -- same rule as cursor word highlight: letters/digits/underscore

  for lnum = sl, el do
    local line = vim.fn.getline(lnum)
    local start_col = 1
    local end_col = #line

    -- Truncate first/last lines to the selection range
    if lnum == sl then
      start_col = sr
    end
    if lnum == el then
      end_col = er
    end

    local text = line:sub(start_col, end_col)
    for word in text:gmatch(pattern) do
      if not seen[word] then
        seen[word] = true
        table.insert(words, word)
      end
    end
  end
  return words
end

-- Global completion function: pure Lua, exposed via v:lua
_G.SubstituteWordComplete = function(ArgLead, CmdLine, CursorPos)
  local words = _G._substitute_complete_words or {}
  local matches = {}
  for _, word in ipairs(words) do
    -- Prefix match, same as native completion
    if vim.startswith(word, ArgLead) then
      table.insert(matches, word)
    end
  end
  return matches
end

--- Register the completion word list (empty clears it)
local function register_word_completion(words)
  _G._substitute_complete_words = words or {}
end

---Get input synchronously, with word completion
local function input_str(oldword, completion_words)
  -- Refresh completion list every call; empty clears it to avoid stale leftovers
  register_word_completion(completion_words)

  if not oldword then
    oldword = vim.fn.input('Enter word old: ', '', 'customlist,v:lua.SubstituteWordComplete')
  end

  local newword = vim.fn.input('Enter word new: ')
  local char = '/'
  local vis = true
  for _, c in ipairs(pchar) do
    if not oldword:find(c, 1, true) and not newword:find(c, 1, true) then
      char = c
      vis = false
      break
    end
  end
  if vis then
    char = vim.fn.input('Enter char: ')
  end

  -- Clear the global completion cache after input finishes
  register_word_completion({})

  return oldword, newword, char
end

local function quick_substitute()
  local getpos = get_surround.visual
  if vim.fn.mode() == 'v' or vim.fn.mode() == 'V' then
    local sl, sr, el, er = getpos()
    local oldword, newword, char

    -- Collect all words in the current selection for completion
    local words = get_visual_words(sl, sr, el, er)

    if sl == el then
      oldword = vim.fn.getline(sl):sub(sr, er)
    end

    oldword, newword, char = input_str(oldword, words)

    if check(oldword, newword) then
      return
    end

    local cmd_opt
    if sl == el then
      cmd_opt = string.format(':s%s%s%s%s%sg', char, oldword, char, newword, char)
    else
      cmd_opt = string.format(':%d,%ds%s%s%s%s%sg', sl, el, char, oldword, char, newword, char)
    end

    vim.cmd(cmd_opt)
    vim.cmd('noh')
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes('<Esc>', true, false, true), 'n', false)
  end
end

return { quick_substitute = quick_substitute }
