-- Connects private rooms to this server. On a public server it makes and enters them; on a server
-- reserved for one it lets in only who was admitted and puts them in that server's room, which no
-- public list can show because every server keeps its own rooms.
--
-- options: gate (TeleportGate), service (PrivateRoomService), rooms (RoomManager),
--          remote (the control RemoteEvent), busy(player) -> true while in a room or a match,
--          setRoom(userId, roomId)
local ARRIVAL_TRIES = 3
local REFRESH_SECONDS = 60
local PUBLISH_SECONDS = 15 -- a reserved server re-posts its line on the shared list
local LISTING_SECONDS = 8 -- a public server re-reads the shared list
local ORDER_COOLDOWN = 0.35

local PrivateGateway = {}
PrivateGateway.__index = PrivateGateway

function PrivateGateway.new(options)
	return setmetatable({
		gate = options.gate,
		service = options.service,
		rooms = options.rooms,
		remote = options.remote,
		busy = options.busy,
		setRoom = options.setRoom,
		admitted = {}, -- player -> { code, ownerId, roomId? }
		travelling = {}, -- player -> true while an order is being carried out
		orderedAt = {},
		accessCode = nil, -- this server's, once someone admitted has arrived
		sinceRefresh = 0,
		sincePublish = 0,
		sinceListing = LISTING_SECONDS, -- read at the first step
		listed = {}, -- the shared list as last read, for the public server's room list
		onListing = options.onListing, -- called with the new list when it changed
		started = false, -- the room of a reserved server has begun its match
	}, PrivateGateway)
end

function PrivateGateway:IsReserved()
	return self.gate.isReserved()
end

-- Room orders are for everyone on a public server, and only for admitted players on a reserved one.
function PrivateGateway:Allows(player)
	return not self:IsReserved() or self.admitted[player] ~= nil
end

function PrivateGateway:AccessCode()
	return self:IsReserved() and self.accessCode or nil
end

function PrivateGateway:_status(player)
	if not self:IsReserved() then
		return { private = false }
	end
	local info = self.admitted[player]
	if not info then
		return nil -- still being checked: the client asks again
	end
	return { private = true, code = info.code, roomId = info.roomId }
end

function PrivateGateway:_tell(player)
	local status = self:_status(player)
	if status and player.Parent then
		self.remote:FireClient(player, "privateStatus", status)
	end
end

-- The first admitted player opens this server's room; the rest join it. Someone with a kept seat
-- is left to take it back from the Hub, so their side is not chosen for them.
function PrivateGateway:_seatInRoom(player, info)
	if self.rooms:Reservation(player) then
		return
	end
	local existing = self.rooms:List()[1]
	local view
	if existing then
		view = self.rooms:Join(player, existing.id, "player")
	else
		view = self.rooms:Create(player, "Sala privada")
	end
	if view then
		info.roomId = view.id
		self.setRoom(player.UserId, view.id)
	end
end

function PrivateGateway:PlayerAdded(player)
	if not self:IsReserved() then
		return
	end
	task.spawn(function()
		local info, reason
		for try = 1, ARRIVAL_TRIES do
			info, reason = self.service:arrive(self.gate.privateServerId(), player.UserId)
			if info or reason ~= "store-error" then
				break
			end
			task.wait(try)
		end
		if not player.Parent then
			return
		end
		if not info then
			warn("[SimpleSoccer] private arrival refused: " .. tostring(reason))
			if not self.gate.send(player, {}) then
				player:Kick("No tienes acceso a esta sala privada.")
			end
			return
		end
		self.accessCode = info.accessCode
		local entry = { code = info.code, ownerId = info.ownerId }
		self:_seatInRoom(player, entry)
		self.admitted[player] = entry
		self.service:refresh(self.gate.privateServerId())
		self:_tell(player)
	end)
end

function PrivateGateway:PlayerRemoving(player)
	self.admitted[player] = nil
	self.travelling[player] = nil
	self.orderedAt[player] = nil
end

function PrivateGateway:Handle(player, kind, a, b)
	if kind == "privateStatus" then
		self:_tell(player)
		return
	end
	local now = os.clock()
	if self.travelling[player] or now - (self.orderedAt[player] or -100) < ORDER_COOLDOWN then
		return
	end
	self.orderedAt[player] = now
	local action = kind
	local function reply(ok, payload)
		if player.Parent then
			self.remote:FireClient(player, "roomResult", {
				action = action,
				ok = ok,
				reason = not ok and payload or nil,
				room = ok and payload or nil,
			})
		end
	end
	local reserved = self:IsReserved()
	if kind == "privateExit" then
		if not reserved then
			reply(false, "bad-request")
			return
		end
	elseif kind == "privateCreate" or kind == "privateJoin" then
		if reserved then
			reply(false, "already-private")
			return
		end
		if self.busy(player) then
			reply(false, "already-in-room")
			return
		end
	else
		return
	end
	self.travelling[player] = true
	task.spawn(function()
		local ok, result
		if kind == "privateCreate" then
			ok, result = self.service:create(player, a)
		elseif kind == "privateJoin" then
			ok, result = self.service:join(player, a, b)
		else
			self.rooms:Leave(player)
			self.rooms:DropReservation(player.UserId)
			self.setRoom(player.UserId, nil)
			ok = self.gate.send(player, {})
			result = ok and {} or "teleport-failed"
		end
		self.travelling[player] = nil
		reply(ok, result)
	end)
end

-- Lines for the room browser: the private rooms waiting to start. Only public servers show them.
function PrivateGateway:Listing()
	return self:IsReserved() and {} or self.listed
end

-- The room of this reserved server started its match: it leaves the shared list for good.
function PrivateGateway:RoomStarted()
	if not self:IsReserved() then
		return
	end
	self.started = true
	task.spawn(function()
		self.service:publish(self.gate.privateServerId(), nil, 0, false)
	end)
end

local function sameListing(a, b)
	if #a ~= #b then
		return false
	end
	for index, line in ipairs(a) do
		local other = b[index]
		if line.code ~= other.code or line.players ~= other.players or line.lock ~= other.lock then
			return false
		end
	end
	return true
end

function PrivateGateway:Step(dt)
	if not self:IsReserved() then
		self.sinceListing += dt
		if self.sinceListing >= LISTING_SECONDS then
			self.sinceListing = 0
			task.spawn(function()
				local fresh = self.service:listing()
				if not sameListing(self.listed, fresh) then
					self.listed = fresh
					if self.onListing then
						self.onListing(fresh)
					end
				end
			end)
		end
		return
	end
	self.sincePublish += dt
	if self.sincePublish >= PUBLISH_SECONDS and not self.started then
		self.sincePublish = 0
		local view = self.rooms:List()[1]
		if view and view.status == "waiting" then
			local owner = view.ownerName
			task.spawn(function()
				self.service:publish(self.gate.privateServerId(), owner, view.playerCount, true)
			end)
		end
	end
	self.sinceRefresh += dt
	if self.sinceRefresh >= REFRESH_SECONDS then
		self.sinceRefresh = 0
		task.spawn(function()
			self.service:refresh(self.gate.privateServerId())
		end)
	end
end

return PrivateGateway
