-- Frame-rate-independent motion for the floating elements in the 3D HUB.
local HubPresentation = {}
HubPresentation.__index = HubPresentation

function HubPresentation.new(runService, world)
	local hub = world:WaitForChild("SimpleSoccerHub", 15)
	assert(hub, "Simple Soccer 3D HUB did not replicate")
	local motion = hub:WaitForChild("Motion", 10)
	assert(motion, "Simple Soccer HUB motion folder is missing")

	local self = setmetatable({ active = true, elapsed = 0, entries = {}, connection = nil }, HubPresentation)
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
				pulse = part:GetAttribute("Pulse") or 0,
				baseSize = part.Size,
			}
		end
	end

	self.connection = runService.RenderStepped:Connect(function(dt)
		if not self.active then
			return
		end
		self.elapsed += math.min(dt, 1 / 20)
		for _, entry in ipairs(self.entries) do
			if entry.part.Parent then
				local angle = entry.phase + self.elapsed * entry.speed
				local y = entry.baseY + math.sin(self.elapsed * entry.bobSpeed + entry.phase) * entry.bob
				local pulse = 1 + math.sin(self.elapsed * 1.7 + entry.phase) * entry.pulse
				entry.part.Position = Vector3.new(math.cos(angle) * entry.radius, y, math.sin(angle) * entry.radius)
				entry.part.Size = Vector3.new(entry.baseSize.X * pulse, entry.baseSize.Y * pulse, entry.baseSize.Z * pulse)
			end
		end
	end)
	return self
end

function HubPresentation:setActive(active)
	self.active = active == true
end

function HubPresentation:Destroy()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
	table.clear(self.entries)
end

return HubPresentation
