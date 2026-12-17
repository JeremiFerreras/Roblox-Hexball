-- Keeps every human's stat ratings between matches: loads what is saved, applies the match that just ended
-- (PlayerRatings) and hands the result to the store, which writes it a few seconds later.
-- Nothing here touches Roblox services, so it is unit-tested with a fake store. In the game the store is a
-- SettingsStore over the "SimpleSoccerRatings_v1" DataStore, with PlayerRatings.sanitize as its sanitizer.
-- A failed read is never overwritten by the store, and without a DataStore (Studio) ratings last the session.
--
-- options: ratings (the PlayerRatings module), store (load / record / release / flushAll), warn
local RatingsKeeper = {}
RatingsKeeper.__index = RatingsKeeper

function RatingsKeeper.new(options)
	assert(type(options) == "table" and options.ratings and options.store, "RatingsKeeper needs ratings and a store")
	return setmetatable({
		ratings = options.ratings,
		store = options.store,
		warn = options.warn or warn,
	}, RatingsKeeper)
end

-- The saved ratings of a player, or a fresh set at 40. Yields on the first read.
function RatingsKeeper:get(userId)
	if type(userId) ~= "number" then
		return self.ratings.new()
	end
	return self.store:load(userId) or self.ratings.new()
end

-- Applies a finished match. `entries` is MatchPerformance:RatingInputs() (each may carry `style`, the PlayStyles id
-- the player wore, which boosts the stats that style is made for): bots and anything that is not a real
-- player id are skipped. Returns { [userId] = { ratings, deltas, counted } }. Yields (one read per new player),
-- so callers run it in its own thread.
function RatingsKeeper:applyMatch(entries)
	local results = {}
	-- Equipos con al menos un humano: sin rivales humanos, las subidas valen la mitad.
	local humans = {}
	for _, entry in ipairs(entries or {}) do
		if not entry.isBot and entry.team then
			humans[entry.team] = true
		end
	end
	for _, entry in ipairs(entries or {}) do
		if entry.team and type(entry.inputs) == "table" then
			local rival = entry.team == "red" and "blue" or "red"
			entry.inputs.gainScale = humans[rival] and 1 or 0.5
		end
		local userId = entry.userId
		if not entry.isBot and type(userId) == "number" and userId > 0 and results[userId] == nil then
			local ok, failure = pcall(function()
				local updated, deltas, counted = self.ratings.apply(self:get(userId), entry.inputs, entry.style)
				if counted then
					self.store:record(userId, updated)
				end
				results[userId] = { ratings = updated, deltas = deltas, counted = counted }
			end)
			if not ok then
				self.warn("Ratings were not updated for " .. tostring(userId) .. ": " .. tostring(failure))
			end
		end
	end
	return results
end

function RatingsKeeper:release(userId)
	self.store:release(userId)
end

function RatingsKeeper:flushAll()
	self.store:flushAll()
end

return RatingsKeeper
