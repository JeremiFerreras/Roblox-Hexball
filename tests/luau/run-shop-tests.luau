-- Headless checks for the shop catalogue and the cosmetic drawing (no Roblox Studio).
--   luau tests/luau/run-shop-tests.luau
local Catalog = require("../../src/ReplicatedStorage/HaxballLab/ShopCatalog")
local Art = require("../../src/ReplicatedStorage/HaxballLab/CosmeticArt")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

-- Catalogue ------------------------------------------------------------------------------------------------------
local strokes = 0
local items = Catalog.Cosmetics
check("the shop has the requested cosmetics",
	Catalog.isValid("crown") and Catalog.isValid("santa") and Catalog.isValid("wizard") and #items >= 20)
local seen, cheapest, atMinimum = {}, math.huge, 0
local sorted = true
for index, item in ipairs(items) do
	check(item.id .. " has a unique id, a name and an integer price",
		not seen[item.id] and type(item.name) == "string" and type(item.blurb) == "string"
			and #item.blurb > 0 and item.price % 1 == 0)
	seen[item.id] = true
	cheapest = math.min(cheapest, item.price)
	atMinimum += item.price == Catalog.MIN_PRICE and 1 or 0
	if index > 1 and items[index - 1].price > item.price then
		sorted = false
	end
	check(item.id .. " is drawable", Art.has(item.id))
end
check("the cheapest cosmetic costs exactly 400 and none costs less", cheapest == 400 and Catalog.MIN_PRICE == 400 and atMinimum >= 1)
check("shades and the moustache left the shop but are refunded", Catalog.get("shades") == nil and Catalog.get("mustache") == nil
	and Catalog.Retired.shades == 600 and Catalog.Retired.mustache == 900)
for _, id in ipairs({ "sprout", "beanie", "party", "cone", "bunny", "cat", "chef", "ball", "cowboy", "mohawk", "pirate", "viking", "propeller", "trophy" }) do
	check(id .. " is a shop item with art", Catalog.isValid(id) and Art.has(id))
end
check("the list runs from cheapest to most expensive", sorted)
check("the crown is the most expensive cosmetic", items[#items].id == "crown")
check("every drawing has a catalogue entry", (function()
	for id in pairs(Art.Parts) do
		if not Catalog.isValid(id) then
			return false
		end
	end
	return true
end)())

-- Robux passes ----------------------------------------------------------------------------------------------------
local passIds = {}
for _, item in ipairs(items) do
	local pass = Catalog.passFor(item.id)
	check(item.id .. " has a game pass with an integer id and a Robux price", pass ~= nil and pass.id % 1 == 0
		and pass.id > 0 and pass.robux % 1 == 0 and pass.robux > 0)
	check(item.id .. " pass id is unique", pass ~= nil and passIds[pass.id] == nil)
	passIds[pass.id] = item.id
	check(item.id .. " pass routes back to its cosmetic", Catalog.cosmeticForPass(pass.id) == item.id)
end
for id in pairs(Catalog.Passes) do
	check(id .. " pass belongs to a real cosmetic", Catalog.isValid(id))
end
check("the crown costs 149 Robux and is the dearest", Catalog.passFor("crown").robux == 149)
local previousRobux = 0
for _, item in ipairs(items) do
	local robux = Catalog.passFor(item.id).robux
	check(item.id .. " Robux price never drops along the catalogue order", robux >= previousRobux)
	previousRobux = robux
end
check("the crown costs 9,999 coins and the cheapest costs 400", Catalog.get("crown").price == 9999
	and Catalog.get("headband").price == 400)
check("unknown passes and ids route to nothing", Catalog.cosmeticForPass(1) == nil and Catalog.cosmeticForPass("x") == nil
	and Catalog.passFor("nope") == nil and Catalog.passFor(5) == nil)

-- Bot spawn lottery ----------------------------------------------------------------------------------------------
local function sequence(values)
	local index = 0
	return function()
		index += 1
		return values[index] or 0
	end
end
check("bot accessory chance is exactly a 70/30 empty-or-pick split",
	Catalog.BOT_COSMETIC_NONE_CHANCE == 0.70 and Catalog.BOT_COSMETIC_PICK_CHANCE == 0.30
		and Catalog.BOT_COSMETIC_NONE_CHANCE + Catalog.BOT_COSMETIC_PICK_CHANCE == 1)
check("a 0.69 roll gives the bot no cosmetic",
	Catalog.rollBotCosmetic(sequence({ 0.69 }), {}) == nil)
local pickedHeadband = Catalog.rollBotCosmetic(sequence({ 0.70, 0 }), {})
check("a 0.70 roll enters the accessory wheel and can select its first item",
	pickedHeadband == "headband")
check("catalogue price does not alter the base accessory odds",
	Catalog.botCosmeticWeight("headband", {}) == Catalog.botCosmeticWeight("crown", {}))
local crownBase = Catalog.botCosmeticWeight("crown", {})
local crownRepeated = Catalog.botCosmeticWeight("crown", { crown = 1 })
local headbandUntouched = Catalog.botCosmeticWeight("headband", { crown = 1 })
check("an accessory already worn by a bot becomes less likely but never impossible",
	crownRepeated < crownBase and crownRepeated > 0)
check("an accessory not yet used keeps its full selection weight",
	crownBase == headbandUntouched)
check("multiple copies continue to reduce weight without removing the item",
	Catalog.botCosmeticWeight("crown", { crown = 4 }) > 0
		and Catalog.botCosmeticWeight("crown", { crown = 4 }) < crownRepeated)

-- Purchase rules ------------------------------------------------------------------------------------------------
local ok, price = Catalog.canBuy("santa", 5000, {})
check("an affordable item can be bought at its price", ok == true and price == Catalog.get("santa").price)
check("exact balance is enough", select(1, Catalog.canBuy("headband", 400, {})) == true)
local denied, reason = Catalog.canBuy("headband", 399, {})
check("one coin short is refused", denied == false and reason == "funds")
denied, reason = Catalog.canBuy("crown", 99999, { crown = true })
check("owned items cannot be bought twice (no double charge)", denied == false and reason == "owned")
denied, reason = Catalog.canBuy("not_real", 99999, {})
check("unknown ids are rejected", denied == false and reason == "unknown")
denied, reason = Catalog.canBuy({}, 99999, {})
check("non-string ids are rejected", denied == false and reason == "unknown")
check("a missing balance counts as zero", select(1, Catalog.canBuy("headband", nil, {})) == false)

-- Owned list on the wire ------------------------------------------------------------------------------------------
local text = Catalog.serializeOwned({ crown = true, santa = true, fake = true })
check("owned ids serialise in catalogue order without unknown ids", text == "santa,crown")
local parsed = Catalog.parseOwned("crown,santa,hax,,")
check("owned ids parse back and drop unknown ones", parsed.crown and parsed.santa and not parsed.hax)
check("garbage input parses to an empty set", next(Catalog.parseOwned(nil)) == nil and next(Catalog.parseOwned(12)) == nil)

-- Money text ----------------------------------------------------------------------------------------------------
check("money is grouped by thousands", Catalog.formatMoney(1250) == "1,250" and Catalog.formatMoney(500) == "500"
	and Catalog.formatMoney(1234567) == "1,234,567" and Catalog.formatMoney(-5) == "0")

-- Cosmetic drawing ----------------------------------------------------------------------------------------------
check("every cosmetic part stays in a sane box", Art.validate())
local function fakeNode(className)
	local node = { ClassName = className, Children = {} }
	setmetatable(node, {
		__newindex = function(target, key, value)
			rawset(target, key, value)
			if key == "Parent" and type(value) == "table" and value.Children then
				table.insert(value.Children, target)
			end
		end,
	})
	node.Destroy = function(self)
		self.Destroyed = true
	end
	return node
end
local ui = {
	new = fakeNode,
	color = function(r, g, b)
		return { R = r, G = g, B = b }
	end,
	scale = function(x, y)
		return { ScaleX = x, ScaleY = y }
	end,
	vector = function(x, y)
		return { X = x, Y = y }
	end,
	udim = function(scale, offset)
		return { Scale = scale, Offset = offset }
	end,
	circleCorner = { Scale = 1, Offset = 0 },
	strokeBorder = "Border",
}
local function live(holder)
	local n = 0
	for _, child in ipairs(holder.Children) do
		if child.Name == "CosmeticPart" and not child.Destroyed and child.Visible ~= false then
			n += 1
		end
	end
	return n
end
local disc = fakeNode("Frame")
local holder = Art.newHolder(ui, disc, 23)
check("the holder covers the disc and sits above it", holder.Size.ScaleX == 1 and holder.Size.ScaleY == 1 and holder.ZIndex == 23)
for _, item in ipairs(items) do
	Art.apply(ui, holder, item.id, 24)
	check(item.id .. " draws every part", live(holder) == Art.frameCount(item.id))
end
Art.apply(ui, holder, "crown", 24)
local crownTop = math.huge
for _, part in ipairs(holder.Children) do
	crownTop = math.min(crownTop, part.Position.ScaleY)
end
check("a crown is drawn above the top of the disc", crownTop < 0)
check("parts are layered in order", holder.Children[1].ZIndex < holder.Children[#holder.Children].ZIndex)
-- One shape, not a pile of pieces: contour first, then fills, then details; no per-part strokes.
for _, item in ipairs(items) do
	local layers = Art.layers(item.id)
	local order, last = { outline = 1, fill = 2, detail = 3 }, 0
	local ordered, solids, outlines, strokes = true, 0, 0, 0
	for _, entry in ipairs(layers) do
		ordered = ordered and order[entry.layer] >= last
		last = order[entry.layer]
		if entry.layer == "fill" then solids += 1 end
		if entry.layer == "outline" then outlines += 1 end
	end
	check(item.id .. " has one contour layer per solid part, drawn under every fill", ordered and solids == outlines and solids > 0)
end
Art.apply(ui, holder, "crown", 24)
for _, child in ipairs(holder.Children) do
	for _, inner in ipairs(child.Children or {}) do
		if inner.ClassName == "UIStroke" then strokes += 1 end
	end
end
check("no cosmetic part draws its own stroke (no seams between pieces)", strokes == 0)
local allocatedAfterWarmup = #holder.Children
Art.apply(ui, holder, "headband", 24)
Art.apply(ui, holder, "crown", 24)
check("cosmetic swaps reuse the warmed GUI part pool", #holder.Children == allocatedAfterWarmup)
check("every cosmetic validates", Art.validate() == true)
check("applying nil removes the cosmetic", Art.apply(ui, holder, nil) == false and live(holder) == 0)
check("applying an unknown id removes it too", Art.apply(ui, holder, "bogus") == false and live(holder) == 0)

print(string.format("SHOP_TESTS_OK passed=%d", passed))
