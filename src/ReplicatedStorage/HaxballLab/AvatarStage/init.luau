-- The 3D player of the profile page: a ViewportFrame with the avatar on a patch of pitch, a ball, gestures and
-- turning by drag. It positions every part itself from the rig's joints (Motor6D or AnimationConstraint), so the
-- gestures need no uploaded animations.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Poses = require(script.Parent:WaitForChild("AvatarPoses"))

local AvatarStage = {}
AvatarStage.__index = AvatarStage

-- The server puts the built avatars here, named by user id.
AvatarStage.Folder = "ProfileAvatars"

local FOV = 30
local RAD = math.pi / 180

local function part(parent, name, size, color, shape)
	local item = Instance.new("Part")
	item.Name = name
	if shape then
		item.Shape = shape
	end
	item.Anchored = true
	item.Size = size
	item.Color = color
	item.Material = Enum.Material.SmoothPlastic
	item.Parent = parent
	return item
end

local function isJoint(item)
	return item:IsA("Motor6D") or item:IsA("AnimationConstraint")
end

-- The two parts of a joint or weld and where it sits on each, or nil.
local function connection(item)
	if item:IsA("Motor6D") or item:IsA("Weld") then
		return item.Part0, item.Part1, item.C0, item.C1
	elseif item:IsA("AnimationConstraint") or item:IsA("RigidConstraint") then
		local a, b = item.Attachment0, item.Attachment1
		if a and b then
			return a.Parent, b.Parent, a.CFrame, b.CFrame
		end
	end
	return nil
end

-- Required body parts and joints for the rig types returned by the avatar service.
local R15_PARTS = {
	"LowerTorso", "UpperTorso", "Head",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}
local R6_PARTS = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }
local R6_JOINTS = { "RootJoint", "Neck", "Left Shoulder", "Right Shoulder", "Left Hip", "Right Hip" }

-- Reads a rig without mutating the source when hideUnlinked is false.
-- A rig is ready only when every body joint is connected back to HumanoidRootPart.
local function readRig(model, hideUnlinked)
	if not model or not model:IsA("Model") then
		return nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid then
		return nil
	end
	local requiredParts, requiredJoints
	if humanoid.RigType == Enum.HumanoidRigType.R15 then
		requiredParts = R15_PARTS
		requiredJoints = { "Root" }
		for _, name in ipairs(Poses.Joints) do
			table.insert(requiredJoints, name)
		end
	elseif humanoid.RigType == Enum.HumanoidRigType.R6 then
		requiredParts, requiredJoints = R6_PARTS, R6_JOINTS
	else
		return nil
	end

	local rig = { root = root, humanoid = humanoid, joints = {}, links = {}, extras = {}, parts = {}, feet = {} }
	local welds = {}
	for _, item in ipairs(model:GetDescendants()) do
		if item:IsA("BasePart") then
			table.insert(rig.parts, item)
			if item.Name == "LeftFoot" or item.Name == "RightFoot"
				or item.Name == "Left Leg" or item.Name == "Right Leg" then
				table.insert(rig.feet, item)
			end
		elseif isJoint(item) or item:IsA("Weld") or item:IsA("RigidConstraint") then
			local a, b, c0, c1 = connection(item)
			if a and b then
				if isJoint(item) then
					table.insert(rig.joints, { name = item.Name, parent = a, child = b, c0 = c0, c1 = c1 })
				else
					table.insert(welds, { a = a, b = b, c0 = c0, c1 = c1 })
				end
			end
		end
	end

	-- Solve joints in dependency order from the root; an out-of-order descendant is retried next pass.
	local solved, ordered = { [root] = true }, {}
	local progress = true
	while progress do
		progress = false
		for _, joint in ipairs(rig.joints) do
			if solved[joint.parent] and not solved[joint.child] then
				solved[joint.child] = true
				table.insert(ordered, joint)
				progress = true
			end
		end
	end
	rig.joints = ordered

	local connectedJoints = {}
	for _, joint in ipairs(ordered) do
		connectedJoints[joint.name] = true
	end
	for _, name in ipairs(requiredJoints) do
		if not connectedJoints[name] then
			return nil
		end
	end
	for _, name in ipairs(requiredParts) do
		local bodyPart = model:FindFirstChild(name, true)
		if not bodyPart or not bodyPart:IsA("BasePart") or not solved[bodyPart] then
			return nil
		end
	end

	-- Accessories: first by weld...
	progress = true
	while progress do
		progress = false
		for _, weld in ipairs(welds) do
			local host, item, offset
			if solved[weld.a] and not solved[weld.b] then
				host, item, offset = weld.a, weld.b, weld.c0 * weld.c1:Inverse()
			elseif solved[weld.b] and not solved[weld.a] then
				host, item, offset = weld.b, weld.a, weld.c1 * weld.c0:Inverse()
			end
			if item then
				solved[item] = true
				table.insert(rig.links, { host = host, part = item, offset = offset })
				progress = true
			end
		end
	end

	-- ...and otherwise by a matching attachment on a solved body part.
	for _, item in ipairs(rig.parts) do
		if not solved[item] then
			for _, own in ipairs(item:GetChildren()) do
				if own:IsA("Attachment") and not solved[item] then
					for _, joint in ipairs(rig.joints) do
						local other = joint.child:FindFirstChild(own.Name)
						if other and other:IsA("Attachment") then
							solved[item] = true
							table.insert(rig.links, { host = joint.child, part = item, offset = other.CFrame * own.CFrame:Inverse() })
							break
						end
					end
				end
			end
			if not solved[item] and hideUnlinked ~= false then
				item.Transparency = 1
			end
		end
	end
	if hideUnlinked ~= false then
		root.Transparency = 1
	end
	return rig
end


-- Exact lowest Y of an oriented box: project its three half-axes onto world Y.
-- This is equivalent to checking all eight corners, without constructing eight CFrames.
local function lowest(cf, size)
	local halfHeight =
		math.abs(cf.RightVector.Y) * size.X * 0.5
		+ math.abs(cf.UpVector.Y) * size.Y * 0.5
		+ math.abs(cf.LookVector.Y) * size.Z * 0.5
	return cf.Position.Y - halfHeight
end

-- Where every part goes for a pose, with the root at the origin.
local function solve(rig, joints)
	local at = { [rig.root] = CFrame.new(0, 0, 0) }
	for _, joint in ipairs(rig.joints) do
		local angle = joints[joint.name]
		local transform = angle and CFrame.Angles(angle[1] * RAD, angle[2] * RAD, angle[3] * RAD) or CFrame.new(0, 0, 0)
		at[joint.child] = at[joint.parent] * joint.c0 * transform * joint.c1:Inverse()
	end
	return at
end

local function floorOf(at, feet)
	local low = math.huge
	for _, item in ipairs(feet) do
		local cf = at[item]
		if cf then
			low = math.min(low, lowest(cf, item.Size))
		end
	end
	return low < math.huge and low or -3
end

-- parent: a GuiObject; x, y, width, height in its pixels; z: ZIndex.
function AvatarStage.new(parent, x, y, width, height, z)
	local self = setmetatable({
		yaw = 0, time = 0, connections = {}, loadConnections = {}, modelConnections = {},
		random = Random.new(), size = { width, height }, loadRevision = 0,
	}, AvatarStage)
	local view = Instance.new("ViewportFrame")
	view.Name = "AvatarStage"
	view.Position = UDim2.fromOffset(x, y)
	view.Size = UDim2.fromOffset(width, height)
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(150, 150, 162)
	view.LightColor = Color3.fromRGB(255, 244, 222)
	view.LightDirection = Vector3.new(0.45, -0.8, 0.55)
	view.ZIndex = z
	view.Parent = parent
	self.view = view
	local world = Instance.new("WorldModel")
	world.Parent = view
	self.world = world
	local camera = Instance.new("Camera")
	camera.FieldOfView = FOV
	camera.Parent = view
	view.CurrentCamera = camera
	self.camera = camera

	-- A finger or the mouse turns the player; a tap without moving asks for another gesture.
	local drag = Instance.new("TextButton")
	drag.Name = "StageDrag"
	drag.Position = view.Position
	drag.Size = view.Size
	drag.BackgroundTransparency = 1
	drag.AutoButtonColor = false
	drag.Selectable = false
	drag.Text = ""
	drag.ZIndex = z + 1
	drag.Parent = parent
	self.drag = drag
	local function isPointer(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	local last, moved = nil, 0
	table.insert(self.connections, drag.InputBegan:Connect(function(input)
		if isPointer(input) then
			last, moved = input.Position.X, 0
		end
	end))
	table.insert(self.connections, UserInputService.InputChanged:Connect(function(input)
		if last and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position.X - last
			last = input.Position.X
			moved += math.abs(delta)
			self.yaw += delta * 0.6
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			self.stick = math.abs(input.Position.X) > 0.2 and input.Position.X or 0
		end
	end))
	table.insert(self.connections, UserInputService.InputEnded:Connect(function(input)
		if last and isPointer(input) then
			last = nil
		end
	end))
	table.insert(self.connections, drag.Activated:Connect(function()
		if moved < 6 and not self.gesture then
			self:play()
		end
	end))
	return self
end

-- Grass disc with its chalk ring and a gold rim, and the ball. Sized from the player's height.
function AvatarStage:_scenery(height)
	local floor = Instance.new("Model")
	floor.Name = "Scenery"
	floor.Parent = self.world
	local radius = height * 0.52
	local flat = CFrame.Angles(0, 0, math.pi / 2)
	local function disc(name, r, top, thick, color)
		local item = part(floor, name, Vector3.new(thick, r * 2, r * 2), color, Enum.PartType.Cylinder)
		item.CFrame = CFrame.new(0, top - thick / 2, 0) * flat
	end
	disc("Rim", radius * 1.06, -0.12, 0.3, Color3.fromRGB(247, 196, 72))
	disc("Grass", radius, -0.02, 0.2, Color3.fromRGB(35, 96, 52))
	disc("Ring", radius * 0.74, -0.01, 0.02, Color3.fromRGB(214, 232, 212))
	disc("Center", radius * 0.71, 0, 0.02, Color3.fromRGB(42, 108, 58))
	local size = height * 0.17
	self.ball = part(floor, "Ball", Vector3.new(size, size, size), Color3.fromRGB(244, 244, 240), Enum.PartType.Ball)
	-- Twelve dark patches, so the ball reads as a football and is seen to roll.
	self.patches = {}
	local golden = (1 + math.sqrt(5)) / 2
	for _, a in ipairs({ -1, 1 }) do
		for _, b in ipairs({ -1, 1 }) do
			for _, v in ipairs({ { 0, a, b * golden }, { a, b * golden, 0 }, { b * golden, 0, a } }) do
				local scale = size * 0.39 / math.sqrt(1 + golden * golden)
				local spot = part(floor, "Patch", Vector3.new(size * 0.27, size * 0.27, size * 0.27),
					Color3.fromRGB(24, 28, 36), Enum.PartType.Ball)
				table.insert(self.patches, { part = spot, offset = CFrame.new(v[1] * scale, v[2] * scale, v[3] * scale) })
			end
		end
	end
end

-- Takes a copy of the avatar model and puts it on the stage. Returns false when it is not a usable rig.
function AvatarStage:setModel(source)
	if self.destroyed or self.model or not readRig(source, false) then
		return false
	end
	local model = source:Clone()
	local rig = readRig(model, true)
	if not rig then
		model:Destroy()
		return false
	end
	for _, item in ipairs(rig.parts) do
		item.Anchored = true
	end
	self.rig = rig
	local at = solve(rig, {})
	local floor = floorOf(at, rig.feet)
	local head = model:FindFirstChild("Head")
	local top = head and at[head] and (at[head].Position.Y + head.Size.Y / 2) or floor + 5
	self.height = math.max(top - floor, 1)
	self:_scenery(self.height)
	model.Name = "Avatar"
	model.Parent = self.world
	self.model = model
	-- Far enough for a jump above the head and arms stretched to the sides.
	local cover = math.max(self.height * 1.75, self.height * 1.25 * self.size[2] / math.max(self.size[1], 1))
	local distance = cover / 2 / math.tan(FOV * RAD / 2)
	self.camera.CFrame = CFrame.lookAt(Vector3.new(0, self.height, -distance), Vector3.new(0, self.height * 0.66, 0))
	self:play()
	self.step = self.step or RunService.PreRender:Connect(function(dt)
		self:_update(dt)
	end)
	self:_update(0)
	return true
end

function AvatarStage:_clearLoadWatchers()
	self.loadRevision += 1
	for _, connection_ in ipairs(self.loadConnections) do
		connection_:Disconnect()
	end
	table.clear(self.loadConnections)
	for _, connection_ in ipairs(self.modelConnections) do
		connection_:Disconnect()
	end
	table.clear(self.modelConnections)
	self.sourceModel = nil
end

-- The server parents the model only after building it. Its descendants may still replicate
-- over several frames, so wait for a quiet moment and re-check the entire connected joint graph.
function AvatarStage:load(userId, done)
	if self.destroyed or self.model or type(userId) ~= "number" or userId <= 0 or userId % 1 ~= 0 then
		return
	end
	self:_clearLoadWatchers()
	local name = tostring(userId)
	local folder

	local function schedule(source)
		if self.destroyed or self.model or source ~= self.sourceModel then
			return
		end
		self.loadRevision += 1
		local revision = self.loadRevision
		task.delay(0.12, function()
			if self.destroyed or self.model or revision ~= self.loadRevision
				or source ~= self.sourceModel or source.Parent ~= folder then
				return
			end
			if source:GetAttribute("ProfileAvatarReady") ~= true then
				return
			end
			if not readRig(source, false) then
				return
			end
			if self:setModel(source) then
				self:_clearLoadWatchers()
				if done then
					done()
				end
			end
		end)
	end

	local function watchModel(source)
		if self.destroyed or source.Name ~= name or source.Parent ~= folder then
			return
		end
		if self.sourceModel ~= source then
			for _, connection_ in ipairs(self.modelConnections) do
				connection_:Disconnect()
			end
			table.clear(self.modelConnections)
			self.sourceModel = source
			table.insert(self.modelConnections, source.DescendantAdded:Connect(function()
				schedule(source)
			end))
			table.insert(self.modelConnections, source.DescendantRemoving:Connect(function()
				schedule(source)
			end))
			table.insert(self.modelConnections, source:GetAttributeChangedSignal("ProfileAvatarReady"):Connect(function()
				schedule(source)
			end))
		end
		schedule(source)
	end

	local function watchFolder(foundFolder)
		if self.destroyed or folder then
			return
		end
		folder = foundFolder
		table.insert(self.loadConnections, folder.ChildAdded:Connect(watchModel))
		table.insert(self.loadConnections, folder.ChildRemoved:Connect(function(child)
			if child == self.sourceModel then
				for _, connection_ in ipairs(self.modelConnections) do
					connection_:Disconnect()
				end
				table.clear(self.modelConnections)
				self.sourceModel = nil
				self.loadRevision += 1
			end
		end))
		local existing = folder:FindFirstChild(name)
		if existing then
			watchModel(existing)
		end
	end

	local existingFolder = ReplicatedStorage:FindFirstChild(AvatarStage.Folder)
	if existingFolder then
		watchFolder(existingFolder)
	else
		table.insert(self.loadConnections, ReplicatedStorage.ChildAdded:Connect(function(child)
			if child.Name == AvatarStage.Folder then
				watchFolder(child)
			end
		end))
	end
end


-- Starts a gesture: the given one, or a random one different from the last.
function AvatarStage:play(index)
	if not self.model then
		return
	end
	index = index or Poses.pick(self.previous, self.random:NextNumber())
	self.previous, self.gesture, self.time = index, index, 0
	self.view:SetAttribute("Gesture", Poses.Gestures[index].name)
end

function AvatarStage:_update(dt)
	local rig = self.rig
	if not rig then
		return
	end
	self.time += dt
	self.yaw += (self.stick or 0) * dt * 160
	if self.gesture and self.time >= Poses.duration(self.gesture) then
		self.gesture, self.time = nil, 0
		self.view:SetAttribute("Gesture", nil)
	end
	-- Quieto un rato: hace un gesto solo, para que la página no se vea congelada.
	if not self.gesture and self.time >= 8 then
		self:play()
	end
	local pose = self.gesture and Poses.gesture(self.gesture, self.time) or Poses.idle(self.time)
	local at = solve(rig, pose.joints)
	local height = self.height
	-- Feet stay on the grass when the legs bend; `lift` is the jump.
	local rise = pose.lift * height - floorOf(at, rig.feet)
	local turn = CFrame.Angles(0, (self.yaw + pose.yaw) * RAD, 0)
	local base = turn * CFrame.new(0, rise, 0)
	for item, cf in pairs(at) do
		item.CFrame = base * cf
	end
	for _, link in ipairs(rig.links) do
		link.part.CFrame = link.host.CFrame * link.offset
	end
	-- The ball turns with the stage but not with the player's own spins.
	local ball = pose.ball
	local center = CFrame.Angles(0, self.yaw * RAD, 0) * CFrame.new(ball[1] * height, ball[2] * height, ball[3] * height)
	local spin = CFrame.Angles((ball[2] + ball[3]) * 9, ball[1] * 9, 0)
	self.ball.CFrame = center * spin
	for _, patch in ipairs(self.patches) do
		patch.part.CFrame = self.ball.CFrame * patch.offset
	end
end

function AvatarStage:destroy()
	self.destroyed = true
	self:_clearLoadWatchers()
	for _, connection_ in ipairs(self.connections) do
		connection_:Disconnect()
	end
	table.clear(self.connections)
	if self.step then
		self.step:Disconnect()
		self.step = nil
	end
	self.view:Destroy()
	self.drag:Destroy()
end

return AvatarStage
