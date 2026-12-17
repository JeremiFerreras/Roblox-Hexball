-- Builds the avatar model shown in the profile and publishes it only after its rig is complete.
-- Clients still verify replication readiness because descendants may arrive after the parent model.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfileAvatars = {}

local folder = Instance.new("Folder")
folder.Name = "ProfileAvatars"
folder.Parent = ReplicatedStorage

local pending = {}
-- Players still here: a build that ends after its player left is discarded.
local wanted = {}

local MAX_ATTEMPTS = 3
local RETRY_DELAYS = { 0.5, 1.25 }

local RIGS = {
	[Enum.HumanoidRigType.R15] = {
		parts = {
			"LowerTorso", "UpperTorso", "Head",
			"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
			"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
		},
		joints = {
			"Root", "Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist", "LeftShoulder", "LeftElbow",
			"LeftWrist", "RightHip", "RightKnee", "RightAnkle", "LeftHip", "LeftKnee", "LeftAnkle",
		},
	},
	[Enum.HumanoidRigType.R6] = {
		parts = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" },
		joints = { "RootJoint", "Neck", "Left Shoulder", "Right Shoulder", "Left Hip", "Right Hip" },
	},
}

local function jointEnds(item)
	if item:IsA("Motor6D") or item:IsA("Weld") then
		return item.Part0, item.Part1
	elseif item:IsA("AnimationConstraint") or item:IsA("RigidConstraint") then
		local a, b = item.Attachment0, item.Attachment1
		if a and b then
			return a.Parent, b.Parent
		end
	end
	return nil
end

-- Same readiness rule as the client: every required body part must be reachable from the root
-- through its named joints. Existence alone is not enough; a disconnected limb will not animate.
local function isUsableModel(model)
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return false
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	local rig = humanoid and RIGS[humanoid.RigType]
	if not humanoid or not root or not root:IsA("BasePart") or not rig then
		return false
	end

	local requiredParts = {}
	for _, name in ipairs(rig.parts) do
		local bodyPart = model:FindFirstChild(name, true)
		if not bodyPart or not bodyPart:IsA("BasePart") then
			return false
		end
		requiredParts[name] = bodyPart
	end

	local joints = {}
	for _, item in ipairs(model:GetDescendants()) do
		if item:IsA("Motor6D") or item:IsA("AnimationConstraint") then
			local a, b = jointEnds(item)
			if a and b then
				table.insert(joints, { name = item.Name, parent = a, child = b })
			end
		end
	end

	local solved, connectedNames = { [root] = true }, {}
	local progress = true
	while progress do
		progress = false
		for _, joint in ipairs(joints) do
			if solved[joint.parent] and not solved[joint.child] then
				solved[joint.child] = true
				connectedNames[joint.name] = true
				progress = true
			end
		end
	end

	for _, name in ipairs(rig.joints) do
		if not connectedNames[name] then
			return false
		end
	end
	for _, bodyPart in pairs(requiredParts) do
		if not solved[bodyPart] then
			return false
		end
	end
	return true
end

-- Yields. Multiple requests for the same user share one bounded generation attempt.
function ProfileAvatars.ensure(userId)
	if type(userId) ~= "number" or userId <= 0 or userId % 1 ~= 0 then
		return false
	end
	local name = tostring(userId)
	wanted[userId] = true
	if folder:FindFirstChild(name) then
		return true
	end
	if pending[userId] then
		return false
	end
	pending[userId] = true

	local lastError = "avatar generation did not return a complete R6/R15 rig"
	for attempt = 1, MAX_ATTEMPTS do
		if not wanted[userId] then
			pending[userId] = nil
			return false
		end

		local ok, modelOrError = pcall(function()
			return Players:CreateHumanoidModelFromUserIdAsync(userId)
		end)
		local model = ok and modelOrError or nil
		local checked, usable = pcall(isUsableModel, model)
		if checked and usable then
			if not wanted[userId] then
				model:Destroy()
				pending[userId] = nil
				return false
			end
			-- A duplicate may have been published while this request yielded.
			if folder:FindFirstChild(name) then
				model:Destroy()
				pending[userId] = nil
				return true
			end
			for _, item in ipairs(model:GetDescendants()) do
				if item:IsA("LuaSourceContainer") then
					item:Destroy()
				end
			end
			model.Name = name
			model:SetAttribute("ProfileAvatarReady", true)
			model.Parent = folder
			pending[userId] = nil
			return true
		end

		if model and typeof(model) == "Instance" then
			model:Destroy()
		end
		if not ok then
			lastError = tostring(modelOrError)
		elseif not checked then
			lastError = tostring(usable)
		end
		if attempt < MAX_ATTEMPTS and wanted[userId] then
			task.wait(RETRY_DELAYS[attempt])
		end
	end

	pending[userId] = nil
	if wanted[userId] then
		warn("Profile avatar unavailable for " .. name .. " after " .. MAX_ATTEMPTS .. " attempts: " .. lastError)
	end
	return false
end

function ProfileAvatars.release(userId)
	wanted[userId] = nil
	local model = folder:FindFirstChild(tostring(userId))
	if model then
		model:Destroy()
	end
end

return ProfileAvatars
