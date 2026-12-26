-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

local front, clicks

local function window(id, appName)
  local win, app = {}, {}
  function app.findMenuItem()
    return { ticked = true }
  end
  function app.isFrontmost()
    return front == win
  end
  function app.name()
    return appName
  end
  function app.selectMenuItem()
    clicks[#clicks + 1] = appName .. (front == win and " in front" or " behind")
    return true
  end
  function win.application()
    return app
  end
  function win.becomeMain() end
  function win.focus()
    front = win
  end
  function win.id()
    return id
  end
  function win.isFullScreen()
    return false
  end
  function win.isVisible()
    return true
  end
  return win
end

local function setup()
  clicks = {}
  fake.install({
    spaces = {
      focusedSpace = function()
        return 1
      end,
      windowSpaces = function()
        return { 1 }
      end,
    },
    styledtext = { defaultFonts = { menuBar = { name = "font" } } },
    window = {
      focusedWindow = function()
        return front
      end,
    },
  })
  return fake.load("PinnedWindows")
end

test("pinned: Unpin All clicks each app in front and gives the focus back", function()
  local pinned = setup()
  local editor = window(9, "Editor")
  front = editor
  for i, name in ipairs({ "Player", "Notes" }) do
    local float = { path = { "Window", "Float on Top" }, title = "Float on Top", on = true, enabledByUs = true }
    pinned.pinned[i] = { id = i, win = window(i, name), order = i, appName = name, nativeFloat = float }
    pinned.pinnedCount = i
  end
  pinned:unpinAll()
  fake.advance(5)
  table.sort(clicks)
  equal(table.concat(clicks, ", "), "Notes in front, Player in front", "clicks")
  equal(front, editor, "focused window")
end)

test("pinned: only a whole menu title counts as a float option", function()
  local pinned = setup()
  local function find(title)
    local app = {
      getMenuItems = function(_, done)
        done({ { AXTitle = "Window", AXChildren = { { { AXTitle = title } } } } })
      end,
    }
    local found
    pinned:findFloatMenuItem(app, function(item)
      found = item
    end)
    return found ~= nil
  end
  equal(find("Always on Top"), true, "the option")
  equal(find("Keep a window always on top - Stack Exchange"), false, "a page in the History menu")
end)

test("pinned: a float option that could not be clicked keeps its state", function()
  local pinned = setup()
  local win = window(1, "Player")
  front = win
  local float = { path = { "Window", "Float on Top" }, title = "Float on Top", on = true }
  local entry = { id = 1, win = win, appName = "Player", nativeFloat = float }
  local function click()
    pinned:pinSubmenu(entry)[4].fn()
    fake.advance(5)
  end
  click()
  equal(float.on, false, "state after a click")
  win.application().selectMenuItem = function() end
  click()
  equal(float.on, false, "state after a failed click")
end)
