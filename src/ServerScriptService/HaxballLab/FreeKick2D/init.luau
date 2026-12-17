-- Tiro libre: colocación y restricciones. Lógica pura, sin servicios de Roblox.
-- Todavía no hay detección de faltas; hoy solo lo inicia el comando /tr.
local FreeKick = {}

FreeKick.Radius = 75 -- área protegida y distancia de la barrera
FreeKick.DurationTicks = 5 * 60
FreeKick.BarrierSlide = 30 -- cuánto puede moverse la barrera de lado
FreeKick.MinGoalDistance = 150 -- más cerca del arco rival, el balón se echa atrás
FreeKick.BoostNear, FreeKick.BoostFar, FreeKick.MaxBoost = 150, 500, 1.5

-- El rojo ataca hacia +x y el azul hacia -x.
local GOAL_X = 370
local SPOT_X, SPOT_Y = 340, 140
local BOUND_X, BOUND_Y = 405, 185

local function attack(team)
	return team == "red" and 1 or -1
end

function FreeKick.boost(distance)
	local t = math.clamp((distance - FreeKick.BoostNear) / (FreeKick.BoostFar - FreeKick.BoostNear), 0, 1)
	return 1 + (FreeKick.MaxBoost - 1) * t
end

local function place(disc, x, y)
	disc.x, disc.y, disc.vx, disc.vy = x, y, 0, 0
end

-- Saca un disco del área protegida. Si el borde cae fuera del campo, lo manda hacia el centro.
local function keepOut(disc, fk)
	local dx, dy = disc.x - fk.x, disc.y - fk.y
	local d = math.sqrt(dx * dx + dy * dy)
	if d >= fk.radius then
		return
	end
	local nx, ny = 1, 0
	if d > 1e-6 then
		nx, ny = dx / d, dy / d
	end
	local x, y = fk.x + nx * fk.radius, fk.y + ny * fk.radius
	if math.abs(x) > BOUND_X or math.abs(y) > BOUND_Y then
		local cx, cy = -fk.x, -fk.y
		local length = math.sqrt(cx * cx + cy * cy)
		if length > 1e-6 then
			nx, ny = cx / length, cy / length
		else
			nx, ny = 1, 0
		end
		x, y = fk.x + nx * fk.radius, fk.y + ny * fk.radius
	end
	disc.x, disc.y = x, y
	local inward = disc.vx * nx + disc.vy * ny
	if inward < 0 then
		disc.vx -= inward * nx
		disc.vy -= inward * ny
	end
end

-- La barrera queda sobre la línea balón-arco y solo se desliza de lado.
local function holdBarrier(disc, fk)
	local px, py = -fk.uy, fk.ux
	local baseX, baseY = fk.x + fk.ux * fk.radius, fk.y + fk.uy * fk.radius
	local side = math.clamp((disc.x - baseX) * px + (disc.y - baseY) * py, -FreeKick.BarrierSlide, FreeKick.BarrierSlide)
	local speed = disc.vx * px + disc.vy * py
	if math.abs(side) >= FreeKick.BarrierSlide and speed * side > 0 then
		speed = 0
	end
	disc.x, disc.y = baseX + px * side, baseY + py * side
	disc.vx, disc.vy = px * speed, py * speed
end

local function pickBarrier(players, team, goalX, random)
	local opponents, keeper, keeperDistance = {}, nil, math.huge
	for slot, p in ipairs(players) do
		if p.enabled ~= false and p.team ~= team then
			local d = (p.x - goalX) ^ 2 + p.y ^ 2
			if d < keeperDistance then
				keeper, keeperDistance = slot, d
			end
			table.insert(opponents, slot)
		end
	end
	-- El más cercano a su arco hace de portero: nunca va a la barrera.
	for index, slot in ipairs(opponents) do
		if slot == keeper then
			table.remove(opponents, index)
			break
		end
	end
	if #opponents == 0 then
		return nil
	end
	return opponents[random(1, #opponents)]
end

-- Coloca balón, cobrador y barrera. Devuelve el estado del tiro libre o nil.
function FreeKick.start(state, takerSlot, random)
	local taker = state.players[takerSlot]
	if not taker or taker.enabled == false then
		return nil
	end
	local direction = attack(taker.team)
	local goalX = GOAL_X * direction
	local x, y = math.clamp(taker.x, -SPOT_X, SPOT_X), math.clamp(taker.y, -SPOT_Y, SPOT_Y)
	local distance = math.sqrt((goalX - x) ^ 2 + y ^ 2)
	if distance < FreeKick.MinGoalDistance then
		if distance < 1e-6 then
			x, y = goalX - direction * FreeKick.MinGoalDistance, 0
		else
			local scale = FreeKick.MinGoalDistance / distance
			x, y = goalX + (x - goalX) * scale, y * scale
		end
		distance = FreeKick.MinGoalDistance
	end
	local ux, uy = (goalX - x) / distance, -y / distance
	local fk = {
		x = x, y = y, ux = ux, uy = uy, radius = FreeKick.Radius,
		takerSlot = takerSlot, takerUserId = taker.ownerUserId, team = taker.team,
		barrierSlot = pickBarrier(state.players, taker.team, goalX, random or math.random),
		boost = FreeKick.boost(distance), remainingTicks = FreeKick.DurationTicks,
	}
	place(state.ball, x, y)
	for _, p in ipairs(state.players) do
		p.vx, p.vy = 0, 0
	end
	-- El cobrador queda detrás del balón, mirando al arco.
	local back = taker.radius + state.ball.radius + 2 -- dentro del alcance de la patada
	place(taker, x - ux * back, y - uy * back)
	if fk.barrierSlot then
		place(state.players[fk.barrierSlot], x + ux * fk.radius, y + uy * fk.radius)
	end
	FreeKick.hold(state, fk)
	return fk
end

-- Restricciones de cada tick mientras no se haya cobrado.
function FreeKick.hold(state, fk)
	place(state.ball, fk.x, fk.y)
	for slot, p in ipairs(state.players) do
		if p.enabled ~= false and slot ~= fk.takerSlot then
			if slot == fk.barrierSlot then
				holdBarrier(p, fk)
			else
				keepOut(p, fk)
			end
		end
	end
end

return FreeKick
