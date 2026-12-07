-- Server-owned 3D HUB, R15 avatar lifecycle and 28-player spawn allocation.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubWorld = require(script.Parent:WaitForChild("HubWorld"))

local RESPAWN_DELAY = 3
local RETRY_DELAY = 4
local MAX_LOAD_ATTEMPTS = 3
local slotsByPlayer, occupiedSlots = {}, {}
local loadingPlayers, loadAttempts = {}, {}
local loadCharacter

Players.CharacterAutoLoads = false
local hub = HubWorld.build()
hub:SetAttribute("HubWorldReady", true)

-- Keep every loose HUB prop server-owned so clients cannot author collision outcomes.
for _, descendant in ipairs(hub:GetDescendants()) do
	if descendant:IsA("BasePart") and not descendant.Anchored then
		pcall(function()
			descendant:SetNetworkOwner(nil)
		end)
	end
end

local gameFolder = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
gameFolder:SetAttribute("SimpleSoccerHubReady", true)

-- Independent, server-owned practice ball. It never enters the 2D match simulation.
local practiceBall = hub:FindFirstChild("PracticeBall")
local kickPrompt = practiceBall and practiceBall:FindFirstChildOfClass("ProximityPrompt")
local kickCooldowns = {}
if practiceBall and kickPrompt then
	kickPrompt.Triggered:Connect(function(player)
		if not player.Parent or player:GetAttribute("SimpleSoccerInMatch") == true then
			return
		end
		local now = os.clock()
		if now - (kickCooldowns[player] or 0) < 0.65 then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root or (root.Position - practiceBall.Position).Magnitude > kickPrompt.MaxActivationDistance + 1 then
			return
		end
		local direction = Vector3.new(practiceBall.Position.X - root.Position.X, 0,
			practiceBall.Position.Z - root.Position.Z)
		if direction.Magnitude < 0.05 then
			direction = Vector3.new(0, 0, -1)
		else
			direction = direction.Unit
		end
		kickCooldowns[player] = now
		practiceBall.AssemblyLinearVelocity = direction * 46 + Vector3.new(0, 15, 0)
		practiceBall.AssemblyAngularVelocity = Vector3.new(8, 0, 5)
	end)
end

-- Trophy pads: a short confetti burst for everybody to see. The pieces are loose, short-lived and never touch the match.
local CONFETTI_COLORS = {
	Color3.fromRGB(247, 196, 72), Color3.fromRGB(214, 76, 66), Color3.fromRGB(62, 118, 212),
	Color3.fromRGB(244, 246, 240), Color3.fromRGB(92, 176, 82),
}
local CONFETTI_PIECES, CONFETTI_LIFETIME, CONFETTI_LIMIT = 18, 4.5, 72
local confettiAlive = 0
local celebrateCooldowns = {}

local function burstConfetti(origin)
	if confettiAlive + CONFETTI_PIECES > CONFETTI_LIMIT then
		return
	end
	for index = 1, CONFETTI_PIECES do
		local angle = index * 2.399963 -- golden angle: an even spread without randomness
		local spread = 6 + (index % 5) * 2.2
		local bit = Instance.new("Part")
		bit.Name = "Confetti"
		bit.Size = Vector3.new(0.45, 0.12, 0.3)
		bit.Color = CONFETTI_COLORS[(index % #CONFETTI_COLORS) + 1]
		bit.Material = Enum.Material.Neon
		bit.CanTouch = false
		bit.CanQuery = false
		bit.CastShadow = false
		bit.Position = origin + Vector3.new(0, 3.5, 0)
		bit.Parent = hub
		pcall(function()
			bit:SetNetworkOwner(nil)
		end)
		bit.AssemblyLinearVelocity = Vector3.new(math.cos(angle) * spread, 24 + (index % 4) * 3, math.sin(angle) * spread)
		bit.AssemblyAngularVelocity = Vector3.new(index % 7, 6, index % 5)
		confettiAlive += 1
		task.delay(CONFETTI_LIFETIME, function()
			confettiAlive -= 1
			bit:Destroy()
		end)
	end
end

for _, descendant in ipairs(hub:GetDescendants()) do
	if descendant:IsA("ProximityPrompt") and descendant.Name == "CelebratePrompt" then
		local pad = descendant.Parent
		descendant.Triggered:Connect(function(player)
			if not player.Parent or player:GetAttribute("SimpleSoccerInMatch") == true then
				return
			end
			local now = os.clock()
			if now - (celebrateCooldowns[player] or 0) < 3 then
				return
			end
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root or (root.Position - pad.Position).Magnitude > descendant.MaxActivationDistance + 4 then
				return
			end
			celebrateCooldowns[player] = now
			burstConfetti(pad.Position)
		end)
	end
end

Players.PlayerRemoving:Connect(function(player)
	celebrateCooldowns[player] = nil
end)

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

local visibilityStates = {}

local function saveAndHide(character, descendant, state)
	if descendant:IsA("BasePart") then
		if not state.parts[descendant] then
			state.parts[descendant] = {
				transparency = descendant.Transparency,
				canCollide = descendant.CanCollide,
				anchored = descendant.Anchored,
			}
		end
		descendant.Transparency = 1
		descendant.CanCollide = false
	elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
		if not state.decals[descendant] then
			state.decals[descendant] = descendant.Transparency
		end
		descendant.Transparency = 1
	end
end

local function applyMatchVisibility(player, character)
	if not character then
		return
	end
	local inMatch = player:GetAttribute("SimpleSoccerInMatch") == true
	local saved = visibilityStates[character]
	if inMatch then
		if not saved then
			saved = { parts = {}, decals = {} }
			visibilityStates[character] = saved
		end
		for _, descendant in ipairs(character:GetDescendants()) do
			saveAndHide(character, descendant, saved)
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		if root then
			root.Anchored = true
		end
		return
	end

	if not saved then
		return
	end
	for part, properties in pairs(saved.parts) do
		if part.Parent then
			part.Transparency = properties.transparency
			part.CanCollide = properties.canCollide
			part.Anchored = properties.anchored
		end
	end
	for decal, transparency in pairs(saved.decals) do
		if decal.Parent then
			decal.Transparency = transparency
		end
	end
	visibilityStates[character] = nil
end

local function placeCharacter(player, character)
	if character:GetAttribute("SimpleSoccerHubPlaced") then
		return true
	end

	-- CharacterAdded fires before Roblox finishes parenting/building the rig. LoadCharacterAsync
	-- yields until the character is ready; still validate both required parts before marking it placed.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		humanoid = character:WaitForChild("Humanoid", 15)
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		root = character:WaitForChild("HumanoidRootPart", 15)
	end
	if not humanoid or not root then
		local reason = not humanoid and "Humanoid missing" or "HumanoidRootPart missing"
		warn("Simple Soccer HUB could not prepare " .. player.Name .. "'s avatar: " .. reason)
		return false, reason
	end

	local slot = claimSlot(player)
	if not slot then
		warn("Simple Soccer HUB has no free spawn slot for " .. player.Name)
		return false, "No free HUB spawn slot"
	end

	character:SetAttribute("SimpleSoccerHubPlaced", true)
	character:MoveTo(HubWorld.getSpawnPosition(slot))
	humanoid.WalkSpeed = 16
	humanoid.AutoRotate = true
	character.DescendantAdded:Connect(function(descendant)
		if player:GetAttribute("SimpleSoccerInMatch") ~= true then
			return
		end
		local saved = visibilityStates[character]
		if not saved then
			-- Defensive fallback: if the match state changed before the initial visibility
			-- pass completed, reconcile the whole rig once.
			applyMatchVisibility(player, character)
			return
		end
		-- Hide only the newly added object. Re-scanning every accessory and body part for
		-- each DescendantAdded event turns avatar loading into repeated O(n) walks.
		saveAndHide(character, descendant, saved)
		if descendant:IsA("BasePart") and descendant.Name == "HumanoidRootPart" then
			descendant.Anchored = true
		end
	end)
	applyMatchVisibility(player, character)
	humanoid.Died:Connect(function()
		task.delay(RESPAWN_DELAY, function()
			if player.Parent and not player:GetAttribute("SimpleSoccerInMatch") then
				loadCharacter(player)
			end
		end)
	end)
	return true
end

local function scheduleCharacterRetry(player)
	if loadAttempts[player] < MAX_LOAD_ATTEMPTS and player.Parent then
		task.delay(RETRY_DELAY, function()
			loadCharacter(player)
		end)
	end
end

loadCharacter = function(player)
	if not player.Parent or loadingPlayers[player] then
		return
	end
	if not claimSlot(player) then
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		player:SetAttribute("SimpleSoccerHubCharacterError", "No free HUB spawn slot")
		return
	end

	loadingPlayers[player] = true
	loadAttempts[player] = (loadAttempts[player] or 0) + 1
	player:SetAttribute("SimpleSoccerHubCharacterReady", false)
	player:SetAttribute("SimpleSoccerHubCharacterError", nil)

	-- The HUB uses the player's normal R15 avatar settings. No custom AvatarRules tree is needed;
	-- LoadCharacterAsync is Roblox's standard manual-spawn API when CharacterAutoLoads is disabled.
	local ok, failure = pcall(function()
		player:LoadCharacterAsync()
	end)
	loadingPlayers[player] = nil

	if not player.Parent then
		return
	end

	local character = player.Character
	if not ok then
		local reason = "LoadCharacterAsync failed: " .. tostring(failure)
		warn("Simple Soccer HUB character load failed for " .. player.Name .. ": " .. tostring(failure))
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		player:SetAttribute("SimpleSoccerHubCharacterError", string.sub(reason, 1, 240))
		scheduleCharacterRetry(player)
		return
	end

	if not character then
		local reason = "LoadCharacterAsync completed but Player.Character is nil"
		warn("Simple Soccer HUB character load returned no character for " .. player.Name)
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		player:SetAttribute("SimpleSoccerHubCharacterError", reason)
		scheduleCharacterRetry(player)
		return
	end

	local placed, placementFailure = placeCharacter(player, character)
	if not placed then
		local reason = "Avatar generated but HUB setup failed: " .. tostring(placementFailure)
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		player:SetAttribute("SimpleSoccerHubCharacterError", string.sub(reason, 1, 240))
		scheduleCharacterRetry(player)
		return
	end

	loadAttempts[player] = 0
	player:SetAttribute("SimpleSoccerHubCharacterError", nil)
	player:SetAttribute("SimpleSoccerHubCharacterReady", true)
end

local function onPlayerAdded(player)
	if slotsByPlayer[player] then
		return
	end
	if not claimSlot(player) then
		player:SetAttribute("SimpleSoccerHubCharacterReady", false)
		player:SetAttribute("SimpleSoccerHubCharacterError", "No free HUB spawn slot")
		return
	end
	player:SetAttribute("SimpleSoccerHubCharacterReady", false)
	player:SetAttribute("SimpleSoccerHubCharacterError", nil)
	player.CharacterRemoving:Connect(function(character)
		visibilityStates[character] = nil
	end)
	player:GetAttributeChangedSignal("SimpleSoccerInMatch"):Connect(function()
		applyMatchVisibility(player, player.Character)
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
	kickCooldowns[player] = nil
end)

for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
