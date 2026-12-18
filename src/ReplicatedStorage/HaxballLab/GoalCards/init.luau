-- Cartas de efectos de gol: catálogo, precio y sorteo. Lógica pura; el sorteo solo se usa en el servidor.
local GoalCards = {}

GoalCards.Price = 750
GoalCards.MatchesPerCard = 4

GoalCards.Rarities = {
	common = { name = "Común", weight = 60, color = { 150, 190, 215 } },
	rare = { name = "Raro", weight = 30, color = { 150, 110, 240 } },
	epic = { name = "Épico", weight = 10, color = { 255, 196, 70 } },
	mythic = { name = "Mítico", weight = 3, color = { 255, 92, 104 } },
}
local ORDER = { "common", "rare", "epic", "mythic" }

-- Cada id es un efecto registrado en GoalEffects. "classic" lo tiene todo el mundo y no sale en cartas.
GoalCards.Effects = {
	{ id = "cartoon", name = "Caricatura", rarity = "common" },
	{ id = "ghost", name = "Fantasma", rarity = "common" },
	{ id = "shatter", name = "Cristal roto", rarity = "common" },
	{ id = "confetti", name = "Confeti", rarity = "common" },
	{ id = "neon", name = "Neón", rarity = "common" },
	{ id = "fireworks", name = "Fuegos artificiales", rarity = "rare" },
	{ id = "bomb", name = "Bomba", rarity = "rare" },
	{ id = "lightning", name = "Rayo", rarity = "rare" },
	{ id = "frost", name = "Escarcha", rarity = "rare" },
	{ id = "comet", name = "Cometa", rarity = "rare" },
	{ id = "ufo", name = "Ovni", rarity = "epic" },
	{ id = "blackhole", name = "Agujero negro", rarity = "epic" },
	{ id = "inferno", name = "Infierno", rarity = "epic" },
	{ id = "jackpot", name = "Jackpot", rarity = "epic" },
	{ id = "stellar", name = "Colapso estelar", rarity = "mythic" },
	{ id = "ink", name = "Explosión de tinta", rarity = "mythic" },
}

function GoalCards.get(id)
	for _, effect in ipairs(GoalCards.Effects) do
		if effect.id == id then
			return effect
		end
	end
	return nil
end

-- Probabilidad (0-1) de cada efecto que falta. Sin repetidos: el peso de una rareza agotada se reparte.
function GoalCards.odds(owned)
	local pools, total = {}, 0
	for _, effect in ipairs(GoalCards.Effects) do
		if not owned[effect.id] then
			if not pools[effect.rarity] then
				pools[effect.rarity] = {}
				total += GoalCards.Rarities[effect.rarity].weight
			end
			table.insert(pools[effect.rarity], effect.id)
		end
	end
	local odds = {}
	for rarity, ids in pairs(pools) do
		for _, id in ipairs(ids) do
			odds[id] = GoalCards.Rarities[rarity].weight / total / #ids
		end
	end
	return odds, pools, total
end

-- `random()` devuelve [0, 1). Devuelve nil si la colección está completa.
function GoalCards.roll(owned, random)
	local _, pools, total = GoalCards.odds(owned)
	if total == 0 then
		return nil
	end
	local ticket = random() * total
	for _, rarity in ipairs(ORDER) do
		local ids = pools[rarity]
		if ids then
			local weight = GoalCards.Rarities[rarity].weight
			if ticket < weight then
				return ids[math.min(#ids, math.floor(ticket / weight * #ids) + 1)]
			end
			ticket -= weight
		end
	end
	return nil
end

function GoalCards.serialize(owned)
	local ids = {}
	for _, effect in ipairs(GoalCards.Effects) do
		if owned[effect.id] then
			table.insert(ids, effect.id)
		end
	end
	return table.concat(ids, ",")
end

function GoalCards.parse(text)
	local owned = {}
	for id in string.gmatch(type(text) == "string" and text or "", "[^,]+") do
		if GoalCards.get(id) then
			owned[id] = true
		end
	end
	return owned
end

return GoalCards
