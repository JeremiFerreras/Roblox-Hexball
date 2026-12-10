-- Direct regression tests for the production match-bot decision module.
-- The module is built with the analytic ball forecast so it loads in a plain Luau process.
local BotAI = require("../../src/ServerScriptService/HaxballLab/MatchBotAI")
local Performance = require("../../src/ServerScriptService/HaxballLab/MatchPerformance")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")

local passed = 0
local function check(name, condition, detail)
	assert(condition, "FAIL " .. name .. (detail and (": " .. detail) or ""))
	passed += 1
	print("PASS " .. name .. (detail and (" — " .. detail) or ""))
end

-- Keep legacy keeper coverage explicit; production BotAI.new defaults to keeperless play.
local function newAI(options)
	local useKeeper = options == nil or options.useKeeper ~= false
	return BotAI.new(Profile, { analyticTrajectory = true, useKeeper = useKeeper })
end

local function frame(players, ball, tick)
	return {
		tick = tick or 30,
		phase = "playing",
		kickoffTeam = nil,
		score = { red = 0, blue = 0 },
		ball = {
			x = ball.x, y = ball.y, vx = ball.vx or 0, vy = ball.vy or 0,
			radius = 10, enabled = true,
		},
		players = players,
	}
end

local function disc(slot, team, x, y, isBot)
	return {
		slot = slot, team = team, x = x, y = y,
		vx = 0, vy = 0, radius = 15, isBot = isBot == true,
		ownerUserId = isBot and -slot or (100 + slot),
	}
end

local function roles(ai, f, slots)
	ai:prepareFrame(f)
	local result = {}
	for _, slot in ipairs(slots) do
		ai:decide(f, ai.bots[slot])
		result[slot] = ai.bots[slot].role
	end
	return result
end

-- The module must work without the physics core (analytic forecast) and say so.
do
	local ai = newAI()
	check("setup: analytic forecast is used when the core is unavailable",
		ai.trajectoryMode == "analytic" and ai.trajectoryWorld == nil)
end

-- Blue: one presser, one cover, one keeper. Red mirror must assign the same roles.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	ai:AddBot(6, "blue", -6)
	ai:AddBot(7, "blue", -7)
	local f = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", 150, 0, true),
		[6] = disc(6, "blue", 100, 60, true),
		[7] = disc(7, "blue", 300, 0, true),
	}, { x = 4, y = 0 })
	local r = roles(ai, f, { 5, 6, 7 })
	check("roles: blue has one presser, one cover and a keeper",
		r[6] == "press" and r[5] == "cover" and r[7] == "keeper",
		string.format("5=%s 6=%s 7=%s", tostring(r[5]), tostring(r[6]), tostring(r[7])))

	local mirror = newAI()
	mirror:AddBot(1, "red", -1)
	mirror:AddBot(2, "red", -2)
	mirror:AddBot(3, "red", -3)
	local g = frame({
		[5] = disc(5, "blue", 0, 0, false),
		[1] = disc(1, "red", -150, 0, true),
		[2] = disc(2, "red", -100, 60, true),
		[3] = disc(3, "red", -300, 0, true),
	}, { x = -4, y = 0 })
	local m = roles(mirror, g, { 1, 2, 3 })
	check("roles: red mirrors blue",
		m[2] == "press" and m[1] == "cover" and m[3] == "keeper",
		string.format("1=%s 2=%s 3=%s", tostring(m[1]), tostring(m[2]), tostring(m[3])))
end

-- A cover bot never marks the rival carrier the presser is already challenging.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	ai:AddBot(3, "red", -3)
	local f = frame({
		[5] = disc(5, "blue", -100, 0, false),
		[6] = disc(6, "blue", 60, 50, false),
		[7] = disc(7, "blue", 60, -50, false),
		[1] = disc(1, "red", -250, 0, true),
		[2] = disc(2, "red", -180, 20, true),
		[3] = disc(3, "red", -330, 0, true),
	}, { x = -96, y = 0 })
	ai:prepareFrame(f)
	local plan = f.plans.red
	local marksCarrier = false
	local markCount = 0
	for _, opponent in pairs(plan.marks) do
		markCount += 1
		if opponent.slot == 5 then
			marksCarrier = true
		end
	end
	check("marking: nobody marks the carrier already under pressure",
		not marksCarrier and markCount >= 1,
		string.format("marks=%d", markCount))
end

-- Keeper stands in the goal mouth on the ball-side line, mirrored for both teams.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local me = disc(2, "red", -330, 0, true)
	local f = frame({ [2] = me, [1] = disc(1, "red", -100, 0, true) }, { x = 0, y = 100 })
	ai:prepareFrame(f)
	local x, y = ai:keeperSpot(f, me, 1)
	check("keeper: red keeper holds the goal mouth towards the ball side",
		x >= -340 and x <= -300 and y > 0 and y <= 46,
		string.format("x=%.1f y=%.1f", x, y))

	local blueAI = newAI()
	blueAI:AddBot(5, "blue", -5)
	blueAI:AddBot(6, "blue", -6)
	local blueMe = disc(6, "blue", 330, 0, true)
	local g = frame({ [6] = blueMe, [5] = disc(5, "blue", 100, 0, true) }, { x = 0, y = -100 })
	blueAI:prepareFrame(g)
	local bx, by = blueAI:keeperSpot(g, blueMe, -1)
	check("keeper: blue keeper mirrors red",
		bx >= 300 and bx <= 340 and by < 0 and by >= -46,
		string.format("x=%.1f y=%.1f", bx, by))
end

-- A shot towards the goal sends the keeper to the predicted crossing point.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local me = disc(2, "red", -330, 0, true)
	local f = frame({ [2] = me, [1] = disc(1, "red", -100, 0, true) }, { x = -100, y = 40, vx = -8, vy = 0 })
	ai:prepareFrame(f)
	local _, y = ai:keeperSpot(f, me, 1)
	check("keeper: moves to the predicted shot line", math.abs(y - 40) < 2, string.format("y=%.1f", y))
end

-- A loose ball in the box is cleared wide by the keeper; nobody else is sent in as well.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local f = frame({
		[5] = disc(5, "blue", 200, 0, false),
		[1] = disc(1, "red", -100, 0, true),
		[2] = disc(2, "red", -343.4, 6.5, true),
	}, { x = -320, y = 20 })
	ai:prepareFrame(f)
	local plan = f.plans.red
	local input = ai:decide(f, ai.bots[2])
	check("keeper: clears a ball inside the box", plan.keeperEngaged and input.kick == true)
	check("keeper: no second bot presses while the keeper owns the ball", plan.pressSlot == nil)

	local tx, ty = ai:clearanceTarget(f, 1, plan.opponents)
	check("keeper: clearance goes forward and to the ball's wing, not across goal",
		tx > f.ball.x and ty > 0, string.format("target %.0f,%.0f", tx, ty))
end

-- The side that does not kick off waits outside the centre circle in its own half.
do
	local ai = newAI()
	local allOutside = true
	for slot = 1, 8 do
		local attack = slot <= 4 and 1 or -1
		local spot = ai:kickoffSpot({ slot = slot }, attack)
		if math.sqrt(spot.x * spot.x + spot.y * spot.y) < 95 or spot.x * attack >= 0 then
			allOutside = false
		end
	end
	check("kickoff: waiting spots are outside the circle and in the own half", allOutside)
end

-- A bot on the wrong side of the ball swings around it instead of pushing it backwards.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local ahead = disc(1, "red", 60, 0, true)
	local swing = ai:approachBall(frame({ [1] = ahead }, { x = 0, y = 0 }), ahead, bot, 370, 0)
	check("approach: bot ahead of the ball swings around it",
		math.abs(swing.y) > 0.2 and swing.kick == false,
		string.format("x=%.2f y=%.2f", swing.x, swing.y))

	local behind = disc(1, "red", -60, 0, true)
	local direct = ai:approachBall(frame({ [1] = behind }, { x = 0, y = 0 }), behind, bot, 370, 0)
	check("approach: bot behind the ball goes straight to its kicking spot",
		direct.x > 0.5 and math.abs(direct.y) < 1e-6 and direct.kick == false,
		string.format("x=%.2f y=%.2f", direct.x, direct.y))
end

-- The bot should not kick a ball that is already moving quickly toward its chosen target.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local bot = ai.bots[5]
	local me = disc(5, "blue", -20, 0, true)
	local fastBall = frame({ [5] = me }, { x = 0, y = 0, vx = 5, vy = 0 })
	local slowBall = frame({ [5] = me }, { x = 0, y = 0, vx = 0, vy = 0 })
	local fastInput = ai:approachBall(fastBall, me, bot, 100, 0)
	local slowInput = ai:approachBall(slowBall, me, bot, 100, 0)
	check("kick: do not hit a ball already travelling into the target lane", fastInput.kick == false)
	check("kick: stationary ball remains playable", slowInput.kick == true)
end

-- Team radio: while a bot-to-bot pass is in flight, the receiver runs onto it and the rest hold shape.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	ai:AddBot(3, "red", -3)
	ai.bots[1].attackIntent = { kind = "pass", receiverSlot = 2, sourceX = -100, sourceY = 0 }
	ai.bots[1].attackIntentUntil = 100
	local f = frame({
		[1] = disc(1, "red", -100, 0, true),
		[2] = disc(2, "red", 40, 10, true),
		[3] = disc(3, "red", -330, 0, true),
		[5] = disc(5, "blue", 250, 0, false),
	}, { x = -60, y = 0, vx = 4, vy = 0 })
	ai:prepareFrame(f)
	local plan = f.plans.red
	ai:decide(f, ai.bots[2])
	ai:decide(f, ai.bots[1])
	check("teamplay: pass receiver is announced to the whole team",
		plan.passReceiverSlot == 2 and plan.pressSlot == nil)
	check("teamplay: receiver runs onto the pass, passer holds shape",
		ai.bots[2].role == "receive" and ai.bots[1].role == "shape",
		string.format("receiver=%s passer=%s", tostring(ai.bots[2].role), tostring(ai.bots[1].role)))
end

-- Anti-loop: the presser does not change between near-equal runners, only for a clearly faster one.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	ai:AddBot(6, "blue", -6)
	ai:AddBot(7, "blue", -7)
	local function press(x5, x6, tick)
		local f = frame({
			[1] = disc(1, "red", 0, 0, false),
			[5] = disc(5, "blue", x5, 0, true),
			[6] = disc(6, "blue", x6, 0, true),
			[7] = disc(7, "blue", 300, 60, true),
		}, { x = 4, y = 0 }, tick)
		ai:prepareFrame(f)
		return f.plans.blue.pressSlot
	end
	local first = press(150, 130, 30)
	local second = press(125, 130, 35)
	local third = press(40, 130, 70)
	check("anti-loop: presser is stable between near-equal runners", first == 6 and second == 6,
		string.format("first=%s second=%s", tostring(first), tostring(second)))
	check("anti-loop: a clearly faster teammate takes the press", third == 5, "third=" .. tostring(third))
end

-- Anti-loop: the side chosen to swing around the ball is kept, so the bot does not circle it.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local a = disc(1, "red", 10, 4, true)
	local first = ai:approachBall(frame({ [1] = a }, { x = 0, y = 0 }), a, bot, 370, 0)
	local b = disc(1, "red", 10, -2, true)
	local second = ai:approachBall(frame({ [1] = b }, { x = 0, y = 0 }, 35), b, bot, 370, 0)
	check("anti-loop: swing side does not flip while still level with the ball",
		first.y > 0 and second.y > 0,
		string.format("first y=%.2f second y=%.2f", first.y, second.y))
end

-- Anti-loop: a bot that chases a motionless ball without touching it switches to a direct charge.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local me = disc(1, "red", -20, 14, true)
	local keptWaiting = true
	for tick = 30, 55, 5 do
		local r = ai:approachBall(frame({ [1] = me }, { x = 0, y = 0 }, tick), me, bot, 370, 0)
		if r.kick then keptWaiting = false end
	end
	local charge = ai:approachBall(frame({ [1] = me }, { x = 0, y = 0 }, 60), me, bot, 370, 0)
	check("anti-loop: no kick while the angle is wrong", keptWaiting)
	check("anti-loop: a stalled chase ends in a charge that kicks", charge.kick == true)
end

-- Decision + command delays must prevent an instant zero-ping reaction.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local state = {
		tick = 0,
		score = { red = 0, blue = 0 },
		ball = { x = 0, y = 0, vx = 0, vy = 0, radius = 10, enabled = true },
		players = {
			[1] = disc(1, "red", 390, 160, false),
			[2] = disc(2, "red", 390, 165, false),
			[3] = disc(3, "red", 390, 170, false),
			[4] = disc(4, "red", 390, 175, false),
			[5] = disc(5, "blue", 300, 0, true),
		},
	}
	local initialStill = true
	local firstMovingTick = nil
	for tick = 1, 24 do
		state.tick = tick
		local input = ai:Step(state, tick, { phase = "playing" })[5]
		if tick <= 6 and (input.x ~= 0 or input.y ~= 0 or input.kick) then initialStill = false end
		if firstMovingTick == nil and (input.x ~= 0 or input.y ~= 0) then firstMovingTick = tick end
	end
	check("latency: input does not react instantly", initialStill)
	check("latency: bot begins responding after its observation and command delay",
		firstMovingTick ~= nil and firstMovingTick >= 7,
		"first movement tick " .. tostring(firstMovingTick))
end

-- The configured vision delay is 3 ticks (50 ms at 60 Hz); command delivery remains 2 ticks.
-- Verify the source observation is exactly 3 ticks old and the queued input still applies 2 ticks later.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	ai.nextTeamThink = 5 -- make the observation boundary deterministic
	local observedTick
	ai.decide = function(_, observedFrame)
		observedTick = observedFrame.tick
		return { x = 1, y = 0, kick = false }
	end
	local state = {
		tick = 0,
		score = { red = 0, blue = 0 },
		ball = { x = 0, y = 0, vx = 0, vy = 0, radius = 10, enabled = true },
		players = { [5] = disc(5, "blue", 120, 0, true) },
	}
	local appliedTick
	for tick = 1, 7 do
		state.tick = tick
		local input = ai:Step(state, tick, { phase = "playing" })[5]
		if input.x ~= 0 then
			appliedTick = tick
			break
		end
	end
	check("latency: vision observes the frame exactly 3 ticks behind", observedTick == 2,
		"decision at tick 5 used observation tick " .. tostring(observedTick))
	check("latency: command delay remains exactly 2 ticks", appliedTick == 7,
		"input applied at tick " .. tostring(appliedTick))
end

-- Expired delayed frames are recycled only after they leave the observation window.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local state = {
		tick = 0,
		score = { red = 0, blue = 0 },
		ball = { x = 0, y = 0, vx = 0, vy = 0, radius = 10, enabled = true },
		players = {
			[1] = disc(1, "red", -300, 0, false),
			[2] = disc(2, "red", -200, 40, false),
			[3] = disc(3, "red", -100, -40, false),
			[4] = disc(4, "red", 0, 0, false),
			[5] = disc(5, "blue", 120, 0, true),
		},
	}
	for tick = 1, 30 do
		state.players[5].x = tick
		ai:Step(state, tick, { phase = "playing" })
	end
	local expiredFrame = ai.history[10]
	local expiredBall = expiredFrame and expiredFrame.ball
	local expiredScore = expiredFrame and expiredFrame.score
	local expiredBot = expiredFrame and expiredFrame.players[5]
	local retainedFrame = ai.history[30]
	state.players[5].x = 31
	ai:Step(state, 31, { phase = "playing" })
	check("performance: an expired bot observation frame is recycled",
		expiredFrame ~= nil and ai.history[10] == nil and ai.history[31] == expiredFrame
			and expiredFrame.tick == 31)
	check("performance: recycling does not mutate a still-needed delayed observation",
		retainedFrame ~= nil and ai.history[30] == retainedFrame
			and retainedFrame.tick == 30 and retainedFrame.players[5].x == 30)
	check("performance: recycled bot snapshots refresh nested records in place",
		ai.history[31].players[5] == expiredBot and ai.history[31].players[5].x == 31
			and ai.history[31].ball == expiredBall and ai.history[31].score == expiredScore)
end

-- A new bot must not consume delayed observations from the previous owner of its slot.
do
	local ai = newAI()
	ai.history[100] = {
		tick = 100,
		players = { [5] = disc(5, "blue", -120, 40, false) },
	}
	ai:AddBot(5, "blue", -5)
	check("roster: new bot cannot see the previous slot owner's delayed position",
		ai.history[100].players[5] == nil)
end

-- Removing a bot must not leak its match history into a human who takes the same slot.
do
	local performance = Performance.new(Profile)
	performance:RegisterPlayer(-5, "BOT", "BOT", 5, "blue", true)
	performance.slotUsers[5] = -5
	performance.lastPossessionSlot = 5
	performance.lastPossessionTeam = "blue"
	performance.possessionFrontier = 140
	performance.dribbles[5] = { startX = 20, awarded = true }
	performance.cooldowns[-5] = { tackle = true }
	performance.pendingPass = { passerSlot = 5, passerUserId = -5 }
	performance.pendingShot = { shooterSlot = 5, shooterTeam = "blue" }
	performance.passChain = {
		{ passerSlot = 5, passerUserId = -5, receiverUserId = 201 },
		{ passerSlot = 1, passerUserId = 101, receiverUserId = -5 },
	}
	performance:UnregisterSlot(5, -5, true)
	check("replacement: bot statistics and possession state are cleared",
		performance.records[-5] == nil and performance.slotUsers[5] == nil
			and performance.lastPossessionSlot == nil and performance.lastPossessionTeam == nil
			and performance.possessionFrontier == nil and performance.dribbles[5] == nil
			and performance.cooldowns[-5] == nil and performance.pendingPass == nil
			and performance.pendingShot == nil and #performance.passChain == 0)
end

do
	local performance = Performance.new(Profile)
	performance:RegisterPlayer(-6, "BOT", "BOT", 6, "blue", true)
	performance.slotUsers[6] = -6
	performance.pendingPass = { passerSlot = 1, passerUserId = 101, opponentTouchSlot = 6 }
	performance:UnregisterSlot(6, -6, true)
	check("replacement: stale opponent deflection is discarded", performance.pendingPass == nil)
end

-- A departing human keeps their historical record but clears live state before a bot takes the slot.
do
	local performance = Performance.new(Profile)
	performance:RegisterPlayer(101, "Human", "Human", 5, "blue", false)
	performance.slotUsers[5] = 101
	performance.lastPossessionSlot = 5
	performance.lastPossessionTeam = "blue"
	performance.possessionFrontier = 110
	performance.dribbles[5] = { startX = 40, awarded = true }
	performance.pendingPass = { passerSlot = 5, passerUserId = 101 }
	performance.pendingShot = { shooterSlot = 5, shooterTeam = "blue" }
	performance.passChain = {
		{ passerSlot = 5, passerUserId = 101, receiverSlot = 1, receiverUserId = 201 },
		{ passerSlot = 1, passerUserId = 201, receiverSlot = 5, receiverUserId = 101 },
	}
	performance:UnregisterSlot(5, 101)
	check("replacement: departing human keeps history but clears live slot state",
		performance.records[101] ~= nil and performance.slotUsers[5] == nil
			and performance.lastPossessionSlot == nil and performance.lastPossessionTeam == nil
			and performance.possessionFrontier == nil and performance.dribbles[5] == nil
			and performance.pendingPass == nil and performance.pendingShot == nil
			and #performance.passChain == 0)
end

-- The server can reuse the BotAI result map and each bot's compact input record.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local f = frame({
		disc(1, "red", -300, 0, false),
		disc(2, "red", -200, 40, false),
		disc(3, "red", -100, -40, false),
		disc(4, "red", 0, 0, false),
		disc(5, "blue", 120, 0, true),
	}, { x = 30, y = 0 })
	local scratch = {}
	local first = ai:Step(f, 1, { phase = "playing" }, scratch)
	local firstInput = first[5]
	local second = ai:Step(f, 2, { phase = "playing" }, scratch)
	check("performance: bot result map is reused when the session supplies one",
		first == scratch and second == scratch)
	check("performance: bot output record is reused across fixed ticks",
		firstInput ~= nil and second[5] == firstInput)

	ai:RemoveBot(5)
	local empty = ai:Step(f, 3, { phase = "playing" }, scratch)
	check("performance: reused bot result map clears slots after bot removal",
		empty == scratch and next(empty) == nil)
end

-- Latency compensation: the bot acts on the estimated state when its order arrives.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local bot = ai.bots[5]
	local me = disc(5, "blue", 0, 0, true)
	me.vx = 2
	local rival = disc(1, "red", 100, 0, false)
	rival.vx = -2
	local f = frame({ [5] = me, [1] = rival }, { x = 0, y = 50, vx = 3, vy = 0 }, 40)
	ai:prepareFrame(f)
	local view = ai:lagView(f, bot)
	check("latency: own position is advanced across 5 ticks to command arrival",
		view.players[5].x > 8.8 and view.players[5].x < 9.6,
		string.format("x=%.1f", view.players[5].x))
	check("latency: other players coast forward with damping for 5 ticks",
		view.players[1].x < 91.5 and view.players[1].x > 90,
		string.format("x=%.1f", view.players[1].x))
	check("latency: ball forecast advances 5 ticks to command arrival",
		view.ball.x > 14.5 and view.ball.x < 14.9,
		string.format("x=%.1f", view.ball.x))
	check("latency: predicted plans use projected player positions",
		view.plans.blue.members[1].x == view.players[5].x
			and view.plans.blue.opponents[1].x == view.players[1].x)
	check("latency: shared observation is not mutated",
		f.tick == 40 and f.ball.x == 0 and f.players[5].x == 0)
	check("latency: 3-tick vision plus 2-tick command delay is projected",
		view.tick == 40 + 5 and view.observationTick == 40)
end

-- A defender next to the ball can tackle immediately instead of orbiting to line up a shot.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -5, 12, true)
	local normal = ai:approachBall(frame({ [1] = me }, { x = 0, y = 0 }), me, ai.bots[1], 370, 0)

	local ai2 = newAI()
	ai2:AddBot(1, "red", -1)
	local me2 = disc(1, "red", -5, 12, true)
	local tackle = ai2:approachBall(frame({ [1] = me2 }, { x = 0, y = 0 }), me2, ai2.bots[1], 370, 0, "tackle")
	check("tackle: a nearby defender touches the ball immediately",
		normal.kick == false and tackle.kick == true)

	local ai3 = newAI()
	ai3:AddBot(1, "red", -1)
	local ahead = disc(1, "red", 10, 4, true)
	local safe = ai3:approachBall(frame({ [1] = ahead }, { x = 0, y = 0 }), ahead, ai3.bots[1], 370, 0, "tackle")
	check("tackle: never kicks from a position that sends the ball toward its own goal",
		safe.kick == false)
end

-- Tight marking: the presser shadows a controlled carrier at a distance and only commits for a reason.
do
	local function setup(ballX, carrierBallGap)
		local ai = newAI()
		ai:AddBot(5, "blue", -5)
		local me = disc(5, "blue", ballX + 40, 0, true)
		local carrier = disc(1, "red", ballX - carrierBallGap, 0, false)
		return ai, ai.bots[5], me, carrier, { opponents = {} }
	end
	local function press(ai, bot, me, carrier, plan, ballX, tick)
		return ai:pressOpponent(frame({ [5] = me, [1] = carrier }, { x = ballX, y = 0 }, tick), me, bot, -1, carrier, plan)
	end

	local ai, bot, me, carrier, plan = setup(0, 14)
	local engagedEarly = false
	for tick = 30, 60 do
		press(ai, bot, me, carrier, plan, 0, tick)
		engagedEarly = engagedEarly or bot.engaged
	end
	check("marking: a presser within reach of a controlled ball does not lunge at once", not engagedEarly)
	local target = ai:pressTarget(frame({ [5] = me, [1] = carrier }, { x = 0, y = 0 }, 60), me, bot, -1, carrier)
	local markGap = math.sqrt((target.x - carrier.x) ^ 2 + (target.y - carrier.y) ^ 2)
	check("marking: it stands off at the marking distance, not on top of the carrier", markGap > 45 and markGap < 65)
	local engagedLater, firstEngaged = false, nil
	for tick = 61, 160 do
		press(ai, bot, me, carrier, plan, 0, tick)
		if bot.engaged and not firstEngaged then firstEngaged = tick end
		engagedLater = engagedLater or bot.engaged
	end
	check("marking: after waiting it may go for the ball", engagedLater and firstEngaged ~= nil and firstEngaged <= 30 + 85)
	local giveUp
	for tick = 161, 260 do
		press(ai, bot, me, carrier, plan, 0, tick)
		if not bot.engaged and bot.tackleUntil and bot.tackleUntil > 0 then giveUp = giveUp or tick end
	end
	check("marking: a lunge that does not win the ball is abandoned and followed by a cooldown", giveUp ~= nil and bot.tackleUntil ~= nil)

	local ai2, bot2, me2, loose, plan2 = setup(0, 40)
	press(ai2, bot2, me2, loose, plan2, 0, 30)
	check("marking: a loose ball is contested immediately", bot2.engaged == true)
	local ai3, bot3, me3, carrier3, plan3 = setup(300, 14)
	press(ai3, bot3, me3, carrier3, plan3, 300, 30)
	check("marking: with the ball near our own goal there is no waiting", bot3.engaged == true)
end

-- Carry runs through the ball without kicking it; the collision moves the ball forward.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -26, 0, true)
	local normal = ai:approachBall(frame({ [1] = me }, { x = 0, y = 0 }), me, ai.bots[1], 370, 0)

	local ai2 = newAI()
	ai2:AddBot(1, "red", -1)
	local me2 = disc(1, "red", -26, 0, true)
	local carry = ai2:approachBall(frame({ [1] = me2 }, { x = 0, y = 0 }), me2, ai2.bots[1], 370, 0, "carry")
	check("carry: open-space dribbling uses collision rather than a long kick",
		normal.kick == true and carry.kick == false and carry.x > 0.5,
		string.format("normal=%s carry=%s x=%.2f",
			tostring(normal.kick), tostring(carry.kick), carry.x))
end

-- Marks persist through short rival movement swaps, then are reassigned by proximity.
do
	local ai = newAI()
	local coverBots = { { slot = 1, x = -100, y = 0 }, { slot = 2, x = -100, y = 50 } }
	local opponents = { { slot = 5, x = 0, y = 0 }, { slot = 6, x = 0, y = 50 } }
	local sticky = {}
	local first = ai:assignMarks(sticky, coverBots, opponents, 10)
	opponents[1].y, opponents[2].y = 50, 0
	local second = ai:assignMarks(sticky, coverBots, opponents, 20)
	check("marking: assignments do not flip when opponents cross",
		first[1].slot == 5 and first[2].slot == 6
			and second[1].slot == 5 and second[2].slot == 6)
	local third = ai:assignMarks(sticky, coverBots, opponents, 60)
	check("marking: assignments can be recalculated after their hold window",
		third[1].slot == 6 and third[2].slot == 5)
end

-- The goalkeeper steps forward only when an opponent carries the ball toward the goal.
do
	local ai = newAI()
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local keeper = disc(2, "red", -340, 0, true)
	local f = frame({
		[1] = disc(1, "red", -100, 0, true),
		[2] = keeper,
		[5] = disc(5, "blue", -230, 0, false),
	}, { x = -215, y = 0 })
	ai:prepareFrame(f)
	local x = ai:keeperSpot(f, keeper, 1)
	check("keeper: advances to narrow the angle on a nearby rival carrier",
		x > -318, string.format("x=%.1f", x))

	local loose = frame({
		[1] = disc(1, "red", -100, 0, true),
		[2] = keeper,
		[5] = disc(5, "blue", -230, 0, false),
	}, { x = -215, y = 0 })
	ai:prepareFrame(loose)
	loose.possessionTeam = nil
	loose.carrier = nil
	loose.plans.red.possessionTeam = nil
	local fallbackX = ai:keeperSpot(loose, keeper, 1)
	check("keeper: keeps its normal depth when the ball is not carried by a rival",
		fallbackX <= -325)
end

-- The bot output is constrained to the same eight digital directions as NetCodec.
do
	local ai = newAI()
	ai:AddBot(5, "blue", -5)
	local state = {
		tick = 0,
		score = { red = 0, blue = 0 },
		ball = { x = 0, y = 90, vx = 0, vy = 0, radius = 10, enabled = true },
		players = {
			[1] = disc(1, "red", 390, 160, false),
			[2] = disc(2, "red", 390, 165, false),
			[3] = disc(3, "red", 390, 170, false),
			[4] = disc(4, "red", 390, 175, false),
			[5] = disc(5, "blue", 300, 0, true),
		},
	}
	local allDigital, moved = true, false
	for tick = 1, 40 do
		state.tick = tick
		local input = ai:Step(state, tick, { phase = "playing" })[5]
		local legalX = input.x == -1 or input.x == 0 or input.x == 1
		local legalY = input.y == -1 or input.y == 0 or input.y == 1
		if not (legalX and legalY) then allDigital = false end
		if input.x ~= 0 or input.y ~= 0 then moved = true end
	end
	check("input: every bot command is legal for the eight-direction wire format", allDigital and moved)
end

-- Pressure increases the bot's aiming error without changing its physical movement.
do
	local quietAI, pressedAI = newAI(), newAI()
	quietAI:AddBot(5, "blue", -5)
	pressedAI:AddBot(5, "blue", -5)
	quietAI.bots[5].rivalGap = 200
	pressedAI.bots[5].rivalGap = 0
	local quietError = quietAI:aimError(quietAI.bots[5], 1)
	local pressedError = pressedAI:aimError(pressedAI.bots[5], 1)
	check("aiming: close pressure increases the error envelope",
		math.abs(pressedError) > math.abs(quietError))
end

-- Keeperless team shape: production defaults to a libero-led back line, not a fixed goalkeeper.
do
	local production = BotAI.new(Profile, { analyticTrajectory = true })
	check("team shape: production defaults to no dedicated goalkeeper", production.useKeeper == false)
end

local function teamShapeFrame(tick, score, ball)
	local f = frame({
		[1] = disc(1, "red", -265, -24, true),
		[2] = disc(2, "red", -125, 58, true),
		[3] = disc(3, "red", -75, -62, true),
		[4] = disc(4, "red", 122, 0, true),
		[5] = disc(5, "blue", 250, 26, false),
		[6] = disc(6, "blue", 280, -42, false),
	}, ball or { x = 105, y = 0 }, tick)
	f.score = score or { red = 0, blue = 0 }
	return f
end

-- Four bots form a diamond with one deep libero, two midfielders and one forward.
do
	local ai = newAI({ useKeeper = false })
	for slot = 1, 4 do
		ai:AddBot(slot, "red", -slot)
	end
	local f = teamShapeFrame(30)
	ai:prepareFrame(f)
	local plan = f.plans.red
	local counts = { libero = 0, medio = 0, delantero = 0 }
	for _, entry in pairs(plan.shape.members) do
		counts[entry.role] += 1
	end
	check("team shape: four bots use a 1-2-1 diamond without a keeper",
		plan.keeperSlot == nil and plan.shape.formation == "rombo"
			and counts.libero == 1 and counts.medio == 2 and counts.delantero == 1,
		string.format("l=%d m=%d d=%d", counts.libero, counts.medio, counts.delantero))
	local spots, minimumGap = {}, math.huge
	for _, spot in pairs(plan.shape.spots) do
		table.insert(spots, spot)
	end
	for i = 1, #spots do
		for j = i + 1, #spots do
			minimumGap = math.min(minimumGap,
				math.sqrt((spots[i].x - spots[j].x)^2 + (spots[i].y - spots[j].y)^2))
		end
	end
	check("team shape: free bots receive distinct support spots",
		#spots >= 2 and minimumGap >= 55, string.format("%d spots, closest %.1f", #spots, minimumGap))

	-- Crossing in the midfield must not make the same bots swap jobs every think.
	local rolesBefore = {}
	for slot, entry in pairs(plan.shape.members) do
		rolesBefore[slot] = entry.role
	end
	local crossed = teamShapeFrame(36)
	crossed.players[2].x, crossed.players[3].x = 15, -115
	ai:prepareFrame(crossed)
	local stable = true
	for slot, role in pairs(rolesBefore) do
		if crossed.plans.red.shape.members[slot].role ~= role then
			stable = false
		end
	end
	check("team shape: role identity stays stable through brief position crossings", stable)

	-- When a sub-role expires it changes, but never immediately repeats itself.
	local member = ai.teamState.red.shape.members[1]
	local previousSub = member.sub
	member.subUntil = 50
	local rotated = teamShapeFrame(60)
	ai:prepareFrame(rotated)
	local nextSub = ai.teamState.red.shape.members[1].sub
	check("team shape: expired sub-roles rotate without repeating the previous one",
		nextSub ~= previousSub, tostring(previousSub) .. " -> " .. tostring(nextSub))
end

-- Formation changes need a sustained tactical reason: a team that is two goals down
-- stretches into a pyramid, but the switch is confirmed instead of flipping instantly.
do
	local ai = newAI({ useKeeper = false })
	for slot = 1, 4 do
		ai:AddBot(slot, "red", -slot)
	end
	local initial = teamShapeFrame(30, { red = 0, blue = 2 })
	ai:prepareFrame(initial)
	local shape = ai.teamState.red.shape
	shape.formationLockUntil = 0
	shape.nextFormationCheck = 700
	local first = teamShapeFrame(700, { red = 0, blue = 2 })
	ai:prepareFrame(first)
	local held = shape.formation == "rombo" and shape.formationCandidate == "piramide"
	local second = teamShapeFrame(880, { red = 0, blue = 2 })
	ai:prepareFrame(second)
	check("team shape: a trailing team confirms an attacking formation before switching",
		held and shape.formation == "piramide", tostring(shape.formation))
end

local function testDistance(x, y)
	return math.sqrt(x * x + y * y)
end

-- Off-ball movement controls a region and only repositions for a meaningful opportunity.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local me = disc(2, "red", 0, 0, true)
	local carrier = disc(1, "red", -120, 0, true)
	local f = frame({ [1] = carrier, [2] = me, [5] = disc(5, "blue", -45, 0, false) }, { x = -100, y = 0 })
	ai:prepareFrame(f)
	local zone = { x = 0, y = 0, radius = 48 }
	local target = ai:opportunityTarget(f, me, ai.bots[2], 1, carrier, zone, "attack")
	check("zones: selected point stays inside the support region",
		testDistance(target.x - zone.x, target.y - zone.y) <= zone.radius + 1)
	check("zones: a blocked lane moves the bot to a better part of its region",
		testDistance(target.x - me.x, target.y - me.y) > 8)

	local open = frame({ [1] = carrier, [2] = me, [5] = disc(5, "blue", 250, 130, false) },
		{ x = -100, y = 0 })
	ai:prepareFrame(open)
	local held = ai:opportunityTarget(open, me, ai.bots[2], 1, carrier, zone, "attack")
	check("zones: useful occupancy is retained instead of chasing a minor improvement",
		testDistance(held.x - me.x, held.y - me.y) < 1)
end

-- Pass choice estimates ball travel and the receiver's arrival pocket.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local passer = disc(1, "red", -25, 0, true)
	local receiver = disc(2, "red", 120, 0, true)
	receiver.vx, receiver.vy = 1.1, 0.2
	local open = frame({
		[1] = passer, [2] = receiver,
		[5] = disc(5, "blue", 300, 120, false),
		[6] = disc(6, "blue", 310, -120, false),
	}, { x = 0, y = 0 })
	local pass, score = ai:findPass(open, passer, { passer, receiver }, 1)
	check("passing: flight time uses kick speed and ball damping",
		pass ~= nil and pass.travelTicks > 6 and pass.travelTicks <= 96,
		tostring(pass and pass.travelTicks))
	check("passing: moving receiver is led into their projected position",
		pass ~= nil and pass.targetX > receiver.x + 5,
		string.format("%.1f -> %.1f", receiver.x, pass and pass.targetX or 0))
	local blocked = frame({
		[1] = passer, [2] = receiver,
		[5] = disc(5, "blue", 34, 5, false),
		[6] = disc(6, "blue", 280, -120, false),
	}, { x = 0, y = 0 })
	local blockedPass, blockedScore = ai:findPass(blocked, passer, { passer, receiver }, 1)
	check("passing: an opponent entering the route reduces pass value",
		blockedPass ~= nil and score ~= nil and blockedScore < score - 8,
		string.format("open %.1f / blocked %.1f", score or -1, blockedScore or -1))
end

-- A human is helped when they move into a good receiving pocket, not just because they are human.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	local passer = disc(1, "red", -25, 0, true)
	local human = disc(3, "red", 120, 0, false)
	local botReceiver = disc(2, "red", 120, 0, true)
	local rivals = {
		[1] = passer,
		[2] = botReceiver,
		[3] = human,
		[5] = disc(5, "blue", 300, 130, false),
		[6] = disc(6, "blue", 310, -120, false),
	}
	local stationary = frame(rivals, { x = 0, y = 0 })
	local humanPass, humanScore = ai:findPass(stationary, passer, { passer, human }, 1)
	local botPass, botScore = ai:findPass(stationary, passer, { passer, botReceiver }, 1)
	check("human passing: a stationary human gets only a small preference in a clear pocket",
		humanPass ~= nil and botPass ~= nil
			and humanScore - botScore >= 1.5 and humanScore - botScore <= 2.5)
	human.vx, human.vy = -0.8, 0
	local moving = frame(rivals, { x = 0, y = 0 })
	local movingPass, movingScore = ai:findPass(moving, passer, { passer, human }, 1)
	local controlPasser = disc(1, "red", -25, 0, true)
	local controlReceiver = disc(2, "red", 120, 0, true)
	controlReceiver.vx = -0.8
	local botControl = frame({
		[1] = controlPasser, [2] = controlReceiver,
		[5] = disc(5, "blue", 300, 130, false),
		[6] = disc(6, "blue", 310, -120, false),
	}, { x = 0, y = 0 })
	local controlPass, controlScore = ai:findPass(botControl, controlPasser,
		{ controlPasser, controlReceiver }, 1)
	check("human passing: an active human run gets more help than an identical bot run",
		movingPass ~= nil and controlPass ~= nil and movingScore > controlScore + 4.5)
end

-- A receiver gets a shared team plan and starts moving before the pass leaves the foot.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	ai:AddBot(2, "red", -2)
	ai.bots[1].attackIntent = {
		kind = "pass", receiverSlot = 2, sourceX = -80, sourceY = 0,
		targetX = 100, targetY = 30, score = 70,
	}
	ai.bots[1].attackIntentUntil = 150
	local f = frame({
		[1] = disc(1, "red", -65, 0, true),
		[2] = disc(2, "red", 80, -80, true),
		[5] = disc(5, "blue", 260, 120, false),
	}, { x = -55, y = 0, vx = 3, vy = 0 })
	ai:prepareFrame(f)
	local plan = f.plans.red
	local input = ai:decide(f, ai.bots[2])
	check("teamplay: planned pass receiver is assigned before the kick",
		plan.passPlan ~= nil and plan.passPlan.receiverSlot == 2 and not plan.passPlan.inFlight)
	check("teamplay: receiver moves into the planned reception zone",
		ai.bots[2].role == "offer" and input.y > 0,
		string.format("%s: %.2f,%.2f", tostring(ai.bots[2].role), input.x, input.y))
end

-- Human cooperation is situational, not a permanent role or unconditional ball priority.
do
	local idleAI = newAI({ useKeeper = false })
	idleAI:AddBot(2, "red", -2)
	local idleFrame = frame({
		[1] = disc(1, "red", 48, 0, false),
		[2] = disc(2, "red", 105, 0, true),
		[5] = disc(5, "blue", 300, 100, false),
	}, { x = 0, y = 0 })
	idleAI:prepareFrame(idleFrame)
	check("human freedom: an idle human outside touch range does not make the bot surrender the loose-ball press",
		idleFrame.plans.red.humanHasPriority == false and idleFrame.plans.red.pressSlot == 2)

	local movingAI = newAI({ useKeeper = false })
	movingAI:AddBot(2, "red", -2)
	local movingHuman = disc(1, "red", 72, 0, false)
	movingHuman.vx = -1.4
	local movingFrame = frame({
		[1] = movingHuman,
		[2] = disc(2, "red", 110, 35, true),
		[5] = disc(5, "blue", 300, 100, false),
	}, { x = 0, y = 0 })
	movingAI:prepareFrame(movingFrame)
	check("human freedom: a human actively moving toward the ball may take priority",
		movingFrame.plans.red.humanHasPriority == true
			and movingFrame.plans.red.humanFocusMode == "press")
end

-- Teams with one, two or three bots still give a human one adaptive support outlet.
do
	for botCount = 1, 3 do
		local ai = newAI({ useKeeper = false })
		local botSlots = {}
		for index = 1, botCount do
			local slot = index + 1
			ai:AddBot(slot, "red", -slot)
			table.insert(botSlots, slot)
		end
		local human = disc(1, "red", -20, 0, false)
		local f = frame({
			[1] = human,
			[2] = botCount >= 1 and disc(2, "red", -105, 60, true) or nil,
			[3] = botCount >= 2 and disc(3, "red", -180, -50, true) or nil,
			[4] = botCount >= 3 and disc(4, "red", -260, 45, true) or nil,
			[5] = disc(5, "blue", 180, 110, false),
			[6] = disc(6, "blue", 240, -110, false),
		}, { x = -12, y = 4 })
		ai:prepareFrame(f)
		local plan = f.plans.red
		check(string.format("human support: %d bots designate exactly one flexible outlet", botCount),
			plan.humanFocusMode == "carry" and plan.humanSupportSlot ~= nil
				and plan.humanSupportTarget ~= nil)
		local supportSlot = plan.humanSupportSlot
		local input = ai:decide(f, ai.bots[supportSlot])
		local outlet = ai.bots[supportSlot].lastZoneTarget
		local outletOffset = outlet and testDistance(outlet.x - plan.humanFocus.x,
			outlet.y - plan.humanFocus.y) or 0
		local withinZone = outlet and testDistance(outlet.x - outlet.centerX,
			outlet.y - outlet.centerY) <= outlet.radius + 1
		check(string.format("human support: %d bots occupy a useful outlet without crowding the human", botCount),
			ai.bots[supportSlot].role == "human-outlet" and outletOffset >= 60 and withinZone)
		if botCount >= 2 then
			local otherBotsKeepShape = 0
			for _, slot in ipairs(botSlots) do
				if slot ~= supportSlot and plan.shape and plan.shape.spots[slot] then
					otherBotsKeepShape += 1
				end
			end
			check(string.format("human support: %d bots leave the remaining teammates in separate shape zones", botCount),
				otherBotsKeepShape == botCount - 1)
		end
	end
end

-- Passing threshold is contextual: pressure creates an early outlet, while an unpressured
-- carrier can keep the ball briefly and a longer hold increases the wish to pass.
do
	local function configure(ai, rivalX, heldTicks, score)
		local carrier = disc(1, "red", -20, 0, true)
		local receiver = disc(2, "red", 120, 35, true)
		local rival = disc(5, "blue", rivalX, 0, false)
		local f = frame({ [1] = carrier, [2] = receiver, [5] = rival }, { x = 0, y = 0 }, 100)
		local bot = ai.bots[1]
		bot.possessionSince = f.tick - heldTicks
		ai.selectShot = function()
			return 0, 0, 0, Profile.Goals.rightX
		end
		ai.findPass = function()
			return { x = receiver.x, y = receiver.y, receiverSlot = 2, isBot = true }, score
		end
		ai.approachBall = function()
			return { x = 0, y = 0, kick = false }
		end
		ai:attack(f, carrier, bot, 1, { carrier, receiver }, { rival })
		return bot.attackIntent and bot.attackIntent.kind
	end
	local pressuredAI = newAI({ useKeeper = false })
	pressuredAI:AddBot(1, "red", -1)
	local pressured = configure(pressuredAI, 50, 20, 32)
	local calmAI = newAI({ useKeeper = false })
	calmAI:AddBot(1, "red", -1)
	local calm = configure(calmAI, 150, 20, 32)
	local heldAI = newAI({ useKeeper = false })
	heldAI:AddBot(1, "red", -1)
	local held = configure(heldAI, 150, 55, 36)
	check("team play: nearby pressure opens an earlier passing option", pressured == "pass")
	check("team play: the same marginal pass is not forced without pressure", calm ~= "pass")
	check("team play: holding possession longer makes a good outlet more attractive", held == "pass")
end

-- Zones are ellipses with their own depth and width, not points with a radius.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -140, 30, true)
	local f = frame({ [1] = me, [5] = disc(5, "blue", 60, 0, false) }, { x = 40, y = 0 })
	ai:prepareFrame(f)
	local zone = { x = -140, y = 20, rx = 40, ry = 100 }
	local contained = true
	for _, phase in ipairs({ "attack", "defend" }) do
		local target = ai:opportunityTarget(f, me, ai.bots[1], 1, nil, zone, phase)
		local dp = (target.x - zone.x) / zone.rx
		local dl = (target.y - zone.y) / zone.ry
		if dp * dp + dl * dl > 1.02 then
			contained = false
		end
	end
	check("zones: the target stays inside an elliptical zone (narrow in depth, wide across)", contained)
end

-- A defender covers what enters its zone: it steps into the pass lane to a rival inside the zone.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -150, -70, true)
	local carrier = disc(5, "blue", -20, 0, false)
	local receiver = disc(6, "blue", -100, 80, false)
	local f = frame({ [1] = me, [5] = carrier, [6] = receiver }, { x = -12, y = 0 })
	ai:prepareFrame(f)
	local zone = { x = -130, y = 40, rx = 70, ry = 85 }
	local target = ai:opportunityTarget(f, me, ai.bots[1], 1, nil, zone, "defend")
	local abx, aby = receiver.x - carrier.x, receiver.y - carrier.y
	local t = math.max(0, math.min(1,
		((target.x - carrier.x) * abx + (target.y - carrier.y) * aby) / (abx * abx + aby * aby)))
	local laneGap = testDistance(target.x - (carrier.x + abx * t), target.y - (carrier.y + aby * t))
	local dp = (target.x - zone.x) / zone.rx
	local dl = (target.y - zone.y) / zone.ry
	check("zones: a defender steps into the pass lane to the rival inside its zone",
		laneGap <= 36, string.format("lane gap %.1f", laneGap))
	check("zones: the covering position is still inside the zone", dp * dp + dl * dl <= 1.02)
end

-- A settled defender with nobody in its zone is not pushed away from rivals (no "flee" bonus).
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -200, 0, true)
	local f = frame({ [1] = me, [5] = disc(5, "blue", -60, 10, false) }, { x = -60, y = 10 })
	ai:prepareFrame(f)
	local zone = { x = -200, y = 0, rx = 60, ry = 80 }
	local target = ai:opportunityTarget(f, me, ai.bots[1], 1, nil, zone, "defend")
	check("zones: with no threat inside, the defender holds its place between ball and goal",
		testDistance(target.x - me.x, target.y - me.y) < 25,
		string.format("moved %.1f", testDistance(target.x - me.x, target.y - me.y)))
end

-- Micro-flicks: brief twitches for calm bots only; never during a kick.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	bot.command.flick, bot.command.fx, bot.command.fy = "idle", 1, 0
	local flickTicks, burst, longest = 0, 0, 0
	for tick = 1, 900 do
		local input = { x = 0, y = 0, kick = false }
		ai:applyMicroFlick(bot, tick, input)
		local legal = (input.x == -1 or input.x == 0 or input.x == 1)
			and (input.y == -1 or input.y == 0 or input.y == 1)
		assert(legal, "flick produced an illegal input")
		if input.x ~= 0 or input.y ~= 0 then
			flickTicks += 1
			burst += 1
			longest = math.max(longest, burst)
		else
			burst = 0
		end
	end
	check("micro-flick: a settled bot twitches briefly and rarely",
		flickTicks >= 6 and longest <= 4 and flickTicks < 900 * 0.15,
		string.format("%d flick ticks, longest burst %d", flickTicks, longest))

	local untouched = true
	bot.nextFlick = 0
	for tick = 1000, 1300 do
		local input = { x = 0, y = 0, kick = true }
		ai:applyMicroFlick(bot, tick, input)
		if input.x ~= 0 or input.y ~= 0 then
			untouched = false
		end
	end
	check("micro-flick: never while the bot is kicking", untouched)
end

-- Which role may flick: only calm, settled bots; never pressers, receivers or marking duels.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local settled = { x = 0, y = 0, kick = false, settled = true }
	bot.role, bot.rivalGap, bot.ballGap = "cover", 200, 200
	check("micro-flick: a settled covering bot may idle-twitch", ai:flickMode(bot, settled) == "idle")
	bot.rivalGap = 30
	check("micro-flick: no twitch with a rival on top", ai:flickMode(bot, settled) == nil)
	bot.rivalGap, bot.role = 200, "press"
	check("micro-flick: the presser never twitches", ai:flickMode(bot, settled) == nil)
	bot.role = "receive"
	check("micro-flick: a pass receiver never twitches", ai:flickMode(bot, settled) == nil)
	bot.role, bot.attackIntent = "carrier", { kind = "shot" }
	check("micro-flick: a carrier lining up a shot never twitches", ai:flickMode(bot, settled) == nil)
	bot.attackIntent, bot.rivalGap = { kind = "dribble" }, 150
	check("micro-flick: a free dribbler may jink", ai:flickMode(bot, { x = 0, y = 0, kick = false }) == "jink")
	check("micro-flick: kicking orders are never flicked",
		ai:flickMode(bot, { x = 0, y = 0, kick = true }) == nil)
end

-- The human drift is small, bounded and switches off when a rival is on top.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local largest = 0
	for tick = 1, 1200 do
		local p = ai:wander(bot, tick, { x = 10, y = 20 }, 5)
		largest = math.max(largest, testDistance(p.x - 10, p.y - 20))
	end
	check("drift: a calm bot wanders a few units around its target",
		largest > 1 and largest <= 9.5, string.format("max %.1f", largest))
	bot.rivalGap = 20
	local still = ai:wander(bot, 500, { x = 10, y = 20 }, 5)
	check("drift: no wander with a rival on top", math.abs(still.x - 10) < 1e-6 and math.abs(still.y - 20) < 1e-6)
end

-- moveTo reports when the bot is already in place.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", 0, 0, true)
	local f = frame({ [1] = me }, { x = 200, y = 0 })
	local near = ai:moveTo(f, me, ai.bots[1], { x = 10, y = 0 }, 0, 1)
	local far = ai:moveTo(f, me, ai.bots[1], { x = 150, y = 0 }, 0, 1)
	check("moveTo: settled is true near the destination and false far from it",
		near.settled == true and far.settled == false)
end

-- Own-goal guard: with the ball in front of our goal and the bot on the field side of it, the bot walks round
-- the ball instead of driving it into the goal; once behind the ball it clears it.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", -300, 0, true)
	local f = frame({ [1] = me, [5] = disc(5, "blue", 200, 100, false) }, { x = -340, y = 0 })
	ai:prepareFrame(f)
	local out = ai:ownGoalGuard(f, me, ai.bots[1], 1, { opponents = { f.players[5] } }, false)
	check("own-goal guard: a bot on the field side of a ball by its goal walks round it, not straight at it",
		out ~= nil and out.kick == false and out.y ~= 0, out and string.format("%d,%d", out.x, out.y) or "nil")

	-- The spot behind the ball, on the line of the clearance.
	local g = frame({ [1] = disc(1, "red", 0, 0, true), [5] = disc(5, "blue", 200, 100, false) }, { x = -340, y = 0 })
	local cx, cy = ai:clearanceTarget(g, 1, { g.players[5] })
	local len = math.sqrt((cx + 340) ^ 2 + cy ^ 2)
	local behind = disc(1, "red", -340 - (cx + 340) / len * 40, -cy / len * 40, true)
	g.players[1] = behind
	ai:prepareFrame(g)
	check("own-goal guard: behind the ball, orbit-only mode leaves the decision to the caller",
		ai:ownGoalGuard(g, behind, ai.bots[1], 1, { opponents = { g.players[5] } }, true) == nil)
	check("own-goal guard: behind the ball, it goes for the clearance",
		ai:ownGoalGuard(g, behind, ai.bots[1], 1, { opponents = { g.players[5] } }, false) ~= nil)

	local far = frame({ [1] = me, [5] = disc(5, "blue", 200, 100, false) }, { x = 40, y = 0 })
	ai:prepareFrame(far)
	check("own-goal guard: a ball far from our goal is not its business",
		ai:ownGoalGuard(far, me, ai.bots[1], 1, { opponents = {} }, false) == nil)

	-- Blue mirrors it: its own goal is on the right.
	local blueAI = newAI({ useKeeper = false })
	blueAI:AddBot(5, "blue", -5)
	local blueMe = disc(5, "blue", 300, 0, true)
	local h = frame({ [1] = disc(1, "red", -200, 100, false), [5] = blueMe }, { x = 340, y = 0 })
	blueAI:prepareFrame(h)
	local mirrored = blueAI:ownGoalGuard(h, blueMe, blueAI.bots[5], -1, { opponents = { h.players[1] } }, false)
	check("own-goal guard: blue walks round the ball at its own goal too", mirrored ~= nil and mirrored.y ~= 0)
end

-- Own-goal guard: the bot only needs to be behind the ball along the direction it really wants to play.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local me = disc(1, "red", -326, 0, true)
	local f = frame({ [1] = me }, { x = -300, y = 0 })
	local withAim = ai:ownGoalGuard(f, me, bot, 1, { opponents = {} }, true, -175, 0)
	local withoutAim = ai:ownGoalGuard(f, me, bot, 1, { opponents = {} }, true)
	check("own-goal guard: a bot behind the ball along its aim does not walk round it", withAim == nil)
	check("own-goal guard: without an aim it still insists on the clearance side", withoutAim ~= nil)
end

-- A walk round the ball that keeps failing is given up (no endless dance).
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local me = disc(1, "red", -250, 0, true)
	local gaveUp = false
	for tick = 100, 300, 4 do
		local f = frame({ [1] = me }, { x = -300, y = 0 }, tick)
		ai:ownGoalGuard(f, me, bot, 1, { opponents = {} }, true)
		if (bot.orbitBlockedUntil or 0) > tick then
			gaveUp = true
		end
	end
	check("own-goal guard: a walk round the ball that keeps failing is given up", gaveUp)
end

-- attack() passes its chosen dribble direction to the own-goal guard.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local bot = ai.bots[1]
	local me = disc(1, "red", -326, 11, true)
	local g = frame({
		[1] = me,
		[5] = disc(5, "blue", 120, 0, false),
	}, { x = -300, y = 0 }, 100)
	ai:prepareFrame(g)

	local expected = ai:dribbleTarget(g, me, bot, 1, g.plans.red.opponents, nil)
	local receivedAim
	local originalGuard = ai.ownGoalGuard
	ai.ownGoalGuard = function(self, frameState, player, botState, attackDir, plan, orbitOnly, aimX, aimY)
		receivedAim = { x = aimX, y = aimY }
		return originalGuard(self, frameState, player, botState, attackDir, plan, orbitOnly, aimX, aimY)
	end

	local input = ai:attack(g, me, bot, 1, g.plans.red.members, g.plans.red.opponents)
	ai.ownGoalGuard = originalGuard
	local sameAim = receivedAim ~= nil
		and math.abs(receivedAim.x - expected.x) < 1e-6
		and math.abs(receivedAim.y - expected.y) < 1e-6
	check("own-goal guard: attack supplies its actual dribble direction", sameAim)
	check("own-goal guard: an aligned carrier is not sent into an orbit",
		bot.orbitSince == nil and input.x > 0.2,
		string.format("orbit=%s input=(%.2f, %.2f)", tostring(bot.orbitSince), input.x, input.y))
end

-- An idle human next to a still ball stops making the whole team wait.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(2, "red", -2)
	ai:AddBot(3, "red", -3)
	local function idleHumanFrame(tick)
		return frame({
			[1] = disc(1, "red", 0, 40, false),
			[2] = disc(2, "red", -150, 0, true),
			[3] = disc(3, "red", -100, 60, true),
			[5] = disc(5, "blue", 260, 0, false),
		}, { x = 0, y = 0 }, tick)
	end
	local first = idleHumanFrame(100)
	ai:prepareFrame(first)
	check("idle human: the bots yield to a human who has just arrived at the ball",
		first.plans.red.humanHasPriority == true and first.plans.red.pressSlot == nil)
	local later = idleHumanFrame(200)
	ai:prepareFrame(later)
	check("idle human: after standing still for a while the bots take the ball",
		later.plans.red.humanHasPriority == false and later.plans.red.pressSlot ~= nil)
end

-- A human who holds a still ball does not keep possession forever.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(2, "red", -2)
	local function holdFrame(tick)
		return frame({
			[1] = disc(1, "red", 0, 12, false),
			[2] = disc(2, "red", -150, 0, true),
			[5] = disc(5, "blue", 260, 0, false),
		}, { x = 0, y = 0 }, tick)
	end
	local early = holdFrame(100)
	ai:prepareFrame(early)
	local late = holdFrame(200)
	ai:prepareFrame(late)
	check("idle human: a human next to a still ball holds possession at first", early.possessionTeam == "red")
	check("idle human: after a while the ball counts as free and a bot presses",
		late.possessionTeam == nil and late.plans.red.pressSlot == 2)
end

-- At the rival end line the dribble target is never behind the ball.
do
	local ai = newAI({ useKeeper = false })
	ai:AddBot(1, "red", -1)
	local me = disc(1, "red", 330, 90, true)
	local f = frame({ [1] = me }, { x = 350, y = 100 })
	local target = ai:dribbleTarget(f, me, ai.bots[1], 1, {}, nil)
	check("dribble: with no room at the end line the bot cuts across, never backwards",
		target.x - 350 >= 20, string.format("dx %.1f", target.x - 350))
end

print(string.format("PASS %d match bot checks", passed))
