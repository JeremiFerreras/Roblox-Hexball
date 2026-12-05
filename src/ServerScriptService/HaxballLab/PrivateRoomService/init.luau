-- Private rooms (Phase 6): a reserved server of this same place per room, reached with a short code.
-- The creator locks it to friends, a password, or both. Everything is decided here, on the server; the
-- reserved access code is never sent to a client and the password is never stored as typed.
--
-- options: store { set(key, value, ttl), get(key), remove(key) }  (any of them may error)
--          index (optional) { set(key, value, ttl), remove(key), list() -> { value, ... } }: the shared
--                list of private rooms still waiting to start, which every public server shows
--          reserve() -> accessCode, privateServerId (nil when it fails)
--          send(player, destination) -> ok
--          isFriend(player, ownerId) -> boolean
--          now() -> seconds
--          random(n) -> integer in 1..n
local PrivateRoomService = {}
PrivateRoomService.__index = PrivateRoomService

PrivateRoomService.CODE_LENGTH = 6
PrivateRoomService.PASSWORD_MIN = 4
PrivateRoomService.PASSWORD_MAX = 24
PrivateRoomService.MAX_FAILURES = 5
PrivateRoomService.FAILURE_WINDOW = 60

local ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789" -- no 0/O, 1/I/L
local CREATE_COOLDOWN = 10
local PENDING_TTL = 600 -- until the reserved server starts refreshing it
local LIVE_TTL = 180
local ADMISSION_TTL = 3 * 3600
local INDEX_TTL = 45 -- a listing vanishes by itself when its server stops refreshing it
local HASH_ROUNDS = 200

function PrivateRoomService.new(options)
	assert(options and options.store and options.reserve and options.send and options.isFriend,
		"store, reserve, send and isFriend required")
	return setmetatable({
		store = options.store,
		index = options.index,
		reserve = options.reserve,
		send = options.send,
		isFriend = options.isFriend,
		now = options.now or os.time,
		random = options.random or math.random,
		failures = {}, -- userId -> times of recent refused entries
		createdAt = {}, -- userId -> time of the last room made
	}, PrivateRoomService)
end

local function randomText(self, length)
	local out = {}
	for index = 1, length do
		local at = self.random(#ALPHABET)
		out[index] = string.sub(ALPHABET, at, at)
	end
	return table.concat(out)
end

-- A salted, repeated FNV-1a. It keeps typed passwords out of storage; it is not a cryptographic
-- password hash, which the engine does not offer here.
function PrivateRoomService.hash(salt, password)
	local h = 2166136261
	for round = 1, HASH_ROUNDS do
		local text = salt .. ":" .. round .. ":" .. password
		for index = 1, #text do
			h = bit32.bxor(h, string.byte(text, index))
			-- h * 16777619 mod 2^32, split so the product stays exact in a double.
			h = (h * 403 + bit32.lshift(h, 24)) % 4294967296
		end
	end
	return string.format("%08x", h)
end

function PrivateRoomService.normalizeCode(text)
	if type(text) ~= "string" or #text > 32 then
		return nil
	end
	local code = string.upper((string.gsub(text, "[%s%-]", "")))
	if #code ~= PrivateRoomService.CODE_LENGTH then
		return nil
	end
	return code
end

local function read(self, key)
	return pcall(self.store.get, key)
end

local function write(self, key, value, ttl)
	return (pcall(self.store.set, key, value, ttl))
end

local function admit(self, privateServerId, userId)
	return write(self, "admit:" .. privateServerId .. ":" .. userId, true, ADMISSION_TTL)
end

-- request: { friendsOnly: boolean, password: string? }. Returns true, { code } or false, reason.
function PrivateRoomService:create(player, request)
	if type(request) ~= "table" then
		return false, "bad-request"
	end
	local friendsOnly = request.friendsOnly == true
	local password = request.password
	if password ~= nil and type(password) ~= "string" then
		return false, "bad-request"
	end
	if password == "" then
		password = nil
	end
	if not friendsOnly and not password then
		return false, "private-needs-lock"
	end
	if password and (#password < PrivateRoomService.PASSWORD_MIN or #password > PrivateRoomService.PASSWORD_MAX) then
		return false, "bad-password"
	end
	local last = self.createdAt[player.UserId]
	if last and self.now() - last < CREATE_COOLDOWN then
		return false, "too-fast"
	end
	self.createdAt[player.UserId] = self.now()

	local code
	for _ = 1, 5 do
		local candidate = randomText(self, PrivateRoomService.CODE_LENGTH)
		local ok, taken = read(self, "code:" .. candidate)
		if not ok then
			return false, "store-error"
		end
		if not taken then
			code = candidate
			break
		end
	end
	if not code then
		return false, "store-error"
	end
	local accessCode, privateServerId = self.reserve()
	if not accessCode then
		return false, "reserve-failed"
	end
	local salt = randomText(self, 8)
	local record = {
		code = code,
		accessCode = accessCode,
		privateServerId = privateServerId,
		ownerId = player.UserId,
		friendsOnly = friendsOnly,
		salt = password and salt or nil,
		passwordHash = password and PrivateRoomService.hash(salt, password) or nil,
	}
	if not (write(self, "code:" .. code, record, PENDING_TTL)
		and write(self, "server:" .. privateServerId, { code = code }, PENDING_TTL)
		and admit(self, privateServerId, player.UserId)) then
		return false, "store-error"
	end
	if not self.send(player, { accessCode = accessCode }) then
		pcall(self.store.remove, "code:" .. code)
		pcall(self.store.remove, "server:" .. privateServerId)
		return false, "teleport-failed"
	end
	-- From now on the room is on the shared list, locked, until its match starts.
	self:_list(record, player.DisplayName or player.Name, 1)
	return true, { code = code }
end

local function recentFailures(self, userId)
	local kept, now = {}, self.now()
	for _, at in ipairs(self.failures[userId] or {}) do
		if now - at < PrivateRoomService.FAILURE_WINDOW then
			table.insert(kept, at)
		end
	end
	self.failures[userId] = kept
	return kept
end

-- Returns true, { code } once the player is on their way, or false, reason.
function PrivateRoomService:join(player, typedCode, password)
	local failures = recentFailures(self, player.UserId)
	if #failures >= PrivateRoomService.MAX_FAILURES then
		return false, "too-many-attempts"
	end
	local function refuse(reason)
		table.insert(failures, self.now())
		return false, reason
	end
	local code = PrivateRoomService.normalizeCode(typedCode)
	if not code then
		return refuse("no-private-room")
	end
	local ok, record = read(self, "code:" .. code)
	if not ok then
		return false, "store-error"
	end
	if type(record) ~= "table" then
		return refuse("no-private-room")
	end
	if record.ownerId ~= player.UserId then
		if record.friendsOnly then
			local checked, friend = pcall(self.isFriend, player, record.ownerId)
			if not checked then
				return false, "friend-check-failed"
			end
			if not friend then
				return refuse("friends-only")
			end
		end
		if record.passwordHash then
			if type(password) ~= "string" or #password > PrivateRoomService.PASSWORD_MAX
				or PrivateRoomService.hash(record.salt, password) ~= record.passwordHash then
				return refuse("wrong-password")
			end
		end
	end
	if not admit(self, record.privateServerId, player.UserId) then
		return false, "store-error"
	end
	if not self.send(player, { accessCode = record.accessCode }) then
		return false, "teleport-failed"
	end
	return true, { code = code }
end

-- On the reserved server: what this arrival may know, or nil and why. Only players this service
-- admitted get in, however they reached the server.
function PrivateRoomService:arrive(privateServerId, userId)
	local okServer, server = read(self, "server:" .. privateServerId)
	local okAdmit, admitted = read(self, "admit:" .. privateServerId .. ":" .. userId)
	if not (okServer and okAdmit) then
		return nil, "store-error"
	end
	if type(server) ~= "table" or admitted ~= true then
		return nil, "not-admitted"
	end
	local okRecord, record = read(self, "code:" .. server.code)
	if not okRecord then
		return nil, "store-error"
	end
	if type(record) ~= "table" then
		return nil, "not-admitted"
	end
	return { code = record.code, ownerId = record.ownerId, accessCode = record.accessCode }
end

-- Puts (or refreshes) the room's line on the shared list. The code is not a secret: the lock is the
-- password and the friendship check, which join() repeats for everyone.
function PrivateRoomService:_list(record, ownerName, players)
	if not self.index then
		return false
	end
	local lock = (record.friendsOnly and record.passwordHash and "both")
		or (record.passwordHash and "password") or "friends"
	return (pcall(self.index.set, record.code, {
		code = record.code,
		ownerId = record.ownerId,
		ownerName = type(ownerName) == "string" and ownerName or "Jugador",
		lock = lock,
		players = players,
	}, INDEX_TTL))
end

-- On the reserved server: keeps the room on the shared list while it waits for its match to start and
-- takes it off once it has started (or is gone). waiting=false removes it.
function PrivateRoomService:publish(privateServerId, ownerName, players, waiting)
	if not self.index then
		return false
	end
	local ok, server = read(self, "server:" .. privateServerId)
	if not ok or type(server) ~= "table" then
		return false
	end
	if not waiting then
		return (pcall(self.index.remove, server.code))
	end
	local okRecord, record = read(self, "code:" .. server.code)
	if not okRecord or type(record) ~= "table" then
		return false
	end
	return self:_list(record, ownerName, players)
end

-- The rooms waiting to start, as clean lines for a client's list (never more than 20).
function PrivateRoomService:listing()
	if not self.index then
		return {}
	end
	local ok, items = pcall(self.index.list)
	local lines = {}
	if not ok or type(items) ~= "table" then
		return lines
	end
	for _, item in ipairs(items) do
		if type(item) == "table" and type(item.code) == "string" and #lines < 20 then
			table.insert(lines, {
				code = item.code,
				ownerName = type(item.ownerName) == "string" and item.ownerName or "Jugador",
				lock = (item.lock == "password" or item.lock == "both") and item.lock or "friends",
				players = tonumber(item.players) or 1,
			})
		end
	end
	return lines
end

-- The live reserved server keeps its code valid; once it stops, the code expires by itself.
function PrivateRoomService:refresh(privateServerId)
	local ok, server = read(self, "server:" .. privateServerId)
	if not ok or type(server) ~= "table" then
		return false
	end
	local okRecord, record = read(self, "code:" .. server.code)
	if not okRecord or type(record) ~= "table" then
		return false
	end
	return write(self, "code:" .. server.code, record, LIVE_TTL)
		and write(self, "server:" .. privateServerId, server, LIVE_TTL)
end

return PrivateRoomService
