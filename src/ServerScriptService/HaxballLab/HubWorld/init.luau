-- The 3D HUB: a stadium plaza around a show pitch. Match play remains in the existing 2D stadium renderer.
-- Built from anchored primitive parts only, so it needs no uploaded assets.
local Lighting = game:GetService("Lighting")

local HubWorld = {}

local SPAWN_COUNT = 28
local SPAWN_HEIGHT = 5.05
local FLOOR_TOP = 2
local PLAZA_HALF = 56
local PITCH_HALF_X = 20
local PITCH_HALF_Z = 28

local rgb = Color3.fromRGB
local C = {
	meadow = rgb(86, 142, 74),
	hill = rgb(70, 118, 76),
	paving = rgb(206, 199, 182),
	pavingDark = rgb(150, 142, 128),
	joint = rgb(184, 176, 160),
	grassA = rgb(72, 156, 72),
	grassB = rgb(92, 176, 82),
	line = rgb(244, 246, 240),
	night = rgb(32, 42, 54),
	steel = rgb(104, 116, 128),
	concrete = rgb(176, 178, 180),
	red = rgb(214, 76, 66),
	blue = rgb(62, 118, 212),
	gold = rgb(247, 196, 72),
	lamp = rgb(255, 246, 214),
	trunk = rgb(112, 80, 56),
	leaf = rgb(58, 128, 70),
	leafLight = rgb(92, 160, 78),
	planter = rgb(128, 92, 70),
	marker = rgb(218, 145, 82),
	water = rgb(122, 196, 232),
}

local function folder(parent, name)
	local item = Instance.new("Folder")
	item.Name = name
	item.Parent = parent
	return item
end

local function piece(shape, parent, name, position, size, color, material)
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function block(parent, name, x, y, z, sx, sy, sz, color, material, yaw)
	local part = piece(Enum.PartType.Block, parent, name, Vector3.new(x, y, z), Vector3.new(sx, sy, sz), color,
		material)
	if yaw then
		part.Orientation = Vector3.new(0, yaw, 0)
	end
	return part
end

-- Spheres only: Roblox keeps a Ball part round, so every axis gets the same diameter.
local function orb(parent, name, x, y, z, diameter, color, material)
	return piece(Enum.PartType.Ball, parent, name, Vector3.new(x, y, z), Vector3.new(diameter, diameter, diameter),
		color, material)
end

-- An upright cylinder (its axis is X, so it is stood on end).
local function column(parent, name, x, y, z, diameter, height, color, material)
	local part = piece(Enum.PartType.Cylinder, parent, name, Vector3.new(x, y, z),
		Vector3.new(height, diameter, diameter), color, material)
	part.Orientation = Vector3.new(0, 0, 90)
	return part
end

local function solid(part)
	part.CanCollide = true
	part.CanQuery = true
	return part
end

local function buildGround(hub)
	local ground = folder(hub, "Ground")
	block(ground, "Meadow", 0, 0, 0, 420, 2, 420, C.meadow, Enum.Material.Grass)
	-- Round hills close the horizon; only their tops show.
	for index = 1, 14 do
		local angle = (index - 1) * math.pi * 2 / 14 + 0.2
		local distance = 168 + (index % 3) * 14
		local diameter = 78 + (index % 4) * 16
		orb(ground, "Hill", math.cos(angle) * distance, -diameter * 0.27, math.sin(angle) * distance, diameter,
			index % 2 == 0 and C.hill or C.leaf, Enum.Material.Grass)
	end
	solid(block(hub, "HubFloor", 0, FLOOR_TOP - 0.5, 0, PLAZA_HALF * 2, 1, PLAZA_HALF * 2, C.paving,
		Enum.Material.Concrete))
end

-- Inlaid joints break up the paving, and a two-colour welcome strip lies between the spawns and the pitch.
local function buildPaving(hub)
	local paving = folder(hub, "Paving")
	for offset = -48, 48, 12 do
		block(paving, "Joint", offset, FLOOR_TOP + 0.01, 0, 0.22, 0.02, PLAZA_HALF * 2, C.joint)
		block(paving, "Joint", 0, FLOOR_TOP + 0.015, offset, PLAZA_HALF * 2, 0.02, 0.22, C.joint)
	end
	for _, side in ipairs({ -1, 1 }) do
		local color = side < 0 and C.red or C.blue
		block(paving, "Welcome", side * 14, FLOOR_TOP + 0.05, 34.8, 28, 0.06, 1.6, color)
		block(paving, "Welcome", side * 14, FLOOR_TOP + 0.05, 51.2, 28, 0.06, 1.6, color)
		for _, z in ipairs({ 38, 48 }) do
			local x = side * 36
			solid(block(paving, "Bench", x, FLOOR_TOP + 0.9, z, 7, 0.5, 2, C.planter, Enum.Material.Wood))
			solid(block(paving, "BenchBack", x, FLOOR_TOP + 1.9, z + 0.9, 7, 1.3, 0.35, C.planter, Enum.Material.Wood))
			for _, leg in ipairs({ -2.8, 2.8 }) do
				solid(block(paving, "BenchLeg", x + leg, FLOOR_TOP + 0.35, z, 0.5, 0.7, 1.6, C.night))
			end
		end
	end
end

-- Low visible walls with a tall unseen barrier above them, so nobody walks or jumps off the plaza.
local function buildBoundary(hub)
	local boundary = folder(hub, "Boundary")
	for _, side in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
		local alongX = side[1] == 0
		local x, z = side[1] * (PLAZA_HALF + 0.6), side[2] * (PLAZA_HALF + 0.6)
		local sx = alongX and PLAZA_HALF * 2 + 2.4 or 1.2
		local sz = alongX and 1.2 or PLAZA_HALF * 2
		solid(block(boundary, "Wall", x, FLOOR_TOP + 0.8, z, sx, 1.6, sz, C.night))
		block(boundary, "WallCap", x, FLOOR_TOP + 1.75, z, sx + (alongX and 0 or 0.3), 0.3, sz + (alongX and 0.3 or 0),
			C.line)
		local barrier = solid(block(boundary, "Barrier", x, FLOOR_TOP + 13, z, sx, 22, sz, C.night))
		barrier.Transparency = 1
		barrier.CastShadow = false
	end
end

local function buildPitch(hub)
	local pitch = folder(hub, "Pitch")
	local border = 3
	block(pitch, "Surround", 0, FLOOR_TOP + 0.03, 0, PITCH_HALF_X * 2 + border * 2, 0.06,
		PITCH_HALF_Z * 2 + border * 2, C.pavingDark)
	local stripes = 8
	local depth = PITCH_HALF_Z * 2 / stripes
	for index = 1, stripes do
		block(pitch, "Stripe", 0, FLOOR_TOP + 0.08, -PITCH_HALF_Z + (index - 0.5) * depth, PITCH_HALF_X * 2, 0.12,
			depth, index % 2 == 0 and C.grassA or C.grassB)
	end
	local function line(x, z, sx, sz, yaw)
		block(pitch, "Line", x, FLOOR_TOP + 0.16, z, sx, 0.06, sz, C.line, nil, yaw)
	end
	local edgeX, edgeZ = PITCH_HALF_X - 1, PITCH_HALF_Z - 1
	line(-edgeX, 0, 0.45, edgeZ * 2)
	line(edgeX, 0, 0.45, edgeZ * 2)
	line(0, -edgeZ, edgeX * 2 + 0.45, 0.45)
	line(0, edgeZ, edgeX * 2 + 0.45, 0.45)
	line(0, 0, edgeX * 2, 0.45)
	for _, sign in ipairs({ -1, 1 }) do
		line(-9, sign * (edgeZ - 4), 0.45, 8)
		line(9, sign * (edgeZ - 4), 0.45, 8)
		line(0, sign * (edgeZ - 8), 18.45, 0.45)
	end
	local segments, radius = 24, 7
	for index = 1, segments do
		local angle = (index - 0.5) * math.pi * 2 / segments
		line(math.cos(angle) * radius, math.sin(angle) * radius, 0.45, radius * math.pi * 2 / segments + 0.12,
			-math.deg(angle))
	end
	column(pitch, "CenterSpot", 0, FLOOR_TOP + 0.17, 0, 1.4, 0.08, C.line)
end

local function buildPracticeBall(hub)
	local ball = Instance.new("Part")
	ball.Name = "PracticeBall"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.new(2.6, 2.6, 2.6)
	ball.Position = Vector3.new(0, FLOOR_TOP + 1.32, 0)
	ball.Color = C.line
	ball.Material = Enum.Material.SmoothPlastic
	ball.Anchored = false
	ball.CanCollide = true
	ball.CanTouch = false
	ball.CanQuery = true
	ball.CastShadow = true
	ball.TopSurface = Enum.SurfaceType.Smooth
	ball.BottomSurface = Enum.SurfaceType.Smooth

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "KickPrompt"
	prompt.ActionText = "PATEAR"
	prompt.ObjectText = "BALÓN DE PRÁCTICA"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = ball
	ball.Parent = hub
	return ball
end

-- Reusable footballs and knockable training markers make the plaza respond to player contact.
-- These are independent server-simulated assemblies, not part of the 2D match physics.
local function buildRackBall(parent, x, z)
	local ball = Instance.new("Part")
	ball.Name = "RackBall"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.new(1.7, 1.7, 1.7)
	ball.Position = Vector3.new(x, FLOOR_TOP + 1.33, z)
	ball.Color = C.line
	ball.Material = Enum.Material.SmoothPlastic
	ball.Anchored = false
	ball.CanCollide = true
	ball.CanTouch = false
	ball.CanQuery = true
	ball.CastShadow = false
	ball.TopSurface = Enum.SurfaceType.Smooth
	ball.BottomSurface = Enum.SurfaceType.Smooth
	ball.Parent = parent
	return ball
end

local function buildBallRack(parent, sign)
	local x = sign * 48
	local rack = folder(parent, sign < 0 and "RedBallRack" or "BlueBallRack")
	solid(block(rack, "BallRackBase", x, FLOOR_TOP + 0.24, 0, 3.8, 0.48, 11.2, C.planter, Enum.Material.Wood))
	solid(block(rack, "BallRackOuterRail", x + sign * 1.7, FLOOR_TOP + 0.92, 0, 0.32, 1.36, 11.2,
		C.steel, Enum.Material.Metal))
	for _, z in ipairs({ -5.45, 5.45 }) do
		solid(block(rack, "BallRackEnd", x, FLOOR_TOP + 0.9, z, 3.8, 1.3, 0.32, C.planter, Enum.Material.Wood))
	end
	for _, z in ipairs({ -3.25, 0, 3.25 }) do
		buildRackBall(rack, x - sign * 0.55, z)
	end
end

local function buildTrainingPylon(parent, x, z)
	local pylon = Instance.new("Part")
	pylon.Name = "TrainingPylon"
	pylon.Shape = Enum.PartType.Cylinder
	pylon.Size = Vector3.new(1.4, 0.72, 0.72)
	pylon.Position = Vector3.new(x, FLOOR_TOP + 0.7, z)
	pylon.Orientation = Vector3.new(0, 0, 90)
	pylon.Color = C.marker
	pylon.Material = Enum.Material.SmoothPlastic
	pylon.Anchored = false
	pylon.CanCollide = true
	pylon.CanTouch = false
	pylon.CanQuery = true
	pylon.CastShadow = false
	pylon.TopSurface = Enum.SurfaceType.Smooth
	pylon.BottomSurface = Enum.SurfaceType.Smooth
	pylon.Parent = parent
	return pylon
end

local function buildTrainingEquipment(hub)
	local equipment = folder(hub, "TrainingEquipment")
	buildBallRack(equipment, -1)
	buildBallRack(equipment, 1)
	for _, side in ipairs({ -1, 1 }) do
		for _, z in ipairs({ -9, 0, 9 }) do
			buildTrainingPylon(equipment, side * 26.5, z)
		end
	end
end

local function buildGoal(hub, name, sign, color)
	local goal = folder(hub, name)
	local mouth = sign * (PITCH_HALF_Z - 1)
	local back = sign * (PITCH_HALF_Z + 2.6)
	local middle = (mouth + back) / 2
	for _, x in ipairs({ -6, 6 }) do
		solid(column(goal, "Post", x, FLOOR_TOP + 2.6, mouth, 0.55, 5.2, C.line))
		solid(column(goal, "BackPost", x, FLOOR_TOP + 2, back, 0.35, 4, color))
		local sideNet = solid(block(goal, "SideNet", x, FLOOR_TOP + 2.1, middle, 0.12, 4.1, math.abs(back - mouth), C.line))
		sideNet.Transparency = 0.62
		solid(block(goal, "Rail", x, FLOOR_TOP + 4.2, middle, 0.25, 0.25, math.abs(back - mouth), color))
	end
	solid(block(goal, "Crossbar", 0, FLOOR_TOP + 5.2, mouth, 12.55, 0.55, 0.55, C.line))
	solid(block(goal, "BackBar", 0, FLOOR_TOP + 4.2, back, 12.3, 0.25, 0.25, color))
	local backNet = solid(block(goal, "BackNet", 0, FLOOR_TOP + 2.1, back, 12, 4.1, 0.12, C.line))
	backNet.Transparency = 0.62
	local topNet = solid(block(goal, "TopNet", 0, FLOOR_TOP + 4.25, middle, 12, 0.1, math.abs(back - mouth), C.line))
	topNet.Transparency = 0.72
	-- Bullseyes hung in the top corners of the net: something to aim the practice balls at.
	for _, x in ipairs({ -3.6, 3.6 }) do
		for ring, spec in ipairs({ { 3, C.red }, { 1.9, C.line }, { 0.8, C.gold } }) do
			local target = piece(Enum.PartType.Cylinder, goal, ring == 3 and "TargetCore" or "TargetRing",
				Vector3.new(x, FLOOR_TOP + 3.1, back - sign * (0.2 + ring * 0.03)), Vector3.new(0.1, spec[1], spec[1]),
				spec[2])
			target.Orientation = Vector3.new(0, 90, 0)
		end
	end
end

local function buildGrandstand(hub, name, sign, color)
	local stand = folder(hub, name)
	local length = 56
	local steps = 4
	for step = 1, steps do
		local x = sign * (31 + step * 3.4)
		local height = step * 1.5
		solid(block(stand, "Step", x, FLOOR_TOP + height / 2, 0, 3.4, height, length, C.concrete, Enum.Material.Concrete))
		-- One long bench and one backrest per row; a few white seats break up the colour.
		solid(block(stand, "Seat", x - sign * 0.2, FLOOR_TOP + height + 0.3, 0, 1.8, 0.6, length - 0.4, color))
		solid(block(stand, "SeatBack", x + sign * 0.85, FLOOR_TOP + height + 0.95, 0, 0.4, 1.3, length - 0.4, color))
		for tag = 0, 2 do
			local z = -length / 2 + 3.2 + ((tag * 5 + step * 3) % 14) * (length - 6.4) / 14
			block(stand, "SeatTag", x - sign * 0.2, FLOOR_TOP + height + 0.62, z, 1.8, 0.06, 3.1, C.line)
			block(stand, "SeatBackTag", x + sign * 0.85, FLOOR_TOP + height + 0.95, z, 0.44, 1.3, 3.1, C.line)
		end
	end
	local rear = sign * (31 + steps * 3.4 + 2.1)
	solid(block(stand, "BackWall", rear, FLOOR_TOP + 5.2, 0, 0.8, 10.4, length + 1.6, C.night))
	for _, z in ipairs({ -length / 2 - 0.4, -length / 6, length / 6, length / 2 + 0.4 }) do
		solid(column(stand, "RoofPost", rear - sign * 0.2, FLOOR_TOP + 7.2, z, 0.7, 14.4, C.steel, Enum.Material.Metal))
	end
	block(stand, "Roof", sign * 41.8, FLOOR_TOP + 14.6, 0, 12.5, 0.6, length + 3, C.night)
	block(stand, "RoofTrim", sign * 35.5, FLOOR_TOP + 14.6, 0, 0.5, 0.9, length + 3.1, color, Enum.Material.Neon)
end

local function signText(gui, name, text, top, height, color, font)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position = UDim2.new(0.04, 0, top, 0)
	label.Size = UDim2.new(0.92, 0, height, 0)
	label.Font = font
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.Parent = gui
	return label
end

local function buildScoreboard(hub)
	local board = folder(hub, "Scoreboard")
	local z = -46
	for _, x in ipairs({ -15, 15 }) do
		solid(column(board, "Leg", x, FLOOR_TOP + 6.5, z - 0.4, 1.6, 13, C.steel, Enum.Material.Metal))
	end
	local screen = solid(block(board, "Screen", 0, FLOOR_TOP + 18, z, 40, 13, 1.4, C.night))
	solid(block(board, "TopTrim", 0, FLOOR_TOP + 24.8, z, 40.8, 0.6, 1.8, C.gold, Enum.Material.Neon))
	solid(block(board, "BottomTrim", 0, FLOOR_TOP + 11.2, z, 40.8, 0.6, 1.8, C.gold, Enum.Material.Neon))
	solid(block(board, "RedTrim", -20.4, FLOOR_TOP + 18, z, 0.8, 13, 1.8, C.red, Enum.Material.Neon))
	solid(block(board, "BlueTrim", 20.4, FLOOR_TOP + 18, z, 0.8, 13, 1.8, C.blue, Enum.Material.Neon))
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Title"
	gui.Face = Enum.NormalId.Back -- the face looking at the plaza (+Z)
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 24
	gui.LightInfluence = 0
	gui.Parent = screen
	signText(gui, "Name", "SIMPLE SOCCER", 0.1, 0.5, C.line, Enum.Font.GothamBlack)
	signText(gui, "Tagline", "FÚTBOL 2D  ·  PARTIDAS 4V4", 0.68, 0.2, C.gold, Enum.Font.GothamBold)
end

local function buildFloodlight(hub, x, z)
	local tower = folder(hub, "Floodlight")
	local yaw = math.deg(math.atan2(x, z))
	solid(column(tower, "Base", x, FLOOR_TOP + 0.6, z, 3.4, 1.2, C.night))
	solid(column(tower, "Pole", x, FLOOR_TOP + 14, z, 1.1, 28, C.steel, Enum.Material.Metal))
	block(tower, "Head", x, FLOOR_TOP + 29.5, z, 9, 5, 1, C.night, nil, yaw)
	local radians = math.rad(yaw)
	local inwardX, inwardZ = -math.sin(radians), -math.cos(radians)
	local acrossX, acrossZ = math.cos(radians), -math.sin(radians)
	for row = -1, 1, 2 do
		for slot = -1, 1 do
			block(tower, "Lamp", x + inwardX * 0.65 + acrossX * slot * 2.7, FLOOR_TOP + 29.5 + row * 1.15,
				z + inwardZ * 0.65 + acrossZ * slot * 2.7, 2.2, 1.7, 0.35, C.lamp, Enum.Material.Neon, yaw)
		end
	end
end

local function buildTree(parent, x, z, scale)
	solid(column(parent, "Trunk", x, 1 + 3 * scale, z, 1.5 * scale, 6 * scale, C.trunk, Enum.Material.Wood))
	orb(parent, "Crown", x, 1 + 8 * scale, z, 7.5 * scale, C.leaf)
	orb(parent, "CrownTop", x - 1.1 * scale, 1 + 10.6 * scale, z - 0.6 * scale, 4.6 * scale, C.leafLight)
end

local function buildGarden(hub)
	local garden = folder(hub, "Garden")
	for index = 1, 26 do
		local angle = (index - 1) * math.pi * 2 / 26 + 0.07
		local distance = 80 + (index % 3) * 11
		local x, z = math.cos(angle) * distance, math.sin(angle) * distance
		-- The view from the plaza entrance stays open.
		if not (z > 55 and math.abs(x) < 48) then
			buildTree(garden, x, z, 1 + (index % 4) * 0.14)
		end
	end
	for _, spot in ipairs({ { -28, -45 }, { 28, -45 }, { -46, -37 }, { 46, -37 }, { -46, 37 }, { 46, 37 } }) do
		local x, z = spot[1], spot[2]
		solid(block(garden, "Planter", x, FLOOR_TOP + 0.8, z, 6, 1.6, 6, C.planter, Enum.Material.Wood))
		orb(garden, "Bush", x, FLOOR_TOP + 2.7, z, 4.6, C.leaf)
		orb(garden, "BushFlower", x + 1.3, FLOOR_TOP + 4.4, z + 1, 1.3, x < 0 and C.red or C.blue)
	end
end

local function buildBanners(hub)
	local banners = folder(hub, "Banners")
	for index, x in ipairs({ -40, -30, 30, 40 }) do
		local color = x < 0 and C.red or C.blue
		solid(column(banners, "Pole", x, FLOOR_TOP + 7, -54, 0.4, 14, C.steel, Enum.Material.Metal))
		-- Each cloth flies towards the middle, so the two sides mirror each other.
		local fly = x < 0 and 2 or -2
		block(banners, "Cloth", x + fly, FLOOR_TOP + 11.4, -54, 3.6, 4.6, 0.2, color)
		block(banners, "Band", x + fly, FLOOR_TOP + 11.4, -53.86, 3.6, 0.8, 0.1, C.line)
		orb(banners, "Finial", x, FLOOR_TOP + 14.3, -54, 0.8, index % 2 == 0 and C.gold or C.line)
	end
end

-- A giant football turning over the centre spot, with small team balls around it.
local function buildCenterpiece(parent)
	local motion = folder(parent, "Motion")
	local height, radius = 8.2, 3.1
	local function animate(part, orbitRadius, baseY, phase, speed, bob, bobSpeed, bobPhase, pulse)
		part:SetAttribute("OrbitRadius", orbitRadius)
		part:SetAttribute("BaseY", baseY)
		part:SetAttribute("OrbitPhase", phase)
		part:SetAttribute("OrbitSpeed", speed)
		part:SetAttribute("BobHeight", bob)
		part:SetAttribute("BobSpeed", bobSpeed)
		part:SetAttribute("BobPhase", bobPhase)
		part:SetAttribute("Pulse", pulse)
	end
	animate(orb(motion, "CoreOrb", 0, height, 0, radius * 2, C.line), 0, height, 0, 0, 0.6, 1.05, 0, 0)
	-- The twelve dark patches sit on the corners of an icosahedron and turn together.
	local golden = (1 + math.sqrt(5)) / 2
	local length = math.sqrt(1 + golden * golden)
	local patch = 0
	for _, a in ipairs({ -1, 1 }) do
		for _, b in ipairs({ -golden, golden }) do
			for _, corner in ipairs({ { 0, a, b }, { a, b, 0 }, { b, 0, a } }) do
				patch += 1
				local depth = (radius - 0.58) / length
				local x, y, z = corner[1] * depth, corner[2] * depth, corner[3] * depth
				local flat = math.sqrt(x * x + z * z)
				local phase = math.atan2(z, x)
				animate(orb(motion, string.format("Patch%02d", patch), x, height + y, z, 1.7, C.night),
					flat, height + y, phase, 0.35, 0.6, 1.05, 0, 0)
			end
		end
	end
	for index = 1, 8 do
		local phase = (index - 1) * math.pi * 2 / 8
		local orbit = 6.4
		local y = height + math.sin(phase * 2) * 0.8
		local color = index % 2 == 0 and C.blue or C.red
		local star = orb(motion, string.format("Orbit%02d", index), math.cos(phase) * orbit, y, math.sin(phase) * orbit,
			0.9, color, Enum.Material.Neon)
		animate(star, orbit, y, phase, -0.45, 0.45, 1.3, phase, 0.08)
	end
	return motion
end

-- ---------------------------------------------------------------------------------------------------
-- Things to do: a climb with a trophy on top, a fountain, kiosks, hopscotch and notice boards.
-- Every one of them has a twin on the other side of the pitch, like the rest of the plaza.
-- ---------------------------------------------------------------------------------------------------
local CLIMB_X, CLIMB_Z = 31, -34
local CLIMB_RISE, CLIMB_STEPS, CLIMB_RADIUS = 2.4, 5, 6
local FOUNTAIN_Z = 43

local function buildClimb(parent, sign)
	local tower = folder(parent, sign < 0 and "RedClimb" or "BlueClimb")
	local color = sign < 0 and C.red or C.blue
	local top = CLIMB_RISE * (CLIMB_STEPS + 1)
	-- A spiral of ever higher blocks around a pillar; a normal jump clears each rise.
	for step = 1, CLIMB_STEPS do
		local angle = math.rad(90 + step * 60)
		local height = CLIMB_RISE * step
		local stepPart = solid(block(tower, "ClimbStep", sign * (CLIMB_X + math.cos(angle) * CLIMB_RADIUS),
			FLOOR_TOP + height / 2, CLIMB_Z + math.sin(angle) * CLIMB_RADIUS, 4, height, 4, C.concrete,
			Enum.Material.Concrete))
		stepPart.CastShadow = false
		block(tower, "ClimbMark", sign * (CLIMB_X + math.cos(angle) * CLIMB_RADIUS), FLOOR_TOP + height + 0.04,
			CLIMB_Z + math.sin(angle) * CLIMB_RADIUS, 3.2, 0.08, 3.2, color)
	end
	solid(column(tower, "ClimbPillar", sign * CLIMB_X, FLOOR_TOP + top / 2, CLIMB_Z, 3, top, C.steel,
		Enum.Material.Metal))
	local platform = solid(block(tower, "ClimbTop", sign * CLIMB_X, FLOOR_TOP + top - 0.4, CLIMB_Z, 6, 0.8, 6,
		C.concrete, Enum.Material.Concrete))
	block(tower, "ClimbTrim", sign * CLIMB_X, FLOOR_TOP + top - 0.62, CLIMB_Z, 6.4, 0.3, 6.4, color,
		Enum.Material.Neon)
	column(tower, "TrophyStem", sign * CLIMB_X, FLOOR_TOP + top + 0.9, CLIMB_Z, 0.6, 1.8, C.gold,
		Enum.Material.Metal)
	orb(tower, "TrophyCup", sign * CLIMB_X, FLOOR_TOP + top + 2.5, CLIMB_Z, 2.2, C.gold, Enum.Material.Neon)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CelebratePrompt"
	prompt.ActionText = "CELEBRAR"
	prompt.ObjectText = "¡CAMPEÓN DE LA TORRE!"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = platform
end

local function buildFountain(hub)
	local fountain = folder(hub, "Fountain")
	solid(column(fountain, "FountainBasin", 0, FLOOR_TOP + 0.7, FOUNTAIN_Z, 13, 1.4, C.concrete, Enum.Material.Concrete))
	local water = column(fountain, "FountainWater", 0, FLOOR_TOP + 1.45, FOUNTAIN_Z, 11.6, 0.2, C.water)
	water.Transparency = 0.35
	solid(column(fountain, "FountainPillar", 0, FLOOR_TOP + 2.6, FOUNTAIN_Z, 1.6, 4.4, C.steel, Enum.Material.Metal))
	solid(column(fountain, "FountainBowl", 0, FLOOR_TOP + 4.9, FOUNTAIN_Z, 4.6, 0.8, C.concrete, Enum.Material.Concrete))
	local spout = column(fountain, "FountainSpray", 0, FLOOR_TOP + 5.6, FOUNTAIN_Z, 1.2, 0.8, C.water, Enum.Material.Neon)
	spout.Transparency = 0.25
end

local function buildKiosk(parent, sign)
	local kiosk = folder(parent, sign < 0 and "RedKiosk" or "BlueKiosk")
	local color = sign < 0 and C.red or C.blue
	local x, z = sign * 12, -40
	solid(block(kiosk, "KioskCounter", x, FLOOR_TOP + 1.1, z, 8, 2.2, 2.4, color))
	solid(block(kiosk, "KioskBack", x, FLOOR_TOP + 3.2, z - 1.7, 8, 6.4, 0.5, C.night))
	for index = 1, 4 do
		block(kiosk, "KioskAwning", x - 3 + (index - 1) * 2, FLOOR_TOP + 6.7, z - 0.3, 2, 0.35, 4.6,
			index % 2 == 0 and C.line or color)
	end
	for _, side in ipairs({ -1, 1 }) do
		solid(column(kiosk, "KioskPost", x + side * 3.8, FLOOR_TOP + 3.2, z + 1.5, 0.4, 6.4, C.steel, Enum.Material.Metal))
	end
	local sign3d = block(kiosk, "KioskSign", x, FLOOR_TOP + 7.7, z - 0.3, 7, 1.5, 0.3, C.night)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Sign"
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = sign3d
	signText(gui, "Name", sign < 0 and "HELADOS" or "BEBIDAS", 0.12, 0.76, C.gold, Enum.Font.GothamBlack)
end

local TIPS = {
	[-1] = { "¡CALIENTA!", "Patea los balones y apunta a las dianas de las porterías" },
	[1] = { "¡ESCALA!", "Sube a la cima de la torre y celebra con el trofeo" },
}

local function buildTipBoard(parent, sign)
	local x = sign * 36
	for _, offset in ipairs({ -2.6, 2.6 }) do
		solid(column(parent, "TipPole", x, FLOOR_TOP + 2.6, FOUNTAIN_Z + offset, 0.5, 5.2, C.steel, Enum.Material.Metal))
	end
	local board = solid(block(parent, "TipBoard", x, FLOOR_TOP + 4.5, FOUNTAIN_Z, 0.4, 3.4, 6.4, C.night))
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Tip"
	gui.Face = sign < 0 and Enum.NormalId.Right or Enum.NormalId.Left -- looks at the plaza centre
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = board
	signText(gui, "Title", TIPS[sign][1], 0.08, 0.34, C.gold, Enum.Font.GothamBlack)
	local body = signText(gui, "Body", TIPS[sign][2], 0.46, 0.46, C.line, Enum.Font.GothamBold)
	body.TextWrapped = true
end

-- Painted squares to hop along, the way children do on a pavement.
local function buildHopscotch(parent, sign)
	local rows = { { 0 }, { -1.7, 1.7 }, { 0 }, { -1.7, 1.7 } }
	for index, row in ipairs(rows) do
		for _, offset in ipairs(row) do
			block(parent, "HopTile", sign * 19 + offset, FLOOR_TOP + 0.07, 34.5 + index * 3.5, 3, 0.06, 3,
				index % 2 == 0 and C.gold or C.line)
		end
	end
end

local function buildActivities(hub)
	local fun = folder(hub, "Activities")
	for _, sign in ipairs({ -1, 1 }) do
		buildClimb(fun, sign)
		buildKiosk(fun, sign)
		buildTipBoard(fun, sign)
		buildHopscotch(fun, sign)
	end
	buildFountain(fun)
end

-- Floating things for the client to move: balloons over the entrance, sparkles over each trophy, spray.
local function buildAmbientMotion(motion)
	local function drift(part, x, z, baseY, radius, speed, bob, phase)
		part:SetAttribute("CenterX", x)
		part:SetAttribute("CenterZ", z)
		part:SetAttribute("OrbitRadius", radius)
		part:SetAttribute("BaseY", baseY)
		part:SetAttribute("OrbitPhase", phase)
		part:SetAttribute("OrbitSpeed", speed)
		part:SetAttribute("BobHeight", bob)
		part:SetAttribute("BobSpeed", 0.9 + phase * 0.1)
		part:SetAttribute("BobPhase", phase)
	end
	local balloonColors = { C.gold, C.line, C.gold }
	for _, sign in ipairs({ -1, 1 }) do
		local team = sign < 0 and C.red or C.blue
		for _, z in ipairs({ 36, 50 }) do
			for index = 1, 3 do
				local phase = index * 2.1
				local balloon = orb(motion, "Balloon", sign * 27.5, FLOOR_TOP + 9, z, 1.7,
					index == 2 and team or balloonColors[index])
				drift(balloon, sign * 27.5, z, FLOOR_TOP + 8.5 + index * 0.9, 0.9, 0.35 * sign, 0.5, phase)
			end
		end
		local top = FLOOR_TOP + CLIMB_RISE * (CLIMB_STEPS + 1) + 2.5
		for index = 1, 3 do
			local phase = index * math.pi * 2 / 3
			local spark = orb(motion, "Spark", sign * CLIMB_X, top, CLIMB_Z, 0.5, C.gold, Enum.Material.Neon)
			drift(spark, sign * CLIMB_X, CLIMB_Z, top, 2.2, 1.1 * sign, 0.5, phase)
		end
	end
	for index = 1, 8 do
		local phase = index * math.pi / 4
		local drop = orb(motion, "Droplet", 0, FLOOR_TOP + 7, FOUNTAIN_Z, 0.6, C.water, Enum.Material.Neon)
		drift(drop, 0, FOUNTAIN_Z, FLOOR_TOP + 6.4 + (index % 3) * 0.5, 2.1, 1.4, 1.1, phase)
	end
end

-- Four small arrival clusters around the plaza, not one queue facing a menu.
-- Seven players can gather at each corner without blocking the practice pitch or one another.
local SPAWN_OFFSETS = {
	{ -4, -4 }, { 0, -4 }, { 4, -4 },
	{ -4, 0 }, { 0, 0 }, { 4, 0 }, { 0, 4 },
}
local SPAWN_CORNERS = {
	{ -46, -46 }, { 46, -46 }, { -46, 46 }, { 46, 46 },
}
local function spawnPosition(slot)
	local group = math.floor((slot - 1) / #SPAWN_OFFSETS) + 1
	local localIndex = (slot - 1) % #SPAWN_OFFSETS + 1
	local corner = SPAWN_CORNERS[group]
	local offset = SPAWN_OFFSETS[localIndex]
	local signX = corner[1] < 0 and -1 or 1
	local signZ = corner[2] < 0 and -1 or 1
	return Vector3.new(corner[1] + offset[1] * signX, SPAWN_HEIGHT,
		corner[2] + offset[2] * signZ)
end

function HubWorld.getSpawnPosition(slot)
	slot = math.floor(tonumber(slot) or 1)
	slot = math.clamp(slot, 1, SPAWN_COUNT)
	return spawnPosition(slot)
end

local function lightScene()
	-- Warm late-afternoon sunlight with cooler fill in the shadows.
	-- LightingStyle and PrioritizeLightingQuality are place-authored properties in
	-- src/Lighting/instance.json; Roblox restricts runtime writes to these settings.
	Lighting.ClockTime = 16.7
	Lighting.Brightness = 2.4
	Lighting.Ambient = rgb(74, 80, 91)
	Lighting.OutdoorAmbient = rgb(142, 149, 158)
	Lighting.ColorShift_Top = rgb(255, 235, 211)
	Lighting.ColorShift_Bottom = rgb(175, 190, 210)
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.22

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "SimpleSoccerHubAtmosphere"
		atmosphere.Parent = Lighting
	end
	atmosphere.Density = 0.18
	atmosphere.Offset = 0.12
	atmosphere.Color = rgb(255, 224, 194)
	atmosphere.Decay = rgb(112, 128, 158)
	atmosphere.Glare = 0.22
	atmosphere.Haze = 0.9
end

function HubWorld.build()
	local existing = workspace:FindFirstChild("SimpleSoccerHub")
	if existing then
		return existing
	end

	local hub = Instance.new("Model")
	hub.Name = "SimpleSoccerHub"
	-- The whole plaza reaches every client at once, even with streaming enabled.
	hub.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	buildGround(hub)
	buildPaving(hub)
	buildBoundary(hub)
	buildPitch(hub)
	buildPracticeBall(hub)
	buildTrainingEquipment(hub)
	buildGoal(hub, "NorthGoal", -1, C.gold)
	buildGoal(hub, "SouthGoal", 1, C.gold)
	buildGrandstand(hub, "RedStand", -1, C.red)
	buildGrandstand(hub, "BlueStand", 1, C.blue)
	buildScoreboard(hub)
	-- The front pair stands outside the walls, clear of the presentation camera.
	for _, x in ipairs({ -52, 52 }) do
		buildFloodlight(hub, x, -52)
		buildFloodlight(hub, x * 1.2, 62)
	end
	buildBanners(hub)
	buildGarden(hub)
	buildActivities(hub)

	local motion = buildCenterpiece(hub)
	buildAmbientMotion(motion)
	motion:SetAttribute("ClientAnimated", true)

	local spawns = folder(hub, "SpawnPoints")
	for slot = 1, SPAWN_COUNT do
		local position = spawnPosition(slot)
		local marker = block(spawns, string.format("Spawn%02d", slot), position.X, FLOOR_TOP + 0.05, position.Z,
			0.2, 0.1, 0.2, C.paving)
		marker.Transparency = 1
		marker.CastShadow = false
	end

	-- Shadows are the costly part of drawing: only big, solid pieces cast them. Thin and small ones never show one.
	for _, item in ipairs(hub:GetDescendants()) do
		if item:IsA("BasePart") then
			local size = item.Size
			local smallest = math.min(size.X, size.Y, size.Z)
			item.CastShadow = item.CastShadow and smallest >= 0.9 and size.X * size.Y * size.Z >= 6
		end
	end

	hub:SetAttribute("SpawnCount", SPAWN_COUNT)
	hub:SetAttribute("HubGeometryVersion", 5)
	hub:SetAttribute("DynamicPropCount", 13)
	-- Lighting is cosmetic: a rejected property must never stop the Hub or the game from starting.
	local lit, lightError = pcall(lightScene)
	if not lit then
		warn("Simple Soccer Hub lighting skipped: " .. tostring(lightError))
	end
	hub.Parent = workspace
	return hub
end

HubWorld.SPAWN_COUNT = SPAWN_COUNT
return HubWorld
