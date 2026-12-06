-- Frame-rate-independent motion for the floating elements in the 3D HUB, and the camera that presents the
-- plaza behind the menu until the player starts to walk.
local HubPresentation = {}
HubPresentation.__index = HubPresentation

-- Straight down the pitch: the scoreboard sits in the middle, the title and JUGAR frame it.
local CAMERA_EYE = Vector3.new(0, 29, 69)
local CAMERA_TARGET = Vector3.new(0, 4, -10)
local CAMERA_SWAY = 7
local CAMERA_SWAY_SPEED = 0.12

-- True when the local avatar is being told to move.
local function walking(player)
	local character = player and player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.MoveDirection.Magnitude > 0.1 then
		return humanoid
	end
	return nil
end

function HubPresentation:_clearVisualEffects()
	for _, effect in ipairs(self.visualEffects) do
		if effect.Parent then
			effect:Destroy()
		end
	end
	table.clear(self.visualEffects)
	self.visualCamera = nil
end

function HubPresentation:_attachVisualEffects(camera)
	if not camera or self.visualCamera == camera then
		return
	end
	self:_clearVisualEffects()
	self.visualCamera = camera

	-- Roblox has no user-installed desktop shader pipeline. These native, per-camera effects
	-- provide a restrained warm grade without changing GUI colours or the 2D match renderer.
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "SimpleSoccerHubColorGrade"
	grade.Brightness = 0
	grade.Contrast = 0.12
	grade.Saturation = 0.08
	grade.TintColor = Color3.fromRGB(255, 242, 225)
	grade.Parent = camera
	self.visualEffects[#self.visualEffects + 1] = grade

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "SimpleSoccerHubBloom"
	bloom.Intensity = 0.16
	bloom.Size = 30
	bloom.Threshold = 1.25
	bloom.Parent = camera
	self.visualEffects[#self.visualEffects + 1] = bloom

	local sunRays = Instance.new("SunRaysEffect")
	sunRays.Name = "SimpleSoccerHubSunRays"
	sunRays.Intensity = 0.08
	sunRays.Spread = 0.78
	sunRays.Parent = camera
	self.visualEffects[#self.visualEffects + 1] = sunRays
end

function HubPresentation.new(runService, world, player)
	local hub = world:WaitForChild("SimpleSoccerHub", 15)
	assert(hub, "Simple Soccer 3D HUB did not replicate")
	local motion = hub:WaitForChild("Motion", 10)
	assert(motion, "Simple Soccer HUB motion folder is missing")

	local self = setmetatable({ active = true, elapsed = 0, entries = {}, connection = nil, world = world,
		player = player, runService = runService, presenting = true, visualCamera = nil, visualEffects = {} }, HubPresentation)
	self:_attachVisualEffects(world.CurrentCamera)
	for _, part in ipairs(motion:GetChildren()) do
		if part:IsA("BasePart") then
			self.entries[#self.entries + 1] = {
				part = part,
				radius = part:GetAttribute("OrbitRadius") or 0,
				baseY = part:GetAttribute("BaseY") or part.Position.Y,
				phase = part:GetAttribute("OrbitPhase") or 0,
				speed = part:GetAttribute("OrbitSpeed") or 0,
				bob = part:GetAttribute("BobHeight") or 0,
				bobSpeed = part:GetAttribute("BobSpeed") or 1,
				bobPhase = part:GetAttribute("BobPhase") or part:GetAttribute("OrbitPhase") or 0,
				pulse = part:GetAttribute("Pulse") or 0,
				baseSize = part.Size,
			}
		end
	end

	self:_connect()
	return self
end

function HubPresentation:_connect()
	if not self.active or self.connection then
		return
	end
	self.connection = self.runService.RenderStepped:Connect(function(dt)
		self.elapsed += math.min(dt, 1 / 20)
		for _, entry in ipairs(self.entries) do
			if entry.part.Parent then
				local angle = entry.phase + self.elapsed * entry.speed
				local y = entry.baseY + math.sin(self.elapsed * entry.bobSpeed + entry.bobPhase) * entry.bob
				local pulse = 1 + math.sin(self.elapsed * 1.7 + entry.phase) * entry.pulse
				entry.part.Position = Vector3.new(math.cos(angle) * entry.radius, y, math.sin(angle) * entry.radius)
				entry.part.Size = Vector3.new(entry.baseSize.X * pulse, entry.baseSize.Y * pulse, entry.baseSize.Z * pulse)
			end
		end
		self:_present()
	end)
end

function HubPresentation:_disconnect()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
end

function HubPresentation:_present()
	local camera = self.world.CurrentCamera
	if not camera then
		return
	end
	self:_attachVisualEffects(camera)
	if not self.presenting then
		return
	end
	local humanoid = walking(self.player)
	if humanoid then
		-- From the first step on, Roblox's own camera follows the avatar.
		self.presenting = false
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = humanoid
		return
	end
	local sway = math.sin(self.elapsed * CAMERA_SWAY_SPEED) * CAMERA_SWAY
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(CAMERA_EYE + Vector3.new(sway, 0, 0), CAMERA_TARGET)
end

function HubPresentation:setActive(active)
	local wanted = active == true
	if wanted == self.active then
		return
	end
	if wanted then
		-- Back from a match: show the plaza again and restore its camera effects.
		self.active = true
		self.presenting = true
		self:_attachVisualEffects(self.world.CurrentCamera)
		self:_connect()
	else
		-- The 2D match does not need Hub animation or its per-frame callback.
		self.active = false
		self:_disconnect()
		self:_clearVisualEffects()
	end
end

function HubPresentation:Destroy()
	self:_disconnect()
	self:_clearVisualEffects()
	table.clear(self.entries)
end

return HubPresentation
