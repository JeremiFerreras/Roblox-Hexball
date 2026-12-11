-- Remembers each player's settings (volumes, team colours, touch layout...) across sessions.
-- The data is whatever SettingsModel.sanitize accepts, so a client can never store anything else. A failed
-- read never gets overwritten by a later save, and without a DataStore (Studio) it works for the session.
local SettingsStore = {}
SettingsStore.__index = SettingsStore

SettingsStore.SaveDelaySeconds = 4

-- options: store (a DataStore or nil), sanitize (function), schedule(delay, fn), wait(), warn
function SettingsStore.new(options)
	local self = setmetatable({}, SettingsStore)
	self.store = options.store
	self.sanitize = options.sanitize
	self.schedule = options.schedule or task.delay
	self.wait = options.wait or task.wait
	self.warn = options.warn or warn
	self.entries = {}
	return self
end

local function keyOf(userId)
	return "player:" .. tostring(userId)
end

-- Saved settings of a player (a sanitized table) or nil when there is nothing saved. Reads once per visit (yields).
function SettingsStore:load(userId)
	local entry = self.entries[userId]
	if entry then
		while entry.pending do
			self.wait()
		end
		return entry.data
	end
	entry = { data = nil, pending = true, dirty = false, readFailed = false, saving = false, saveQueued = false }
	self.entries[userId] = entry
	if self.store then
		local ok, stored = pcall(function()
			return self.store:GetAsync(keyOf(userId))
		end)
		if not ok then
			entry.readFailed = true
			self.warn("Settings unavailable for " .. tostring(userId) .. ": " .. tostring(stored))
		elseif stored ~= nil then
			entry.data = self.sanitize(stored)
		end
	end
	entry.pending = false
	return entry.data
end

-- Saves the entry now if something changed (and the read worked). Yields.
function SettingsStore:flush(userId)
	local entry = self.entries[userId]
	if not entry or entry.pending or not entry.dirty or entry.readFailed or entry.saving or not self.store then
		return false
	end
	entry.saving = true
	entry.dirty = false
	local data = entry.data
	local ok, failure = pcall(function()
		self.store:UpdateAsync(keyOf(userId), function()
			return data
		end)
	end)
	entry.saving = false
	if not ok then
		entry.dirty = true
		self.warn("Settings were not saved for " .. tostring(userId) .. ": " .. tostring(failure))
	end
	return ok
end

-- The client sent its settings. They replace the stored ones (after sanitizing) and are written a few seconds
-- later, so dragging a slider costs one write, not many. Returns false when the data is not usable.
function SettingsStore:record(userId, data)
	local clean = self.sanitize(data)
	if not clean then
		return false
	end
	self:load(userId)
	local entry = self.entries[userId]
	if not entry then
		return false -- released while loading
	end
	entry.data = clean
	entry.dirty = true
	if not entry.saveQueued then
		entry.saveQueued = true
		self.schedule(SettingsStore.SaveDelaySeconds, function()
			entry.saveQueued = false
			if self.entries[userId] == entry then
				self:flush(userId)
			end
		end)
	end
	return true
end

-- The player left: save what is pending and forget them.
function SettingsStore:release(userId)
	self:flush(userId)
	self.entries[userId] = nil
end

-- Server shutting down: save everybody.
function SettingsStore:flushAll()
	for userId in pairs(table.clone(self.entries)) do
		self:flush(userId)
	end
end

return SettingsStore
