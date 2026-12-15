-- Small local-only sound feedback for the interface.
-- The custom WAVs are provided separately; after uploading them to Roblox, set the three
-- SoundService attributes below to their asset IDs. A quiet Creator Store click is the fallback.
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local UiFeedback = {}

local FALLBACK_ASSET_ID = 129059161751944 -- "Clean relaxing click" from the Creator Store.
local ATTRIBUTE_BY_KIND = {
	tap = "SimpleSoccerUiTapId",
	open = "SimpleSoccerUiOpenId",
	select = "SimpleSoccerUiSelectId",
}
local MIX = {
	tap = { volume = 0.16, fallbackSpeed = 0.82, cooldown = 0.035 },
	open = { volume = 0.15, fallbackSpeed = 0.72, cooldown = 0.05 },
	select = { volume = 0.145, fallbackSpeed = 0.88, cooldown = 0.035 },
}

local group = SoundService:FindFirstChild("SimpleSoccerUiFeedback")
if not group then
	group = Instance.new("SoundGroup")
	group.Name = "SimpleSoccerUiFeedback"
	group.Volume = 1
	group.Parent = SoundService
end

local sounds = {}
local lastPlayed = {}
local bound = setmetatable({}, { __mode = "k" })

local function normalizeAssetId(value)
	if type(value) == "number" and value > 0 then
		return tostring(math.floor(value))
	end
	if type(value) == "string" then
		local digits = value:gsub("^rbxassetid://", "")
		if digits:match("^%d+$") and tonumber(digits) and tonumber(digits) > 0 then
			return digits
		end
	end
	return nil
end

local function resolveAsset(kind)
	local attribute = ATTRIBUTE_BY_KIND[kind]
	local customId = attribute and normalizeAssetId(SoundService:GetAttribute(attribute))
	return customId or tostring(FALLBACK_ASSET_ID), customId ~= nil
end

local function preload(sound)
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
	end)
end

local function soundFor(kind)
	local mix = MIX[kind] or MIX.tap
	local assetId, isCustom = resolveAsset(kind)
	local cached = sounds[kind]
	if cached and cached.assetId == assetId then
		return cached.sound
	end

	local sound = cached and cached.sound or Instance.new("Sound")
	sound.Name = "SimpleSoccerUi_" .. kind
	sound.SoundId = "rbxassetid://" .. assetId
	sound.Volume = mix.volume
	sound.PlaybackSpeed = isCustom and 1 or mix.fallbackSpeed
	sound.Looped = false
	sound.SoundGroup = group

	local equalizer = sound:FindFirstChildOfClass("EqualizerSoundEffect")
	if not equalizer then
		equalizer = Instance.new("EqualizerSoundEffect")
		equalizer.Name = "WarmUiTone"
		equalizer.Parent = sound
	end
	-- A little warmth in the body, with the brittle top end rolled back.
	equalizer.LowGain = 1
	equalizer.MidGain = 0
	equalizer.HighGain = -8

	sound.Parent = SoundService
	sounds[kind] = { assetId = assetId, sound = sound }
	preload(sound)
	return sound
end

function UiFeedback.play(kind)
	if not MIX[kind] then
		kind = "tap"
	end
	local now = os.clock()
	local mix = MIX[kind]
	if now - (lastPlayed[kind] or -math.huge) < mix.cooldown then
		return false
	end
	lastPlayed[kind] = now

	local sound = soundFor(kind)
	local ok = pcall(function()
		SoundService:PlayLocalSound(sound)
	end)
	if not ok then
		pcall(function()
			sound:Play()
		end)
	end
	return true
end

function UiFeedback.bind(button, kind)
	if not button or not button:IsA("GuiButton") then
		return false
	end
	kind = MIX[kind] and kind or "tap"
	button:SetAttribute("SimpleSoccerUiSound", kind)
	if bound[button] then
		return true
	end
	bound[button] = true
	button.Activated:Connect(function()
		local selectedKind = button:GetAttribute("SimpleSoccerUiSound")
		UiFeedback.play(selectedKind)
	end)
	return true
end

return UiFeedback
