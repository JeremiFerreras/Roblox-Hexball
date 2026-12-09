-- Shop catalogue and purchase rules shared by the server (authority) and the client (display).
-- Pure data and pure functions: no Roblox services, so the plain-Luau tests can run it.
--
-- Cosmetics are bought once with in-game money (no refunds) and worn on top of the player's disc.
-- The cheapest item costs exactly MIN_PRICE; the more elaborate ones cost more.
local Catalog = {}

Catalog.MIN_PRICE = 400

-- Sorted from cheapest to most expensive; the shop list keeps this order.
Catalog.Cosmetics = {
	{ id = "headband", name = "Diadema deportiva", price = 400, blurb = "Sencilla y fácil de combinar." },
	{ id = "sprout", name = "Brote", price = 450, blurb = "Un poco de verde nunca sobra." },
	{ id = "beanie", name = "Gorro de lana", price = 550, blurb = "Para los días fríos." },
	{ id = "cap", name = "Gorra azul", price = 650, blurb = "La de siempre, en azul." },
	{ id = "party", name = "Gorro de fiesta", price = 800, blurb = "No hace falta que sea tu cumpleaños." },
	{ id = "cone", name = "Cono de tráfico", price = 950, blurb = "Alguien perdió un cono." },
	{ id = "santa", name = "Gorro navideño", price = 1100, blurb = "Ya huele a Navidad." },
	{ id = "bunny", name = "Orejas de conejo", price = 1300, blurb = "Difíciles de pasar por alto." },
	{ id = "cat", name = "Orejas de gato", price = 1300, blurb = "Un toque felino." },
	{ id = "halo", name = "Aureola", price = 1600, blurb = "Hoy toca portarse bien." },
	{ id = "chef", name = "Gorro de chef", price = 1800, blurb = "El chef del equipo." },
	{ id = "ball", name = "Balón en la cabeza", price = 2000, blurb = "Por si un balón no es suficiente." },
	{ id = "devil", name = "Cuernos", price = 2300, blurb = "Un poco de caos nunca viene mal." },
	{ id = "cowboy", name = "Sombrero vaquero", price = 2700, blurb = "No necesitas caballo." },
	{ id = "mohawk", name = "Cresta punk", price = 3100, blurb = "No es un corte discreto." },
	{ id = "wizard", name = "Sombrero de mago", price = 3600, blurb = "Trucos no incluidos." },
	{ id = "pirate", name = "Sombrero pirata", price = 4100, blurb = "El tesoro es asunto tuyo." },
	{ id = "viking", name = "Casco vikingo", price = 4700, blurb = "Estilo vikingo para la cancha." },
	{ id = "tophat", name = "Sombrero de copa", price = 5400, blurb = "Formal, incluso en la cancha." },
	{ id = "propeller", name = "Gorra con hélice", price = 6300, blurb = "No vuela. Todavía." },
	{ id = "trophy", name = "Copa dorada", price = 7800, blurb = "Para llevar la copa a todas partes." },
	{ id = "crown", name = "Corona del rey", price = 9999, blurb = "Para entrar como si ya hubieras ganado." },
}

-- Cosmetics removed from the shop and what they cost. Whoever owned one gets its price back once.
Catalog.Retired = {
	shades = 600,
	mustache = 900,
}

-- Game passes that sell the same cosmetics for Robux: cosmetic id -> { id = game pass id, robux = price shown in
-- the creator panel }. The panel is the authority on the real price; this table only labels and routes. A pass
-- grants exactly the cosmetic it is named after and nothing else (no coins, no gameplay).
Catalog.Passes = {
	headband = { id = 2109384600, robux = 25 },
	sprout = { id = 2111201584, robux = 25 },
	beanie = { id = 2108545485, robux = 29 },
	cap = { id = 2107801580, robux = 29 },
	party = { id = 2110979504, robux = 35 },
	cone = { id = 2108875389, robux = 35 },
	santa = { id = 2109522512, robux = 39 },
	bunny = { id = 2110717544, robux = 45 },
	cat = { id = 2109678510, robux = 45 },
	halo = { id = 2109822410, robux = 55 },
	chef = { id = 2109840399, robux = 59 },
	ball = { id = 2111137499, robux = 65 },
	devil = { id = 2107765644, robux = 69 },
	cowboy = { id = 2107855531, robux = 75 },
	mohawk = { id = 2110603597, robux = 85 },
	wizard = { id = 2108383513, robux = 89 },
	pirate = { id = 2111113559, robux = 99 },
	viking = { id = 2109468451, robux = 105 },
	tophat = { id = 2111089507, robux = 115 },
	propeller = { id = 2107286070, robux = 125 },
	trophy = { id = 2111257515, robux = 139 },
	crown = { id = 2109558472, robux = 149 },
}

-- Game pass id (a number) -> the cosmetic it sells, or nil.
local cosmeticByPass = {}
for cosmeticId, pass in pairs(Catalog.Passes) do
	cosmeticByPass[pass.id] = cosmeticId
end

function Catalog.cosmeticForPass(passId)
	return type(passId) == "number" and cosmeticByPass[passId] or nil
end

-- { id, robux } of the pass for a cosmetic, or nil.
function Catalog.passFor(cosmeticId)
	return type(cosmeticId) == "string" and Catalog.Passes[cosmeticId] or nil
end

local byId = {}
for index, item in ipairs(Catalog.Cosmetics) do
	item.order = index
	byId[item.id] = item
end

function Catalog.get(id)
	if type(id) ~= "string" then
		return nil
	end
	return byId[id]
end

function Catalog.isValid(id)
	return Catalog.get(id) ~= nil
end

-- Server-side bot spawn lottery. Every catalogue item starts with the same weight,
-- so coin price never affects how often it is selected. Existing copies reduce a
-- cosmetic's weight softly; even repeated items keep a non-zero chance.
Catalog.BOT_COSMETIC_NONE_CHANCE = 0.70
Catalog.BOT_COSMETIC_PICK_CHANCE = 0.30
Catalog.BOT_COSMETIC_REPEAT_FACTOR = 0.68
Catalog.BOT_COSMETIC_MIN_WEIGHT = 0.22

function Catalog.botCosmeticWeight(id, existingCounts)
	if not Catalog.isValid(id) then
		return 0
	end
	local count = existingCounts and math.max(0, math.floor(tonumber(existingCounts[id]) or 0)) or 0
	return math.max(Catalog.BOT_COSMETIC_MIN_WEIGHT,
		Catalog.BOT_COSMETIC_REPEAT_FACTOR ^ math.min(count, 12))
end

-- random must be an injected function returning a number in [0, 1).
-- Returns nil for the 70% empty result, otherwise one cosmetic id.
function Catalog.rollBotCosmetic(random, existingCounts)
	if type(random) ~= "function" then
		return nil
	end
	local chance = math.clamp(tonumber(random()) or 0, 0, 0.999999999)
	if chance < Catalog.BOT_COSMETIC_NONE_CHANCE then
		return nil
	end

	local totalWeight = 0
	for _, item in ipairs(Catalog.Cosmetics) do
		totalWeight += Catalog.botCosmeticWeight(item.id, existingCounts)
	end
	if totalWeight <= 0 then
		return nil
	end

	local target = math.clamp(tonumber(random()) or 0, 0, 0.999999999) * totalWeight
	local cumulative = 0
	for _, item in ipairs(Catalog.Cosmetics) do
		cumulative += Catalog.botCosmeticWeight(item.id, existingCounts)
		if target < cumulative then
			return item.id
		end
	end
	return Catalog.Cosmetics[#Catalog.Cosmetics].id
end

-- Owned items travel as one comma-separated string attribute ("crown,santa").
function Catalog.parseOwned(text)
	local owned = {}
	if type(text) == "string" then
		for id in string.gmatch(text, "[^,]+") do
			if byId[id] then
				owned[id] = true
			end
		end
	end
	return owned
end

function Catalog.serializeOwned(owned)
	local ids = {}
	for _, item in ipairs(Catalog.Cosmetics) do
		if owned and owned[item.id] then
			table.insert(ids, item.id)
		end
	end
	return table.concat(ids, ",")
end

-- Decides a purchase. Returns true, price on success or false, reason otherwise.
-- reason: "unknown" | "owned" | "funds"
function Catalog.canBuy(id, balance, owned)
	local item = Catalog.get(id)
	if not item then
		return false, "unknown"
	end
	if owned and owned[id] then
		return false, "owned"
	end
	if (tonumber(balance) or 0) < item.price then
		return false, "funds"
	end
	return true, item.price
end

-- "1,250" style grouping used by every money label.
function Catalog.formatMoney(amount)
	local digits = tostring(math.max(0, math.floor(tonumber(amount) or 0)))
	local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if grouped:sub(1, 1) == "," then
		grouped = grouped:sub(2)
	end
	return grouped
end

return Catalog
