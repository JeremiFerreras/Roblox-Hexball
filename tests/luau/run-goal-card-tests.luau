-- Cartas de gol: probabilidades y sorteo.
local Cards = require("../../src/ReplicatedStorage/HaxballLab/GoalCards")
local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
end
local owned, total = {}, 0
for _, chance in pairs(Cards.odds(owned)) do
	total += chance
end
check("odds add up to 1", math.abs(total - 1) < 1e-9)
for _ = 1, #Cards.Effects do
	local id = Cards.roll(owned, function()
		return 0.999999
	end)
	check("never repeats", id ~= nil and not owned[id])
	owned[id] = true
end
local GoalEffects = require("../../src/ReplicatedStorage/HaxballLab/GoalEffects")
for _, effect in ipairs(Cards.Effects) do
	check("effect registered: " .. effect.id, GoalEffects.get(effect.id) ~= nil)
	check("rarity exists: " .. effect.id, Cards.Rarities[effect.rarity] ~= nil)
end
check("mythic effects are in the catalogue", Cards.get("stellar").rarity == "mythic" and Cards.get("ink").rarity == "mythic")
local mythicOdds = 0
for id, chance in pairs(Cards.odds({})) do
	if Cards.get(id).rarity == "mythic" then
		mythicOdds += chance
	end
end
check("mythic is the rarest tier", math.abs(mythicOdds - 3 / 103) < 1e-9)
check("top of the roll reaches mythic", Cards.get(Cards.roll({}, function() return 0.999999 end)).rarity == "mythic")
check("complete collection gives nothing", Cards.roll(owned, function() return 0 end) == nil)
check("serialize round trip", Cards.serialize(Cards.parse(Cards.serialize(owned))) == Cards.serialize(owned))
print(string.format("PASS %d goal card checks", passed))
