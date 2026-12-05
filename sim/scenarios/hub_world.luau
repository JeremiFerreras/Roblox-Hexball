local Scenario = { title = "HUB 3D · curvas, simetría, R15 y movimiento" }

function Scenario.run(sim)
	local hub = sim.server.service("Workspace"):FindFirstChild("SimpleSoccerHub")
	sim:check("hub: server builds the 3D scene before players join", hub ~= nil)
	if not hub then return end

	local spawnFolder = hub:FindFirstChild("SpawnPoints")
	local markers = spawnFolder and spawnFolder:GetChildren() or {}
	sim:check("hub: exactly 28 spawn markers", #markers == 28, "found " .. tostring(#markers))
	local parts, colliders = 0, 0
	for _, item in ipairs(hub:GetDescendants()) do
		if item:IsA("BasePart") then
			parts += 1
			sim:check("hub: geometry is anchored", item.Anchored == true, item.Name)
			if item.CanCollide then
				colliders += 1
				sim:check("hub: only the hidden floor collides", item.Name == "HubFloorCollider", item.Name)
			end
			if item.Name ~= "HubFloorCollider" then
				sim:check("hub: decorative parts are non-colliding", item.CanCollide == false, item.Name)
				sim:check("hub: decoration does not capture touches", item.CanTouch == false, item.Name)
			end
		end
	end
	sim:check("hub: fine smooth detail stays within part budget", parts >= 280 and parts <= 320,
		"parts=" .. tostring(parts))
	-- Roblox keeps a Ball part round whatever size it is given, so a "flattened" one ends up a pebble.
	for _, item in ipairs(hub:GetDescendants()) do
		if item:IsA("Part") and item.Shape == sim.enum.PartType.Ball then
			local size = item.Size
			sim:check("hub: every ball is asked to be round", size.X == size.Y and size.Y == size.Z, item.Name)
		end
	end
	local function isDisc(item, diameter)
		return item ~= nil and item.Shape == sim.enum.PartType.Cylinder and item.Orientation.Z == 90
			and item.Size.Y == diameter and item.Size.Z == diameter and item.Size.X < diameter / 10
	end
	sim:check("hub: the terrace is two wide flat discs",
		isDisc(hub:FindFirstChild("OuterDeck"), 108) and isDisc(hub:FindFirstChild("InnerDeck"), 92))
	sim:check("hub: the floor that collides matches the visible terrace",
		isDisc(hub:FindFirstChild("HubFloorCollider"), 92))
	local walkway = hub:FindFirstChild("InnerWalkwayCurve")
	sim:check("hub: walkways are flat round stones", walkway ~= nil and isDisc(walkway:FindFirstChild("Arc001"), 3.2))
	sim:check("hub: only one collision surface", colliders == 1, "colliders=" .. tostring(colliders))

	for _, name in ipairs({ "NorthArch", "SouthArch", "EastArch", "WestArch" }) do
		local arch = hub:FindFirstChild(name)
		sim:check("hub: curved entrance " .. name, arch ~= nil)
		if arch then
			sim:check("hub: each entrance has 29 overlapping segments", #arch:GetChildren() == 29,
				"segments=" .. tostring(#arch:GetChildren()))
		end
	end

	local angles = {}
	for _, marker in ipairs(markers) do
		angles[#angles + 1] = math.atan2(marker.Position.Z, marker.Position.X)
	end
	table.sort(angles)
	local expectedGap = math.pi * 2 / 28
	if #angles == 28 then
		for index = 1, #angles do
			local nextAngle = angles[index + 1] or (angles[1] + math.pi * 2)
			sim:check("hub: spawn points are symmetrically spaced",
				math.abs((nextAngle - angles[index]) - expectedGap) < 1e-5,
				string.format("gap %.6f", nextAngle - angles[index]))
		end
	end

	local runner = sim:addPlayer("HubRunner")
	sim:run(0.8)
	local character = runner.serverPlayer.Character
	sim:check("hub: server creates the avatar", character ~= nil)
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		sim:check("hub: character rig is R15",
			character:GetAttribute("SimulationAvatarRig") == "R15"
				and humanoid ~= nil and humanoid.RigType == sim.enum.HumanoidRigType.R15)
		sim:check("hub: avatar receives slot and walk speed",
			root ~= nil and runner.serverPlayer:GetAttribute("SimpleSoccerHubSlot") ~= nil
				and humanoid.WalkSpeed == 16)
		sim:check("hub: avatar is positioned on the spawn ring",
			root ~= nil and math.abs(math.sqrt(root.Position.X^2 + root.Position.Z^2) - 23.5) < 0.1)
	end

	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		local originalTransparency = root and root.Transparency
		local originalAnchored = root and root.Anchored
		runner.serverPlayer:SetAttribute("SimpleSoccerInMatch", true)
		sim:run(0.15)
		sim:check("hub: player avatar remains loaded during a 2D match",
			runner.serverPlayer.Character == character and root ~= nil and root.Parent == character)
		sim:check("hub: avatar is hidden and frozen during the match",
			root ~= nil and root.Transparency == 1 and root.Anchored == true and root.CanCollide == false)
		runner.serverPlayer:SetAttribute("SimpleSoccerInMatch", nil)
		sim:run(0.15)
		sim:check("hub: avatar is restored when returning to the Hub",
			root ~= nil and root.Transparency == originalTransparency
				and root.Anchored == originalAnchored)
	end

	local clientHub = runner.service("Workspace"):FindFirstChild("SimpleSoccerHub")
	local motion = clientHub and clientHub:FindFirstChild("Motion")
	local movingOrb = motion and motion:FindFirstChild("Orbit01")
	sim:check("hub: centerpiece replicates to client", movingOrb ~= nil)
	if movingOrb then
		local before = movingOrb.Position
		sim:run(1.1)
		local after = movingOrb.Position
		local distance = math.abs(after.X - before.X) + math.abs(after.Y - before.Y)
			+ math.abs(after.Z - before.Z)
		sim:check("hub: orbit animates on rendered frames", distance > 0.05,
			"movement=" .. tostring(distance))
	end

	sim:metric("hub", "geometry_parts", parts, "parts")
	sim:metric("hub", "spawn_points", #markers, "positions")
	sim:finding("The simulator verifies Hub structure and motion; it does not render Roblox Parts or real R15 avatars.")
end

return Scenario
