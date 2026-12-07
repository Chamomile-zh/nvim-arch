return {
  cmd = { "tinymist" },
  filetypes = { "typst" },
  settings = {
    formatterMode = "typstyle", -- format code with the official style on save/format
    exportPdf = "onSave",         -- auto generate/update same-name PDF in the same dir on saving .typ (or "never")
  },
}
