-- Client-side state of the public room browser (Phase 4 foundation). Pure data: no instances, no
-- remotes, so it can be tested without Roblox Studio and drawn by any view.
--
-- Input mirrors what the server sends through the "Control" remote:
--   applyList(list)      <- "roomList"   (array of room views from RoomManager:List())
--   applyResult(result)  <- "roomResult" ({ action, ok, reason?, room? })
-- Output: rows() for the list, status text, and whether creating a room is possible.
local RoomBrowserModel = {}
RoomBrowserModel.__index = RoomBrowserModel

RoomBrowserModel.MAX_ROOMS = 4
RoomBrowserModel.MAX_PLAYERS = 8

-- Spanish messages for the reason codes of PublicRoomRegistry / RoomManager.
RoomBrowserModel.Reasons = {
	["room-limit"] = "Ya hay 4 salas públicas abiertas. Únete a una o espera a que se libere.",
	["room-full"] = "La sala está llena.",
	["room-finished"] = "Esa partida ya terminó.",
	["room-not-found"] = "La sala ya no existe.",
	["room-not-joinable"] = "No se puede entrar a esa sala ahora.",
	["already-in-room"] = "Ya estás en una sala.",
	["already-in-match"] = "Ya estás en una partida.",
	["not-in-room"] = "No estás en ninguna sala.",
	["host-only"] = "Solo el anfitrión puede empezar la partida.",
	["no-players"] = "Hace falta al menos un jugador.",
	["invalid"] = "Petición no válida.",
	["invalid-role"] = "Petición no válida.",
	["invalid-owner"] = "Petición no válida.",
	["invalid-player"] = "Petición no válida.",
	["id-unavailable"] = "No se pudo crear la sala. Inténtalo de nuevo.",
	["room-not-waiting"] = "La partida ya empezó.",
}
local GENERIC_ERROR = "No se pudo completar la acción."

function RoomBrowserModel.messageFor(reason)
	if type(reason) ~= "string" then
		return GENERIC_ERROR
	end
	local known = RoomBrowserModel.Reasons[reason]
	if known then
		return known
	end
	-- "session-create-failed:<detail>" and similar: never show internals to the player.
	return GENERIC_ERROR
end

local STATUS_TEXT = { waiting = "EN ESPERA", active = "JUGANDO" }

function RoomBrowserModel.new()
	return setmetatable({
		rooms = {},
		myRoomId = nil,
		message = nil,
		pending = nil, -- action name while a request waits for its answer
		listeners = {},
	}, RoomBrowserModel)
end

function RoomBrowserModel:subscribe(callback)
	table.insert(self.listeners, callback)
end

function RoomBrowserModel:_changed()
	for _, callback in ipairs(self.listeners) do
		callback(self)
	end
end

function RoomBrowserModel:applyList(list)
	local rooms = {}
	if type(list) == "table" then
		for _, room in ipairs(list) do
			if type(room) == "table" and type(room.id) == "string" then
				table.insert(rooms, room)
			end
		end
	end
	self.rooms = rooms
	-- The server is the authority: a room that disappeared also ends our membership in it.
	if self.myRoomId then
		local found = false
		for _, room in ipairs(rooms) do
			if room.id == self.myRoomId then
				found = true
				break
			end
		end
		if not found then
			self.myRoomId = nil
		end
	end
	self:_changed()
end

function RoomBrowserModel:setPending(action)
	self.pending = action
	if action then
		self.message = nil
	end
	self:_changed()
end

function RoomBrowserModel:applyResult(result)
	if type(result) ~= "table" then
		return
	end
	self.pending = nil
	if result.ok then
		self.message = nil
		if result.action == "create" or result.action == "join" then
			self.myRoomId = result.room and result.room.id or self.myRoomId
		elseif result.action == "leave" then
			self.myRoomId = nil
		end
	else
		self.message = RoomBrowserModel.messageFor(result.reason)
	end
	self:_changed()
end

function RoomBrowserModel:liveCount()
	return #self.rooms
end

-- Whether the "create room" button should be enabled, and why not otherwise.
function RoomBrowserModel:canCreate()
	if self.pending then
		return false, nil
	end
	if self.myRoomId then
		return false, RoomBrowserModel.Reasons["already-in-room"]
	end
	if #self.rooms >= RoomBrowserModel.MAX_ROOMS then
		return false, RoomBrowserModel.Reasons["room-limit"]
	end
	return true, nil
end

-- One display row per room: text and flags only; a view decides how to draw them.
function RoomBrowserModel:rows()
	local rows = {}
	local busy = self.pending ~= nil
	for _, room in ipairs(self.rooms) do
		local players = room.playerCount or 0
		local maxPlayers = room.maxPlayers or RoomBrowserModel.MAX_PLAYERS
		local open = math.max(0, maxPlayers - players)
		local isMine = room.id == self.myRoomId
		local roster = room.roster
		table.insert(rows, {
			id = room.id,
			name = room.name or "Sala pública",
			statusKey = room.status == "active" and "active" or "waiting",
			statusText = STATUS_TEXT[room.status] or STATUS_TEXT.waiting,
			occupancy = string.format("%d/%d", players, maxPlayers),
			spectators = room.spectatorCount or 0,
			ownerName = room.ownerName,
			rosterText = roster and string.format("%d vs %d", roster.red or 0, roster.blue or 0) or nil,
			theme = room.theme,
			isMine = isMine,
			canPlay = not busy and not isMine and self.myRoomId == nil and open > 0,
			canWatch = not busy and not isMine and self.myRoomId == nil,
			fullHint = open == 0 and RoomBrowserModel.Reasons["room-full"] or nil,
		})
	end
	return rows
end

return RoomBrowserModel
