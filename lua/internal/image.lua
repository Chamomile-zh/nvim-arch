local uv = vim.uv or vim.loop

-- Supported MIME types in priority order (prefer lossless PNG when apps expose multiple formats)
local supported_formats = {
  { mime = 'image/png', ext = 'png' },
  { mime = 'image/webp', ext = 'webp' },
  { mime = 'image/jpeg', ext = 'jpg' },
  { mime = 'image/gif', ext = 'gif' },
  { mime = 'image/svg+xml', ext = 'svg' },
}

-- Recognized image extensions when scanning `*.assets` directories
local image_extensions = {
  png = true,
  webp = true,
  jpg = true,
  jpeg = true,
  gif = true,
  svg = true,
}

---Detect the best matching image MIME type in the Wayland clipboard
---@return string? mime, string? ext
local function detect_clipboard_image()
  local output = vim.fn.system('wl-paste --list-types')
  if vim.v.shell_error ~= 0 or output == nil or output == '' then
    return nil, nil
  end

  local available = {}
  for line in output:gmatch('[^\r\n]+') do
    available[vim.trim(line)] = true
  end

  for _, fmt in ipairs(supported_formats) do
    if available[fmt.mime] then
      return fmt.mime, fmt.ext
    end
  end

  return nil, nil
end

---Build the image markup snippet and cursor offset for the current filetype
---@param ft string
---@param rel_path string
---@return string prefix, string suffix
local function format_image_markup(ft, rel_path)
  if ft == 'typst' then
    -- Place cursor inside `caption: []`; for a bare image call, use:
    -- return string.format('#image("%s"', rel_path), ')'
    return string.format('#figure(image("%s"), caption: [', rel_path), '])'
  end

  -- Default to Markdown format and place cursor inside `[]`
  return '![', string.format('](%s)', rel_path)
end

---Resolve a document image path to a normalized absolute filesystem path
---@param rel_path string
---@param buf_dir? string
---@return string?
local function resolve_local_path(rel_path, buf_dir)
  if not rel_path or rel_path == '' or rel_path:match('^https?://') then
    return nil
  end

  if rel_path:sub(1, 1) == '/' then
    if vim.fn.filereadable(rel_path) == 1 then
      return vim.fs.normalize(rel_path)
    end
    return vim.fs.normalize(vim.fn.getcwd() .. rel_path)
  end

  local base_dir = buf_dir or vim.fn.expand('%:p:h')
  return vim.fs.normalize(base_dir .. '/' .. rel_path)
end

---Paste an image from the Wayland clipboard into `<filename>_assets/` and insert markup
local function paste()
  local filename = vim.fn.expand('%:t:r')
  if filename == '' then
    vim.notify('Please save the current buffer first.', vim.log.levels.WARN)
    return
  end

  local mime, ext = detect_clipboard_image()
  if not mime or not ext then
    vim.notify('No supported image found in clipboard!', vim.log.levels.WARN)
    return
  end

  local default_name = os.date('%Y%m%d_%H%M%S')
  local raw_input = vim.fn.input({
    prompt = string.format('Enter image name (default: %s): ', default_name),
    cancelreturn = '__CANCEL__',
  })

  if raw_input == '__CANCEL__' then
    vim.notify('Image paste canceled.', vim.log.levels.INFO)
    return
  end

  local imagename = vim.trim(raw_input)
  if imagename == '' then
    imagename = default_name
  else
    -- Strip redundant extension if the user typed it manually (e.g., "diagram.png")
    imagename = imagename:gsub('%.' .. ext .. '$', '')
  end

  -- Resolve target directory `<filename>_assets/` alongside the current file
  local asset_dir_name = filename .. '.assets'
  local dir_path = vim.fn.expand('%:p:h') .. '/' .. asset_dir_name
  if vim.fn.isdirectory(dir_path) == 0 then
    vim.fn.mkdir(dir_path, 'p')
  end

  local file_path = string.format('%s/%s.%s', dir_path, imagename, ext)
  local cmd = string.format('wl-paste --type %s > %s', vim.fn.shellescape(mime), vim.fn.shellescape(file_path))
  vim.fn.system(cmd)

  if vim.v.shell_error ~= 0 then
    vim.notify('Failed to save image from clipboard.', vim.log.levels.ERROR)
    return
  end

  local rel_path = string.format('./%s/%s.%s', asset_dir_name, imagename, ext)
  local prefix, suffix = format_image_markup(vim.bo.filetype, rel_path)

  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local line = vim.api.nvim_get_current_line()
  local line_before = string.sub(line, 1, col)
  local line_end = string.sub(line, col + 1)

  vim.api.nvim_set_current_line(line_before .. prefix .. suffix .. line_end)

  -- Move cursor between the brackets and enter Insert mode
  vim.api.nvim_win_set_cursor(0, { row, col + #prefix })
  vim.cmd('startinsert')
end

---Find an image markup span and its path on the given line (preferring the match under `col1`)
---@param line string
---@param col1 integer 1-indexed cursor column
---@return integer? start_col, integer? end_col, string? rel_path
local function find_image_on_line(line, col1)
  local patterns = {
    {
      pat = '#figure%s*(%b())',
      extract = function(inner)
        return inner:match('image%s*%(%s*"([^"]+)"')
      end,
    },
    {
      pat = '#image%s*(%b())',
      extract = function(inner)
        return inner:match('^%(%s*"([^"]+)"')
      end,
    },
    {
      pat = '!%b[]%s*(%b())',
      extract = function(inner)
        local body = vim.trim(inner:sub(2, -2))
        return body:match('^<([^>]+)>') or body:match('^([^%s]+)')
      end,
    },
  }

  local matches = {}
  for _, rule in ipairs(patterns) do
    local init = 1
    while init <= #line do
      local s, e, inner = line:find(rule.pat, init)
      if not s then
        break
      end
      local path = rule.extract(inner)
      if path and path ~= '' then
        table.insert(matches, { s = s, e = e, path = path })
      end
      init = e + 1
    end
  end

  if #matches == 0 then
    return nil, nil, nil
  end

  table.sort(matches, function(a, b)
    return a.s < b.s
  end)

  -- Prefer the match containing the cursor; fall back to the first match on the line
  for _, m in ipairs(matches) do
    if col1 >= m.s and col1 <= m.e then
      return m.s, m.e, m.path
    end
  end

  return matches[1].s, matches[1].e, matches[1].path
end

---Delete the image markup on the current line and optionally remove the local image file
local function delete()
  local row, col0 = unpack(vim.api.nvim_win_get_cursor(0))
  local line = vim.api.nvim_get_current_line()
  local s, e, rel_path = find_image_on_line(line, col0 + 1)

  if not s or not rel_path then
    vim.notify('No Typst or Markdown image found on the current line.', vim.log.levels.WARN)
    return
  end

  local abs_path = resolve_local_path(rel_path)
  local file_exists = abs_path ~= nil and vim.fn.filereadable(abs_path) == 1

  local prompt
  if not abs_path then
    prompt = string.format('Remove remote image markup (%s)?', rel_path)
  elseif file_exists then
    prompt = string.format('Delete image markup and local file?\n%s', abs_path)
  else
    prompt = string.format('Local file not found on disk. Remove image markup anyway?\n%s', abs_path)
  end

  -- Default to 3 (Cancel) so pressing <CR> accidentally will not delete files
  local choice = vim.fn.confirm(prompt, '&Yes (markup + file)\n&Markup only\n&Cancel', 3)
  if choice == 0 or choice == 3 then
    vim.notify('Image deletion canceled.', vim.log.levels.INFO)
    return
  end

  -- Remove markup from the buffer (delete the entire line if nothing else remains on it)
  local new_line = line:sub(1, s - 1) .. line:sub(e + 1)
  if vim.trim(new_line) == '' then
    vim.api.nvim_buf_set_lines(0, row - 1, row, false, {})
  else
    vim.api.nvim_set_current_line(new_line)
  end

  if choice == 1 and abs_path then
    if file_exists then
      local ok, err = os.remove(abs_path)
      if ok then
        vim.notify('Deleted image markup and file: ' .. rel_path, vim.log.levels.INFO)
      else
        vim.notify('Removed markup, but failed to delete file: ' .. tostring(err), vim.log.levels.ERROR)
      end
    else
      vim.notify('Removed image markup (local file was already missing).', vim.log.levels.WARN)
    end
  else
    vim.notify('Removed image markup only.', vim.log.levels.INFO)
  end
end

---Collect normalized absolute paths of all images referenced in the current buffer
---@param buf_dir string
---@return table<string, boolean>
local function collect_referenced_images(buf_dir)
  local content = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
  local referenced = {}

  local function add_ref(raw_path)
    local abs = resolve_local_path(raw_path, buf_dir)
    if abs then
      referenced[abs] = true
    end
  end

  -- Match Typst `image("...")` calls (including multi-line `#figure(image(...))` blocks)
  for path in content:gmatch('image%s*%(%s*"([^"]+)"') do
    add_ref(path)
  end

  -- Match Markdown `![alt](path)` links (supporting `<path with spaces>` and optional titles)
  for inner in content:gmatch('!%b[]%s*(%b())') do
    local body = vim.trim(inner:sub(2, -2))
    local path = body:match('^<([^>]+)>') or body:match('^([^%s]+)')
    if path then
      add_ref(path)
    end
  end

  return referenced
end

---Scan `<filename>_assets/` and delete unreferenced image files after confirmation
local function clean_unused()
  local filename = vim.fn.expand('%:t:r')
  if filename == '' then
    vim.notify('Please save the current buffer first.', vim.log.levels.WARN)
    return
  end

  local buf_dir = vim.fn.expand('%:p:h')
  local asset_dir_name = filename .. '.assets'
  local dir_path = vim.fs.normalize(buf_dir .. '/' .. asset_dir_name)

  if vim.fn.isdirectory(dir_path) == 0 then
    vim.notify(string.format('Assets directory not found: %s/', asset_dir_name), vim.log.levels.INFO)
    return
  end

  local handle = uv.fs_scandir(dir_path)
  if not handle then
    vim.notify('Failed to read assets directory: ' .. dir_path, vim.log.levels.ERROR)
    return
  end

  local referenced = collect_referenced_images(buf_dir)
  local unused = {}

  while true do
    local name, ftype = uv.fs_scandir_next(handle)
    if not name then
      break
    end

    local abs_file = vim.fs.normalize(dir_path .. '/' .. name)
    if not ftype then
      local stat = uv.fs_stat(abs_file)
      ftype = stat and stat.type or nil
    end

    if ftype == 'file' then
      local ext = name:match('%.([^%.]+)$')
      if ext and image_extensions[ext:lower()] and not referenced[abs_file] then
        table.insert(unused, { name = name, abs_path = abs_file })
      end
    end
  end

  if #unused == 0 then
    vim.notify(string.format('No unused images found in %s/.', asset_dir_name), vim.log.levels.INFO)
    return
  end

  table.sort(unused, function(a, b)
    return a.name < b.name
  end)

  -- Preview up to 15 filenames in the confirmation prompt
  local preview_limit = 15
  local display_lines = {}
  for i = 1, math.min(#unused, preview_limit) do
    table.insert(display_lines, '  - ' .. unused[i].name)
  end
  if #unused > preview_limit then
    table.insert(display_lines, string.format('  ... and %d more', #unused - preview_limit))
  end

  local prompt = string.format(
    'Delete %d unused image(s) from %s/?\n%s',
    #unused,
    asset_dir_name,
    table.concat(display_lines, '\n')
  )

  -- Default to 2 (Cancel) to prevent accidental deletion
  local choice = vim.fn.confirm(prompt, '&Delete all\n&Cancel', 2)
  if choice ~= 1 then
    vim.notify('Cleanup canceled.', vim.log.levels.INFO)
    return
  end

  local deleted, failed = 0, 0
  for _, item in ipairs(unused) do
    if os.remove(item.abs_path) then
      deleted = deleted + 1
    else
      failed = failed + 1
    end
  end

  -- Remove the assets directory itself if it is now completely empty
  uv.fs_rmdir(dir_path)

  if failed == 0 then
    vim.notify(string.format('Cleaned %d unused image(s) from %s/.', deleted, asset_dir_name), vim.log.levels.INFO)
  else
    vim.notify(
      string.format('Cleaned %d image(s), failed to delete %d file(s).', deleted, failed),
      vim.log.levels.WARN
    )
  end
end

return {
  paste = paste,
  delete = delete,
  clean_unused = clean_unused,
}
