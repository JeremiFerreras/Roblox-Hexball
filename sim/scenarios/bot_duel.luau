-- One scripted human and three balancing bots against four bots.
-- Measures ball movement and the AI's anti-stall recovery before/after tuning.
local Scenario = { title = "Duelo de bots: humano + tres bots contra cuatro bots" }

local function sign(value)
	return value < 0 and -1 or value > 0 and 1 or 0
end

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function countRoster(state)
	local counts = { redHumans = 0, blueHumans = 0, redBots = 0, blueBots = 0 }
	for _, disc in ipairs(state.players or {}) do
		if disc.ownerUserId ~= nil then
			local side = disc.team == "red" and "red" or "blue"
			if disc.isBot then
				counts[side .. "Bots"] += 1
			else
				counts[side .. "Humans"] += 1
			end
		end
	end
	return counts
end

function Scenario.run(sim)
	-- This name is in the repository's current AdminCommandConfig allowlist.
	local human = sim:addPlayer("JM_110611YT")
	sim:join(human, "red", "play")
	sim:run(0.3)
	sim:fireOn(human.serverPlayer, "Chatted", "/v4 a")
	sim:run(0.3)
	sim:fireOn(human.serverPlayer, "Chatted", "/v4 b")
	sim:run(0.5)

	local counts = countRoster(sim.match.state)
	local slot = require("../runtime/bots").ownSlot(human)
	sim:check("bot-duel: one human plus three bots face four bots",
		slot ~= nil and slot <= 4
			and counts.redHumans == 1 and counts.redBots == 3
			and counts.blueHumans == 0 and counts.blueBots == 4,
		string.format("red %d+%d, blue %d+%d",
			counts.redHumans, counts.redBots, counts.blueHumans, counts.blueBots))
	if not slot then
		return
	end

	local core = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local BotAI = sim.server.require(core:WaitForChild("MatchBotAI"))
	local approach = BotAI.approachBall
	local charges = 0
	BotAI.approachBall = function(self, frame, me, bot, targetX, targetY, mode)
		local before = bot.chargeUntil
		local output = approach(self, frame, me, bot, targetX, targetY, mode)
		if bot.chargeUntil ~= before then
			charges += 1
		end
		return output
	end

	local frames, ballPath, humanPath, botPath, lastBall, lastHuman, lastBots = 0, 0, 0, 0, nil, nil, {}
	local seconds = 18
	human.script = function(harness, client)
		frames += 1
		local state = harness.match.state
		local me, ball = state.players[slot], state.ball
		if not me or not ball or ball.enabled == false then
			return
		end

		if lastBall then
			ballPath += distance(ball, lastBall)
		end
		lastBall = { x = ball.x, y = ball.y }
		if lastHuman then
			humanPath += distance(me, lastHuman)
		end
		lastHuman = { x = me.x, y = me.y }

		for botSlot = 1, 8 do
			local disc = state.players[botSlot]
			if disc and disc.isBot and disc.team == "red" then
				local previous = lastBots[botSlot]
				if previous then
					botPath += distance(disc, previous)
				end
				lastBots[botSlot] = { x = disc.x, y = disc.y }
			end
		end

		local dx, dy = ball.x - me.x, ball.y - me.y
		local gap = math.sqrt(dx * dx + dy * dy)
		local moveX, moveY, kick = 0, 0, false
		if gap > 30 then
			moveX = math.abs(dx / gap) > 0.32 and sign(dx) or 0
			moveY = math.abs(dy / gap) > 0.32 and sign(dy) or 0
		else
			local goalX, goalY = 370 - me.x, -me.y
			local goalLength = math.max(1, math.sqrt(goalX * goalX + goalY * goalY))
			moveX = math.abs(goalX / goalLength) > 0.32 and sign(goalX) or 0
			moveY = math.abs(goalY / goalLength) > 0.32 and sign(goalY) or 0
			kick = me.x > 170 and math.abs(me.y) < 70 and frames % 30 < 6
		end
		harness:keyboardDrive(client, moveX, moveY, kick)
	end

	sim:record("bot-duel", human, seconds, 15)
	human.script = nil
	BotAI.approachBall = approach

	local score = sim.match.state.score
	sim:metric("bot duel", "red goals (human + 3 bots)", score.red)
	sim:metric("bot duel", "blue goals (4 bots)", score.blue)
	sim:metric("bot duel", "ball travel", ballPath, "field units")
	sim:metric("bot duel", "human path length", humanPath, "field units")
	sim:metric("bot duel", "red bot path length", botPath, "field units")
	sim:metric("bot duel", "stalled chases (charges)", charges)
	sim:metric("bot duel", "stalled chases per minute", charges * 60 / seconds)

	sim:check("bot-duel: the human input driver moves during the recording", humanPath > 60,
		string.format("human moved %.0f units", humanPath))
	sim:check("bot-duel: the match has live ball movement", ballPath > 250,
		string.format("ball travelled %.0f units", ballPath))
	sim:check("bot-duel: the three red bots remain active", botPath > 100,
		string.format("red bots travelled %.0f units", botPath))
end

return Scenario
