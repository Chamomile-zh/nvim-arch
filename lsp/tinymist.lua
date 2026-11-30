return {
  cmd = { "tinymist" },
  filetypes = { "typst" },
  settings = {
    formatterMode = "typstyle", -- 保存或格式化时自动按官方风格排版代码
    exportPdf = "onSave",         -- 每次保存 .typ 时自动在同目录生成/更新同名 PDF（可选 "never"）
  },
}
