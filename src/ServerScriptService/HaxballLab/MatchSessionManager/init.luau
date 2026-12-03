-- Creates, finds, steps and destroys independent MatchSessions inside one server, and knows which
-- session every player belongs to. It owns no match data: each session keeps its own state, so
-- destroying or crashing one session can never touch another.
--
-- options:
--   factory(id, overrides) -> session   builds one MatchSession (the server script supplies it)
--   maxSessions                         hard cap on live sessions (default 5: the default match + 4 rooms)
--   primaryId                           id of the default session (default "main")
local MatchSessionManager = {}
MatchSessionManager.__index = MatchSessionManager

-- The manager of the running server. The server script sets it so tools and simulator scenarios
-- can reach the live sessions through the same module instance the game uses.
MatchSessionManager.Current = nil

function MatchSessionManager.new(options)
	assert(type(options) == "table" and type(options.factory) == "function", "factory required")
	return setmetatable({
		factory = options.factory,
		maxSessions = options.maxSessions or 5,
		primaryId = options.primaryId or "main",
		sessions = {},
		order = {},
		memberSession = {}, -- UserId -> session
		primary = nil,
		failures = {}, -- session id -> last step error already reported
	}, MatchSessionManager)
end

function MatchSessionManager:Count()
	return #self.order
end

function MatchSessionManager:Get(id)
	return self.sessions[id]
end

function MatchSessionManager:Primary()
	return self.primary
end

-- Builds a session. Returns session, or nil plus a reason.
function MatchSessionManager:Create(id, overrides)
	if type(id) ~= "string" or id == "" then
		return nil, "invalid-id"
	end
	if self.sessions[id] then
		return nil, "duplicate-id"
	end
	if #self.order >= self.maxSessions then
		return nil, "session-limit"
	end
	local overridesCopy = table.clone(overrides or {})
	if id == self.primaryId then
		overridesCopy.isPrimary = true
	end
	local ok, session = pcall(self.factory, id, overridesCopy)
	if not ok or type(session) ~= "table" then
		warn("Simple Soccer could not create session " .. id .. ": " .. tostring(session))
		return nil, "create-failed"
	end
	self.sessions[id] = session
	table.insert(self.order, id)
	if id == self.primaryId then
		self.primary = session
	end
	return session
end

function MatchSessionManager:SessionOf(player)
	return self.memberSession[player.UserId]
end

-- Called by a session when it gives one of its players a slot / takes it back.
function MatchSessionManager:MemberJoined(player, session)
	self.memberSession[player.UserId] = session
end

function MatchSessionManager:MemberLeft(player, session)
	if self.memberSession[player.UserId] == session then
		self.memberSession[player.UserId] = nil
	end
end

-- Which session should handle a "join" request: the one the player is already in (a repeated request
-- must never move them), otherwise the room they asked for, otherwise the default match.
function MatchSessionManager:ResolveForJoin(player, roomId)
	local existing = self.memberSession[player.UserId]
	if existing then
		return existing
	end
	if roomId ~= nil then
		if type(roomId) ~= "string" then
			return nil, "invalid"
		end
		local session = self.sessions[roomId]
		if not session then
			return nil, "missing"
		end
		return session
	end
	return self.primary, self.primary == nil and "missing" or nil
end

function MatchSessionManager:List()
	local list = {}
	for _, id in ipairs(self.order) do
		local view = self.sessions[id]:Inspect()
		table.insert(list, {
			id = id,
			participants = view.participants,
			phase = view.phase,
			score = view.score,
			isPrimary = self.sessions[id] == self.primary,
		})
	end
	return list
end

local function removeFromOrder(order, id)
	for index, value in ipairs(order) do
		if value == id then
			table.remove(order, index)
			return
		end
	end
end

-- Closes one session. The default match cannot be closed (the legacy flow depends on it).
function MatchSessionManager:Destroy(id, reason)
	local session = self.sessions[id]
	if not session then
		return false, "missing"
	end
	if session == self.primary then
		return false, "primary"
	end
	-- Remove it from the routing tables first: the session's own Destroy releases its members and
	-- calls MemberLeft, and no new request may reach a session that is closing.
	self.sessions[id] = nil
	removeFromOrder(self.order, id)
	self.failures[id] = nil
	local ok, failure = pcall(function()
		session:Destroy(reason)
	end)
	for userId, owner in pairs(table.clone(self.memberSession)) do
		if owner == session then
			self.memberSession[userId] = nil
		end
	end
	if not ok then
		warn("Simple Soccer session " .. id .. " failed while closing: " .. tostring(failure))
	end
	return true
end

function MatchSessionManager:DestroyAll(reason)
	for _, id in ipairs(table.clone(self.order)) do
		local session = self.sessions[id]
		if session == self.primary then
			session:Destroy(reason)
		else
			self:Destroy(id, reason)
		end
	end
end

-- One frame for every live session. A failure in one session is reported once and does not stop
-- the others from advancing.
function MatchSessionManager:Step(dt)
	for _, id in ipairs(table.clone(self.order)) do
		local session = self.sessions[id]
		if session then
			local ok, failure = pcall(session.Step, session, dt)
			if not ok and self.failures[id] ~= tostring(failure) then
				self.failures[id] = tostring(failure)
				warn("Simple Soccer session " .. id .. " step failed: " .. tostring(failure))
			end
		end
	end
end

-- A player left the server: every session forgets them.
function MatchSessionManager:ForgetPlayer(player)
	for _, id in ipairs(table.clone(self.order)) do
		local session = self.sessions[id]
		if session then
			local ok, failure = pcall(session.ForgetPlayer, session, player)
			if not ok then
				warn("Simple Soccer session " .. id .. " could not forget a player: " .. tostring(failure))
			end
		end
	end
	self.memberSession[player.UserId] = nil
end

-- Callbacks in the shape PublicRoomRegistry expects, so a room created there gets its own match.
function MatchSessionManager:RegistryHooks()
	return {
		createSession = function(id, config)
			local session, reason = self:Create(id, { room = config })
			return session ~= nil, reason
		end,
		startSession = function(id)
			return self.sessions[id] ~= nil
		end,
		closeSession = function(id, reason)
			self:Destroy(id, reason)
		end,
	}
end

return MatchSessionManager
