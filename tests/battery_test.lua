-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

-- A battery that reads what the test sets, an output device and voices that finish when told to
local function setup()
  local state = { volume = 80, muted = false, voices = {} }
  local device = {
    muted = function()
      return state.muted
    end,
    setMuted = function(_, muted)
      state.muted = muted
    end,
    setVolume = function(_, volume)
      state.volume = volume
    end,
    volume = function()
      return state.volume
    end,
  }
  fake.install({
    audiodevice = {
      defaultOutputDevice = function()
        return device
      end,
    },
    screen = { mainScreen = function() end },
    speech = {
      new = function()
        if state.noVoice then return nil end
        local voice = {
          setCallback = function(self, fn)
            self.fn = fn
          end,
          speak = function()
            return true
          end,
          stop = function(self)
            self:finish()
          end,
          finish = function(self)
            self.fn(self, "didFinish")
          end,
        }
        table.insert(state.voices, voice)
        return voice
      end,
    },
  })
  local battery = fake.load("BatteryMonitor")
  battery.suppressAudio = false
  return battery, state
end

test("battery: two alerts in a row give the volume back", function()
  local battery, state = setup()
  battery:evaluateRules({ onBattery = true, percentage = 12 }, true)
  battery:evaluateRules({ onBattery = true, percentage = 4 })
  equal(#state.voices, 2, "alerts spoken")
  equal(state.volume, 50, "volume during the second alert")
  state.voices[2]:finish()
  equal(state.volume, 80, "volume afterwards")
end)

test("battery: a missing voice leaves the volume alone", function()
  local battery, state = setup()
  state.noVoice = true
  battery:speak("hello", 25)
  equal(state.volume, 80, "volume")
end)

test("battery: a rule fires on a crossing, then at its interval", function()
  local battery = setup()
  local fired = 0
  battery.rules = {
    {
      onBattery = true,
      percentage = 5,
      repeatEvery = 60,
      fn = function()
        fired = fired + 1
      end,
    },
  }
  local function read(percentage, arming)
    battery:evaluateRules({ onBattery = true, percentage = percentage }, arming)
    return fired
  end
  equal(read(5, true), 0, "already crossed at start")
  equal(read(6), 0, "just above the threshold")
  fake.advance(60)
  equal(read(5), 1, "exactly at the threshold")
  fake.advance(30)
  equal(read(5), 1, "before the interval")
  equal(read(6), 1, "recovered")
  equal(read(5), 1, "crossed again within the interval")
  fake.advance(30)
  equal(read(5), 2, "after the interval")
  battery:evaluateRules({ onBattery = false, percentage = 3 })
  equal(fired, 2, "on mains power")
end)
