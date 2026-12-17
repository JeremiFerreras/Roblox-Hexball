local Effects = require("../../src/ReplicatedStorage/HaxballLab/GoalEffects")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

local made, alive = 0, 0
local ui = {
	new = function(className)
		-- Only frames are counted: corners and strokes go with their frame.
		if className ~= "Frame" and className ~= "TextLabel" then
			return {}
		end
		made += 1
		alive += 1
		return { Destroy = function() alive -= 1 end }
	end,
	color = function(r, g, b) return { r, g, b } end,
	offset = function(x, y) return { x = x, y = y } end,
	vector = function(x, y) return { x = x, y = y } end,
	udim = function(s, o) return { s = s, o = o } end,
}
local function toScreen(x, y) return x, -y end
local colors = { team = "team", ball = "ball" }
local ball = { x = 380, y = 0 }

local classic = Effects.get(Effects.DEFAULT)
check("unknown ids fall back to the default", Effects.get("nope") == classic)
check("the default fits inside the goal pause", classic.delay + classic.duration <= 1.5)
check("the ball starts visible and ends gone",
	Effects.ballAlpha(classic, 0) == 1 and Effects.ballAlpha(classic, 1) == 0)

local player = Effects.newPlayer(ui, {})
local request = { key = "a", elapsed = 0, team = "red", dirX = 1 }
player:update(request, ball, toScreen, 1, colors)
check("nothing is drawn while the ball is going in", made == 0)
request.elapsed = 0.5
local alpha = player:update(request, ball, toScreen, 1, colors)
check("the burst draws and the ball has faded", alive > 0 and alpha == 0)
local built = made
player:update(request, ball, toScreen, 1, colors)
check("visuals are built once", made == built)
request.elapsed = 1.4
alpha = player:update(request, ball, toScreen, 1, colors)
check("visuals are cleared when it ends and the ball stays hidden", alive == 0 and alpha == 0)
request.key, request.elapsed = "b", 0.5
player:update(request, ball, toScreen, 1, colors)
check("leaving the pause clears everything and shows the ball",
	player:update(nil, ball, toScreen, 1, colors) == 1 and alive == 0)

-- A second effect only has to register itself. This one keeps the ball.
Effects.register("test-keep", {
	duration = 1,
	build = function(kit) return { kit.dot("Test", "c") } end,
	draw = function(parts, t, kit, at) kit.place(parts[1], at.x, at.y, 10, t) end,
})
request.key, request.id, request.elapsed = "c", "test-keep", 0.5
check("an effect without ballFade keeps the ball", player:update(request, ball, toScreen, 1, colors) == 1 and alive > 0)
player:stop()
check("duplicated ids are rejected", not pcall(Effects.register, "classic", classic))

local tracker = Effects.newTracker()
local state = { matchPhase = "goalPause", matchId = 1, round = 1, lastGoal = { team = "blue", side = "left", tick = 90 } }
local first = tracker:frame(state, 10, false)
check("a goal pause starts the clock", first.elapsed == 0 and first.team == "blue" and first.dirX == -1)
check("the clock runs", tracker:frame(state, 10.5, false).elapsed == 0.5)
check("nothing is drawn over the replay film", tracker:frame(state, 11, true) == nil)
check("after the film the effect does not start again", tracker:frame(state, 14, false).elapsed == 4)
state.matchPhase = "kickoff"
check("no effect outside the goal pause", tracker:frame(state, 15, false) == nil)

-- Every registered effect draws through its whole life, fits in the replay's lead and cleans up.
for _, id in ipairs(Effects.ids()) do
	if id ~= "test-keep" then
		local definition = Effects.get(id)
		local length = (definition.delay or 0) + definition.duration
		check(id .. " ends before the replay starts", length <= 70 / 60)
		local one = Effects.newPlayer(ui, {})
		for step = 0, 90 do
			one:update({ key = id, id = id, elapsed = step / 60, team = "blue", dirX = -1 }, ball, toScreen, 1.5, colors)
		end
		check(id .. " cleans up", alive == 0)
	end
end

print(string.format("Goal effects: %d checks passed", passed))
