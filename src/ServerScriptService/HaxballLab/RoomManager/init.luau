-- Public-room flow: joins PublicRoomRegistry (who is in which room, lifecycle) to
-- MatchSessionManager (the isolated match of each room). It owns no match data.
--
-- options:
--   registryModule  the PublicRoomRegistry module
--   sessions        a MatchSessionManager
--   now             clock function (default os.clock)
--   emptyGrace      seconds an active room may have no players before it is finished (default 20)
--   reserveSeconds  how long a disconnected player's seat is kept (default 60)
--   managed         { permanent = 2, maxSlots = 4, crowdAt = 6, spawnCooldown = 30 } to let the server keep
--                   its own rooms: Sala 1..permanent never close; the next slots open when every open
--                   room holds `crowdAt` players or more, and close again once empty. nil: off.
--   onChanged(kind, view)  called for every registry change (live room list for the browser)
local RoomManager = {}
RoomManager.__index = RoomManager

-- The manager of the running server, so scenarios can reach it like MatchSessionManager.Current.
RoomManager.Current = nil

local DEFAULT_EMPTY_GRACE = 20
local DEFAULT_RESERVE_SECONDS = 60
local MAINTENANCE_INTERVAL = 1

function RoomManager.new(options)
	assert(type(options) == "table" and options.registryModule and options.sessions, "registryModule and sessions required")
	local sessions = options.sessions
	local hooks = sessions:RegistryHooks()
	local self = setmetatable({
		sessions = sessions,
		now = options.now or os.clock,
		emptyGrace = options.emptyGrace or DEFAULT_EMPTY_GRACE,
		onChanged = options.onChanged,
		reserveSeconds = options.reserveSeconds or DEFAULT_RESERVE_SECONDS,
		reservations = {}, -- userId -> { roomId, team, expires }
		emptySince = {}, -- room id -> time the room became empty of players
		info = {}, -- room id -> { roster = counts, theme = name } published by the room's session
		sinceMaintenance = 0,
		managed = options.managed and {
			permanent = options.managed.permanent or 2,
			maxSlots = options.managed.maxSlots or 4,
			crowdAt = options.managed.crowdAt or 6,
			spawnCooldown = options.managed.spawnCooldown or 30,
		} or nil,
		slotOpenedAt = {}, -- slot -> time the server last opened it
	}, RoomManager)
	self.registry = options.registryModule.new({
		-- Late-bound so a test (or a different clock) can replace RoomManager.now after construction.
		now = function()
			return self.now()
		end,
		maxPublicRooms = options.maxPublicRooms,
		maxPlayersPerRoom = options.maxPlayersPerRoom,
		finishedRetentionSeconds = options.finishedRetentionSeconds,
		createSession = hooks.createSession,
		startSession = hooks.startSession,
		closeSession = hooks.closeSession,
		onChanged = function(kind, view)
			if kind == "removed" or kind == "finished" then
				self.emptySince[view.id] = nil
			end
			if kind == "removed" then
				self.info[view.id] = nil
			end
			if self.onChanged then
				self.onChanged(kind, view)
			end
		end,
	})
	return self
end

function RoomManager:Registry()
	return self.registry
end

local function withInfo(self, view)
	local info = self.info[view.id]
	view.roster = info and info.roster and table.clone(info.roster) or nil
	view.theme = info and info.theme or nil
	view.reservedCount = self:ReservedCount(view.id)
	return view
end

function RoomManager:Theme(roomId)
	return self.info[roomId] and self.info[roomId].theme or nil
end

function RoomManager:List()
	local list = self.registry:listPublic()
	for _, view in ipairs(list) do
		withInfo(self, view)
	end
	return list
end

-- Live picture of a running room for someone looking at the browser; nil when there is nothing to show.
function RoomManager:Preview(roomId)
	local room = self.registry:get(roomId)
	local session = room and room.status == "active" and self.sessions:Get(roomId)
	if not session then
		return nil
	end
	local picture = session:Preview()
	if picture then
		picture.id = roomId
		picture.theme = picture.theme or (self.info[roomId] and self.info[roomId].theme) or nil
	end
	return picture
end

-- A room's session reports its team sizes / colour theme; they travel with the room view (never as
-- global attributes of the default match) and the live list is refreshed.
function RoomManager:SetRoomInfo(roomId, patch)
	local info = self.info[roomId]
	if not info then
		info = {}
		self.info[roomId] = info
	end
	for key, value in pairs(patch) do
		info[key] = value
	end
	local view = self.registry:get(roomId)
	if view and self.onChanged then
		self.onChanged("info", withInfo(self, view))
	end
end

function RoomManager:RoomOf(player)
	return self.registry:getRoomIdForPlayer(player.UserId)
end

-- A player who sits in the default match (or any other session) cannot also create or join a room.
local function busyElsewhere(self, player)
	return self.sessions:SessionOf(player) ~= nil
end

function RoomManager:Create(player, name)
	if busyElsewhere(self, player) then
		return nil, "already-in-match"
	end
	local view, reason = self.registry:createPublic(player.UserId, name, player.DisplayName or player.Name)
	if view then
		self:DropReservation(player.UserId)
	end
	return view, reason
end

function RoomManager:Join(player, roomId, role)
	if busyElsewhere(self, player) then
		return nil, "already-in-match"
	end
	if role ~= "spectator" then
		local room = self.registry:get(roomId)
		if room and room.playerCount + self:ReservedCount(roomId, player.UserId) >= room.maxPlayers then
			return nil, "room-full"
		end
	end
	local view, reason = self.registry:join(roomId, player.UserId, role, player.DisplayName or player.Name)
	-- Coming back to the same room through the list keeps the seat for the join that follows.
	local kept = self.reservations[player.UserId]
	if view and not (kept and kept.roomId == roomId and role ~= "spectator") then
		self:DropReservation(player.UserId)
	end
	if view and role == "spectator" then
		-- A watcher of a running room starts receiving that room's match right away.
		local session = self.sessions:Get(roomId)
		if session then
			session:AddSpectator(player)
		end
	end
	return view, reason
end

function RoomManager:Start(player, roomId)
	return self.registry:start(roomId, player.UserId)
end

-- The match this player is watching, nil when they watch none.
function RoomManager:SpectatedSession(player)
	local roomId = self.registry:getRoomIdForPlayer(player.UserId)
	local session = roomId and self.sessions:Get(roomId)
	if session and session:IsSpectator(player) then
		return session
	end
	return nil
end

-- Picks the side the player will take when the waiting room starts.
function RoomManager:SetTeam(player, team)
	local roomId = self.registry:getRoomIdForPlayer(player.UserId)
	if not roomId then
		return nil, "not-in-room"
	end
	return self.registry:setTeam(roomId, player.UserId, team)
end

-- Leaves the room the player is in: the seat in the room's match is released first, then the registry
-- hands the host role on or closes an empty waiting room.
function RoomManager:Leave(player)
	local roomId = self.registry:getRoomIdForPlayer(player.UserId)
	if not roomId then
		return false, "not-in-room"
	end
	local session = self.sessions:Get(roomId)
	if session then
		session:ForgetPlayer(player)
		self.sessions:MemberLeft(player, session)
	end
	return self.registry:leave(roomId, player.UserId)
end

-- Seats kept in a room for players other than `exceptUserId`.
function RoomManager:ReservedCount(roomId, exceptUserId)
	local count = 0
	local now = self.now()
	for userId, entry in pairs(self.reservations) do
		local session = entry.roomId == roomId and self.sessions:Get(roomId)
		-- Someone back in the room already counts as one of its players.
		if session and userId ~= exceptUserId and now < entry.expires and session:HasReservation(userId)
			and self.registry:getRoomIdForPlayer(userId) ~= roomId then
			count += 1
		end
	end
	return count
end

function RoomManager:DropReservation(userId)
	local entry = self.reservations[userId]
	if not entry then
		return
	end
	self.reservations[userId] = nil
	local session = self.sessions:Get(entry.roomId)
	if session then
		session:ReleaseReservation(userId)
		-- The room list shows the seat as free again.
		self:SetRoomInfo(entry.roomId, {})
	end
end

-- The player's connection is gone. The seat they held in a running room is kept for a while and the
-- rest is an ordinary departure, so the match carries on (bots cover as the balance asks).
function RoomManager:Disconnect(player)
	local roomId = self.registry:getRoomIdForPlayer(player.UserId)
	if not roomId then
		return false
	end
	local room = self.registry:get(roomId)
	local session = self.sessions:Get(roomId)
	local team = session and session:TeamOf(player)
	local kept = room ~= nil and room.status == "active" and team ~= nil and session:ReserveSeat(player)
	if kept then
		self.reservations[player.UserId] = { roomId = roomId, team = team, expires = self.now() + self.reserveSeconds }
	end
	self:Leave(player)
	if kept then
		self:SetRoomInfo(roomId, {})
	end
	return kept == true
end

-- What a returning player can take back: { roomId, name, team, seconds }, or nil.
function RoomManager:Reservation(player)
	local entry = self.reservations[player.UserId]
	if not entry then
		return nil
	end
	local room = self.registry:get(entry.roomId)
	local session = self.sessions:Get(entry.roomId)
	local left = entry.expires - self.now()
	if not room or room.status ~= "active" or not session or left <= 0 or not session:HasReservation(player.UserId) then
		self:DropReservation(player.UserId)
		return nil
	end
	return { roomId = entry.roomId, name = room.name, team = entry.team, seconds = math.ceil(left) }
end

-- The seat being kept for a user who is not here: { name, seconds }, or nil.
function RoomManager:KeptSeat(userId)
	local entry = self.reservations[userId]
	local room = entry and self.registry:get(entry.roomId)
	if not room then
		return nil
	end
	return { name = room.name, seconds = math.ceil(entry.expires - self.now()) }
end

-- Registers a returning player in their room again; the seat itself is taken by the normal join that
-- follows. Identity is the server's player, and the match must still be the one that was left.
function RoomManager:Resume(player)
	if busyElsewhere(self, player) then
		return nil, "already-in-match"
	end
	local offer = self:Reservation(player)
	if not offer then
		return nil, "reservation-expired"
	end
	local view, reason = self.registry:join(offer.roomId, player.UserId, "player", player.DisplayName or player.Name)
	if view then
		view.resumeTeam = offer.team
		view.theme = self:Theme(offer.roomId)
	end
	return view, reason
end

-- True when this player may take a seat in the given room's match: they must be a registered *player*
-- (not a spectator) of a room that is still waiting or active.
function RoomManager:CanSeat(player, roomId)
	local room = self.registry:get(roomId)
	if not room then
		return false, "missing"
	end
	if room.status ~= "waiting" and room.status ~= "active" then
		return false, "closed"
	end
	for _, member in ipairs(room.members) do
		if member.userId == player.UserId then
			return member.role == "player", member.role == "player" and nil or "spectator"
		end
	end
	return false, "not-a-member"
end

-- A room's match ended: the room is finished exactly once and its session is closed by the registry.
function RoomManager:OnMatchFinished(session, result)
	if session.isPrimary then
		return false, "primary"
	end
	return self.registry:finish(session.id, result)
end

function RoomManager:ForgetPlayer(player)
	if self.registry:getRoomIdForPlayer(player.UserId) then
		self:Leave(player)
	end
end

-- Periodic upkeep: expire finished records and finish active rooms nobody is in any more.
function RoomManager:Step(dt)
	self.sinceMaintenance += dt
	if self.sinceMaintenance < MAINTENANCE_INTERVAL then
		return
	end
	self.sinceMaintenance = 0
	self.registry:prune()
	self:EnsureManaged()
	local now = self.now()
	for userId, entry in pairs(table.clone(self.reservations)) do
		local room = self.registry:get(entry.roomId)
		if now >= entry.expires or not room or room.status ~= "active" then
			self:DropReservation(userId)
		end
	end
	for _, room in ipairs(self.registry:listPublic()) do
		-- A room someone may still come back to is not empty yet; the server's own first rooms never close.
		local permanent = room.managed and self.managed and room.slot <= self.managed.permanent
		if room.status == "active" and not permanent and room.playerCount == 0 and self:ReservedCount(room.id) == 0 then
			local since = self.emptySince[room.id]
			if not since then
				self.emptySince[room.id] = now
			elseif now - since >= self.emptyGrace then
				self.emptySince[room.id] = nil
				self.registry:finish(room.id, { reason = "empty" })
			end
		else
			self.emptySince[room.id] = nil
		end
	end
end

-- Live server-kept room holding `slot`, as a registry view; nil when the slot is closed.
function RoomManager:ManagedRoom(slot)
	for _, room in ipairs(self.registry:listPublic()) do
		if room.managed and room.slot == slot then
			return room
		end
	end
	return nil
end

-- Opens Sala 1..permanent whenever one is missing (the first start, or right after a match ends) and
-- the next slot while every open room is crowded. Extra rooms are closed by Step once empty.
function RoomManager:EnsureManaged()
	local config = self.managed
	if not config then
		return
	end
	local now = self.now()
	local allCrowded = true
	for slot = 1, config.maxSlots do
		local room = self:ManagedRoom(slot)
		if not room then
			local cooled = now - (self.slotOpenedAt[slot] or -math.huge) >= config.spawnCooldown
			if slot <= config.permanent or (allCrowded and cooled) then
				room = self.registry:createManaged(slot, "Sala " .. tostring(slot))
				if room then
					self.slotOpenedAt[slot] = now
				end
			end
		end
		if not room then
			break
		end
		if room.playerCount + self:ReservedCount(room.id) < config.crowdAt then
			allCrowded = false
		end
	end
end

-- Whether the server keeps its own rooms (players then only join them or make private ones).
function RoomManager:IsManaged()
	return self.managed ~= nil
end

-- Turns the server-kept rooms off and closes the ones open (tests that want an empty server).
function RoomManager:DisableManaged()
	self.managed = nil
	for _, room in ipairs(self.registry:listPublic()) do
		if room.managed then
			self.registry:finish(room.id, { reason = "managed-off" })
		end
	end
end

function RoomManager:Destroy()
	self.registry:destroy()
end

return RoomManager
