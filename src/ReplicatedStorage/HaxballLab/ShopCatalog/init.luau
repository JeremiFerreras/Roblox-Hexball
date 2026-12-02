-- Shop catalogue and purchase rules shared by the server (authority) and the client (display).
-- Pure data and pure functions: no Roblox services, so the plain-Luau tests can run it.
--
-- Cosmetics are bought once with in-game money (no refunds) and worn on top of the player's disc.
-- The cheapest item costs exactly MIN_PRICE; the more elaborate ones cost more.
local Catalog = {}

Catalog.MIN_PRICE = 500

-- Sorted from cheapest to most expensive; the shop list keeps this order.
Catalog.Cosmetics = {
	{ id = "headband", name = "Diadema deportiva", price = 500, blurb = "Para sudar con estilo" },
	{ id = "shades", name = "Gafas de sol", price = 600, blurb = "Frías hasta el último minuto" },
	{ id = "cap", name = "Gorra azul", price = 750, blurb = "Clásica de barrio" },
	{ id = "mustache", name = "Bigote clásico", price = 900, blurb = "Respeto en la cancha" },
	{ id = "santa", name = "Gorrito de Navidad", price = 1100, blurb = "Goles con espíritu festivo" },
	{ id = "halo", name = "Aureola", price = 1400, blurb = "Jugador angelical" },
	{ id = "devil", name = "Cuernitos", price = 1700, blurb = "Pura travesura" },
	{ id = "wizard", name = "Sombrero de mago", price = 2200, blurb = "Magia en cada pase" },
	{ id = "tophat", name = "Sombrero de copa", price = 2800, blurb = "Elegancia de campeón" },
	{ id = "crown", name = "Corona del rey", price = 4000, blurb = "Solo para el rey del campo" },
}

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
