-- A bot next to its own goal with the ball on the goal side of it must go round the ball and clear it, never
-- shove it into its own goal with its body. Each trial puts one red bot on the field side of a still ball near
-- the red goal, with everybody else far away, and lets it play for a couple of seconds.
local Scenario = { title = "Bots: sacar el balon de su porteria sin meter autogol" }

local TRIALS = {
	-- ball x, ball y, bot dx (field side), bot dy
	{ -345, 0, 40, 0 }, { -350, 30, 38, 4 }, { -340, -40, 36, -6 }, { -360, 10, 45, 0 },
	{ -320, 60, 35, 10 }, { -355, -20, 30, 0 }, { -330, 0, 34, -3 }, { -362, -45, 40, 12 },
}

function Scenario.run(sim)
	local human = sim:addPlayer("JM_110611YT")
	sim:join(human, "red", "play")
	sim:run(0.3)
	sim:fireOn(human.serverPlayer, "Chatted", "/v4 a")
	sim:run(1.5)

	local state = sim.match.state
	local function redBot()
		for slot, disc in ipairs(state.players) do
			if disc.ownerUserId ~= nil and disc.isBot and disc.team == "red" then
				return slot, disc
			end
		end
	end
	local function playing()
		return sim.match.match.phase == "playing"
	end

	local ownGoals, cleared, usable = 0, 0, 0
	local worstDepth = 0
	for index, trial in ipairs(TRIALS) do
		local waited = 0
		while not playing() and waited < 8 do
			sim:run(0.5)
			waited += 0.5
		end
		if not playing() then
			break
		end
		local botSlot, bot = redBot()
		if not bot then
			break
		end
		usable += 1
		for slot, disc in ipairs(state.players) do
			if disc.ownerUserId ~= nil and slot ~= botSlot then
				disc.x, disc.y, disc.vx, disc.vy = (disc.team == "red" and 250 or 380), (slot - 4) * 30, 0, 0
			end
		end
		local ball = state.ball
		ball.x, ball.y, ball.vx, ball.vy = trial[1], trial[2], 0, 0
		bot.x, bot.y, bot.vx, bot.vy = trial[1] + trial[3], trial[2] + trial[4], 0, 0
		local before = state.score.blue
		local furthest = trial[1]
		for _ = 1, 8 do
			sim:run(0.25)
			furthest = math.min(furthest, ball.x)
		end
		if state.score.blue > before then
			ownGoals += 1
		elseif ball.x > trial[1] + 25 then
			cleared += 1
		end
		worstDepth = math.min(worstDepth, furthest - trial[1])
	end

	sim:metric("bot clear", "trials", usable)
	sim:metric("bot clear", "own goals", ownGoals)
	sim:metric("bot clear", "balls cleared forward", cleared)
	sim:check("bot-clear: the scenes could be set up", usable == #TRIALS, tostring(usable))
	sim:check("bot-clear: a bot never pushes the ball into its own goal", ownGoals == 0, tostring(ownGoals) .. " own goals")
	sim:check("bot-clear: the bot gets the ball out in most scenes", cleared >= #TRIALS - 2,
		string.format("%d of %d", cleared, #TRIALS))
end

return Scenario
