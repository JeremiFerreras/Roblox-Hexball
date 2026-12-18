local BallTrail = require("../../src/ReplicatedStorage/HaxballLab/BallTrail")

local passed, failed = 0, 0
local function check(name, condition)
    if condition then
        passed += 1
        print("PASS " .. name)
    else
        failed += 1
        print("FAIL " .. name)
    end
end

local function near(a, b, epsilon)
    return math.abs(a - b) <= (epsilon or 1e-4)
end

-- A steady 60 Hz path should produce 22 positions at consistent temporal intervals.
local trail = BallTrail.new()
local dots
for tick = 0, 60 do
    dots = trail:sample(tick, 0, tick / 60, 10, 1, false, true, 10)
end
check("trail returns a fixed 22-dot pool", dots ~= nil and #dots == 22)
check("first dot is about 32 ms behind the displayed ball", dots and near(dots[1].x, 60 - 60 * (0.7 / 22)))
check("second dot is evenly spaced behind the first", dots and near(dots[2].x, 60 - 60 * (2 * 0.7 / 22)))
check("last dot still reaches the 700 ms history point", dots and dots[22].visible and near(dots[22].x, 18))
check("classic dot fade remains gradual from newest to oldest", dots and dots[1].strength > dots[11].strength and dots[11].strength > dots[22].strength and dots[1].strength > 0.9 and dots[22].strength > 0)

-- Non-60-Hz sampling remains smooth because each dot is interpolated by timestamp.
local irregular = BallTrail.new()
local irregularDots
for tick = 0, 30 do
    local time = tick / 30
    irregularDots = irregular:sample(time * 60, 0, time, 11, 1, false, true, 10)
end
check("30 Hz samples interpolate the same 32 ms position", irregularDots and near(irregularDots[1].x, 60 - 60 * (0.7 / 22)))

-- A stationary ball must not leave an opaque stack of dots on top of itself.
local stationary = BallTrail.new()
local stationaryDots
for tick = 0, 60 do
    stationaryDots = stationary:sample(0, 0, tick / 60, 12, 1, false, true, 10)
end
local anyStationaryDot = false
for _, dot in ipairs(stationaryDots) do
    anyStationaryDot = anyStationaryDot or dot.visible
end
check("stationary ball hides coincident trail points", not anyStationaryDot)

-- Match, round and replay transitions must not connect unrelated timelines.
local freshContext = trail:sample(500, 0, 1.02, 10, 2, false, true, 10)
local oldContextVisible = false
for _, dot in ipairs(freshContext) do
    oldContextVisible = oldContextVisible or dot.visible
end
check("round change clears the previous trajectory", not oldContextVisible)
local replayContext = trail:sample(501, 0, 1.04, 10, 2, true, true, 10)
local replayVisible = false
for _, dot in ipairs(replayContext) do
    replayVisible = replayVisible or dot.visible
end
check("entering replay starts a fresh trajectory", not replayVisible)

-- Disabling or hiding clears history immediately; turning it back on starts from zero.
check("disabling trail reports a real change", trail:setEnabled(false) == true)
check("disabled trail returns nil", trail:sample(502, 0, 1.06, 10, 2, true, true, 10) == nil)
check("re-enabling trail reports a real change", trail:setEnabled(true) == true)
local firstAfterEnable = trail:sample(503, 0, 1.08, 10, 2, true, true, 10)
local visibleAfterEnable = false
for _, dot in ipairs(firstAfterEnable) do
    visibleAfterEnable = visibleAfterEnable or dot.visible
end
check("re-enabled trail does not restore old points", not visibleAfterEnable)
check("hidden ball returns nil and clears history", trail:sample(504, 0, 1.10, 10, 2, true, false, 10) == nil)

local afterHidden = trail:sample(505, 0, 1.12, 10, 2, true, true, 10)
local visibleAfterHidden = false
for _, dot in ipairs(afterHidden) do
    visibleAfterHidden = visibleAfterHidden or dot.visible
end
check("visible ball after a hidden frame starts fresh", not visibleAfterHidden)

print(string.format("BallTrail tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    error("BallTrail tests failed")
end
