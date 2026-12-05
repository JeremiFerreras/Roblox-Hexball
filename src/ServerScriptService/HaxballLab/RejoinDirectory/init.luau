-- Where a player who lost the connection may go back to, shared between servers. A server that keeps a
-- seat leaves a short-lived note here; whichever server the player lands on next can offer to take them
-- there. The note never reaches a client: it holds the server id and, for a private room, its access code.
--
-- options: store { set(key, value, ttl), get(key), remove(key) }  (any of them may error)
--          teleport(player, destination { jobId, accessCode }) -> ok
--          jobId() -> this server's id
--          now() -> wall clock in seconds, comparable between servers
local RejoinDirectory = {}
RejoinDirectory.__index = RejoinDirectory

function RejoinDirectory.new(options)
	assert(options and options.store and options.teleport and options.jobId, "store, teleport and jobId required")
	return setmetatable({
		store = options.store,
		teleport = options.teleport,
		jobId = options.jobId,
		now = options.now or os.time,
	}, RejoinDirectory)
end

local function key(userId)
	return "rejoin:" .. tostring(userId)
end

-- note: { name, seconds, accessCode? }
function RejoinDirectory:publish(userId, note)
	local seconds = math.max(1, math.floor(note.seconds))
	return (pcall(self.store.set, key(userId), {
		jobId = self.jobId(),
		accessCode = note.accessCode,
		name = note.name,
		expires = self.now() + seconds,
	}, seconds))
end

function RejoinDirectory:clear(userId)
	return (pcall(self.store.remove, key(userId)))
end

local function elsewhere(self, userId)
	local ok, note = pcall(self.store.get, key(userId))
	if not ok or type(note) ~= "table" or type(note.expires) ~= "number" then
		return nil
	end
	local left = note.expires - self.now()
	-- A note about this very server is answered by the server's own reservations, not from here.
	if left <= 0 or note.jobId == self.jobId() then
		return nil
	end
	return note, left
end

-- What a client may be told: { name, seconds, remote = true }, or nil.
function RejoinDirectory:offer(userId)
	local note, left = elsewhere(self, userId)
	if not note then
		return nil
	end
	return { roomId = "remote", name = note.name, seconds = math.ceil(left), remote = true }
end

-- Sends the player back. Returns true, or false and a reason.
function RejoinDirectory:go(player)
	local note = elsewhere(self, player.UserId)
	if not note then
		return false, "reservation-expired"
	end
	if not self.teleport(player, { jobId = note.jobId, accessCode = note.accessCode }) then
		return false, "teleport-failed"
	end
	return true
end

return RejoinDirectory
