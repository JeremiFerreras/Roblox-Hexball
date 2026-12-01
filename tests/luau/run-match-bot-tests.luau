-- Direct regression tests for the production match-bot decision module.
local BotAI = require("../../src/ServerScriptService/HaxballLab/MatchBotAI")
local Performance = require("../../src/ServerScriptService/HaxballLab/MatchPerformance")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")

local passed = 0
local function check(name, condition, detail)
	assert(condition, "FAIL " .. name .. (detail and (": " .. detail) or ""))
	passed += 1
	print("PASS " .. name .. (detail and (" — " .. detail) or ""))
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

-- A blue defender must move left from its own half toward the carrier, mirroring red.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(1, "red", -1)
	ai:AddBot(5, "blue", -2)
	local ball = { x = 0, y = 0 }
	local redFrame = frame({
		[1] = disc(1, "red", -250, 0, true),
		[5] = disc(5, "blue", 0, 0, false),
	}, ball)
	local blueFrame = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", 250, 0, true),
	}, ball)
	local redX = ai:defend(redFrame, redFrame.players[1], ai.bots[1], 1, redFrame.players[5], math.huge)
	local blueX = ai:defend(blueFrame, blueFrame.players[5], ai.bots[5], -1, blueFrame.players[1], math.huge)
	check("defense: red and blue move toward the ball-side lane", redX == 1 and blueX == -1,
		string.format("red x=%s, blue x=%s", tostring(redX), tostring(blueX)))
end

-- The second defender covers a lane instead of joining the closest defender's press.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(5, "blue", -5)
	ai:AddBot(6, "blue", -6)
	local f = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", 40, 0, true),
		[6] = disc(6, "blue", 120, 80, true),
	}, { x = 0, y = 0 })
	local input = ai:decide(f, ai.bots[6])
	local x, y = input.x, input.y
	check("defense: second bot covers instead of swarming", x == 0 and y == -1,
		string.format("x=%s y=%s", tostring(x), tostring(y)))
end

-- Two bots arriving within a few units of one another must not both press the same carrier.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(5, "blue", -5)
	ai:AddBot(6, "blue", -6)
	local f = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", -60, 0, true),
		[6] = disc(6, "blue", 0, 63, true),
	}, { x = 0, y = 0 })
	local first = ai:decide(f, ai.bots[5])
	local second = ai:decide(f, ai.bots[6])
	check("defense: near-equal bots pick one presser", first.y == 0 and second.y == -1,
		string.format("slot 5 y=%s, slot 6 y=%s", tostring(first.y), tostring(second.y)))
end

-- A human teammate wins a near-equal race to a rival carrier; the bot covers behind.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(6, "blue", -6)
	local f = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", -20, 0, false),
		[6] = disc(6, "blue", 30, 30, true),
	}, { x = 0, y = 0 })
	local input = ai:decide(f, ai.bots[6])
	check("defense: human gets priority over a nearly tied bot", input.x == 1 and input.y == -1,
		string.format("x=%s y=%s", tostring(input.x), tostring(input.y)))
end

-- Human priority also applies when another bot is a few units closer to the carrier.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(5, "blue", -5)
	ai:AddBot(6, "blue", -6)
	local f = frame({
		[1] = disc(1, "red", 0, 0, false),
		[5] = disc(5, "blue", 30, 30, true),
		[6] = disc(6, "blue", -40, 0, true),
		[7] = disc(7, "blue", 0, 48, false),
	}, { x = 0, y = 0 })
	local input = ai:decide(f, ai.bots[5])
	check("defense: human priority beats a slightly closer bot", input.x == 1 and input.y == -1,
		string.format("x=%s y=%s", tostring(input.x), tostring(input.y)))
end

-- A nearby human teammate gets an outlet lane while the bots avoid racing into their feet.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(6, "blue", -6)
	ai:AddBot(7, "blue", -7)
	local f = frame({
		[1] = disc(1, "red", 330, 100, false),
		[5] = disc(5, "blue", 0, 60, false),
		[6] = disc(6, "blue", 0, 30, true),
		[7] = disc(7, "blue", 0, 95, true),
	}, { x = 0, y = 0 })
	local x, y = ai:decide(f, ai.bots[7]).x, ai:decide(f, ai.bots[7]).y
	check("teamplay: bot opens a lane for a human teammate", x == -1 and y == 0,
		string.format("x=%s y=%s", tostring(x), tostring(y)))
end

-- The two closest bot slots should receive visibly different support lanes around a human carrier.
do
	local ai = BotAI.new(Profile)
	ai:AddBot(6, "blue", -6)
	ai:AddBot(7, "blue", -7)
	local f = frame({
		[5] = disc(5, "blue", 0, 0, false),
		[6] = disc(6, "blue", -80, 0, true),
		[7] = disc(7, "blue", -80, 10, true),
	}, { x = 0, y = 0 })
	local supportA = ai:support(f, f.players[6], ai.bots[6], -1, f.players[5])
	local supportB = ai:support(f, f.players[7], ai.bots[7], -1, f.players[5])
	check("teamplay: adjacent bots keep separate support lanes",
		math.abs(supportA.y - supportB.y) >= 100,
		string.format("support lane gap %.1f units", math.abs(supportA.y - supportB.y)))
end

-- The bot should not kick a ball that is already moving quickly toward its chosen target.
do
	local ai = BotAI.new(Profile)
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

-- Decision + command delays must prevent an instant zero-ping reaction.
do
	local ai = BotAI.new(Profile)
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

-- A new bot must not consume delayed observations from the previous owner of its slot.
do
	local ai = BotAI.new(Profile)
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

print(string.format("PASS %d match bot checks", passed))
