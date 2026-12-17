-- Client side of the shared waiting room: enter/leave, state decoding, local prediction and the
-- interpolated frame handed to LobbyView. It mirrors what LabClient does for the match, but for the
-- lobby world, and it never touches the match state. Dependencies are injected so it runs headless.
--
-- deps: remotes = { control, input, state }, userId, Core, Profile, LobbyWorld, Codec,
--       NetInputClient, NetPrediction, SnapshotBuffer, clock (default os.clock)
local Client = {}
Client.__index = Client

local ENTER_TIMEOUT = 8
local STALE_AFTER = 1

local function isWhole(value)
	return type(value) == "number" and value == math.floor(value)
end

function Client.new(deps)
	assert(deps and deps.remotes and deps.userId and deps.Codec and deps.LobbyWorld, "LobbyClient dependencies are required")
	local self = setmetatable({
		deps = deps,
		clock = deps.clock or os.clock,
		active = false, -- inside the room
		entering = false, -- asked to enter, waiting for the answer
		slot = nil,
		view = nil,
		bootstrap = nil,
		latest = nil,
		lastAuthorityAt = 0,
		nextReadyAt = 0,
		enteredAt = 0,
		-- Server answers still on their way. They survive _resetNet on purpose: a visit can end and a new one begin
		-- (intermission room -> menu lobby) before the server has answered the old one, and the replies come in order
		-- (entered, left, entered). Without counting, the stale 'left' would throw the new visit out.
		enterPending = 0, -- 'enter' requests not answered yet (entered / busy / full)
		staleLefts = 0, -- 'left' replies still owed for leaves we sent ourselves
		-- Callbacks the UI can set: onChanged(active), onFull(), onBusy(), onFailed(reason), onBeltLevel(level).
		onChanged = nil,
		onFull = nil,
		onBusy = nil,
		onFailed = nil,
		onBeltLevel = nil,
	}, Client)
	self:_resetNet()
	return self
end

function Client:_resetNet()
	local deps = self.deps
	self.netInput = deps.NetInputClient.new()
	self.presentation = deps.SnapshotBuffer.new()
	self.prediction = deps.NetPrediction.new({
		build = function()
			return (deps.LobbyWorld.newWorld(deps.Core, deps.Profile))
		end,
		playerBase = 0,
		-- Same treadmill push the server applies before each tick.
		beforeStep = function(world)
			deps.LobbyWorld.applyBelt(world, self.beltLevel)
		end,
	})
	self.bootstrap, self.latest, self.slot = nil, nil, nil
	self.beltLevel, self.onBelt, self.localX, self.localY = 1, false, nil, nil
	self.lastAuthorityAt = 0
end

function Client:_notify(name, ...)
	local callback = self[name]
	if callback then
		local ok, failure = pcall(callback, ...)
		if not ok then
			warn("Lobby callback " .. name .. " failed: " .. tostring(failure))
		end
	end
end

function Client:attachView(view)
	self.view = view
	if view then
		view:setLocalSlot(self.slot)
	end
end

function Client:detachView()
	self.view = nil
end

function Client:isInside()
	return self.active or self.entering
end

function Client:enter()
	if self.active or self.entering then
		return false
	end
	self:_resetNet()
	self.entering = true
	self.enteredAt = self.clock()
	self.enterPending += 1
	self.deps.remotes.control:FireServer("enter")
	return true
end

-- Every leave we send is answered by one 'left' that must not end a later visit.
function Client:_sendLeave()
	self.staleLefts += 1
	self.deps.remotes.control:FireServer("leave")
end

function Client:leave()
	if not (self.active or self.entering) then
		return
	end
	self:_sendLeave()
	self:_finish()
end

function Client:_finish()
	local wasActive = self.active
	self.active, self.entering = false, false
	self:_resetNet()
	if self.view then
		self.view:setLocalSlot(nil)
	end
	if wasActive then
		self:_notify("onChanged", false)
	end
end

-- Same ordering and resync rules as the match client, specialised to one never-restarting world.
function Client:_accept(s)
	local latest = self.latest
	if latest and (s.matchId < latest.matchId or (s.matchId == latest.matchId and s.round == latest.round and s.tick < latest.tick)) then
		return false
	end
	local reset = latest ~= nil and (s.matchId ~= latest.matchId or s.round ~= latest.round or s.tick < latest.tick)
	local unique = latest == nil or reset or s.tick > latest.tick
	self.latest = s
	local now = self.clock()
	if unique then
		self.lastAuthorityAt = now
		self.presentation:push(s, now)
	end
	local slot
	for index, disc in ipairs(s.players or {}) do
		if disc.ownerUserId == self.deps.userId then
			slot = index
			break
		end
	end
	if slot then
		local netInput = self.netInput
		local sameEpoch = netInput.matchId == s.matchId and netInput.round == s.round
		if self.slot == slot and sameEpoch then
			netInput:confirm(s.players[slot].ack or 0, now)
		end
		if reset or s.resync or self.slot ~= slot or not sameEpoch then
			netInput:reset(s.matchId, s.round, s.players[slot].ack or 0)
		end
		if unique or self.slot ~= slot then
			self.prediction:restore(s, slot)
		end
	end
	if slot ~= self.slot then
		self.slot = slot
		if self.view then
			self.view:setLocalSlot(slot)
		end
	end
	return true
end

function Client:handleControl(kind, value, extra)
	if kind == "entered" or kind == "busy" or kind == "full" then
		if self.enterPending > 0 then
			self.enterPending -= 1
		end
		if self.enterPending > 0 then
			-- Answer to an earlier visit; a newer 'enter' is still waiting for its own answer.
			return
		end
		if kind == "entered" then
			self.staleLefts = 0 -- every older leave was answered before this reply (the server answers in order)
		end
	elseif kind == "left" and self.staleLefts > 0 then
		self.staleLefts -= 1
		return
	end
	if kind == "entered" then
		if not self.entering then
			-- We gave up (or left) before the answer arrived: undo it on the server.
			self:_sendLeave()
			return
		end
		self.entering, self.active = false, true
		self.slot = type(value) == "number" and value or self.slot
		if self.view then
			self.view:setLocalSlot(self.slot)
		end
		self.nextReadyAt = self.clock() + STALE_AFTER
		self:_notify("onChanged", true)
	elseif kind == "snapshot" then
		if type(value) ~= "table" or not (self.active or self.entering) then
			return
		end
		self.bootstrap = value
		self:_accept(value)
	elseif kind == "full" then
		if self.entering then
			self.entering = false
			self:_notify("onFull")
		end
	elseif kind == "emote" then
		-- Someone in the room used the GESTOS panel: value = their userId, extra = position in LobbyWorld.Emotes.
		if (self.active or self.entering) and type(value) == "number" and type(extra) == "number" and self.deps.LobbyWorld.Emotes[extra] then
			self:_notify("onEmote", value, extra)
			if self.view then
				self.view:showEmote(value, extra)
			end
		end
	elseif kind == "recents" then
		-- Saved recent emoji (positions in LobbyWorld.Emotes, most recent first), sent once after entering.
		if (self.active or self.entering) and type(value) == "table" then
			local list, seen = {}, {}
			for _, index in ipairs(value) do
				if isWhole(index) and self.deps.LobbyWorld.Emotes[index] and not seen[index] and #list < 6 then
					seen[index] = true
					table.insert(list, index)
				end
			end
			self:_notify("onRecents", list)
		end
	elseif kind == "belt" then
		if (self.active or self.entering) and type(value) == "number" then
			local level = self.deps.LobbyWorld.clampBeltLevel(value)
			if level ~= self.beltLevel then
				self.beltLevel = level
				self:_notify("onBeltLevel", level)
			end
		end
	elseif kind == "busy" then
		if self.entering then
			self.entering = false
			self:_notify("onBusy")
		end
	elseif kind == "left" then
		if self.active or self.entering then
			self:_finish()
		end
	end
end

function Client:handleState(bytes)
	if not (self.active or self.entering) or not self.bootstrap then
		return
	end
	local s = self.deps.Codec.decodeState(bytes, self.bootstrap)
	if s and (not self.latest or s.matchId ~= self.latest.matchId or s.round ~= self.latest.round or s.tick > self.latest.tick) then
		self:_accept(s)
	end
end

-- GESTOS panel: shows emoji number `index` above our disc, for everybody in the room (the server relays it).
function Client:requestEmote(index)
	if not self.active or not isWhole(index) or not self.deps.LobbyWorld.Emotes[index] then
		return false
	end
	local now = self.clock()
	if now - (self.lastEmoteRequest or -1) < 0.6 then
		return false
	end
	self.lastEmoteRequest = now
	self.deps.remotes.control:FireServer("emote", index)
	return true
end

-- E / Q on the treadmill: +1 faster, -1 slower. The server only accepts it from a runner standing on the belt
-- and answers with the new level to everybody in the room, so this only asks.
function Client:requestBelt(delta)
	if not self.active or not self.onBelt or (delta ~= 1 and delta ~= -1) then
		return false
	end
	local now = self.clock()
	if now - (self.lastBeltRequest or -1) < 0.08 then
		return false
	end
	self.lastBeltRequest = now
	self.deps.remotes.control:FireServer("belt", delta)
	return true
end

function Client:_send(move, kick, now)
	local latest = self.latest
	local mask = self.deps.Codec.mask(move.X, move.Y, kick)
	local tick = latest.tick + math.floor(math.max(0, now - self.lastAuthorityAt) * 60)
	local command = self.netInput:sample(mask, tick, now)
	local bytes = self.netInput:packet(now)
	if bytes then
		self.deps.remotes.input:FireServer(bytes)
	end
	return command
end

-- A press or release between rendered frames: send it immediately and let the prediction know.
function Client:onKickEdge(move, kick)
	if not (self.active and self.latest and self.slot) then
		return
	end
	local command = self:_send(move, kick, self.clock())
	if command then
		self.prediction:recordKickEdge(command.mask)
	end
end

-- Called every rendered frame. move: anything with X and Y. Returns true while the player is inside.
function Client:update(dt, move, kick)
	local now = self.clock()
	if self.entering and now - self.enteredAt > ENTER_TIMEOUT then
		self.enterPending, self.staleLefts = 0, 0 -- give up on every answer still owed
		self:_sendLeave()
		self:_finish()
		self:_notify("onFailed", "timeout")
		return false
	end
	if not self.active then
		return false
	end
	if now >= self.nextReadyAt then
		self.nextReadyAt = now + STALE_AFTER
		if not self.latest or now - self.lastAuthorityAt > STALE_AFTER then
			self.deps.remotes.control:FireServer("ready")
		end
	end
	local latest = self.latest
	if not (latest and self.slot) then
		return true
	end
	self:_send(move, kick, now)

	local poses = self.presentation:sample(now)
	local predictedActor, predictedBall, predictedRemotePoses
	if self.prediction.world then
		local targetTick = latest.tick + math.floor(math.max(0, now - self.lastAuthorityAt) * 60)
		local mask = self.deps.Codec.mask(move.X, move.Y, kick)
		local actor, ball, remotePoses = self.prediction:advance(targetTick, mask)
		if actor and ball then
			predictedActor, predictedBall = self.prediction:visual(actor, ball, dt)
			if now - self.lastAuthorityAt <= 0.2 then
				predictedRemotePoses = remotePoses
			end
		end
	end
	-- Where our own disc is drawn this frame: it decides whether E/Q drive the treadmill (and hide JUGAR).
	local mine = predictedActor or (poses and poses.players[self.slot]) or latest.players[self.slot]
	if mine then
		self.localX, self.localY = mine.x, mine.y
		self.onBelt = self.deps.LobbyWorld.onBelt(mine.x, mine.y)
	end
	if self.view and poses then
		local players = {}
		for slot, disc in ipairs(latest.players) do
			if disc.ownerUserId then
				local pose = (predictedRemotePoses and predictedRemotePoses[slot]) or poses.players[slot] or disc
				local x, y = pose.x, pose.y
				if predictedActor and slot == self.slot then
					x, y = predictedActor.x, predictedActor.y
				end
				players[slot] = { x = x, y = y, ownerUserId = disc.ownerUserId, kickHeld = disc.kickHeld }
			end
		end
		self.view:render({ players = players, ball = predictedBall or poses.ball, lastGoal = latest.lastGoal }, now)
	end
	return true
end

return Client
