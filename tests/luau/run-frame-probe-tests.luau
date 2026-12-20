local Probe = require("../../src/ReplicatedStorage/HaxballLab/FrameProbe")
local passed = 0
local function check(name, ok, detail)
    if not ok then
        error("FAIL " .. name .. (detail and (" :: " .. tostring(detail)) or ""))
    end
    passed += 1
    print("PASS " .. name)
end

local now, lines = 0, {}
local probe = Probe.new(function() return now end, function(text) table.insert(lines, text) end)

-- Off: nothing is recorded or printed.
probe:begin(0.1); now += 0.1; probe:mark("x"); probe:finish()
check("a disabled probe stays silent", #lines == 0 and #probe.frames == 0)

probe:setEnabled(true)
check("enabling announces itself", #lines == 1)

local function frame(dt, sections, noteTag)
    probe:begin(dt)
    if noteTag then probe:note(noteTag) end
    for _, s in ipairs(sections) do now += s[2]; probe:mark(s[1]) end
    now += math.max(0, dt - 0.001)
    probe:finish()
end
for _ = 1, 10 do frame(1 / 60, { { "render", 0.001 } }) end
check("smooth frames print nothing but the window report", #lines == 1)

frame(0.045, { { "predict", 0.001 }, { "render", 0.012 } }, "kick")
local spikeLine = lines[#lines]
check("a long frame is reported", spikeLine:find("frame 45.0 ms", 1, true) ~= nil, spikeLine)
check("the heaviest section comes first", spikeLine:find("render 12.0", 1, true) ~= nil, spikeLine)
check("recent events are listed", spikeLine:find("kick", 1, true) ~= nil, spikeLine)
probe:finish()

-- Scripts alone being slow is a spike even at a fine frame rate, and is blamed on the scripts.
now += 1
frame(1 / 60, { { "render", 0.010 } })
check("slow scripts are blamed on scripts", lines[#lines]:find("SCRIPTS", 1, true) ~= nil, lines[#lines])

-- A hitch with cheap scripts is blamed on what lies outside them.
now += 1
frame(0.06, { { "render", 0.001 } })
check("a hitch outside the scripts is labelled as such", lines[#lines]:find("OUTSIDE SCRIPTS", 1, true) ~= nil, lines[#lines])

-- The five-second report.
now += 6
frame(1 / 60, { { "render", 0.001 } })
check("a periodic summary with fps is printed", lines[#lines]:find("fps", 1, true) ~= nil, lines[#lines])

probe:setEnabled(false)
check("disabling stops everything", probe:isEnabled() == false)
print(string.format("FRAME_PROBE_TESTS_OK passed=%d", passed))
