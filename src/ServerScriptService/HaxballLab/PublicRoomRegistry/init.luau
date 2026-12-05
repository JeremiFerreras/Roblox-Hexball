-- Public room metadata and lifecycle.
-- Session creation/start/close are injected so this module never fabricates a match.
local Registry = {}
Registry.__index = Registry

local DEFAULT_MAX_ROOMS = 4
local DEFAULT_MAX_PLAYERS = 8
local DEFAULT_FINISHED_RETENTION = 8
local DEFAULT_ROOM_NAME = "Sala pública"

local function validUserId(userId)
	return type(userId) == "number"
		and userId == userId
		and userId ~= 0
		and math.abs(userId) < math.huge
		and userId % 1 == 0
end

local function cleanName(value, fallback)
	if type(value) ~= "string" then
		return fallback
	end
	local result = string.gsub(value, "%c", "")
	result = string.match(result, "^%s*(.-)%s*$") or ""
	if result == "" then
		return fallback
	end
	if #result > 28 then
		result = string.sub(result, 1, 28)
	end
	return result
end

local function countMembers(room, role)
	local count = 0
	for _, member in ipairs(room.members) do
		if role == nil or member.role == role then
			count += 1
		end
	end
	return count
end

local function copyMembers(room)
	local result = {}
	for index, member in ipairs(room.members) do
		result[index] = {
			userId = member.userId,
			displayName = member.displayName,
			role = member.role,
			team = member.team,
			joinedAt = member.joinedAt,
			ordinal = member.ordinal,
		}
	end
	return result
end

function Registry.new(options)
	options = options or {}
	local maxRooms = tonumber(options.maxPublicRooms) or DEFAULT_MAX_ROOMS
	local maxPlayers = tonumber(options.maxPlayersPerRoom) or DEFAULT_MAX_PLAYERS
	local retention = tonumber(options.finishedRetentionSeconds) or DEFAULT_FINISHED_RETENTION
	assert(maxRooms >= 1 and maxRooms % 1 == 0, "maxPublicRooms must be a positive integer")
	assert(maxPlayers >= 1 and maxPlayers % 1 == 0, "maxPlayersPerRoom must be a positive integer")
	assert(retention >= 0, "finishedRetentionSeconds cannot be negative")

	return setmetatable({
		rooms = {},
		playerRooms = {},
		maxPublicRooms = maxRooms,
		maxPlayersPerRoom = maxPlayers,
		finishedRetentionSeconds = retention,
		nextOrdinal = 0,
		nextFallbackId = 0,
		now = options.now or os.clock,
		newId = options.newId,
		createSession = options.createSession,
		startSession = options.startSession,
		closeSession = options.closeSession,
		onChanged = options.onChanged,
	}, Registry)
end

function Registry:_callback(callback, ...)
	if not callback then
		return true
	end
	local ok, result = pcall(callback, ...)
	if not ok then
		return false, tostring(result)
	end
	if result == false then
		return false, "rejected"
	end
	return true, result
end

function Registry:_roomCount()
	-- Finished records stay briefly for UI reconciliation, but they no longer reserve
	-- one of the four live public-room slots.
	local count = 0
	for _, room in pairs(self.rooms) do
		if room.status == "waiting" or room.status == "active" then
			count += 1
		end
	end
	return count
end

function Registry:_makeId()
	if self.newId then
		local ok, value = pcall(self.newId)
		if not ok or type(value) ~= "string" or value == "" then
			return nil
		end
		return value
	end
	self.nextFallbackId += 1
	return string.format("public-%02d", self.nextFallbackId)
end

function Registry:_view(room)
	local players = countMembers(room, "player")
	local spectators = countMembers(room, "spectator")
	local ownerName = nil
	for _, member in ipairs(room.members) do
		if member.userId == room.ownerUserId then
			ownerName = member.displayName
			break
		end
	end
	return {
		id = room.id,
		name = room.name,
		isPublic = true,
		managed = room.managed == true or nil,
		slot = room.slot,
		status = room.status,
		ownerUserId = room.ownerUserId,
		ownerName = ownerName,
		playerCount = players,
		spectatorCount = spectators,
		maxPlayers = self.maxPlayersPerRoom,
		openSlots = math.max(0, self.maxPlayersPerRoom - players),
		createdAt = room.createdAt,
		startedAt = room.startedAt,
		members = copyMembers(room),
	}
end

function Registry:_changed(kind, room)
	self:_callback(self.onChanged, kind, room and self:_view(room) or nil)
end

function Registry:_remove(room, reason)
	if not room or self.rooms[room.id] ~= room then
		return false
	end
	if not room.sessionClosed then
		room.sessionClosed = true
		self:_callback(self.closeSession, room.id, reason or "removed", self:_view(room))
	end
	for _, member in ipairs(room.members) do
		-- A finished record may expire after its players have moved on to another room.
		if self.playerRooms[member.userId] == room.id then
			self.playerRooms[member.userId] = nil
		end
	end
	self.rooms[room.id] = nil
	self:_changed("removed", room)
	return true
end

function Registry:prune()
	local now = self.now()
	local expired = {}
	for _, room in pairs(self.rooms) do
		if room.status == "finished" and room.closedAt
			and now - room.closedAt >= self.finishedRetentionSeconds then
			table.insert(expired, room)
		end
	end
	for _, room in ipairs(expired) do
		self:_remove(room, "retention-expired")
	end
	return #expired
end

function Registry:createPublic(ownerUserId, roomName, ownerDisplayName)
	self:prune()
	if not validUserId(ownerUserId) then
		return nil, "invalid-owner"
	end
	if self.playerRooms[ownerUserId] then
		return nil, "already-in-room"
	end
	if self:_roomCount() >= self.maxPublicRooms then
		return nil, "room-limit"
	end

	local id = self:_makeId()
	if not id or self.rooms[id] then
		return nil, "id-unavailable"
	end
	local now = self.now()
	local room = {
		id = id,
		name = cleanName(roomName, DEFAULT_ROOM_NAME),
		status = "waiting",
		ownerUserId = ownerUserId,
		createdAt = now,
		startedAt = nil,
		closedAt = nil,
		nextOrdinal = 0,
		members = {},
		sessionClosed = false,
	}
	local created, failure = self:_callback(self.createSession, id, {
		name = room.name,
		ownerUserId = ownerUserId,
		maxPlayers = self.maxPlayersPerRoom,
	})
	if not created then
		return nil, "session-create-failed:" .. tostring(failure)
	end

	self.rooms[id] = room
	self:_addMember(room, ownerUserId, "player", ownerDisplayName)
	self:_changed("created", room)
	return self:_view(room)
end

-- A room the server itself keeps (Sala 1, Sala 2, ...): nobody owns it and it starts playing at once,
-- so players only ever join it. `slot` is its number; at most one live room holds a slot.
function Registry:createManaged(slot, roomName)
	self:prune()
	if type(slot) ~= "number" or slot < 1 or slot % 1 ~= 0 then
		return nil, "invalid"
	end
	for _, room in pairs(self.rooms) do
		if room.managed and room.slot == slot and (room.status == "waiting" or room.status == "active") then
			return nil, "slot-taken"
		end
	end
	if self:_roomCount() >= self.maxPublicRooms then
		return nil, "room-limit"
	end
	local id = self:_makeId()
	if not id or self.rooms[id] then
		return nil, "id-unavailable"
	end
	local now = self.now()
	local room = {
		id = id,
		name = cleanName(roomName, "Sala " .. tostring(slot)),
		status = "waiting",
		managed = true,
		slot = slot,
		ownerUserId = nil,
		createdAt = now,
		startedAt = nil,
		closedAt = nil,
		nextOrdinal = 0,
		members = {},
		sessionClosed = false,
	}
	local created, failure = self:_callback(self.createSession, id, {
		name = room.name,
		maxPlayers = self.maxPlayersPerRoom,
		managed = true,
		slot = slot,
	})
	if not created then
		return nil, "session-create-failed:" .. tostring(failure)
	end
	self.rooms[id] = room
	local started, startFailure = self:_callback(self.startSession, id, self:_view(room))
	if not started then
		room.sessionClosed = true
		self:_callback(self.closeSession, id, "start-failed", self:_view(room))
		self.rooms[id] = nil
		return nil, "session-start-failed:" .. tostring(startFailure)
	end
	room.status = "active"
	room.startedAt = now
	self:_changed("created", room)
	return self:_view(room)
end

local function teamCount(room, team)
	local count = 0
	for _, member in ipairs(room.members) do
		if member.role == "player" and member.team == team then
			count += 1
		end
	end
	return count
end

-- Waiting-room side of a new player: the emptier team, red on a tie.
local function balancedTeam(room)
	return teamCount(room, "blue") < teamCount(room, "red") and "blue" or "red"
end

-- A player changes side while the room is waiting. Each side holds half of the room.
function Registry:setTeam(roomId, userId, team)
	local room = self.rooms[roomId]
	if not room then
		return nil, "room-not-found"
	end
	if room.status ~= "waiting" then
		return nil, "room-not-waiting"
	end
	if team ~= "red" and team ~= "blue" then
		return nil, "invalid-team"
	end
	for _, member in ipairs(room.members) do
		if member.userId == userId then
			if member.role ~= "player" then
				return nil, "invalid-role"
			end
			if member.team ~= team then
				if teamCount(room, team) >= math.ceil(self.maxPlayersPerRoom / 2) then
					return nil, "team-full"
				end
				member.team = team
				self:_changed("team", room)
			end
			return self:_view(room)
		end
	end
	return nil, "not-a-member"
end

function Registry:_addMember(room, userId, role, displayName)
	self.nextOrdinal += 1
	room.nextOrdinal += 1
	local member = {
		userId = userId,
		role = role,
		team = role == "player" and balancedTeam(room) or nil,
		displayName = cleanName(displayName, "Jugador"),
		joinedAt = self.now(),
		ordinal = self.nextOrdinal,
	}
	table.insert(room.members, member)
	self.playerRooms[userId] = room.id
	return member
end

function Registry:join(roomId, userId, role, displayName)
	self:prune()
	local room = self.rooms[roomId]
	if not room then
		return nil, "room-not-found"
	end
	if room.status == "finished" then
		return nil, "room-finished"
	end
	if not validUserId(userId) then
		return nil, "invalid-player"
	end
	if self.playerRooms[userId] then
		return nil, "already-in-room"
	end
	role = role or "player"
	if role ~= "player" and role ~= "spectator" then
		return nil, "invalid-role"
	end
	if role == "player" and countMembers(room, "player") >= self.maxPlayersPerRoom then
		return nil, "room-full"
	end
	if room.status ~= "waiting" and room.status ~= "active" then
		return nil, "room-not-joinable"
	end
	self:_addMember(room, userId, role, displayName)
	self:_changed("joined", room)
	return self:_view(room)
end

function Registry:_transferWaitingOwner(room)
	for _, member in ipairs(room.members) do
		if member.role == "player" then
			room.ownerUserId = member.userId
			return member.userId
		end
	end
	return nil
end

function Registry:leave(roomId, userId)
	local room = self.rooms[roomId]
	if not room then
		return false, "room-not-found"
	end
	local index
	for position, member in ipairs(room.members) do
		if member.userId == userId then
			index = position
			break
		end
	end
	if not index then
		return false, "not-a-member"
	end
	table.remove(room.members, index)
	self.playerRooms[userId] = nil

	if room.status == "waiting" and room.ownerUserId == userId then
		room.ownerUserId = self:_transferWaitingOwner(room)
		if room.ownerUserId == nil then
			self:_remove(room, "waiting-room-empty")
			return true, "room-closed"
		end
	elseif room.status == "active" and room.ownerUserId == userId then
		-- The match belongs to the session, not to the creator's connection.
		-- Once active, leaving never stops or transfers control of the match.
		room.ownerUserId = nil
	end

	if room.status == "waiting" and countMembers(room, "player") == 0 then
		self:_remove(room, "waiting-room-empty")
		return true, "room-closed"
	end
	self:_changed("left", room)
	return true, self:_view(room)
end

function Registry:start(roomId, userId)
	local room = self.rooms[roomId]
	if not room then
		return nil, "room-not-found"
	end
	if room.status ~= "waiting" then
		return nil, "room-not-waiting"
	end
	if room.ownerUserId ~= userId then
		return nil, "host-only"
	end
	if countMembers(room, "player") < 1 then
		return nil, "no-players"
	end
	local started, failure = self:_callback(self.startSession, room.id, self:_view(room))
	if not started then
		return nil, "session-start-failed:" .. tostring(failure)
	end
	room.status = "active"
	room.startedAt = self.now()
	self:_changed("started", room)
	return self:_view(room)
end

function Registry:finish(roomId, result)
	local room = self.rooms[roomId]
	if not room then
		return false, "room-not-found"
	end
	if room.status ~= "active" then
		return false, "room-not-active"
	end
	room.status = "finished"
	-- The record stays for a while so clients can process the result, but its players are free at once.
	for _, member in ipairs(room.members) do
		if self.playerRooms[member.userId] == room.id then
			self.playerRooms[member.userId] = nil
		end
	end
	room.closedAt = self.now()
	room.result = type(result) == "table" and result or nil
	if not room.sessionClosed then
		room.sessionClosed = true
		self:_callback(self.closeSession, room.id, "match-finished", self:_view(room))
	end
	self:_changed("finished", room)
	return true, self:_view(room)
end

function Registry:get(roomId)
	self:prune()
	local room = self.rooms[roomId]
	return room and self:_view(room) or nil
end

function Registry:listPublic()
	self:prune()
	local result = {}
	for _, room in pairs(self.rooms) do
		if room.status == "waiting" or room.status == "active" then
			table.insert(result, self:_view(room))
		end
	end
	table.sort(result, function(a, b)
		if a.status ~= b.status then
			return a.status == "waiting"
		end
		if a.createdAt ~= b.createdAt then
			return a.createdAt < b.createdAt
		end
		return a.id < b.id
	end)
	return result
end

function Registry:getRoomIdForPlayer(userId)
	return self.playerRooms[userId]
end

function Registry:destroy()
	local rooms = {}
	for _, room in pairs(self.rooms) do
		table.insert(rooms, room)
	end
	for _, room in ipairs(rooms) do
		self:_remove(room, "registry-destroyed")
	end
end

return Registry
