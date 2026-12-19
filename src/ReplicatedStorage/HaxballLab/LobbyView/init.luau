-- Draws the 2D lobby with plain GUI frames (no Parts, no TweenService): a compact football-training plaza
-- seen from above on a warm wooden floor, with a practice court, a treadmill, a player statue and a bench.
-- Everything lives in one room (LobbyWorld.Room) and is placed with scale coordinates inside it, so the room is
-- built once and never re-laid out. Only View.HEIGHT world units are visible vertically and the
-- camera follows the local disc. `ui` is injectable so the whole view runs headless in tests.
--
-- The JUGAR button and the treadmill controls are not drawn here (see LobbyHud); this view only draws the world.
local View = {}
View.__index = View

-- Layout constants come from LobbyWorld, injected by View.new (tests have no `script.Parent`).
local LobbyWorld, ROOM, WIDTH, HEIGHT, COURT, BELT
local function configure(world)
	LobbyWorld = world
	ROOM, COURT, BELT = world.Room, world.Court, world.Belt
	WIDTH, HEIGHT = ROOM.halfWidth * 2, ROOM.halfHeight * 2
end

-- Same look as the match for the court, discs and ball: dark rim, pale pitch lines, the stadium's own greens.
local PITCH = {
	stripeA = { 123, 164, 108 },
	stripeB = { 112, 156, 93 },
	line = { 199, 235, 187 },
	rim = { 5, 8, 3 },
	post = { 249, 198, 205 },
	ball = { 255, 255, 255 },
	red = { 217, 99, 89 },
	blue = { 89, 130, 221 },
	ink = { 45, 57, 43 },
}
-- The plaza around it: a darker training turf, slate walls with advertising boards, grey rubber for the treadmill.
local PLAZA = {
	woodA = { 181, 139, 91 },
	woodB = { 172, 130, 84 },
	seam = { 128, 92, 58 },
	marking = { 104, 72, 44 },
	wall = { 50, 56, 64 },
	wallTrim = { 110, 76, 48 },
	shadow = { 18, 28, 20 },
	mat = { 52, 56, 62 },
	belt = { 33, 36, 42 },
	beltBar = { 116, 124, 136 },
	rail = { 168, 174, 182 },
	ledOff = { 54, 60, 66 },
	ledLow = { 108, 214, 120 },
	ledMid = { 238, 206, 90 },
	ledHigh = { 232, 98, 84 },
	pedestal = { 150, 154, 160 },
	gold = { 232, 190, 70 },
	cone = { 238, 126, 38 },
	wood = { 150, 108, 70 },
	glass = { 190, 220, 232 },
	paper = { 238, 240, 232 },
}
local DISC_FILL = { 200, 205, 196 } -- nobody is on a team yet

-- World units visible from top to bottom of the screen: a bit tighter than the old waiting room (229 was
-- the whole pitch), so discs read well while the room still feels like one place.
View.HEIGHT = 320
local CAMERA_EASE = 7 -- higher follows the player more tightly
local CAMERA_SETTLE_PIXELS = 0.25 -- closer than this to the target the camera stops easing
local GOAL_FLASH_SECONDS = 1.2
-- Belt stripes: spacing in world units and how many world units per second each belt level scrolls.
local STRIPE_SPACING = 34
local STRIPE_SPEED_PER_LEVEL = 13

local function defaultUI()
	return {
		new = function(className)
			return Instance.new(className)
		end,
		color = function(r, g, b)
			return Color3.fromRGB(r, g, b)
		end,
		offset = function(x, y)
			return UDim2.fromOffset(x, y)
		end,
		scale = function(x, y)
			return UDim2.fromScale(x, y)
		end,
		vector = function(x, y)
			return Vector2.new(x, y)
		end,
		udim = function(scale, offset)
			return UDim.new(scale, offset)
		end,
		circleCorner = UDim.new(1, 0),
		strokeBorder = Enum.ApplyStrokeMode.Border,
		boldFont = Enum.Font.GothamBold,
		siblingZIndex = Enum.ZIndexBehavior.Sibling,
	}
end

-- World units (y up, origin at the room centre) to fractions of the room (y down).
local function fx(x)
	return (x + ROOM.halfWidth) / WIDTH
end
local function fy(y)
	return (ROOM.halfHeight - y) / HEIGHT
end

local function rgb(ui, c)
	return ui.color(c[1], c[2], c[3])
end

local function create(ui, className, parent, properties)
	local object = ui.new(className)
	for key, value in pairs(properties or {}) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

-- Axis-aligned rectangle given in world units.
local function rect(ui, parent, name, minX, minY, maxX, maxY, color, z, options)
	options = options or {}
	local frame = create(ui, "Frame", parent, {
		Name = name,
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(fx(minX), fy(maxY)),
		Size = ui.scale((maxX - minX) / WIDTH, (maxY - minY) / HEIGHT),
		BackgroundColor3 = rgb(ui, color),
		BackgroundTransparency = options.transparency or 0,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	if options.corner then
		create(ui, "UICorner", frame, { CornerRadius = ui.udim(options.corner, 0) })
	end
	if options.stroke then
		create(ui, "UIStroke", frame, {
			Color = rgb(ui, options.stroke),
			Thickness = options.strokeWidth or 2,
			ApplyStrokeMode = ui.strokeBorder,
		})
	end
	return frame
end

-- Circle centred on a world point with a world-unit radius. Without a colour it is just an outline.
local function disc(ui, parent, name, x, y, radius, color, z, options)
	options = options or {}
	local frame = create(ui, "Frame", parent, {
		Name = name,
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(fx(x), fy(y)),
		Size = ui.scale(radius * 2 / WIDTH, radius * 2 / HEIGHT),
		BackgroundColor3 = rgb(ui, color or { 0, 0, 0 }),
		BackgroundTransparency = color and (options.transparency or 0) or 1,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	create(ui, "UICorner", frame, { CornerRadius = ui.circleCorner })
	if options.stroke then
		create(ui, "UIStroke", frame, {
			Color = rgb(ui, options.stroke),
			Thickness = options.strokeWidth or 2,
			Transparency = options.strokeTransparency or 0,
			ApplyStrokeMode = ui.strokeBorder,
		})
	end
	return frame
end

-- Text with no background, placed in a world-unit box.
local function text(ui, parent, name, content, minX, minY, maxX, maxY, color, z, strokeColor)
	return create(ui, "TextLabel", parent, {
		Name = name,
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(fx(minX), fy(maxY)),
		Size = ui.scale((maxX - minX) / WIDTH, (maxY - minY) / HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = content,
		TextColor3 = rgb(ui, color),
		TextStrokeColor3 = rgb(ui, strokeColor or { 20, 22, 40 }),
		TextStrokeTransparency = 0.25,
		TextScaled = true,
		Font = ui.boldFont,
		ZIndex = z,
	})
end

-- A sign: a filled box with centred text (one instance, no children).
local function board(ui, parent, name, content, minX, minY, maxX, maxY, fill, ink, z, options)
	options = options or {}
	local label = create(ui, "TextLabel", parent, {
		Name = name,
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(fx(minX), fy(maxY)),
		Size = ui.scale((maxX - minX) / WIDTH, (maxY - minY) / HEIGHT),
		BackgroundColor3 = rgb(ui, fill),
		BackgroundTransparency = options.transparency or 0,
		BorderSizePixel = 0,
		Text = content,
		TextColor3 = rgb(ui, ink),
		TextScaled = true,
		Font = ui.boldFont,
		ZIndex = z,
	})
	if options.corner then
		create(ui, "UICorner", label, { CornerRadius = ui.udim(options.corner, 0) })
	end
	return label
end

-- Static scenery ----------------------------------------------------------------------------------------

-- Warm wooden floor, as in the old waiting room: long boards in two tones with thin seams and staggered joints.
local function jitter(n)
	return ((n * 7919) % 97) / 97
end

local function buildFloor(ui, room)
	local walk = LobbyWorld.Walk
	local top, bottom = walk.maxY, -ROOM.halfHeight
	rect(ui, room, "LobbyFloor", -ROOM.halfWidth, bottom, ROOM.halfWidth, ROOM.halfHeight, PLAZA.woodA, 1)
	local rows = 11
	local rowHeight = (top - bottom) / rows
	for row = 0, rows - 1 do
		local rowTop = top - row * rowHeight
		if row % 2 == 1 then
			rect(ui, room, "Board" .. row, -ROOM.halfWidth, rowTop - rowHeight, ROOM.halfWidth, rowTop, PLAZA.woodB, 1)
		end
		rect(ui, room, "Seam" .. row, -ROOM.halfWidth, rowTop - 0.7, ROOM.halfWidth, rowTop, PLAZA.seam, 1, { transparency = 0.45 })
		for joint = 1, 2 do
			local x = -ROOM.halfWidth + (joint - 1 + jitter(row * 3 + joint)) * (WIDTH / 2)
			rect(ui, room, "Joint" .. row .. "_" .. joint, x, rowTop - rowHeight, x + 0.7, rowTop, PLAZA.seam, 1, { transparency = 0.5 })
		end
	end
end

-- Slate walls around the walkable floor with a wooden trim line.
local function buildBorder(ui, room)
	local walk = LobbyWorld.Walk
	local hw, hh = ROOM.halfWidth, ROOM.halfHeight
	rect(ui, room, "WallTop", -hw, walk.maxY, hw, hh, PLAZA.wall, 5)
	rect(ui, room, "WallBottom", -hw, -hh, hw, walk.minY, PLAZA.wall, 5)
	rect(ui, room, "WallLeft", -hw, walk.minY, walk.minX, walk.maxY, PLAZA.wall, 5)
	rect(ui, room, "WallRight", walk.maxX, walk.minY, hw, walk.maxY, PLAZA.wall, 5)
	rect(ui, room, "TrimTop", walk.minX, walk.maxY - 3, walk.maxX, walk.maxY, PLAZA.wallTrim, 6, { transparency = 0.4 })
	rect(ui, room, "TrimBottom", walk.minX, walk.minY, walk.maxX, walk.minY + 3, PLAZA.wallTrim, 6, { transparency = 0.4 })
	rect(ui, room, "TrimLeft", walk.minX, walk.minY, walk.minX + 3, walk.maxY, PLAZA.wallTrim, 6, { transparency = 0.4 })
	rect(ui, room, "TrimRight", walk.maxX - 3, walk.minY, walk.maxX, walk.maxY, PLAZA.wallTrim, 6, { transparency = 0.4 })
end

local function buildCourt(ui, room)
	local c = COURT
	rect(ui, room, "PracticeCourt", c.minX, c.minY, c.maxX, c.maxY, PITCH.stripeB, 10)
	local stripes = 10
	local stripeWidth = (c.maxX - c.minX) / stripes
	for index = 0, stripes - 1, 2 do
		rect(ui, room, "Stripe" .. index, c.minX + index * stripeWidth, c.minY, c.minX + (index + 1) * stripeWidth, c.maxY, PITCH.stripeA, 10)
	end

	local mouthTop, mouthBottom = c.centerY + c.goalHalfHeight, c.centerY - c.goalHalfHeight
	local line = PITCH.line
	local function hline(name, x1, x2, y, thick)
		return rect(ui, room, name, x1, y - thick / 2, x2, y + thick / 2, line, 12)
	end
	local function vline(name, x, y1, y2, thick)
		return rect(ui, room, name, x - thick / 2, y1, x + thick / 2, y2, line, 12)
	end
	hline("LineTop", c.minX, c.maxX, c.maxY - 1, 2)
	hline("LineBottom", c.minX, c.maxX, c.minY + 1, 2)
	vline("LineLeftUpper", c.minX + 1, mouthTop, c.maxY, 2)
	vline("LineLeftLower", c.minX + 1, c.minY, mouthBottom, 2)
	vline("LineRightUpper", c.maxX - 1, mouthTop, c.maxY, 2)
	vline("LineRightLower", c.maxX - 1, c.minY, mouthBottom, 2)
	vline("LineHalf", c.centerX, c.minY, c.maxY, 1.6)
	disc(ui, room, "CenterCircle", c.centerX, c.centerY, 36, nil, 12, { stroke = line, strokeWidth = 1.6 })

	-- Goal pockets: faint team-coloured floor, a net outline and the two posts (as in the match).
	local nets = {}
	for _, side in ipairs({ -1, 1 }) do
		local tag = side < 0 and "L" or "R"
		local edge = side < 0 and c.minX or c.maxX
		local back = edge + side * c.goalDepth
		local minX, maxX = math.min(edge, back), math.max(edge, back)
		local team = side < 0 and PITCH.red or PITCH.blue
		nets[side < 0 and "red" or "blue"] = rect(ui, room, "Goal" .. tag, minX, mouthBottom, maxX, mouthTop, team, 11, { transparency = 0.72 })
		hline("GoalFrameTop" .. tag, minX, maxX, mouthTop, 1.6)
		hline("GoalFrameBottom" .. tag, minX, maxX, mouthBottom, 1.6)
		vline("GoalFrameBack" .. tag, back, mouthBottom, mouthTop, 1.6)
		disc(ui, room, "PostTop" .. tag, edge, mouthTop, 4, PITCH.post, 13, { stroke = PITCH.rim, strokeWidth = 1.6 })
		disc(ui, room, "PostBottom" .. tag, edge, mouthBottom, 4, PITCH.post, 13, { stroke = PITCH.rim, strokeWidth = 1.6 })
	end
	return nets
end

-- The treadmill: a grey frame with a roller at each end, a belt whose bars scroll with the level, side rails
-- and a small console above with ten LEDs.
local function buildTreadmill(ui, room)
	local b = BELT
	local belt = {}
	rect(ui, room, "TreadmillShadow", b.minX - 6, b.minY - 14, b.maxX + 10, b.maxY - 4, PLAZA.shadow, 6, { transparency = 0.7, corner = 0.12 })
	rect(ui, room, "TreadmillMat", b.minX - 10, b.minY - 8, b.maxX + 10, b.maxY + 8, PLAZA.mat, 7, { corner = 0.12 })
	belt.surface = rect(ui, room, "TreadmillBelt", b.minX, b.minY, b.maxX, b.maxY, PLAZA.belt, 8)
	belt.surface.ClipsDescendants = true
	local length = b.maxX - b.minX
	local count = math.ceil(length / STRIPE_SPACING) + 1
	belt.bars = {}
	-- The belt is marked with ">" arrows that travel towards the open rear: it only goes one way.
	for index = 1, count do
		belt.bars[index] = create(ui, "TextLabel", belt.surface, {
			Name = "BeltBar" .. index,
			AnchorPoint = ui.vector(0, 0),
			Size = ui.scale(STRIPE_SPACING / length, 1),
			Position = ui.scale(0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = ">",
			TextColor3 = rgb(ui, PLAZA.beltBar),
			TextTransparency = 0.15,
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 9,
		})
	end
	belt.length = length
	belt.phase = 0
	rect(ui, room, "TreadmillRollerL", b.minX - 4, b.minY - 2, b.minX + 8, b.maxY + 2, PLAZA.rail, 10, { corner = 0.5 })
	rect(ui, room, "TreadmillRollerR", b.maxX - 8, b.minY - 2, b.maxX + 4, b.maxY + 2, PLAZA.rail, 10, { corner = 0.5 })
	rect(ui, room, "TreadmillRailTop", b.minX - 10, b.maxY, b.maxX + 10, b.maxY + 6, PLAZA.rail, 9, { corner = 0.5 })
	rect(ui, room, "TreadmillRailBottom", b.minX - 10, b.minY - 6, b.maxX + 10, b.minY, PLAZA.rail, 9, { corner = 0.5 })
	-- Closed front against the wall: the housing the runner faces. The open end is the rear, marked on the floor.
	rect(ui, room, "TreadmillFront", b.minX - 12, b.minY - 6, b.minX, b.maxY + 6, PLAZA.wall, 10, { corner = 0.25, stroke = PLAZA.rail, strokeWidth = 1.2 })
	text(ui, room, "TreadmillEntrance", "ENTRADA <<", b.maxX - 56, b.minY - 28, b.maxX + 4, b.minY - 16, PLAZA.marking, 3, PLAZA.woodA).TextTransparency = 0.1

	-- Small console above the belt: the level and ten LEDs (green, yellow, red). The keys are only shown to
	-- whoever is on the belt.
	local signMinX, signMaxX = b.minX, b.maxX
	local signMinY, signMaxY = b.maxY + 14, b.maxY + 42
	rect(ui, room, "TreadmillSign", signMinX, signMinY, signMaxX, signMaxY, PLAZA.wall, 8, { corner = 0.14, stroke = PLAZA.rail, strokeWidth = 1.2 })
	belt.levelLabel = text(ui, room, "TreadmillLevel", "NIVEL 1/" .. b.levels, signMinX + 8, signMaxY - 14, signMaxX - 8, signMaxY - 3, PLAZA.ledLow, 9, PLAZA.wall)
	belt.leds = {}
	local ledWidth = (signMaxX - signMinX - 16 - (b.levels - 1) * 3) / b.levels
	for level = 1, b.levels do
		local x = signMinX + 8 + (level - 1) * (ledWidth + 3)
		belt.leds[level] = rect(ui, room, "TreadmillLed" .. level, x, signMinY + 4, x + ledWidth, signMinY + 12, PLAZA.ledOff, 9, { corner = 0.25 })
	end
	belt.keys = board(ui, room, "TreadmillKeys", "E: MAS RAPIDO   Q: MAS LENTO", signMinX + 20, signMaxY + 5, signMaxX - 20, signMaxY + 19, PLAZA.wall, { 226, 230, 222 }, 9, { corner = 0.3 })
	belt.keys.Visible = false
	return belt
end

-- Two national-team football statues on individual pedestals. The room is drawn from above,
-- so each figure uses a compact, front-facing kit silhouette with its shirt colours and number.
local STATUE_KIT = {
	ronaldo = {
		shirt = { 185, 34, 47 },
		accent = { 0, 105, 69 },
		number = { 255, 255, 244 },
		numberStroke = { 95, 20, 29 },
	},
	messi = {
		shirt = { 247, 247, 239 },
		accent = { 111, 174, 220 },
		number = { 31, 53, 89 },
		numberStroke = { 220, 232, 239 },
	},
}

-- Each statue is a player-style disc mounted on a small plinth. No portrait, face or name:
-- only the national shirt pattern and a large readable shirt number.
local function buildFootballStatue(ui, room, obstacle)
	local x, y, r = obstacle.x, obstacle.y, obstacle.radius
	local kit = STATUE_KIT[obstacle.player]
	if not kit then return end
	local prefix = obstacle.player == "ronaldo" and "RonaldoStatue" or "MessiStatue"

	-- Display base and gold ring remain the same size as the original lobby statue.
	disc(ui, room, prefix .. "Shadow", x + 3, y - 4, r, PLAZA.shadow, 14, { transparency = 0.68 })
	disc(ui, room, prefix .. "Pedestal", x, y, r, PLAZA.pedestal, 15, { stroke = PITCH.rim, strokeWidth = 2 })
	disc(ui, room, prefix .. "Ring", x, y, r - 5, nil, 16, { stroke = PLAZA.gold, strokeWidth = 1.4 })

	-- Round shirt disc, with clipping so the kit stripes stay inside its circular silhouette.
	local discRadius = 12.5
	local shirtDisc = create(ui, "Frame", room, {
		Name = prefix .. "Disc",
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(fx(x), fy(y)),
		Size = ui.scale(discRadius * 2 / WIDTH, discRadius * 2 / HEIGHT),
		BackgroundColor3 = rgb(ui, kit.shirt),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 18,
	})
	create(ui, "UICorner", shirtDisc, { CornerRadius = ui.circleCorner })
	create(ui, "UIStroke", shirtDisc, {
		Color = rgb(ui, PITCH.rim),
		Thickness = 1.8,
		ApplyStrokeMode = ui.strokeBorder,
	})

	-- Keep all shirt markings inside a shared inset pattern area. This avoids the strips
	-- touching the circular rim, and gives both jerseys the same visual alignment grid.
	local pattern = create(ui, "Frame", shirtDisc, {
		Name = prefix .. "ShirtPattern",
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(0.14, 0.14),
		Size = ui.scale(0.72, 0.72),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 19,
	})
	create(ui, "UICorner", pattern, { CornerRadius = ui.circleCorner })

	if obstacle.player == "ronaldo" then
		-- Portugal: a straight green side panel, inset evenly from top and bottom.
		create(ui, "Frame", pattern, {
			Name = prefix .. "ShirtAccent",
			AnchorPoint = ui.vector(0, 0),
			Position = ui.scale(0.12, 0.10),
			Size = ui.scale(0.22, 0.80),
			BackgroundColor3 = rgb(ui, kit.accent),
			BorderSizePixel = 0,
			ZIndex = 20,
		})
	else
		-- Argentina: the two sky-blue stripes are mirrored around the exact centre line.
		for index, xOffset in ipairs({ 0.20, 0.68 }) do
			create(ui, "Frame", pattern, {
				Name = prefix .. "ShirtStripe" .. index,
				AnchorPoint = ui.vector(0, 0),
				Position = ui.scale(xOffset, 0.10),
				Size = ui.scale(0.12, 0.80),
				BackgroundColor3 = rgb(ui, kit.accent),
				BorderSizePixel = 0,
				ZIndex = 20,
			})
		end
	end

	-- Both shirts share a collar centred on x=0.5 and kept clear of the outer edge.
	create(ui, "Frame", pattern, {
		Name = prefix .. "Collar",
		AnchorPoint = ui.vector(0.5, 0),
		Position = ui.scale(0.5, 0.06),
		Size = ui.scale(0.24, 0.12),
		BackgroundColor3 = rgb(ui, obstacle.player == "ronaldo" and kit.accent or { 32, 56, 94 }),
		BorderSizePixel = 0,
		ZIndex = 21,
	})

	create(ui, "TextLabel", shirtDisc, {
		Name = prefix .. "Number",
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(0.5, 0.56),
		Size = ui.scale(0.78, 0.68),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = tostring(obstacle.jersey),
		TextColor3 = rgb(ui, kit.number),
		TextStrokeColor3 = rgb(ui, kit.numberStroke),
		TextStrokeTransparency = 0.08,
		TextScaled = true,
		Font = ui.boldFont,
		ZIndex = 22,
	})
end

local function buildProps(ui, room)
	for _, obstacle in ipairs(LobbyWorld.Obstacles) do
		if obstacle.kind == "statue" then
			buildFootballStatue(ui, room, obstacle)
		end
	end

	-- Bench with three substitutes waiting, along the bottom wall.
	rect(ui, room, "BenchSeat", -350, -196, -250, -182, PLAZA.woodB, 8, { corner = 0.3, stroke = PITCH.rim, strokeWidth = 1.2 })
	for index = 1, 3 do
		disc(ui, room, "BenchPlayer" .. index, -350 + index * 25, -189, 8, index == 2 and PITCH.blue or PITCH.red, 9, { stroke = PITCH.rim, strokeWidth = 1.2 })
	end
end

-- Moving parts ---------------------------------------------------------------------------------------------

-- Same construction as GuiStadiumRenderer's player token: team fill, dark rim, avatar and slot number.
local function buildPlayers(ui, room, Art)
	local tokens = {}
	for slot = 1, LobbyWorld.PlayerCount do
		local shadow = create(ui, "Frame", room, {
			Name = "PlayerShadow" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = ui.color(18, 28, 20),
			BackgroundTransparency = 0.7,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 20,
		})
		create(ui, "UICorner", shadow, { CornerRadius = ui.circleCorner })
		local kickRing = create(ui, "Frame", room, {
			Name = "KickRing" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 21,
		})
		create(ui, "UICorner", kickRing, { CornerRadius = ui.circleCorner })
		create(ui, "UIStroke", kickRing, { Color = rgb(ui, PITCH.line), Thickness = 2, ApplyStrokeMode = ui.strokeBorder })
		local body = create(ui, "Frame", room, {
			Name = "Player" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = rgb(ui, DISC_FILL),
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 24,
		})
		create(ui, "UICorner", body, { CornerRadius = ui.circleCorner })
		local stroke = create(ui, "UIStroke", body, { Color = rgb(ui, PITCH.rim), Thickness = 2.4, ApplyStrokeMode = ui.strokeBorder })
		local avatar = create(ui, "ImageLabel", body, {
			Name = "Avatar",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.66, 0.66),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Image = "",
			ZIndex = 25,
		})
		create(ui, "UICorner", avatar, { CornerRadius = ui.circleCorner })
		local cosmetic = Art and Art.newHolder(ui, body, 27) or nil
		create(ui, "TextLabel", body, {
			Name = "Number",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.88, 0.88),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = string.format("%02d", slot),
			TextColor3 = rgb(ui, PITCH.ball),
			TextStrokeColor3 = rgb(ui, PITCH.ink),
			TextStrokeTransparency = 0.32,
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 26,
		})
		local tag = create(ui, "Frame", room, {
			Name = "NameTag" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = ui.color(24, 28, 26),
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 30,
		})
		create(ui, "UICorner", tag, { CornerRadius = ui.udim(0.3, 0) })
		local name = create(ui, "TextLabel", tag, {
			Name = "Name",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.9, 0.8),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			TextColor3 = ui.color(236, 240, 232),
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 31,
		})
		-- Emoji bubble above the disc (hidden until someone uses the GESTOS panel).
		local bubble = create(ui, "Frame", room, {
			Name = "EmoteBubble" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = ui.color(250, 246, 236),
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 34,
		})
		create(ui, "UICorner", bubble, { CornerRadius = ui.udim(0.3, 0) })
		create(ui, "UIStroke", bubble, { Color = ui.color(70, 56, 40), Thickness = 1.6, ApplyStrokeMode = ui.strokeBorder })
		local emoji = create(ui, "TextLabel", bubble, {
			Name = "Emoji",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.82, 0.82),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 35,
		})
		tokens[slot] = { bubble = bubble, emoji = emoji, emoteStart = nil, shadow = shadow, kickRing = kickRing, body = body, stroke = stroke, avatar = avatar, tag = tag, name = name, owner = nil, cosmetic = cosmetic }
	end
	return tokens
end

local function buildBall(ui, room)
	local shadow = create(ui, "Frame", room, {
		Name = "BallShadow",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = ui.color(20, 30, 20),
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
		ZIndex = 22,
	})
	create(ui, "UICorner", shadow, { CornerRadius = ui.circleCorner })
	local body = create(ui, "Frame", room, {
		Name = "Ball",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = rgb(ui, PITCH.ball),
		BorderSizePixel = 0,
		ZIndex = 27,
	})
	create(ui, "UICorner", body, { CornerRadius = ui.circleCorner })
	create(ui, "UIStroke", body, { Color = rgb(ui, PITCH.rim), Thickness = 2.2, ApplyStrokeMode = ui.strokeBorder })
	return { shadow = shadow, body = body }
end

-- Public API ---------------------------------------------------------------------------------------------------

-- Camera culling. The camera is the room frame sliding under the screen, and every slide makes the engine
-- re-position and re-draw the whole subtree (hundreds of rounded, outlined parts) even though only a fraction is
-- on screen. The static scenery is therefore listed once with its bounds (as fractions of the room) and hidden while
-- it is off screen; the moving discs and the ball are never culled.
local CULL_MARGIN = 0.03 -- of the room, so parts are shown a little before they enter the screen

local function cullEntry(frame)
	local position, size, anchor = frame.Position, frame.Size, frame.AnchorPoint
	if not (position and size and anchor) or position.X == nil or size.X == nil or type(position.X) == "number" then
		return nil -- not a scale-based UDim2 (headless fakes): leave it alone
	end
	local width, height = size.X.Scale, size.Y.Scale
	local reach = 0
	if frame.Rotation and frame.Rotation ~= 0 then
		reach = math.max(width, height) -- a rotated part can stick out of its box by up to its own length
	end
	local minX = position.X.Scale - anchor.X * width - reach
	local minY = position.Y.Scale - anchor.Y * height - reach
	return { frame = frame, minX = minX, maxX = minX + width + 2 * reach, minY = minY, maxY = minY + height + 2 * reach, shown = true }
end

local function collectCullable(room, skip)
	local list = {}
	for _, child in ipairs(room.GetChildren and room:GetChildren() or room.Children or {}) do
		if not skip[child] then
			local entry = cullEntry(child)
			if entry then
				list[#list + 1] = entry
			end
		end
	end
	return list
end

-- host: any Frame (or table in tests). options.ui, options.nameOf(userId), options.avatarOf(userId),
-- options.playerRadius, options.ballRadius, options.LobbyWorld (defaults to the sibling module),
-- options.viewHeight (world units visible vertically, defaults to View.HEIGHT),
-- options.viewSize = { X, Y } pixels to assume when the host reports no AbsoluteSize (headless tests).
function View.new(host, options)
	options = options or {}
	configure(options.LobbyWorld or require(script.Parent:WaitForChild("LobbyWorld")))
	local ui = options.ui or defaultUI()
	-- Cosmetics are optional: headless tests inject CosmeticArt, the game finds the sibling module.
	local Art = options.CosmeticArt
	if Art == nil and options.ui == nil then
		local found, module = pcall(function()
			return require(script.Parent:WaitForChild("CosmeticArt", 10))
		end)
		Art = found and module or nil
	end
	local self = setmetatable({
		ui = ui,
		nameOf = options.nameOf or function(userId)
			return "Jugador " .. tostring(userId)
		end,
		avatarOf = options.avatarOf or function(userId)
			return "rbxthumb://type=AvatarHeadShot&id=" .. tostring(math.floor(userId)) .. "&w=48&h=48"
		end,
		Art = Art,
		cosmeticOf = options.cosmeticOf or function()
			return nil
		end,
		viewHeight = math.max(60, options.viewHeight or View.HEIGHT),
		fallbackSize = options.viewSize or { X = 1280, Y = 720 },
		camX = 0, -- camera centre in world units
		camY = -90,
		cameraReady = false,
		playerRadius = options.playerRadius or 15,
		ballRadius = options.ballRadius or 10,
		localSlot = nil,
		lastGoalTick = nil,
		goalAge = math.huge,
		lastNow = nil,
		beltLevel = 1,
	}, View)

	self.container = create(ui, "Frame", host, {
		Name = "LobbyRoomView",
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(0.5, 0.5),
		Size = ui.scale(1, 1),
		BackgroundColor3 = rgb(ui, PLAZA.wall),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 1,
	})

	-- The room is a child far larger than the screen; moving it is the camera. Its size in pixels follows the
	-- container (see _moveCamera) so one world unit is always the same number of pixels in both axes.
	self.room = create(ui, "Frame", self.container, {
		Name = "LobbyRoom",
		AnchorPoint = ui.vector(0, 0),
		Position = ui.offset(0, 0),
		Size = ui.offset(WIDTH, HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	})

	buildFloor(ui, self.room)
	buildBorder(ui, self.room)
	buildProps(ui, self.room)
	self.nets = buildCourt(ui, self.room)
	self.belt = buildTreadmill(ui, self.room)
	-- Everything built so far is static scenery, except the console hint that render() shows and hides itself.
	self.cullable = collectCullable(self.room, { [self.belt.keys] = true })
	self.players = buildPlayers(ui, self.room, Art)
	self.ball = buildBall(ui, self.room)
	-- options.onSelect(userId): selecting somebody else's disc twice opens their profile.
	self.onSelect = options.onSelect
	if self.onSelect then
		self:_buildSelection()
	end
	self:setBeltLevel(1)
	return self
end

-- fromX/toX/fromY/toY: the part of the room on screen, as fractions of the room.
function View:_cull(fromX, toX, fromY, toY)
	fromX, toX, fromY, toY = fromX - CULL_MARGIN, toX + CULL_MARGIN, fromY - CULL_MARGIN, toY + CULL_MARGIN
	for _, entry in ipairs(self.cullable or {}) do
		local visible = entry.maxX >= fromX and entry.minX <= toX and entry.maxY >= fromY and entry.minY <= toY
		if visible ~= entry.shown then
			entry.shown = visible
			entry.frame.Visible = visible
		end
	end
end

-- Treadmill level 1..Belt.levels: lights the LEDs and speeds up the scrolling bars.
function View:setBeltLevel(level)
	level = LobbyWorld.clampBeltLevel(level)
	self.beltLevel = level
	local ui = self.ui
	local belt = self.belt
	for index, led in ipairs(belt.leds) do
		local tone = index <= 4 and PLAZA.ledLow or (index <= 7 and PLAZA.ledMid or PLAZA.ledHigh)
		led.BackgroundColor3 = rgb(ui, index <= level and tone or PLAZA.ledOff)
	end
	belt.levelLabel.Text = "NIVEL " .. level .. "/" .. BELT.levels
	local tone = level <= 4 and PLAZA.ledLow or (level <= 7 and PLAZA.ledMid or PLAZA.ledHigh)
	belt.levelLabel.TextColor3 = rgb(ui, tone)
end

function View:setLocalSlot(slot)
	self.localSlot = slot
end

local function place(frame, ui, x, y, width, height)
	frame.Position = ui.scale(fx(x), fy(y))
	frame.Size = ui.scale(width / WIDTH, height / HEIGHT)
end

-- Seconds the first selection waits for the second one.
View.SelectSeconds = 4

function View:_buildSelection()
	local ui = self.ui
	self.hits = {}
	for slot = 1, #self.players do
		local hit = create(ui, "TextButton", self.room, {
			Name = "DiscHit_" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Selectable = true,
			Visible = false,
			ZIndex = 36,
		})
		create(ui, "UICorner", hit, { CornerRadius = ui.circleCorner })
		hit.Activated:Connect(function()
			self:select(self.players[slot].owner)
		end)
		self.hits[slot] = hit
	end
	self.highlight = create(ui, "Frame", self.room, {
		Name = "DiscSelection",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = rgb(ui, PITCH.line),
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 33,
	})
	create(ui, "UICorner", self.highlight, { CornerRadius = ui.circleCorner })
	create(ui, "UIStroke", self.highlight, { Color = rgb(ui, PITCH.line), Thickness = 3, ApplyStrokeMode = ui.strokeBorder })
	self.hint = create(ui, "TextLabel", self.room, {
		Name = "DiscSelectionHint",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = rgb(ui, PITCH.rim),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Text = "Toca otra vez para ver su perfil",
		TextColor3 = rgb(ui, PITCH.line),
		TextScaled = true,
		Font = ui.boldFont,
		Visible = false,
		ZIndex = 37,
	})
end

-- First call highlights the disc; a second one on the same player, soon enough, reports the selection.
function View:select(userId)
	if not userId then
		return
	end
	local now = self.lastNow or 0
	if self.selected == userId and now - self.selectedAt <= View.SelectSeconds then
		self.selected = nil
		self.highlight.Visible, self.hint.Visible = false, false
		self.onSelect(userId)
	else
		self.selected, self.selectedAt = userId, now
	end
end

function View:_updateSelection(frame, now)
	local ui, radius = self.ui, self.playerRadius
	if self.selected and now - self.selectedAt > View.SelectSeconds then
		self.selected = nil
	end
	local marked = nil
	for slot, hit in ipairs(self.hits) do
		local data = frame.players and frame.players[slot]
		local other = data ~= nil and data.ownerUserId ~= nil and slot ~= self.localSlot
		hit.Visible = other
		if other then
			place(hit, ui, data.x, data.y, radius * 2.8, radius * 2.8)
			if data.ownerUserId == self.selected then
				marked = data
			end
		end
	end
	self.highlight.Visible, self.hint.Visible = marked ~= nil, marked ~= nil
	if marked then
		place(self.highlight, ui, marked.x, marked.y, radius * 2.5, radius * 2.5)
		place(self.hint, ui, marked.x, marked.y + radius + 24, 170, 14)
	else
		self.selected = nil
	end
end

-- Shows one of LobbyWorld.Emotes above the disc of `userId` (if that player is in the room).
function View:showEmote(userId, index, now)
	local glyph = LobbyWorld.Emotes[index]
	if not glyph then
		return false
	end
	for _, token in ipairs(self.players) do
		if token.owner == userId then
			token.emoji.Text = glyph
			token.emoteStart = now or self.lastNow or 0
			return true
		end
	end
	return false
end

-- Keeps a bubble above its disc: pops in, stays EmoteSeconds, then fades out over the last half second.
local EMOTE_POP, EMOTE_FADE = 0.15, 0.5
local function updateEmote(self, token, data, now)
	local bubble = token.bubble
	local age = token.emoteStart and now - token.emoteStart
	local life = LobbyWorld.EmoteSeconds
	if not data or not age or age < 0 or age >= life then
		bubble.Visible = false
		token.emoteStart = nil
		return
	end
	local grow = math.min(1, 0.55 + 0.45 * age / EMOTE_POP)
	local fade = math.clamp((age - (life - EMOTE_FADE)) / EMOTE_FADE, 0, 1)
	local radius = self.playerRadius
	place(bubble, self.ui, data.x, data.y + radius + 20, 32 * grow, 28 * grow)
	bubble.BackgroundTransparency = fade
	token.emoji.TextTransparency = fade
	bubble.Visible = true
end

-- frame: { ball = {x,y}, players = { [slot] = { x, y, ownerUserId, kickHeld } }, lastGoal = { team, tick } or nil }
function View:render(frame, now)
	local ui = self.ui
	now = now or 0
	local dt = self.lastNow and math.clamp(now - self.lastNow, 0, 0.1) or 0
	self.lastNow = now

	local radius = self.playerRadius
	for slot, token in ipairs(self.players) do
		local data = frame.players and frame.players[slot]
		local owner = data and data.ownerUserId
		if not owner then
			token.body.Visible, token.shadow.Visible, token.tag.Visible, token.kickRing.Visible = false, false, false, false
			token.owner = nil
		else
			if token.owner ~= owner then
				token.owner = owner
				token.emoteStart = nil
				token.avatar.Image = self.avatarOf(owner)
				token.name.Text = tostring(self.nameOf(owner))
			end
			local isLocal = slot == self.localSlot
			place(token.body, ui, data.x, data.y, radius * 2, radius * 2)
			place(token.shadow, ui, data.x + 1.5, data.y - 3, radius * 2.05, radius * 1.6)
			place(token.kickRing, ui, data.x, data.y, radius * 2.6, radius * 2.6)
			place(token.tag, ui, data.x, data.y - radius - 9, math.min(90, 20 + #token.name.Text * 5.6), 12)
			-- You are the one with a light rim and a bright name; everyone else looks like the match discs.
			token.stroke.Color = isLocal and rgb(ui, PITCH.line) or rgb(ui, PITCH.rim)
			token.tag.BackgroundTransparency = isLocal and 0.15 or 0.4
			token.body.Visible, token.shadow.Visible, token.tag.Visible = true, true, true
			token.kickRing.Visible = data.kickHeld == true
			if token.cosmetic then
				local wearing = self.cosmeticOf(owner)
				if token.cosmeticId ~= wearing then
					token.cosmeticId = wearing
					self.Art.apply(ui, token.cosmetic, wearing, 27)
				end
			end
		end
	end
	for slot, token in ipairs(self.players) do
		updateEmote(self, token, frame.players and frame.players[slot] and token.owner and frame.players[slot] or nil, now)
	end
	if self.onSelect then
		self:_updateSelection(frame, now)
	end
	self:_moveCamera(frame, dt)
	self:_scrollBelt(dt)
	local mine = self.localSlot and frame.players and frame.players[self.localSlot]
	self.belt.keys.Visible = mine ~= nil and LobbyWorld.onBelt(mine.x, mine.y)

	local ball = frame.ball
	if ball then
		local r = self.ballRadius
		place(self.ball.body, ui, ball.x, ball.y, r * 2, r * 2)
		place(self.ball.shadow, ui, ball.x + 1.5, ball.y - r * 0.8, r * 2, r * 1.2)
	end

	-- A goal only tints the scoring net for a moment; the server publishes who scored on which side.
	local goal = frame.lastGoal
	if goal and goal.tick then
		if self.lastGoalTick == nil then
			self.lastGoalTick = goal.tick -- joined after it happened: no replay
		elseif goal.tick ~= self.lastGoalTick then
			self.lastGoalTick = goal.tick
			self.goalAge = 0
			self.goalTeam = goal.team
		end
	elseif self.lastGoalTick == nil then
		self.lastGoalTick = -1
	end
	self.goalAge += dt
	local flashing = self.goalAge < GOAL_FLASH_SECONDS and math.floor(self.goalAge * 6) % 2 == 0
	for team, net in pairs(self.nets) do
		local base = team == "red" and PITCH.red or PITCH.blue
		net.BackgroundTransparency = (flashing and team == self.goalTeam) and 0.2 or 0.72
		net.BackgroundColor3 = rgb(ui, base)
	end
end

-- The bars slide towards -x, like the belt carries a runner, at a speed that grows with the level.
function View:_scrollBelt(dt)
	local belt = self.belt
	if dt <= 0 then
		return
	end
	belt.phase = (belt.phase + STRIPE_SPEED_PER_LEVEL * self.beltLevel * dt) % STRIPE_SPACING
	local ui = self.ui
	for index, bar in ipairs(belt.bars) do
		local x = (index - 2) * STRIPE_SPACING + belt.phase
		bar.Position = ui.scale(x / belt.length, 0)
	end
end

-- Pixel size of the container: the host's real size in Roblox, a fixed fallback in headless tests.
function View:_containerSize()
	local size = self.container.AbsoluteSize
	if size and size.X and size.Y and size.X > 0 and size.Y > 0 then
		return size.X, size.Y
	end
	return self.fallbackSize.X, self.fallbackSize.Y
end

-- Keeps the local disc centred, clamped so the room's edges never leave empty space in view.
function View:_moveCamera(frame, dt)
	local ui = self.ui
	local width, height = self:_containerSize()
	local pixelsPerUnit = height / self.viewHeight
	local visibleHalfWidth = width / pixelsPerUnit / 2
	local visibleHalfHeight = self.viewHeight / 2

	local data = self.localSlot and frame.players and frame.players[self.localSlot]
	local targetX, targetY = self.camX, self.camY
	if data and data.ownerUserId then
		targetX, targetY = data.x, data.y
	end
	-- A room smaller than the screen in one direction is simply centred in it.
	local function limit(value, half, visible)
		if visible >= half then
			return 0
		end
		return math.clamp(value, -half + visible, half - visible)
	end
	targetX = limit(targetX, ROOM.halfWidth, visibleHalfWidth)
	targetY = limit(targetY, ROOM.halfHeight, visibleHalfHeight)
	if not self.cameraReady then
		self.cameraReady = true
		self.camX, self.camY = targetX, targetY
	else
		-- The exponential ease never reaches its target, so it kept nudging the room by fractions of a pixel for
		-- seconds after the disc stopped, and every nudge makes the engine re-draw the whole room. Under a quarter
		-- of a pixel the camera simply lands on the target and the room stops moving.
		local alpha = 1 - math.exp(-CAMERA_EASE * dt)
		local deltaX, deltaY = targetX - self.camX, targetY - self.camY
		if math.abs(deltaX) * pixelsPerUnit < CAMERA_SETTLE_PIXELS and math.abs(deltaY) * pixelsPerUnit < CAMERA_SETTLE_PIXELS then
			self.camX, self.camY = targetX, targetY
		else
			self.camX += deltaX * alpha
			self.camY += deltaY * alpha
		end
	end

	local roomWidth, roomHeight = WIDTH * pixelsPerUnit, HEIGHT * pixelsPerUnit
	if self.lastRoomWidth ~= roomWidth or self.lastRoomHeight ~= roomHeight then
		self.lastRoomWidth, self.lastRoomHeight = roomWidth, roomHeight
		self.room.Size = ui.offset(roomWidth, roomHeight)
	end
	-- Screen position of the room's top-left corner so that (camX, camY) sits at the middle of the container.
	-- Whole pixels: sub-pixel offsets change nothing visible but still count as a move for the engine.
	local px = math.floor(width / 2 - (self.camX + ROOM.halfWidth) * pixelsPerUnit + 0.5)
	local py = math.floor(height / 2 - (ROOM.halfHeight - self.camY) * pixelsPerUnit + 0.5)
	-- Rounding must not uncover the room's edge (a room smaller than the screen stays centred, unclamped).
	if roomWidth >= width then
		px = math.clamp(px, math.ceil(width - roomWidth), 0)
	end
	if roomHeight >= height then
		py = math.clamp(py, math.ceil(height - roomHeight), 0)
	end
	if self.lastPx ~= px or self.lastPy ~= py or self.cullWidth ~= roomWidth or self.cullHeight ~= roomHeight then
		self.lastPx, self.lastPy = px, py
		self.cullWidth, self.cullHeight = roomWidth, roomHeight
		self.room.Position = ui.offset(px, py)
		self:_cull(-px / roomWidth, (width - px) / roomWidth, -py / roomHeight, (height - py) / roomHeight)
	end
end

function View:destroy()
	if self.container and self.container.Destroy then
		self.container:Destroy()
	end
	self.container = nil
end

return View
