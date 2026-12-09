-- Measures keeperless team shape and off-ball movement in an actual 4v4 bot match.
-- Red has one neutral human plus three balancing bots; blue is a full four-bot side.
-- Tracks role coverage, pass intentions, zone decisions, teammate spacing and chasing.
local Scenario = { title = "Juego en equipo: roles, formaciones, pases y espacios" }

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

function Scenario.run(sim)
	local admin = sim:addPlayer("JM_110611YT")
	sim:join(admin, "red", "play")
	sim:run(0.5)
	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 a")
	sim:run(0.35)
	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 b")
	sim:run(0.5)

	local core = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local BotAI = sim.server.require(core:WaitForChild("MatchBotAI"))
	local originalAttack, originalDecide = BotAI.attack, BotAI.decide
	local passes = { red = 0, blue = 0 }
	local roles = {
		red = { libero = false, medio = false, delantero = false },
		blue = { libero = false, medio = false, delantero = false },
	}
	local formations = { red = {}, blue = {} }
	local keeperless = true
	local offBallPath = { red = 0, blue = 0 }
	local offBallSamples = { red = 0, blue = 0 }
	local previousPositions = {}
	local roleBySlot = {}
	local zoneDecisions = { red = 0, blue = 0 }
	local zoneRepositions = { red = 0, blue = 0 }
	local originalOpportunity = BotAI.opportunityTarget
	BotAI.opportunityTarget = function(self, frame, me, bot, ...)
		local target = originalOpportunity(self, frame, me, bot, ...)
		zoneDecisions[me.team] += 1
		if distance(target, me) > 8 then zoneRepositions[me.team] += 1 end
		return target
	end

	BotAI.attack = function(self, frame, me, bot, ...)
		local previousAt = bot.attackIntentAt
		local result = originalAttack(self, frame, me, bot, ...)
		if bot.attackIntentAt ~= previousAt and bot.attackIntent and bot.attackIntent.kind == "pass" then
			passes[me.team] += 1
		end
		return result
	end

	BotAI.decide = function(self, frame, bot, ...)
		local result = originalDecide(self, frame, bot, ...)
		roleBySlot[bot.slot] = bot.role
		local plan = frame.plans and frame.plans[bot.team]
		if plan then
			keeperless = keeperless and plan.keeperSlot == nil
		end
		if bot.teamRole and roles[bot.team] then
			roles[bot.team][bot.teamRole] = true
		end
		if bot.formation and formations[bot.team] then
			formations[bot.team][bot.formation] = true
		end
		return result
	end

	local samples = { red = 0, blue = 0 }
	local pairDistance = { red = 0, blue = 0 }
	local closePairSamples = { red = 0, blue = 0 }
	local doubleChaseSamples = { red = 0, blue = 0 }
	local previousOnTick = sim.onTick
	sim.onTick = function(match, result)
		if previousOnTick then
			previousOnTick(match, result)
		end
		local ball = match.state.ball
		for _, team in ipairs({ "red", "blue" }) do
			local bots = {}
			for slot, player in ipairs(match.state.players) do
				if player.enabled ~= false and player.isBot and player.ownerUserId ~= nil
					and player.team == team then
					table.insert(bots, { slot = slot, disc = player })
				end
			end
			if #bots >= 2 and match.state.tick % 6 == 0 then
				local totalGap, pairs, nearBall = 0, 0, 0
				for i = 1, #bots do
					local current = bots[i]
					local player, slot = current.disc, current.slot
					local previous = previousPositions[slot]
					if previous and roleBySlot[slot] ~= "carrier" then
						offBallPath[team] += distance(player, previous)
						offBallSamples[team] += 1
					end
					previousPositions[slot] = { x = player.x, y = player.y }
					if distance(player, ball) < 60 then
						nearBall += 1
					end
					for j = i + 1, #bots do
						totalGap += distance(current.disc, bots[j].disc)
						pairs += 1
					end
				end
				samples[team] += 1
				pairDistance[team] += totalGap / math.max(1, pairs)
				if totalGap / math.max(1, pairs) < 50 then
					closePairSamples[team] += 1
				end
				if nearBall >= 2 then
					doubleChaseSamples[team] += 1
				end
			end
		end
	end

	-- The human holds a neutral seat; all movement and passing decisions come from the AI.
	admin.script = function(harness, client)
		harness:keyboardDrive(client, 0, 0, false)
	end
	local seconds = 20
	-- Run a live headless match: the onTick sampler observes actual bot positions
	-- without serialising hundreds of video frames or measuring a renderer.
	sim:run(seconds)
	admin.script = nil
	sim.onTick = previousOnTick
	BotAI.attack, BotAI.decide, BotAI.opportunityTarget = originalAttack, originalDecide, originalOpportunity

	local roster = { red = 0, blue = 0 }
	for _, player in ipairs(sim.match.state.players) do
		if player.ownerUserId ~= nil and player.isBot then
			roster[player.team] += 1
		end
	end
	sim:check("bot-team: three balancing bots support the human and four bots fill the rival side",
		roster.red == 3 and roster.blue == 4,
		string.format("red %d, blue %d", roster.red, roster.blue))
	sim:check("bot-team: both sides use the keeperless tactical roles", keeperless
		and roles.red.libero and roles.red.medio and roles.red.delantero
		and roles.blue.libero and roles.blue.medio and roles.blue.delantero)
	sim:check("bot-team: the simulator collected enough real match samples",
		samples.red > 100 and samples.blue > 100,
		string.format("red %d, blue %d", samples.red, samples.blue))

	for _, team in ipairs({ "red", "blue" }) do
		local average = samples[team] > 0 and pairDistance[team] / samples[team] or 0
		local close = samples[team] > 0 and closePairSamples[team] / samples[team] or 1
		local swarm = samples[team] > 0 and doubleChaseSamples[team] / samples[team] or 1
		sim:metric("bot team " .. team, "new pass intentions per minute",
			passes[team] * 60 / seconds, "passes/min")
		sim:metric("bot team " .. team, "off-ball path length", offBallPath[team], "field units")
		sim:metric("bot team " .. team, "off-ball movement samples", offBallSamples[team], "samples")
		sim:metric("bot team " .. team, "zone decisions", zoneDecisions[team])
		sim:metric("bot team " .. team, "zone repositions", zoneRepositions[team])
		sim:metric("bot team " .. team, "average teammate spacing", average, "field units")
		sim:metric("bot team " .. team, "samples with team average gap below 50",
			close * 100, "%")
		sim:metric("bot team " .. team, "samples with two bots within 60 of the ball",
			swarm * 100, "%")
		local formationCount = 0
		for _ in pairs(formations[team]) do
			formationCount += 1
		end
		sim:metric("bot team " .. team, "number of formations observed", formationCount)
		sim:check("bot-team: non-carriers actively move off the ball",
			offBallSamples[team] > 100 and offBallPath[team] > 80,
			string.format("%s path %.1f / %d samples", team, offBallPath[team], offBallSamples[team]))
		sim:check("bot-team: zone controller evaluates and changes occupancy",
			zoneDecisions[team] > 50 and zoneRepositions[team] > 5,
			string.format("%s decisions %d / repositions %d", team, zoneDecisions[team], zoneRepositions[team]))
	end
end

return Scenario
