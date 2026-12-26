-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
--- === PinnedWindows ===
---
--- A menubar item for pinning windows: always on top, locked size, locked position.
---
--- macOS gives no public API for one app to change the window level of another, so the Spoon
--- imitates "always on top". It raises the pinned window again whenever something else comes
--- forward. It does not do this while another window of the same app has the keyboard, because a
--- raise would take the keystrokes. It holds size and position by restoring the saved frame.
---
--- If an app has its own "always on top" menu item, the Spoon uses that instead, because an app can
--- change the level of its own windows. See `PinnedWindows.floatHints`.

local obj = {}
obj.__index = obj

obj.name = "PinnedWindows"
obj.version = "1.0"
obj.author = "Vladislav Doster <mvdoster@gmail.com>"
obj.license = "MIT - https://opensource.org/licenses/MIT"

--- PinnedWindows.logger
--- Variable
--- Logger object used within the Spoon. Can be accessed to set the default log level for the messages coming from the Spoon.
obj.logger = hs.logger.new("PinnedWindows", "info")

-- Configuration

--- PinnedWindows.pollInterval
--- Variable
--- Seconds between checks that every pin still holds. Defaults to `1.0`.
---
--- The checks run only while something is pinned, so the Spoon uses no timer when it is idle.
obj.pollInterval = 1.0

--- PinnedWindows.raiseCoalesce
--- Variable
--- Seconds over which a burst of focus events is collapsed into one raise pass. Defaults to `0.06`.
obj.raiseCoalesce = 0.06

--- PinnedWindows.raiseMinGap
--- Variable
--- Minimum seconds between `raise()` calls for any one window. Defaults to `0.20`.
obj.raiseMinGap = 0.20

--- PinnedWindows.frameTolerance
--- Variable
--- Points; a frame closer than this to the target counts as "already correct". Defaults to `2`.
obj.frameTolerance = 2

--- PinnedWindows.suppressEcho
--- Variable
--- Seconds to ignore the move and resize events that the Spoon causes by restoring a frame. Defaults to `0.05`.
obj.suppressEcho = 0.05

--- PinnedWindows.failLimit
--- Variable
--- Consecutive failed frame restores before the Spoon stops fighting the window. Defaults to `5`.
---
--- Some windows cannot take the saved frame: Terminal snaps to a character grid, and fixed dialogs refuse any change. At this limit, the current frame becomes the saved one.
obj.failLimit = 5

--- PinnedWindows.failWindow
--- Variable
--- Seconds; failures spread wider apart than this reset the failure streak. Defaults to `2.0`.
obj.failWindow = 2.0

--- PinnedWindows.spaceSettle
--- Variable
--- Seconds to wait after a Space switch before checking the pins again. Defaults to `0.35`.
obj.spaceSettle = 0.35

--- PinnedWindows.screenSettle
--- Variable
--- Seconds to wait after a display change, which fires several events. Defaults to `1.0`.
obj.screenSettle = 1.0

--- PinnedWindows.titleMax
--- Variable
--- Maximum length of a window title in the menu before its middle is cut out. Defaults to `45`.
obj.titleMax = 45

--- PinnedWindows.maxWindowsPerApp
--- Variable
--- Cap on how many windows one app contributes to its submenu. Defaults to `20`.
obj.maxWindowsPerApp = 20

--- PinnedWindows.floatHints
--- Variable
--- Lower-case menu item titles that count as an app's own "always on top" toggle. The whole title has to match.
---
--- Every title must name a toggle that the app keeps set. Do not add a one-shot action such as Window > "Bring All to Front". Nearly every app has that item, and the Spoon would run it when you pin a window.
--- Extend this list for an app whose float menu item is worded differently, e.g. `table.insert(spoon.PinnedWindows.floatHints, 1, "pin window")`.
obj.floatHints = {
  "always on top",
  "float on top",
  "keep on top",
  "stay on top",
  "always in front",
  "float above",
  "always visible",
}

-- Internal state

-- Fields rather than locals in start(): userdata whose __gc would tear down the real resource
obj.pinned = {} -- [windowId] = entry
obj.pinnedCount = 0
obj.pinOrder = 0
obj.running = false

obj.menubarItem = nil
obj.focusFilter = nil
obj.pollTimer = nil
obj.raiseTimer = nil
obj.keyTimer = nil
obj.keyQueue = {} -- waiting withKeyWindow() calls
obj.appWatcher = nil
obj.spaceWatcher = nil
obj.screenWatcher = nil
obj.screenTimer = nil
obj.spaceTimer = nil
obj.onFocusEvent = nil -- kept so unsubscribe() can name the exact callback
obj.lastAccessibilityState = nil -- last value seen by the poll; nil forces one first pass
obj.warned = {}

-- Lets diagnose() tell "no events arrived" from "we raised and macOS ignored us"; a function, so resetStats() cannot drift from this list
local function newStats()
  return { focusEvents = 0, appActivations = 0, raiseCalls = 0, frameRestores = 0 }
end

obj.stats = newStats()

local AX = hs.uielement.watcher

-- Stateless helpers

-- Plain table, so comparisons never depend on hs.geometry's metatable behaviour
local function rectOf(f)
  return { x = f.x, y = f.y, w = f.w, h = f.h }
end

-- nil when the accessibility read fails, which win:frame() reports as 0,0,0,0
local function readFrame(win)
  local ok, f = pcall(win.frame, win)
  if ok and f and f.w > 0 and f.h > 0 then return rectOf(f) end
end

local function framesEqual(a, b, tol)
  return math.abs(a.x - b.x) <= tol
    and math.abs(a.y - b.y) <= tol
    and math.abs(a.w - b.w) <= tol
    and math.abs(a.h - b.h) <= tol
end

-- UTF-8 safe middle-ellipsis: a window title is most distinguishable at both ends
local function truncate(s, n)
  if s == nil or s == "" then return "(untitled)" end
  local len = (utf8 and utf8.len and utf8.len(s)) or #s
  if not len or len <= n then return s end
  local keep = math.floor((n - 1) / 2)
  if utf8 and utf8.offset then
    local head = s:sub(1, (utf8.offset(s, keep + 1) or keep + 1) - 1)
    local tail = s:sub(utf8.offset(s, -keep) or (#s - keep + 1))
    return head .. "…" .. tail
  end
  return s:sub(1, keep) .. "…" .. s:sub(-keep)
end

-- Re-resolve an entry's window. hs.window objects can go stale; the id is the identity
local function resolve(entry)
  local win = entry.win
  if win then
    local ok, id = pcall(win.id, win)
    if ok and id == entry.id then return win end
  end
  local w = hs.window.get(entry.id)
  if w then entry.win = w end
  return w
end

-- Only the locked axes are forced; unlocked ones follow wherever the window currently is
local function targetFrame(entry, cur)
  return {
    x = entry.lockPos and entry.frame.x or cur.x,
    y = entry.lockPos and entry.frame.y or cur.y,
    w = entry.lockSize and entry.frame.w or cur.w,
    h = entry.lockSize and entry.frame.h or cur.h,
  }
end

-- Track the axes the user may still change, so re-locking holds the window where they put it
local function syncUnlocked(entry, cur)
  if not entry.lockPos then
    entry.frame.x, entry.frame.y = cur.x, cur.y
  end
  if not entry.lockSize then
    entry.frame.w, entry.frame.h = cur.w, cur.h
  end
end

-- Nesting varies, so recurse structurally: a table with an AXTitle is an item, else a container
local function walkMenu(node, path, visit, depth)
  if type(node) ~= "table" or (depth or 0) > 12 then return end
  if node.AXTitle then
    local p = hs.fnutils.copy(path)
    p[#p + 1] = node.AXTitle
    visit(node, p)
    walkMenu(node.AXChildren, p, visit, (depth or 0) + 1)
  else
    for _, child in pairs(node) do
      walkMenu(child, path, visit, (depth or 0) + 1)
    end
  end
end

-- orderedWindows() already returns front-to-back z-order; { win, id } saves every consumer an AX round-trip for an id resolved here anyway
local function collectWindows()
  local groups, names = {}, {}
  for _, w in ipairs(hs.window.orderedWindows()) do
    local ok, id = pcall(w.id, w)
    if ok and id and w:isStandard() and not w:isMinimized() then
      local app = w:application()
      local name = (app and app:name()) or "Unknown"
      if not groups[name] then
        groups[name] = {}
        names[#names + 1] = name
      end
      table.insert(groups[name], { win = w, id = id })
    end
  end
  table.sort(names)
  return groups, names
end

-- Backed by the real window-server order. Hammerspoon is excluded because it is frontmost when this runs from the Console, and would always take slot 1
-- By pid, not by name: w:application() builds an HSapplication and logs an error whenever that lookup misses, and a miss used to keep the window rather than exclude it
local function zOrderExcludingHammerspoon()
  local out = {}
  for _, w in ipairs(hs.window.orderedWindows()) do
    if w:pid() ~= hs.processInfo.processID then out[#out + 1] = w end
  end
  return out
end

local function zIndexOf(id, list)
  for i, w in ipairs(list) do
    if w:id() == id then return i end
  end
  return nil
end

-- Small stateful helpers

-- Log a given message only once, so a broken system API cannot spam the console
function obj:warnOnce(key, fmt, ...)
  if self.warned[key] then return end
  self.warned[key] = true
  self.logger.w(string.format(fmt, ...))
end

-- hs.spaces is experimental, so this fails OPEN: a stray raise beats disabling the feature
function obj:isOnCurrentSpace(win)
  if not (hs.spaces and hs.spaces.windowSpaces) then return true end
  local ok, spaces = pcall(hs.spaces.windowSpaces, win)
  if not ok or type(spaces) ~= "table" then
    self:warnOnce("spaces", "hs.spaces.windowSpaces unavailable (%s); assuming current space", tostring(spaces))
    return true
  end
  local okCur, current = pcall(hs.spaces.focusedSpace)
  if not okCur or not current then return true end
  if hs.fnutils.contains(spaces, current) then return true end
  -- focusedSpace() is the Space of the display in use, and every other display shows one too
  local okAll, active = pcall(hs.spaces.activeSpaces)
  for _, id in pairs(okAll and active or {}) do
    if hs.fnutils.contains(spaces, id) then return true end
  end
  return false
end

-- A pinned window is only worth acting on when it is actually on screen here and now
function obj:isActionable(entry, win)
  if entry.minimized then return false end
  if not win:isVisible() then return false end
  if win:isFullScreen() then return false end
  if not self:isOnCurrentSpace(win) then return false end
  return true
end

-- Hoisted out of the table.sort() below, which runs several times per enforcement pass
local function byPinOrder(a, b)
  return a.order < b.order
end

function obj:sortedPins()
  local list = {}
  for _, entry in pairs(self.pinned) do
    list[#list + 1] = entry
  end
  table.sort(list, byPinOrder)
  return list
end

-- Always on top

function obj:maybeRaise(entry)
  if not entry.onTop then return end
  local now = hs.timer.secondsSinceEpoch()
  if now - entry.lastRaise < self.raiseMinGap then return end

  local win = resolve(entry)
  if not win then return self:unpin(entry.id, "window went away") end
  if not self:isActionable(entry, win) then return end
  -- becomeMain() and raise() both make the window key in its app, so over a sibling in use they take the keystrokes
  local focused = hs.window.focusedWindow()
  if focused and focused:id() ~= entry.id and focused:pid() == win:pid() then return end

  entry.lastRaise = now
  self.stats.raiseCalls = self.stats.raiseCalls + 1
  pcall(win.becomeMain, win)
  pcall(win.raise, win)
end

function obj:raiseAll()
  -- Ascending pin order puts the most recent on top, which pairs() order would not
  for _, entry in ipairs(self:sortedPins()) do
    self:maybeRaise(entry)
  end
end

-- Coalesces the burst one app switch produces, and lets macOS finish its own ordering first
function obj:scheduleRaise()
  if self.pinnedCount == 0 then return end
  if self.raiseTimer then
    self.raiseTimer:setNextTrigger(self.raiseCoalesce)
  else
    self.raiseTimer = hs.timer.doAfter(self.raiseCoalesce, function()
      self.raiseTimer = nil
      self:raiseAll()
    end)
  end
end

-- Size and position lock

function obj:restoreFrame(entry)
  local win = resolve(entry)
  if not win then return self:unpin(entry.id, "window went away") end

  if not (entry.lockPos or entry.lockSize) then
    local cur = readFrame(win)
    if cur then syncUnlocked(entry, cur) end
    return
  end

  local now = hs.timer.secondsSinceEpoch()
  -- Guard 1, throughput not termination: swallow our own setFrame echo, and cap drag snapback
  if now < entry.suppressUntil then return end
  if not self:isActionable(entry, win) then return end

  local cur = readFrame(win)
  if not cur then return end
  local target = targetFrame(entry, cur)

  -- Guard 2, the loop terminator: the AX echo re-enters and finds the frame already correct. Observed state, never a flag, which the echo would outlive
  if framesEqual(cur, target, self.frameTolerance) then
    entry.attempts = 0
    syncUnlocked(entry, cur)
    return
  end

  entry.suppressUntil = now + self.suppressEcho
  self.stats.frameRestores = self.stats.frameRestores + 1
  if entry.attempts >= 2 then
    -- Escalate before giving up: this recovers the sticky screen-edge / Dock-edge case
    pcall(win.setFrameWithWorkarounds, win, target, 0)
  else
    pcall(win.setFrame, win, target, 0) -- duration 0 skips the animation path entirely
  end

  -- The gap between CONSECUTIVE failures, never a deadline for the streak: polling every pollInterval, any streak reaching failLimit outlasts failWindow and would disarm Guard 3
  if entry.attempts > 0 and (now - entry.lastAttempt) > self.failWindow then entry.attempts = 0 end
  entry.lastAttempt = now
  -- A drag fights every restore, which is not the window refusing the frame
  if not next(hs.mouse.getButtons()) then entry.attempts = entry.attempts + 1 end

  -- Guard 3: Terminal snaps to a character grid and dialogs refuse outright, so adopt reality
  if entry.attempts >= self.failLimit then
    entry.frame = readFrame(win) or entry.frame
    entry.attempts = 0
    if not entry.resisted then
      entry.resisted = true
      self.logger.wf(
        "%s: window will not take the exact frame; locking to %s instead",
        entry.appName,
        hs.inspect(entry.frame)
      )
      hs.alert.show(entry.appName .. ": window resists exact sizing\nlocked to nearest possible")
    end
  end
end

function obj:enforceAll()
  for _, entry in ipairs(self:sortedPins()) do
    self:restoreFrame(entry)
  end
  self:raiseAll()
end

-- `lock` is "lockSize" or "lockPos"
function obj:toggleLock(entry, lock)
  entry[lock] = not entry[lock]
  entry.attempts, entry.resisted, entry.home = 0, false, nil
  self:restoreFrame(entry)
end

-- Per-window accessibility watcher

-- NOT window.filter's windowMoved, debounced 500ms (WINDOWMOVED_DELAY): that is a rubber band, not a lock. These raw AX notifications are undebounced
function obj:onAXEvent(_, event, watcher, id)
  local entry = self.pinned[id]
  if not entry then
    pcall(watcher.stop, watcher) -- stale watcher, self-heal
    return
  end

  if event == AX.elementDestroyed then
    self:unpin(id, "window closed")
  elseif event == AX.windowMinimized then
    entry.minimized = true
  elseif event == AX.windowUnminimized then
    entry.minimized = false
    self:restoreFrame(entry)
    self:scheduleRaise()
  elseif event == AX.windowMoved or event == AX.windowResized then
    self:restoreFrame(entry)
  end
end

function obj:attachWatcher(entry)
  local win = entry.win
  if type(win.newWatcher) ~= "function" then
    self:warnOnce(
      "newWatcher",
      "hs.window has no newWatcher; geometry lock falls back to the %.1fs poll",
      self.pollInterval
    )
    return nil
  end
  -- fn(element, event, watcher, userData) has no slot for self, hence the closure
  local ok, watcher = pcall(win.newWatcher, win, function(el, ev, w, id)
    self:onAXEvent(el, ev, w, id)
  end, entry.id)
  if not ok or not watcher then
    self.logger.wf("could not create an AX watcher for %s: %s", entry.appName, tostring(watcher))
    return nil
  end
  local started = pcall(watcher.start, watcher, {
    AX.windowMoved,
    AX.windowResized,
    AX.windowMinimized,
    AX.windowUnminimized,
    AX.elementDestroyed,
  })
  if not started then
    -- start() registers before arming, so a half-started watcher is stopped, not dropped
    pcall(watcher.stop, watcher)
    self.logger.wf("could not start the AX watcher for %s", entry.appName)
    return nil
  end
  return watcher
end

-- Enforcement lifecycle

-- A filter spins up AX watchers across every running app and pausing does not undo that, so it is built on the first pin and only paused after: an unpinned session costs nothing
function obj:ensureFocusFilter()
  if self.focusFilter then return end
  self.onFocusEvent = function()
    self.stats.focusEvents = self.stats.focusEvents + 1
    self:scheduleRaise()
  end
  local ok, filter = pcall(hs.window.filter.new)
  if not ok or not filter then
    self.logger.wf(
      "could not create a window filter (%s); relying on the %.1fs poll",
      tostring(filter),
      self.pollInterval
    )
    return
  end
  self.focusFilter = filter
  self.focusFilter:subscribe(hs.window.filter.windowFocused, self.onFocusEvent)
end

-- Nothing pinned means no background work: an idle repeating timer defeats CPU idle states
function obj:startEnforcement()
  self:ensureFocusFilter()
  if self.focusFilter then self.focusFilter:resume() end
  if not self.pollTimer then
    self.pollTimer = hs.timer.doEvery(self.pollInterval, function()
      -- pcall: a throw stops a timer for good, and hs.alert throws while no display is active
      local ok, err = pcall(self.enforceAll, self)
      if not ok then self:warnOnce("poll", "enforcement failed: %s", tostring(err)) end
      -- The title depends on nothing the poll changes, and every real transition updates it; accessibility permission changes behind our back, and its one global callback is not ours to claim
      local trusted = hs.accessibilityState()
      if trusted ~= self.lastAccessibilityState then
        self.lastAccessibilityState = trusted
        self:updateMenubarTitle()
      end
    end)
  end
end

function obj:stopEnforcement()
  if self.focusFilter then self.focusFilter:pause() end
  if self.pollTimer then
    self.pollTimer:stop()
    self.pollTimer = nil
  end
  if self.raiseTimer then
    self.raiseTimer:stop()
    self.raiseTimer = nil
  end
end

-- Native always-on-top

-- Emulated raising cannot cross apps, since AXRaise only reorders within one; an app's own in-process "always on top" is a real fix, and it maintains the level from then on
function obj:findFloatMenuItem(app, callback)
  if not app then return callback(nil) end
  -- Callback form: it only defers the walk, which still blocks the main thread for a moment on apps with large menus
  app:getMenuItems(function(menus)
    if not menus then return callback(nil) end
    local best
    walkMenu(menus, {}, function(item, path)
      local title = item.AXTitle
      if not title or title == "" then return end
      -- Only leaves are actionable; a submenu titled "Always on Top" is not a toggle
      if item.AXChildren then return end
      local lower = title:lower()
      for rank, hint in ipairs(self.floatHints) do
        if lower == hint then
          if not best or rank < best.rank then
            local mark = item.AXMenuItemMarkChar
            best = {
              path = path,
              rank = rank,
              title = title,
              ticked = mark ~= nil and mark ~= "",
            }
          end
          break
        end
      end
    end)
    callback(best)
  end)
end

-- Menu state and window commands belong to the key window of the active app, so fn(app) runs once the window is that; the focus then goes back
-- The app is made active before its menu is first read: AppKit disables window commands in a background app and keeps that answer for a second
function obj:withKeyWindow(win, fn)
  local queue = self.keyQueue
  queue[#queue + 1] = { win = win, fn = fn }
  -- One at a time: overlapping runs would each click while the other's app is in front
  if #queue > 1 then return end

  local previous, moved = hs.window.focusedWindow(), false
  local function step()
    local job = queue[1]
    if not job then
      if moved and previous then pcall(previous.focus, previous) end
      return
    end

    local app = job.win:application()
    local function act()
      local ok, err = pcall(job.fn, app)
      if not ok then self.logger.ef("menu action failed: %s", tostring(err)) end
    end
    local function advance()
      table.remove(queue, 1)
      step()
    end

    if not app then return advance() end
    if app:isFrontmost() then
      job.win:becomeMain()
      act()
      return advance()
    end
    moved = true
    job.win:focus()
    self.keyTimer = hs.timer.doAfter(0.15, function()
      act()
      self.keyTimer = hs.timer.doAfter(0.15, advance)
    end)
  end
  step()
end

function obj:enableNativeFloat(entry)
  local win = resolve(entry)
  if not win then return end
  self:withKeyWindow(win, function(app)
    self:findFloatMenuItem(app, function(found)
      if not self.pinned[entry.id] then return end -- unpinned while we were searching
      if not found then
        entry.nativeFloat = false
        self.logger.f("%s has no native always-on-top menu item", entry.appName)
        self:updateMenubarTitle()
        return
      end
      -- `on` is the item's state, `enabledByUs` decides whether unpinning undoes it; folded into one field, toggling from the menu would flip ownership too
      entry.nativeFloat = { path = found.path, title = found.title, on = true }
      if found.ticked then
        -- Already on before we touched it; leave it alone when unpinning
        entry.nativeFloat.enabledByUs = false
        self.logger.f("%s already floating via '%s'", entry.appName, found.title)
      else
        entry.nativeFloat.enabledByUs = true
        entry.nativeFloat.clickedAt = hs.timer.secondsSinceEpoch()
        if not app:selectMenuItem(found.path) then
          entry.nativeFloat = false
          self.logger.wf("could not select menu item %s", table.concat(found.path, " > "))
          return self:updateMenubarTitle()
        end
        self.logger.f("%s: enabled native float via '%s'", entry.appName, table.concat(found.path, " > "))
        hs.alert.show(entry.appName .. ': using its own "' .. found.title .. '"', 2)
      end
      self:updateMenubarTitle()
    end)
  end)
end

function obj:disableNativeFloat(entry)
  local nf = entry.nativeFloat
  if type(nf) ~= "table" or not nf.enabledByUs or not nf.on then return end
  local win = resolve(entry)
  -- Focusing a minimized window would pull it out of the Dock
  if not win or not self:isActionable(entry, win) then return end
  self:withKeyWindow(win, function(app)
    -- Only our own doing, and only if still done: the user may have switched it back off
    local item = app:findMenuItem(nf.path)
    -- AppKit keeps a menu's state for about a second, so a tick read that soon after our own click is still the old one
    local justClicked = hs.timer.secondsSinceEpoch() - (nf.clickedAt or 0) < 1.5
    if item and (item.ticked or justClicked) then app:selectMenuItem(nf.path) end
  end)
  self.logger.f("%s: turned native float back off", entry.appName)
end

function obj:toggleFloat(entry)
  local win, nf = resolve(entry), entry.nativeFloat
  if not win then return end
  -- Before the click, which can wait for a focus change: an unpin in between has to see the new state
  nf.on, nf.clickedAt = not nf.on, hs.timer.secondsSinceEpoch()
  self:withKeyWindow(win, function(app)
    if app:selectMenuItem(nf.path) then return end
    nf.on, nf.clickedAt = not nf.on, nil
    self.logger.wf("could not select menu item %s", table.concat(nf.path, " > "))
  end)
end

-- Pin lifecycle

function obj:pin(win)
  if not win then return end
  local id = win:id()
  if id == 0 then
    hs.alert.show("That window has no id and cannot be pinned")
    return
  end
  if self.pinned[id] then return end
  if win:isFullScreen() then
    hs.alert.show("Can't pin a fullscreen window")
    return
  end

  local app = win:application()
  self.pinOrder = self.pinOrder + 1

  local entry = {
    id = id,
    win = win,
    pid = app and app:pid() or nil,
    appName = app and app:name() or "Unknown",
    title = win:title() or "",
    frame = rectOf(win:frame()),
    order = self.pinOrder,
    onTop = true,
    lockSize = true,
    lockPos = true,
    minimized = win:isMinimized() and true or false,
    suppressUntil = 0,
    attempts = 0,
    lastAttempt = 0,
    lastRaise = 0,
    resisted = false,
    nativeFloat = nil, -- nil = still looking, false = none, table = found
  }
  entry.watcher = self:attachWatcher(entry)

  self.pinned[id] = entry
  self.pinnedCount = self.pinnedCount + 1
  if self.pinnedCount == 1 then self:startEnforcement() end

  self:updateMenubarTitle()
  self:enableNativeFloat(entry) -- the real fix, where the app offers one
  self:scheduleRaise() -- best-effort fallback; only helps within the same app
  self.logger.f("pinned %s - %s", entry.appName, entry.title)
  hs.alert.show("Pinned: " .. truncate(entry.appName .. " - " .. entry.title, self.titleMax), 1)
end

function obj:unpin(id, reason)
  local entry = self.pinned[id]
  if not entry then return end

  -- Only if we turned it on: our toggle should not outlive the pin, but a closing window is no reason to revert the app's own preference
  if reason ~= "window closed" and reason ~= "app quit" then pcall(self.disableNativeFloat, self, entry) end
  if entry.watcher then pcall(entry.watcher.stop, entry.watcher) end
  self.pinned[id] = nil
  self.pinnedCount = self.pinnedCount - 1
  if self.pinnedCount <= 0 then
    self.pinnedCount = 0
    self:stopEnforcement()
  end

  self:updateMenubarTitle()
  self.logger.f("unpinned %s (%s)", entry.appName, reason or "user")
  return entry
end

function obj:togglePin(win)
  if not win then return end
  local id = win:id()
  if id and self.pinned[id] then
    local entry = self:unpin(id, "toggled off")
    if entry then hs.alert.show("Unpinned: " .. truncate(entry.appName, self.titleMax), 1) end
  else
    self:pin(win)
  end
end

-- elementDestroyed usually reports these, but an app too busy to register the watcher never delivers it
-- win:id() is cached and so outlives the window, but the window server lists no Space for a visible window that is gone
function obj:pruneStale()
  for id, entry in pairs(self.pinned) do
    local ok, spaces = pcall(hs.spaces.windowSpaces, id)
    if ok and type(spaces) == "table" and not next(spaces) and entry.win:isVisible() then self:unpin(id, "vanished") end
  end
end

-- Menubar

-- SF Symbols pin, pin.fill and pin.slash. They are reachable only as private-use codepoints rendered in the menu bar font, since hs.image cannot resolve them by name
-- SF Pro is an Apple download rather than part of macOS, so without it these render as missing-glyph boxes
local PIN_EMPTY = utf8.char(0x1003A6)
local PIN_FILLED = utf8.char(0x1003A7)
local PIN_DENIED = utf8.char(0x1003A8)

-- Styled for the size only. Leaving the colour out is what keeps AppKit's own menubar label colour, and with it light and dark appearance for free
local MENUBAR_FONT = { name = hs.styledtext.defaultFonts.menuBar.name, size = 14 }

function obj:updateMenubarTitle()
  if not self.menubarItem then return end
  local function setTitle(text)
    self.menubarItem:setTitle(hs.styledtext.new(text, { font = MENUBAR_FONT }))
  end
  if not hs.accessibilityState() then
    setTitle(PIN_DENIED)
    self.menubarItem:setTooltip("Pinned Windows - Accessibility permission is not granted")
    return
  end
  if self.pinnedCount == 0 then
    setTitle(PIN_EMPTY)
    self.menubarItem:setTooltip("Pinned Windows - nothing pinned")
    return
  end
  setTitle(self.pinnedCount == 1 and PIN_FILLED or (PIN_FILLED .. self.pinnedCount))
  local lines = {}
  for _, e in ipairs(self:sortedPins()) do
    lines[#lines + 1] = e.appName .. " - " .. (e.title ~= "" and e.title or "(untitled)")
  end
  self.menubarItem:setTooltip(table.concat(lines, "\n"))
end

function obj:statusSuffix(entry)
  local win = resolve(entry)
  if not win then return " (gone)" end
  if entry.minimized then return " (minimized)" end
  if win:isFullScreen() then return " (fullscreen)" end
  if not self:isOnCurrentSpace(win) then return " (other space)" end
  local off = {}
  if not entry.onTop then off[#off + 1] = "top" end
  if not entry.lockSize then off[#off + 1] = "size" end
  if not entry.lockPos then off[#off + 1] = "position" end
  if #off > 0 then return " (" .. table.concat(off, "/") .. " unlocked)" end
  if type(entry.nativeFloat) == "table" then return entry.nativeFloat.on and " ✓floating" or " (float off)" end
  if entry.nativeFloat == false then return " (no real on-top)" end
  return ""
end

function obj:pinSubmenu(entry)
  local floatRow
  if type(entry.nativeFloat) == "table" then
    floatRow = {
      title = "Always on Top - " .. entry.appName .. "’s “" .. entry.nativeFloat.title .. "”",
      checked = entry.nativeFloat.on,
      fn = function()
        self:toggleFloat(entry)
      end,
    }
  elseif entry.nativeFloat == false then
    floatRow = {
      title = "No real always-on-top - " .. entry.appName .. " has no float option",
      disabled = true,
    }
  else
    floatRow = { title = "Looking for a native float option…", disabled = true }
  end

  return {
    {
      title = "Unpin",
      fn = function()
        self:unpin(entry.id, "menu")
        hs.alert.show("Unpinned: " .. truncate(entry.appName, self.titleMax), 1)
      end,
    },
    {
      title = "Bring to Front & Focus",
      fn = function()
        local win = resolve(entry)
        if win then win:focus() end
      end,
    },
    { title = "-" },
    floatRow,
    {
      title = "Keep re-raising (best effort)",
      checked = entry.onTop,
      fn = function()
        entry.onTop = not entry.onTop
        if entry.onTop then self:scheduleRaise() end
      end,
    },
    {
      title = "Lock Size",
      checked = entry.lockSize,
      fn = function()
        self:toggleLock(entry, "lockSize")
      end,
    },
    {
      title = "Lock Position",
      checked = entry.lockPos,
      fn = function()
        self:toggleLock(entry, "lockPos")
      end,
    },
  }
end

function obj:buildMenu(mods)
  self:pruneStale()
  self:updateMenubarTitle()
  local menu = {}

  local front = hs.window.frontmostWindow()
  local frontPinned = front and front:id() and self.pinned[front:id()] ~= nil
  menu[#menu + 1] = {
    title = frontPinned and "Unpin Frontmost Window" or "Pin Frontmost Window",
    disabled = front == nil,
    fn = function()
      self:togglePin(front)
    end,
  }

  if self.pinnedCount > 0 then
    menu[#menu + 1] = { title = "-" }
    menu[#menu + 1] = { title = "Pinned (" .. self.pinnedCount .. ")", disabled = true }
    for _, entry in ipairs(self:sortedPins()) do
      local win = resolve(entry)
      if win then entry.title = win:title() or entry.title end
      menu[#menu + 1] = {
        title = truncate(entry.appName .. " - " .. (entry.title ~= "" and entry.title or "(untitled)"), self.titleMax)
          .. self:statusSuffix(entry),
        checked = true,
        indent = 1,
        menu = self:pinSubmenu(entry),
      }
    end
    menu[#menu + 1] = {
      title = "Unpin All",
      fn = function()
        self:unpinAll()
      end,
    }
  end

  menu[#menu + 1] = { title = "-" }
  menu[#menu + 1] = { title = "Windows", disabled = true }

  local groups, names = collectWindows()
  if #names == 0 then menu[#menu + 1] = { title = "No windows available", disabled = true } end
  for _, name in ipairs(names) do
    local wins = groups[name]
    if #wins == 1 then
      -- Collapse single-window apps to one flat row rather than a submenu of one
      local only = wins[1]
      menu[#menu + 1] = {
        title = truncate(name .. " - " .. (only.win:title() or ""), self.titleMax),
        checked = self.pinned[only.id] ~= nil,
        indent = 1,
        fn = function()
          self:togglePin(only.win)
        end,
      }
    else
      local sub = {}
      for i, item in ipairs(wins) do
        if i > self.maxWindowsPerApp then
          sub[#sub + 1] = {
            title = string.format("… %d more", #wins - self.maxWindowsPerApp),
            disabled = true,
          }
          break
        end
        sub[#sub + 1] = {
          title = truncate(item.win:title() or "", self.titleMax),
          checked = self.pinned[item.id] ~= nil,
          fn = function()
            self:togglePin(item.win)
          end,
        }
      end
      menu[#menu + 1] = {
        title = string.format("%s (%d)", name, #wins),
        indent = 1,
        menu = sub,
      }
    end
  end

  -- Alt-click reveals diagnostics without cluttering the everyday menu
  if mods and mods.alt then
    menu[#menu + 1] = { title = "-" }
    menu[#menu + 1] = {
      title = "Log level: " .. tostring(self.logger.getLogLevel()),
      fn = function()
        self.logger.setLogLevel(self.logger.getLogLevel() == 3 and "debug" or "info")
      end,
    }
    menu[#menu + 1] = {
      title = "Dump state to console",
      fn = function()
        print(hs.inspect({
          pinnedCount = self.pinnedCount,
          polling = self.pollTimer ~= nil and self.pollTimer:running(),
          pins = self:sortedPins(),
        }, { depth = 3 }))
      end,
    }
  end

  return menu
end

-- System watchers

-- Never strand a pinned window off-screen: invisible AND immovable is the worst failure here
-- entry.home keeps the frame from before a display went away, so the window returns when the display does
function obj:refitToScreen(entry)
  local win = resolve(entry)
  if not win then return end
  local screen = win:screen()
  if not screen then return end
  entry.attempts = 0

  local home = entry.home or entry.frame
  local rect = hs.geometry(home)
  for _, s in ipairs(hs.screen.allScreens()) do
    -- A quarter on screen is enough to see and reach, and a Dock change must not move a window that hangs off an edge
    if rect:intersect(s:frame()).area > rect.area / 4 then
      entry.frame, entry.home = home, nil
      return
    end
  end
  entry.home, entry.frame = home, rectOf(rect:fit(screen:frame()))
end

function obj:onScreensChanged()
  if self.screenTimer then self.screenTimer:stop() end
  self.screenTimer = hs.timer.doAfter(self.screenSettle, function()
    self.screenTimer = nil
    for _, entry in ipairs(self:sortedPins()) do
      self:refitToScreen(entry)
    end
    self:enforceAll()
  end)
end

function obj:onAppEvent(_, event, app)
  if event == hs.application.watcher.activated then
    self.stats.appActivations = self.stats.appActivations + 1
    self:scheduleRaise()
  elseif event == hs.application.watcher.terminated then
    -- AX observers die with the process, sometimes silently; hence the pid kept at pin time
    local pid = app and app:pid()
    for id, entry in pairs(self.pinned) do
      if pid and entry.pid == pid then self:unpin(id, "app quit") end
    end
    self:pruneStale()
  end
end

-- Diagnostics

function obj:runDiagnose()
  local out = {}
  local function say(fmt, ...)
    out[#out + 1] = string.format(fmt, ...)
  end

  say(
    "running=%s  accessibility=%s  menubar=%s  pinned=%d",
    tostring(self.running),
    tostring(hs.accessibilityState()),
    tostring(self.menubarItem ~= nil),
    self.pinnedCount
  )
  say(
    "pollTimer=%s  focusFilter=%s",
    tostring(self.pollTimer ~= nil and self.pollTimer:running()),
    tostring(self.focusFilter ~= nil)
  )
  say(
    "events seen: focus=%d appActivated=%d raiseCalls=%d frameRestores=%d",
    self.stats.focusEvents,
    self.stats.appActivations,
    self.stats.raiseCalls,
    self.stats.frameRestores
  )

  local focused = hs.window.focusedWindow()
  local focusedApp = focused and focused:application() and focused:application():name()
  say("focused window: %s (%s)", tostring(focused and focused:title()), tostring(focusedApp))

  if self.pinnedCount == 0 then
    say("")
    say("NOTHING IS PINNED - pin a window first, then run this again.")
  end

  for _, entry in ipairs(self:sortedPins()) do
    local win = resolve(entry)
    say("")
    say("pin: %s - %s", entry.appName, entry.title)
    if not win then
      say("  window no longer resolves")
    else
      say(
        "  onTop=%s visible=%s fullscreen=%s currentSpace=%s minimized=%s",
        tostring(entry.onTop),
        tostring(win:isVisible()),
        tostring(win:isFullScreen()),
        tostring(self:isOnCurrentSpace(win)),
        tostring(entry.minimized)
      )
      if type(entry.nativeFloat) == "table" then
        say(
          "  native float: USING '%s' (%s)",
          table.concat(entry.nativeFloat.path, " > "),
          entry.nativeFloat.enabledByUs and "we turned it on" or "was already on"
        )
      elseif entry.nativeFloat == false then
        say("  native float: none found in this app's menus")
      else
        say("  native float: still searching (or search failed)")
      end

      local before = zOrderExcludingHammerspoon()
      local zBefore = zIndexOf(entry.id, before)
      local topApp = before[1] and before[1]:application() and before[1]:application():name()
      say("  window on top right now: %s", tostring(topApp))
      say("  z-order before raise: %s of %d", tostring(zBefore), #before)

      pcall(win.becomeMain, win)
      pcall(win.raise, win)

      local after = zOrderExcludingHammerspoon()
      local zAfter = zIndexOf(entry.id, after)
      say("  z-order after raise:  %s of %d", tostring(zAfter), #after)

      if not zBefore then
        say("  >>> NOT ON SCREEN: minimized, hidden or on another Space, so there is nothing to measure.")
      elseif zBefore == 1 then
        say("  >>> ALREADY ON TOP: cover it with another window, then run this again.")
      elseif zAfter == 1 then
        say("  >>> RAISE WORKS. On-top is achievable; the bug is in my logic.")
      elseif zAfter and zAfter < zBefore then
        say("  >>> PARTIAL: climbed %d -> %d but not to the front.", zBefore, zAfter)
        say("      Consistent with AXRaise only reordering within its own app.")
      else
        say("  >>> RAISE HAS NO EFFECT across applications (OS limitation).")
      end
      if topApp and topApp ~= entry.appName then
        say("      (the covering window belongs to a DIFFERENT app: %s)", topApp)
      end
    end
  end

  local text = table.concat(out, "\n")
  print("\n--- PinnedWindows diagnose ---\n" .. text .. "\n--- end ---")
  return text
end

-- Spoon API

--- PinnedWindows:init() -> self
--- Method
--- Prepares the Spoon. Called automatically by `hs.loadSpoon()`.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
---
--- Notes:
---  * Starts nothing. The menubar item, the watchers and the timers start with `PinnedWindows:start()`.
---  * Does not reset state. `hs.loadSpoon()` returns a cached object on a second load, so a reset here would orphan the watchers of pinned windows.
function obj:init()
  return self
end

--- PinnedWindows:start() -> self
--- Method
--- Adds the menubar item and starts watching for the events that pinning depends on.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
---
--- Notes:
---  * Restarts the Spoon if it is already running.
---  * Polling and focus tracking begin when you pin the first window.
---  * Shows an alert if Accessibility permission is missing, because the Spoon cannot work without it.
function obj:start()
  if self.running then self:stop() end

  -- The autosave name keys the saved menu bar position: renaming it moves the icon back
  self.menubarItem = hs.menubar.new(true, "pinnedwindows")
  if self.menubarItem then
    -- Wrapped: a throw inside the menu callback would leave a dead menubar icon
    self.menubarItem:setMenu(function(mods)
      local ok, menu = pcall(self.buildMenu, self, mods)
      if ok then return menu end
      self.logger.wf("menu build failed: %s", tostring(menu))
      return {
        { title = "Menu failed to build - see console", disabled = true },
        { title = "-" },
        {
          title = "Unpin All",
          fn = function()
            self:unpinAll()
          end,
        },
      }
    end)
  end

  self.appWatcher = hs.application.watcher.new(function(name, event, app)
    self:onAppEvent(name, event, app)
  end)
  self.appWatcher:start()

  if hs.spaces and hs.spaces.watcher then
    self.spaceWatcher = hs.spaces.watcher.new(function()
      -- Delayed, since focusedSpace() lags a switch; restarted, so a swipe costs one enforceAll()
      if self.spaceTimer then self.spaceTimer:stop() end
      self.spaceTimer = hs.timer.doAfter(self.spaceSettle, function()
        self.spaceTimer = nil
        self:enforceAll()
      end)
    end)
    self.spaceWatcher:start()
  end

  self.screenWatcher = hs.screen.watcher.new(function()
    self:onScreensChanged()
  end)
  self.screenWatcher:start()

  self.running = true
  self:updateMenubarTitle()

  if not hs.accessibilityState() then
    hs.alert.show("PinnedWindows needs Accessibility permission")
    self.logger.w("accessibility permission not granted; nothing will work until it is")
  end

  self.logger.i("started")
  return self
end

--- PinnedWindows:stop() -> self
--- Method
--- Unpins everything and removes the menubar item, every watcher and every timer.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
---
--- Notes:
---  * Any hotkeys bound with `PinnedWindows:bindHotkeys()` stay bound; rebind or delete them separately if you want them gone.
function obj:stop()
  self:unpinAll()
  self:stopEnforcement()

  if self.menubarItem then
    self.menubarItem:delete()
    self.menubarItem = nil
  end
  if self.focusFilter and self.onFocusEvent then
    -- By (event, fn): by event alone would drop another module's callbacks on a shared filter
    pcall(self.focusFilter.unsubscribe, self.focusFilter, hs.window.filter.windowFocused, self.onFocusEvent)
  end
  self.focusFilter, self.onFocusEvent = nil, nil

  -- Field NAMES, not handles: ipairs over handles halts at the first nil and skips the rest
  for _, name in ipairs({ "appWatcher", "spaceWatcher", "screenWatcher" }) do
    local watcher = self[name]
    -- pcall: stop() reaches into a framework that may already be tearing down
    if watcher then pcall(watcher.stop, watcher) end
    self[name] = nil
  end

  for _, name in ipairs({ "screenTimer", "spaceTimer" }) do
    local timer = self[name]
    if timer then timer:stop() end
    self[name] = nil
  end

  self.warned = {}
  self.running = false
  self.logger.i("stopped")
  return self
end

--- PinnedWindows:bindHotkeys(mapping) -> self
--- Method
--- Binds hotkeys for PinnedWindows.
---
--- Parameters:
---  * mapping - A table containing hotkey modifier/key details for the following items:
---    * togglePin - Pin or unpin the frontmost window
---    * unpinAll - Unpin every pinned window
---
--- Returns:
---  * The PinnedWindows object
---
--- Notes:
---  * For example: `spoon.PinnedWindows:bindHotkeys({ togglePin = { { "cmd", "alt", "shift" }, "P" } })`
function obj:bindHotkeys(mapping)
  local spec = {
    togglePin = hs.fnutils.partial(self.togglePinFrontmost, self),
    unpinAll = hs.fnutils.partial(self.unpinAll, self),
  }
  hs.spoons.bindHotkeysToSpec(spec, mapping)
  -- HSKeybindings.spoon walks loaded Spoons looking for a `mapping` field to display
  self.mapping = mapping
  return self
end

--- PinnedWindows:togglePinFrontmost() -> self
--- Method
--- Pins the frontmost window, or unpins it if it is already pinned.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
function obj:togglePinFrontmost()
  local win = hs.window.frontmostWindow()
  if win then
    self:togglePin(win)
  else
    hs.alert.show("No frontmost window")
  end
  return self
end

--- PinnedWindows:unpinAll() -> self
--- Method
--- Unpins every currently pinned window.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
function obj:unpinAll()
  for id in pairs(self.pinned) do
    self:unpin(id, "unpin all")
  end
  return self
end

--- PinnedWindows:diagnose([delay]) -> string
--- Method
--- Reports why always-on-top is or is not working, by measuring real window z-order before and after a raise.
---
--- Parameters:
---  * delay - Optional seconds to wait before measuring. Defaults to `0`, which measures immediately.
---
--- Returns:
---  * The report text when run immediately, or a short acknowledgement when a delay was given. Either way the full report is printed to the Console.
---
--- Notes:
---  * To measure while another app is in front, give a delay and click the app that covers your pinned window. Without a delay, Hammerspoon itself is in front. For example: `spoon.PinnedWindows:diagnose(6)`
function obj:diagnose(delay)
  delay = tonumber(delay) or 0
  if delay <= 0 then return self:runDiagnose() end
  hs.alert.show(("Diagnosing in %gs - click the app that covers your pinned window"):format(delay), delay)
  -- Held by its own callback: a timer that nothing references can be collected before it fires
  local wait
  wait = hs.timer.doAfter(delay, function()
    wait = nil
    self:runDiagnose()
  end)
  return string.format("measuring in %gs; results will print to this console", delay)
end

--- PinnedWindows:resetStats() -> self
--- Method
--- Resets the event counters, so the next `diagnose()` reflects only what happened since.
---
--- Parameters:
---  * None
---
--- Returns:
---  * The PinnedWindows object
function obj:resetStats()
  self.stats = newStats()
  return self
end

--- PinnedWindows:status() -> table
--- Method
--- Returns the Spoon's current state, for use in the Hammerspoon Console.
---
--- Parameters:
---  * None
---
--- Returns:
---  * A table with `running`, `pinnedCount`, `polling` and `pins` keys
function obj:status()
  return {
    running = self.running,
    pinnedCount = self.pinnedCount,
    polling = self.pollTimer ~= nil and self.pollTimer:running() or false,
    pins = self:sortedPins(),
  }
end

return obj
