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

-- A steady 60 Hz path should produce 14 positions at consistent temporal intervals.
local trail = BallTrail.new()
local dots
for tick = 0, 60 do
    dots = trail:sample(tick, 0, tick / 60, 10, 1, false, true, 10)
end
check("trail returns a fixed 14-dot pool", dots ~= nil and #dots == 14)
check("first dot position is 50 ms behind the displayed ball", dots and near(dots[1].x, 57))
check("last dot reaches the 700 ms history point", dots and dots[14].visible and near(dots[14].x, 18))
check("dots fade by age through their strength", dots and dots[1].strength > dots[14].strength)

-- Non-60-Hz sampling remains smooth because each dot is interpolated by timestamp.
local irregular = BallTrail.new()
local irregularDots
for tick = 0, 30 do
    local time = tick / 30
    irregularDots = irregular:sample(time * 60, 0, time, 11, 1, false, true, 10)
end
check("30 Hz samples interpolate the same 50 ms position", irregularDots and near(irregularDots[1].x, 57))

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

-- Frame-time guard: fast frames keep every dot, slow frames keep every second one until the next match.
local function visibleCount(controller, round)
    local count = 0
    for index = 1, 130 do
        controller:sample(index * 4, 0, index * 0.01, 77, round, false, true, 10)
    end
    for _, dot in ipairs(controller.dots) do
        count += dot.visible and 1 or 0
    end
    return count
end
local fast = BallTrail.new()
fast:sample(0, 0, 0, 77, 1, false, true, 10)
for _ = 1, 200 do fast:observe(1 / 60) end
local slow = BallTrail.new()
slow:sample(0, 0, 0, 77, 1, false, true, 10)
for _ = 1, 200 do slow:observe(1 / 30) end
local fastDots, slowDots = visibleCount(fast, 1), visibleCount(slow, 1)
check("fast frames keep the full trail", fast.stride == 1 and fastDots >= 8, tostring(fastDots))
check("slow frames halve the trail", slow.stride == 2 and slowDots > 0 and slowDots <= math.ceil(fastDots / 2) + 1, tostring(slowDots) .. "/" .. tostring(fastDots))
slow:sample(0, 0, 5, 78, 1, false, true, 10)
check("a new match restores the full trail", slow.stride == 1)

print(string.format("BallTrail tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    error("BallTrail tests failed")
end
