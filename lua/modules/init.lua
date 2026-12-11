local api = vim.api
local conf = require('modules.config')
local group = api.nvim_create_augroup('Chamomile.plugin', { clear = true })
local activated, loading, building, build_pending = {}, {}, {}, {}
local plugins, order = {}, {}

local specs = {
  {
    'nvimdev/lspsaga.nvim',
    events = { 'BufReadPost', 'BufNewFile', 'User DashboardLoaded' },
    config = conf.lspsaga,
  },
  {
    'saghen/blink.cmp',
    version = vim.version.range('^1'),
    events = { 'LspAttach', 'InsertEnter', 'CmdlineEnter' },
    config = conf.blink,
  },
  {
    'nvim-treesitter/nvim-treesitter',
    version = 'main',
    -- The main branch does not support lazy loading.
    config = conf.treesitter,
    build = conf.treesitter_update,
    dep = {
      { 'nvim-treesitter/nvim-treesitter-textobjects', version = 'main' },
    },
  },
  {
    'ibhagwan/fzf-lua',
    events = { 'User DashboardLoaded' },
    cmd = 'FzfLua',
    config = conf.fzflua,
  },
  {
    'nvimdev/guard.nvim',
    cmd = 'Guard',
    config = conf.guard,
  },
  {
    'lewis6991/gitsigns.nvim',
    events = { 'LspAttach', 'BufReadPost', 'User DashboardLoaded' },
    config = conf.gitsigns,
  },
  {
    'nvimdev/indentmini.nvim',
    events = { 'BufReadPre' },
    config = conf.indentmini,
  },
  {
    'folke/noice.nvim',
    events = { 'UIEnter' },
    cmd = 'Noice',
    config = conf.noice,
    dep = {
      { 'MunifTanjim/nui.nvim' },
      { 'rcarriga/nvim-notify' },
    },
  },
  {
    '3rd/image.nvim',
    ft = { 'markdown', 'dashboard' },
    config = conf.image,
  },
  {
    'MeanderingProgrammer/render-markdown.nvim',
    ft = { 'markdown', 'mdx' },
    cmd = 'RenderMarkdown',
    config = conf.render_markdown,
  },
  {
    'chomosuke/typst-preview.nvim',
    ft = 'typst',
    version = vim.version.range('^1'),
    config = conf.typst_preview,
  },
}

local function to_url(s)
  return (s:match('^%w+://') or s:match('^git@')) and s or 'https://github.com/' .. s
end

local function to_name(s)
  return s:gsub('/+$', ''):match('([^/]+)$'):gsub('%.git$', '')
end

local function list(value)
  return type(value) == 'string' and { value } or value or {}
end

local function register(info, dependency)
  if info.enabled == false then
    return
  end
  local name = info.name or to_name(info[1])
  if plugins[name] then
    if not dependency then
      plugins[name].dependency = false
    end
    return name
  end
  local plugin = { spec = info, dependency = dependency, deps = {}, triggers = {} }
  plugins[name] = plugin
  for _, dep in ipairs(info.dep or {}) do
    local dep_name = register(dep, true)
    if dep_name then
      plugin.deps[#plugin.deps + 1] = dep_name
    end
  end
  order[#order + 1] = name
  return name
end

for _, spec in ipairs(specs) do
  register(spec, false)
end

local function report(name, action, err)
  vim.schedule(function()
    vim.notify(('[%s] %s failed:\n%s'):format(name, action, tostring(err)), vim.log.levels.ERROR)
  end)
end

local function activate(name)
  if activated[name] then
    return true
  end
  if loading[name] then
    return false, 'Circular dependency while loading ' .. name
  end
  local plugin = plugins[name]
  if not plugin then
    return false, 'Unknown plugin: ' .. tostring(name)
  end

  loading[name] = true
  local ok, err = xpcall(function()
    for _, dep in ipairs(plugin.deps) do
      local dep_ok, dep_err = activate(dep)
      if not dep_ok then
        error(dep_err)
      end
    end
    -- Do not delete command proxies first: failed packadd must remain retryable.
    vim.cmd.packadd(name)
    if plugin.spec.config then
      plugin.spec.config()
    end
  end, debug.traceback)
  loading[name] = nil

  if not ok then
    report(name, 'Load', err)
    return false, err
  end
  activated[name] = true
  for _, id in ipairs(plugin.triggers) do
    pcall(api.nvim_del_autocmd, id)
  end
  plugin.triggers = {}
  return true
end

local function setup_triggers(name)
  local plugin = plugins[name]
  local spec = plugin.spec
  local function add_event(events, pattern)
    local id = api.nvim_create_autocmd(events, {
      group = group,
      pattern = pattern,
      -- Keep the trigger on failure; activation removes all triggers on success.
      callback = function()
        activate(name)
      end,
    })
    plugin.triggers[#plugin.triggers + 1] = id
  end

  local events = {}
  for _, event in ipairs(list(spec.events)) do
    local pattern = event:match('^User%s+(.+)$')
    if pattern then
      add_event('User', pattern)
    else
      events[#events + 1] = event
    end
  end
  if #events > 0 then
    add_event(events)
  end
  if spec.ft then
    add_event('FileType', list(spec.ft))
  end

  for _, command in ipairs(list(spec.cmd)) do
    local description = 'Load plugin ' .. name
    api.nvim_create_user_command(command, function(data)
      if not activate(name) then
        return
      end
      local args = {
        cmd = command,
        args = data.fargs,
        bang = data.bang,
        mods = data.smods,
      }
      if data.range > 0 then
        args.range = data.range == 1 and { data.line2 } or { data.line1, data.line2 }
      end
      local function replay()
        local real = api.nvim_get_commands({ builtin = false })[command]
        if not real or real.desc == description then
          report(name, 'Command', 'Plugin did not define :' .. command)
          return
        end
        api.nvim_cmd(args, {})
      end
      local real = api.nvim_get_commands({ builtin = false })[command]
      if real and real.desc ~= description then
        replay()
      elseif vim.v.vim_did_enter == 0 then
        -- Noice defers command creation until VimEnter during startup.
        api.nvim_create_autocmd('VimEnter', {
          group = group,
          once = true,
          callback = function()
            vim.schedule(replay)
          end,
        })
      else
        vim.schedule(replay)
      end
    end, { nargs = '*', bang = true, range = true, bar = true, desc = description })
  end
end

local function get_pkg_path(name)
  if plugins[name].path then
    return plugins[name].path
  end
  return vim.fn.globpath(vim.o.packpath, 'pack/*/*/' .. name, false, true)[1]
end

local run_build
run_build = function(name)
  if building[name] then
    build_pending[name] = true
    return
  end
  building[name] = true
  vim.schedule(function()
    local function finish(err)
      building[name] = nil
      if err then
        report(name, 'Build', err)
      end
      if build_pending[name] then
        build_pending[name] = nil
        run_build(name)
      end
    end

    local ok, result = xpcall(function()
      local loaded, load_err = activate(name)
      if not loaded then
        error(load_err)
      end
      local build = plugins[name].spec.build
      if type(build) == 'function' then
        return build()
      elseif type(build) == 'string' and build:sub(1, 1) == ':' then
        vim.cmd(build:sub(2))
      elseif type(build) == 'string' then
        vim.system({ vim.o.shell, '-c', build }, { cwd = get_pkg_path(name) }, function(obj)
          vim.schedule(function()
            finish(obj.code ~= 0 and ('exit %d: %s'):format(obj.code, obj.stderr or '') or nil)
          end)
        end)
        return 'process'
      end
    end, debug.traceback)

    if not ok then
      finish(result)
    elseif type(result) == 'table' and type(result.await) == 'function' then
      -- Treesitter returns a Task; observe completion instead of just launching it.
      result:await(function(err, success)
        vim.schedule(function()
          finish(err or (success == false and 'Asynchronous build returned false' or nil))
        end)
      end)
    elseif result ~= 'process' then
      finish(result == false and 'Build returned false' or nil)
    end
  end)
end

-- Register before the first add, including installation from a lockfile.
api.nvim_create_autocmd('PackChanged', {
  group = group,
  callback = function(ev)
    local data = ev.data
    if data.kind ~= 'install' and data.kind ~= 'update' then
      return
    end
    local name = data.spec.name
    local plugin = plugins[name]
    if plugin and plugin.spec.build then
      plugin.path = data.path
      run_build(name)
    end
  end,
})

-- One batch installs missing plugins in parallel. Dependencies are registered
-- before parents, but dependency-only plugins are loaded with their parent.
local packages = {}
for _, name in ipairs(order) do
  local spec = plugins[name].spec
  packages[#packages + 1] = { src = to_url(spec[1]), name = name, version = spec.version }
end
vim.pack.add(packages, {
  confirm = false,
  load = function(data)
    local name = data.spec.name
    local plugin = plugins[name]
    plugin.path = data.path
    if activated[name] then
      return
    end
    if plugin.spec.events or plugin.spec.cmd or plugin.spec.ft then
      setup_triggers(name)
    elseif not plugin.dependency then
      activate(name)
    end
  end,
})

-- Also provides an explicit retry path after a configuration error.
return { load = activate }
