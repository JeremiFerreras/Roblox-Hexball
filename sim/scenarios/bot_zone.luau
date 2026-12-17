-- Full bot teams: how still and how lively the bots are, and that the human touches do not change
-- the play. Run before and after applying the zone / humanisation patches.
local Scenario = { title = "Zonas y humanizacion: bots vivos pero igual de efectivos" }

function Scenario.run(sim)
	-- Allow-listed admin name (same one bot_admin_commands uses) so /v4 b is accepted.
	local human = sim:addPlayer("JM_110611YT")
	sim:join(human, "red", "play")
	sim:run(0.3)
	sim:fireOn(human.serverPlayer, "Chatted", "/v4 b")
	sim:run(0.4)

	local frames, samples, stillSamples = 0, 0, 0
	local ballPath, lastBall = 0, nil
	local headings, turns, movingSamples = {}, 0, 0
	human.script = function(harness, client)
		frames += 1
		harness:keyboardDrive(client, 0, 0, false) -- the human only holds a seat
		local state = harness.match.state
		local ball = state.ball
		if ball and ball.enabled ~= false then
			if lastBall then
				local bx, by = ball.x - lastBall.x, ball.y - lastBall.y
				ballPath += math.sqrt(bx * bx + by * by)
			end
			lastBall = { x = ball.x, y = ball.y }
		end
		-- Only with the ball in play: the discs are frozen in a goal pause (longer when a replay is shown).
		if frames % 6 ~= 0 or not ball or harness.match.match.phase ~= "playing" then return end
		for slot, disc in ipairs(state.players) do
			if disc.ownerUserId ~= nil and disc.isBot then
				local speed = math.sqrt((disc.vx or 0) ^ 2 + (disc.vy or 0) ^ 2)
				local ballGap = math.sqrt((disc.x - ball.x) ^ 2 + (disc.y - ball.y) ^ 2)
				if ballGap > 120 then
					samples += 1
					if speed < 0.04 then
						stillSamples += 1
					end
				end
				if speed > 0.3 then
					movingSamples += 1
					local heading = math.atan2(disc.vy, disc.vx)
					local previous = headings[slot]
					if previous then
						local delta = math.abs(math.atan2(math.sin(heading - previous), math.cos(heading - previous)))
						if delta > 0.5 then
							turns += 1
						end
					end
					headings[slot] = heading
				else
					headings[slot] = nil
				end
			end
		end
	end

	local seconds = 60
	sim:record("bot-zone", human, seconds, 15)
	human.script = nil

	local score = sim.match.state.score
	local stillRatio = samples > 0 and stillSamples / samples or 1
	sim:metric("bot zone", "bots completely still, far from the ball", stillRatio * 100, "%")
	sim:metric("bot zone", "heading changes per minute (all bots)", turns * 60 / seconds)
	sim:metric("bot zone", "ball travel", ballPath, "field units")
	sim:metric("bot zone", "red goals", score.red)
	sim:metric("bot zone", "blue goals", score.blue)

	-- Thresholds to calibrate with your own baseline run before applying the patches.
	sim:check("bot-zone: the bots are not cones", stillRatio < 0.18,
		string.format("%.0f%% still samples", stillRatio * 100))
	sim:check("bot-zone: the ball is actually played", ballPath > 500,
		string.format("ball travelled %.0f units", ballPath))
end

return Scenario
