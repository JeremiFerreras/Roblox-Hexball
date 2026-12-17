-- Full bot teams: measure how often a bot stands still beside a still ball and how often the own-goal
-- guard keeps orbiting or has to abandon its orbit. Compare the metrics before and after the AI fixes.
local Scenario = { title = "Bots parados con el balon: guardia de area y humano quieto" }

function Scenario.run(sim)
	local human = sim:addPlayer("JM_110611YT")
	sim:join(human, "red", "play")
	sim:run(0.3)
	sim:fireOn(human.serverPlayer, "Chatted", "/v4 b")
	sim:run(0.4)

	local core = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local BotAI = sim.server.require(core:WaitForChild("MatchBotAI"))

	-- Observe the real guard without changing its result.
	local guard = BotAI.ownGoalGuard
	local orbitThinks, orbitGiveUps = 0, 0
	BotAI.ownGoalGuard = function(self, frame, me, bot, ...)
		local blockedBefore = bot.orbitBlockedUntil or 0
		local output = guard(self, frame, me, bot, ...)
		if output ~= nil and bot.orbitSince ~= nil then
			orbitThinks += 1
		end
		if (bot.orbitBlockedUntil or 0) > blockedBefore then
			orbitGiveUps += 1
		end
		return output
	end

	local frames, atBallSamples, idleAtBall = 0, 0, 0
	human.script = function(harness, client)
		frames += 1
		harness:keyboardDrive(client, 0, 0, false) -- the human only holds a seat
		-- Only with the ball in play: the discs are frozen in a goal pause (longer when a replay is shown).
		if frames % 6 ~= 0 or harness.match.match.phase ~= "playing" then
			return
		end
		local state = harness.match.state
		local ball = state.ball
		if not ball or ball.enabled == false then
			return
		end
		local ballSpeed = math.sqrt((ball.vx or 0) ^ 2 + (ball.vy or 0) ^ 2)
		for _, disc in ipairs(state.players) do
			if disc.ownerUserId ~= nil and disc.isBot then
				local gap = math.sqrt((disc.x - ball.x) ^ 2 + (disc.y - ball.y) ^ 2)
				if gap < 45 then
					atBallSamples += 1
					local speed = math.sqrt((disc.vx or 0) ^ 2 + (disc.vy or 0) ^ 2)
					if speed < 0.05 and ballSpeed < 0.3 then
						idleAtBall += 1
					end
				end
			end
		end
	end

	local seconds = 90
	sim:record("bot-idle", human, seconds, 15)
	human.script = nil
	BotAI.ownGoalGuard = guard

	local ratio = atBallSamples > 0 and idleAtBall / atBallSamples or 0
	sim:metric("bot idle", "bot standing still at a still ball", ratio * 100, "%")
	sim:metric("bot idle", "own-goal guard orbit thinks", orbitThinks)
	sim:metric("bot idle", "own-goal guard gave up the orbit", orbitGiveUps)
	sim:check("bot-idle: bots do not stand still at the ball", ratio < 0.25,
		string.format("%.0f%% of the samples", ratio * 100))
	sim:check("bot-idle: the own-goal guard does not dance for long", orbitGiveUps <= 3,
		string.format("%d give-ups in %ds", orbitGiveUps, seconds))
end

return Scenario
