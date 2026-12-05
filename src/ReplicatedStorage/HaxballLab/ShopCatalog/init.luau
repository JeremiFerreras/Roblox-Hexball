-- Shop catalogue and purchase rules shared by the server (authority) and the client (display).
-- Pure data and pure functions: no Roblox services, so the plain-Luau tests can run it.
--
-- Cosmetics are bought once with in-game money (no refunds) and worn on top of the player's disc.
-- The cheapest item costs exactly MIN_PRICE; the more elaborate ones cost more.
local Catalog = {}

Catalog.MIN_PRICE = 400

-- Sorted from cheapest to most expensive; the shop list keeps this order.
Catalog.Cosmetics = {
	{ id = "headband", name = "Diadema deportiva", price = 400, blurb = "Para sudar con estilo" },
	{ id = "sprout", name = "Brote", price = 450, blurb = "Crece con cada partido" },
	{ id = "beanie", name = "Gorro de lana", price = 550, blurb = "Calentito para el invierno" },
	{ id = "cap", name = "Gorra azul", price = 650, blurb = "Clásica de barrio" },
	{ id = "party", name = "Gorro de fiesta", price = 800, blurb = "Cada gol es un cumpleaños" },
	{ id = "cone", name = "Cono de tráfico", price = 950, blurb = "Cuidado, jugador en obras" },
	{ id = "santa", name = "Gorrito de Navidad", price = 1100, blurb = "Goles con espíritu festivo" },
	{ id = "bunny", name = "Orejas de conejo", price = 1300, blurb = "Salta más que nadie" },
	{ id = "cat", name = "Orejas de gato", price = 1300, blurb = "Reflejos felinos" },
	{ id = "halo", name = "Aureola", price = 1600, blurb = "Jugador angelical" },
	{ id = "chef", name = "Gorro de chef", price = 1800, blurb = "Cocina cada jugada" },
	{ id = "ball", name = "Balón en la cabeza", price = 2000, blurb = "Siempre pensando en fútbol" },
	{ id = "devil", name = "Cuernitos", price = 2300, blurb = "Pura travesura" },
	{ id = "cowboy", name = "Sombrero vaquero", price = 2700, blurb = "El más rápido del oeste" },
	{ id = "mohawk", name = "Cresta punk", price = 3100, blurb = "Rebelde con causa" },
	{ id = "wizard", name = "Sombrero de mago", price = 3600, blurb = "Magia en cada pase" },
	{ id = "pirate", name = "Sombrero pirata", price = 4100, blurb = "A por el tesoro" },
	{ id = "viking", name = "Casco vikingo", price = 4700, blurb = "Llegó el temporal" },
	{ id = "tophat", name = "Sombrero de copa", price = 5400, blurb = "Elegancia de campeón" },
	{ id = "propeller", name = "Gorra con hélice", price = 6300, blurb = "Despega en cada jugada" },
	{ id = "trophy", name = "Copa dorada", price = 7800, blurb = "Ya la ganaste, ahora llévala" },
	{ id = "crown", name = "Corona del rey", price = 9999, blurb = "Solo para el rey del campo" },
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
