-- The goal celebration: the ball rolls on into the net and fades, the effect bursts, the players keep moving,
-- and the kickoff reset puts everything back.
local Scenario = { title = "Efecto de gol: balón en la red, desvanecido, jugadores libres y reinicio" }

function Scenario.run(sim)
	local red = sim:addPlayer("Rojo", { viewport = { 1280, 720 } })
	local blue = sim:addPlayer("Azul", { viewport = { 1280, 720 } })
	sim:join(red, "red", "play")
	sim:join(blue, "blue", "play")
	sim:check("goal effect: both players are on the pitch", sim:waitUntil(30, function()
		local owned = 0
		for _, p in ipairs(sim.match and sim.match.state.players or {}) do
			owned += p.ownerUserId ~= nil and 1 or 0
		end
		return owned == 2
	end))
	sim:run(0.5)
	local match = sim.match
	local state = match.state
	match.match.phase, match.match.kickoffTeam, match.match.remainingTicks = "playing", nil, 0
	red.script = function(harness, client) harness:keyboardDrive(client, -1, 1, false) end
	local ball = state.ball
	ball.x, ball.y, ball.vx, ball.vy = 340, 0, 7, 0
	sim:check("goal effect: the goal counts", sim:waitUntil(5, function() return match.match.phase == "goalPause" end))
	local goalX = ball.x
	local mover
	for _, p in ipairs(state.players) do
		if p.ownerUserId ~= nil and p.team == "red" then
			mover = p
		end
	end
	mover.x, mover.y = 250, -60 -- near the goal, so the camera shows it
	local startX, startY = mover.x, mover.y
	sim:run(0.15)
	sim:check("goal effect: the ball carries on into the net", ball.x > goalX + 2)
	sim:screenshot(red, "01-ball-in-net")
	sim:run(0.3)
	sim:screenshot(red, "02-burst")
	sim:run(0.25)
	sim:screenshot(red, "03-rings")
	sim:check("goal effect: players move during the celebration",
		math.abs(mover.x - startX) + math.abs(mover.y - startY) > 10)
	local gui = sim:findGui(red, "SimpleSoccerStadium2D")
	local token = gui and gui:FindFirstChild("Ball", true)
	sim:check("goal effect: the ball has faded out", token ~= nil and token.BackgroundTransparency == 1)
	sim:check("goal effect: the burst is drawn", gui ~= nil and gui:FindFirstChild("GoalRing", true) ~= nil)
	sim:check("goal effect: the kickoff follows", sim:waitUntil(15, function() return match.match.phase == "kickoff" end))
	sim:run(0.5)
	sim:check("goal effect: the ball is back and visible", token.BackgroundTransparency == 0 and ball.x == 0)
	sim:check("goal effect: nothing of the effect is left", gui:FindFirstChild("GoalRing", true) == nil)
end

return Scenario
