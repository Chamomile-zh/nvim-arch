local running_commands = {}

local commands = {
  ['c'] = {
    command = {
      'gcc "$filename" -o "$runfile"',
      './"$runfile"',
      'rm -f "$runfile"',
    },
  },
  ['cpp'] = {
    command = {
      'g++ "$filename" -std=c++20 -O2 -g -Wall -o "$runfile"',
      './"$runfile"',
      'rm -rf "$runfile"',
    },
  },
  ['make'] = {
    command = {
      'cd $workspace',
      'make test',
    },
    modus = 'center',
  },
  ['c_lib'] = {
    command = 'gcc -c -fPIC -shared "$filename" -o lib"$runfile".so',
    modus = 'job',
  },
  ['cpp_lib'] = {
    command = 'g++ -c -fPIC -shared "$filename" -o lib"$runfile".so',
    modus = 'job',
  },
  ['c_build'] = {
    command = 'gcc "$filename" -o "$runfile"',
    -- No modus = default float, so gcc syntax errors show up immediately in the small window.
  },

  ['cpp_build'] = {
    command = 'g++ "$filename" -std=c++20 -O2 -g -Wall -o "$runfile"',
  },

  ['go'] = {
    command = 'go run "$filename"',
  },
  ['python'] = {
    command = 'python3 "$filename"',
  },
  ['lua'] = {
    command = 'luajit "$filename"',
  },
  ['sh'] = {
    command = 'bash "$filename"',
  },
  ['html'] = {
    command = 'live-server --browser=' .. vim.g.browser,
    modus = 'job',
  },
  ['markdown'] = {
    command = 'typora "$filename"',
    modus = 'job',
  },
  ['rust'] = {
    command = {
      'rustc "$filename" --edition 2021 -o "$runfile"',
      './"$runfile"',
      'rm -f "$runfile"',
    },
  },

  ['rust_build'] = {
    command = 'rustc "$filename" --edition 2021 -o "$runfile"',
  },
  ['typescript'] = {
    command = 'deno run "$filename"',
  },
  ['zig'] = {
    command = 'zig run $filename', -- for single file
  },
  ['zig_build'] = {
    command = 'zig build',
  },
}

function running_commands.get_commands()
  return commands
end

function running_commands.commands_list()
  return vim.tbl_keys(commands)
end

return running_commands
