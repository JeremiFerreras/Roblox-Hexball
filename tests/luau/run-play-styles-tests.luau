local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")
local Styles = require("../../src/ReplicatedStorage/HaxballLab/PlayStyles")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

-- Catalogue ---------------------------------------------------------------------------------------------------------
check("seven styles with Equilibrado first", #Styles.List == 7 and Styles.List[1].id == "equilibrado")
check("Equilibrado is free and always owned", Styles.get("equilibrado").price == 0 and Styles.isOwned("equilibrado", {}))
do
	local seen, minPrice, maxPrice = {}, math.huge, 0
	for _, style in ipairs(Styles.List) do
		check("unique id " .. style.id, not seen[style.id])
		seen[style.id] = true
		if style.price > 0 then
			minPrice, maxPrice = math.min(minPrice, style.price), math.max(maxPrice, style.price)
			check(style.id .. " has a pro and a con", #style.pros >= 1 and #style.cons >= 1)
		else
			check(style.id .. " has no pros or cons", #style.pros == 0 and #style.cons == 0 and next(style.mods) == nil)
		end
	end
	check("paid styles cost between 500 and 1500", minPrice == 500 and maxPrice <= 1500)
	check("prices go up along the list", (function()
		local last = 0
		for _, style in ipairs(Styles.List) do
			if style.price < last then return false end
			last = style.price
		end
		return true
	end)())
end
do
	local ok, price = Styles.canBuy("conductor", 1099, {})
	check("not enough money", ok == false and price == "funds")
	ok, price = Styles.canBuy("conductor", 1100, {})
	check("enough money", ok == true and price == 1100)
	ok, price = Styles.canBuy("conductor", 9999, { conductor = true })
	check("already owned", ok == false and price == "owned")
	ok, price = Styles.canBuy("equilibrado", 9999, {})
	check("default is never bought", ok == false and price == "owned")
	ok, price = Styles.canBuy("nope", 9999, {})
	check("unknown id", ok == false and price == "unknown")
	local text = Styles.serializeOwned({ rematador = true, firme = true, equilibrado = true, bogus = true })
	check("serialize drops the default and junk", text == "firme,rematador")
	local back = Styles.parseOwned("firme,bogus,equilibrado,rematador")
	check("parse keeps only paid known styles", back.firme and back.rematador and not back.bogus and not back.equilibrado)
end

do
	local disc = {}
	Styles.apply(disc, "conductor")
	check("apply writes the style", disc.maxSpeed == 2.36 and disc.turnBoost == 0.06)
	Styles.apply(disc, nil)
	check("apply with no id resets everything to Equilibrado", disc.maxSpeed == nil and disc.turnBoost == 0
		and disc.brake == 0 and disc.pushScale == 1 and disc.kickAim == 0 and disc.kickScaleRun == 1)
	Styles.apply(disc, "bogus")
	check("an unknown id plays as Equilibrado", disc.looseAccel == 0 and disc.accelScale == 1)
end

-- Drills --------------------------------------------------------------------------------------------------------------
local PLAYER = {
	kind = "player", radius = 15, invMass = 0.5, damping = 0.96, bCoef = 0.5, acceleration = 0.1,
	kickAcceleration = 0.07, kickDamping = 0.96, kickStrength = 5, kickback = 0, kickRangeExtra = 4,
	collisionGroup = 2, collisionMask = 39,
}
local BALL = { id = "ball", kind = "ball", radius = 10, invMass = 1, damping = 0.99, bCoef = 0.5, kickable = true,
	collisionGroup = 1, collisionMask = 0xFFFFFFFF }

local function newWorld()
	return Core.newWorld({ solverMode = "classicDiscrete", continuousCollisionSubsteps = true, useBounds = false,
		maxSubsteps = 128 })
end
local function addPlayer(world, id, styleId, x, y, vx, vy)
	local spec = table.clone(PLAYER)
	spec.id, spec.x, spec.y, spec.vx, spec.vy = id, x or 0, y or 0, vx or 0, vy or 0
	local disc = Core.addDisc(world, spec)
	if styleId then
		Styles.apply(disc, styleId)
	end
	return disc
end
local function addBall(world, x, y)
	local spec = table.clone(BALL)
	spec.x, spec.y = x, y
	return Core.addDisc(world, spec)
end
local function run(world, ticks, inputsFor)
	for _ = 1, ticks do
		Core.stepWorld(world, inputsFor and inputsFor(world.tick) or {})
	end
end
local function speed(d)
	return math.sqrt(d.vx * d.vx + d.vy * d.vy)
end

local RIGHT = { [1] = { x = 1, y = 0 } }
local LEFT = { [1] = { x = -1, y = 0 } }

local Drills = {}

function Drills.topSpeed(styleId)
	local w = newWorld()
	local p = addPlayer(w, 1, styleId)
	run(w, 200, function() return RIGHT end)
	return speed(p)
end

function Drills.sprint150(styleId) -- ticks to cover 150 units from rest
	local w = newWorld()
	local p = addPlayer(w, 1, styleId)
	for tick = 1, 400 do
		Core.stepWorld(w, RIGHT)
		if p.x >= 150 then
			return tick
		end
	end
	return 400
end

function Drills.reversal(styleId) -- ticks from full speed until moving back at speed 1
	local w = newWorld()
	local p = addPlayer(w, 1, styleId)
	run(w, 120, function() return RIGHT end)
	for tick = 1, 300 do
		Core.stepWorld(w, LEFT)
		if p.vx <= -1 then
			return tick
		end
	end
	return 300
end

function Drills.stopping(styleId) -- distance covered after letting go at full speed
	local w = newWorld()
	local p = addPlayer(w, 1, styleId)
	run(w, 120, function() return RIGHT end)
	local x0 = p.x
	run(w, 300, function() return {} end)
	return p.x - x0
end

local function kickDrill(styleId, startSpeed, angleDeg, inputAngleDeg)
	local w = newWorld()
	local p = addPlayer(w, 1, styleId, 0, 0, startSpeed, 0)
	local gap = 15 + 10 + 2
	local a = math.rad(angleDeg)
	local ball = addBall(w, math.cos(a) * gap, math.sin(a) * gap)
	local input = { x = 0, y = 0, kick = true }
	if inputAngleDeg then
		input.x, input.y = math.cos(math.rad(inputAngleDeg)), math.sin(math.rad(inputAngleDeg))
	end
	Core.stepWorld(w, { [1] = input })
	return ball
end

function Drills.kickStanding(styleId)
	return speed(kickDrill(styleId, 0, 0))
end

function Drills.kickRunning(styleId)
	return speed(kickDrill(styleId, 2.4, 0))
end

-- Pass consistency: how far the ball leaves from the pointed direction when the contact is off-centre (soft touch).
function Drills.passError(styleId)
	local ball = kickDrill(styleId, 0.2, 38, 0)
	local angle = math.deg(math.atan2(ball.vy, ball.vx))
	return math.abs(angle - 0)
end

function Drills.shoved(styleId) -- how far a head-on contact with an Equilibrado opponent moves this player back
	local w = newWorld()
	local a = addPlayer(w, 1, styleId, -40, 0, 1.6, 0)
	local b = addPlayer(w, 2, nil, 40, 0, -1.6, 0)
	run(w, 60, function() return { [1] = { x = 1, y = 0 }, [2] = { x = -1, y = 0 } } end)
	return a.x + 100 -- larger = pushed back less
end

function Drills.looseBall(styleId) -- ticks to reach a ball nobody has touched, 260 units away
	local w = newWorld()
	local p = addPlayer(w, 1, styleId)
	local ball = addBall(w, 260, 0)
	for tick = 1, 400 do
		Core.stepWorld(w, RIGHT)
		local dx, dy = ball.x - p.x, ball.y - p.y
		if math.sqrt(dx * dx + dy * dy) < 15 + 10 + 4 then
			return tick
		end
	end
	return 400
end

-- Equilibrado must not change a single number against a disc that never heard of styles.
do
	local metrics = { "topSpeed", "sprint150", "reversal", "stopping", "kickStanding", "kickRunning", "passError",
		"shoved", "looseBall" }
	for _, name in ipairs(metrics) do
		check("Equilibrado is neutral: " .. name, Drills[name]("equilibrado") == Drills[name](nil))
	end
end

-- Balance ----------------------------------------------------------------------------------------------------------------
-- Each metric as "bigger is better" ratio against Equilibrado.
-- { label, drill, lower-is-better, isPassMetric, weight }. The weight is the price of 1 % of that stat: how much it
-- changes a match. Speed and acceleration touch everything, pass precision only soft touches. Every paid style has to
-- land near zero on the weighted sum so all of them compete in the same league.
local Metrics = {
	{ "velocidad punta", "topSpeed", false, false, 3.0 },
	{ "arranque (150u)", "sprint150", true, false, 2.5 },
	{ "giro 180", "reversal", true, false, 1.5 },
	{ "frenada", "stopping", true, false, 1.0 },
	{ "patada parado", "kickStanding", false, false, 1.0 },
	{ "patada lanzado", "kickRunning", false, false, 1.2 },
	{ "error de pase", "passError", true, true, 0.4 },
	{ "aguante choque", "shoved", false, false, 0.8 },
	{ "balón suelto", "looseBall", true, false, 1.0 },
}
local NET_LIMIT = 6
local function ratios(styleId)
	local out = {}
	for index, metric in ipairs(Metrics) do
		local base = Drills[metric[2]]("equilibrado")
		local value = Drills[metric[2]](styleId)
		local ratio = metric[3] and (base / value) or (value / base)
		out[index] = ratio
	end
	return out
end

print(string.format("%-14s", "ratio vs Equil.") .. (function()
	local header = {}
	for _, metric in ipairs(Metrics) do
		table.insert(header, string.format("%16s", metric[1]))
	end
	return table.concat(header)
end)())
for _, style in ipairs(Styles.List) do
	local r = ratios(style.id)
	local cells, ups, downs, worst, best, net = {}, 0, 0, 1, 1, 0
	for _, value in ipairs(r) do
		table.insert(cells, string.format("%16.3f", value))
		if value >= 1.04 then ups += 1 end
		if value <= 0.97 then downs += 1 end
		local metric = Metrics[#cells]
		net += metric[5] * (value - 1) * 100
		if not metric[4] then
			worst, best = math.min(worst, value), math.max(best, value)
		end
	end
	print(string.format("%-14s", style.name) .. table.concat(cells) .. string.format("   neto %+.1f", net))
	if style.price > 0 then
		check(style.id .. " is in the same league (net " .. string.format("%+.1f", net) .. ")", math.abs(net) <= NET_LIMIT)
		check(style.id .. " is better at something (>=4%)", ups >= 1)
		check(style.id .. " is worse at something (>=3%)", downs >= 1)
		check(style.id .. " stays within -40% / +45%", worst >= 0.6 and best <= 1.45)
	end
end

print(string.format("PASS: play styles, %d checks", passed))
