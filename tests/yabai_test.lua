-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

local function screen(uuid)
  return {
    frame = function()
      return { x = 0, y = 0, w = 1600, h = 1000 }
    end,
    getUUID = function()
      return uuid
    end,
    name = function()
      return uuid
    end,
  }
end

-- A Yabai Spoon with its panel open, three windows and three desktops. `ran` lists what a verb was asked to do
local function openPanel(readTime)
  local keys, modal = {}, {}
  function modal.bind(_, mods, key, press, release)
    keys[(mods[1] or "") .. key] = { press = press, release = release }
  end
  function modal:enter()
    self.entered()
  end
  function modal:exit()
    self.exited()
  end
  local left = screen("LEFT")
  fake.install({
    drawing = {
      getTextDrawingSize = function()
        return { w = 10, h = 10 }
      end,
    },
    hotkey = {
      modal = {
        new = function()
          return modal
        end,
      },
    },
    screen = {
      allScreens = function()
        return { left }
      end,
      mainScreen = function()
        return left
      end,
    },
  })

  local yabai, ran = fake.load("Yabai"), {}
  local function answer(done, list)
    if not readTime then return done(list) end
    hs.timer.doAfter(readTime, function()
      done(list)
    end)
  end
  function yabai.listSpaces(_, done)
    local list = {}
    for i = 1, 3 do
      list[i] = { id = 100 + i, index = i, number = i, screenName = "LEFT", displayIndex = 1, managedCount = 0 }
    end
    answer(done, list)
  end
  function yabai.listWindows(_, done)
    local list = {}
    for i = 1, 3 do
      list[i] = { winId = i, appName = "App", title = "w" .. i, spaceId = 101, spaceName = "Desktop 1" }
    end
    answer(done, list)
  end
  function yabai.deleteById(_, id)
    ran[#ran + 1] = "delete " .. id
  end
  function yabai.moveWindowToSpace(_, window, space)
    ran[#ran + 1] = string.format("move %d to %d", window, space)
  end
  yabai:enterModal()

  local function press(key)
    if keys[key].press then keys[key].press() end
  end
  local function release(key)
    keys[key].release()
  end
  return press, release, ran
end

test("yabai: keys run in the order they were pressed", function()
  local press, release, ran = openPanel()
  -- d is let go first, and on its own it means Delete Space
  press("m")
  press("d")
  release("d")
  release("m")
  press("3")
  release("3")
  equal(table.concat(ran, ", "), "move 3 to 103", "typing md3 fast")
end)

test("yabai: keys typed while a list loads are kept", function()
  local press, release, ran = openPanel(0.5)
  for _, key in ipairs({ "m", "d", "3" }) do
    press(key)
    release(key)
  end
  fake.advance(2)
  equal(table.concat(ran, ", "), "move 3 to 103", "typing md3 during a slow read")
end)

test("yabai: going back forgets the row picked there", function()
  local press, release, ran = openPanel()
  for _, key in ipairs({ "m", "a", "delete", "s", "3" }) do
    press(key)
    if key ~= "delete" then release(key) end
  end
  equal(table.concat(ran, ", "), "move 2 to 103", "typing ma, Delete, s3")
end)

test("yabai: a success that changed nothing is followed by another way", function()
  local alerts, space, focused, runs = {}, 101, 1, 0
  local function window(id)
    return {
      focus = function()
        focused = id
      end,
      id = function()
        return id
      end,
      title = function()
        return "w" .. id
      end,
    }
  end
  fake.install({
    alert = {
      show = function(message)
        alerts[#alerts + 1] = message
      end,
    },
    screen = {
      allScreens = function()
        return {}
      end,
    },
    spaces = {
      moveWindowToSpace = function(_, target)
        space = target
        return true
      end,
      windowSpaces = function()
        return { space }
      end,
    },
    window = {
      focusedWindow = function()
        return window(focused)
      end,
      get = window,
    },
  })
  local yabai = fake.load("Yabai")
  function yabai.yabaiBinary()
    return "yabai"
  end
  function yabai.yabaiRun(_, _, done)
    runs = runs + 1
    done(true)
  end
  function yabai.listSpaces(_, done)
    done({ { id = 101, index = 1, number = 1 }, { id = 102, index = 2, number = 2 } })
  end

  yabai:moveWindowToSpace(7, 102)
  fake.advance(10)
  equal(space, 102, "Space of the window")
  equal(alerts[#alerts], "Moved window to Desktop 2", "alert after the move")

  yabai:focusWindowById(7)
  fake.advance(10)
  equal(focused, 7, "focused window")
  equal(alerts[#alerts], "Focused w7", "alert after the focus")
  equal(runs, 2, "yabai commands")

  yabai:focusWindowById(8)
  fake.advance(0.5)
  focused = 9
  fake.advance(10)
  equal(focused, 9, "window the user went to meanwhile")
end)

test("yabai: a create that timed out is not issued twice", function()
  local pressed, alerts = 0, {}
  fake.install({
    alert = {
      show = function(message)
        alerts[#alerts + 1] = message
      end,
    },
  })
  local yabai = fake.load("Yabai")
  function yabai.yabaiRun(_, _, done)
    done(false, nil, "no answer", true)
  end
  function yabai.listDisplays(_, done)
    done({ { index = 1, name = "LEFT", screen = screen("LEFT") } })
  end
  function yabai.listSpaces(_, done)
    done({ { id = 101, index = 1, number = 1 }, fromYabai = true })
  end
  function yabai.createViaSpaces()
    pressed = pressed + 1
  end
  function yabai.updateMenubar() end
  yabai:createSpaceOnDisplay(1)
  fake.advance(10)
  equal(pressed, 0, "presses in Mission Control")
  equal(#alerts, 1, "alerts")
end)

test("yabai: the menu bar is not listed as a window", function()
  -- macOS 27 reports each strip of the menu bar as a dialog on no Space
  local spaces = { [1] = { 101 }, [2] = {}, [3] = {} }
  local function window(id, minimized)
    return {
      id = function()
        return id
      end,
      isMinimized = function()
        return minimized
      end,
      pid = function()
        return 50
      end,
      screen = function() end,
      title = function()
        return "w" .. id
      end,
    }
  end
  fake.install({
    application = {
      runningApplications = function()
        return {}
      end,
    },
    screen = {
      allScreens = function()
        return {}
      end,
    },
    spaces = {
      data_managedDisplaySpaces = function()
        return {}
      end,
      windowSpaces = function(id)
        return spaces[id]
      end,
    },
    window = {
      filter = {
        new = function()
          return {
            getWindows = function()
              return { window(1, false), window(2, false), window(3, true) }
            end,
          }
        end,
      },
    },
  })
  local yabai = fake.load("Yabai")
  function yabai.listSpaces(_, done)
    done({ { id = 101, index = 1, number = 1 } })
  end
  local function titles()
    local out = {}
    yabai:listWindows(function(list)
      for i, entry in ipairs(list) do
        out[i] = entry.title
      end
    end)
    return table.concat(out, ", ")
  end
  equal(titles(), "w1", "windows")
  yabai.showMinimized = true
  equal(titles(), "w1, w3", "windows with the minimized one")
end)

test("yabai: a fullscreen window leaves fullscreen to move", function()
  -- Desktops 101 and 102, and the window in fullscreen Space 200. It came from Desktop 1
  local function setup(refuses)
    local space, moves, alerts = 200, {}, {}
    fake.install({
      alert = {
        show = function(message)
          alerts[#alerts + 1] = message
        end,
      },
      screen = {
        allScreens = function()
          return {}
        end,
      },
      spaces = {
        moveWindowToSpace = function(_, target)
          if space == 200 then return nil, "source space is not a user space" end
          moves[#moves + 1] = target
          space = target
          return true
        end,
        windowSpaces = function()
          return { space }
        end,
      },
    })
    local yabai = fake.load("Yabai")
    function yabai.listSpaces(_, done)
      done({
        { id = 101, index = 1, number = 1 },
        { id = 102, index = 2, number = 2 },
        { id = 200, index = 3, isFullscreen = true },
      })
    end
    hs.window = {
      get = function()
        return {
          setFullScreen = function(_, state)
            if refuses or state then return end
            hs.timer.doAfter(1, function()
              space = 101
            end)
          end,
        }
      end,
    }
    return function(target)
      yabai:moveWindowToSpace(7, target)
      fake.advance(10)
      return space, #moves, alerts[#alerts]
    end
  end

  local space, moves, alert = setup()(101)
  equal(space, 101, "Space, back to its own desktop")
  equal(moves, 0, "moves, back to its own desktop")
  equal(alert, "Moved window to Desktop 1", "alert")

  space, moves = setup()(102)
  equal(space, 102, "Space, on to another desktop")
  equal(moves, 1, "moves, on to another desktop")

  space, moves, alert = setup(true)(101)
  equal(space, 200, "Space of a window that stays fullscreen")
  equal(alert:match("it did not leave fullscreen"), "it did not leave fullscreen", "alert")
end)

test("yabai: desktops have the same number with and without yabai", function()
  local spaces = { LEFT = { 10, 11 }, RIGHT = { 30, 31 } }
  fake.install({
    screen = {
      allScreens = function()
        return { screen("LEFT"), screen("RIGHT") }
      end,
    },
    spaces = {
      activeSpaceOnScreen = function(uuid)
        return spaces[uuid][1]
      end,
      data_managedDisplaySpaces = function()
        return {
          { ["Display Identifier"] = "RIGHT", Spaces = { { ManagedSpaceID = 30 }, { ManagedSpaceID = 31 } } },
          { ["Display Identifier"] = "LEFT", Spaces = { { ManagedSpaceID = 10 }, { ManagedSpaceID = 11 } } },
        }
      end,
      spacesForScreen = function(uuid)
        return spaces[uuid]
      end,
      spaceType = function()
        return "user"
      end,
      windowsForSpace = function()
        return {}
      end,
    },
  })
  local yabai = fake.load("Yabai")
  local rows = {}
  for i, id in ipairs({ 30, 31, 10, 11 }) do
    rows[i] = { id = id, index = i, display = i < 3 and 1 or 2 }
  end
  local numbers = {}
  for _, entry in ipairs(yabai:assembleYabai(rows, {}, {})) do
    numbers[entry.id] = entry.number
  end
  for _, entry in ipairs(yabai:assembleSpaces()) do
    equal(entry.number, numbers[entry.id], "number of Space " .. entry.id)
  end
end)
