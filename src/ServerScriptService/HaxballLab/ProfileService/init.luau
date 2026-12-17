-- Answers the profile window: builds what one player may see about another (or themselves) and takes likes.
-- No Roblox services here (LabServer wires them), so it is unit-tested with fakes.
local ProfileService = {}
ProfileService.__index = ProfileService

local REQUEST_GAP = 0.4

-- options: ratings (PlayerRatings), keeper (RatingsKeeper), activity (SettingsStore of ProfileData),
-- data (ProfileData), likes (LikeStore), identityOf(userId) -> { name, displayName } or nil when that player
-- is not here, countryOf(userId) -> "DO" or nil (yields), send(requester, ...), clock
function ProfileService.new(options)
	return setmetatable({ options = options, lastRequest = {}, countries = {}, clock = options.clock or os.clock }, ProfileService)
end

function ProfileService:_country(userId)
	local known = self.countries[userId]
	if known == nil then
		known = self.options.countryOf(userId) or false
		self.countries[userId] = known
	end
	return known or nil
end

-- Yields (stored data). Returns nil when the player is not on this server.
function ProfileService:build(requesterId, targetId)
	local options = self.options
	local identity = options.identityOf(targetId)
	if not identity then
		return nil
	end
	local ratings = options.keeper:get(targetId)
	local stats = {}
	local last = ratings.last or { stats = {}, subs = {} }
	for _, stat in ipairs(options.ratings.Stats) do
		local subs = {}
		for _, sub in ipairs(options.ratings.Subs[stat]) do
			table.insert(subs, { label = options.ratings.SubLabels[sub], value = ratings.subs[sub], change = last.subs[sub] })
		end
		table.insert(stats, { label = options.ratings.Labels[stat], value = ratings.stats[stat], change = last.stats[stat], subs = subs })
	end
	local activity = options.activity:load(targetId) or options.data.new()
	local own = requesterId == targetId
	local profile = {
		userId = targetId,
		name = identity.name,
		displayName = identity.displayName,
		country = self:_country(targetId),
		ovr = options.ratings.overall(ratings.stats),
		matches = ratings.matches,
		-- Career totals of the matches that counted (the grids below are where, not how many).
		totals = { matches = ratings.matches, goals = ratings.goals or 0, assists = ratings.assists or 0 },
		stats = stats,
		columns = options.data.Columns,
		rows = options.data.Rows,
		heat = activity.heat,
		goals = activity.goals,
		own = own,
		-- TODO(#11): add `club` once the club system exists; the panel already shows it when present.
	}
	if own then
		profile.likes = options.likes:total(targetId)
	else
		profile.liked = options.likes:hasLiked(targetId, requesterId) == true
	end
	return profile
end

-- A request from a client. Anything unexpected is ignored.
function ProfileService:handle(requesterId, action, targetId)
	if type(targetId) ~= "number" or targetId % 1 ~= 0 or (action ~= "get" and action ~= "like") then
		return
	end
	local now = self.clock()
	local last = self.lastRequest[requesterId]
	if last and last[action] and now - last[action] < REQUEST_GAP then
		return
	end
	last = last or {}
	last[action] = now
	self.lastRequest[requesterId] = last
	local options = self.options
	if action == "get" then
		local profile = self:build(requesterId, targetId)
		if profile then
			options.send(requesterId, "profile", profile)
		else
			options.send(requesterId, "gone", targetId)
		end
	elseif requesterId ~= targetId and options.identityOf(targetId) then
		options.send(requesterId, "like", targetId, options.likes:give(targetId, requesterId))
	end
end

-- A finished match: `played` is ProfileData's tracker:finish(). Yields.
function ProfileService:applyMatch(played)
	for userId, match in pairs(played) do
		if type(userId) == "number" and userId > 0 then
			local activity = self.options.activity
			activity:record(userId, self.options.data.add(activity:load(userId), match))
			if not self.options.identityOf(userId) then
				activity:release(userId)
			end
		end
	end
end

function ProfileService:release(userId)
	self.lastRequest[userId] = nil
	self.countries[userId] = nil
	self.options.activity:release(userId)
end

return ProfileService
