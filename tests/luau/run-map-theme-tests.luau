-- Headless tests for the pitch looks: per-match draw, normal's 10% weight bonus,
-- palette / stripe application, team readability, and keeping the shared menu palette classic.
--   luau tests/luau/run-map-theme-tests.luau
local Scene = require("../../src/ReplicatedStorage/HaxballLab/GuiStadiumScene")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local Classic = require("../../src/ReplicatedStorage/HaxballLab/ClassicReference230")

local passed = 0
local function check(name, condition, detail)
	if not condition then
		error("FAIL " .. name .. (detail and (" | " .. tostring(detail)) or ""), 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function rgbDistance(a, b)
	return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

-- The normal map is weighted 1.1; every other enabled map has weight 1.
local probabilities = Scene.mapProbabilities()
local total, other, count = 0, nil, 0
for id, probability in pairs(probabilities) do
	total += probability
	count += 1
	if id ~= "normal" then
		if other == nil then
			other = probability
		end
		check("draw: every other active map has equal probability (" .. id .. ")",
			math.abs(probability - other) < 1e-9)
	end
end
check("draw: active map probabilities add up to 1", math.abs(total - 1) < 1e-9, total)
check("draw: normal is 10% more likely than each other map",
	math.abs(probabilities.normal / other - 1.1) < 1e-9, probabilities.normal / other)
check("draw: exactly five maps are active", count == 5, count)
check("draw: the four selected maps are in the pool",
	probabilities.playa and probabilities.desierto and probabilities.barrio and probabilities.otono)
check("draw: snow and volcano exist but are disabled",
	probabilities.nieve == nil and probabilities.volcan == nil
		and Scene.MapThemes.nieve ~= nil and Scene.MapThemes.volcan ~= nil)
check("draw: neon and moon are not in the catalogue",
	Scene.MapThemes.neon == nil and Scene.MapThemes.luna == nil)

check("draw: roll 0 selects normal", Scene.pickMap(0) == "normal")
check("draw: final roll selects the last active map", Scene.pickMap(0.99999999) == "otono")
local normalShare = probabilities.normal
check("draw: immediately below normal's share is normal", Scene.pickMap(normalShare - 1e-6) == "normal")
check("draw: immediately above normal's share is beach", Scene.pickMap(normalShare + 1e-6) == "playa")

-- A deterministic, evenly distributed series of rolls must reproduce the configured weights.
local counts = {}
local samples = 100000
for index = 0, samples - 1 do
	local id = Scene.pickMap((index + 0.5) / samples)
	counts[id] = (counts[id] or 0) + 1
end
for id, probability in pairs(probabilities) do
	check("draw: sampled frequency matches " .. id,
		math.abs((counts[id] or 0) / samples - probability) < 0.001,
		string.format("%s %.4f vs %.4f", id, (counts[id] or 0) / samples, probability))
end

-- Applying a map affects only the scene's visual description.
local scene = Scene.build(Profile, Classic)
local classicGrass = { scene.palette.grass[1], scene.palette.grass[2], scene.palette.grass[3] }
local classicStripes = #scene.stripes
check("scene: classic pitch starts with mowing stripes", classicStripes > 0)

Scene.applyMapTheme(scene, "playa")
check("scene: beach changes the ground colour", rgbDistance(scene.palette.grass, classicGrass) > 20)
check("scene: match scene receives its own palette copy", scene.palette ~= Scene.Palette)
check("scene: shared menu palette stays classic",
	rgbDistance(Scene.Palette.grass, classicGrass) < 1e-9)
check("scene: selected map is stored", scene.map and scene.map.id == "playa")
check("scene: applying a map increments stripe version", (scene.stripeVersion or 0) >= 1)
check("scene: beach has static decorations", #scene.map.decor > 0)

Scene.applyMapTheme(scene, "barrio")
check("scene: neighbourhood court has thin vertical joints", scene.stripes[1].thickness < 4
	and math.abs(scene.stripes[1].a.x - scene.stripes[1].b.x) < 1e-3)

Scene.applyMapTheme(scene, "no-such-map")
check("scene: an unknown id falls back to classic", scene.map.id == "normal"
	and rgbDistance(scene.palette.grass, classicGrass) < 1e-9)
check("scene: classic map restores the original stripe count", #scene.stripes == classicStripes)

-- Team preferences and map-specific contrast corrections work together whichever is changed first.
Scene.applyMapTheme(scene, "desierto")
Scene.applyTeamTheme(scene, "redBlue")
check("teams: desert makes red a darker crimson", scene.palette.red[1] == 196 and scene.palette.red[2] == 40)
Scene.applyTeamTheme(scene, "blackWhite")
check("teams: black/white resets the desert-only red correction",
	scene.palette.red[1] == 35 and scene.palette.blue[1] == 232)
Scene.applyMapTheme(scene, "playa")
check("teams: beach adjusts white so it remains visible",
	scene.palette.blue[1] == 250 and scene.palette.blue[3] == 246)
Scene.applyMapTheme(scene, "normal")
Scene.applyTeamTheme(scene, "redBlue")
check("teams: classic map restores classic red", scene.palette.red[1] == 217)
check("teams: shared palette follows the selected team theme", Scene.Palette.red[1] == 217)

-- Keep both team themes, ball and field markings distinguishable from ground and stripes.
local MIN_DISTANCE = 60
for _, id in ipairs(Scene.MapOrder) do
	for _, teamTheme in ipairs({ "redBlue", "blackWhite" }) do
		local s = Scene.build(Profile, Classic)
		Scene.applyTeamTheme(s, teamTheme)
		Scene.applyMapTheme(s, id)
		local p = s.palette
		for _, ground in ipairs({ p.grass, p.stripeA, p.stripeB }) do
			check(string.format("readability: %s/%s red vs ground", id, teamTheme),
				rgbDistance(p.red, ground) >= MIN_DISTANCE, rgbDistance(p.red, ground))
			check(string.format("readability: %s/%s blue vs ground", id, teamTheme),
				rgbDistance(p.blue, ground) >= MIN_DISTANCE, rgbDistance(p.blue, ground))
		end
		check(string.format("readability: %s/%s ball vs ground", id, teamTheme),
			rgbDistance(p.ball, p.grass) >= MIN_DISTANCE, rgbDistance(p.ball, p.grass))
		check(string.format("readability: %s/%s lines vs ground", id, teamTheme),
			rgbDistance(p.line, p.grass) >= MIN_DISTANCE, rgbDistance(p.line, p.grass))
	end
end

-- Every map is well formed, including the two disabled experimental ones.
for _, id in ipairs(Scene.MapOrder) do
	local theme = Scene.MapThemes[id]
	check("catalogue: " .. id .. " exists and has a name", theme ~= nil and type(theme.name) == "string")
	for _, spec in ipairs(theme.decor or {}) do
		local valid = spec.kind == "line" or spec.kind == "circle" or spec.kind == "rect"
		check("catalogue: " .. id .. " decor kind is supported", valid, spec.kind)
	end
	if theme.ambient then
		check("catalogue: " .. id .. " particles are fully described",
			theme.ambient.count > 0 and #theme.ambient.colors > 0 and theme.ambient.size
			and theme.ambient.speedX and theme.ambient.speedY)
	end
end

print(string.format("PASS %d map theme checks", passed))
