-- Client side of the room requests (Phase 4 foundation): sends the server's room orders through the
-- "Control" remote and feeds the answers into a RoomBrowserModel. The remote is injected (anything with
-- :FireServer), so this module has no dependency on Roblox services and is tested headless.
local RoomBrowserNet = {}
RoomBrowserNet.__index = RoomBrowserNet

-- The server ignores room requests closer than 0.3 s; keep a margin so a double press is not lost.
RoomBrowserNet.MIN_INTERVAL = 0.4
RoomBrowserNet.NAME_LIMIT = 28

-- options: { remote = <has FireServer>, model = RoomBrowserModel, clock = function() -> seconds }
function RoomBrowserNet.new(options)
	assert(options and options.remote and options.model, "remote and model required")
	return setmetatable({
		remote = options.remote,
		model = options.model,
		clock = options.clock or os.clock,
		lastSent = {},
	}, RoomBrowserNet)
end

function RoomBrowserNet:_send(action, ...)
	local now = self.clock()
	-- Asking for the list or a preview is spaced on its own, so it never swallows a button press.
	local bucket = (action == "list" or action == "watch" or action == "reservation" or action == "privateStatus")
		and action or "order"
	if now - (self.lastSent[bucket] or -100) < RoomBrowserNet.MIN_INTERVAL then
		return false, "too-fast"
	end
	self.lastSent[bucket] = now
	self.remote:FireServer(...)
	if bucket == "order" then
		self.model:setPending(action)
	end
	return true
end

-- Subscribes to live room changes and asks for the current list.
function RoomBrowserNet:requestList()
	return self:_send("list", "roomList")
end

function RoomBrowserNet:create(name)
	local allowed, reason = self.model:canCreate()
	if not allowed then
		return false, reason
	end
	if type(name) == "string" then
		name = string.sub(name, 1, RoomBrowserNet.NAME_LIMIT)
	else
		name = nil
	end
	return self:_send("create", "roomCreate", name)
end

-- role: "player" (default) or "spectator"
function RoomBrowserNet:join(roomId, role)
	if type(roomId) ~= "string" then
		return false, "invalid"
	end
	return self:_send("join", "roomJoin", roomId, role == "spectator" and "spectator" or "player")
end

function RoomBrowserNet:leave()
	return self:_send("leave", "roomLeave")
end

function RoomBrowserNet:start()
	return self:_send("start", "roomStart")
end

-- Asks whether a seat is being kept for me after a lost connection.
function RoomBrowserNet:requestReservation()
	return self:_send("reservation", "roomReservation")
end

-- Takes that seat back.
function RoomBrowserNet:resume()
	return self:_send("resume", "roomResume")
end

-- Private rooms. The checks here only spare a trip: the server repeats every one.
function RoomBrowserNet:requestPrivateStatus()
	return self:_send("privateStatus", "privateStatus")
end

function RoomBrowserNet:privateCreate(friendsOnly, password)
	if type(password) ~= "string" or password == "" then
		password = nil
	end
	local reason = nil
	if not friendsOnly and not password then
		reason = "private-needs-lock"
	elseif password and (#password < 4 or #password > 24) then
		reason = "bad-password"
	end
	if reason then
		self.model:reject(reason)
		return false, reason
	end
	return self:_send("privateCreate", "privateCreate", { friendsOnly = friendsOnly == true, password = password })
end

function RoomBrowserNet:privateJoin(code, password)
	if type(code) ~= "string" or not string.find(code, "%S") then
		self.model:reject("need-code")
		return false, "need-code"
	end
	if type(password) ~= "string" or password == "" then
		password = nil
	end
	return self:_send("privateJoin", "privateJoin", string.sub(code, 1, 32), password and string.sub(password, 1, 64))
end

-- Leaves a private server for the public Hub.
function RoomBrowserNet:privateExit()
	return self:_send("privateExit", "privateExit")
end

-- Starts looking at a running room, or stops with nil.
function RoomBrowserNet:watch(roomId)
	if roomId ~= nil and type(roomId) ~= "string" then
		return false, "invalid"
	end
	local sent, reason = self:_send("watch", "roomWatch", roomId)
	if sent then
		self.model:setWatching(roomId)
	end
	return sent, reason
end

-- Side to take when my waiting room starts.
function RoomBrowserNet:setTeam(team)
	if team ~= "red" and team ~= "blue" then
		return false, "invalid"
	end
	return self:_send("team", "roomTeam", team)
end

-- Call with every Control event the client receives. Returns true when it was a room message.
function RoomBrowserNet:handle(kind, payload)
	if kind == "roomList" then
		self.model:applyList(payload)
		return true
	elseif kind == "roomPreview" then
		self.model:applyPreview(payload)
		return true
	elseif kind == "roomReservation" then
		self.model:applyReservation(payload, self.clock())
		return true
	elseif kind == "privateStatus" then
		self.model:applyPrivate(payload)
		return true
	elseif kind == "roomResult" then
		self.model:applyResult(payload)
		return true
	end
	return false
end

return RoomBrowserNet
