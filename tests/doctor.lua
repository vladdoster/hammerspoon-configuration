-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
-- Runs inside Hammerspoon through `make doctor`. Each line names one thing that a macOS or Hammerspoon update has broken before, or could
local file = io.open(DOCTOR_OUT, "w")
local healthy = true

local function report(ok, what, broken)
  healthy = healthy and ok
  file:write(string.format("%s  %s%s\n", ok and "ok  " or "FAIL", what, ok and "" or ": " .. broken))
end

local function works(fn)
  local ok, result = pcall(fn)
  return ok and result and true or false
end

-- hs.logger and print() keep their writers in local variables, and print() is wrapped more than once
local function hasUpvalue(fn, name)
  for i = 1, math.huge do
    local found, value = debug.getupvalue(fn, i)
    if not found then return false end
    if found == name then return true end
    if (found == "originalPrint" or found == "stockPrint") and hasUpvalue(value, name) then return true end
  end
end

report(hs.accessibilityState(), "Accessibility permission", "the window Spoons cannot work")
report(not hs.dockicon.visible(), "Dock icon hidden", "windows stay hidden behind fullscreen apps")
report(works(hs.spaces.focusedSpace), "current Space", "SummonWindow, DeminimizeWindow and Yabai cannot work")
report(
  works(function()
    return hs.spaces.data_managedDisplaySpaces()[1].Spaces[1].ManagedSpaceID
  end),
  "order of the Spaces",
  "Yabai numbers desktops wrongly"
)
report(
  works(function()
    return #hs.spaces.windowsForSpace(hs.spaces.focusedSpace()) > 0
  end),
  "windows on a Space",
  "Yabai counts no windows"
)
report(
  hasUpvalue(hs.logger.new("doctor").f, "lf") and hasUpvalue(print, "logmessage"),
  "Console log hooks",
  "log lines keep the stock format"
)
if hs.battery.percentage() then
  report(
    works(function()
      return hs.battery.designCapacity() or hs.battery._appleSmartBattery().BatteryData.DesignCapacity
    end),
    "battery capacity",
    "the battery menu shows no health"
  )
end
for _, name in ipairs({
  "BatteryMonitor",
  "ClipboardHistory",
  "DeminimizeWindow",
  "FocusBorder",
  "PictureInPicture",
  "PinnedWindows",
  "SummonWindow",
  "VolumeControl",
  "Yabai",
}) do
  report(spoon[name] ~= nil and spoon[name].running, name .. " running", "see the Hammerspoon Console")
end
file:write("info  yabai: " .. (spoon.Yabai and spoon.Yabai:yabaiBinary() or "not installed") .. "\n")

local function finish()
  file:write(healthy and "done ok\n" or "done with failures\n")
  file:close()
end

if not (hs.accessibilityState() and spoon.Yabai) then return finish() end
-- Finds the Spaces bar and presses nothing
spoon.Yabai:pressInMissionControl(hs.screen.mainScreen():id(), function(spaces)
  return spaces
end, function()
  return true
end, function(ok, why)
  report(ok, "buttons in Mission Control", tostring(why) .. ". Yabai cannot create, delete or focus Spaces")
  finish()
end)
