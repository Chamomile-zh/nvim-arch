local config = {}

-- Parser names, shared with the FileType handler in internal/init.lua.
config.treesitter_languages = {
  'bash',
  'c',
  'cpp',
  'go',
  'html',
  'javascript',
  'lua',
  'markdown',
  'markdown_inline',
  'python',
  'typescript',
  'rust',
  'vim',
  'json',
  'vimdoc',
  'typst',
}
local parser_install_task
local parser_aliases = { sh = 'bash', zsh = 'bash', help = 'vimdoc' }

config.lspsaga = function()
  require('lspsaga').setup({
    ui = {
      devicon = false,
    },
    lightbulb = {
      enable = false,
    },
    finder = {
      keys = {
        edit = '<C-o>',
        toggle_or_open = '<cr>',
      },
    },
    definition = {
      keys = {
        edit = '<C-o>',
        vsplit = '<C-v>',
      },
    },
  })
end

config.render_markdown = function()
  require('render-markdown').setup({
    file_types = { 'markdown', 'mdx' },
    render_modes = { 'n', 'c' },
    anti_conceal = {
      enabled = true,
    },
    heading = {
      sign = false,
      icons = { '󰲡 ', '󰲣 ', '󰲥 ', '󰲧 ', '󰲩 ', '󰲫 ' },
    },
    code = {
      sign = false,
      width = 'block',
      right_pad = 1,
    },
    pipe_table = {
      preset = 'round',
    },
    checkbox = {
      enabled = true,
    },
  })
end

config.typst_preview = function()
  require('typst-preview').setup({
    dependencies_bin = {
      ['tinymist'] = 'tinymist',
      ['websocat'] = nil,
    },
    open_cmd = 'firefox %s',
  })
end

config.blink = function()
  -- require('blink.cmp').build():pwait()
  require('blink.cmp').setup({
    keymap = {
      ['<tab>'] = {
        'select_next',
        'snippet_forward',
        'fallback',
      },
      ['<s-tab>'] = { 'select_prev', 'snippet_backward', 'fallback' },
      ['<cr>'] = { 'accept', 'fallback' },
      -- ['<c-space>'] = {
      --   function(cmp)
      --     return cmp.show()
      --   end,
      -- },
    },
    appearance = { kind_icons = icons },
    completion = {
      menu = {
        border = 'rounded',
        winhighlight = 'Normal:BlinkCmpMenu,FloatBorder:BlinkCmpMenuBorder,CursorLine:CursorLine,Search:None',
        draw = {
          columns = { { 'kind_icon' }, { 'label', 'label_description', gap = 1 }, { 'kind' } },
        },
      },
      documentation = {
        auto_show = true,
        auto_show_delay_ms = 100,
        treesitter_highlighting = true,
        window = {
          border = 'rounded',
          winhighlight = 'Normal:BlinkCmpDoc,FloatBorder:BlinkCmpDocBorder,CursorLine:CursorLine,Search:None',
        },
      },
      list = { selection = { preselect = false, auto_insert = true } },
      accept = { auto_brackets = { enabled = true } },
      ghost_text = { enabled = true },
    },
    sources = {
      default = { 'snippets', 'lsp', 'path', 'buffer' },
      providers = {
        path = {
          opts = {
            show_hidden_files_by_default = true,
          },
        },
      },
    },
    cmdline = {
      completion = {
        menu = { auto_show = true },
        list = { selection = { preselect = false } },
      },
    },
    signature = { enabled = false }, -- Signature help is owned by Noice.
  })
end

config.start_treesitter = function(buf)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= '' then
    return
  end
  local ft = vim.bo[buf].filetype
  local lang = parser_aliases[ft] or vim.treesitter.language.get_lang(ft)
  if not lang or not vim.tbl_contains(config.treesitter_languages, lang) then
    return
  end
  if vim.treesitter.highlighter.active[buf] then
    return
  end
  local stats = vim.uv.fs_stat(vim.api.nvim_buf_get_name(buf))
  if stats and stats.size > 300 * 1024 then
    return
  end
  pcall(vim.treesitter.start, buf, lang)
end

local function refresh_treesitter()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    config.start_treesitter(buf)
  end
end

config.treesitter = function()
  local ts = require('nvim-treesitter')
  ts.setup({ install_dir = vim.fn.stdpath('data') .. '/site' })
  -- install() is a no-op for existing parsers and otherwise stays asynchronous.
  local task = ts.install(config.treesitter_languages, { summary = true })
  parser_install_task = task
  task:await(function(err, success)
    if parser_install_task == task then
      parser_install_task = nil
    end
    vim.schedule(function()
      if err or success == false then
        vim.notify(
          'Treesitter parser installation failed: ' .. tostring(err or 'see :TSLog'),
          vim.log.levels.ERROR
        )
      else
        refresh_treesitter()
      end
    end)
  end)
end

config.treesitter_update = function()
  local ts = require('nvim-treesitter')
  local async = require('nvim-treesitter.async')
  return async.arun(function()
    -- Do not race an install started by setup() on a fresh configuration.
    local task = parser_install_task or ts.install(config.treesitter_languages, { summary = true })
    if async.await(task) == false then
      return false
    end
    local success = async.await(ts.update(nil, { summary = true }))
    if success then
      vim.schedule(refresh_treesitter)
    end
    return success
  end)
end

config.guard = function()
  local ft = require('guard.filetype')
  local lint = require('guard.lint')
  ft('c,cpp'):fmt({
    cmd = 'clang-format',
    stdin = true,
    ignore_patterns = { 'neovim', 'vim' },
  })
  ft('python'):fmt({
    cmd = 'ruff',
    args = { 'format', '--stdin-filename' },
    stdin = true,
    fname = true,
  }):lint({
    cmd = 'ruff',
    args = { 'check', '--output-format', 'json', '--stdin-filename' },
    stdin = true,
    fname = true,
    parse = lint.from_json({
      source = 'ruff',
      attributes = {
        lnum = 'location.row',
        end_lnum = 'end_location.row',
        col = 'location.column',
        end_col = 'end_location.column',
        code = 'code',
        message = 'message',
      },
      severities = {
        E = lint.severities.error,
        F = lint.severities.error,
        W = lint.severities.warning,
        I = lint.severities.info,
        N = lint.severities.style,
        UP = lint.severities.info,
      },
    }),
  })
  ft('lua'):fmt({
    cmd = 'stylua',
    args = { '-' },
    stdin = true,
    find = 'stylua.toml', -- must have the file in your directory
  })
  ft('sh'):fmt({
    cmd = 'shfmt',
    args = { '-' },
    stdin = true,
  })
  ft('zig'):fmt({
    cmd = 'zig',
    args = { 'fmt', '--stdin' },
    stdin = true,
  })
  ft('go', 'html', 'css', 'javascript', 'json', 'rust'):fmt('lsp')

  vim.g.guard_config = {
    fmt_on_save = false,
    lsp_as_default_formatter = true,
  }
end

config.fzflua = function()
  local actions = require('fzf-lua.actions')
  require('fzf-lua').setup({
    actions = {
      ['default'] = actions.file_edit,
      files = {
        [1] = true, -- Keep default binds (ctrl-s/v/t, alt-q/Q), only override enter
        ['enter'] = actions.file_edit,
        ['ctrl-q'] = actions.file_sel_to_qf, -- Use ctrl-q to send to quickfix when terminal Alt keys are unreliable
      },
    },
    lsp = { symbols = { symbol_style = 3 } },
    grep = {
      rg_opts = "--column --line-number --no-heading --color=always --smart-case --colors 'path:fg:blue'",
    },
    live_grep = {
      rg_opts = "--column --line-number --no-heading --color=always --smart-case --colors 'path:fg:blue'",
    },
    winopts = {
      preview = {
        default = true,
        builtin = {
          treesitter = { enabled = false },
        },
      },
    },
    files = {
      file_icons = false,
      hidden = false,
    },
  })
end

config.gitsigns = function()
  require('gitsigns').setup({
    signs = {
      add = { text = '┃' },
      change = { text = '┃' },
      delete = { text = '_' },
      topdelete = { text = '‾' },
      changedelete = { text = '~' },
      untracked = { text = '┃' },
    },
  })
end

config.indentmini = function()
  vim.opt.listchars:append({ tab = '  ' })
  require('indentmini').setup({
    char = '│',
    exclude = {
      'help',
      'dashboard',
      'lazy',
      'markdown',
      'text',
    },
  })
end

config.noice = function()
  require('notify').setup({
    background_colour = '#000000',
  })
  require('noice').setup({
    popupmenu = { enabled = true },
    presets = {
      bottom_search = false, -- use a classic bottom cmdline for search
      command_palette = true, -- position the cmdline and popupmenu together
      long_message_to_split = true, -- long messages will be sent to a split
      inc_rename = false, -- enables an input dialog for inc-rename.nvim
      lsp_doc_border = true, -- add a border to hover docs and signature help
    },
    lsp = {
      signature = { enabled = true },
      override = {
        ['vim.lsp.util.convert_input_to_markdown_lines'] = true,
        ['vim.lsp.util.stylize_markdown'] = true,
      },
      progress = { enabled = false }, -- Keep the annoying LSP progress off
    },
    -- Messages to filter
    routes = {
      -- {
      --   -- Filter the harmless error shown when opening rust files
      --   filter = {
      --     event = 'msg_show',
      --     kind = 'emsg',
      --     find = 'Error in decoration provider',
      --   },
      --   opts = { skip = true },
      -- },
    },
  })
end

config.image = function()
  ---@diagnostic disable-next-line: different-requires
  require('image').setup({
    backend = 'kitty',
    processor = 'magick_cli',
    integrations = {
      typst = {
        enabled = false,
      },
    },
  })
end

return config
