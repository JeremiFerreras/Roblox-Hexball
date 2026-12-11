-- Settings state and pure helpers (no Roblox APIs, so CI can test them).
-- SettingsPanel draws it; StadiumAudio applies the volumes through SoundGroups.
local SettingsModel = {}
SettingsModel.__index = SettingsModel

-- Master first, then the categories shown under "Sonidos" (also the SoundGroup names in StadiumAudio).
SettingsModel.Master = { id = "master", label = "Volumen general" }
SettingsModel.Categories = {
	{ id = "ambient", label = "Ambiente" },
	{ id = "goal", label = "Goles" },
	{ id = "whistle", label = "Silbato" },
	{ id = "ball", label = "Toque de balón" },
	{ id = "crowd", label = "Hinchada" },
}
SettingsModel.DefaultVolume = 1
SettingsModel.TeamPreferences = {
	{ id = "redBlue", label = "Rojo–azul" },
	{ id = "blackWhite", label = "Negro–blanco" },
	{ id = "both", label = "Me da igual" },
}
SettingsModel.DefaultTeamPreference = "both"
SettingsModel.GameVersion = "0.420.0"
SettingsModel.SliderStep = 0.05

-- Redeemable codes (case-insensitive). Only a test code exists for now.
SettingsModel.Codes = {
	test = "¡Ha funcionado!",
}

local function isKnown(id)
	if id == SettingsModel.Master.id then
		return true
	end
	for _, category in ipairs(SettingsModel.Categories) do
		if category.id == id then
			return true
		end
	end
	return false
end

function SettingsModel.clamp01(value)
	if type(value) ~= "number" or value ~= value then
		return SettingsModel.DefaultVolume
	end
	return math.clamp(value, 0, 1)
end

-- Slider position -> value, snapped to the step so values stay tidy (0%, 5%, 10%...).
function SettingsModel.sliderValue(x, trackLeft, trackWidth)
	if type(x) ~= "number" or trackWidth <= 0 then
		return 0
	end
	local raw = math.clamp((x - trackLeft) / trackWidth, 0, 1)
	local step = SettingsModel.SliderStep
	return math.clamp(math.floor(raw / step + 0.5) * step, 0, 1)
end

function SettingsModel.percentText(value)
	return string.format("%d%%", math.floor(SettingsModel.clamp01(value) * 100 + 0.5))
end

-- Returns ok, message. Input is trimmed and compared without case.
function SettingsModel.redeem(text)
	if type(text) ~= "string" then
		return false, "Escribe un código"
	end
	local code = string.lower((string.gsub(text, "^%s*(.-)%s*$", "%1")))
	if code == "" then
		return false, "Escribe un código"
	end
	local message = SettingsModel.Codes[code]
	if message then
		return true, message
	end
	return false, "Código no válido"
end

function SettingsModel.new()
	local self = setmetatable({
		values = {},
		listeners = {},
		teamPreference = SettingsModel.DefaultTeamPreference,
		showPing = false, -- the ms readout in the top-right corner starts off
		pingListeners = {},
		showVersion = false, -- the version readout starts off
		versionListeners = {},
	}, SettingsModel)
	self.values[SettingsModel.Master.id] = SettingsModel.DefaultVolume
	for _, category in ipairs(SettingsModel.Categories) do
		self.values[category.id] = SettingsModel.DefaultVolume
	end
	return self
end

function SettingsModel:get(id)
	return self.values[id]
end

function SettingsModel:getTeamPreference()
	return self.teamPreference
end

function SettingsModel:setTeamPreference(value)
	for _, option in ipairs(SettingsModel.TeamPreferences) do
		if option.id == value then
			self.teamPreference = value
			return true
		end
	end
	return false
end

function SettingsModel:getShowPing()
	return self.showPing
end

-- Returns true when the choice changed. Only real booleans are accepted.
function SettingsModel:setShowPing(value)
	if type(value) ~= "boolean" or self.showPing == value then
		return false
	end
	self.showPing = value
	for _, listener in ipairs(self.pingListeners) do
		listener(value)
	end
	return true
end

-- listener(show). Called at once with the current choice so late subscribers sync up.
function SettingsModel:subscribeShowPing(listener)
	table.insert(self.pingListeners, listener)
	listener(self.showPing)
end

function SettingsModel:getShowVersion()
	return self.showVersion
end

-- Returns true when the choice changed. Only real booleans are accepted.
function SettingsModel:setShowVersion(value)
	if type(value) ~= "boolean" or self.showVersion == value then
		return false
	end
	self.showVersion = value
	for _, listener in ipairs(self.versionListeners) do
		listener(value)
	end
	return true
end

-- listener(show). Called at once with the current choice so late subscribers sync up.
function SettingsModel:subscribeShowVersion(listener)
	table.insert(self.versionListeners, listener)
	listener(self.showVersion)
end

-- Returns true when the value changed. Unknown ids are rejected.
function SettingsModel:set(id, value)
	if not isKnown(id) then
		return false
	end
	value = SettingsModel.clamp01(value)
	if self.values[id] == value then
		return false
	end
	self.values[id] = value
	for _, listener in ipairs(self.listeners) do
		listener(id, value)
	end
	return true
end

-- listener(id, value). Call immediately for the current values so late subscribers sync up.
function SettingsModel:subscribe(listener)
	table.insert(self.listeners, listener)
	for id, value in pairs(self.values) do
		listener(id, value)
	end
end

return SettingsModel
