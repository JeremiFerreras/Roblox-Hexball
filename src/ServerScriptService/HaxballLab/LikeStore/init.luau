-- "Me gusta" on profiles: one per player per profile, never taken back.
-- A marker key per (owner, liker) pair decides who counts, so two servers can never count one like twice and
-- no record grows with popularity. Without a DataStore (Studio) likes last for the session.
local LikeStore = {}
LikeStore.__index = LikeStore

-- options: store (a DataStore or nil), warn
function LikeStore.new(options)
	return setmetatable({ store = options.store, warn = options.warn or warn, marks = {}, totals = {} }, LikeStore)
end

local function markKey(ownerId, likerId)
	return "like:" .. tostring(ownerId) .. ":" .. tostring(likerId)
end
local function totalKey(ownerId)
	return "total:" .. tostring(ownerId)
end

-- Yields. nil when it could not be read.
function LikeStore:hasLiked(ownerId, likerId)
	local key = markKey(ownerId, likerId)
	if self.marks[key] or not self.store then
		return self.marks[key] == true
	end
	local ok, value = pcall(function()
		return self.store:GetAsync(key)
	end)
	if not ok then
		self.warn("Likes unavailable: " .. tostring(value))
		return nil
	end
	if value then
		self.marks[key] = true
	end
	return value ~= nil
end

-- Yields. nil when it could not be read.
function LikeStore:total(ownerId)
	if not self.store then
		return self.totals[ownerId] or 0
	end
	local ok, value = pcall(function()
		return self.store:GetAsync(totalKey(ownerId))
	end)
	if not ok then
		self.warn("Likes unavailable: " .. tostring(value))
		return nil
	end
	return type(value) == "number" and value or 0
end

-- Yields. Returns "liked", "already" or "failed".
function LikeStore:give(ownerId, likerId)
	if ownerId == likerId then
		return "failed"
	end
	local key = markKey(ownerId, likerId)
	if self.marks[key] then
		return "already"
	end
	if not self.store then
		self.marks[key] = true
		self.totals[ownerId] = (self.totals[ownerId] or 0) + 1
		return "liked"
	end
	local fresh = false
	local ok, failure = pcall(function()
		self.store:UpdateAsync(key, function(old)
			fresh = old == nil
			return fresh and 1 or nil
		end)
	end)
	if not ok then
		self.warn("Like was not saved: " .. tostring(failure))
		return "failed"
	end
	self.marks[key] = true
	if not fresh then
		return "already"
	end
	ok, failure = pcall(function()
		self.store:UpdateAsync(totalKey(ownerId), function(old)
			return (type(old) == "number" and old or 0) + 1
		end)
	end)
	if not ok then
		self.warn("Like total was not saved: " .. tostring(failure))
	end
	return "liked"
end

return LikeStore
