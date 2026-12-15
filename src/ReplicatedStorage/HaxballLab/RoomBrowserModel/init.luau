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
	["room-limit"] = "Ya hay 4 salas públicas. Prueba más tarde.",
	["room-full"] = "La sala está llena.",
	["room-finished"] = "La partida ya terminó.",
	["room-not-found"] = "Esa sala ya no existe.",
	["room-not-joinable"] = "Ahora mismo no puedes entrar a esa sala.",
	["already-in-room"] = "Ya estás en una sala.",
	["already-in-match"] = "Ya estás en una partida.",
	["not-in-room"] = "No estás en una sala.",
	["host-only"] = "Solo el anfitrión puede iniciar la partida.",
	["no-players"] = "Hace falta al menos un jugador.",
	["invalid"] = "Algo salió mal. Prueba otra vez.",
	["invalid-role"] = "Algo salió mal. Prueba otra vez.",
	["invalid-owner"] = "Algo salió mal. Prueba otra vez.",
	["invalid-player"] = "Algo salió mal. Prueba otra vez.",
	["id-unavailable"] = "No se pudo crear la sala. Prueba otra vez.",
	["room-not-waiting"] = "La partida ya empezó.",
	["team-full"] = "Ese equipo ya está completo.",
	["invalid-team"] = "Ese equipo no está disponible.",
	["not-a-member"] = "Ya no formas parte de esa sala.",
	["reservation-expired"] = "Se agotó el tiempo de tu reserva.",
	["teleport-failed"] = "No se pudo entrar a la sala. Prueba otra vez.",
	["private-needs-lock"] = "Activa «solo amigos» o añade una contraseña.",
	["bad-password"] = "La contraseña debe tener entre 4 y 24 caracteres.",
	["bad-request"] = "Revisa los datos e inténtalo otra vez.",
	["too-fast"] = "Espera un momento antes de crear otra sala.",
	["store-error"] = "No se pudo conectar con las salas privadas. Prueba otra vez.",
	["reserve-failed"] = "No se pudo preparar la sala. Prueba otra vez.",
	["too-many-attempts"] = "Demasiados intentos. Espera un minuto.",
	["no-private-room"] = "No hay ninguna sala privada con ese código.",
	["friend-check-failed"] = "No se pudo comprobar si son amigos. Prueba otra vez.",
	["friends-only"] = "Solo pueden entrar los amigos del anfitrión.",
	["wrong-password"] = "La contraseña no es correcta.",
	["need-code"] = "Escribe el código de la sala.",
	["managed-only"] = "Las salas públicas se crean automáticamente. Para jugar con amigos, crea una privada.",
	["no-room-available"] = "No hay una sala con sitio ahora mismo. Elige una de la lista o prueba en unos segundos.",
	["already-private"] = "Ya estás en una sala privada.",
}
local GENERIC_ERROR = "Algo salió mal. Prueba otra vez."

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

local STATUS_TEXT = { waiting = "En espera", active = "Jugando" }

-- userId: the local player's id; with it, membership follows the member lists the server sends.
function RoomBrowserModel.new(userId)
	return setmetatable({
		userId = userId,
		entry = nil, -- { roomId, team } once my waiting room has started, until a screen takes it
		spectating = nil, -- room id I joined as a watcher (no seat)
		spectateRequest = nil, -- the same id, until a screen takes it and opens the pitch
		reservation = nil, -- { roomId, name, team, expiresAt }: a seat kept after a lost connection
		rooms = {},
		myRoomId = nil,
		message = nil,
		pending = nil, -- action name while a request waits for its answer
		private = nil, -- unknown until the server says; false on a public server, { code } on a private one
		listeners = {},
	}, RoomBrowserModel)
end

function RoomBrowserModel:subscribe(callback)
	table.insert(self.listeners, callback)
	return function()
		local index = table.find(self.listeners, callback)
		if index then
			table.remove(self.listeners, index)
		end
	end
end

function RoomBrowserModel:_changed()
	for _, callback in ipairs(self.listeners) do
		callback(self)
	end
end

local function findRoom(rooms, roomId)
	for _, room in ipairs(rooms) do
		if room.id == roomId then
			return room
		end
	end
	return nil
end

local function memberOf(room, userId)
	for _, member in ipairs(room and room.members or {}) do
		if member.userId == userId then
			return member
		end
	end
	return nil
end

function RoomBrowserModel:applyList(list)
	self.listRevision = (self.listRevision or 0) + 1 -- lets a caller wait for a list newer than its request
	local rooms = {}
	if type(list) == "table" then
		for _, room in ipairs(list) do
			if type(room) == "table" and type(room.id) == "string" then
				table.insert(rooms, room)
			end
		end
	end
	local before = self.myRoomId and findRoom(self.rooms, self.myRoomId)
	self.rooms = rooms
	-- The server is the authority: a room that disappeared also ends our membership in it.
	if self.userId then
		local mine
		for _, room in ipairs(rooms) do
			if memberOf(room, self.userId) then
				mine = room.id
			end
		end
		self.myRoomId = mine
	elseif self.myRoomId and not findRoom(rooms, self.myRoomId) then
		self.myRoomId = nil
	end
	local now = self.myRoomId and findRoom(rooms, self.myRoomId)
	if now and now.status == "active" and before and before.id == now.id and before.status == "waiting" then
		local member = memberOf(now, self.userId)
		if member and member.role == "player" then
			self.entry = { roomId = now.id, team = member.team }
		end
	end
	if self.entry and self.entry.roomId ~= self.myRoomId then
		self.entry = nil
	end
	if self.spectating and self.spectating ~= self.myRoomId then
		self.spectating, self.spectateRequest = nil, nil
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

-- The server's answer to "what kind of server is this": { private, code?, roomId? }.
function RoomBrowserModel:applyPrivate(status)
	if type(status) ~= "table" then
		return
	end
	if status.private == true then
		self.private = { code = type(status.code) == "string" and status.code or nil }
		if type(status.roomId) == "string" then
			self.myRoomId = status.roomId
		end
	else
		self.private = false
	end
	self:_changed()
end

-- A request that cannot be sent as typed.
function RoomBrowserModel:reject(reason)
	self.message = RoomBrowserModel.messageFor(reason)
	self:_changed()
end

function RoomBrowserModel:applyResult(result)
	if type(result) ~= "table" then
		return
	end
	self.pending = nil
	if result.ok then
		self.message = nil
		if result.action == "privateCreate" or result.action == "privateJoin" then
			self.message = "Entrando a la sala privada…"
		elseif result.action == "privateExit" then
			self.message = "Volviendo al hub…"
			self.myRoomId, self.entry = nil, nil
		elseif result.action == "create" or result.action == "join" then
			self.reservation = nil
			self.myRoomId = result.room and result.room.id or self.myRoomId
			-- Joining a match that is already running goes straight to choosing a side, or to the pitch
			-- when I joined only to watch.
			if result.action == "join" and result.room then
				local member = memberOf(result.room, self.userId)
				if member and member.role == "spectator" then
					self.spectating, self.spectateRequest = result.room.id, result.room.id
				elseif result.room.status == "active" then
					self.entry = { roomId = result.room.id }
				end
			end
		elseif result.action == "resume" and result.room and result.room.remote then
			-- The server is moving me to where my seat is.
			self.travelling = true
			self.resumeError = nil
		elseif result.action == "resume" and result.room then
			self.reservation = nil
			self.myRoomId = result.room.id
			if not findRoom(self.rooms, result.room.id) then
				table.insert(self.rooms, result.room)
			end
			-- Straight back to the side I was on.
			self.entry = { roomId = result.room.id, team = result.room.resumeTeam }
		elseif result.action == "leave" then
			self.myRoomId = nil
			self.entry = nil
			self.spectating, self.spectateRequest = nil, nil
		end
	else
		if result.action == "resume" then
			self.travelling = nil
			self.resumeError = RoomBrowserModel.messageFor(result.reason)
			-- A failed trip can be tried again; anything else means the seat is gone.
			if result.reason ~= "teleport-failed" then
				self.reservation = nil
			end
		end
		self.message = RoomBrowserModel.messageFor(result.reason)
	end
	self:_changed()
end

-- Which running room the player is looking at (nil: none). The picture itself changes many times a
-- second, so it does not notify listeners; the preview screen reads it every frame.
function RoomBrowserModel:setWatching(roomId)
	self.watching = roomId
	self.preview = nil
	self:_changed()
end

function RoomBrowserModel:applyPreview(picture)
	if type(picture) ~= "table" or picture.id ~= self.watching or self.watching == nil then
		return
	end
	if picture.closed then
		self.watching, self.preview = nil, nil
		self.message = RoomBrowserModel.Reasons["room-finished"]
		self:_changed()
	else
		self.preview = picture
	end
end

-- The pending "go to the pitch" request, delivered once: { roomId, team? }.
function RoomBrowserModel:takeEntry()
	local entry = self.entry
	self.entry = nil
	return entry
end

-- The server's answer to "is a seat being kept for me": its offer, or false.
function RoomBrowserModel:applyReservation(info, now)
	self.travelling = nil
	if type(info) == "table" and type(info.roomId) == "string" and type(info.seconds) == "number" then
		self.reservation = { roomId = info.roomId, name = info.name, team = info.team, expiresAt = now + info.seconds }
	else
		self.reservation = nil
	end
	self:_changed()
end

-- The offer still open at `now`: { name, seconds }, or nil. Nothing while already in a room.
function RoomBrowserModel:resumeOffer(now)
	local offer = self.reservation
	if not offer or self.myRoomId or now >= offer.expiresAt then
		return nil
	end
	return { name = offer.name or "Sala pública", seconds = math.ceil(offer.expiresAt - now),
		travelling = self.travelling == true }
end

-- The pending "open the pitch to watch" request, delivered once: the room id.
function RoomBrowserModel:takeSpectate()
	local roomId = self.spectateRequest
	self.spectateRequest = nil
	return roomId
end

function RoomBrowserModel:room(roomId)
	return findRoom(self.rooms, roomId)
end

-- What the waiting-room screen draws for the room I am in; nil outside a room.
function RoomBrowserModel:myRoom()
	local room = self.myRoomId and findRoom(self.rooms, self.myRoomId)
	-- A watcher holds no seat: there is no waiting room to show them.
	if not room or room.id == self.spectating then
		return nil
	end
	local maxPlayers = room.maxPlayers or RoomBrowserModel.MAX_PLAYERS
	local perTeam = math.ceil(maxPlayers / 2)
	local teams = { red = {}, blue = {} }
	local myTeam = nil
	for _, member in ipairs(room.members or {}) do
		local seats = member.role == "player" and teams[member.team]
		if seats and #seats < perTeam then
			local isYou = member.userId == self.userId
			if isYou then
				myTeam = member.team
			end
			table.insert(seats, {
				name = member.displayName or "Jugador",
				isHost = member.userId == room.ownerUserId,
				isYou = isYou,
			})
		end
	end
	local isHost = self.userId ~= nil and room.ownerUserId == self.userId
	local waiting = room.status ~= "active"
	local idle = self.pending == nil
	return {
		id = room.id,
		name = room.name or "Sala pública",
		privateCode = self.private and self.private.code or nil,
		waiting = waiting,
		isHost = isHost,
		hostName = room.ownerName,
		perTeam = perTeam,
		teams = teams,
		myTeam = myTeam,
		playerCount = room.playerCount or 0,
		maxPlayers = maxPlayers,
		spectators = room.spectatorCount or 0,
		canStart = idle and waiting and isHost,
		canLeave = idle,
		canEnter = idle and not waiting,
		canSwitch = {
			red = idle and waiting and myTeam ~= "red" and #teams.red < perTeam,
			blue = idle and waiting and myTeam ~= "blue" and #teams.blue < perTeam,
		},
	}
end

-- Rooms of this server (the shared private ones, listed from other servers, are not counted).
function RoomBrowserModel:liveCount()
	local count = 0
	for _, room in ipairs(self.rooms) do
		if not room.isPrivate then
			count += 1
		end
	end
	return count
end

function RoomBrowserModel:privateCount()
	return #self.rooms - self:liveCount()
end

local LOCK_TEXT = { password = "Contraseña", friends = "Solo amigos", both = "Amigos y contraseña" }

-- True while the server keeps its own public rooms (Sala 1, Sala 2, ...): then players only join them
-- or make a private room, so the public "create" button has no use.
function RoomBrowserModel:serverManaged()
	for _, room in ipairs(self.rooms) do
		if room.managed then
			return true
		end
	end
	return false
end

-- Whether the "create room" button should be enabled, and why not otherwise.
function RoomBrowserModel:canCreate()
	if self.pending then
		return false, nil
	end
	if self:serverManaged() then
		return false, RoomBrowserModel.Reasons["managed-only"]
	end
	if self.myRoomId then
		return false, RoomBrowserModel.Reasons["already-in-room"]
	end
	if self:liveCount() >= RoomBrowserModel.MAX_ROOMS then
		return false, RoomBrowserModel.Reasons["room-limit"]
	end
	return true, nil
end

-- One display row per room: text and flags only; a view decides how to draw them.
-- "2 vs 1" for a row: while waiting nobody is on the pitch yet, so the chosen sides are counted;
-- once running it is the match's own roster.
local function rosterText(room, roster)
	if room.status ~= "active" then
		local red, blue = 0, 0
		for _, member in ipairs(room.members or {}) do
			if member.role == "player" and member.team == "red" then
				red += 1
			elseif member.role == "player" and member.team == "blue" then
				blue += 1
			end
		end
		return string.format("%d vs %d", red, blue)
	end
	return roster and string.format("%d vs %d", roster.red or 0, roster.blue or 0) or nil
end

function RoomBrowserModel:rows()
	local rows = {}
	local busy = self.pending ~= nil
	for _, room in ipairs(self.rooms) do
		local players = room.playerCount or 0
		local maxPlayers = room.maxPlayers or RoomBrowserModel.MAX_PLAYERS
		-- Seats kept for players who lost their connection are not on offer.
		local open = math.max(0, maxPlayers - players - (room.reservedCount or 0))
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
			rosterText = rosterText(room, roster),
			theme = room.theme,
			isMine = isMine,
			managed = room.managed == true,
			isPrivate = room.isPrivate == true,
			code = room.code,
			lock = room.lock,
			lockText = room.isPrivate and (LOCK_TEXT[room.lock] or LOCK_TEXT.friends) or nil,
			needsPassword = room.isPrivate == true and (room.lock == "password" or room.lock == "both"),
			canPlay = not busy and not isMine and self.myRoomId == nil and open > 0,
			-- Only a running match has something real to watch.
			canWatch = not busy and room.status == "active",
			fullHint = open == 0 and RoomBrowserModel.Reasons["room-full"] or nil,
		})
	end
	return rows
end

-- Quick play ---------------------------------------------------------------------------------------------

-- People on each side of a room: its member list when the server sent one, otherwise the match roster minus
-- the bots (a bot gives its seat to a person, so bots never count as people).
local function humansPerSide(room)
	if type(room.members) == "table" then
		local red, blue = 0, 0
		for _, member in ipairs(room.members) do
			if member.role == "player" and member.team == "red" then
				red += 1
			elseif member.role == "player" and member.team == "blue" then
				blue += 1
			end
		end
		return red, blue
	end
	local roster = room.roster or {}
	return math.max(0, (roster.red or 0) - (roster.redBots or 0)), math.max(0, (roster.blue or 0) - (roster.blueBots or 0))
end

-- The public room Juego rápido should send the player to, or nil (with a reason) when none can take them.
-- A room qualifies when it is public, not finished and has a free seat on a side. Among those:
--   1. more people (bots do not count: a room of 2 people and 2 bots loses to one with 2 against 2 people),
--   2. the better balance between the sides once the player has joined the smaller one,
--   3. the lowest slot, so "Sala 1" wins ties and also when everything is empty.
-- Returns roomId, side ("red" | "blue": the side with fewer people, red on a tie).
function RoomBrowserModel:quickPlayChoice()
	if self.myRoomId then
		return nil, "already-in-room"
	end
	local best, bestKey, bestSide
	for index, room in ipairs(self.rooms) do
		if not room.isPrivate and room.status ~= "finished" then
			local maxPlayers = room.maxPlayers or RoomBrowserModel.MAX_PLAYERS
			local perSide = math.ceil(maxPlayers / 2)
			local red, blue = humansPerSide(room)
			local open = maxPlayers - (room.playerCount or red + blue) - (room.reservedCount or 0)
			local side = red <= blue and "red" or "blue"
			local mine, other = side == "red" and red or blue, side == "red" and blue or red
			if open > 0 and mine < perSide then
				local key = { -(red + blue), math.abs((mine + 1) - other), room.slot or (1000 + index), index }
				local better = bestKey == nil
				if bestKey then
					for position = 1, #key do
						if key[position] ~= bestKey[position] then
							better = key[position] < bestKey[position]
							break
						end
					end
				end
				if better then
					best, bestKey, bestSide = room, key, side
				end
			end
		end
	end
	if not best then
		return nil, "no-room-available"
	end
	return best.id, bestSide
end

return RoomBrowserModel
