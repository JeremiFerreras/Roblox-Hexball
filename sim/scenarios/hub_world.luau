local Scenario = { title = "HUB 3D · plaza de estadio, R15, cámara y movimiento" }

function Scenario.run(sim)
	local hub = sim.server.service("Workspace"):FindFirstChild("SimpleSoccerHub")
	sim:check("hub: server builds the 3D scene before players join", hub ~= nil)
	if not hub then return end

	local spawnFolder = hub:FindFirstChild("SpawnPoints")
	local markers = spawnFolder and spawnFolder:GetChildren() or {}
	sim:check("hub: exactly 28 spawn markers", #markers == 28, "found " .. tostring(#markers))
	local solidNames = {
		HubFloor = true, Wall = true, Barrier = true, Step = true, Planter = true,
		Bench = true, BenchBack = true, BenchLeg = true,
		Post = true, BackPost = true, SideNet = true, Rail = true, Crossbar = true, BackBar = true,
		BackNet = true, TopNet = true,
		Seat = true, SeatBack = true, BackWall = true, RoofPost = true,
		Leg = true, Screen = true, TopTrim = true, BottomTrim = true, RedTrim = true, BlueTrim = true,
		Base = true, Pole = true, Trunk = true,
		BallRackBase = true, BallRackOuterRail = true, BallRackEnd = true,
		PracticeBall = true, RackBall = true, TrainingPylon = true,
		ClimbStep = true, ClimbPillar = true, ClimbTop = true, FountainBasin = true, FountainPillar = true,
		FountainBowl = true, KioskCounter = true, KioskBack = true, KioskPost = true, TipPole = true, TipBoard = true,
	}
	local dynamicNames = { PracticeBall = true, RackBall = true, TrainingPylon = true }
	local parts, all, dynamicParts = 0, {}, 0
	for _, item in ipairs(hub:GetDescendants()) do
		if item:IsA("BasePart") then
			parts += 1
			all[#all + 1] = item
			local isDynamic = dynamicNames[item.Name] == true
			if isDynamic then dynamicParts += 1 end
			sim:check("hub: scenery is anchored while loose props stay dynamic",
				item.Anchored == (not isDynamic), item.Name)
			sim:check("hub: structural objects and loose props collide with players",
				item.CanCollide == (solidNames[item.Name] == true), item.Name)
			sim:check("hub: scenery does not capture touches", item.CanTouch == false, item.Name)
		end
	end
	sim:check("hub: server-physics props are present", dynamicParts == 13, "dynamic=" .. tostring(dynamicParts))
	sim:check("hub: geometry version includes the lobby activities", hub:GetAttribute("HubGeometryVersion") == 5)
	sim:check("hub: detail stays within part budget", parts >= 250 and parts <= 700, "parts=" .. tostring(parts))
	-- Roblox keeps a Ball part round whatever size it is given, so a "flattened" one ends up a pebble.
	for _, item in ipairs(all) do
		if item:IsA("Part") and item.Shape == sim.enum.PartType.Ball then
			local size = item.Size
			sim:check("hub: every ball is asked to be round", size.X == size.Y and size.Y == size.Z, item.Name)
		end
	end
	local shadowCasters = 0
	for _, item in ipairs(all) do
		if item.CastShadow then
			shadowCasters += 1
			local size = item.Size
			sim:check("hub: only big solid pieces cast shadows", math.min(size.X, size.Y, size.Z) >= 0.9, item.Name)
		end
	end
	sim:check("hub: shadow casters stay few", shadowCasters <= 170, tostring(shadowCasters))
	sim:check("hub: the whole plaza is always streamed",
		hub.ModelStreamingMode == sim.enum.ModelStreamingMode.Persistent)
	local floor = hub:FindFirstChild("HubFloor")
	sim:check("hub: the floor that collides is the visible plaza",
		floor ~= nil and floor.Transparency == 0 and floor.Size.X >= 100 and floor.Size.Z >= 100
			and floor.Position.Y + floor.Size.Y / 2 == 2)
	for _, name in ipairs({ "Pitch", "NorthGoal", "SouthGoal", "RedStand", "BlueStand", "Scoreboard", "Boundary", "TrainingEquipment" }) do
		sim:check("hub: plaza has its " .. name, hub:FindFirstChild(name) ~= nil)
	end
	local activities = hub:FindFirstChild("Activities")
	sim:check("hub: plaza has an activities area", activities ~= nil)
	local climbPads, climbSteps, fountainParts, kiosks, tips, hops, targets = 0, 0, 0, 0, 0, 0, 0
	for _, item in ipairs(hub:GetDescendants()) do
		if item.Name == "CelebratePrompt" and item:IsA("ProximityPrompt") then
			climbPads += 1
			sim:check("hub: trophy pad prompt is instant and short-range",
				item.HoldDuration == 0 and item.MaxActivationDistance <= 12 and item.ActionText == "CELEBRAR")
		elseif item.Name == "ClimbStep" then climbSteps += 1
		elseif item.Name:sub(1, 8) == "Fountain" then fountainParts += 1
		elseif item.Name == "KioskCounter" then kiosks += 1
		elseif item.Name == "TipBoard" then tips += 1
		elseif item.Name == "HopTile" then hops += 1
		elseif item.Name == "TargetRing" then targets += 1
		end
	end
	sim:check("hub: two climbs with a trophy pad each", climbPads == 2 and climbSteps == 10,
		tostring(climbPads) .. "/" .. tostring(climbSteps))
	sim:check("hub: fountain, two kiosks and two notice boards", fountainParts >= 4 and kiosks == 2 and tips == 2)
	sim:check("hub: hopscotch squares and goal targets are painted", hops == 12 and targets == 8,
		tostring(hops) .. "/" .. tostring(targets))
	local practiceBall = hub:FindFirstChild("PracticeBall")
	local kickPrompt = practiceBall and practiceBall:FindFirstChildOfClass("ProximityPrompt")
	local equipment = hub:FindFirstChild("TrainingEquipment")
	local rackBallCount, pylonCount = 0, 0
	if equipment then
		for _, item in ipairs(equipment:GetDescendants()) do
			if item.Name == "RackBall" then rackBallCount += 1 end
			if item.Name == "TrainingPylon" then pylonCount += 1 end
		end
	end
	sim:check("hub: red and blue ball racks exist",
		equipment ~= nil and equipment:FindFirstChild("RedBallRack") ~= nil
			and equipment:FindFirstChild("BlueBallRack") ~= nil)
	sim:check("hub: six movable rack balls are available", rackBallCount == 6, tostring(rackBallCount))
	sim:check("hub: six knockable training pylons are available", pylonCount == 6, tostring(pylonCount))
	sim:check("hub: practice ball is physical but separate from match physics",
		practiceBall ~= nil and practiceBall.Anchored == false and practiceBall.CanCollide == true
			and practiceBall.CanTouch == false and practiceBall.Shape == sim.enum.PartType.Ball)
	sim:check("hub: practice ball has a short-range kick interaction",
		kickPrompt ~= nil and kickPrompt.ActionText == "PATEAR"
			and kickPrompt.MaxActivationDistance <= 8 and kickPrompt.HoldDuration == 0)
	local scoreboard = hub:FindFirstChild("Scoreboard")
	local screen = scoreboard and scoreboard:FindFirstChild("Screen")
	local title = screen and screen:FindFirstChild("Title")
	sim:check("hub: the scoreboard names the game on the face turned to the plaza",
		title ~= nil and title.Face == sim.enum.NormalId.Back and title:FindFirstChild("Name") ~= nil
			and title:FindFirstChild("Name").Text == "SIMPLE SOCCER")

	local sumX = 0
	local quadrantCounts = { ["-1,-1"] = 0, ["1,-1"] = 0, ["-1,1"] = 0, ["1,1"] = 0 }
	for _, marker in ipairs(markers) do
		sumX += marker.Position.X
		local sx = marker.Position.X < 0 and -1 or 1
		local sz = marker.Position.Z < 0 and -1 or 1
		local quadrant = tostring(sx) .. "," .. tostring(sz)
		quadrantCounts[quadrant] += 1
		sim:check("hub: spawns are distributed around the four social corners",
			math.abs(marker.Position.X) >= 40 and math.abs(marker.Position.Z) >= 40,
			string.format("%g %g", marker.Position.X, marker.Position.Z))
	end
	for quadrant, count in pairs(quadrantCounts) do
		sim:check("hub: each social corner has seven arrival slots", count == 7,
			quadrant .. "=" .. tostring(count))
	end
	-- Everything but the trees must have a twin on the other side of the pitch.
	local twins, lonely = {}, 0
	local function key(item, flip)
		local p, s = item.Position, item.Size
		return string.format("%s|%.1f|%.1f|%.1f|%.1f|%.1f|%.1f", item.Shape.Name, flip and -p.X or p.X, p.Y, p.Z, s.X, s.Y, s.Z)
	end
	local plain = {}
	for _, item in ipairs(all) do
		if item.Shape ~= sim.enum.PartType.Ball and item.Material ~= sim.enum.Material.Wood and item.Transparency < 1 then
			plain[#plain + 1] = item
			twins[key(item, false)] = true
		end
	end
	for _, item in ipairs(plain) do
		if math.abs(item.Position.X) > 0.3 and not twins[key(item, true)] then
			lonely += 1
		end
	end
	sim:check("hub: the plaza mirrors left and right", lonely == 0, tostring(lonely) .. " parts without a twin")
	sim:check("hub: arrival clusters are balanced around the plaza", math.abs(sumX) < 1e-6, tostring(sumX))
	for first = 1, #markers do
		for second = first + 1, #markers do
			local gap = (markers[first].Position - markers[second].Position).Magnitude
			sim:check("hub: no two spawns overlap", gap >= 3.9, tostring(gap))
		end
	end

	-- The geometry as data, so the plaza can be drawn and looked at outside Studio.
	for _, item in ipairs(all) do
		if item.Transparency < 1 then
			local p, s, o, c = item.Position, item.Size, item.Orientation, item.Color
			print(string.format("HUBPART|%s|%.2f,%.2f,%.2f|%.2f,%.2f,%.2f|%.2f,%.2f|%d,%d,%d|%.2f|%s", item.Shape.Name,
				p.X, p.Y, p.Z, s.X, s.Y, s.Z, o.Y, o.Z, math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5),
				math.floor(c.B * 255 + 0.5), item.Transparency, item.Material.Name))
		end
	end

	local runner = sim:addPlayer("HubRunner")
	sim:run(0.8)
	local character = runner.serverPlayer.Character
	local resetSettings = sim.system.record(runner.service("StarterGui")).world.coreSettings
	sim:check("hub: Roblox reset is disabled after the main client initializes",
		resetSettings ~= nil and resetSettings.ResetButtonCallback == false)
	sim:check("hub: automatic character loading is disabled", sim.server.service("Players").CharacterAutoLoads == false)
	sim:check("hub: server creates the avatar", character ~= nil)
	sim:check("hub: server confirms the character is fully prepared",
		runner.serverPlayer:GetAttribute("SimpleSoccerHubCharacterReady") == true
			and runner.serverPlayer:GetAttribute("SimpleSoccerHubCharacterError") == nil)
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		sim:check("hub: character rig is R15",
			character:GetAttribute("SimulationAvatarRig") == "R15"
				and humanoid ~= nil and humanoid.RigType == sim.enum.HumanoidRigType.R15)
		sim:check("hub: avatar receives slot and walk speed",
			root ~= nil and runner.serverPlayer:GetAttribute("SimpleSoccerHubSlot") ~= nil
				and humanoid.WalkSpeed == 16)
		sim:check("hub: avatar spawns in a social corner",
			root ~= nil and math.abs(root.Position.X) >= 40 and math.abs(root.Position.Z) >= 40
				and root.Position.Y > 2)
	end

	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		local originalTransparency = root and root.Transparency
		local originalAnchored = root and root.Anchored
		runner.serverPlayer:SetAttribute("SimpleSoccerInMatch", true)
		sim:run(0.15)
		local latePart = sim.system.create(runner, "Part", "LateAccessoryPart")
		latePart.Transparency = 0.25
		latePart.CanCollide = true
		latePart.Anchored = false
		latePart.Parent = character
		sim:run(0.05)
		sim:check("hub: newly added avatar parts are hidden without rescanning the rig",
			latePart.Transparency == 1 and latePart.CanCollide == false)
		sim:check("hub: player avatar remains loaded during a 2D match",
			runner.serverPlayer.Character == character and root ~= nil and root.Parent == character)
		sim:check("hub: avatar is hidden and frozen during the match",
			root ~= nil and root.Transparency == 1 and root.Anchored == true and root.CanCollide == false)
		sim:check("hub: Roblox reset remains disabled during a 2D match",
			resetSettings ~= nil and resetSettings.ResetButtonCallback == false)

		runner.serverPlayer:SetAttribute("SimpleSoccerInMatch", nil)
		sim:run(0.15)
		sim:check("hub: newly added avatar parts restore their original properties",
			latePart.Transparency == 0.25 and latePart.CanCollide == true and latePart.Anchored == false)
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

	local camera = runner.service("Workspace").CurrentCamera
	local grade = camera and camera:FindFirstChildOfClass("ColorCorrectionEffect")
	local bloom = camera and camera:FindFirstChildOfClass("BloomEffect")
	local sunRays = camera and camera:FindFirstChildOfClass("SunRaysEffect")
	local lighting = sim.server.service("Lighting")
	local atmosphere = lighting:FindFirstChildOfClass("Atmosphere")
	sim:check("hub: warm cinematic colour grade is attached to the camera",
		grade ~= nil and grade.Saturation >= 0 and grade.Saturation <= 0.1
			and grade.Contrast >= 0.1 and grade.Contrast <= 0.15)
	sim:check("hub: bloom stays restrained",
		bloom ~= nil and bloom.Intensity >= 0.1 and bloom.Intensity <= 0.2
			and bloom.Threshold >= 1.1)
	sim:check("hub: sunlight rays are enabled with a low intensity",
		sunRays ~= nil and sunRays.Intensity >= 0.05 and sunRays.Intensity <= 0.1
			and sunRays.Spread >= 0.7 and sunRays.Spread <= 0.8)
	sim:check("hub: place-authored Realistic Lighting enables the intended shadow path",
		lighting.LightingStyle.Name == "Realistic" and lighting.GlobalShadows == true
			and lighting.ShadowSoftness >= 0.2 and lighting.ShadowSoftness <= 0.25
			and lighting.PrioritizeLightingQuality == true)
	sim:check("hub: late-afternoon warm light has cool shadow fill",
		lighting.ClockTime >= 16 and lighting.ClockTime <= 17
			and lighting.ColorShift_Top.R > lighting.ColorShift_Top.B
			and lighting.ColorShift_Bottom.B > lighting.ColorShift_Bottom.R)
	sim:check("hub: warm atmosphere adds a controlled sun haze",
		atmosphere ~= nil and atmosphere.Density >= 0.15 and atmosphere.Density <= 0.2
			and atmosphere.Glare > 0.15 and atmosphere.Glare <= 0.3
			and atmosphere.Haze >= 0.8 and atmosphere.Haze <= 1.0)
	sim:check("hub: a presentation camera frames the plaza",
		camera ~= nil and camera.CameraType == sim.enum.CameraType.Scriptable and camera.CFrame ~= nil
			and camera.CFrame.LookVector.Z < -0.8 and camera.CFrame.LookVector.Y < -0.2)
	local localPlayer = runner.service("Players").LocalPlayer
	local avatar = sim.system.create(runner, "Model", "LocalAvatar")
	local walker = sim.system.create(runner, "Humanoid", "Humanoid")
	walker.Parent = avatar
	avatar.Parent = runner.service("Workspace")
	sim.system.setProperty(localPlayer, "Character", avatar)
	sim:fireOn(localPlayer, "CharacterAdded", avatar)
	sim:run(0.05)
	sim:check("hub: reset remains disabled after every character spawn",
		resetSettings ~= nil and resetSettings.ResetButtonCallback == false)
	sim:run(0.25)
	sim:check("hub: standing still keeps the presentation camera",
		camera.CameraType == sim.enum.CameraType.Scriptable)
	sim.system.setProperty(walker, "MoveDirection", sim.types.Vector3.new(0, 0, -1))
	sim:run(0.3)
	sim:check("hub: walking hands the camera to the avatar",
		camera.CameraType == sim.enum.CameraType.Custom and camera.CameraSubject == walker)
	sim.system.setProperty(walker, "MoveDirection", sim.types.Vector3.new(0, 0, 0))
	sim:run(0.3)
	sim:check("hub: the avatar camera stays after stopping", camera.CameraType == sim.enum.CameraType.Custom)

	-- The home screen at the size of the reported Studio window and on a phone, as data to draw over the plaza.
	for _, setup in ipairs({ { "wide", { 1368, 604 } }, { "phone", { 844, 390 } } }) do
		local viewer = sim:addPlayer("Home" .. setup[1], { viewport = setup[2], touch = setup[1] == "phone" })
		sim:waitUntil(15, function()
			return viewer.menu ~= nil and sim:findGui(viewer, "SimpleSoccerBoot") == nil
		end)
		sim:run(1.5)
		sim:screenshot(viewer, "hub-inicio-" .. setup[1])
		local brand = sim:findGui(viewer, "HubBrandPanel")
		local play = sim:findGui(viewer, "PlayButton")
		local online = sim:findGui(viewer, "PlayersOnline")
		local gestures = sim:findGui(viewer, "GesturesButton")
		sim:check("hub gui: social emote entry is available (" .. setup[1] .. ")", gestures ~= nil)
		local width, height = setup[2][1], setup[2][2]
		local at, size = play.AbsolutePosition, play.AbsoluteSize
		sim:check("hub gui: JUGAR is centred at the bottom (" .. setup[1] .. ")",
			math.abs(at.X + size.X / 2 - width / 2) < 4 and at.Y + size.Y / 2 > (height - 58) * 0.68,
			string.format("%g %g %g %g", at.X, at.Y, size.X, size.Y))
		local touchTargetFits = setup[1] == "phone"
			and size.Y >= 40 and size.X >= 128
			or setup[1] ~= "phone" and size.Y >= 44 and size.X >= 220
		sim:check("hub gui: JUGAR is big enough to press (" .. setup[1] .. ")", touchTargetFits,
			string.format("%g x %g", size.X, size.Y))
		sim:check("hub gui: title and JUGAR keep apart (" .. setup[1] .. ")",
			brand.AbsolutePosition.Y + brand.AbsoluteSize.Y < at.Y)
		sim:check("hub gui: the line of players sits under the button (" .. setup[1] .. ")",
			online.AbsolutePosition.Y >= at.Y + size.Y - 2 and string.find(online.Text, "en línea") ~= nil, online.Text)
		sim:check("hub gui: no walking hint is left (" .. setup[1] .. ")", sim:findGui(viewer, "HubSubtitle") == nil)
		for _, item in ipairs(viewer.menu.home:GetDescendants()) do
			if item:IsA("GuiObject") and item.Visible then
				local at, size, color = item.AbsolutePosition, item.AbsoluteSize, item.BackgroundColor3
				local hasText = item:IsA("TextLabel") or item:IsA("TextButton")
				local corner = item:FindFirstChildOfClass("UICorner")
				local stroke = item:FindFirstChildOfClass("UIStroke")
				local limit = item:FindFirstChildOfClass("UITextSizeConstraint")
				local function triple(value)
					return string.format("%d,%d,%d", math.floor(value.R * 255), math.floor(value.G * 255), math.floor(value.B * 255))
				end
				-- name|box|fill|fill transparency|ink|corner|stroke|largest text|left aligned|text
				print(string.format("HUBGUI|%s|%s|%.1f,%.1f,%.1f,%.1f|%s|%.2f|%s|%d|%s|%d|%d|%s", setup[1], item.Name, at.X, at.Y,
					size.X, size.Y, triple(color), item.BackgroundTransparency,
					hasText and triple(item.TextColor3) or "0,0,0", corner and corner.CornerRadius.Offset or 0,
					stroke and string.format("%s,%g,%.2f,%s", triple(stroke.Color), stroke.Thickness, stroke.Transparency,
						stroke.ApplyStrokeMode.Name) or "-",
					limit and limit.MaxTextSize or 14,
					hasText and item.TextXAlignment == sim.enum.TextXAlignment.Left and 1 or 0,
					hasText and string.gsub(item.Text, "\n", "\\n") or ""))
			end
		end
		sim:removePlayer(viewer)
	end

	sim:metric("hub", "geometry_parts", parts, "parts")
	sim:metric("hub", "spawn_points", #markers, "positions")
	sim:finding("The simulator verifies Hub structure and motion; it does not render Roblox Parts or real R15 avatars.")
end

return Scenario
