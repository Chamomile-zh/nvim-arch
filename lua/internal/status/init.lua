local api = vim.api
local augroup = api.nvim_create_augroup('Chamomile.statusline', { clear = true })

local function build_components()
  local p = require('internal.status.stl')
  p.refresh_highlights()

  local comps = {
    -- left
    p.space(),
    p.mode(),
    p.fileinfo(),
    p.git(),
    -- center
    p.pad(),
    p.lsp(),
    p.pad(),
    -- right
    p.diagnostics(),
    p.multicursor(),
    p.recording(),
    p.vnumber(),
    p.filetype(),
    p.filesize(),
    p.encoding(),
    p.lnumcol(),
    p.space(),
  }

  local events = {}
  local pieces = {}

  for idx, item in ipairs(comps) do
    if type(item.stl) == 'string' then
      pieces[idx] = item.stl
    else
      pieces[idx] = item.default or ''
      for _, ev in ipairs(item.event or {}) do
        if not events[ev] then
          events[ev] = {}
        end
        events[ev][#events[ev] + 1] = idx
      end
    end
  end

  return p, comps, events, pieces
end

vim.defer_fn(function()
  -- Status column
  vim.opt.stc = '%!v:lua.require("internal.status.stc").stc()'

  local p, comps, events, pieces = build_components()
  local last_stl = ''

  local function commit()
    local next_stl = table.concat(pieces)
    if next_stl ~= last_stl then
      last_stl = next_stl
      vim.opt.stl = next_stl
    end
  end

  local function update_indices(indices, args)
    for _, idx in ipairs(indices) do
      local comp = comps[idx]
      if type(comp.stl) == 'function' then
        local ok, val = pcall(comp.stl, args)
        if ok and type(val) == 'string' then
          pieces[idx] = val
        end
      end
    end
    commit()
  end

  local all_dynamic = {}
  for idx, comp in ipairs(comps) do
    if type(comp.stl) == 'function' then
      all_dynamic[#all_dynamic + 1] = idx
    end
  end

  local function refresh_all(args)
    update_indices(all_dynamic, args or { buf = api.nvim_get_current_buf(), event = 'BufEnter' })
  end

  -- Initial render
  refresh_all()

  -- Window switch: refresh all dynamic components for the newly active window
  api.nvim_create_autocmd({ 'WinEnter', 'BufWinEnter' }, {
    group = augroup,
    callback = function(args)
      vim.schedule(function()
        refresh_all(args)
      end)
    end,
  })

  -- ColorScheme change: recompute all Status* highlights from the new theme
  api.nvim_create_autocmd('ColorScheme', {
    group = augroup,
    callback = function()
      p.refresh_highlights()
      last_stl = ''
      refresh_all()
    end,
  })

  -- Register per-component event listeners (preserving exact event+pattern keys for User/OptionSet)
  for event_key, indices in pairs(events) do
    local event_name, pattern = event_key:match('^(%S+)%s+(.+)$')
    if not event_name then
      event_name = event_key
    end

    api.nvim_create_autocmd(event_name, {
      group = augroup,
      pattern = pattern,
      callback = function(args)
        vim.schedule(function()
          update_indices(indices, args)
        end)
      end,
    })
  end
end, 0)
