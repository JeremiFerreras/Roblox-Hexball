-- Server-owned 3D HUB, R15 avatar lifecycle and 28-player spawn allocation.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubWorld = require(script.Parent:WaitForChild("HubWorld"))

local AVATAR_RULES = {
	AvatarRules = {
		AvatarAnimationRules = {
			AnimationPacksMode = Enum.AvatarSettingsAnimationPacksMode.PlayerChoice,
		},
	},
}

local RESPAWN_DELAY = 3
local RETRY_DELAY = 4
local MAX_LOAD_ATTEMPTS = 3
local slotsByPlayer, occupiedSlots = {}, {}
local loadingPlayers, loadAttempts = {}, {}
local loadCharacter

Players.CharacterAutoLoads = false
local hub = HubWorld.build()
hub:SetAttribute("HubWorldReady", true)

local gameFolder = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
gameFolder:SetAttribute("SimpleSoccerHubReady", true)

local function claimSlot(player)
	local existing = slotsByPlayer[player]
	if existing then
		return existing
	end
	for slot = 1, HubWorld.SPAWN_COUNT do
		if not occupiedSlots[slot] then
			occupiedSlots[slot] = player
			slotsByPlayer[player] = slot
			player:SetAttribute("SimpleSoccerHubSlot", slot)
			return slot
		end
	end
	return nil
end

local function placeCharacter(player, character)
	if character:GetAttribute("SimpleSoccerHubPlaced") then
		return
	end
	local slot = claimSlot(player)
	if not slot then
		warn("Simple Soccer HUB has no free spawn slot for " .. player.Name)
		return
	end
	character:SetAttribute("SimpleSoccerHubPlaced", true)
	character:MoveTo(HubWorld.getSpawnPosition(slot))

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		humanoid = character:WaitForChild("Humanoid", 10)
	end
	if not humanoid then
		warn("Simple Soccer HUB avatar has no Humanoid for " .. player.Name)
		return
	end
	humanoid.WalkSpeed = 16
	humanoid.AutoRotate = true
	humanoid.Died:Connect(function()
		task.delay(RESPAWN_DELAY, function()
			if player.Parent and not player:GetAttribute("SimpleSoccerInMatch") then
				loadCharacter(player)
			end
		end)
	end)
end

loadCharacter = function(player)
	if not player.Parent or loadingPlayers[player] then
		return
	end
	if not claimSlot(player) then
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		return
	end
	loadingPlayers[player] = true
	loadAttempts[player] = (loadAttempts[player] or 0) + 1
	local ok, failure = pcall(function()
		player:LoadCharacterWithAvatarRulesAsync(AVATAR_RULES)
	end)
	loadingPlayers[player] = nil

	if not ok then
		warn("Simple Soccer R15 avatar load failed for " .. player.Name .. ": " .. tostring(failure))
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		if loadAttempts[player] < MAX_LOAD_ATTEMPTS and player.Parent then
			task.delay(RETRY_DELAY, function()
				loadCharacter(player)
			end)
		end
		return
	end

	local character = player.Character
	if character then
		placeCharacter(player, character)
		player:SetAttribute("SimpleSoccerHubCharacterReady", true)
		loadAttempts[player] = 0
	else
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
	end
end

local function onPlayerAdded(player)
	if slotsByPlayer[player] then
		return
	end
	if not claimSlot(player) then
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		return
	end
	player.CharacterAdded:Connect(function(character)
		placeCharacter(player, character)
	end)
	task.spawn(function()
		loadCharacter(player)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	local slot = slotsByPlayer[player]
	if slot then
		occupiedSlots[slot] = nil
	end
	slotsByPlayer[player] = nil
	loadingPlayers[player] = nil
	loadAttempts[player] = nil
end)

for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
