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

local MapThemes: { [string]: any } = {
	normal = { name = "Clásica", enabled = true },

	-- Sand pitch, wave-like bands, foam lines; sea around with umbrellas in the outer strip.
	playa = {
		name = "Playa",
		enabled = true,
		palette = {
			outerGrass = { 46, 160, 176 }, grass = { 226, 201, 146 },
			stripeA = { 236, 214, 160 }, stripeB = { 218, 192, 136 },
			line = { 253, 251, 244 }, goal = { 92, 62, 38 }, ball = { 255, 255, 255 },
		},
		stripe = { angle = -20, spacing = 44, width = 22 },
		teamOverrides = {
			redBlue = { red = { 222, 88, 70 } },
			blackWhite = { blue = { 250, 250, 246 } },
		},
		decor = {
			-- foam along the top and bottom edges of the pitch
			{ kind = "line", x1 = -372, y1 = 178, x2 = 372, y2 = 178, w = 5, color = { 255, 255, 255 }, alpha = 0.45 },
			{ kind = "line", x1 = -372, y1 = -178, x2 = 372, y2 = -178, w = 5, color = { 255, 255, 255 }, alpha = 0.45 },
			-- umbrellas (top strip and bottom strip)
			{ kind = "circle", x = -260, y = 188, r = 11, fill = { 236, 96, 86 }, alpha = 0.95 },
			{ kind = "circle", x = 40, y = 188, r = 11, fill = { 248, 200, 70 }, alpha = 0.95 },
			{ kind = "circle", x = 290, y = 188, r = 11, fill = { 70, 170, 220 }, alpha = 0.95 },
			{ kind = "circle", x = -120, y = -188, r = 11, fill = { 248, 200, 70 }, alpha = 0.95 },
			{ kind = "circle", x = 180, y = -188, r = 11, fill = { 236, 96, 86 }, alpha = 0.95 },
			{ kind = "circle", x = -260, y = 188, r = 2, fill = { 92, 62, 38 }, alpha = 1 },
			{ kind = "circle", x = 40, y = 188, r = 2, fill = { 92, 62, 38 }, alpha = 1 },
			{ kind = "circle", x = 290, y = 188, r = 2, fill = { 92, 62, 38 }, alpha = 1 },
			{ kind = "circle", x = -120, y = -188, r = 2, fill = { 92, 62, 38 }, alpha = 1 },
			{ kind = "circle", x = 180, y = -188, r = 2, fill = { 92, 62, 38 }, alpha = 1 },
			-- shells and a starfish in the side strips
			{ kind = "circle", x = -396, y = 120, r = 5, fill = { 246, 170, 150 }, alpha = 0.9 },
			{ kind = "circle", x = 396, y = -110, r = 5, fill = { 246, 170, 150 }, alpha = 0.9 },
			{ kind = "circle", x = 392, y = 140, r = 4, fill = { 255, 238, 214 }, alpha = 0.9 },
			{ kind = "circle", x = -392, y = -150, r = 4, fill = { 255, 238, 214 }, alpha = 0.9 },
		},
		ambient = nil,
		ambientSound = nil, -- reserved: waves / seagulls
	},

	-- Orange dunes at dusk, cream lines, terracotta outside, cacti and rocks, drifting dust.
	desierto = {
		name = "Desierto al atardecer",
		enabled = true,
		palette = {
			outerGrass = { 122, 58, 46 }, grass = { 206, 143, 88 },
			stripeA = { 216, 156, 100 }, stripeB = { 198, 134, 80 },
			line = { 252, 238, 206 }, goal = { 62, 34, 24 }, ball = { 255, 250, 238 },
		},
		stripe = { angle = -35, spacing = 56, width = 28 },
		teamOverrides = {
			redBlue = { red = { 196, 40, 58 } },
		},
		decor = {
			-- darker, dusky edges left and right
			{ kind = "rect", x = -396, y = 0, w = 48, h = 400, fill = { 70, 26, 36 }, alpha = 0.28 },
			{ kind = "rect", x = 396, y = 0, w = 48, h = 400, fill = { 70, 26, 36 }, alpha = 0.28 },
			-- cactus top-left: trunk and two arms
			{ kind = "rect", x = -396, y = 180, w = 9, h = 28, fill = { 74, 122, 70 }, alpha = 1, round = true },
			{ kind = "rect", x = -403, y = 183, w = 8, h = 5, fill = { 74, 122, 70 }, alpha = 1, round = true },
			{ kind = "rect", x = -389, y = 177, w = 8, h = 5, fill = { 74, 122, 70 }, alpha = 1, round = true },
			-- cactus bottom-right
			{ kind = "rect", x = 396, y = -180, w = 9, h = 28, fill = { 74, 122, 70 }, alpha = 1, round = true },
			{ kind = "rect", x = 389, y = -177, w = 8, h = 5, fill = { 74, 122, 70 }, alpha = 1, round = true },
			{ kind = "rect", x = 403, y = -183, w = 8, h = 5, fill = { 74, 122, 70 }, alpha = 1, round = true },
			-- rocks
			{ kind = "circle", x = -330, y = 188, r = 8, fill = { 120, 90, 74 }, alpha = 1 },
			{ kind = "circle", x = 250, y = -190, r = 7, fill = { 120, 90, 74 }, alpha = 1 },
			{ kind = "circle", x = 330, y = 190, r = 5, fill = { 140, 106, 86 }, alpha = 1 },
			-- tumbleweed (ring)
			{ kind = "circle", x = -30, y = -188, r = 9, stroke = { 160, 120, 76 }, strokeW = 1.6, alpha = 0.9 },
		},
		ambient = {
			shape = "circle", count = 10, colors = { { 255, 226, 170 } }, size = { 2, 4 },
			speedX = { 8, 16 }, speedY = { -2, 3 }, sway = 3, alpha = 0.5,
		},
		ambientSound = nil, -- reserved: soft wind
	},

	-- Mid-grey asphalt with thin vertical joints, chalk lines, hopscotch, puddles, fence, lamps, graffiti.
	barrio = {
		name = "Cancha de barrio",
		enabled = true,
		palette = {
			outerGrass = { 52, 54, 60 }, grass = { 112, 116, 122 },
			stripeA = { 96, 100, 106 }, stripeB = { 112, 116, 122 },
			line = { 240, 240, 232 }, goal = { 26, 28, 32 }, ball = { 255, 255, 250 },
		},
		stripe = { angle = 90, spacing = 37, width = 2.4 }, -- one joint every 74 units
		teamOverrides = nil,
		decor = {
			-- hopscotch (chalk) in the lower-left corner
			{ kind = "rect", x = -250, y = -120, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -250, y = -98, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -261, y = -76, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -239, y = -76, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -250, y = -54, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -261, y = -32, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			{ kind = "rect", x = -239, y = -32, w = 20, h = 20, stroke = { 240, 240, 232 }, strokeW = 1.4, alpha = 0.5 },
			-- puddles
			{ kind = "circle", x = 210, y = 70, r = 17, fill = { 140, 168, 196 }, alpha = 0.28 },
			{ kind = "circle", x = -120, y = 112, r = 13, fill = { 140, 168, 196 }, alpha = 0.26 },
			-- fence rails and posts, top and bottom
			{ kind = "line", x1 = -370, y1 = 190, x2 = 370, y2 = 190, w = 1.6, color = { 150, 154, 160 }, alpha = 0.8 },
			{ kind = "line", x1 = -370, y1 = -190, x2 = 370, y2 = -190, w = 1.6, color = { 150, 154, 160 }, alpha = 0.8 },
			-- street lamps in the corners (glow + bulb)
			{ kind = "circle", x = -392, y = 186, r = 18, fill = { 255, 224, 120 }, alpha = 0.14 },
			{ kind = "circle", x = 392, y = 186, r = 18, fill = { 255, 224, 120 }, alpha = 0.14 },
			{ kind = "circle", x = -392, y = -186, r = 18, fill = { 255, 224, 120 }, alpha = 0.14 },
			{ kind = "circle", x = 392, y = -186, r = 18, fill = { 255, 224, 120 }, alpha = 0.14 },
			{ kind = "circle", x = -392, y = 186, r = 5, fill = { 255, 232, 150 }, alpha = 0.95 },
			{ kind = "circle", x = 392, y = 186, r = 5, fill = { 255, 232, 150 }, alpha = 0.95 },
			{ kind = "circle", x = -392, y = -186, r = 5, fill = { 255, 232, 150 }, alpha = 0.95 },
			{ kind = "circle", x = 392, y = -186, r = 5, fill = { 255, 232, 150 }, alpha = 0.95 },
			-- graffiti blocks on the side walls (above and below the goals)
			{ kind = "rect", x = -410, y = 115, w = 16, h = 70, fill = { 214, 86, 120 }, alpha = 0.5 },
			{ kind = "rect", x = -410, y = -115, w = 16, h = 70, fill = { 96, 196, 206 }, alpha = 0.5 },
			{ kind = "rect", x = 410, y = 115, w = 16, h = 70, fill = { 96, 196, 206 }, alpha = 0.5 },
			{ kind = "rect", x = 410, y = -115, w = 16, h = 70, fill = { 244, 196, 70 }, alpha = 0.5 },
		},
		ambient = nil,
	},

	-- Golden-olive grass, earth around, scattered leaves, tree canopies in the corners, falling leaves.
	otono = {
		name = "Otoño",
		enabled = true,
		palette = {
			outerGrass = { 92, 62, 38 }, grass = { 136, 134, 70 },
			stripeA = { 146, 142, 76 }, stripeB = { 126, 124, 64 },
			line = { 246, 236, 204 }, goal = { 56, 36, 22 }, ball = { 255, 252, 240 },
		},
		stripe = nil, -- the classic mowing pattern
		teamOverrides = {
			redBlue = { red = { 208, 60, 48 } },
		},
		decor = {
			-- tree canopies in the four corners (outer strip)
			{ kind = "circle", x = -404, y = 186, r = 26, fill = { 220, 120, 40 }, alpha = 0.55, stroke = { 120, 66, 30 }, strokeW = 1.6 },
			{ kind = "circle", x = 404, y = 186, r = 26, fill = { 232, 176, 52 }, alpha = 0.55, stroke = { 120, 80, 30 }, strokeW = 1.6 },
			{ kind = "circle", x = -404, y = -186, r = 26, fill = { 192, 62, 40 }, alpha = 0.55, stroke = { 100, 40, 28 }, strokeW = 1.6 },
			{ kind = "circle", x = 404, y = -186, r = 26, fill = { 220, 120, 40 }, alpha = 0.55, stroke = { 120, 66, 30 }, strokeW = 1.6 },
			-- scattered leaves near the edges (low opacity, away from the centre)
			{ kind = "circle", x = -330, y = 150, r = 4, fill = { 222, 122, 40 }, alpha = 0.6 },
			{ kind = "circle", x = -305, y = 160, r = 3, fill = { 192, 62, 40 }, alpha = 0.6 },
			{ kind = "circle", x = -200, y = 158, r = 4, fill = { 232, 184, 52 }, alpha = 0.6 },
			{ kind = "circle", x = -110, y = 150, r = 3, fill = { 222, 122, 40 }, alpha = 0.6 },
			{ kind = "circle", x = 90, y = 160, r = 4, fill = { 192, 62, 40 }, alpha = 0.6 },
			{ kind = "circle", x = 210, y = 152, r = 3, fill = { 232, 184, 52 }, alpha = 0.6 },
			{ kind = "circle", x = 320, y = 158, r = 4, fill = { 222, 122, 40 }, alpha = 0.6 },
			{ kind = "circle", x = -340, y = -150, r = 4, fill = { 232, 184, 52 }, alpha = 0.6 },
			{ kind = "circle", x = -250, y = -158, r = 3, fill = { 192, 62, 40 }, alpha = 0.6 },
			{ kind = "circle", x = -90, y = -152, r = 4, fill = { 222, 122, 40 }, alpha = 0.6 },
			{ kind = "circle", x = 130, y = -160, r = 3, fill = { 232, 184, 52 }, alpha = 0.6 },
			{ kind = "circle", x = 260, y = -150, r = 4, fill = { 192, 62, 40 }, alpha = 0.6 },
			{ kind = "circle", x = 335, y = -158, r = 3, fill = { 222, 122, 40 }, alpha = 0.6 },
			{ kind = "circle", x = -350, y = 40, r = 3, fill = { 222, 122, 40 }, alpha = 0.55 },
			{ kind = "circle", x = 352, y = -30, r = 3, fill = { 232, 184, 52 }, alpha = 0.55 },
		},
		ambient = {
			shape = "rect", count = 14,
			colors = { { 222, 122, 40 }, { 192, 62, 40 }, { 232, 184, 52 } }, size = { 5, 8 },
			speedX = { -6, 8 }, speedY = { -18, -10 }, sway = 14, spin = { -120, 120 }, alpha = 0.85,
		},
		ambientSound = nil, -- reserved: rustling leaves
	},

	-- DISABLED (complex): medium ice so the white team stays readable, orange ball, snow banks and pines, snowfall.
	nieve = {
		name = "Nieve",
		enabled = false,
		palette = {
			outerGrass = { 120, 150, 176 }, grass = { 176, 204, 226 },
			stripeA = { 186, 212, 232 }, stripeB = { 168, 196, 220 },
			line = { 72, 116, 160 }, goal = { 22, 34, 54 }, ball = { 255, 150, 38 },
		},
		stripe = nil,
		teamOverrides = {
			blackWhite = { blue = { 255, 255, 255 } },
		},
		decor = {
			{ kind = "circle", x = -300, y = 190, r = 18, fill = { 246, 250, 255 }, alpha = 0.9 },
			{ kind = "circle", x = -250, y = 192, r = 14, fill = { 246, 250, 255 }, alpha = 0.9 },
			{ kind = "circle", x = 60, y = 190, r = 20, fill = { 246, 250, 255 }, alpha = 0.9 },
			{ kind = "circle", x = 280, y = 192, r = 15, fill = { 246, 250, 255 }, alpha = 0.9 },
			{ kind = "circle", x = -120, y = -190, r = 19, fill = { 246, 250, 255 }, alpha = 0.9 },
			{ kind = "circle", x = 200, y = -192, r = 15, fill = { 246, 250, 255 }, alpha = 0.9 },
			-- pines in the corners (dark canopy with a lighter heart)
			{ kind = "circle", x = -404, y = 186, r = 20, fill = { 40, 84, 70 }, alpha = 0.9 },
			{ kind = "circle", x = -404, y = 186, r = 10, fill = { 70, 120, 100 }, alpha = 0.9 },
			{ kind = "circle", x = 404, y = -186, r = 20, fill = { 40, 84, 70 }, alpha = 0.9 },
			{ kind = "circle", x = 404, y = -186, r = 10, fill = { 70, 120, 100 }, alpha = 0.9 },
			-- ice cracks
			{ kind = "line", x1 = -180, y1 = 40, x2 = -140, y2 = 10, w = 1.2, color = { 240, 248, 255 }, alpha = 0.5 },
			{ kind = "line", x1 = 140, y1 = -60, x2 = 190, y2 = -90, w = 1.2, color = { 240, 248, 255 }, alpha = 0.5 },
		},
		ambient = {
			shape = "circle", count = 26, colors = { { 255, 255, 255 } }, size = { 2, 4 },
			speedX = { -4, 4 }, speedY = { -14, -8 }, sway = 6, alpha = 0.75,
		},
		ambientSound = nil, -- reserved: cold wind
	},

	-- DISABLED (complex): ash ground with lava cracks (the stripes), amber lines, ember-orange outlines.
	volcan = {
		name = "Volcán",
		enabled = false,
		palette = {
			outerGrass = { 28, 16, 16 }, grass = { 84, 76, 78 },
			stripeA = { 250, 120, 40 }, stripeB = { 84, 76, 78 }, -- stripeB = ground: only the cracks show
			line = { 246, 196, 120 }, goal = { 255, 110, 40 }, ball = { 255, 246, 226 },
		},
		stripe = { angle = -35, spacing = 45, width = 3.2 },
		teamOverrides = {
			redBlue = { red = { 226, 70, 92 } },
		},
		decor = {
			{ kind = "circle", x = -404, y = 186, r = 22, fill = { 40, 32, 34 }, alpha = 1, stroke = { 250, 120, 40 }, strokeW = 2 },
			{ kind = "circle", x = 404, y = -186, r = 22, fill = { 40, 32, 34 }, alpha = 1, stroke = { 250, 120, 40 }, strokeW = 2 },
			{ kind = "circle", x = 404, y = 186, r = 16, fill = { 40, 32, 34 }, alpha = 1 },
			{ kind = "circle", x = -404, y = -186, r = 16, fill = { 40, 32, 34 }, alpha = 1 },
			-- lava pools in the outer strips
			{ kind = "circle", x = -260, y = 190, r = 12, fill = { 255, 120, 40 }, alpha = 0.7 },
			{ kind = "circle", x = 220, y = -190, r = 14, fill = { 255, 120, 40 }, alpha = 0.7 },
			{ kind = "circle", x = 60, y = 192, r = 9, fill = { 255, 150, 60 }, alpha = 0.7 },
		},
		ambient = {
			shape = "circle", count = 18, colors = { { 255, 150, 50 }, { 255, 210, 90 } }, size = { 2, 4 },
			speedX = { -6, 6 }, speedY = { 14, 26 }, sway = 8, alpha = 0.8,
		},
		ambientSound = nil, -- reserved: rumble
	},
}
Scene.MapThemes = MapThemes

-- Palette snapshot of the classic look (taken at load time, before any theme touches it).
local DefaultPalette: any = {}
for _, paletteKey in ipairs(MAP_PALETTE_KEYS) do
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

-- Apply a map to a scene: palette, stripe pattern, decor, particles and team-colour corrections.
-- Unknown ids fall back to "normal". The first time, the scene gets its own copy of the palette
-- (Scene.Palette is shared with menus and previews, which must keep the classic look).
function Scene.applyMapTheme(scene: SceneData, mapId: string?)
	assert(scene and scene.palette, "scene palette is required")
	local id = Scene.isMap(mapId) and (mapId :: string) or "normal"
	local theme = MapThemes[id]
	if scene.palette == Scene.Palette then
		scene.palette = clonePalette(Scene.Palette)
	end
	local palette: any = scene.palette
	local overrides = theme.palette or {}
	for _, paletteKey in ipairs(MAP_PALETTE_KEYS) do
		local rgb = overrides[paletteKey] or DefaultPalette[paletteKey]
		palette[paletteKey] = { rgb[1], rgb[2], rgb[3] }
	end

	local spec = theme.stripe or DEFAULT_STRIPE
	scene.stripes = makeStripes(scene.grass, spec.angle, spec.spacing, spec.width)
	scene.stripeVersion = (scene.stripeVersion or 0) + 1

	scene.map = {
		id = id,
		name = theme.name,
		decor = theme.decor or {},
		ambient = theme.ambient,
		ambientSound = theme.ambientSound,
		teamOverrides = theme.teamOverrides,
	}
	-- Team colours (and this map's corrections) are re-applied on top.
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
