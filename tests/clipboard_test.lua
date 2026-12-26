-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

-- The Spoon keeps images under HOME, so it gets another one, and its own sweep keeps that small
local home = (os.getenv("TMPDIR") or "/tmp") .. "/hammerspoon-clipboard-test"
local images = home .. "/Library/Application Support/Hammerspoon/ClipboardHistory"
os.execute("mkdir -p '" .. images .. "'")
local getenv = os.getenv
os.getenv = function(name)
  return name == "HOME" and home or getenv(name)
end

local function read(path)
  local file = io.open(path, "rb")
  if not file then return nil end
  local data = file:read("a")
  file:close()
  return data
end

local stored = {}

-- A Spoon as it is after a reload: nothing in memory, only what was stored
local function setup()
  fake.install({
    fs = {
      attributes = function(path, name)
        local data = read(path)
        if not data then return nil end
        local attributes = { mode = "file", size = #data }
        if name then return attributes[name] end
        return attributes
      end,
      dir = function()
        local pipe = io.popen("ls '" .. images .. "'")
        return pipe:lines()
      end,
    },
    hash = {
      new = function()
        local sum = 0
        local hash = {}
        function hash:append(data)
          for i = 1, #data do
            sum = (sum * 31 + data:byte(i)) % 2 ^ 32
          end
          return self
        end
        function hash:finish()
          return self
        end
        function hash.value()
          return string.format("%08x", math.tointeger(sum))
        end
        return hash
      end,
    },
    settings = {
      get = function(key)
        return stored[key]
      end,
      set = function(key, value)
        stored[key] = value
      end,
    },
    styledtext = { defaultFonts = { menuBar = { name = "font" } } },
  })
  return fake.load("ClipboardHistory")
end

test("clipboard: every kind of entry survives a reload", function()
  stored = {}
  local history = setup():load()
  history:record("text")
  history:recordFiles({ "/a", "/b" })
  history:recordImage("public.png", "png", "PIXELS")
  -- The save that waits behind saveDelay
  fake.advance(history.saveDelay)

  local items = setup():load().items
  equal(#items, 3, "entries")
  equal(read(images .. "/" .. items[1].file), "PIXELS", "image")
  equal(table.concat(items[2].paths, ","), "/a,/b", "files")
  equal(items[3].text, "text", "text")
end)

test("clipboard: a full history drops the oldest entry and its image", function()
  stored = {}
  local history = setup():load()
  history.historySize = 3
  history:recordImage("public.png", "png", "OLD")
  local file = images .. "/" .. history.items[1].file
  for i = 1, 2 do
    history:record("entry " .. i)
  end
  history:saveNow()
  equal(read(file), "OLD", "image of the last entry that fits")
  history:record("entry 3")
  history:saveNow()
  equal(#history.items, 3, "entries")
  equal(history.items[3].text, "entry 1", "oldest entry")
  equal(read(file), nil, "image of the dropped entry")
end)

test("clipboard: a save before start() keeps the stored history", function()
  stored = {}
  local history = setup():load()
  history:record("keep me")
  history:saveNow()
  setup():togglePause()
  equal(#setup():load().items, 1, "entries")
end)

test("clipboard: a damaged entry is skipped", function()
  stored = {
    ["ClipboardHistory.items"] = {
      { kind = "image", file = "../../secret.png", uti = "public.png" },
      { kind = "files", paths = {} },
      { kind = "text", text = 7 },
      "junk",
      { text = "from before images" },
    },
  }
  local items = setup():load().items
  equal(#items, 1, "entries")
  equal(items[1].text, "from before images", "text")
end)
