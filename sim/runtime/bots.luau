-- Test players. They only see their own client's decoded state and only act through the same
-- inputs a person uses: InputActions on keyboard clients, finger events on touch clients.
local Bots = {}

local function sign(value, deadzone)
	if value > deadzone then
		return 1
	elseif value < -deadzone then
		return -1
	end
	return 0
end

local function ownSlot(client)
	local state = client.state
	if not state then
		return nil
	end
	for slot, disc in ipairs(state.players) do
		if disc.ownerUserId == client.userId then
			return slot, disc
		end
	end
	return nil
end
Bots.ownSlot = ownSlot

-- Digital 8-direction intent toward a point.
local function toward(me, x, y)
	local dx, dy = x - me.x, y - me.y
	local distance = math.sqrt(dx * dx + dy * dy)
	if distance < 6 then
		return 0, 0
	end
	local ux, uy = dx / distance, dy / distance
	return sign(ux, 0.38), sign(uy, 0.38)
end

-- Returns moveX, moveY (-1/0/1) and whether to hold kick.
function Bots.decide(sim, client)
	local slot, me = ownSlot(client)
	if not slot then
		return 0, 0, false
	end
	local state = client.state
	local ball = state.ball
	if state.matchPhase == "finished" then
		-- Intermission: stroll around the lobby.
		if not client.stroll or sim.frame % 90 < 3 then
			client.stroll = { sim.random:NextNumber(-320, -60), sim.random:NextNumber(-110, 110) }
		end
		local x, y = toward(me, client.stroll[1], client.stroll[2])
		return x, y, false
	end
	local perTeam = 4
	local team = slot <= perTeam and "red" or "blue"
	local attack = team == "red" and 1 or -1
	local goalX = 370 * attack

	local mates = {}
	for index, disc in ipairs(state.players) do
		if disc.ownerUserId and (index <= perTeam) == (slot <= perTeam) then
			mates[#mates + 1] = { slot = index, distance = (disc.x - ball.x) ^ 2 + (disc.y - ball.y) ^ 2 }
		end
	end
	table.sort(mates, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.slot < b.slot
	end)
	local rank = 1
	for index, mate in ipairs(mates) do
		if mate.slot == slot then
			rank = index
		end
	end
	local keeper = #mates >= 3 and slot == (team == "red" and 1 or perTeam + 1)

	local dx, dy = goalX - ball.x, (client.aim or 0) - ball.y
	local length = math.sqrt(dx * dx + dy * dy) + 1e-6
	local ux, uy = dx / length, dy / length
	local bx, by = ball.x - me.x, ball.y - me.y
	local gap = math.sqrt(bx * bx + by * by) + 1e-6
	local aligned = (bx * ux + by * uy) / gap
	local kick = gap < me.radius + ball.radius + 5 and aligned > 0.55

	if keeper and rank > 1 then
		local homeX = -attack * 335
		local x, y = toward(me, homeX, math.clamp(ball.y * 0.55, -55, 55))
		return x, y, kick
	end
	if rank == 1 or state.kickoffTeam == team and rank == 1 then
		-- Get behind the ball, then drive through it.
		local tx, ty
		if aligned > 0.8 then
			tx, ty = ball.x + ux * 10, ball.y + uy * 10
		else
			tx, ty = ball.x - ux * 30, ball.y - uy * 30
			if aligned < -0.2 and gap < 45 then
				local side = (by >= 0) and -1 or 1
				tx, ty = ball.x - uy * 38 * side, ball.y + ux * 38 * side
			end
		end
		local x, y = toward(me, tx, ty)
		return x, y, kick
	end
	local lane = (rank % 2 == 0) and 1 or -1
	local tx = math.clamp(ball.x + attack * (rank == 2 and 90 or -110), -340, 340)
	local ty = math.clamp(ball.y * 0.4 + lane * (70 + 12 * rank), -150, 150)
	local x, y = toward(me, tx, ty)
	return x, y, kick
end

-- Applies the decision through the client's input devices.
function Bots.apply(sim, client, moveX, moveY, kick)
	if client.touch then
		sim:touchDrive(client, moveX, moveY, kick)
	else
		sim:keyboardDrive(client, moveX, moveY, kick)
	end
end

function Bots.step(sim, client)
	if sim.frame % 3 ~= client.phase then
		return
	end
	if sim.frame % 120 == client.phase then
		client.aim = sim.random:NextNumber(-50, 50)
	end
	Bots.apply(sim, client, Bots.decide(sim, client))
end

return Bots
