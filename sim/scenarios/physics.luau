-- Controlled measurements of the live physics, taken from the authoritative simulation.
-- The scenario only places discs; every following tick is computed by the game.
local Scenario = { title = "Medidas de la física real" }

function Scenario.run(sim)
	local client = sim:addPlayer("Probador")
	sim:join(client, "red")
	local slot = require("../runtime/bots").ownSlot(client)
	sim:run(3)
	local state = sim.match.state
	local player, ball = state.players[slot], state.ball

	local function place(disc, x, y)
		disc.x, disc.y, disc.vx, disc.vy = x, y, 0, 0
	end
	-- Take the kickoff so the clock and normal collisions apply.
	place(player, -40, 0)
	place(ball, 0, 0)
	sim:keyboardDrive(client, 1, 0, false)
	sim:run(1)
	sim:keyboardDrive(client, 0, 0, false)
	sim:run(1)

	local rows = {}
	local function sample(seconds, label)
		for _ = 1, math.floor(seconds * 60) do
			sim:step()
			rows[#rows + 1] = { #rows / 60, math.sqrt(player.vx ^ 2 + player.vy ^ 2), math.sqrt(ball.vx ^ 2 + ball.vy ^ 2) }
		end
	end

	-- Acceleration, top speed and braking, away from the ball.
	place(ball, 0, 150)
	place(player, -300, -80)
	sim:run(0.2)
	local x0 = player.x
	rows = {}
	sim:keyboardDrive(client, 1, 0, false)
	local startTick = state.tick
	sample(3, "run")
	local top = 0
	for _, row in ipairs(rows) do
		top = math.max(top, row[2])
	end
	local reach
	for index, row in ipairs(rows) do
		if row[2] >= 0.9 * top then
			reach = index / 60
			break
		end
	end
	local runDistance = player.x - x0
	local releaseX = player.x
	sim:keyboardDrive(client, 0, 0, false)
	sample(2.5, "brake")
	sim:metric("physics", "player top speed", top * 60, "units/s")
	sim:metric("physics", "time to 90 % of top speed", reach or 0, "s")
	sim:metric("physics", "distance covered in 3 s from rest", runDistance, "units")
	sim:metric("physics", "braking distance after releasing", player.x - releaseX, "units")
	sim:check("physics: holding a direction accelerates the player", top > 0.5, string.format("%.3f", top))
	sim:check("physics: releasing the keys brings the player to rest",
		math.abs(player.vx) < 0.1, string.format("%.3f", player.vx))
	sim:series("velocidad-jugador", { "segundos", "jugador" }, rows)

	-- The loose ball can roll into a goal while the player runs and brakes. Whether it goes in depends on tiny timing
	-- differences, so a standing kick has to wait until the match is playing again before placing anything.
	sim:check("physics: the match is playing before the standing kick", sim:waitUntil(30, function()
		return sim.match.match.phase == "playing"
	end))

	-- A standing kick.
	place(player, -200, -100)
	place(ball, -200 + player.radius + ball.radius + 1, -100)
	sim:keyboardDrive(client, 0, 0, false)
	sim:run(0.5)
	rows = {}
	local bx = ball.x
	sim:keyboardDrive(client, 0, 0, true)
	sample(0.2, "kick")
	sim:keyboardDrive(client, 0, 0, false)
	sample(5, "roll")
	local fastest = 0
	for _, row in ipairs(rows) do
		fastest = math.max(fastest, row[3])
	end
	sim:metric("physics", "ball speed from a standing kick", fastest * 60, "units/s")
	sim:metric("physics", "distance rolled in 5.2 s", ball.x - bx, "units")
	sim:check("physics: a kick launches the ball", fastest > 2, string.format("%.3f", fastest))
	sim:series("velocidad-balon", { "segundos", "balón" }, (function()
		local out = {}
		for _, row in ipairs(rows) do
			out[#out + 1] = { row[1], row[3] }
		end
		return out
	end)())

	-- Shot into an empty goal: the whole goal sequence.
	place(player, 250, 0)
	place(ball, 250 + player.radius + ball.radius + 1, 0)
	for index, other in ipairs(state.players) do
		if index ~= slot and other.enabled ~= false then
			place(other, -200, 150)
		end
	end
	sim:run(0.3)
	local goals = sim.stats.goals
	sim:keyboardDrive(client, 0, 0, true)
	sim:run(0.2)
	sim:keyboardDrive(client, 0, 0, false)
	local scored = sim:waitUntil(4, function()
		return sim.stats.goals > goals
	end)
	sim:check("rules: a shot into the goal scores", scored)
	sim:run(0.6)
	sim:screenshot(client, "01-gol")

	-- Walls: a ball sent hard into a wall bounces back inside the pitch.
	sim:waitUntil(8, function()
		return sim.match.match.phase ~= "goalPause"
	end)
	sim:run(0.2)
	place(player, -40, 0)
	sim:keyboardDrive(client, 1, 0, false)
	sim:run(1)
	sim:keyboardDrive(client, 0, 0, false)
	place(player, -300, 100)
	place(ball, 0, 0)
	sim:run(0.1)
	ball.vx, ball.vy = 2, 6
	local bounced = sim:waitUntil(3, function()
		return ball.vy < 0
	end)
	sim:check("physics: the ball bounces off the walls", bounced and math.abs(ball.y) < 200,
		string.format("y %.1f vy %.2f", ball.y, ball.vy))
end

return Scenario
