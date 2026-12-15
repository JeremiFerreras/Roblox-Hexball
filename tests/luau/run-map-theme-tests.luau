-- Headless tests for the pitch looks: the per-match draw, the 10% bonus of "normal", that the pitch itself
-- stays the classic green (only snow may frost it), that scenery stays outside the pitch and the goals,
-- and that the discs, the ball and the lines stay readable.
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

-- ---------------------------------------------------------------------------------------------
-- The draw: normal is 10% more likely than each other enabled map, nobody else has an advantage.
-- ---------------------------------------------------------------------------------------------
local probabilities = Scene.mapProbabilities()
local total, others = 0, nil
for id, probability in pairs(probabilities) do
	total += probability
	if id ~= "normal" then
		if others == nil then
			others = probability
		end
		check("draw: every other enabled map has the same probability (" .. id .. ")",
			math.abs(probability - others) < 1e-9)
	end
end
check("draw: the probabilities add up to 1", math.abs(total - 1) < 1e-9, total)
check("draw: normal is exactly 10% more likely than each other map",
	math.abs(probabilities.normal / others - 1.1) < 1e-9, probabilities.normal / others)
check("draw: the four chosen maps are in the pool",
	probabilities.playa and probabilities.desierto and probabilities.barrio and probabilities.otono)
check("draw: the complex maps are defined but switched off",
	probabilities.nieve == nil and probabilities.volcan == nil
		and Scene.MapThemes.nieve ~= nil and Scene.MapThemes.volcan ~= nil)
check("draw: roll 0 gives the first map (normal)", Scene.pickMap(0) == "normal")
check("draw: the last roll gives the last enabled map", Scene.pickMap(0.99999999) == "otono")
check("draw: just below normal's share is still normal", Scene.pickMap(probabilities.normal - 1e-6) == "normal")
check("draw: just above normal's share is the next map", Scene.pickMap(probabilities.normal + 1e-6) == "playa")

local counts = {}
local samples = 100000
for index = 0, samples - 1 do
	local id = Scene.pickMap((index + 0.5) / samples)
	counts[id] = (counts[id] or 0) + 1
end
for id, probability in pairs(probabilities) do
	check("draw: frequency of " .. id .. " matches its probability",
		math.abs((counts[id] or 0) / samples - probability) < 0.001)
end

-- ---------------------------------------------------------------------------------------------
-- Applying a map: the pitch stays classic, the outer ring changes.
-- ---------------------------------------------------------------------------------------------
local scene = Scene.build(Profile, Classic)
local base = Scene.DefaultPalette
local classicStripes = #scene.stripes

Scene.applyMapTheme(scene, "playa")
check("scene: the scene got its own palette copy", scene.palette ~= Scene.Palette)
check("scene: the shared palette (menus, previews) keeps the classic look",
	rgbDistance(Scene.Palette.outerGrass, base.outerGrass) < 1e-9
		and rgbDistance(Scene.Palette.grass, base.grass) < 1e-9)
check("scene: a map recolours the outer ring", rgbDistance(scene.palette.outerGrass, base.outerGrass) > 30)
check("scene: ...but the pitch stays the classic green",
	rgbDistance(scene.palette.grass, base.grass) == 0 and rgbDistance(scene.palette.stripeA, base.stripeA) == 0
		and rgbDistance(scene.palette.stripeB, base.stripeB) == 0 and rgbDistance(scene.palette.line, base.line) == 0)
check("scene: the stripe pattern is the classic one", #scene.stripes == classicStripes)
check("scene: the map is recorded", scene.map and scene.map.id == "playa")
check("scene: applying a map bumps the stripe version", (scene.stripeVersion or 0) >= 1)

Scene.applyMapTheme(scene, "no-such-map")
check("scene: an unknown id falls back to normal", scene.map.id == "normal"
	and rgbDistance(scene.palette.outerGrass, base.outerGrass) < 1e-9)

-- The rule lives in the code, not only in the data: a normal map that asks for another grass is ignored.
Scene.MapThemes.__probe = {
	name = "probe", enabled = false,
	palette = function() return { grass = { 255, 0, 0 }, stripeA = { 255, 0, 0 }, line = { 0, 0, 0 }, ball = { 0, 0, 0 },
		goal = { 255, 255, 255 }, outerGrass = { 10, 20, 30 } } end,
}
local probeScene = Scene.build(Profile, Classic)
Scene.applyMapTheme(probeScene, "__probe")
check("rules: a map without paintsPitch cannot repaint grass, lines, ball or nets",
	rgbDistance(probeScene.palette.grass, base.grass) == 0 and rgbDistance(probeScene.palette.line, base.line) == 0
		and rgbDistance(probeScene.palette.ball, base.ball) == 0 and rgbDistance(probeScene.palette.goal, base.goal) == 0)
check("rules: ...but it can recolour the outer ring", probeScene.palette.outerGrass[1] == 10)
Scene.MapThemes.__probe = nil

-- ---------------------------------------------------------------------------------------------
-- Team themes keep working with every map (no map changes the team colours).
-- ---------------------------------------------------------------------------------------------
Scene.applyMapTheme(scene, "desierto")
Scene.applyTeamTheme(scene, "redBlue")
check("teams: red/blue are classic on the desert", scene.palette.red[1] == 217 and scene.palette.blue[3] == 221)
Scene.applyTeamTheme(scene, "blackWhite")
check("teams: black/white are classic on the desert", scene.palette.red[1] == 35 and scene.palette.blue[1] == 232)
Scene.applyMapTheme(scene, "normal")
Scene.applyTeamTheme(scene, "redBlue")
check("teams: the shared palette follows the team theme", Scene.Palette.red[1] == 217)

-- ---------------------------------------------------------------------------------------------
-- Every defined map (even the switched-off ones), both team themes.
-- ---------------------------------------------------------------------------------------------
local MIN_DISTANCE = 60
for _, id in ipairs(Scene.MapOrder) do
	local theme = Scene.MapThemes[id]
	for _, teamTheme in ipairs({ "redBlue", "blackWhite" }) do
		local s = Scene.build(Profile, Classic)
		Scene.applyTeamTheme(s, teamTheme)
		Scene.applyMapTheme(s, id)
		local p = s.palette
		-- the pitch: classic green, or (snow only) the same green frosted
		if theme.paintsPitch then
			check(string.format("pitch: %s keeps a green pitch, just lighter", id),
				p.grass[1] + p.grass[2] + p.grass[3] > base.grass[1] + base.grass[2] + base.grass[3]
					and p.grass[2] >= p.grass[1] and p.grass[2] >= p.grass[3], table.concat(p.grass, ","))
		else
			check(string.format("pitch: %s keeps the classic grass, stripes and lines", id),
				rgbDistance(p.grass, base.grass) == 0 and rgbDistance(p.stripeA, base.stripeA) == 0
					and rgbDistance(p.stripeB, base.stripeB) == 0 and rgbDistance(p.line, base.line) == 0)
		end
		-- the discs, the ball and the lines stand out from the ground and from its stripes
		for _, ground in ipairs({ p.grass, p.stripeA, p.stripeB }) do
			check(string.format("readability: %s/%s red team vs ground", id, teamTheme),
				rgbDistance(p.red, ground) >= MIN_DISTANCE, rgbDistance(p.red, ground))
			check(string.format("readability: %s/%s blue team vs ground", id, teamTheme),
				rgbDistance(p.blue, ground) >= MIN_DISTANCE, rgbDistance(p.blue, ground))
		end
		check(string.format("readability: %s/%s ball vs ground", id, teamTheme),
			rgbDistance(p.ball, p.grass) >= MIN_DISTANCE, rgbDistance(p.ball, p.grass))
		check(string.format("readability: %s/%s lines vs ground", id, teamTheme),
			rgbDistance(p.line, p.grass) >= MIN_DISTANCE, rgbDistance(p.line, p.grass))
	end
end

-- ---------------------------------------------------------------------------------------------
-- Scenery stays outside the pitch and clear of the goals.
-- ---------------------------------------------------------------------------------------------
local function box(spec)
	if spec.kind == "circle" then
		return spec.x - spec.r, spec.x + spec.r, spec.y - spec.r, spec.y + spec.r
	elseif spec.kind == "rect" then
		return spec.x - spec.w / 2, spec.x + spec.w / 2, spec.y - spec.h / 2, spec.y + spec.h / 2
	end
	local half = (spec.w or 1.5) / 2
	return math.min(spec.x1, spec.x2) - half, math.max(spec.x1, spec.x2) + half,
		math.min(spec.y1, spec.y2) - half, math.max(spec.y1, spec.y2) + half
end
local function overlaps(minX, maxX, minY, maxY, rect, margin)
	return maxX > rect.minX - margin and minX < rect.maxX + margin and maxY > rect.minY - margin and minY < rect.maxY + margin
end

local reference = Scene.build(Profile, Classic)
for _, id in ipairs(Scene.MapOrder) do
	local resolved = Scene.resolveMap(id)
	check("scenery: " .. id .. " has a sensible number of drawings", #resolved.decor <= 140, #resolved.decor)
	local intrudes, valid = nil, true
	for index, spec in ipairs(resolved.decor) do
		local minX, maxX, minY, maxY = box(spec)
		if overlaps(minX, maxX, minY, maxY, reference.grass, 0) then
			intrudes = intrudes or (id .. " #" .. index .. " crosses the pitch")
		end
		for _, zone in ipairs(reference.goalZones) do
			if overlaps(minX, maxX, minY, maxY, zone, 4) then
				intrudes = intrudes or (id .. " #" .. index .. " covers a goal")
			end
		end
		local kindOk = spec.kind == "line" or spec.kind == "circle" or spec.kind == "rect"
		local alphaOk = spec.alpha == nil or (spec.alpha >= 0 and spec.alpha <= 1)
		valid = valid and kindOk and alphaOk
	end
	check("scenery: " .. id .. " stays outside the pitch and the goals", intrudes == nil, intrudes)
	check("scenery: " .. id .. " drawings are well formed", valid)
	if resolved.ambient then
		local a = resolved.ambient
		check("particles: " .. id .. " are fully described",
			a.count > 0 and a.count <= 30 and #a.colors > 0 and a.size and a.speedX and a.speedY
				and (a.alpha or 1) <= 0.9, a.count)
	end
end

print(string.format("PASS %d map theme checks", passed))