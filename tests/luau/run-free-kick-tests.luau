-- Tiro libre: colocación y restricciones.
--   luau tests/luau/run-free-kick-tests.luau
local FreeKick = require("../../src/ServerScriptService/HaxballLab/FreeKick2D")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
end
local function disc(team, x, y)
	return { team = team, x = x, y = y, vx = 0, vy = 0, radius = 15, enabled = true, ownerUserId = 1 }
end
local function world(takerX, takerY)
	return {
		ball = { x = 0, y = 0, vx = 3, vy = 3, radius = 10 },
		players = { disc("red", takerX, takerY), disc("blue", 340, 0), disc("blue", takerX + 5, takerY), disc("red", takerX, takerY + 5) },
	}
end
local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local state = world(0, 0)
local fk = FreeKick.start(state, 1, function(low) return low end)
check("starts", fk ~= nil)
check("ball stopped on the spot", state.ball.x == 0 and state.ball.vx == 0)
check("keeper is never the barrier", fk.barrierSlot == 3)
check("barrier stands between ball and goal", state.players[3].x == 75 and state.players[3].y == 0)
check("team mates leave the area", distance(state.players[4], state.ball) >= 74.99)
check("taker stays next to the ball", distance(state.players[1], state.ball) < 40)
state.players[3].x, state.players[3].y = 200, 500
FreeKick.hold(state, fk)
check("barrier only slides sideways", state.players[3].x == 75 and state.players[3].y == FreeKick.BarrierSlide)

local close = world(360, 0)
local near = FreeKick.start(close, 1, function(low) return low end)
check("spot is moved back from the rival goal", near.x == 370 - FreeKick.MinGoalDistance)
check("far kicks hit harder", FreeKick.boost(600) == FreeKick.MaxBoost and FreeKick.boost(100) == 1)

local corner = world(-400, 180)
local edge = FreeKick.start(corner, 1, function(low) return low end)
for slot = 2, 4 do
	local p = corner.players[slot]
	check("players stay inside the stadium", math.abs(p.x) <= 420 and math.abs(p.y) <= 200)
	if slot ~= edge.barrierSlot then
		check("players stay out of the area", distance(p, corner.ball) >= 74.99)
	end
end
print(string.format("PASS %d free kick checks", passed))
