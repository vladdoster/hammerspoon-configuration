-- vim: set expandtab filetype=lua shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120:
package.path = arg[0]:match("^(.-)[^/]*$") .. "?.lua;" .. package.path
local fake = require("fake_hs")
local equal, test = fake.equal, fake.test

-- DeminimizeWindow, SummonWindow and Yabai each carry their own copy of yabaiRun(), so each has to pass

-- Runs the command for real, and answers from a timer like hs.task does. A hung command never answers
local function setup(name, script)
  local state = { terminated = 0 }
  fake.install({
    fs = {
      attributes = function(_, what)
        return what == "mode" and "file" or "rwxr-xr-x"
      end,
    },
    styledtext = { defaultFonts = { menuBar = { name = "font" } } },
    task = {
      new = function(path, done, args)
        state.output = args[3]
        local task = {}
        function task.isRunning()
          return script == nil
        end
        function task.start()
          if not script then return task end
          local errors = os.tmpname()
          local words = { path }
          for _, word in ipairs(args) do
            words[#words + 1] = "'" .. word:gsub("'", "'\\''") .. "'"
          end
          local _, _, code = os.execute(table.concat(words, " ") .. " 2>" .. errors)
          local file = io.open(errors)
          local text = file:read("a")
          file:close()
          os.remove(errors)
          hs.timer.doAfter(0.01, function()
            done(code, "", text)
          end)
          return task
        end
        function task.terminate()
          state.terminated = state.terminated + 1
        end
        return task
      end,
    },
  })
  local spoon = fake.load(name)
  spoon.yabaiPath = "/bin/sh"
  local answers = {}
  spoon:yabaiRun({ "-c", script or "" }, function(ok, out, err)
    answers[#answers + 1] = { ok = ok, out = out, err = err }
  end)
  fake.advance(10)
  equal(#answers, 1, "number of answers")
  equal(io.open(state.output), nil, "temporary file")
  equal(next(spoon.yabaiTasks), nil, "commands left over")
  return answers[1], state
end

for _, name in ipairs({ "DeminimizeWindow", "SummonWindow", "Yabai" }) do
  test("yabaiRun in " .. name .. ": a long answer arrives whole", function()
    local answer = setup(name, 'i=0; while [ $i -lt 9000 ]; do echo "0123456789"; i=$((i+1)); done')
    equal(answer.ok, true, "ok")
    equal(#answer.out, 99000, "bytes")
  end)

  test("yabaiRun in " .. name .. ": a refusal gives the reason", function()
    local answer = setup(name, "echo no such window >&2; exit 3")
    equal(answer.ok, false, "ok")
    equal(answer.err, "exit 3: no such window", "reason")
  end)

  test("yabaiRun in " .. name .. ": a hung command is stopped", function()
    local answer, state = setup(name, nil)
    equal(answer.ok, false, "ok")
    equal(state.terminated, 1, "times stopped")
  end)
end
