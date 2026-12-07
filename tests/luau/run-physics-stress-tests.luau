-- Long randomised play on the same world the server and the client prediction build.
-- It looks for engine defects that short scripted tests miss: non-finite values, a ball that
-- moves farther in one tick than physics allows (a visible "teleport"), discs that sink into
-- each other or leave the field, and a client replay that drifts from the server run.
local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local Geometry = require("../../src/ReplicatedStorage/HaxballLab/ClassicReference230")

local passed = 0
local function check(name, condition, detail)
	assert(condition, "FAIL " .. name .. (detail and (" :: " .. tostring(detail)) or ""))
	passed += 1
	print("PASS " .. name)
end

local function buildWorld(continuous)
	local p = Profile.PhysicsBaseline.active
	local w = Core.newWorld({
		useBounds = false,
		solverMode = "classicDiscrete",
		continuousCollisionSubsteps = continuous,
		maxSubsteps = Profile.PhysicsBaseline.labSolver.maxSubsteps,
		breakawayAssist = Profile.BreakawayAssist,
	})
	Core.addDisc(w, {
		id = "ball", kind = "ball", radius = p.ball.radius, invMass = p.ball.invMass,
		damping = p.ball.damping, bCoef = p.ball.bounce, kickable = true, collisionGroup = 1,
	})
	Core.setReferenceGeometry(w, Geometry)
	for _, post in ipairs(Geometry.posts) do
		local s = table.clone(post)
		s.kind = "post"
		s.invMass = 0
		s.damping = 1
		Core.addDisc(w, s)
	end
	for slot = 1, Profile.PlayerCount do
		local spawn = Profile.SpawnPoints[slot]
		Core.addDisc(w, {
			id = slot, kind = "player", team = slot <= Profile.PlayersPerTeam and "red" or "blue",
			x = spawn.x, y = spawn.y,
			radius = p.player.radius, invMass = p.player.invMass, damping = p.player.damping,
			bCoef = p.player.bounce, acceleration = p.player.acceleration,
			kickAcceleration = p.player.kickAcceleration, kickDamping = p.player.kickDamping,
			kickStrength = p.player.kickStrength, kickback = p.player.kickback,
			kickRangeExtra = p.kickRangeExtra,
			collisionGroup = slot <= Profile.PlayersPerTeam and Profile.CollisionGroups.red or Profile.CollisionGroups.blue,
			collisionMask = Profile.CollisionMasks.player,
		})
	end
	return w
end

local function lcg(seed)
	local state = seed
	return function()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
end

-- One scripted input per player that changes every 8-40 ticks, including kick bursts.
local function makeDriver(seed)
	local random = lcg(seed)
	local held = {}
	local function nextInput(slot, tick)
		local entry = held[slot]
		if not entry or tick >= entry.untilTick then
			entry = {
				x = math.floor(random() * 3) - 1,
				y = math.floor(random() * 3) - 1,
				kick = random() < 0.45,
				untilTick = tick + 8 + math.floor(random() * 32),
			}
			held[slot] = entry
		end
		return entry
	end
	return function(tick)
		local inputs = {}
		for slot = 1, Profile.PlayerCount do
			local e = nextInput(slot, tick)
			inputs[slot] = { x = e.x, y = e.y, kick = e.kick }
		end
		return inputs
	end
end

local function discs(world)
	local ball, players = nil, {}
	for _, d in ipairs(world.discs) do
		if d.kind == "ball" then ball = d elseif d.kind == "player" then players[#players + 1] = d end
	end
	return ball, players
end

local function finiteNumber(v)
	return v == v and v > -1e9 and v < 1e9
end

local TICKS = 30000
local world = buildWorld(true)
local ball, players = discs(world)
local driver = makeDriver(7)
local stats = {
	nonFinite = 0, maxBallStep = 0, maxBallStepTick = 0, maxBallSpeed = 0,
	maxPlayerPen = 0, maxBallPen = 0, maxPlayerStep = 0, outside = 0, maxSubsteps = 0,
}
local prevBall = { x = ball.x, y = ball.y }
local prevPlayers = {}
for i, p in ipairs(players) do prevPlayers[i] = { x = p.x, y = p.y } end

for tick = 1, TICKS do
	Core.stepWorld(world, driver(tick))
	stats.maxSubsteps = math.max(stats.maxSubsteps, world.lastSubsteps or 1)
	for _, d in ipairs(world.discs) do
		if not (finiteNumber(d.x) and finiteNumber(d.y) and finiteNumber(d.vx) and finiteNumber(d.vy)) then
			stats.nonFinite += 1
		end
	end
	local step = math.sqrt((ball.x - prevBall.x) ^ 2 + (ball.y - prevBall.y) ^ 2)
	if step > stats.maxBallStep then
		stats.maxBallStep, stats.maxBallStepTick = step, tick
	end
	prevBall.x, prevBall.y = ball.x, ball.y
	stats.maxBallSpeed = math.max(stats.maxBallSpeed, math.sqrt(ball.vx ^ 2 + ball.vy ^ 2))
	for i, p in ipairs(players) do
		local s = math.sqrt((p.x - prevPlayers[i].x) ^ 2 + (p.y - prevPlayers[i].y) ^ 2)
		stats.maxPlayerStep = math.max(stats.maxPlayerStep, s)
		prevPlayers[i].x, prevPlayers[i].y = p.x, p.y
		if math.abs(p.x) > 440 or math.abs(p.y) > 220 then stats.outside += 1 end
		local dist = math.sqrt((p.x - ball.x) ^ 2 + (p.y - ball.y) ^ 2)
		stats.maxBallPen = math.max(stats.maxBallPen, p.radius + ball.radius - dist)
		for j = i + 1, #players do
			local q = players[j]
			local pd = math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2)
			stats.maxPlayerPen = math.max(stats.maxPlayerPen, p.radius + q.radius - pd)
		end
	end
end

print(string.format(
	"STRESS ticks=%d nonFinite=%d ballStepMax=%.2f@%d ballSpeedMax=%.2f playerStepMax=%.2f playerPen=%.3f ballPen=%.3f outside=%d substepsMax=%d",
	TICKS, stats.nonFinite, stats.maxBallStep, stats.maxBallStepTick, stats.maxBallSpeed,
	stats.maxPlayerStep, stats.maxPlayerPen, stats.maxBallPen, stats.outside, stats.maxSubsteps))

check("stress: no value ever becomes NaN or infinite", stats.nonFinite == 0, stats.nonFinite)
check("stress: the ball never moves farther in one tick than a kick allows", stats.maxBallStep < 45, stats.maxBallStep)
check("stress: players never sink into each other", stats.maxPlayerPen < 1.5, stats.maxPlayerPen)
check("stress: players never leave the field", stats.outside == 0, stats.outside)

-- Same inputs, two fresh worlds: the engine must be fully deterministic.
do
	local a, b = buildWorld(true), buildWorld(true)
	local da, db = makeDriver(99), makeDriver(99)
	local ballA, ballB = discs(a), discs(b)
	local same = true
	for tick = 1, 6000 do
		Core.stepWorld(a, da(tick))
		Core.stepWorld(b, db(tick))
		if ballA.x ~= ballB.x or ballA.y ~= ballB.y then same = false break end
	end
	check("determinism: two identical runs never diverge", same)
end

-- Client replay: copy the state the network carries (position, velocity, kick state) into a fresh world
-- partway through a run, then replay the same inputs. It must track the original run closely.
do
	local source, replica = buildWorld(true), buildWorld(true)
	local driver2 = makeDriver(2026)
	local script = {}
	for tick = 1, 3000 do script[tick] = driver2(tick) end
	for tick = 1, 1500 do Core.stepWorld(source, script[tick]) end
	for i, d in ipairs(source.discs) do
		local r = replica.discs[i]
		r.x, r.y, r.vx, r.vy = d.x, d.y, d.vx, d.vy
		if d.kind == "player" then
			r.kickHeld, r.kickArmed, r.kickCooldown = d.kickHeld, d.kickArmed, d.kickCooldown
		end
	end
	replica.tick = source.tick
	local worst = 0
	local ballS, ballR = discs(source), discs(replica)
	for tick = 1501, 3000 do
		Core.stepWorld(source, script[tick])
		Core.stepWorld(replica, script[tick])
		worst = math.max(worst, math.sqrt((ballS.x - ballR.x) ^ 2 + (ballS.y - ballR.y) ^ 2))
	end
	print(string.format("REPLAY worst ball divergence over 1500 ticks: %.6f", worst))
	check("replay: a restored client world stays on the server run", worst < 0.001, worst)
end

print("PASS: physics stress, " .. passed .. " checks")
