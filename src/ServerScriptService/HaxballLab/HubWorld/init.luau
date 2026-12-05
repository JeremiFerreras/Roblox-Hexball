-- Smooth circular social HUB. Match play remains in the existing 2D stadium renderer.
local HubWorld = {}

local SPAWN_COUNT = 28
local SPAWN_RADIUS = 23.5
local SPAWN_HEIGHT = 3.05

local C = {
	grass = Color3.fromRGB(79, 119, 82),
	deepGrass = Color3.fromRGB(54, 86, 66),
	moss = Color3.fromRGB(104, 145, 101),
	mint = Color3.fromRGB(168, 194, 150),
	blue = Color3.fromRGB(111, 146, 164),
	glow = Color3.fromRGB(190, 218, 170),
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

-- Spheres only: Roblox keeps a Ball part round, so every axis gets the same diameter.
local function orb(parent, name, position, diameter, color, material)
	return piece(Enum.PartType.Ball, parent, name, position, Vector3.new(diameter, diameter, diameter), color, material)
end

-- A flat round slab: a cylinder (its axis is X) stood on end.
local function disc(parent, name, position, diameter, thickness, color, material)
	local part = piece(Enum.PartType.Cylinder, parent, name, position, Vector3.new(thickness, diameter, diameter),
		color, material)
	part.Orientation = Vector3.new(0, 0, 90)
	return part
end

local function buildCurve(parent, name, radius, count, diameter, height, colorA, colorB)
	local curve = folder(parent, name)
	for index = 1, count do
		local angle = (index - 1) * math.pi * 2 / count
		local color = index % 9 == 0 and C.blue or (index % 2 == 0 and colorA or colorB)
		disc(curve, string.format("Arc%03d", index),
			Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius),
			diameter, 0.28, color)
	end
	return curve
end

local function buildArch(parent, name, axis, offset)
	local arch = folder(parent, name)
	local segments = 28
	for index = 0, segments do
		local angle = math.pi * index / segments
		local along = math.cos(angle) * 10.8
		local height = 5.2 + math.sin(angle) * 7.7
		local x, z
		if axis == "x" then
			x, z = along, offset
		else
			x, z = offset, along
		end
		local color = index % 7 == 0 and C.mint or C.moss
		orb(arch, string.format("Arc%02d", index + 1),
			Vector3.new(x, height, z), 1.85, color)
	end
	return arch
end

local function buildCenterpiece(parent)
	local motion = folder(parent, "Motion")
	local core = orb(motion, "CoreOrb", Vector3.new(0, 6.4, 0), 3.6, C.glow, Enum.Material.Neon)
	core:SetAttribute("OrbitRadius", 0)
	core:SetAttribute("BaseY", 6.4)
	core:SetAttribute("OrbitPhase", 0)
	core:SetAttribute("OrbitSpeed", 0)
	core:SetAttribute("BobHeight", 0.55)
	core:SetAttribute("BobSpeed", 1.05)
	core:SetAttribute("Pulse", 0.045)

	for index = 1, 12 do
		local phase = (index - 1) * math.pi * 2 / 12
		local radius = index % 2 == 0 and 8.1 or 7.1
		local height = 6.1 + math.sin(phase) * 0.35
		local color = index % 3 == 0 and C.blue or C.mint
		local star = orb(motion, string.format("Orbit%02d", index),
			Vector3.new(math.cos(phase) * radius, height, math.sin(phase) * radius),
			1.05, color, Enum.Material.Neon)
		star:SetAttribute("OrbitRadius", radius)
		star:SetAttribute("BaseY", height)
		star:SetAttribute("OrbitPhase", phase)
		star:SetAttribute("OrbitSpeed", index % 2 == 0 and -0.34 or 0.34)
		star:SetAttribute("BobHeight", 0.42)
		star:SetAttribute("BobSpeed", 0.82 + (index % 3) * 0.12)
		star:SetAttribute("Pulse", 0.07)
	end
	return motion
end

local function spawnPosition(slot)
	local angle = (slot - 1) * math.pi * 2 / SPAWN_COUNT + math.pi / 2
	return Vector3.new(
		math.cos(angle) * SPAWN_RADIUS,
		SPAWN_HEIGHT,
		math.sin(angle) * SPAWN_RADIUS
	)
end

function HubWorld.getSpawnPosition(slot)
	slot = math.floor(tonumber(slot) or 1)
	slot = math.clamp(slot, 1, SPAWN_COUNT)
	return spawnPosition(slot)
end

function HubWorld.build()
	local existing = workspace:FindFirstChild("SimpleSoccerHub")
	if existing then
		return existing
	end

	local hub = Instance.new("Model")
	hub.Name = "SimpleSoccerHub"
	hub.Parent = workspace

	-- Two round terraces; only the hidden floor disc under the avatars collides.
	disc(hub, "OuterDeck", Vector3.new(0, 0.2, 0), 108, 2.2, C.deepGrass, Enum.Material.Grass)
	disc(hub, "InnerDeck", Vector3.new(0, 1.25, 0), 92, 1.35, C.grass)

	local collider = Instance.new("Part")
	collider.Name = "HubFloorCollider"
	collider.Shape = Enum.PartType.Cylinder
	collider.Size = Vector3.new(0.24, 92, 92)
	collider.Position = Vector3.new(0, 1.84, 0)
	collider.Orientation = Vector3.new(0, 0, 90)
	collider.Transparency = 1
	collider.Anchored = true
	collider.CanCollide = true
	collider.CanTouch = false
	collider.CanQuery = true
	collider.CastShadow = false
	collider.Parent = hub

	buildCurve(hub, "OuterWalkwayCurve", 46.5, 72, 4.0, 1.9, C.moss, C.deepGrass)
	buildCurve(hub, "InnerWalkwayCurve", 33.5, 64, 3.2, 1.97, C.mint, C.moss)

	buildArch(hub, "NorthArch", "x", -28)
	buildArch(hub, "SouthArch", "x", 28)
	buildArch(hub, "EastArch", "z", 28)
	buildArch(hub, "WestArch", "z", -28)

	local motion = buildCenterpiece(hub)
	motion:SetAttribute("ClientAnimated", true)

	local spawns = folder(hub, "SpawnPoints")
	for slot = 1, SPAWN_COUNT do
		local position = spawnPosition(slot)
		local marker = Instance.new("Part")
		marker.Name = string.format("Spawn%02d", slot)
		marker.Shape = Enum.PartType.Ball
		marker.Size = Vector3.new(0.16, 0.16, 0.16)
		marker.Position = Vector3.new(position.X, 1.98, position.Z)
		marker.Transparency = 1
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanTouch = false
		marker.CanQuery = false
		marker.Parent = spawns
	end

	hub:SetAttribute("SpawnCount", SPAWN_COUNT)
	hub:SetAttribute("HubGeometryVersion", 2)
	return hub
end

HubWorld.SPAWN_COUNT = SPAWN_COUNT
return HubWorld
