-- Public-room flow: joins PublicRoomRegistry (who is in which room, lifecycle) to
-- MatchSessionManager (the isolated match of each room). It owns no match data.
--
-- options:
--   registryModule  the PublicRoomRegistry module
--   sessions        a MatchSessionManager
--   now             clock function (default os.clock)
--   emptyGrace      seconds an active room may have no players before it is finished (default 20)
--   onChanged(kind, view)  called for every registry change (live room list for the browser)
local RoomManager = {}
RoomManager.__index = RoomManager

-- The manager of the running server, so scenarios can reach it like MatchSessionManager.Current.
RoomManager.Current = nil

local DEFAULT_EMPTY_GRACE = 20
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
		emptySince = {}, -- room id -> time the room became empty of players
		info = {}, -- room id -> { roster = counts, theme = name } published by the room's session
		sinceMaintenance = 0,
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
	return self.registry:createPublic(player.UserId, name, player.DisplayName or player.Name)
end

function RoomManager:Join(player, roomId, role)
	if busyElsewhere(self, player) then
		return nil, "already-in-match"
	end
	local view, reason = self.registry:join(roomId, player.UserId, role, player.DisplayName or player.Name)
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
	local now = self.now()
	for _, room in ipairs(self.registry:listPublic()) do
		if room.status == "active" and room.playerCount == 0 then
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

function RoomManager:Destroy()
	self.registry:destroy()
end

return RoomManager
