-- Whole-world prediction: remote players hold their last known input.
-- Predicted contacts/ball motion are visual forecasts; scores are never committed here.
--
-- Two timing modes share one simulation:
--  * Clocked (the match): LabClient calls setTiming(offset, lead). Every predicted tick t maps to a
--    client time (t - offset) / 60 - lead, and the local player's input at that tick is the one that was
--    held at that time. Inputs the server has not applied yet are therefore replayed after each
--    reconciliation instead of being lost, and the prediction runs `lead` seconds (the measured round
--    trip) ahead so the local disc answers the keyboard at once.
--  * Tick-indexed (the waiting room): no timing is set, the caller passes whole target ticks and the
--    local input is recorded per tick, exactly as before.
local Core = require(script.Parent:WaitForChild("PhysicsCore2D"))
local Profile = require(script.Parent:WaitForChild("StadiumReference2D"))
local Geometry = require(script.Parent:WaitForChild("ClassicReference230"))
local PlayStyles = require(script.Parent:WaitForChild("PlayStyles"))
local Prediction = {}
Prediction.__index = Prediction

local RATE = 60
local TICK_SECONDS = 1 / RATE
-- Never extrapolate indefinitely after a stalled/lost stream.
local LEGACY_MAX_AHEAD_TICKS = 18
local MAX_AHEAD_TICKS = 30
local HISTORY_SECONDS = 2
-- Residual visual error left by a reconciliation fades with this time constant.
local OFFSET_TAU = 0.08
-- Errors at or above this many logical units snap instead of gliding.
local SNAP_DISTANCE = 10
-- The ball is drawn from the prediction while the local player may be touching it, and from the
-- shared interpolated timeline otherwise. Margin and hold are in logical units / seconds.
local INVOLVE_MARGIN = 10
local INVOLVE_HOLD = 0.3
local BLEND_UP_SECONDS = 0.06
local BLEND_DOWN_SECONDS = 0.3
local PLAYER_KEYS = { "x", "y", "vx", "vy", "kickHeld", "kickArmed", "kickCooldown", "collisionMask" }

-- options.build() -> world replaces the match world (the waiting room predicts its own world) and
-- options.playerBase is how many discs sit between the ball and the first player (0 in the lobby). Player `slot` is
-- world.discs[1 + playerBase + slot]; without options this is the 4v4 match.
-- options.beforeStep(world) (optional) runs right before every predicted tick: the waiting room uses it for the
-- treadmill, so the prediction pushes the disc exactly like the server does.
-- options.styleOf() (optional) returns the play style id this client is wearing. It is read when the player takes the
-- slot or a new match starts, which is when the server applies it, and not when the shop changes it later: the server
-- keeps the old style until then. Other players' styles are secret, so they are predicted as Equilibrado.
function Prediction.new(options)
	local self = setmetatable({
		world = nil,
		history = {},
		forecasts = {},
		correction = 0,
		ballCorrection = 0,
		reconciliations = 0,
		transitions = {},
		offsetX = 0,
		offsetY = 0,
		ballOffsetX = 0,
		ballOffsetY = 0,
		tickOffset = nil,
		lead = 0,
		ballBlend = 0,
		involvedUntil = -math.huge,
		prevAX = 0,
		prevAY = 0,
		prevBX = 0,
		prevBY = 0,
		actorPose = { x = 0, y = 0 },
		ballPose = { x = 0, y = 0 },
		visualActor = { x = 0, y = 0 },
		visualBall = { x = 0, y = 0 },
		inputBuffer = {},
		inputRecords = {},
		discOffsets = {}, -- fading reconciliation residual of each remote disc, [slot] = { x, y }; the local slot uses offsetX/Y
		prevRX = {},
		prevRY = {},
		remotePoses = {}, -- drawn pose of every remote slot from the predicted timeline, valid until the next advance()
	}, Prediction)
	self.build = options and options.build or nil
	self.playerBase = options and options.playerBase or #Geometry.posts
	self.beforeStep = options and options.beforeStep or nil
	self.styleOf = options and options.styleOf or nil
	return self
end
function Prediction:_world()
	if self.build then
		return (self.build())
	end
	local p = Profile.PhysicsBaseline.active
	-- Same breakaway assist as the server world (LabServer.makeCoreState), otherwise predictions drift.
	local w = Core.newWorld({
		useBounds = false,
		solverMode = "classicDiscrete",
		continuousCollisionSubsteps = true,
		maxSubsteps = Profile.PhysicsBaseline.labSolver.maxSubsteps,
		breakawayAssist = Profile.BreakawayAssist,
	})
	Core.addDisc(w, {
		id = "ball",
		kind = "ball",
		radius = p.ball.radius,
		invMass = p.ball.invMass,
		damping = p.ball.damping,
		bCoef = p.ball.bounce,
		kickable = true,
		collisionGroup = 1,
	})
	Core.setReferenceGeometry(w, Geometry)
	for _, post in ipairs(Geometry.posts) do
		local s = table.clone(post)
		s.kind = "post"
		s.invMass = 0
		s.damping = 1
		Core.addDisc(w, s)
	end
	for slot = 1, Profile.PlayerCount do
		Core.addDisc(w, {
			id = slot,
			kind = "player",
			team = slot <= Profile.PlayersPerTeam and "red" or "blue",
			radius = p.player.radius,
			invMass = p.player.invMass,
			damping = p.player.damping,
			bCoef = p.player.bounce,
			acceleration = p.player.acceleration,
			kickAcceleration = p.player.kickAcceleration,
			kickDamping = p.player.kickDamping,
			kickStrength = p.player.kickStrength,
			kickback = p.player.kickback,
			kickRangeExtra = p.kickRangeExtra,
			collisionGroup = slot <= Profile.PlayersPerTeam and Profile.CollisionGroups.red or Profile.CollisionGroups.blue,
			collisionMask = Profile.CollisionMasks.player,
		})
	end
	return w
end

-- Clock used by the clocked mode: `offset` is SnapshotBuffer's smoothed server-tick anchor and
-- `lead` the seconds the local player is predicted ahead of the server timeline.
function Prediction:setTiming(offset, lead)
	self.tickOffset = offset
	self.lead = lead or 0
end

-- Local input history by client time. A transition is kept at least one tick after the previous one,
-- so a press and a release that land inside the same frame are still applied for one tick each.
function Prediction:noteInput(mask, now)
	local list = self.transitions
	local n = #list
	local last = list[n]
	if last == nil then
		list[1] = { t = now, mask = mask }
		n = 1
	elseif last.mask ~= mask then
		n += 1
		list[n] = { t = math.max(now, last.t + TICK_SECONDS), mask = mask }
	end
	-- Entries superseded before the cutoff can never be asked for again.
	local cutoff = now - HISTORY_SECONDS
	local drop = 0
	while drop + 1 < n and list[drop + 2].t < cutoff do
		drop += 1
	end
	if drop > 0 then
		table.move(list, drop + 1, n, 1)
		for i = n - drop + 1, n do
			list[i] = nil
		end
	end
end

local function maskAt(list, t, base)
	local mask = base
	for i = 1, #list do
		local entry = list[i]
		if entry.t <= t then
			mask = entry.mask
		else
			break
		end
	end
	return mask
end

function Prediction:restore(s, slot)
	if
		not self.world
		or self.epochMatch ~= s.matchId
		or self.epochRound ~= s.round
		or self.epochSlot ~= slot
	then
		-- The server applies the style when the slot is taken or a match starts, never in the middle of a round.
		if not self.world or self.epochMatch ~= s.matchId or self.epochSlot ~= slot then
			self.worldStyle = self.styleOf and self.styleOf() or nil
		end
		self.world = self:_world()
		if self.worldStyle ~= nil then
			PlayStyles.apply(self.world.discs[1 + self.playerBase + slot], self.worldStyle)
		end
		self.history = {}
		self.forecasts = {}
		self.transitions = {}
		self.epochMatch, self.epochRound, self.epochSlot = s.matchId, s.round, slot
		self.correction = 0
		self.lastMeasuredTick = nil
		self.lastKickEdgeTick = nil
		self.offsetX, self.offsetY = 0, 0
		self.ballOffsetX, self.ballOffsetY = 0, 0
		self.discOffsets = {}
		self.remotePoses = {}
	end
	local previous = self.forecasts[s.tick]
	self.correctionSample = previous ~= nil and self.lastMeasuredTick ~= s.tick
	if self.correctionSample then
		self.lastMeasuredTick = s.tick
	end
	self.ballCorrection = previous and math.sqrt((previous.ballX - s.ball.x) ^ 2 + (previous.ballY - s.ball.y) ^ 2) or 0
	local dx = previous and previous.x - s.players[slot].x or 0
	local dy = previous and previous.y - s.players[slot].y or 0
	self.correction = math.sqrt(dx * dx + dy * dy)
	-- The residual still fading from the previous reconciliation must be carried over: dropping it
	-- would make the drawn position jump by exactly that amount at every snapshot.
	local carryX, carryY = self.offsetX or 0, self.offsetY or 0
	local ballCarryX, ballCarryY = self.ballOffsetX or 0, self.ballOffsetY or 0
	self.offsetX, self.offsetY = 0, 0
	self.ballOffsetX, self.ballOffsetY = 0, 0
	if self.correction < SNAP_DISTANCE and s.matchPhase == "playing" then
		local ox, oy = dx + carryX, dy + carryY
		if ox * ox + oy * oy < SNAP_DISTANCE * SNAP_DISTANCE then
			self.offsetX, self.offsetY = ox, oy
		end
	end
	if previous and s.matchPhase == "playing" then
		local bx, by = previous.ballX - s.ball.x, previous.ballY - s.ball.y
		if bx * bx + by * by < SNAP_DISTANCE * SNAP_DISTANCE then
			local ox, oy = bx + ballCarryX, by + ballCarryY
			if ox * ox + oy * oy < SNAP_DISTANCE * SNAP_DISTANCE then
				self.ballOffsetX, self.ballOffsetY = ox, oy
			end
		end
	end
	-- The same carry and fade for every other disc: the drawn pose of a remote player glides to the
	-- server's answer instead of jumping at every snapshot. The local slot is handled above.
	for i, d in ipairs(s.players) do
		if i ~= slot then
			local carry = self.discOffsets[i]
			if s.matchPhase ~= "playing" then
				self.discOffsets[i] = nil
			elseif previous and previous.px and previous.px[i] then
				local dx, dy = previous.px[i] - d.x, previous.py[i] - d.y
				if dx * dx + dy * dy < SNAP_DISTANCE * SNAP_DISTANCE then
					local ox, oy = dx + (carry and carry.x or 0), dy + (carry and carry.y or 0)
					if ox * ox + oy * oy < SNAP_DISTANCE * SNAP_DISTANCE then
						if not carry then
							carry = { x = 0, y = 0 }
							self.discOffsets[i] = carry
						end
						carry.x, carry.y = ox, oy
					else
						self.discOffsets[i] = nil
					end
				else
					self.discOffsets[i] = nil
				end
			end
		end
	end
	self.reconciliations += 1
	self.slot = slot
	self.phase = s.matchPhase
	self.kickoffTeam = s.kickoffTeam
	self.world.tick = s.tick
	self.confirmedTick = s.tick
	self.world.lastTouch = s.lastTouch and table.clone(s.lastTouch) or nil
	local ball = self.world.discs[1]
	ball.x, ball.y, ball.vx, ball.vy = s.ball.x, s.ball.y, s.ball.vx, s.ball.vy
	local lastMasks = self.lastMasks
	local release = self.release
	if not lastMasks then
		lastMasks, release = {}, {}
		self.lastMasks, self.release = lastMasks, release
	end
	for i, d in ipairs(s.players) do
		local p = self.world.discs[1 + self.playerBase + i]
		for k = 1, #PLAYER_KEYS do
			local key = PLAYER_KEYS[k]
			p[key] = d[key]
		end
		-- Ownership is sent in the reliable bootstrap and retained by the state codec.
		p.enabled = d.ownerUserId ~= nil
		lastMasks[i] = d.inputMask or 0
		release[i] = d.needsKickRelease == true
		self.prevRX[i], self.prevRY[i] = d.x, d.y
	end
	local actor = self.world.discs[1 + self.playerBase + slot]
	self.prevAX, self.prevAY, self.prevBX, self.prevBY = actor.x, actor.y, ball.x, ball.y
	for tick in pairs(self.history) do
		if tick < s.tick - 2 then
			self.history[tick] = nil
		end
	end
	local spare = self.spareForecasts
	if not spare then
		spare = {}
		self.spareForecasts = spare
	end
	for tick, old in pairs(self.forecasts) do
		if tick < s.tick - 2 then
			self.forecasts[tick] = nil
			spare[#spare + 1] = old -- reused by the next predicted tick instead of becoming garbage
		end
	end
end
function Prediction:recordKickEdge(mask)
	if not self.world or (self.phase ~= "playing" and self.phase ~= "goalPause") then
		return
	end
	-- Tick-indexed mode: a press and release can both arrive between rendered frames.
	local tick = math.max(self.world.tick + 1, (self.lastKickEdgeTick or 0) + 1)
	if tick <= self.confirmedTick + LEGACY_MAX_AHEAD_TICKS then
		self.history[tick] = mask
		self.lastKickEdgeTick = tick
	end
	-- Clocked mode: the same edge, stamped with the time it happened.
	self:noteInput(mask, os.clock())
end

-- Steps the predicted world up to targetTick (fractional in the clocked mode) and returns the local
-- player and ball poses at exactly that time, interpolated between the last two simulated ticks.
function Prediction:advance(targetTick, mask)
	if not self.world or (self.phase ~= "playing" and self.phase ~= "goalPause") then
		return nil
	end
	local now = os.clock()
	local clocked = self.tickOffset ~= nil
	if clocked then
		self:noteInput(mask, now)
	end
	local world = self.world
	local ballBody = world.discs[1]
	local actor = world.discs[1 + self.playerBase + self.slot]
	targetTick = math.min(targetTick, self.confirmedTick + (clocked and MAX_AHEAD_TICKS or LEGACY_MAX_AHEAD_TICKS))
	local goal = math.ceil(targetTick)
	local offset, lead = self.tickOffset, self.lead
	local transitions = self.transitions
	local baseMask = self.lastMasks[self.slot] or 0
	-- The prediction target is bounded by confirmedTick + MAX_AHEAD_TICKS above.
	-- Advance to that target as the Sound Phase 7 reference does, without a per-frame freeze.
	while world.tick < goal do
		local tick = world.tick + 1
		self.prevAX, self.prevAY, self.prevBX, self.prevBY = actor.x, actor.y, ballBody.x, ballBody.y
		for i = 1, Profile.PlayerCount do
			local d = world.discs[1 + self.playerBase + i]
			self.prevRX[i], self.prevRY[i] = d.x, d.y
		end
		local localMask
		if clocked then
			localMask = maskAt(transitions, (tick - offset) / RATE - lead, baseMask)
		else
			localMask = self.history[tick]
			if localMask == nil then
				localMask = mask
				self.history[tick] = mask
			end
		end
		-- Input records are owned by this predictor and Core.stepWorld only reads them
		-- synchronously. Reuse them instead of allocating one table per player per predicted tick.
		local inputs = self.inputBuffer
		local records = self.inputRecords
		for i = 1, Profile.PlayerCount do
			local mask = i == self.slot and localMask or self.lastMasks[i]
			local value = records[i]
			if not value then
				value = {}
				records[i] = value
			end
			value.x = bit32.band(mask, 2) ~= 0 and 1 or bit32.band(mask, 1) ~= 0 and -1 or 0
			value.y = bit32.band(mask, 8) ~= 0 and 1 or bit32.band(mask, 4) ~= 0 and -1 or 0
			value.kick = bit32.band(mask, 16) ~= 0
			if not value.kick then
				self.release[i] = false
			end
			if self.phase == "goalPause" or self.release[i] or self.kickoffTeam and (i <= Profile.PlayersPerTeam and "red" or "blue") ~= self.kickoffTeam then
				value.kick = false
			end
			inputs[i] = value
		end
		if self.beforeStep then
			self.beforeStep(world)
		end
		local _, events = Core.stepWorld(world, inputs)
		for _, e in ipairs(events) do
			local id = e.kind == "kick" and e.playerId or e.discA == "ball" and e.discB or e.discB == "ball" and e.discA
			if type(id) == "number" and self.kickoffTeam and (id <= Profile.PlayersPerTeam and "red" or "blue") == self.kickoffTeam then
				if ballBody.vx ~= 0 or ballBody.vy ~= 0 then
					self.kickoffTeam = nil
					for i = 1, Profile.PlayerCount do
						world.discs[1 + self.playerBase + i].collisionMask = Profile.CollisionMasks.player
					end
				end
			end
		end
		local spare = self.spareForecasts
		local forecast = spare and table.remove(spare)
		if not forecast then
			forecast = { px = {}, py = {} }
		end
		forecast.x, forecast.y, forecast.ballX, forecast.ballY = actor.x, actor.y, ballBody.x, ballBody.y
		local px, py = forecast.px, forecast.py
		for i = 1, Profile.PlayerCount do
			local d = world.discs[1 + self.playerBase + i]
			px[i], py[i] = d.x, d.y
		end
		local replaced = self.forecasts[world.tick]
		if replaced and replaced ~= forecast and spare then
			spare[#spare + 1] = replaced
		end
		self.forecasts[world.tick] = forecast
	end
	-- Draw between the last two simulated ticks: stepping to whole ticks would make the local disc
	-- and ball advance 0, 1 or 2 ticks per rendered frame and read as stutter.
	local alpha = math.clamp(targetTick - (world.tick - 1), 0, 1)
	local pose, ballPose = self.actorPose, self.ballPose
	pose.x = self.prevAX + (actor.x - self.prevAX) * alpha
	pose.y = self.prevAY + (actor.y - self.prevAY) * alpha
	ballPose.x = self.prevBX + (ballBody.x - self.prevBX) * alpha
	ballPose.y = self.prevBY + (ballBody.y - self.prevBY) * alpha
	-- The same interpolation for every other disc, each carrying its own fading reconciliation
	-- residual, so the whole room can be drawn from one timeline.
	local remotePoses = self.remotePoses
	for i = 1, Profile.PlayerCount do
		if i ~= self.slot then
			local d = world.discs[1 + self.playerBase + i]
			local prevX, prevY = self.prevRX[i] or d.x, self.prevRY[i] or d.y
			local remote = remotePoses[i]
			if not remote then
				remote = { x = 0, y = 0 }
				remotePoses[i] = remote
			end
			remote.x = prevX + (d.x - prevX) * alpha
			remote.y = prevY + (d.y - prevY) * alpha
		end
	end
	local dx, dy = actor.x - ballBody.x, actor.y - ballBody.y
	local reach = (actor.radius or 15) + (ballBody.radius or 10) + INVOLVE_MARGIN
	if dx * dx + dy * dy <= reach * reach or bit32.band(mask, 16) ~= 0 then
		self.involvedUntil = now + INVOLVE_HOLD
	end
	return pose, ballPose
end
-- Returns the drawn local pose, the drawn predicted ball, and how much of the ball should come from
-- the prediction (0 = use the interpolated server ball, 1 = use the predicted one).
function Prediction:visual(actor, ball, dt)
	dt = math.max(0, dt)
	local factor = math.exp(-dt / OFFSET_TAU)
	self.offsetX = (self.offsetX or 0) * factor
	self.offsetY = (self.offsetY or 0) * factor
	self.ballOffsetX = (self.ballOffsetX or 0) * factor
	self.ballOffsetY = (self.ballOffsetY or 0) * factor
	for slot, offset in pairs(self.discOffsets) do
		offset.x = offset.x * factor
		offset.y = offset.y * factor
		local remote = self.remotePoses[slot]
		if remote then
			remote.x += offset.x
			remote.y += offset.y
		end
		if math.abs(offset.x) + math.abs(offset.y) < 1e-4 then
			self.discOffsets[slot] = nil
		end
	end
	local drawnActor, drawnBall = self.visualActor, self.visualBall
	drawnActor.x, drawnActor.y = actor.x + self.offsetX, actor.y + self.offsetY
	drawnBall.x, drawnBall.y = ball.x + self.ballOffsetX, ball.y + self.ballOffsetY
	local target = os.clock() < self.involvedUntil and 1 or 0
	local current = self.ballBlend
	if current < target then
		current = math.min(target, current + dt / BLEND_UP_SECONDS)
	elseif current > target then
		current = math.max(target, current - dt / BLEND_DOWN_SECONDS)
	end
	self.ballBlend = current
	return drawnActor, drawnBall, current, self.remotePoses
end
return Prediction
