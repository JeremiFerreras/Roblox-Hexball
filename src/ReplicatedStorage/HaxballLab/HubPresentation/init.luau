-- Frame-rate-independent motion for the floating elements in the 3D HUB, and the camera that presents the
-- plaza behind the menu until the player starts to walk.
local HubPresentation = {}
HubPresentation.__index = HubPresentation

-- Straight down the pitch: the scoreboard sits in the middle, the title and JUGAR frame it.
local CAMERA_EYE = Vector3.new(0, 29, 69)
local CAMERA_TARGET = Vector3.new(0, 4, -10)
local CAMERA_SWAY = 7
local CAMERA_SWAY_SPEED = 0.12

-- Where the camera ends up behind the avatar, matching Roblox's own follow camera closely enough that the hand-off is invisible.
local FOLLOW_BACK = 11
local FOLLOW_UP = 4.6
local FOLLOW_FOCUS_UP = 1.8
local LEAVE_TIME = 1.35 -- presentation shot -> behind the avatar
local RETURN_TIME = 0.9 -- anything else -> presentation shot

local function smooth(alpha)
	alpha = math.clamp(alpha, 0, 1)
	return alpha * alpha * (3 - 2 * alpha)
end

local function mix(a, b, alpha)
	return Vector3.new(a.X + (b.X - a.X) * alpha, a.Y + (b.Y - a.Y) * alpha, a.Z + (b.Z - a.Z) * alpha)
end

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
		player = player, runService = runService, presenting = true, blend = nil, visualCamera = nil, visualEffects = {} }, HubPresentation)
	self:_attachVisualEffects(world.CurrentCamera)
	for _, part in ipairs(motion:GetChildren()) do
		if part:IsA("BasePart") then
			self.entries[#self.entries + 1] = {
				part = part,
				radius = part:GetAttribute("OrbitRadius") or 0,
				centerX = part:GetAttribute("CenterX") or 0,
				centerZ = part:GetAttribute("CenterZ") or 0,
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
				entry.part.Position = Vector3.new(entry.centerX + math.cos(angle) * entry.radius, y,
					entry.centerZ + math.sin(angle) * entry.radius)
				entry.part.Size = Vector3.new(entry.baseSize.X * pulse, entry.baseSize.Y * pulse, entry.baseSize.Z * pulse)
			end
		end
		self:_present(math.min(dt, 1 / 20))
	end)
end

function HubPresentation:_disconnect()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
end

-- The shot used behind the menu, with its slow sideways drift.
function HubPresentation:_presentationShot()
	local sway = math.sin(self.elapsed * CAMERA_SWAY_SPEED) * CAMERA_SWAY
	return Vector3.new(CAMERA_EYE.X + sway, CAMERA_EYE.Y, CAMERA_EYE.Z), CAMERA_TARGET
end

-- Remember where the camera is now so the next shot can glide away from it instead of cutting.
function HubPresentation:_beginBlend(camera, duration, toAvatar)
	local from = camera.CFrame
	local ahead = from.Position + from.LookVector
	local flatX, flatZ = from.LookVector.X, from.LookVector.Z
	local flat = math.sqrt(flatX * flatX + flatZ * flatZ)
	self.blend = {
		time = 0,
		duration = duration,
		eye = from.Position,
		target = Vector3.new(from.Position.X + (ahead.X - from.Position.X) * 40,
			from.Position.Y + (ahead.Y - from.Position.Y) * 40, from.Position.Z + (ahead.Z - from.Position.Z) * 40),
		toAvatar = toAvatar,
		heading = flat > 0.01 and Vector3.new(flatX / flat, 0, flatZ / flat) or Vector3.new(0, 0, -1),
	}
end

function HubPresentation:_present(dt)
	local camera = self.world.CurrentCamera
	if not camera then
		return
	end
	self:_attachVisualEffects(camera)

	local blend = self.blend
	if blend and blend.toAvatar then
		-- Leaving the plaza shot: fly from where the camera is to the spot behind the avatar, then hand over.
		local humanoid = blend.humanoid
		local character = humanoid and humanoid.Parent
		local root = character and character:FindFirstChild("HumanoidRootPart")
		blend.time += dt
		if not root or blend.time >= blend.duration then
			self.blend = nil
			camera.CameraType = Enum.CameraType.Custom
			camera.CameraSubject = humanoid
			return
		end
		local place = root.Position
		local eye = Vector3.new(place.X - blend.heading.X * FOLLOW_BACK, place.Y + FOLLOW_UP,
			place.Z - blend.heading.Z * FOLLOW_BACK)
		local focus = Vector3.new(place.X, place.Y + FOLLOW_FOCUS_UP, place.Z)
		local alpha = smooth(blend.time / blend.duration)
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(mix(blend.eye, eye, alpha), mix(blend.target, focus, alpha))
		return
	end

	if not self.presenting then
		return
	end
	local humanoid = walking(self.player)
	if humanoid then
		self.presenting = false
		local character = humanoid.Parent
		if character and character:FindFirstChild("HumanoidRootPart") then
			self:_beginBlend(camera, LEAVE_TIME, true)
			self.blend.humanoid = humanoid
			camera.CameraType = Enum.CameraType.Scriptable
		else
			camera.CameraType = Enum.CameraType.Custom
			camera.CameraSubject = humanoid
		end
		return
	end
	local eye, target = self:_presentationShot()
	if blend then
		-- Coming back to the plaza shot (end of a match): glide in rather than jump.
		blend.time += dt
		local alpha = smooth(blend.time / blend.duration)
		if blend.time >= blend.duration then
			self.blend = nil
		else
			eye, target = mix(blend.eye, eye, alpha), mix(blend.target, target, alpha)
		end
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(eye, target)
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
		self.blend = nil
		local camera = self.world.CurrentCamera
		self:_attachVisualEffects(camera)
		if camera then
			self:_beginBlend(camera, RETURN_TIME, false)
		end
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
