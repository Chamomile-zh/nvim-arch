local api = vim.api
local win = require('internal.util.window')
local infos = {}

local float_opt = {
  width = 0.7,
  height = 0.7,
  title = ' Yazi ',
  relative = 'editor',
  row = 'c',
  col = 'c',
}

local set_split = {
  ['left'] = 'nosplitright',
  ['down'] = 'splitbelow',
  ['up'] = 'nosplitbelow',
  ['right'] = 'splitright',
}

local function find_target_win()
  local cur_win = api.nvim_get_current_win()
  if not win.is_floating(cur_win) then
    return cur_win
  end

  local alt_win = vim.fn.win_getid(vim.fn.winnr('#'))
  if alt_win ~= 0 and api.nvim_win_is_valid(alt_win) and not win.is_floating(alt_win) then
    return alt_win
  end

  for _, winid in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_is_valid(winid) and not win.is_floating(winid) then
      return winid
    end
  end

  return nil
end

local function open_file(open, opt)
  if opt then
    vim.cmd.set(set_split[opt])
  end

  if vim.fn.filereadable(vim.fn.expand(infos.tempname)) == 1 then
    local filenames = vim.fn.readfile(infos.tempname)
    for _, filename in ipairs(filenames) do
      if filename ~= '' then
        vim.cmd(open .. ' ' .. vim.fn.fnameescape(filename))
      end
    end
  end
end

local function end_options()
  vim.fn.delete(infos.tempname)
  if infos.workpath and infos.workpath ~= '' then
    vim.cmd('silent! lcd ' .. vim.fn.fnameescape(infos.workpath))
  end
end

local function yazi(open, opt)
  local target_win = find_target_win()
  infos.target_win = target_win
  infos.workpath = vim.fn.getcwd()
  infos.tempname = vim.fn.tempname()

  local source_buf = target_win and api.nvim_win_get_buf(target_win) or api.nvim_get_current_buf()
  local filename = api.nvim_buf_get_name(source_buf)

  -- Validate path; fall back to cwd for terminal/gitsigns virtual paths or nonexistent paths
  local target = filename
  if vim.fn.filereadable(target) == 0 and vim.fn.isdirectory(target) == 0 then
    target = infos.workpath
  else
    vim.cmd('silent! lcd ' .. vim.fn.fnameescape(vim.fn.fnamemodify(target, ':p:h')))
  end

  infos.bufnr, infos.winid =
    win:new_float(float_opt, true, true):bufopt('bufhidden', 'wipe'):wininfo()

  vim.fn.jobstart(
    string.format('yazi %s --chooser-file=%s', vim.fn.shellescape(target), vim.fn.shellescape(infos.tempname)),
    {
      term = true,
      on_exit = function()
        if infos.winid and api.nvim_win_is_valid(infos.winid) then
          api.nvim_win_close(infos.winid, true)
        end
        infos.winid = nil

        if infos.target_win and api.nvim_win_is_valid(infos.target_win) then
          api.nvim_set_current_win(infos.target_win)
        end

        open_file(open, opt)
        end_options()
      end,
    }
  )
end

return { yazi = yazi }
