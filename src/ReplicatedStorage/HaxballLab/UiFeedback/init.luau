-- UI feedback audio: every cue is a region of one uploaded MP3 asset.
-- Set AUDIO_ASSET_ID to the single Roblox audio ID after uploading the MP3.
-- Source inspected: 50.689 s. Region offsets are seconds in that original file.
local AUDIO_ASSET_ID = 99578965821245
local VOICE_COUNT = 6
local HOVER_COOLDOWN = 0.09

local SoundService
local voices = {}
local lastHoverAt = -math.huge
local UiFeedback = {}

local CUES = {
	hover =       { start = 0.555, finish = 0.820, volume = 1.20 },
	click =       { start = 18.915, finish = 19.120, volume = 0.38 },
	release =     { start = 3.040, finish = 3.280, volume = 1.25 },
	confirm =     { start = 34.395, finish = 34.780, volume = 0.40 },
	toggle =      { start = 27.740, finish = 27.980, volume = 0.42 },
	toggleOff =   { start = 29.890, finish = 30.120, volume = 0.82 },
	select =      { start = 36.600, finish = 36.860, volume = 0.40 },
	slide =       { start = 21.075, finish = 21.600, volume = 0.55 },
	back =        { start = 23.240, finish = 23.760, volume = 0.55 },
	panelOpen =   { start = 25.440, finish = 26.280, volume = 0.45 },
	panelClose =  { start = 32.065, finish = 32.880, volume = 0.52 },
}

local function resolveSoundGroup()
	if not SoundService then
		return nil
	end

	-- StadiumAudio creates this master group. Nesting UI under it makes the global volume
	-- slider affect interface feedback without adding another settings category.
	local master = SoundService:FindFirstChild("SimpleSoccerMaster")
	local parent = master or SoundService
	local group = parent:FindFirstChild("SimpleSoccerUI")
		or SoundService:FindFirstChild("SimpleSoccerUI")

	if not group then
		group = Instance.new("SoundGroup")
		group.Name = "SimpleSoccerUI"
		group.Volume = 1
	end
	if group.Parent ~= parent then
		group.Parent = parent
	end
	return group
end

local function initialize()
	if type(AUDIO_ASSET_ID) ~= "number" or AUDIO_ASSET_ID <= 0 then
		return
	end

	SoundService = game:GetService("SoundService")
	local contentProvider = game:GetService("ContentProvider")
	local assetUri = "rbxassetid://" .. tostring(AUDIO_ASSET_ID)
	local preload = {}

	for index = 1, VOICE_COUNT do
		local sound = Instance.new("Sound")
		sound.Name = "SimpleSoccerUIVoice" .. tostring(index)
		sound.SoundId = assetUri
		sound.Volume = 0
		sound.Looped = false
		sound.PlaybackSpeed = 1
		sound.PlaybackRegionsEnabled = true
		sound.Parent = SoundService

		local voice = {
			sound = sound,
			loaded = sound.IsLoaded == true,
			busy = false,
			startedAt = 0,
		}
		sound.Loaded:Connect(function()
			voice.loaded = true
		end)
		sound.Ended:Connect(function()
			voice.busy = false
		end)
		sound.Stopped:Connect(function()
			voice.busy = false
		end)

		table.insert(voices, voice)
		table.insert(preload, sound)
	end

	-- One shared asset ID is cached by Roblox; the voices only provide independent playback.
	task.spawn(function()
		local ok, failure = pcall(function()
			contentProvider:PreloadAsync(preload)
		end)
		if not ok then
			warn("Simple Soccer UI audio preload failed: " .. tostring(failure))
		end
		for _, voice in ipairs(voices) do
			voice.loaded = voice.sound.IsLoaded == true
		end
	end)
end

local function acquireVoice()
	local oldest
	for _, voice in ipairs(voices) do
		if voice.loaded and not voice.busy and not voice.sound.IsPlaying then
			return voice
		end
		if voice.loaded and (not oldest or voice.startedAt < oldest.startedAt) then
			oldest = voice
		end
	end

	-- A burst of UI input must not create an unbounded number of Sound instances.
	if oldest then
		oldest.sound:Stop()
		oldest.busy = false
		return oldest
	end
	return nil
end

function UiFeedback.play(cueName)
	local cue = CUES[cueName]
	if not cue or #voices == 0 then
		return false
	end

	local voice = acquireVoice()
	if not voice then
		return false
	end

	local sound = voice.sound
	sound:Stop()
	sound.PlaybackRegionsEnabled = true
	sound.PlaybackRegion = NumberRange.new(cue.start, cue.finish)
	sound.Volume = cue.volume
	sound.PlaybackSpeed = 1

	local group = resolveSoundGroup()
	if group then
		sound.SoundGroup = group
	end

	voice.busy = true
	voice.startedAt = os.clock()
	local ok = pcall(function()
		sound:Play()
	end)
	if not ok then
		voice.busy = false
		return false
	end
	return true
end

local function activationCue(button)
	local name = string.lower(button.Name)
	if name == "hit" or name == "sliderhit" then
		return nil
	end
	if string.find(name, "close", 1, true) then
		-- The owning panel plays its own panelClose cue.
		return nil
	end
	if string.find(name, "back", 1, true) then
		return "back"
	end
	if string.find(name, "toggle", 1, true) or string.find(name, "switch", 1, true) then
		return "toggle"
	end
	if string.find(name, "tab", 1, true) then
		return "select"
	end
	if string.find(name, "play", 1, true)
		or string.find(name, "start", 1, true)
		or string.find(name, "create", 1, true)
		or string.find(name, "join", 1, true)
		or string.find(name, "resume", 1, true) then
		return "confirm"
	end
	return "click"
end

local boundButtons = setmetatable({}, { __mode = "k" })

function UiFeedback.bindButton(button, options)
	if not button or boundButtons[button] then
		return
	end
	local ok, isButton = pcall(function()
		return button:IsA("GuiButton")
	end)
	if not ok or not isButton then
		return
	end

	boundButtons[button] = true
	options = options or {}
	local name = string.lower(button.Name)
	local hoverCue = options.hoverCue
	if hoverCue == nil and name ~= "hit" and name ~= "sliderhit" then
		hoverCue = "hover"
	end
	local activateCue = options.activateCue
	if activateCue == nil then
		activateCue = activationCue(button)
	end

	local function playHover()
		if not hoverCue or not button.Active then
			return
		end
		local now = os.clock()
		if now - lastHoverAt < HOVER_COOLDOWN then
			return
		end
		lastHoverAt = now
		UiFeedback.play(hoverCue)
	end

	pcall(function()
		button.MouseEnter:Connect(playHover)
	end)
	pcall(function()
		button.SelectionGained:Connect(playHover)
	end)
	if activateCue then
		pcall(function()
			button.Activated:Connect(function()
				if not button.Active then
					return
				end
				local cue = activateCue
				if cue == "toggle" then
					local text = string.lower(tostring(button.Text or ""))
					if string.find(text, ": no", 1, true)
						or string.find(text, "off", 1, true)
						or string.find(text, "desactiv", 1, true) then
						cue = "toggleOff"
					end
				end
				UiFeedback.play(cue)
			end)
		end)
	end
end

local initialized, failure = pcall(initialize)
if not initialized then
	warn("Simple Soccer UI feedback could not initialize: " .. tostring(failure))
end

return UiFeedback
