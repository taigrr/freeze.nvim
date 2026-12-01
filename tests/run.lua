package.path = table.concat({
  "./lua/?.lua",
  "./lua/?/init.lua",
  package.path,
}, ";")

local function assert_eq(actual, expected, message)
  if actual ~= expected then
    error(
      (message or "assertion failed")
        .. ": expected "
        .. vim.inspect(expected)
        .. ", got "
        .. vim.inspect(actual)
    )
  end
end

local function assert_truthy(value, message)
  if not value then
    error(message or "expected truthy value")
  end
end

local results = {}
local function test(name, fn)
  table.insert(results, { name = name, fn = fn })
end

local function reset_module()
  package.loaded["freeze"] = nil
  package.loaded["freeze.init"] = nil
  return require("freeze")
end

local function stub_pipe()
  return {
    read_stop = function() end,
    close = function() end,
    write = function(_, _, cb)
      if cb then
        cb()
      end
    end,
    shutdown = function(_, cb)
      if cb then
        cb()
      end
    end,
  }
end

test("freeze creates missing output directory before spawning freeze", function()
  local tmp = vim.fn.tempname()
  local target_dir = tmp .. "/nested/screens"
  local target_file = target_dir .. "/shot.png"
  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local spawn_calls = {}
  local closed_handles = 0

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {
        close = function()
          closed_handles = closed_handles + 1
        end,
      }
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = target_dir, filename = "shot.png" })
  freeze.freeze(1, 1)
  vim.wait(50)

  assert_eq(vim.fn.isdirectory(target_dir), 1, "output directory should exist")
  assert_eq(#spawn_calls, 1, "freeze should spawn once")
  assert_eq(closed_handles, 1, "freeze process handle should close")
  assert_eq(spawn_calls[1].cmd, "freeze")
  assert_truthy(
    vim.tbl_contains(spawn_calls[1].opts.args, target_file),
    "output path should be passed to freeze"
  )
  assert_eq(#notifications, 1, "should notify once on success")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("freeze aborts when output directory creation fails", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  local blocked_parent = tmp .. "/blocked"
  local target_dir = blocked_parent .. "/nested"
  local target_file = target_dir .. "/shot.png"
  vim.fn.writefile({ "not a directory" }, blocked_parent)

  local original_uv = vim.uv
  local original_notify = vim.notify
  local notifications = {}
  local spawn_calls = {}

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  local original_executable = vim.fn.executable
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {}
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = target_dir, filename = "shot.png" })
  freeze.freeze(1, 1)
  vim.wait(20)

  assert_eq(vim.fn.isdirectory(target_dir), 0, "nested target directory should not exist")
  assert_eq(#spawn_calls, 0, "freeze should not spawn when mkdir fails")
  assert_eq(#notifications, 1, "should notify about mkdir failure")
  assert_truthy(
    notifications[1].msg:find(target_file:match("(.+)/[^/]+$"), 1, true),
    "error should mention directory"
  )

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("freeze aborts before creating output directory when binary is missing", function()
  local tmp = vim.fn.tempname()
  local target_dir = tmp .. "/missing/freeze"

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local spawn_calls = {}

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 0
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {}
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = target_dir, filename = "shot.png" })
  freeze.freeze(1, 1)
  vim.wait(20)

  assert_eq(vim.fn.isdirectory(target_dir), 0, "output directory should not be created")
  assert_eq(#spawn_calls, 0, "freeze should not spawn when executable is missing")
  assert_eq(#notifications, 1, "should notify about missing executable")
  assert_truthy(
    notifications[1].msg:find("freeze executable not found", 1, true),
    "error should mention missing executable"
  )

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("setup can be called multiple times", function()
  local freeze = reset_module()

  freeze.setup({ filename = "first.png" })
  local ok, err = pcall(freeze.setup, { filename = "second.png" })

  assert_truthy(ok, "setup should be idempotent: " .. tostring(err))
end)

test("repeated setup refreshes command behavior and config", function()
  local tmp = vim.fn.tempname()
  local first_dir = tmp .. "/first"
  local second_dir = tmp .. "/second"
  local first_file = first_dir .. "/first.png"
  local second_file = second_dir .. "/second.png"
  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local spawn_calls = {}

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {}
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = first_dir, filename = "first.png" })
  freeze.setup({ output = second_dir, filename = "second.png" })
  vim.cmd("Freeze")
  vim.wait(50)

  assert_eq(#spawn_calls, 1, "Freeze command should run once")
  assert_truthy(
    vim.tbl_contains(spawn_calls[1].opts.args, second_file),
    "Freeze command should use refreshed config"
  )
  assert_truthy(
    not vim.tbl_contains(spawn_calls[1].opts.args, first_file),
    "Freeze command should not keep stale config"
  )
  assert_eq(#notifications, 1, "should notify once on success")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("setup falls back to default filename when configured filename is invalid", function()
  local tmp = vim.fn.tempname()
  local default_file = tmp .. "/freeze.png"
  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local spawn_calls = {}

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {}
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "nested/shot.png" })
  freeze.freeze(1, 1)
  vim.wait(50)

  assert_eq(#spawn_calls, 1, "freeze should still spawn with fallback filename")
  assert_truthy(
    vim.tbl_contains(spawn_calls[1].opts.args, default_file),
    "output path should use fallback filename"
  )
  assert_eq(#notifications, 2, "should warn, then notify on success")
  assert_truthy(
    notifications[1].msg:find("Invalid filename", 1, true),
    "first notification should describe the invalid filename"
  )
  assert_eq(notifications[1].level, vim.log.levels.WARN, "invalid filename should warn")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("clipboard closes wl-copy stdin pipe when spawn fails", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  local out_file = tmp .. "/shot.png"
  vim.fn.writefile({ "fake png bytes" }, out_file)

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local original_has = vim.fn.has
  local spawn_calls = {}
  local wl_stdin

  vim.notify = function() end
  vim.fn.has = function(feature)
    if feature == "mac" or feature == "wsl" then
      return 0
    end
    return original_has(feature)
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" or bin == "wl-copy" then
      return 1
    end
    if bin == "xclip" or bin == "xsel" then
      return 0
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      local pipe = stub_pipe()
      pipe.closed = 0
      pipe.close = function()
        pipe.closed = pipe.closed + 1
      end
      return pipe
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      if cmd == "wl-copy" then
        wl_stdin = opts.stdio[1]
        return nil
      end
      cb(0, 0)
      return {
        close = function() end,
      }
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "shot.png", clipboard = true })
  freeze.freeze(1, 1)
  vim.wait(50)

  assert_truthy(wl_stdin, "wl-copy should have been spawned")
  assert_eq(wl_stdin.closed, 1, "wl-copy stdin pipe should close once on spawn failure")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
  vim.fn.has = original_has
end)

test("clipboard uses osascript PNG coercion on macOS", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  local out_file = tmp .. "/shot.png"
  vim.fn.writefile({ "fake png bytes" }, out_file)

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local original_has = vim.fn.has
  local spawn_calls = {}
  local closed_handles = 0

  vim.notify = function() end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.fn.has = function(feature)
    if feature == "mac" then
      return 1
    end
    if feature == "wsl" then
      return 0
    end
    return original_has(feature)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      cb(0, 0)
      return {
        close = function()
          closed_handles = closed_handles + 1
        end,
      }
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "shot.png", clipboard = true })
  freeze.freeze(1, 1)
  vim.wait(50)

  assert_eq(#spawn_calls, 2, "freeze then clipboard should spawn")
  assert_eq(spawn_calls[2].cmd, "osascript", "macOS clipboard should use osascript")
  assert_truthy(
    vim.tbl_contains(spawn_calls[2].opts.args, "-e"),
    "osascript should receive an -e script"
  )
  local script = spawn_calls[2].opts.args[2]
  assert_truthy(script:find("PNGf", 1, true), "clipboard should coerce as PNG, not TIFF")
  assert_eq(closed_handles, 2, "both process handles should close")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
  vim.fn.has = original_has
end)

test("clipboard falls back to xsel when xclip and wl-copy are unavailable", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  local out_file = tmp .. "/shot.png"
  vim.fn.writefile({ "fake png bytes" }, out_file)

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local original_has = vim.fn.has
  local spawn_calls = {}
  local xsel_stdin

  vim.notify = function() end
  vim.fn.has = function(feature)
    if feature == "mac" or feature == "wsl" then
      return 0
    end
    return original_has(feature)
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" or bin == "xsel" then
      return 1
    end
    if bin == "xclip" or bin == "wl-copy" then
      return 0
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      local pipe = stub_pipe()
      pipe.writes = {}
      pipe.closed = 0
      pipe.write = function(_, data, cb)
        table.insert(pipe.writes, data)
        if cb then
          cb()
        end
      end
      pipe.close = function()
        pipe.closed = pipe.closed + 1
      end
      return pipe
    end,
    spawn = function(cmd, opts, cb)
      table.insert(spawn_calls, { cmd = cmd, opts = opts })
      if cmd == "xsel" then
        xsel_stdin = opts.stdio[1]
      end
      cb(0, 0)
      return {
        close = function() end,
      }
    end,
    read_start = function(_, cb)
      cb(nil, nil)
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "shot.png", clipboard = true })
  freeze.freeze(1, 1)
  vim.wait(50)

  assert_eq(#spawn_calls, 2, "freeze then clipboard should spawn")
  assert_eq(spawn_calls[2].cmd, "xsel", "clipboard should fall back to xsel")
  assert_truthy(
    vim.tbl_contains(spawn_calls[2].opts.args, "--clipboard")
      and vim.tbl_contains(spawn_calls[2].opts.args, "--input"),
    "xsel should be invoked with --clipboard --input"
  )
  assert_truthy(
    not vim.tbl_contains(spawn_calls[2].opts.args, "--mime-type"),
    "xsel does not support --mime-type"
  )
  assert_truthy(xsel_stdin, "xsel should receive stdin")
  assert_eq(xsel_stdin.writes[1], "fake png bytes\n", "xsel should receive image bytes")
  assert_eq(xsel_stdin.closed, 1, "xsel stdin pipe should close once")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
  vim.fn.has = original_has
end)

test("freeze reports stderr even when exit fires before pipe drain", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local read_callbacks = {}
  local closed_handles = 0

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(_, _, cb)
      -- Exit BEFORE any pipe data/EOF is delivered (the race being guarded).
      cb(1, 0)
      return {
        close = function()
          closed_handles = closed_handles + 1
        end,
      }
    end,
    read_start = function(pipe, cb)
      table.insert(read_callbacks, { pipe = pipe, cb = cb })
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "shot.png" })
  freeze.freeze(1, 1)
  vim.wait(20)

  -- Deliver stderr and EOF only after the exit callback already ran.
  assert_eq(#read_callbacks, 2, "both pipes should have read_start registered")
  read_callbacks[1].cb(nil, "") -- stdout EOF
  read_callbacks[2].cb(nil, "boom: bad flag\n") -- stderr data
  read_callbacks[2].cb(nil, nil) -- stderr EOF
  read_callbacks[1].cb(nil, nil) -- stdout EOF (defensive)
  vim.wait(50)

  assert_eq(#notifications, 1, "should notify exactly once on failure")
  assert_truthy(
    notifications[1].msg:find("boom: bad flag", 1, true),
    "failure message should include collected stderr"
  )
  assert_eq(closed_handles, 1, "process handle should close once")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

test("freeze reports signal termination as failure even with zero exit code", function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")

  local original_uv = vim.uv
  local original_notify = vim.notify
  local original_executable = vim.fn.executable
  local notifications = {}
  local read_callbacks = {}
  local closed_handles = 0

  vim.notify = function(msg, level, opts)
    table.insert(notifications, { msg = msg, level = level, opts = opts })
  end
  vim.fn.executable = function(bin)
    if bin == "freeze" then
      return 1
    end
    return original_executable(bin)
  end
  vim.uv = {
    new_pipe = function()
      return stub_pipe()
    end,
    spawn = function(_, _, cb)
      -- Exit BEFORE any pipe data/EOF is delivered (the race being guarded).
      cb(0, 15)
      return {
        close = function()
          closed_handles = closed_handles + 1
        end,
      }
    end,
    read_start = function(pipe, cb)
      table.insert(read_callbacks, { pipe = pipe, cb = cb })
    end,
  }

  local freeze = reset_module()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "print('hi')" })
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "lua"

  freeze.setup({ output = tmp, filename = "shot.png" })
  freeze.freeze(1, 1)
  vim.wait(20)

  -- Deliver stderr and EOF only after the exit callback already ran.
  assert_eq(#read_callbacks, 2, "both pipes should have read_start registered")
  read_callbacks[1].cb(nil, "") -- stdout EOF
  read_callbacks[2].cb(nil, "") -- no diagnostics from terminated process
  read_callbacks[2].cb(nil, nil) -- stderr EOF
  read_callbacks[1].cb(nil, nil) -- stdout EOF (defensive)
  vim.wait(50)

  assert_eq(#notifications, 1, "should notify exactly once on failure")
  assert_truthy(
    notifications[1].msg:find("signal 15", 1, true),
    "failure message should include termination signal"
  )
  assert_eq(notifications[1].level, vim.log.levels.ERROR, "signal termination should fail")
  assert_eq(closed_handles, 1, "process handle should close once")

  vim.uv = original_uv
  vim.notify = original_notify
  vim.fn.executable = original_executable
end)

for _, scenario in ipairs({
  { name = "success", code = 0, stdout = "rendered", success = true },
  { name = "stdout fallback", code = 2, stdout = "invalid input", message = "invalid input" },
  { name = "read error", code = 0, read_error = "EIO", message = "freeze failed" },
}) do
  test("freeze waits for both EOFs and exit: " .. scenario.name, function()
    local original_uv = vim.uv
    local original_notify = vim.notify
    local original_executable = vim.fn.executable
    local notifications = {}
    local pipes = {}
    local exit_callback
    local process_closed = 0
    local tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")

    vim.notify = function(msg, level)
      table.insert(notifications, { msg = msg, level = level })
    end
    vim.fn.executable = function(bin)
      return bin == "freeze" and 1 or 0
    end
    vim.uv = {
      new_pipe = function()
        local pipe = stub_pipe()
        pipe.closed = 0
        pipe.stopped = 0
        pipe.close = function()
          pipe.closed = pipe.closed + 1
        end
        pipe.read_stop = function()
          pipe.stopped = pipe.stopped + 1
        end
        table.insert(pipes, pipe)
        return pipe
      end,
      spawn = function(_, _, cb)
        exit_callback = cb
        return {
          close = function()
            process_closed = process_closed + 1
          end,
        }
      end,
      read_start = function(pipe, cb)
        pipe.on_read = cb
      end,
    }

    local ok, err = pcall(function()
      local freeze = reset_module()
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_buf_set_name(buf, tmp .. "/source.lua")
      vim.bo[buf].modified = false
      freeze.setup({ output = tmp })
      freeze.freeze(1, 1)
      assert_eq(#pipes, 2)
      if scenario.stdout then
        pipes[1].on_read(nil, scenario.stdout)
      end
      pipes[1].on_read(nil, nil)
      vim.wait(10)
      assert_eq(#notifications, 0, "one EOF must not finalize")
      assert_eq(process_closed, 0, "process is still running")
      pipes[2].on_read(scenario.read_error, nil)
      vim.wait(10)
      assert_eq(process_closed, 0, "both EOFs must still wait for exit")
      assert_eq(#notifications, scenario.read_error and 1 or 0)
      exit_callback(scenario.code, 0)
      vim.wait(20)
      assert_eq(#notifications, scenario.read_error and 2 or 1)
      local result = notifications[#notifications]
      assert_eq(result.level, scenario.success and vim.log.levels.INFO or vim.log.levels.ERROR)
      assert_truthy(result.msg:find(scenario.message or "Frozen:", 1, true))
      if scenario.read_error then
        assert_eq(notifications[1].msg, "EIO", "read error should be reported")
      end
      assert_eq(process_closed, 1)
      for _, pipe in ipairs(pipes) do
        assert_eq(pipe.closed, 1, "pipe must close exactly once")
        assert_eq(pipe.stopped, 1, "reading must stop at EOF")
      end
      -- A repeated exit event must not repeat notification or cleanup.
      exit_callback(scenario.code, 0)
      vim.wait(10)
      assert_eq(#notifications, scenario.read_error and 2 or 1)
      assert_eq(process_closed, 1)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
    vim.uv = original_uv
    vim.notify = original_notify
    vim.fn.executable = original_executable
    assert_truthy(ok, tostring(err))
  end)
end

for _, case in ipairs(results) do
  local ok, err = pcall(case.fn)
  if not ok then
    io.stderr:write("FAIL: " .. case.name .. "\n" .. tostring(err) .. "\n")
    os.exit(1)
  end
  print("PASS: " .. case.name)
end
