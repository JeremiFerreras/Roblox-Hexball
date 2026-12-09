-- Draws the 2D lobby with plain GUI frames (no Parts, no TweenService): a big football-training plaza seen
-- from above, with a practice court, a treadmill, a player statue, training cones and some decoration.
-- Everything lives in one room (LobbyWorld.Room) and is placed with scale coordinates inside it, so the room is
-- built once and never re-laid out. The room is far bigger than the screen: only View.HEIGHT world units
-- are visible vertically and the camera follows the local disc, which makes the discs large and the lobby feel
-- spacious. `ui` is injectable so the whole view runs headless in tests.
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
	turfA = { 78, 122, 84 },
	turfB = { 70, 112, 77 },
	marking = { 188, 222, 182 },
	wall = { 36, 42, 50 },
	wallTrim = { 214, 220, 212 },
	shadow = { 18, 28, 20 },
	mat = { 52, 56, 62 },
	belt = { 33, 36, 42 },
	beltBar = { 62, 67, 76 },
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

-- World units visible from top to bottom of the screen. The old waiting room showed 229; fewer units
-- on screen means bigger discs, which is the point of this lobby.
View.HEIGHT = 190
local CAMERA_EASE = 7 -- higher follows the player more tightly
local GOAL_FLASH_SECONDS = 1.2
-- Belt stripes: spacing in world units and how many world units per second each belt level scrolls.
local STRIPE_SPACING = 24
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

-- Training turf with wide mowing stripes and a big centre-circle emblem where players arrive.
local function buildFloor(ui, room)
	rect(ui, room, "LobbyFloor", -ROOM.halfWidth, -ROOM.halfHeight, ROOM.halfWidth, ROOM.halfHeight, PLAZA.turfA, 1)
	local stripeWidth = 100
	local index = 0
	for x = -ROOM.halfWidth, ROOM.halfWidth - stripeWidth, stripeWidth * 2 do
		index += 1
		rect(ui, room, "Mow" .. index, x + stripeWidth, -ROOM.halfHeight, x + stripeWidth * 2, ROOM.halfHeight, PLAZA.turfB, 1)
	end
	-- Welcome emblem under the waiting spots.
	local cx, cy = 0, -265
	disc(ui, room, "WelcomeCircle", cx, cy, 190, nil, 2, { stroke = PLAZA.marking, strokeWidth = 2.4, strokeTransparency = 0.35 })
	disc(ui, room, "WelcomeDot", cx, cy, 5, PLAZA.marking, 2, { transparency = 0.35 })

	-- Floor markings near the arrival area, so the first screen is never bare turf: an agility ladder, a
	-- shooting target and a few loose balls. They are only drawn; nothing here collides.
	for rung = 0, 9 do
		local x = 200 + rung * 18
		rect(ui, room, "LadderRung" .. (rung + 1), x, -292, x + 9, -246, PLAZA.marking, 3, { transparency = 0.3 })
	end
	rect(ui, room, "LadderSideA", 200, -294, 371, -290, PLAZA.marking, 3, { transparency = 0.3 })
	rect(ui, room, "LadderSideB", 200, -248, 371, -244, PLAZA.marking, 3, { transparency = 0.3 })
	for index, radius in ipairs({ 34, 22, 10 }) do
		disc(ui, room, "TargetRing" .. index, -330, -270, radius, nil, 3, { stroke = PLAZA.marking, strokeWidth = 2.2, strokeTransparency = 0.3 })
	end
	for index, spot in ipairs({ { -250, -330 }, { -285, -300 }, { 250, -340 } }) do
		disc(ui, room, "LooseBall" .. index, spot[1], spot[2], 9, PITCH.ball, 4, { stroke = PITCH.rim, strokeWidth = 1.4 })
	end
end

-- Dark walls around the walkable floor with a trim line and a row of advertising boards on every side.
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

	-- Advertising boards, alternating the two team colours, on the top and bottom walls.
	local slogans = { "GOL", "SIMPLE SOCCER", "JUEGA", "FUTBOL", "EQUIPO", "SIMPLE SOCCER", "GOL", "CAMPEONES" }
	local boardWidth, gap = 170, 30
	local startX = -(#slogans * boardWidth + (#slogans - 1) * gap) / 2
	for index, slogan in ipairs(slogans) do
		local x = startX + (index - 1) * (boardWidth + gap)
		local fill = index % 2 == 1 and PITCH.red or PITCH.blue
		board(ui, room, "AdTop" .. index, slogan, x, walk.maxY + 8, x + boardWidth, walk.maxY + 32, fill, { 246, 248, 240 }, 6, { corner = 0.2 })
		board(ui, room, "AdBottom" .. index, slogan, x, walk.minY - 32, x + boardWidth, walk.minY - 8, index % 2 == 1 and PITCH.blue or PITCH.red, { 246, 248, 240 }, 6, { corner = 0.2 })
	end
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
	board(ui, room, "CourtSign", "CANCHA DE PRACTICA", c.minX + 40, c.maxY + 14, c.maxX - 40, c.maxY + 40, PLAZA.wall, PLAZA.paper, 8, { corner = 0.25 })
	return nets
end

-- The treadmill: grey mat, a belt whose bars scroll with the level, rails and a wall sign with ten LEDs.
local function buildTreadmill(ui, room)
	local b = BELT
	local belt = {}
	rect(ui, room, "TreadmillShadow", b.minX - 8, b.minY - 18, b.maxX + 8, b.maxY - 6, PLAZA.shadow, 6, { transparency = 0.7, corner = 0.1 })
	rect(ui, room, "TreadmillMat", b.minX - 14, b.minY - 12, b.maxX + 14, b.maxY + 12, PLAZA.mat, 7, { corner = 0.08 })
	belt.surface = rect(ui, room, "TreadmillBelt", b.minX, b.minY, b.maxX, b.maxY, PLAZA.belt, 8)
	belt.surface.ClipsDescendants = true
	local length = b.maxX - b.minX
	local count = math.ceil(length / STRIPE_SPACING) + 1
	belt.bars = {}
	for index = 1, count do
		belt.bars[index] = create(ui, "Frame", belt.surface, {
			Name = "BeltBar" .. index,
			AnchorPoint = ui.vector(0, 0),
			Size = ui.scale(8 / length, 1),
			Position = ui.scale(0, 0),
			BackgroundColor3 = rgb(ui, PLAZA.beltBar),
			BorderSizePixel = 0,
			ZIndex = 9,
		})
	end
	belt.length = length
	belt.phase = 0
	rect(ui, room, "TreadmillRailTop", b.minX - 12, b.maxY, b.maxX + 12, b.maxY + 8, PLAZA.rail, 9, { corner = 0.5 })
	rect(ui, room, "TreadmillRailBottom", b.minX - 12, b.minY - 8, b.maxX + 12, b.minY, PLAZA.rail, 9, { corner = 0.5 })
	text(ui, room, "TreadmillArrows", "<<<  <<<  <<<", b.minX + 20, b.minY + 18, b.minX + 130, b.maxY - 18, { 200, 206, 214 }, 10, PLAZA.belt).TextTransparency = 0.45

	-- Wall sign above the belt: title, ten LEDs (green, yellow, red) and the keys.
	local signMinX, signMaxX = b.minX + 20, b.minX + 260
	local signMinY, signMaxY = b.maxY + 26, b.maxY + 84
	rect(ui, room, "TreadmillSign", signMinX, signMinY, signMaxX, signMaxY, PLAZA.wall, 8, { corner = 0.12, stroke = PLAZA.rail, strokeWidth = 1.4 })
	text(ui, room, "TreadmillTitle", "CINTA DE CORRER", signMinX + 10, signMaxY - 17, signMaxX - 80, signMaxY - 4, PLAZA.paper, 9, PLAZA.wall)
	belt.levelLabel = text(ui, room, "TreadmillLevel", "NIVEL 1/" .. b.levels, signMaxX - 76, signMaxY - 17, signMaxX - 8, signMaxY - 4, PLAZA.ledLow, 9, PLAZA.wall)
	belt.leds = {}
	local ledWidth = (signMaxX - signMinX - 20 - (b.levels - 1) * 3) / b.levels
	for level = 1, b.levels do
		local x = signMinX + 10 + (level - 1) * (ledWidth + 3)
		belt.leds[level] = rect(ui, room, "TreadmillLed" .. level, x, signMinY + 20, x + ledWidth, signMinY + 32, PLAZA.ledOff, 9, { corner = 0.25 })
	end
	text(ui, room, "TreadmillKeys", "E: MAS RAPIDO    Q: MAS LENTO", signMinX + 10, signMinY + 5, signMaxX - 10, signMinY + 17, { 176, 184, 192 }, 9, PLAZA.wall)
	return belt
end

-- A football-player statue on a pedestal, six training cones, a bench, a ball cart and a trophy case.
local function buildProps(ui, room)
	for _, obstacle in ipairs(LobbyWorld.Obstacles) do
		if obstacle.kind == "statue" then
			local x, y, r = obstacle.x, obstacle.y, obstacle.radius
			disc(ui, room, "StatueShadow", x + 4, y - 5, r, PLAZA.shadow, 14, { transparency = 0.68 })
			disc(ui, room, "StatuePedestal", x, y, r, PLAZA.pedestal, 15, { stroke = PITCH.rim, strokeWidth = 2 })
			disc(ui, room, "StatueRing", x, y, r - 6, nil, 16, { stroke = PLAZA.gold, strokeWidth = 1.6 })
			disc(ui, room, "StatueBody", x, y, 14, PLAZA.gold, 17, { stroke = PITCH.rim, strokeWidth = 1.6 })
			disc(ui, room, "StatueBall", x + 15, y - 7, 6, PITCH.ball, 18, { stroke = PITCH.rim, strokeWidth = 1.4 })
			text(ui, room, "StatueNumber", "10", x - 11, y - 8, x + 11, y + 8, PITCH.ink, 18, PLAZA.gold)
			board(ui, room, "StatuePlaque", "LA LEYENDA", x - 34, y - r - 20, x + 34, y - r - 6, PLAZA.wall, PLAZA.gold, 15, { corner = 0.25 })
		elseif obstacle.kind == "cone" then
			disc(ui, room, "Cone" .. obstacle.id:match("%d+$"), obstacle.x, obstacle.y, obstacle.radius, PLAZA.cone, 15, { stroke = PITCH.line, strokeWidth = 1.6 })
		end
	end
	text(ui, room, "ConesSign", "SLALOM", -400, -150, -250, -134, PLAZA.marking, 3, PLAZA.shadow).TextTransparency = 0.3

	-- Bench with three substitutes waiting.
	rect(ui, room, "BenchSeat", -780, -430, -650, -410, PLAZA.wood, 8, { corner = 0.3, stroke = PITCH.rim, strokeWidth = 1.4 })
	for index = 1, 3 do
		disc(ui, room, "BenchPlayer" .. index, -765 + index * 35, -420, 11, index == 2 and PITCH.blue or PITCH.red, 9, { stroke = PITCH.rim, strokeWidth = 1.6 })
	end
	text(ui, room, "BenchSign", "BANQUILLO", -775, -404, -655, -388, PLAZA.marking, 3, PLAZA.shadow).TextTransparency = 0.25

	-- Ball cart: a frame full of balls.
	rect(ui, room, "BallCart", 660, -440, 790, -400, PLAZA.pedestal, 8, { corner = 0.2, stroke = PITCH.rim, strokeWidth = 1.4 })
	for index = 1, 4 do
		disc(ui, room, "CartBall" .. index, 650 + index * 29, -420, 9, PITCH.ball, 9, { stroke = PITCH.rim, strokeWidth = 1.4 })
	end
	text(ui, room, "CartSign", "BALONES", 665, -396, 785, -380, PLAZA.marking, 3, PLAZA.shadow).TextTransparency = 0.25

	-- Trophy case.
	rect(ui, room, "TrophyCase", 420, -450, 540, -380, PLAZA.glass, 8, { transparency = 0.45, corner = 0.1, stroke = PLAZA.rail, strokeWidth = 1.6 })
	disc(ui, room, "TrophyCup", 480, -410, 13, PLAZA.gold, 9, { stroke = PITCH.rim, strokeWidth = 1.6 })
	rect(ui, room, "TrophyBase", 466, -434, 494, -424, PLAZA.gold, 9, { stroke = PITCH.rim, strokeWidth = 1.4 })
	text(ui, room, "TrophySign", "COPA", 440, -378, 520, -362, PLAZA.marking, 3, PLAZA.shadow).TextTransparency = 0.25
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
		tokens[slot] = { shadow = shadow, kickRing = kickRing, body = body, stroke = stroke, avatar = avatar, tag = tag, name = name, owner = nil, cosmetic = cosmetic }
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
		camY = -200,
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
	self.players = buildPlayers(ui, self.room, Art)
	self.ball = buildBall(ui, self.room)
	self:setBeltLevel(1)
	return self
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
	self:_moveCamera(frame, dt)
	self:_scrollBelt(dt)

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
		local x = (index - 1) * STRIPE_SPACING - belt.phase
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
		local alpha = 1 - math.exp(-CAMERA_EASE * dt)
		self.camX += (targetX - self.camX) * alpha
		self.camY += (targetY - self.camY) * alpha
	end

	local roomWidth, roomHeight = WIDTH * pixelsPerUnit, HEIGHT * pixelsPerUnit
	if self.lastRoomWidth ~= roomWidth or self.lastRoomHeight ~= roomHeight then
		self.lastRoomWidth, self.lastRoomHeight = roomWidth, roomHeight
		self.room.Size = ui.offset(roomWidth, roomHeight)
	end
	-- Screen position of the room's top-left corner so that (camX, camY) sits at the middle of the container.
	local px = width / 2 - (self.camX + ROOM.halfWidth) * pixelsPerUnit
	local py = height / 2 - (ROOM.halfHeight - self.camY) * pixelsPerUnit
	if self.lastPx ~= px or self.lastPy ~= py then
		self.lastPx, self.lastPy = px, py
		self.room.Position = ui.offset(px, py)
	end
end

function View:destroy()
	if self.container and self.container.Destroy then
		self.container:Destroy()
	end
	self.container = nil
end

return View
