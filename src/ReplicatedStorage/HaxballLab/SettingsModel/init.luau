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

-- On/off options besides ping and version (those two keep their own accessors). Each id has a default.
SettingsModel.Flags = {
	aimArc = true, -- white arc around your disc pointing the way it is heading
}

-- Touch layout (phones/tablets). Scales and opacity are plain numbers; the stick and the kick button can also
-- be moved: their centre is stored as a fraction of the screen (nil = automatic position).
SettingsModel.TouchRanges = {
	stickScale = { 0.6, 1.6 },
	kickScale = { 0.6, 1.6 },
	opacity = { 0.3, 1 },
}
SettingsModel.TouchDefaults = { stickScale = 1, kickScale = 1, opacity = 1 }
SettingsModel.TouchStep = 0.05
SettingsModel.TouchTargets = { "stick", "kick" }
SettingsModel.SavedVersion = 1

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
		flags = table.clone(SettingsModel.Flags),
		flagListeners = {},
		touch = table.clone(SettingsModel.TouchDefaults),
		touchPositions = {},
		touchListeners = {},
		touchEditListeners = {},
		changeListeners = {},
		applying = false,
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
			if self.teamPreference ~= value then
				self.teamPreference = value
				self:_changed()
			end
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
	self:_changed()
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
	self:_changed()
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
	self:_changed()
	return true
end

-- listener(id, value). Call immediately for the current values so late subscribers sync up.
function SettingsModel:subscribe(listener)
	table.insert(self.listeners, listener)
	for id, value in pairs(self.values) do
		listener(id, value)
	end
end

-- listener(): something worth saving changed. Not called while saved data is being applied (applySaved),
-- and not called at subscription time.
function SettingsModel:onChanged(listener)
	table.insert(self.changeListeners, listener)
end

function SettingsModel:_changed()
	if self.applying then
		return
	end
	for _, listener in ipairs(self.changeListeners) do
		listener()
	end
end

-- On/off options (SettingsModel.Flags).
function SettingsModel:getFlag(id)
	return self.flags[id]
end

-- Returns true when the choice changed. Unknown ids and non-booleans are rejected.
function SettingsModel:setFlag(id, value)
	if SettingsModel.Flags[id] == nil or type(value) ~= "boolean" or self.flags[id] == value then
		return false
	end
	self.flags[id] = value
	for _, listener in ipairs(self.flagListeners[id] or {}) do
		listener(value)
	end
	self:_changed()
	return true
end

-- listener(on). Called at once with the current choice.
function SettingsModel:subscribeFlag(id, listener)
	if SettingsModel.Flags[id] == nil then
		return
	end
	self.flagListeners[id] = self.flagListeners[id] or {}
	table.insert(self.flagListeners[id], listener)
	listener(self.flags[id])
end

-- Touch layout -------------------------------------------------------------------------------------------

local function snapTouch(key, value)
	local range = SettingsModel.TouchRanges[key]
	if type(value) ~= "number" or value ~= value then
		return SettingsModel.TouchDefaults[key]
	end
	local step = SettingsModel.TouchStep
	return math.clamp(math.floor(value / step + 0.5) * step, range[1], range[2])
end
SettingsModel.snapTouch = snapTouch

local function validTarget(target)
	return target == "stick" or target == "kick"
end

function SettingsModel:_touchChanged()
	for _, listener in ipairs(self.touchListeners) do
		listener()
	end
	self:_changed()
end

function SettingsModel:getTouch(key)
	return self.touch[key]
end

-- key: stickScale | kickScale | opacity. Returns true when the value changed.
function SettingsModel:setTouch(key, value)
	if SettingsModel.TouchRanges[key] == nil then
		return false
	end
	value = snapTouch(key, value)
	if self.touch[key] == value then
		return false
	end
	self.touch[key] = value
	self:_touchChanged()
	return true
end

-- Centre of the stick or the kick button as screen fractions, or nil while it sits at its automatic place.
function SettingsModel:getTouchPosition(target)
	local position = self.touchPositions[target]
	if position then
		return position.x, position.y
	end
	return nil, nil
end

-- x, y in 0..1 (clamped); nil, nil puts the control back to its automatic place.
function SettingsModel:setTouchPosition(target, x, y)
	if not validTarget(target) then
		return false
	end
	if x == nil or y == nil then
		if self.touchPositions[target] == nil then
			return false
		end
		self.touchPositions[target] = nil
		self:_touchChanged()
		return true
	end
	if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then
		return false
	end
	x, y = math.clamp(x, 0.05, 0.95), math.clamp(y, 0.05, 0.95)
	local old = self.touchPositions[target]
	if old and old.x == x and old.y == y then
		return false
	end
	self.touchPositions[target] = { x = x, y = y }
	self:_touchChanged()
	return true
end

function SettingsModel:resetTouch()
	local changed = false
	for key, default in pairs(SettingsModel.TouchDefaults) do
		if self.touch[key] ~= default then
			self.touch[key] = default
			changed = true
		end
	end
	for _, target in ipairs(SettingsModel.TouchTargets) do
		if self.touchPositions[target] ~= nil then
			self.touchPositions[target] = nil
			changed = true
		end
	end
	if changed then
		self:_touchChanged()
	end
	return changed
end

-- listener(). Called at once and after every change of scale, opacity or position.
function SettingsModel:subscribeTouch(listener)
	table.insert(self.touchListeners, listener)
	listener()
end

-- listener(): the player asked to drag the touch controls into place (the client opens the editor).
function SettingsModel:onTouchEdit(listener)
	table.insert(self.touchEditListeners, listener)
end

function SettingsModel:requestTouchEdit()
	for _, listener in ipairs(self.touchEditListeners) do
		listener()
	end
end

-- Saving ---------------------------------------------------------------------------------------------------

local function cleanNumber(value, low, high)
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return nil
	end
	return math.clamp(value, low, high)
end

-- Turns anything (a DataStore value, a remote argument) into a table that is safe to store and to apply:
-- only known keys, only valid values, numbers clamped. Returns nil when the input is not a table.
-- Missing keys stay missing, so applying the result leaves those options as they are.
function SettingsModel.sanitize(data)
	if type(data) ~= "table" then
		return nil
	end
	local clean = { v = SettingsModel.SavedVersion }
	if type(data.volumes) == "table" then
		local volumes = {}
		for id, value in pairs(data.volumes) do
			if type(id) == "string" and isKnown(id) then
				local number = cleanNumber(value, 0, 1)
				if number then
					volumes[id] = number
				end
			end
		end
		clean.volumes = volumes
	end
	if type(data.team) == "string" then
		for _, option in ipairs(SettingsModel.TeamPreferences) do
			if option.id == data.team then
				clean.team = data.team
			end
		end
	end
	if type(data.showPing) == "boolean" then
		clean.showPing = data.showPing
	end
	if type(data.showVersion) == "boolean" then
		clean.showVersion = data.showVersion
	end
	if type(data.flags) == "table" then
		local flags = {}
		for id in pairs(SettingsModel.Flags) do
			if type(data.flags[id]) == "boolean" then
				flags[id] = data.flags[id]
			end
		end
		clean.flags = flags
	end
	if type(data.touch) == "table" then
		local touch = {}
		for key in pairs(SettingsModel.TouchRanges) do
			local number = cleanNumber(data.touch[key], -1e6, 1e6)
			if number then
				touch[key] = snapTouch(key, number)
			end
		end
		for _, target in ipairs(SettingsModel.TouchTargets) do
			local position = data.touch[target]
			if type(position) == "table" then
				local x, y = cleanNumber(position.x, 0.05, 0.95), cleanNumber(position.y, 0.05, 0.95)
				if x and y then
					touch[target] = { x = x, y = y }
				end
			end
		end
		clean.touch = touch
	end
	return clean
end

-- Everything worth remembering, in the shape sanitize() accepts (no nils inside lists, DataStore friendly).
function SettingsModel:serialize()
	local touch = {}
	for key, value in pairs(self.touch) do
		touch[key] = value
	end
	for _, target in ipairs(SettingsModel.TouchTargets) do
		local position = self.touchPositions[target]
		if position then
			touch[target] = { x = position.x, y = position.y }
		end
	end
	return {
		v = SettingsModel.SavedVersion,
		volumes = table.clone(self.values),
		team = self.teamPreference,
		showPing = self.showPing,
		showVersion = self.showVersion,
		flags = table.clone(self.flags),
		touch = touch,
	}
end

-- Applies saved data (sanitized first). Listeners hear every real change, but onChanged does not fire, so
-- loading never triggers a save. Returns false when the data is not usable.
function SettingsModel:applySaved(data)
	local clean = SettingsModel.sanitize(data)
	if not clean then
		return false
	end
	self.applying = true
	local ok, failure = pcall(function()
		for id, value in pairs(clean.volumes or {}) do
			self:set(id, value)
		end
		if clean.team then
			self:setTeamPreference(clean.team)
		end
		if clean.showPing ~= nil then
			self:setShowPing(clean.showPing)
		end
		if clean.showVersion ~= nil then
			self:setShowVersion(clean.showVersion)
		end
		for id, value in pairs(clean.flags or {}) do
			self:setFlag(id, value)
		end
		local touch = clean.touch or {}
		for key in pairs(SettingsModel.TouchRanges) do
			if touch[key] ~= nil then
				self:setTouch(key, touch[key])
			end
		end
		for _, target in ipairs(SettingsModel.TouchTargets) do
			if touch[target] then
				self:setTouchPosition(target, touch[target].x, touch[target].y)
			end
		end
	end)
	self.applying = false
	if not ok then
		error(failure, 0)
	end
	return true
end

return SettingsModel
