-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
-- A stand-in for Hammerspoon, so that plain Lua can load a Spoon and drive it on a fake clock
local M = {}

-- Answers any field and any call with itself, for the parts a test does not look at
local any = {}
setmetatable(any, {
  __index = function(_, key)
    -- nil for a number, or ipairs() would never end
    if type(key) ~= "number" then return any end
  end,
  __call = function()
    return any
  end,
})
M.any = any

local function contains(list, value)
  for _, item in pairs(list) do
    if item == value then return true end
  end
  return false
end

local function indexOf(list, value)
  for i, item in ipairs(list) do
    if item == value then return i end
  end
end

-- Installs a fresh global `hs`. `parts` replaces whole modules, such as { battery = { ... } }
function M.install(parts)
  local clock, queue = 1000, {}

  local timer = {}
  function timer.secondsSinceEpoch()
    return clock
  end
  function timer.doAfter(delay, fn)
    local job = { at = clock + delay, fn = fn }
    queue[#queue + 1] = job
    return {
      stop = function()
        job.fn = nil
      end,
    }
  end
  timer.doEvery = function()
    return any
  end
  timer.new = timer.doEvery
  timer.delayed = { new = timer.doEvery }

  -- Moves the clock on and fires what falls due, in order
  function M.advance(seconds)
    local target = clock + seconds
    while true do
      local first
      for i, job in ipairs(queue) do
        if job.at <= target and (not first or job.at < queue[first].at) then first = i end
      end
      if not first then break end
      local job = table.remove(queue, first)
      clock = math.max(clock, job.at)
      if job.fn then job.fn() end
    end
    clock = target
  end

  M.errors = {}
  local function logError(...)
    M.errors[#M.errors + 1] = string.format(...)
  end
  local logger = setmetatable({ e = logError, ef = logError }, { __index = any })

  hs = setmetatable({
    accessibilityState = function()
      return true
    end,
    fnutils = {
      contains = contains,
      copy = function(list)
        local out = {}
        for k, v in pairs(list) do
          out[k] = v
        end
        return out
      end,
      indexOf = indexOf,
      partial = function(fn, ...)
        local first = ...
        return function(...)
          return fn(first, ...)
        end
      end,
    },
    logger = {
      new = function()
        return logger
      end,
    },
    processInfo = { processID = 1 },
    settings = { get = function() end, set = function() end },
    timer = timer,
  }, { __index = any })
  for name, part in pairs(parts or {}) do
    hs[name] = part
  end
end

local root = arg[0]:match("^(.*)/tests/[^/]*$") or "."

function M.load(name)
  return dofile(root .. "/Spoons/" .. name .. ".spoon/init.lua")
end

function M.equal(got, want, what)
  if got ~= want then error(string.format("%s: got %s, want %s", what, tostring(got), tostring(want)), 2) end
end

function M.test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  print((ok and "ok    " or "FAIL  ") .. name)
  if not ok then
    print(err)
    os.exit(1)
  end
end

return M
