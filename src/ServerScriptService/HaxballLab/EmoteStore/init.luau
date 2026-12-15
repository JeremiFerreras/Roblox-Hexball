-- Remembers the emoji each player used last, across sessions (the RECIENTES row of the GESTOS panel).
-- It stores the symbols themselves, not their position in LobbyWorld.Emotes, so the list can grow or be
-- reordered later without scrambling what players saved. A failed read never gets overwritten by a save.
local EmoteStore = {}
EmoteStore.__index = EmoteStore

EmoteStore.Slots = 6
EmoteStore.SaveDelaySeconds = 6

-- options: store (a DataStore or nil), emotes (the shared list), schedule(delay, fn), wait(), warn
function EmoteStore.new(options)
	local self = setmetatable({}, EmoteStore)
	self.store = options.store
	self.emotes = options.emotes
	self.schedule = options.schedule or task.delay
	self.wait = options.wait or task.wait
	self.warn = options.warn or warn
	self.positionOf = {}
	for index, glyph in ipairs(self.emotes) do
		self.positionOf[glyph] = index
	end
	self.entries = {}
	return self
end

local function keyOf(userId)
	return "player:" .. tostring(userId)
end

-- Recent emoji positions of a player, most recent first. Reads the DataStore once per visit (yields).
function EmoteStore:load(userId)
	local entry = self.entries[userId]
	if entry then
		while entry.pending do
			self.wait()
		end
		return table.clone(entry.recent)
	end
	entry = { recent = {}, pending = true, dirty = false, readFailed = false, saving = false, saveQueued = false }
	self.entries[userId] = entry
	if self.store then
		local ok, data = pcall(function()
			return self.store:GetAsync(keyOf(userId))
		end)
		if not ok then
			entry.readFailed = true
			self.warn("Emote recents unavailable for " .. tostring(userId) .. ": " .. tostring(data))
		elseif type(data) == "table" and type(data.recent) == "table" then
			local seen = {}
			for _, glyph in ipairs(data.recent) do
				local index = type(glyph) == "string" and self.positionOf[glyph]
				if index and not seen[index] and #entry.recent < EmoteStore.Slots then
					seen[index] = true
					table.insert(entry.recent, index)
				end
			end
		end
	end
	entry.pending = false
	return table.clone(entry.recent)
end

-- Saves the entry now if something changed (and the read worked). Yields.
function EmoteStore:flush(userId)
	local entry = self.entries[userId]
	if not entry or entry.pending or not entry.dirty or entry.readFailed or entry.saving or not self.store then
		return false
	end
	entry.saving = true
	entry.dirty = false
	local glyphs = {}
	for _, index in ipairs(entry.recent) do
		table.insert(glyphs, self.emotes[index])
	end
	local ok, failure = pcall(function()
		self.store:UpdateAsync(keyOf(userId), function()
			return { recent = glyphs }
		end)
	end)
	entry.saving = false
	if not ok then
		entry.dirty = true
		self.warn("Emote recents were not saved for " .. tostring(userId) .. ": " .. tostring(failure))
	end
	return ok
end

-- Registers a used emoji (position in the shared list): it goes first. The save is delayed a few seconds so
-- spamming emoji costs one write, not many.
function EmoteStore:record(userId, index)
	if not self.emotes[index] then
		return
	end
	self:load(userId)
	local entry = self.entries[userId]
	if not entry then
		return -- released while loading
	end
	local at = table.find(entry.recent, index)
	if at then
		table.remove(entry.recent, at)
	end
	table.insert(entry.recent, 1, index)
	while #entry.recent > EmoteStore.Slots do
		table.remove(entry.recent)
	end
	entry.dirty = true
	if not entry.saveQueued then
		entry.saveQueued = true
		self.schedule(EmoteStore.SaveDelaySeconds, function()
			entry.saveQueued = false
			if self.entries[userId] == entry then
				self:flush(userId)
			end
		end)
	end
end

-- The player left: save what is pending and forget them.
function EmoteStore:release(userId)
	self:flush(userId)
	self.entries[userId] = nil
end

-- Server shutting down: save everybody.
function EmoteStore:flushAll()
	for userId in pairs(table.clone(self.entries)) do
		self:flush(userId)
	end
end

return EmoteStore
