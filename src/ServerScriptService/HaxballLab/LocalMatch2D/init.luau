-- Local match orchestration. No Roblox services, scheduler, rendering or transport.
local Core = require(script.Parent:WaitForChild("PhysicsCore2D"))
local Rules = require(script.Parent:WaitForChild("MatchRules2D"))
local KickoffTimer = require(script.Parent:WaitForChild("KickoffPossessionTimer"))
local FreeKick = require(script.Parent:WaitForChild("FreeKick2D"))
local Match = {}
Match.__index = Match

-- Eight waiting spots across the room's open half; the practice court sits to the right.
local LOBBY_SPAWNS = {
	{ x = -330, y = -62 }, { x = -250, y = -62 }, { x = -170, y = -62 }, { x = -90, y = -62 },
	{ x = -330, y = 62 }, { x = -250, y = 62 }, { x = -170, y = 62 }, { x = -90, y = 62 },
}

local function duration(value, fallback)
	value = value == nil and fallback or value
	assert(
		type(value) == "number" and value == value and value >= 0 and value < 1e9 and value % 1 == 0,
		"duration/limit must be a nonnegative integer"
	)
	return value
end
local function stop(state)
	state.ball.vx, state.ball.vy = 0, 0
	state.ball.kickHeld, state.ball.kickArmed, state.ball.kickCooldown = false, false, 0
	for _, p in ipairs(state.players) do
		p.vx, p.vy = 0, 0
		p.kickHeld, p.kickArmed, p.kickCooldown = false, false, 0
	end
end
-- After a goal the ball carries on into the net, slowing down, while the players keep moving (the kickoff reset
-- puts everything back). Nobody can touch or kick it any more: see _masks.
local GOAL_BALL_DAMPING = 0.96
local function copyTouch(touch)
	return touch and table.clone(touch) or nil
end
function Match.attach(state, options)
	options = options or {}
	assert(
		state.coreWorld and state.players and state.spawnPoints and state.playerCollisionMasks,
		"complete local state required"
	)
	local self = setmetatable(
		{ state = state, match = Rules.newMatch(), needsKickRelease = {}, round = 0, elapsedTicks = 0 },
		Match
	)
	self.goalPauseTicks = duration(options.goalPauseTicks, Rules.GoalPauseTicks)
	self.kickoffTicks = duration(options.kickoffTicks, Rules.KickoffTicks)
	self.kickoffWaitTicks = duration(options.kickoffWaitTicks, Rules.KickoffPossessionTimeoutTicks)
	self.scoreLimit = duration(options.scoreLimit, 0)
	-- Optional time limit, golden goal, mercy rule and auto-restart (MatchTiming.config). Off by default.
	self.endRules = options.endRules
	self.playerBounces = {}
	for slot, player in ipairs(state.players) do
		self.playerBounces[slot] = player.bCoef
	end
	self.intermissionActive = false
	self.overtime = false
	self.finishedTicks = 0
	assert(self.goalPauseTicks > 0 and self.kickoffTicks > 0 and self.kickoffWaitTicks > 0,
		"pause, kickoff and kickoff possession durations must be at least one tick")
	self.startingTeam = options.startingTeam or "red"
	assert(self.startingTeam == "red" or self.startingTeam == "blue", "starting team must be red or blue")
	if options.startWithKickoff ~= false then
		self:restart(self.startingTeam)
	else
		self.round = 1
	end
	return self
end
function Match:_setIntermission(active)
	if self.intermissionActive == active then
		return
	end
	self.intermissionActive = active
	self.state.ball.enabled = not active
	for slot, player in ipairs(self.state.players) do
		player.bCoef = active and math.min(self.playerBounces[slot] or 0, 0.38)
			or self.playerBounces[slot]
	end
end
function Match:_masks()
	for slot, p in ipairs(self.state.players) do
		local mask = Rules.kickoffCollisionMask(
			self.match,
			p.team,
			self.state.playerCollisionMasks[slot],
			self.state.ball.collisionGroup
		)
		if self.match.phase == "goalPause" then
			mask = bit32.band(mask, bit32.bnot(self.state.ball.collisionGroup))
		end
		p.collisionMask = mask
	end
end
-- A side with nobody on the pitch cannot take the kickoff, which would leave the others waiting
-- for the timeout behind the kickoff barrier: hand it to the side that is there.
function Match:_handOverEmptyKickoff()
	local team = self.match.kickoffTeam
	if not team then
		return
	end
	local own, opponent = false, false
	for _, p in ipairs(self.state.players) do
		if p.enabled ~= false then
			if p.team == team then
				own = true
			else
				opponent = true
			end
		end
	end
	if opponent and not own then
		KickoffTimer.Start(self.match, team == "red" and "blue" or "red")
	end
end
function Match:_resetRound(team)
	local s, m = self.state, self.match
	Rules.resetKickoff(s.ball, s.players, s.spawnPoints)
	self.freeKick = nil
	stop(s)
	self.round += 1
	m.lastTouch = nil
	s.coreWorld.lastTouch = nil
	table.clear(s.coreWorld.lastBreakawayAssistApplied)
	s.coreWorld.lastBreakawayAssist = nil
	m.phase, m.remainingTicks = "kickoff", self.kickoffTicks
	KickoffTimer.Start(m, team)
	-- A kick held across a reset must be released; movement remains an input state.
	for slot in ipairs(s.players) do
		self.needsKickRelease[slot] = true
	end
	s.coreWorld.events = {}
	s.coreWorld.motionSegments = {}
	self:_masks()
end
-- Ends the match now. winner == nil is a draw.
function Match:_finish(winner, reason, event)
	local s, m = self.state, self.match
	m.phase, m.remainingTicks, m.kickoffTeam = "finished", self.endRules and self.endRules.restartTicks or 0, nil
	m.winner = winner
	self.freeKick = nil
	m.endReason = reason
	m.lastTouch = nil
	s.coreWorld.lastTouch = nil
	table.clear(s.coreWorld.lastBreakawayAssistApplied)
	s.coreWorld.lastBreakawayAssist = nil
	self.finishedTicks = 0
	stop(self.state)
	self:_setIntermission(true)
	for slot, player in ipairs(self.state.players) do
		local spawn = LOBBY_SPAWNS[slot]
		if spawn then
			player.x, player.y = spawn.x, spawn.y
		end
	end
	event("matchFinished", { winner = winner, reason = reason, draw = winner == nil })
end
function Match:_verdict()
	if not self.endRules then
		return { finished = false, overtime = false }
	end
	return Rules.evaluateEnd(self.state.score, self.elapsedTicks, self.endRules)
end
-- Golden goal starts the moment regular time ends level.
function Match:_noteOvertime(verdict, event)
	if verdict.overtime and not self.overtime then
		self.overtime = true
		event("overtimeStarted", { elapsedTicks = self.elapsedTicks })
	end
end
function Match:restart(team)
	team = team or self.startingTeam
	assert(team == "red" or team == "blue", "invalid starting team")
	self:_setIntermission(false)
	self.overtime = false
	self.finishedTicks = 0
	self.match.endReason = nil
	self.state.score.red, self.state.score.blue = 0, 0
	self.elapsedTicks = 0
	self.match.lastGoal = nil
	self.match.winner = nil
	self:_resetRound(team)
end
-- Tiro libre para el jugador de ese slot, en el punto donde está. Solo con el balón en juego.
function Match:startFreeKick(slot, random)
	local m = self.match
	if m.phase ~= "playing" or m.kickoffTeam or self.freeKick then
		return false
	end
	local fk = FreeKick.start(self.state, slot, random)
	if not fk then
		return false
	end
	self.freeKick = fk
	m.lastTouch = nil
	self.state.coreWorld.lastTouch = nil
	-- Una patada ya pulsada no cobra el tiro: hay que soltarla primero.
	for index in ipairs(self.state.players) do
		self.needsKickRelease[index] = true
	end
	return true
end
function Match:step(rawInputs)
	rawInputs = rawInputs or {}
	local s, m = self.state, self.match
	self:_handOverEmptyKickoff()
	local phase = m.phase
	local locked = phase ~= "playing"
	local inputs = {}
	for slot, p in ipairs(s.players) do
		local raw = rawInputs[slot] or {}
		local kick = raw.kick == true
		if locked and kick then
			self.needsKickRelease[slot] = true
		end
		-- A new slot may press X first. A timed-out slot must release a held kick.
		if raw.stale and not raw.awaitingFirstInput then
			self.needsKickRelease[slot] = true
		end
		if not kick and not raw.stale then
			self.needsKickRelease[slot] = false
		end
		local input = { x = raw.x or 0, y = raw.y or 0, kick = kick and not self.needsKickRelease[slot] }
		if phase == "finished" or phase == "goalPause" then
			-- The ball is out of play (intermission or goal celebration), but the players can still move.
			input.kick = false
		elseif locked then
			input = { x = 0, y = 0, kick = false }
		else
			input = Rules.filterKickoffInput(m, p.team, input)
		end
		inputs[p.id] = input
	end
	self:_masks()
	local result =
		{ physicsEvents = {}, ruleEvents = {}, inputs = inputs, locked = locked, substeps = 0, roundChanged = false }
	local function event(kind, data)
		data = data or {}
		data.kind = kind
		data.tick = s.coreWorld.tick
		table.insert(result.ruleEvents, data)
	end
	if locked then
		if phase == "finished" and self.endRules and self.endRules.restartTicks > 0 then
			-- Players return to the lobby while the next match's intermission runs.
			self:_setIntermission(true)
			local _, lobbyEvents, lobbySubsteps = Core.stepWorld(s.coreWorld, inputs)
			result.physicsEvents, result.substeps = lobbyEvents, lobbySubsteps
		elseif phase == "goalPause" then
			s.ball.vx *= GOAL_BALL_DAMPING
			s.ball.vy *= GOAL_BALL_DAMPING
			-- Contacts during the celebration are not match play: they are not reported.
			local _, _, pauseSubsteps = Core.stepWorld(s.coreWorld, inputs)
			result.substeps = pauseSubsteps
		else
			-- Kickoff pauses and the final whistle freeze positions.
			stop(s)
			s.coreWorld.tick += 1
			s.coreWorld.events = {}
			s.coreWorld.motionSegments = {}
			s.coreWorld.lastSubsteps = 0
		end
		if phase == "goalPause" and Rules.advancePause(m) then
			local verdict = self:_verdict()
			if self.scoreLimit > 0 and (s.score.red >= self.scoreLimit or s.score.blue >= self.scoreLimit) then
				self:_finish(s.score.red > s.score.blue and "red" or "blue", "scoreLimit", event)
			elseif verdict.finished then
				self:_finish(verdict.winner, verdict.reason, event)
			else
				self:_noteOvertime(verdict, event)
				local team = m.lastGoal.team == "red" and "blue" or "red"
				self:_resetRound(team)
				result.roundChanged = true
				event("kickoffReset", { teamToKick = team, lockTicks = m.remainingTicks, round = self.round })
			end
		elseif phase == "finished" and self.endRules and self.endRules.restartTicks > 0 then
			self.finishedTicks += 1
			m.remainingTicks = math.max(0, self.endRules.restartTicks - self.finishedTicks)
			if self.finishedTicks >= self.endRules.restartTicks then
				self.startingTeam = self.startingTeam == "red" and "blue" or "red"
				self:restart(self.startingTeam)
				result.roundChanged = true
				result.matchStarted = true
				event("matchStarted", { teamToKick = self.startingTeam, round = self.round })
				event("kickoffReset", { teamToKick = self.startingTeam, lockTicks = m.remainingTicks, round = self.round })
			end
		elseif phase == "kickoff" and Rules.advanceKickoff(m) then
			Rules.resume(m)
			event("kickoffComplete", { teamToKick = m.kickoffTeam })
		end
	else
		local fk = self.freeKick
		if fk then
			local taker = s.players[fk.takerSlot]
			if not taker or taker.enabled == false or taker.ownerUserId ~= fk.takerUserId then
				fk, self.freeKick = nil, nil
			end
		end
		-- El reloj no corre ni en el saque ni mientras se cobra un tiro libre.
		if not m.kickoffTeam and not fk then
			self.elapsedTicks += 1
		end
		-- El cobrador dispara quieto: sin penalización por estilo y con más fuerza cuanto más lejos.
		local taker, strength, rest, run
		if fk then
			taker = s.players[fk.takerSlot]
			strength, rest, run = taker.kickStrength, taker.kickScaleRest, taker.kickScaleRun
			local full = math.max(rest, run)
			taker.kickStrength, taker.kickScaleRest, taker.kickScaleRun = strength * fk.boost, full, full
		end
		local _, events, substeps = Core.stepWorld(s.coreWorld, inputs)
		if fk then
			taker.kickStrength, taker.kickScaleRest, taker.kickScaleRun = strength, rest, run
			local taken = false
			for _, e in ipairs(events) do
				if e.kind == "kick" and e.targetId == s.ball.id and e.playerId == taker.id then
					taken = true
					break
				end
			end
			fk.remainingTicks -= 1
			if taken then
				self.freeKick = nil
				event("freeKickTaken", { playerId = taker.id, team = taker.team })
			else
				FreeKick.hold(s, fk)
				s.coreWorld.motionSegments = {}
				if fk.remainingTicks <= 0 then
					self.freeKick = nil
					event("freeKickExpired", { playerId = taker.id, team = taker.team })
				end
			end
		end
		result.physicsEvents, result.substeps = events, substeps
		for _, e in ipairs(events) do
			local slot, kind
			if e.kind == "kick" and e.targetId == s.ball.id then
				slot, kind = e.playerId, "kick"
			elseif e.kind == "discContact" then
				if e.discA == s.ball.id then
					slot = e.discB
				elseif e.discB == s.ball.id then
					slot = e.discA
				end
				kind = "contact"
			end
			local p = type(slot) == "number" and s.players[slot] or nil
			if p then
				Rules.recordTouch(m, p.id, p.team, s.coreWorld.tick, kind)
				if (s.ball.vx ~= 0 or s.ball.vy ~= 0) and Rules.completeKickoff(m, p.team) then
					KickoffTimer.Clear(m)
					event("kickoffTaken", { playerId = p.id, team = p.team })
				end
			end
		end
		local expiredKickoffTeam = KickoffTimer.Advance(m, self.kickoffWaitTicks)
		if expiredKickoffTeam then
			event("kickoffTimeout", {
				teamThatHadKickoff = expiredKickoffTeam,
				waitedTicks = self.kickoffWaitTicks,
				opponentCanTake = true,
			})
		end
		local goal = Rules.findGoalCrossing(s.coreWorld.motionSegments, s.ball.id)
		if goal then
			goal.tick = s.coreWorld.tick
			local lastTouch = copyTouch(m.lastTouch)
			-- The rules stop everything; the celebration keeps the momentum.
			local ballVX, ballVY, momentum = s.ball.vx, s.ball.vy, {}
			for index, p in ipairs(s.players) do
				momentum[index] = { p.vx, p.vy }
			end
			Rules.beginGoalPause(m, s.score, goal, s.ball, s.players, self.goalPauseTicks)
			s.ball.vx, s.ball.vy = ballVX, ballVY
			for index, p in ipairs(s.players) do
				p.vx, p.vy = momentum[index][1], momentum[index][2]
			end
			m.lastGoal.lastTouch = lastTouch
			KickoffTimer.Clear(m)
			for slot in ipairs(s.players) do
				self.needsKickRelease[slot] = true
			end
			event("goalScored", { team = goal.team, side = goal.side, x = goal.x, y = goal.y, lastTouch = lastTouch })
		elseif self.endRules then
			-- No goal this tick: regular time may have run out.
			local verdict = self:_verdict()
			if verdict.finished then
				self:_finish(verdict.winner, verdict.reason, event)
			else
				self:_noteOvertime(verdict, event)
			end
		end
	end
	s.tick = s.coreWorld.tick
	self:_masks()
	result.freeKick = self.freeKick ~= nil
	result.phase = m.phase
	result.round = self.round
	return result
end
return Match
