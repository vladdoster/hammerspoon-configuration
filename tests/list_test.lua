-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

-- A chooser row carries only a window id, so the windows behind an open chooser must outlive any other read of the list

local app = {
  bundleID = function()
    return "app"
  end,
  isHidden = function()
    return false
  end,
  name = function()
    return "App"
  end,
}

local function window(id)
  return {
    application = function()
      return app
    end,
    id = function()
      return id
    end,
    isFullScreen = function()
      return false
    end,
    isMinimized = function()
      return false
    end,
    isStandard = function()
      return true
    end,
    role = function()
      return "AXWindow"
    end,
    title = function()
      return "w" .. id
    end,
  }
end

-- `windows` is read on every call, so a test can take a window away
local function setup(name, windows)
  local function list()
    return windows
  end
  fake.install({
    fs = { attributes = function() end },
    screen = {
      primaryScreen = function() end,
    },
    spaces = {
      allSpaces = function()
        return { LEFT = { 1, 2 } }
      end,
      focusedSpace = function()
        return 1
      end,
      moveWindowToSpace = function() end,
      spaceType = function()
        return "user"
      end,
      windowSpaces = function()
        return { 2 }
      end,
    },
    styledtext = { defaultFonts = { menuBar = { name = "font" } } },
    window = { allWindows = list, minimizedWindows = list },
  })
  return fake.load(name)
end

test("list: a status read leaves the rows of SummonWindow alone", function()
  local windows = { window(1), window(2) }
  local summon = setup("SummonWindow", windows)
  equal(#summon:choiceList(), 2, "rows")
  windows[2] = nil
  equal(summon:status().summonable, 1, "windows found by status()")
  equal(summon.byId[2] ~= nil, true, "window behind the second row")
end)

test("list: SummonWindow finds an id from candidates()", function()
  local summon, tried = setup("SummonWindow", { window(1) }), nil
  function summon.confirmArrival(_, win)
    tried = win:id()
  end
  summon:candidates()
  summon:summonById(1)
  equal(tried, 1, "window it tried to move")
end)
