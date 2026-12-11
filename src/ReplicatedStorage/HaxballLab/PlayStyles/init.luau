-- Permanent play styles ("Estilos"): one passive trait is worn at a time, bought once with match money
-- and switched for free. Pure data and arithmetic: no Roblox services, so the server (authority), the
-- client prediction and the tests all read the same numbers.
--
-- Every style trades something for something. The modifiers below are the physics-level knobs that
-- PhysicsCore2D understands (neutral values change nothing):
--   accelScale      multiplies the acceleration from standstill (the effect fades out at full speed)
--   maxSpeed        caps the speed before damping (unset = no cap; the natural cap is about 2.5)
--   turnBoost       acceleration change when reversing: +0.5 = 50% more at a full reversal, negative = less
--   brake           extra speed lost per tick while no direction is held
--   kickScaleRest   kick power while standing still, as a multiple of the base kick
--   kickScaleRun    kick power at full running speed
--   kickAim         0..1: how far a soft touch leans towards the direction the player points (fades with speed)
--   looseAccel      extra acceleration towards a ball nobody has touched for half a second
--   pushScale       < 1 makes the player behave as heavier against other players only
-- Colours follow colour psychology: grey = neutral, brown = solid and stable, green = recovery, blue = trust and
-- precision, red = power, amber = energy and agility.
-- Prices follow how many players want the trait, not how strong it is.
local Styles = {}

Styles.DEFAULT = "equilibrado"

Styles.List = {
	{
		id = "equilibrado",
		name = "Equilibrado",
		price = 0,
		short = "EQ",
		color = { 128, 138, 150 },
		blurb = "Sin ventajas ni desventajas. Tu juego, tal cual.",
		pros = {},
		cons = {},
		mods = {},
	},
	{
		id = "firme",
		name = "Firme",
		price = 500,
		short = "FI",
		color = { 139, 94, 60 },
		blurb = "Te cuesta mucho que te muevan en los choques.",
		pros = { "Mucho más difícil de desplazar en los choques" },
		cons = { "Menos ágil al cambiar de dirección" },
		mods = { pushScale = 0.68, turnBoost = -0.33 },
	},
	{
		id = "defensor",
		name = "Defensor",
		price = 500,
		short = "DF",
		color = { 104, 92, 178 },
		blurb = "Sólido atrás: ganas choques, frenas bien y recuperas pelotas.",
		pros = { "Más firme en los choques, frena mejor y llega antes a balones sueltos" },
		cons = { "Arranque y patadas algo más flojos" },
		mods = { pushScale = 0.88, looseAccel = 0.08, brake = 0.004, accelScale = 0.94, kickScaleRest = 0.95,
			kickScaleRun = 0.95 },
	},
	{
		id = "recuperador",
		name = "Recuperador",
		price = 700,
		short = "RC",
		color = { 38, 166, 127 },
		blurb = "Primero a todas las pelotas sueltas.",
		pros = { "Arranca más rápido hacia un balón suelto" },
		cons = { "Patadas algo más flojas" },
		mods = { looseAccel = 0.18, kickScaleRest = 0.95, kickScaleRun = 0.95 },
	},
	{
		id = "distribuidor",
		name = "Distribuidor",
		price = 900,
		short = "DI",
		color = { 52, 122, 224 },
		blurb = "Pases limpios y constantes con toques suaves.",
		pros = { "Pases más precisos, sobre todo con toques suaves" },
		cons = { "Arranque algo más lento" },
		mods = { kickAim = 0.42, accelScale = 0.88 },
	},
	{
		id = "conductor",
		name = "Conductor",
		price = 1100,
		short = "CO",
		color = { 244, 176, 32 },
		blurb = "Giros y frenadas más finos para regatear.",
		pros = { "Mejores giros, frenadas y cambios de dirección" },
		cons = { "Velocidad máxima algo menor" },
		mods = { turnBoost = 0.06, brake = 0.002, maxSpeed = 2.36 },
	},	{
		id = "rematador",
		name = "Rematador",
		price = 1200,
		short = "RE",
		color = { 218, 58, 50 },
		blurb = "Pega fuerte cuando viene lanzado.",
		pros = { "Más potencia en los tiros fuertes (a la carrera)" },
		cons = { "Patadas suaves menos efectivas" },
		mods = { kickScaleRest = 0.82, kickScaleRun = 1.13 },
	},

}

Styles.Order = {}
local byId = {}
for index, style in ipairs(Styles.List) do
	byId[style.id] = style
	Styles.Order[index] = style.id
end

function Styles.get(id)
	return byId[id]
end

function Styles.isValid(id)
	return type(id) == "string" and byId[id] ~= nil
end

-- Equilibrado is free and always owned.
function Styles.isOwned(id, owned)
	local style = byId[id]
	if not style then
		return false
	end
	return style.price == 0 or (type(owned) == "table" and owned[id] == true)
end

-- Same shape as ShopCatalog.canBuy: true, price | false, "unknown" | "owned" | "funds".
function Styles.canBuy(id, balance, owned)
	local style = byId[id]
	if not style then
		return false, "unknown"
	end
	if Styles.isOwned(id, owned) then
		return false, "owned"
	end
	if type(balance) ~= "number" or balance < style.price then
		return false, "funds"
	end
	return true, style.price
end

-- "firme,rematador" <-> { firme = true, rematador = true }. Unknown ids and the free default are dropped.
function Styles.parseOwned(text)
	local owned = {}
	if type(text) == "string" then
		for id in string.gmatch(text, "[^,]+") do
			local style = byId[id]
			if style and style.price > 0 then
				owned[id] = true
			end
		end
	end
	return owned
end

function Styles.serializeOwned(owned)
	local list = {}
	for _, id in ipairs(Styles.Order) do
		if owned and owned[id] and byId[id].price > 0 then
			table.insert(list, id)
		end
	end
	return table.concat(list, ",")
end

local NEUTRAL = {
	accelScale = 1,
	maxSpeed = nil,
	turnBoost = 0,
	brake = 0,
	kickScaleRest = 1,
	kickScaleRun = 1,
	kickAim = 0,
	looseAccel = 0,
	pushScale = 1,
}

-- Writes a style onto a PhysicsCore2D player disc (every modifier is reset first, so it can be re-applied).
function Styles.apply(disc, id)
	local style = byId[id] or byId[Styles.DEFAULT]
	for key, neutral in pairs(NEUTRAL) do
		disc[key] = neutral
	end
	disc.maxSpeed = nil
	for key, value in pairs(style.mods) do
		disc[key] = value
	end
	return style.id
end

return Styles
