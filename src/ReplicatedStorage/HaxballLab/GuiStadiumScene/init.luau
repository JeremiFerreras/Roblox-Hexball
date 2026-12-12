--!strict
-- Pure 2D stadium description. No Roblox Instances, services, or physics mutations.
type Point = { x: number, y: number }
type Rect = { minX: number, maxX: number, minY: number, maxY: number }
type RGB = { number }
type Palette = {
    outerGrass: RGB, grass: RGB, stripeA: RGB, stripeB: RGB,
    line: RGB, goal: RGB, post: RGB, red: RGB, blue: RGB, ball: RGB, debug: RGB,
}
type StadiumSegment = {
    id: string?, x1: number, y1: number, x2: number, y2: number,
    curveF: number?, centerX: number?, centerY: number?, arcRadius: number?,
    collisionGroup: number,
}
type StadiumProfile = {
    Bounds: { minX: number, maxX: number, minY: number, maxY: number, spanWidth: number, spanHeight: number },
    PlayArea: { minX: number, maxX: number, minY: number, maxY: number },
    StadiumProperties: { bg: { width: number, height: number, kickOffRadius: number } },
    CollisionGroups: { wall: number },
    Goals: { leftX: number, rightX: number, halfHeight: number, netBackX: number, goalOwnerTeams: { left: string, right: string } },
    PlayerCount: number,
    PlayersPerTeam: number,
    SpawnPoints: { Point },
}
type StadiumReference = {
    segments: { StadiumSegment },
    posts: { { id: string?, x: number, y: number, radius: number } },
}
type Stripe = { id: string, a: Point, b: Point, thickness: number, color: string }
type SceneLine = { id: string, a: Point, b: Point, thickness: number, color: string, layer: string }
type Circle = { id: string, x: number, y: number, radius: number, thickness: number, color: string }
type Post = { id: string, x: number, y: number, radius: number, fill: string, stroke: string }
-- Tinted floor of a goal (goal line to the back of the net) in the colour of the team that defends it.
type GoalZone = { id: string, side: string, team: string, minX: number, maxX: number, minY: number, maxY: number }
type SceneData = {
    width: number, height: number, bounds: Rect, grass: Rect, palette: Palette,
    playerCount: number, playersPerTeam: number,
    stripes: { Stripe }, lines: { SceneLine }, circles: { Circle }, posts: { Post },
    goalZones: { GoalZone },
    -- Look of the pitch (see Scene.applyMapTheme). nil / "normal" = the classic look.
    map: any?,
    teamTheme: string?,
    stripeVersion: number?,
}
type Layout = { width: number, height: number, scale: number }
type Camera = { x: number?, y: number? }

local Scene = {}

Scene.Palette = {
    -- Sampled from the supplied 1280x720 reference image.
    outerGrass = { 116, 146, 92 },
    grass = { 112, 156, 93 },
    stripeA = { 123, 164, 108 },
    stripeB = { 112, 156, 93 },
    line = { 199, 235, 187 },
    goal = { 5, 8, 3 },
    post = { 249, 198, 205 },
    red = { 217, 99, 89 },
    blue = { 89, 130, 221 },
    ball = { 255, 255, 255 },
    debug = { 255, 220, 70 },
}

local TEAM_COLORS: { [string]: { red: { number }, blue: { number } } } = {
	redBlue = { red = { 217, 99, 89 }, blue = { 89, 130, 221 } },
	blackWhite = { red = { 35, 39, 38 }, blue = { 232, 237, 225 } },
}

local function setTeamColors(palette: any, theme: string, override: any?)
	local colors = TEAM_COLORS[theme] or TEAM_COLORS.redBlue
	local red = override and override.red or colors.red
	local blue = override and override.blue or colors.blue
	palette.red = { red[1], red[2], red[3] }
	palette.blue = { blue[1], blue[2], blue[3] }
end

function Scene.applyTeamTheme(scene: SceneData, theme: string)
	assert(scene and scene.palette, "scene palette is required")
	local key = theme == "blackWhite" and "blackWhite" or "redBlue"
	scene.teamTheme = key
	-- Every scene that still shares Scene.Palette (menus, previews) follows the theme.
	setTeamColors(Scene.Palette, key, nil)
	if scene.palette ~= Scene.Palette then
		-- A scene with its own palette (the match, once a map was applied) may correct the team
		-- colours of its map so the discs stay readable on that ground.
		local map: any = scene.map
		local override = map and map.teamOverrides and map.teamOverrides[key] or nil
		setTeamColors(scene.palette, key, override)
	end
	return scene
end

local function finite(value: any): boolean
    return type(value) == "number" and value == value and math.abs(value) < 1e12
end

local function copyPoint(point: Point): Point
    return { x = point.x, y = point.y }
end

local function clipAxis(origin: number, direction: number, low: number, high: number): (number?, number?)
    if math.abs(direction) < 1e-9 then
        if origin < low or origin > high then
            return nil, nil
        end
        return -math.huge, math.huge
    end
    local first = (low - origin) / direction
    local last = (high - origin) / direction
    return math.min(first, last), math.max(first, last)
end

local function clipDiagonal(rect: Rect, offset: number, angle: number): (Point?, Point?)
    local dx, dy = math.cos(angle), math.sin(angle)
    local nx, ny = -dy, dx
    local x0, y0 = nx * offset, ny * offset
    local tx0, tx1 = clipAxis(x0, dx, rect.minX, rect.maxX)
    local ty0, ty1 = clipAxis(y0, dy, rect.minY, rect.maxY)
    if tx0 == nil or ty0 == nil then
        return nil, nil
    end
    local xStart, xEnd = assert(tx0), assert(tx1)
    local yStart, yEnd = assert(ty0), assert(ty1)
    local t0, t1 = math.max(xStart, yStart), math.min(xEnd, yEnd)
    if not finite(t0) or not finite(t1) or t1 - t0 < 1e-8 then
        return nil, nil
    end
    return {
        x = x0 + dx * t0,
        y = y0 + dy * t0,
    }, {
        x = x0 + dx * t1,
        y = y0 + dy * t1,
    }
end

function Scene.segmentPoints(segment: StadiumSegment, angularStep: number?): { Point }
    angularStep = angularStep or math.pi / 36
    assert(finite(angularStep) and angularStep > 0 and angularStep < math.pi, "invalid angular step")
    if type(segment.curveF) ~= "number" then
        return {
            { x = segment.x1, y = segment.y1 },
            { x = segment.x2, y = segment.y2 },
        }
    end

    local curveF = assert(segment.curveF)
    local centerX = assert(segment.centerX)
    local centerY = assert(segment.centerY)
    local arcRadius = assert(segment.arcRadius)
    local sweep = curveF == 0 and math.pi or 2 * math.atan(1 / curveF)
    local startAngle = math.atan2(segment.y1 - centerY, segment.x1 - centerX)
    local count = math.max(1, math.ceil(math.abs(sweep) / angularStep))
    local points: { Point } = {}
    for index = 0, count do
        local angle = startAngle + sweep * index / count
        table.insert(points, {
            x = centerX + arcRadius * math.cos(angle),
            y = centerY + arcRadius * math.sin(angle),
        })
    end
    -- Exact endpoints prevent hairline gaps at joins.
    points[1] = { x = segment.x1, y = segment.y1 }
    points[#points] = { x = segment.x2, y = segment.y2 }
    return points
end

local function appendLine(lines: { SceneLine }, id: string, a: Point, b: Point, thickness: number, color: string, layer: string?)
    local dx, dy = b.x - a.x, b.y - a.y
    if dx * dx + dy * dy <= 1e-12 then
        return
    end
    table.insert(lines, {
        id = id,
        a = copyPoint(a),
        b = copyPoint(b),
        thickness = thickness,
        color = color,
        layer = layer or "marking",
    })
end

function Scene.build(profile: StadiumProfile, reference: StadiumReference): SceneData
    assert(type(profile) == "table" and type(reference) == "table", "profile and reference are required")
    local bounds = profile.Bounds
    local playArea = profile.PlayArea
    local bg = profile.StadiumProperties.bg
    assert(bounds and playArea and bg and reference.segments and reference.posts, "incomplete stadium reference")

    local grass: Rect = {
        minX = playArea.minX or -bg.width,
        maxX = playArea.maxX or bg.width,
        minY = playArea.minY or -bg.height,
        maxY = playArea.maxY or bg.height,
    }
    local scene: SceneData = {
        width = bounds.spanWidth,
        height = bounds.spanHeight,
        bounds = {
            minX = bounds.minX,
            maxX = bounds.maxX,
            minY = bounds.minY,
            maxY = bounds.maxY,
        },
        grass = grass,
        palette = Scene.Palette,
        playerCount = profile.PlayerCount,
        playersPerTeam = profile.PlayersPerTeam,
        stripes = {},
        lines = {},
        circles = {},
        posts = {},
        goalZones = {},
    }

    -- Diagonal mowing bands use the same clipped rectangle for every resolution.
    local stripeAngle = math.rad(-45)
    local stripeSpacing = 36
    local stripeWidth = 18
    local nx, ny = -math.sin(stripeAngle), math.cos(stripeAngle)
    local maxOffset = math.abs(nx) * grass.maxX + math.abs(ny) * grass.maxY
    local stripeIndex = 0
    for offset = -maxOffset, maxOffset, stripeSpacing do
        local a, b = clipDiagonal(grass, offset, stripeAngle)
        if a and b then
            stripeIndex += 1
            table.insert(scene.stripes, {
                id = string.format("mowing-stripe-%02d", stripeIndex),
                a = a,
                b = b,
                thickness = stripeWidth,
                color = stripeIndex % 2 == 0 and "stripeA" or "stripeB",
            })
        end
    end

    -- Touchlines and halfway line are presentation geometry only.
    appendLine(scene.lines, "touchline-top",
        { x = grass.minX, y = grass.maxY }, { x = grass.maxX, y = grass.maxY },
        1.8, "line", "marking")
    appendLine(scene.lines, "touchline-bottom",
        { x = grass.minX, y = grass.minY }, { x = grass.maxX, y = grass.minY },
        1.8, "line", "marking")
    appendLine(scene.lines, "halfway-line",
        { x = 0, y = grass.minY }, { x = 0, y = grass.maxY },
        1.8, "line", "marking")

    -- Reuse the exact reference segments that the discrete collision profile installs.
    local wallGroup = profile.CollisionGroups.wall
    for segmentIndex, segment in ipairs(reference.segments) do
        if segment.collisionGroup == wallGroup then
            local goalSegment = math.max(math.abs(segment.x1), math.abs(segment.x2)) > grass.maxX + 0.5
            local color = goalSegment and "goal" or "line"
            local thickness = goalSegment and 2.25 or 1.8
            local points = Scene.segmentPoints(segment, math.pi / 72)
            for pointIndex = 1, #points - 1 do
                appendLine(scene.lines,
                    string.format("reference-segment-%02d-%02d", segmentIndex, pointIndex),
                    points[pointIndex], points[pointIndex + 1],
                    thickness, color, goalSegment and "goal" or "marking")
            end
        end
    end

    -- The Classic reference uses a 75-unit kickoff circle. Do not scale it down
    -- to the old cosmetic 45-unit approximation.
    table.insert(scene.circles, {
        id = "center-circle",
        x = 0,
        y = 0,
        radius = bg.kickOffRadius,
        thickness = 1.8,
        color = "line",
    })

    -- Each goal is tinted with the colour of the team that DEFENDS it (red defends the left goal),
    -- so the target is obvious: attack the other team's colour. Posts, a thin line across the mouth
    -- and a faint floor tint inside the net all use that colour.
    local goals = profile.Goals
    local owners = goals.goalOwnerTeams
    for _, goal in ipairs({
        { side = "left", x = goals.leftX, backX = -goals.netBackX },
        { side = "right", x = goals.rightX, backX = goals.netBackX },
    }) do
        local team = goal.side == "left" and owners.left or owners.right
        table.insert(scene.goalZones, {
            id = "goal-zone-" .. goal.side,
            side = goal.side,
            team = team,
            minX = math.min(goal.x, goal.backX),
            maxX = math.max(goal.x, goal.backX),
            minY = -goals.halfHeight,
            maxY = goals.halfHeight,
        })
        appendLine(scene.lines, "goal-mouth-" .. goal.side,
            { x = goal.x, y = -goals.halfHeight }, { x = goal.x, y = goals.halfHeight },
            3, team, "goal")
    end

    for index, post in ipairs(reference.posts) do
        table.insert(scene.posts, {
            id = post.id or ("post-" .. index),
            x = post.x,
            y = post.y,
            radius = post.radius,
            -- Posts wear the colour of the team defending that side; the dark ring keeps them crisp.
            fill = post.x < 0 and owners.left or owners.right,
            stroke = "goal",
        })
    end

    assert(scene.width > 0 and scene.height > 0, "invalid stadium bounds")
    assert(scene.playerCount == 8 and scene.playersPerTeam == 4, "Simple Soccer requires an eight-player 4v4 roster")
    assert(#profile.SpawnPoints == scene.playerCount, "spawn point count must match the 4v4 roster")
    assert(#scene.stripes > 0 and #scene.lines >= 10 and #scene.posts == 4, "incomplete Classic stadium scene")
    return scene
end

-- ---------------------------------------------------------------------------------------------
-- Maps (canchas). Purely visual: physics, geometry and rules never change.
-- Each map may define:
--   palette        partial palette: outerGrass, grass, stripeA, stripeB, line, goal, post, ball
--   stripe         { angle, spacing, width } of the mowing / planks / joints / cracks
--   teamOverrides  { redBlue = { red = ... }, blackWhite = { blue = ... } } to keep discs readable
--   decor          static drawings in world units (+y up): line / circle / rect
--   ambient        floating particles drawn only in the live match
--   ambientSound   RESERVED (SoundId) - nothing plays yet
--   enabled        false = defined but never rolled
-- ---------------------------------------------------------------------------------------------
local DEFAULT_STRIPE = { angle = -45, spacing = 36, width = 18 }
local MAP_PALETTE_KEYS = { "outerGrass", "grass", "stripeA", "stripeB", "line", "goal", "post", "ball", "debug" }

-- The probability of "normal" relative to every other enabled map (1.0): 10% more likely.
Scene.NormalMapWeight = 1.1
Scene.MapOrder = { "normal", "playa", "desierto", "barrio", "otono", "nieve", "volcan" }

local WHITE: RGB = { 255, 255, 255 }

-- Blend of two colours: t = 0 gives a, t = 1 gives b. Every map colour is derived from the classic
-- palette with this, so the maps stay in the style of the game.
local function mix(a: RGB, b: RGB, t: number): RGB
	return {
		math.floor(a[1] + (b[1] - a[1]) * t + 0.5),
		math.floor(a[2] + (b[2] - a[2]) * t + 0.5),
		math.floor(a[3] + (b[3] - a[3]) * t + 0.5),
	}
end
Scene.mix = mix

-- Deterministic variety for repeated scenery: the same on every client and no random numbers.
local function wave(index: number, frequency: number): number
	return math.sin(index * frequency)
end

-- The scenery strips run past the 840-unit stadium because wide screens show more than that.
local STRIP_FROM, STRIP_TO = -520, 520

-- RULES (enforced by Scene.applyMapTheme and by the tests):
--   * the pitch (grass, stripes, lines) is the classic green unless the map sets paintsPitch = true
--   * a map recolours the OUTER ring (outerGrass) and draws scenery in the strips around the pitch
--   * team colours, ball, nets and stripe pattern are never changed
--   * scenery stays outside the pitch and clear of the goals (|y| >= 172 in the top / bottom strips)
-- palette / decor / ambient are functions(base, mix, palette) so colours derive from the classic palette.
local MapThemes: { [string]: any } = {
	normal = { name = "Clásica", enabled = true },

	-- Soft sand around the pitch, a muted sea with foam top and bottom, umbrellas in the team colours.
	playa = {
		name = "Playa",
		enabled = true,
		palette = function(base: any, blend: any): any
			return { outerGrass = blend(base.outerGrass, { 222, 206, 160 }, 0.85) }
		end,
		decor = function(base: any, blend: any, palette: any): any
			local sand = palette.outerGrass
			local sea = blend(base.outerGrass, { 104, 172, 178 }, 0.9)
			local wet = blend(sand, sea, 0.35)
			local foam = { 244, 250, 246 }
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				table.insert(specs, { kind = "rect", x = 0, y = side * 262, w = 1600, h = 132, fill = sea, alpha = 1 })
				table.insert(specs, { kind = "rect", x = 0, y = side * 192, w = 1600, h = 8, fill = wet, alpha = 0.7 })
				table.insert(specs, { kind = "line", x1 = -800, y1 = side * 196, x2 = 800, y2 = side * 196,
					w = 3.2, color = foam, alpha = 0.55 })
				table.insert(specs, { kind = "line", x1 = -800, y1 = side * 209, x2 = 800, y2 = side * 209,
					w = 2, color = foam, alpha = 0.26 })
			end
			-- umbrellas on the sand strip: the game's red / blue / white, softened towards the sand
			local colors = { blend(base.red, sand, 0.2), blend(base.blue, sand, 0.2), blend(WHITE, sand, 0.3) }
			local umbrellas = { { -290, 1 }, { -60, 1 }, { 170, 1 }, { 300, 1 }, { -200, -1 }, { 20, -1 }, { 250, -1 } }
			for index, spot in ipairs(umbrellas) do
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2] * 181, r = 7,
					fill = colors[(index - 1) % 3 + 1], alpha = 0.95 })
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2] * 181, r = 1.4,
					fill = blend(base.goal, sand, 0.4), alpha = 0.7 })
			end
			-- shells in the side strips, clear of the goals
			for _, spot in ipairs({ { -393, 118 }, { 393, -112 }, { 391, 142 }, { -391, -146 } }) do
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2], r = 3,
					fill = blend(base.post, sand, 0.25), alpha = 0.9 })
			end
			return specs
		end,
	},

	-- Dusty sand-orange ground, dune shadows with a pale crest, cacti in the pitch's own green, faint dust.
	desierto = {
		name = "Desierto al atardecer",
		enabled = true,
		palette = function(base: any, blend: any): any
			return { outerGrass = blend(base.outerGrass, { 204, 160, 112 }, 0.8) }
		end,
		decor = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			local shade = blend(ground, { 140, 96, 72 }, 0.45)
			local crest = blend(ground, { 244, 226, 186 }, 0.5)
			local green = blend(base.grass, { 70, 104, 70 }, 0.5)
			local rock = blend(ground, { 120, 96, 84 }, 0.6)
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				table.insert(specs, { kind = "rect", x = 0, y = side * 262, w = 1600, h = 132, fill = shade, alpha = 0.55 })
				table.insert(specs, { kind = "line", x1 = -800, y1 = side * 196, x2 = 800, y2 = side * 196,
					w = 3, color = crest, alpha = 0.6 })
			end
			-- cacti: trunk and two arms
			for _, cactus in ipairs({ { -300, 1 }, { 210, 1 }, { -90, -1 }, { 330, -1 } }) do
				local x, side = cactus[1], cactus[2]
				table.insert(specs, { kind = "rect", x = x, y = side * 186, w = 8, h = 26, fill = green, alpha = 1, round = true })
				table.insert(specs, { kind = "rect", x = x - 6, y = side * 184, w = 7, h = 5, fill = green, alpha = 1, round = true })
				table.insert(specs, { kind = "rect", x = x + 6, y = side * 190, w = 7, h = 5, fill = green, alpha = 1, round = true })
			end
			-- rocks and a tumbleweed
			for _, spot in ipairs({ { -330, 1, 7 }, { 250, -1, 6 }, { 330, 1, 4.5 }, { -150, -1, 4 } }) do
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2] * 181, r = spot[3], fill = rock, alpha = 1 })
			end
			table.insert(specs, { kind = "circle", x = -30, y = -183, r = 7, stroke = blend(ground, { 120, 90, 60 }, 0.5),
				strokeW = 1.4, alpha = 0.9 })
			return specs
		end,
		ambient = function(base: any, blend: any, palette: any): any
			return {
				shape = "circle", count = 8, colors = { blend(palette.outerGrass, { 255, 236, 190 }, 0.6) },
				size = { 2, 3 }, speedX = { 8, 14 }, speedY = { -1, 2 }, sway = 3, alpha = 0.28,
			}
		end,
	},

	-- Concrete around the pitch, a wall with a fence on top and bottom, graffiti in the game's own colours, lamps.
	barrio = {
		name = "Cancha de barrio",
		enabled = true,
		palette = function(base: any, blend: any): any
			return { outerGrass = blend(base.outerGrass, { 150, 154, 156 }, 0.8) }
		end,
		decor = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			local wall = blend(ground, { 88, 92, 96 }, 0.55)
			local metal = blend(ground, { 70, 78, 74 }, 0.6)
			local tags = { blend(base.post, ground, 0.2), blend(base.blue, WHITE, 0.45), blend({ 232, 204, 120 }, ground, 0.15) }
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				table.insert(specs, { kind = "rect", x = 0, y = side * 262, w = 1600, h = 132, fill = wall, alpha = 1 })
				table.insert(specs, { kind = "line", x1 = -800, y1 = side * 189, x2 = 800, y2 = side * 189,
					w = 1.6, color = metal, alpha = 0.9 })
				for x = STRIP_FROM, STRIP_TO, 40 do
					table.insert(specs, { kind = "line", x1 = x, y1 = side * 180, x2 = x, y2 = side * 189,
						w = 1.4, color = metal, alpha = 0.8 })
				end
				-- graffiti on the wall
				local xs: { number } = side == 1 and { -300, -120, 90, 270, 420 } or { -240, -30, 170, 360, -420 }
				for index, x in ipairs(xs) do
					table.insert(specs, { kind = "rect", x = x, y = side * (207 + 4 * wave(index, 2.1)), w = 44, h = 15,
						fill = tags[(index - 1) % 3 + 1], alpha = 0.8, round = true })
					table.insert(specs, { kind = "rect", x = x + 34, y = side * 214, w = 16, h = 7,
						fill = tags[index % 3 + 1], alpha = 0.7, round = true })
				end
				-- street lamps on the fence: warm glow and bulb
				for _, x in ipairs({ -330, 0, 330 }) do
					table.insert(specs, { kind = "circle", x = x, y = side * 190, r = 12, fill = { 255, 238, 180 }, alpha = 0.16 })
					table.insert(specs, { kind = "circle", x = x, y = side * 190, r = 3, fill = { 255, 240, 190 }, alpha = 0.9 })
				end
			end
			-- graffiti on the side walls, above and below the goals
			for index, spot in ipairs({ { -410, 118 }, { -410, -118 }, { 410, 118 }, { 410, -118 } }) do
				table.insert(specs, { kind = "rect", x = spot[1], y = spot[2], w = 14, h = 56, fill = tags[index % 3 + 1], alpha = 0.45 })
			end
			return specs
		end,
	},

	-- Olive-brown earth, a tree line in autumn colours along both strips, leaf litter, falling leaves.
	otono = {
		name = "Otoño",
		enabled = true,
		palette = function(base: any, blend: any): any
			return { outerGrass = blend(base.outerGrass, { 150, 118, 74 }, 0.75) }
		end,
		decor = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			local leaves = {
				blend({ 214, 140, 66 }, ground, 0.15),
				blend({ 206, 172, 80 }, ground, 0.15),
				blend({ 186, 100, 70 }, ground, 0.2),
			}
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				local index = 0
				for x = STRIP_FROM, STRIP_TO, 30 do
					index += 1
					table.insert(specs, { kind = "circle", x = x + 6 * wave(index, 2.7), y = side * (207 + 5 * wave(index, 1.3)),
						r = 15 + 5 * wave(index, 1.9), fill = leaves[(index - 1) % 3 + 1], alpha = 0.78 })
				end
				-- leaf litter along the edge of the ground strip
				for litter = 1, 14 do
					table.insert(specs, { kind = "circle", x = -400 + litter * 58 + 10 * wave(litter, 2.3),
						y = side * (180 + 5 * wave(litter, 3.1)), r = 2.5, fill = leaves[(litter - 1) % 3 + 1], alpha = 0.6 })
				end
			end
			return specs
		end,
		ambient = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			return {
				shape = "rect", count = 9,
				colors = { blend({ 214, 140, 66 }, ground, 0.15), blend({ 206, 172, 80 }, ground, 0.15),
					blend({ 186, 100, 70 }, ground, 0.2) },
				size = { 4, 6 }, speedX = { -6, 8 }, speedY = { -16, -9 }, sway = 12, spin = { -120, 120 }, alpha = 0.7,
			}
		end,
	},

	-- DISABLED (complex). The ONLY map that touches the pitch: the classic grass blended 50% with snow
	-- (still green, just frosted), white lines, snowy ground with banks and pines, snowfall.
	nieve = {
		name = "Nieve",
		enabled = false,
		paintsPitch = true,
		palette = function(base: any, blend: any): any
			local snow = { 238, 244, 248 }
			return {
				outerGrass = blend(base.outerGrass, snow, 0.85),
				grass = blend(base.grass, snow, 0.5),
				stripeA = blend(base.stripeA, snow, 0.5),
				stripeB = blend(base.stripeB, snow, 0.5),
				line = { 250, 253, 250 },
			}
		end,
		decor = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			local bank = blend({ 246, 250, 252 }, ground, 0.2)
			local pine = blend(base.grass, { 50, 86, 70 }, 0.7)
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				local index = 0
				for x = STRIP_FROM, STRIP_TO, 34 do
					index += 1
					table.insert(specs, { kind = "circle", x = x + 5 * wave(index, 2.9), y = side * (205 + 6 * wave(index, 1.7)),
						r = 15 + 5 * wave(index, 2.3), fill = bank, alpha = 0.95 })
				end
			end
			-- pines with a little snow on top
			for _, spot in ipairs({ { -340, 1 }, { -120, 1 }, { 150, 1 }, { 330, 1 }, { -260, -1 }, { -30, -1 }, { 220, -1 } }) do
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2] * 196, r = 11, fill = pine, alpha = 0.9 })
				table.insert(specs, { kind = "circle", x = spot[1], y = spot[2] * 196, r = 5, fill = blend(pine, WHITE, 0.5), alpha = 0.9 })
			end
			return specs
		end,
		ambient = function(base: any, blend: any, palette: any): any
			return {
				shape = "circle", count = 20, colors = { { 255, 255, 255 } }, size = { 2, 3.5 },
				speedX = { -4, 4 }, speedY = { -13, -8 }, sway = 6, alpha = 0.7,
			}
		end,
	},

	-- DISABLED (complex). Classic green pitch; dark ash ground with a row of black rocks, lava cracks and embers.
	volcan = {
		name = "Volcán",
		enabled = false,
		palette = function(base: any, blend: any): any
			return { outerGrass = blend(base.outerGrass, { 62, 54, 56 }, 0.85) }
		end,
		decor = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			local rock = blend(ground, { 40, 34, 36 }, 0.5)
			local lava = blend({ 232, 132, 70 }, ground, 0.1)
			local specs: { any } = {}
			for _, side in ipairs({ 1, -1 }) do
				local index = 0
				for x = STRIP_FROM, STRIP_TO, 30 do
					index += 1
					table.insert(specs, { kind = "circle", x = x + 5 * wave(index, 2.2), y = side * (206 + 5 * wave(index, 1.5)),
						r = 11 + 5 * wave(index, 2.1), fill = rock, alpha = 0.95 })
					if index % 3 == 0 then
						table.insert(specs, { kind = "line", x1 = x, y1 = side * 198, x2 = x + 16, y2 = side * 204,
							w = 2.2, color = lava, alpha = 0.55 })
					end
					if index % 4 == 0 then
						table.insert(specs, { kind = "circle", x = x, y = side * (200 + 4 * wave(index, 1.1)), r = 9, fill = lava, alpha = 0.16 })
						table.insert(specs, { kind = "circle", x = x, y = side * (200 + 4 * wave(index, 1.1)), r = 4, fill = lava, alpha = 0.8 })
					end
				end
			end
			return specs
		end,
		ambient = function(base: any, blend: any, palette: any): any
			local ground = palette.outerGrass
			return {
				shape = "circle", count = 10, colors = { blend({ 232, 140, 70 }, ground, 0.1), blend({ 244, 196, 100 }, ground, 0.1) },
				size = { 2, 3 }, speedX = { -5, 5 }, speedY = { 12, 22 }, sway = 7, alpha = 0.6,
			}
		end,
	},
}
Scene.MapThemes = MapThemes

-- Palette snapshot of the classic look (taken at load time, before any theme touches it).
local DefaultPalette: any = {}
for _, paletteKey in ipairs(MAP_PALETTE_KEYS) do
	local rgb = (Scene.Palette :: any)[paletteKey]
	DefaultPalette[paletteKey] = { rgb[1], rgb[2], rgb[3] }
end
-- Scenery may use the classic team colours as blend inputs, but the map palette keys
-- deliberately exclude them so no map can replace the actual team colours.
for _, paletteKey in ipairs({ "red", "blue" }) do
	local rgb = (Scene.Palette :: any)[paletteKey]
	DefaultPalette[paletteKey] = { rgb[1], rgb[2], rgb[3] }
end
Scene.DefaultPalette = DefaultPalette

local function makeStripes(grass: Rect, angleDegrees: number, spacing: number, width: number): { Stripe }
	local stripes: { Stripe } = {}
	local angle = math.rad(angleDegrees)
	local nx, ny = -math.sin(angle), math.cos(angle)
	local maxOffset = math.abs(nx) * grass.maxX + math.abs(ny) * grass.maxY
	local index = 0
	for offset = -maxOffset, maxOffset, spacing do
		local a, b = clipDiagonal(grass, offset, angle)
		if a and b then
			index += 1
			table.insert(stripes, {
				id = string.format("mowing-stripe-%02d", index),
				a = a,
				b = b,
				thickness = width,
				color = index % 2 == 0 and "stripeA" or "stripeB",
			})
		end
	end
	return stripes
end

function Scene.isMap(mapId: any): boolean
	return type(mapId) == "string" and MapThemes[mapId] ~= nil
end

-- Weight of every ENABLED map: "normal" is NormalMapWeight, the others 1.
local function mapWeight(mapId: string): number
	local theme = MapThemes[mapId]
	if not theme or theme.enabled == false then
		return 0
	end
	if theme.weight ~= nil then
		return theme.weight
	end
	return mapId == "normal" and Scene.NormalMapWeight or 1
end

-- id -> probability of being rolled (only enabled maps appear).
function Scene.mapProbabilities(): { [string]: number }
	local total = 0
	for _, mapId in ipairs(Scene.MapOrder) do
		total += mapWeight(mapId)
	end
	local result: { [string]: number } = {}
	if total <= 0 then
		result.normal = 1
		return result
	end
	for _, mapId in ipairs(Scene.MapOrder) do
		local weight = mapWeight(mapId)
		if weight > 0 then
			result[mapId] = weight / total
		end
	end
	return result
end

-- roll is a uniform number in [0, 1). Pure function: the server passes math.random().
function Scene.pickMap(roll: number): string
	local total = 0
	for _, mapId in ipairs(Scene.MapOrder) do
		total += mapWeight(mapId)
	end
	if total <= 0 then
		return "normal"
	end
	local target = math.clamp(roll, 0, 0.9999999) * total
	local last = "normal"
	for _, mapId in ipairs(Scene.MapOrder) do
		local weight = mapWeight(mapId)
		if weight > 0 then
			last = mapId
			if target < weight then
				return mapId
			end
			target -= weight
		end
	end
	return last
end

local function clonePalette(palette: any): any
	local copy: any = {}
	for key, rgb in pairs(palette) do
		copy[key] = { rgb[1], rgb[2], rgb[3] }
	end
	return copy
end

-- Evaluates a map: its palette overrides, scenery and particles (they may be functions of the classic
-- palette, so the colours always derive from it). Unknown ids resolve to "normal".
function Scene.resolveMap(mapId: string?): any
	local id = Scene.isMap(mapId) and (mapId :: string) or "normal"
	local theme = MapThemes[id]
	local palette: any = theme.palette
	if type(palette) == "function" then
		palette = (palette :: ((any, any) -> any))(DefaultPalette, mix)
	end
	palette = palette or {}
	local decor: any = theme.decor
	if type(decor) == "function" then
		decor = (decor :: ((any, any, any) -> any))(DefaultPalette, mix, palette)
	end
	local ambient: any = theme.ambient
	if type(ambient) == "function" then
		ambient = (ambient :: ((any, any, any) -> any))(DefaultPalette, mix, palette)
	end
	return { id = id, theme = theme, palette = palette, decor = decor or {}, ambient = ambient }
end

-- Palette keys that belong to the playing surface. Only a map with paintsPitch = true may change them.
local PITCH_KEYS: { [string]: boolean } = { grass = true, stripeA = true, stripeB = true, line = true }

-- Apply a map to a scene: the colour of the outer ring, the scenery and the particles. The pitch (grass,
-- stripes, lines), team colours, ball and nets stay classic unless the map paints the pitch (snow).
-- Unknown ids fall back to "normal". The first time, the scene gets its own copy of the palette
-- (Scene.Palette is shared with menus and previews, which must keep the classic look).
function Scene.applyMapTheme(scene: SceneData, mapId: string?)
	assert(scene and scene.palette, "scene palette is required")
	local resolved = Scene.resolveMap(mapId)
	local theme = resolved.theme
	if scene.palette == Scene.Palette then
		scene.palette = clonePalette(Scene.Palette)
	end
	local palette: any = scene.palette
	for _, paletteKey in ipairs(MAP_PALETTE_KEYS) do
		local override = resolved.palette[paletteKey]
		local allowed = paletteKey == "outerGrass" or (theme.paintsPitch == true and PITCH_KEYS[paletteKey] == true)
		local rgb = (allowed and override) or DefaultPalette[paletteKey]
		palette[paletteKey] = { rgb[1], rgb[2], rgb[3] }
	end

	-- The mowing pattern is classic too; only a map that paints the pitch may ask for another one.
	local spec = (theme.paintsPitch == true and theme.stripe) or DEFAULT_STRIPE
	scene.stripes = makeStripes(scene.grass, spec.angle, spec.spacing, spec.width)
	scene.stripeVersion = (scene.stripeVersion or 0) + 1

	scene.map = {
		id = resolved.id,
		name = theme.name,
		decor = resolved.decor,
		ambient = resolved.ambient,
		ambientSound = theme.ambientSound,
		teamOverrides = theme.teamOverrides,
	}
	-- Team colours are re-applied on top.
	return Scene.applyTeamTheme(scene, scene.teamTheme or "redBlue")
end

function Scene.fit(viewportWidth: number, viewportHeight: number, out: Layout?): Layout
    assert(finite(viewportWidth) and finite(viewportHeight) and viewportWidth > 0 and viewportHeight > 0,
        "viewport dimensions must be positive finite numbers")
    -- Show the full 400-unit pitch height with a small horizontal crop on 16:9,
    -- as in the reference screenshot. Narrow screens fall back to width fitting.
    local layout: Layout = out or { width = viewportWidth, height = viewportHeight, scale = 1 }
    layout.width = viewportWidth
    layout.height = viewportHeight
    layout.scale = math.min(viewportWidth / 700, viewportHeight / 450)
    return layout
end

function Scene.toViewport(x: number, y: number, layout: Layout, camera: Camera?): (number, number)
    assert(finite(x) and finite(y) and type(layout) == "table" and finite(layout.scale) and layout.scale > 0,
        "invalid world point or layout")
    camera = camera or { x = 0, y = 0 }
    local cameraX = finite(camera.x) and camera.x or 0
    local cameraY = finite(camera.y) and camera.y or 0
    return layout.width * 0.5 + (x - cameraX) * layout.scale,
        layout.height * 0.5 - (y - cameraY) * layout.scale
end

local function clampAxis(value: number, halfView: number, low: number, high: number): number
    -- A view wider than the stadium is simply centred; otherwise the view edge may
    -- reach the stadium edge but never reveal empty space beyond it.
    if halfView * 2 >= high - low then
        return (low + high) * 0.5
    end
    return math.clamp(value, low + halfView, high - halfView)
end

-- Keeps the camera inside the stadium bounds (the logical 840x400 rectangle).
-- Without this the view slides over empty outer grass whenever a player nears a wall.
function Scene.clampCamera(layout: Layout, bounds: Rect, camera: Camera?, out: Point?): Point
    assert(type(layout) == "table" and finite(layout.scale) and layout.scale > 0
        and finite(layout.width) and finite(layout.height), "invalid layout")
    camera = camera or { x = 0, y = 0 }
    local cameraX = finite(camera.x) and camera.x or 0
    local cameraY = finite(camera.y) and camera.y or 0
    local result: Point = out or { x = 0, y = 0 }
    result.x = clampAxis(cameraX, layout.width / layout.scale * 0.5, bounds.minX, bounds.maxX)
    result.y = clampAxis(cameraY, layout.height / layout.scale * 0.5, bounds.minY, bounds.maxY)
    return result
end

function Scene.toLogical(screenX: number, screenY: number, layout: Layout, camera: Camera?): Point
    assert(finite(screenX) and finite(screenY) and type(layout) == "table" and finite(layout.scale) and layout.scale > 0,
        "invalid screen point or layout")
    camera = camera or { x = 0, y = 0 }
    local cameraX = finite(camera.x) and camera.x or 0
    local cameraY = finite(camera.y) and camera.y or 0
    return {
        x = cameraX + (screenX - layout.width * 0.5) / layout.scale,
        y = cameraY - (screenY - layout.height * 0.5) / layout.scale,
    }
end

return Scene
