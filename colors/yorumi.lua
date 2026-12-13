-- Yorumi (Abyss), adapted to this config's standalone colorscheme layout.
-- Palette and syntax colors: https://github.com/yorumicolors/yorumi.nvim

-- Official Yorumi palette: deep sea surfaces and muted accents.
local c = {
  yoru0 = '#060914',
  yoru1 = '#0C0F1A',
  yoru2 = '#121520',
  yoru3 = '#1D202B',
  tsuki0 = '#656771',
  tsuki1 = '#878996',
  tsuki2 = '#A7A9B5',
  tsuki3 = '#BDBFCB',
  tsuki4 = '#C6DFEC',
  kuroiRed = '#4E0E0E',
  kuroiGreen = '#1C4642',
  kuroiYellow = '#6B5905',
  kuroiViolet = '#0E0D17',
  kuroiBlack = '#121210',
  kuroiGray = '#343742',
  umiGreen = '#667C4B',
  umiCyan = '#49837E',
  sangoRed = '#F05C60',
  sangoOrange = '#D29146',
  sangoGreen = '#80AA6E',
  sangoBlue = '#597BC0',
  sangoYellow = '#BA9A5E',
  sangoMagenta = '#B4647F',
  sangoViolet = '#A188C3',
  sangoCyan = '#7AA8A7',
  kairoRed = '#F47171',
  kairoOrange = '#F3AB59',
  kairoGreen = '#9CB67D',
  kairoBlue = '#788AD3',
  kairoYellow = '#D6B476',
  kairoMagenta = '#DA72A2',
  kairoViolet = '#958EBE',
  kairoCyan = '#85C7B8',
}

vim.o.background = 'dark'
vim.cmd('highlight clear')
if vim.fn.exists('syntax_on') == 1 then
  vim.cmd('syntax reset')
end
vim.g.colors_name = 'yorumi'

vim.api.nvim_create_user_command('ColorOutPut', function()
  for key, value in pairs(c) do
    print(('%s = "%s"'):format(key, value))
  end
end, { desc = 'Print the current theme palette', force = true })

local function setcolor()
  local groups = {
    -- Keep the main editor transparent so the terminal wallpaper stays visible.
    Normal = { fg = c.tsuki3 },
    NormalNC = { link = 'Normal' },
    EndOfBuffer = { fg = c.yoru0 },
    CursorLine = { bg = c.yoru2 },
    CursorColumn = { link = 'CursorLine' },
    CursorLineNr = { fg = c.tsuki4 },
    LineNr = { fg = c.kuroiGray },
    SignColumn = { fg = c.tsuki4 },
    ColorColumn = { bg = c.yoru2 },
    WinSeparator = { fg = c.yoru3 },
    VertSplit = { link = 'WinSeparator' },
    NonText = { fg = c.kuroiGray },
    Whitespace = { fg = c.kuroiGray },
    SpecialKey = { fg = c.sangoRed },
    Conceal = { fg = c.tsuki1 },
    Cursor = { fg = c.yoru0, bg = c.tsuki3 },
    vCursor = { link = 'Cursor' },
    iCursor = { link = 'Cursor' },
    lCursor = { link = 'Cursor' },
    CursorIM = { link = 'Cursor' },
    CursorWord = { underline = true },
    Folded = { fg = c.kairoMagenta, bg = c.yoru3 },
    FoldColumn = { fg = c.tsuki0 },

    -- Selection and search.
    Visual = { fg = c.tsuki3, bg = c.kuroiGray },
    VisualNOS = { link = 'Visual' },
    Search = { fg = c.kairoYellow, bg = c.kuroiBlack },
    IncSearch = { fg = c.kairoYellow, bg = c.kuroiYellow },
    CurSearch = { fg = c.yoru0, bg = c.sangoYellow },
    Substitute = { fg = c.kairoGreen, bg = c.kuroiGreen },
    MCursor = { fg = c.yoru0, bg = c.kairoMagenta, bold = true },
    MCursorVisual = { fg = c.tsuki4, bg = c.kuroiRed },
    MatchParen = { fg = c.tsuki4, bg = c.kuroiGray, bold = true },
    YankHighlight = { link = 'Visual' },

    -- Traditional syntax: keep Yorumi's distinct syntax roles.
    Comment = { fg = c.tsuki0 },
    Constant = { fg = c.sangoOrange },
    String = { fg = c.kairoGreen },
    Character = { fg = c.sangoGreen },
    Number = { fg = c.sangoMagenta },
    Float = { link = 'Number' },
    Boolean = { fg = c.sangoOrange, bold = true },
    Identifier = { fg = c.sangoYellow },
    Variable = { fg = c.tsuki3 },
    Function = { fg = c.sangoBlue },
    Statement = { fg = c.kairoMagenta },
    Conditional = { link = 'Statement' },
    Repeat = { link = 'Statement' },
    Label = { link = 'Statement' },
    Operator = { fg = c.sangoYellow },
    Keyword = { fg = c.sangoViolet },
    Exception = { fg = c.sangoRed },
    PreProc = { fg = c.sangoViolet },
    Include = { link = 'PreProc' },
    PreCondit = { link = 'PreProc' },
    Define = { fg = c.sangoRed },
    Macro = { link = 'Define' },
    Type = { fg = c.sangoCyan },
    StorageClass = { link = 'Type' },
    Structure = { link = 'Type' },
    Typedef = { link = 'Type' },
    Special = { fg = c.sangoBlue },
    SpecialChar = { link = 'Special' },
    SpecialComment = { link = 'Comment' },
    Debug = { link = 'Special' },
    Tag = { link = 'Special' },
    Delimiter = { fg = c.tsuki1 },
    Underlined = { fg = c.kairoBlue, underline = true },
    Bold = { bold = true },
    Italic = { italic = true },
    Ignore = { link = 'NonText' },
    Error = { fg = c.sangoRed },
    Todo = { fg = c.kairoYellow, bg = c.kuroiYellow, bold = true },
    Done = { fg = c.kairoGreen, bold = true, italic = true },

    -- Preserve this config's unobtrusive statusline and winbar.
    StatusLine = { fg = c.tsuki3, bg = 'NONE' },
    StatusLineNC = { fg = c.tsuki0, bg = 'NONE' },
    WinBar = { fg = c.tsuki2, bg = 'NONE' },
    WinBarNC = { fg = c.tsuki0, bg = 'NONE' },
    TabLineTop = { fg = c.tsuki0 },
    TabLine = { fg = c.tsuki0 },
    TabLineSel = { fg = c.kairoBlue, bg = c.yoru2, bold = true },
    TabLineFill = { bg = 'NONE' },
    StatusLineMode = { fg = c.tsuki3 },
    StatusLineFileInfo = { fg = c.tsuki3 },
    StatusLineReadOnly = { fg = c.sangoRed, bold = true },
    StatusLineBranch = { fg = c.sangoViolet },
    StatusLineLsp = { fg = c.tsuki0 },
    StatusLineFilesize = { fg = c.tsuki0 },
    StatusLineFileType = { fg = c.tsuki0 },
    StatusLineEncoding = { fg = c.tsuki0 },
    StatusLineLnum = { fg = c.tsuki3 },

    -- Floats, completion, messages and quickfix.
    NormalFloat = { fg = c.tsuki3 },
    FloatWin = { link = 'NormalFloat' },
    FloatBorder = { fg = c.tsuki2 },
    FloatTitle = { fg = c.tsuki2 },
    FloatFooter = { link = 'FloatTitle' },
    Pmenu = { fg = c.tsuki3 },
    PmenuSel = { fg = c.tsuki3, bg = c.yoru2, bold = true },
    PmenuKind = { fg = c.tsuki2 },
    PmenuKindSel = { link = 'PmenuSel' },
    PmenuExtra = { link = 'PmenuKind' },
    PmenuExtraSel = { link = 'PmenuSel' },
    PmenuSbar = { bg = 'NONE' },
    PmenuThumb = { bg = c.kuroiGray },
    PmenuBorder = { fg = c.tsuki1 },
    WildMenu = { link = 'PmenuSel' },
    Directory = { fg = c.kairoBlue },
    Title = { fg = c.sangoMagenta, bold = true },
    ErrorMsg = { fg = c.kairoRed },
    WarningMsg = { fg = c.sangoYellow },
    MoreMsg = { fg = c.sangoBlue },
    Question = { link = 'MoreMsg' },
    ModeMsg = { fg = c.tsuki3, bold = true },
    MsgArea = { fg = c.tsuki2 },
    MsgSeparator = { bg = 'NONE' },
    QuickFixLine = { bg = c.yoru3 },
    qfFileName = { link = 'Directory' },
    qfLineNr = { link = 'LineNr' },
    qfSeparator = { fg = c.yoru3 },
    qfText = { link = 'Normal' },

    -- Diff and Git.
    DiffAdd = { fg = c.kairoGreen, bg = c.kuroiGreen },
    DiffDelete = { fg = c.kairoRed, bg = c.kuroiRed },
    DiffChange = { fg = c.kairoYellow, bg = c.kuroiYellow },
    DiffText = { fg = c.yoru0, bg = c.kairoYellow },
    diffAdded = { fg = c.kairoGreen },
    diffRemoved = { fg = c.kairoRed },
    diffChanged = { fg = c.sangoYellow },
    diffOldFile = { fg = c.sangoRed },
    diffNewFile = { fg = c.sangoGreen },
    diffFile = { link = 'Directory' },
    diffLine = { fg = c.kairoBlue },
    diffIndexLine = { link = 'diffChanged' },
    gitcommitSelectedFile = { link = 'diffAdded' },
    gitcommitDiscardedFile = { link = 'diffRemoved' },
    GitSignsAdd = { fg = c.umiGreen },
    GitSignsChange = { fg = c.kairoYellow },
    GitSignsDelete = { fg = c.kairoRed },
    GitSignsChangedelete = { fg = c.sangoViolet },
    GitSignsTopdelete = { link = 'GitSignsDelete' },
    GitSignsUntracked = { fg = c.umiCyan },
    GitSignsAddLn = { link = 'DiffAdd' },
    GitSignsChangeLn = { link = 'DiffChange' },
    GitSignsDeleteLn = { link = 'DiffDelete' },
    GitSignsCurrentLineBlame = { fg = c.tsuki0 },

    -- LSP references and hints.
    LspReferenceText = { bg = c.yoru3 },
    LspReferenceRead = { link = 'LspReferenceText' },
    LspReferenceWrite = { bg = c.yoru3, underline = true },
    LspReferenceTarget = { link = 'LspReferenceText' },
    LspCodeLens = { fg = c.tsuki0 },
    LspCodeLensSeparator = { link = 'LspCodeLens' },
    LspInlayHint = { fg = c.tsuki0, italic = true },
    LspSignatureActiveParameter = { fg = c.sangoYellow, bold = true },
    DiagnosticDeprecated = { strikethrough = true },
    DiagnosticUnnecessary = { fg = c.tsuki0 },

    -- Custom UI and plugin integration.
    IndentLine = { fg = c.yoru3 },
    IndentLineCurrent = { fg = c.tsuki0 },
    RainbowBracket1 = { fg = c.sangoViolet },
    RainbowBracket2 = { fg = c.sangoBlue },
    RainbowBracket3 = { fg = c.sangoCyan },
    RainbowBracket4 = { fg = c.kairoGreen },
    RainbowBracket5 = { fg = c.sangoYellow },
    RainbowBracket6 = { fg = c.sangoMagenta },
    BlinkCmpMenu = { link = 'Pmenu' },
    BlinkCmpMenuBorder = { link = 'PmenuBorder' },
    BlinkCmpMenuSelection = { link = 'PmenuSel' },
    BlinkCmpDoc = { link = 'NormalFloat' },
    BlinkCmpDocBorder = { link = 'FloatBorder' },
    BlinkCmpSignatureHelp = { link = 'NormalFloat' },
    BlinkCmpSignatureHelpBorder = { link = 'FloatBorder' },
    BlinkCmpSignatureHelpActiveParameter = { link = 'LspSignatureActiveParameter' },
    BlinkCmpLabel = { fg = c.tsuki3 },
    BlinkCmpLabelMatch = { fg = c.kairoBlue, bold = true },
    BlinkCmpLabelDeprecated = { fg = c.tsuki0, strikethrough = true },
    BlinkCmpLabelDetail = { fg = c.tsuki1 },
    BlinkCmpLabelDescription = { fg = c.tsuki1 },
    BlinkCmpKind = { fg = c.sangoCyan },
    BlinkCmpGhostText = { link = 'Comment' },
    SnippetTabstop = {}, -- Keep native snippet placeholders unobtrusive.
    SnippetTabstopActive = {},
    DashboardHeader = { fg = c.kairoBlue },
    ModeLineFileName = { fg = c.tsuki0, bold = true },
    LspSagaWinbarWord = { fg = c.tsuki3 },
    LspSagaWinbarSep = { fg = c.sangoCyan },
    LspSagaWinbarFile = { fg = c.tsuki2 },
    LspSagaWinbarFolder = { fg = c.kairoBlue },
    LspSagaCodeActionBorder = { link = 'FloatBorder' },
    LspSagaCodeActionTitle = { link = 'Title' },
    LspSagaCodeActionContent = { fg = c.kairoGreen },
    LspSagaLspFinderBorder = { link = 'FloatBorder' },
    LspSagaDefPreviewBorder = { link = 'FloatBorder' },
    LspSagaHoverBorder = { link = 'FloatBorder' },
    LspSagaRenameBorder = { link = 'FloatBorder' },
    LspSagaDiagnosticBorder = { link = 'FloatBorder' },
    LspSagaDiagnosticSource = { fg = c.sangoOrange },
    LspSagaDiagnosticHeader = { fg = c.kairoGreen },
    LspSagaSignatureHelpBorder = { link = 'FloatBorder' },

    -- Treesitter overrides from Yorumi.
    ['@variable'] = { fg = c.tsuki3 },
    ['@variable.builtin'] = { fg = c.sangoRed },
    ['@variable.parameter'] = { fg = c.tsuki2 },
    ['@variable.member'] = { fg = c.sangoYellow },
    ['@string.documentation'] = { link = 'Comment' },
    ['@string.regexp'] = { fg = c.sangoRed },
    ['@string.regex'] = { link = '@string.regexp' },
    ['@string.escape'] = { fg = c.sangoRed, bold = true },
    ['@string.special.symbol'] = { fg = c.sangoYellow },
    ['@string.special.url'] = { fg = c.sangoCyan, underline = true },
    ['@attribute'] = { link = 'Constant' },
    ['@constructor'] = { link = 'Function' },
    ['@constructor.lua'] = { fg = c.kairoMagenta },
    ['@keyword.operator'] = { fg = c.sangoYellow, bold = true },
    ['@keyword.import'] = { fg = c.sangoViolet },
    ['@keyword.return'] = { fg = c.sangoRed },
    ['@keyword.exception'] = { fg = c.kairoRed },
    ['@keyword.conditional'] = { link = 'Conditional' },
    ['@keyword.repeat'] = { link = 'Repeat' },
    ['@keyword.directive'] = { link = 'PreProc' },
    ['@keyword.directive.define'] = { link = 'Define' },
    ['@punctuation.delimiter'] = { fg = c.tsuki2 },
    ['@punctuation.bracket'] = { fg = c.tsuki2 },
    ['@punctuation.special'] = { fg = c.sangoCyan },
    ['@comment.error'] = { fg = c.tsuki3, bg = c.kuroiRed, bold = true },
    ['@comment.warning'] = { fg = c.tsuki3, bg = c.kuroiYellow, bold = true },
    ['@comment.todo'] = { link = 'Todo' },
    ['@comment.note'] = { fg = c.kairoYellow, bold = true },
    ['@markup.strong'] = { bold = true },
    ['@markup.italic'] = { italic = true },
    ['@markup.strikethrough'] = { strikethrough = true },
    ['@markup.underline'] = { underline = true },
    ['@markup.heading'] = { link = 'Function' },
    ['@markup.quote'] = { link = '@variable.parameter' },
    ['@markup.math'] = { link = 'Constant' },
    ['@markup.link'] = { link = 'Underlined' },
    ['@markup.link.label'] = { link = '@markup.link' },
    ['@markup.link.url'] = { link = '@string.special.url' },
    ['@markup.raw'] = { link = 'String' },
    ['@markup.list.checked'] = { fg = c.kairoGreen },
    ['@markup.list.unchecked'] = { fg = c.tsuki1 },
    ['@diff.plus'] = { fg = c.sangoGreen },
    ['@diff.minus'] = { fg = c.sangoRed },
    ['@diff.delta'] = { fg = c.sangoYellow },
    ['@tag'] = { link = 'Keyword' },
    ['@tag.attribute'] = { fg = c.sangoOrange },
    ['@tag.delimiter'] = { fg = c.tsuki1 },
  }

  -- Explicit base captures also support custom queries and LSP semantic tokens.
  local captures = {
    comment = 'Comment',
    constant = 'Constant',
    ['constant.builtin'] = 'Constant',
    ['constant.macro'] = 'Macro',
    module = 'Structure',
    label = 'Label',
    string = 'String',
    character = 'Character',
    boolean = 'Boolean',
    number = 'Number',
    ['number.float'] = 'Float',
    type = 'Type',
    ['type.builtin'] = 'Type',
    ['type.definition'] = 'Typedef',
    ['type.qualifier'] = 'Type',
    property = '@variable.member',
    parameter = '@variable.parameter',
    ['function'] = 'Function',
    ['function.builtin'] = 'Function',
    ['function.call'] = 'Function',
    ['function.macro'] = 'Macro',
    ['function.method'] = 'Function',
    ['function.method.call'] = 'Function',
    method = 'Function',
    operator = 'Operator',
    keyword = 'Keyword',
  }
  for capture, target in pairs(captures) do
    groups['@' .. capture] = { link = target }
  end

  local semantic = {
    class = '@type',
    comment = '@comment',
    decorator = '@attribute',
    enum = '@type',
    enumMember = '@constant',
    event = '@type',
    ['function'] = '@function',
    interface = '@type',
    keyword = '@keyword',
    macro = 'Macro',
    method = '@function.method',
    modifier = '@type.qualifier',
    namespace = '@module',
    number = '@number',
    operator = '@operator',
    parameter = '@variable.parameter',
    property = '@variable.member',
    regexp = '@string.regexp',
    string = '@string',
    struct = '@type',
    type = '@type',
    typeParameter = '@type.definition',
    variable = '@variable',
  }
  for token, target in pairs(semantic) do
    groups['@lsp.type.' .. token] = { link = target }
  end
  groups['@lsp.mod.readonly'] = { link = 'Constant' }
  groups['@lsp.mod.deprecated'] = { link = 'DiagnosticDeprecated' }

  local diagnostics = {
    Error = c.sangoRed,
    Warn = c.sangoYellow,
    Info = c.kairoBlue,
    Hint = c.sangoCyan,
    Ok = c.kairoGreen,
  }
  for severity, color in pairs(diagnostics) do
    groups['Diagnostic' .. severity] = { fg = color }
    groups['DiagnosticSign' .. severity] = { fg = color }
    groups['DiagnosticFloating' .. severity] = { fg = color }
    groups['DiagnosticVirtualText' .. severity] = { fg = color, bg = 'NONE' }
    groups['DiagnosticPrefix' .. severity] = { fg = color, bg = c.yoru2 }
    groups['DiagnosticUnderline' .. severity] = { sp = color, undercurl = true }
    -- The handwritten statusline uses uppercase severity names.
    groups['Diagnostic' .. severity:upper()] = { fg = color }
  end

  for group, color in pairs({
    SpellBad = c.sangoRed,
    SpellCap = c.sangoYellow,
    SpellLocal = c.sangoCyan,
    SpellRare = c.sangoViolet,
  }) do
    groups[group] = { sp = color, undercurl = true }
  end

  for kind, target in pairs({
    Method = 'Function',
    Function = 'Function',
    Constructor = '@constructor',
    Field = '@variable.member',
    Variable = '@variable',
    Class = 'Type',
    Interface = 'Type',
    Module = '@module',
    Property = '@property',
    Unit = 'Number',
    Value = 'String',
    Enum = 'Type',
    Keyword = 'Keyword',
    Snippet = 'Special',
    Color = 'Special',
    File = 'Directory',
    Reference = 'Special',
    Folder = 'Directory',
    EnumMember = 'Constant',
    Constant = 'Constant',
    Struct = 'Type',
    Event = 'Type',
    Operator = 'Operator',
    TypeParameter = 'Type',
    Text = 'String',
  }) do
    groups['BlinkCmpKind' .. kind] = { link = target }
  end

  return groups
end

for group, settings in pairs(setcolor()) do
  vim.api.nvim_set_hl(0, group, settings)
end

-- Match terminal buffers to the theme without adding a plugin dependency.
local terminal = {
  c.yoru2,
  c.sangoRed,
  c.sangoGreen,
  c.sangoYellow,
  c.sangoBlue,
  c.sangoMagenta,
  c.sangoCyan,
  c.tsuki2,
  c.tsuki0,
  c.kairoRed,
  c.kairoGreen,
  c.kairoYellow,
  c.kairoBlue,
  c.kairoMagenta,
  c.kairoCyan,
  c.tsuki4,
}
for index, color in ipairs(terminal) do
  vim.g['terminal_color_' .. (index - 1)] = color
end
