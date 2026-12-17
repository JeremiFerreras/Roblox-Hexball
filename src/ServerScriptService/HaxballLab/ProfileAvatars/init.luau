-- Builds the avatar model the profile page shows and publishes it in ReplicatedStorage, where clients copy it.
-- The game spawns no characters, so it is built from the user id. Without it the page keeps the avatar picture.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfileAvatars = {}

local folder = Instance.new("Folder")
folder.Name = "ProfileAvatars"
folder.Parent = ReplicatedStorage

local pending = {}
-- Players still here: a build that ends after its player left is thrown away.
local wanted = {}

-- Yields.
function ProfileAvatars.ensure(userId)
	local name = tostring(userId)
	wanted[userId] = true
	if userId <= 0 or pending[userId] or folder:FindFirstChild(name) then
		return
	end
	pending[userId] = true
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromUserIdAsync(userId)
	end)
	pending[userId] = nil
	if not ok then
		warn("Profile avatar unavailable for " .. name .. ": " .. tostring(model))
		return
	end
	if not wanted[userId] then
		model:Destroy()
		return
	end
	for _, item in ipairs(model:GetDescendants()) do
		if item:IsA("LuaSourceContainer") then
			item:Destroy()
		end
	end
	model.Name = name
	model.Parent = folder
end

function ProfileAvatars.release(userId)
	wanted[userId] = nil
	local model = folder:FindFirstChild(tostring(userId))
	if model then
		model:Destroy()
	end
end

return ProfileAvatars
