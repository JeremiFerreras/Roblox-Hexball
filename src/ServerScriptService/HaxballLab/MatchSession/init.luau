-- One isolated 4v4 match. Everything that used to be a global of LabServer (physics world, rules,
-- clock, roster, bots, performance, network queues, audio, snapshots) lives in the closure built
-- by MatchSession.new, so two sessions created in the same server can never see each other's data.
-- Traffic only goes to this session's own members; nothing here uses FireAllClients in production.
--
-- config:
--   id            string, unique per session ("main" for the default match)
--   isPrimary     true for the session driven by the developer debug tools
--   deps          { StadiumProfile2D, Physics2D, ClassicStadium2D, MatchRules2D, LocalMatch2D,
--                   MatchAudioEvents, MatchPerformance, MatchBotAI, RosterAllocator, NetServer,
--                   NetCodec, BallSoundGate, LabRegression, AdminCommandConfig }
--   remotes       { snapshot, stateStream, stadiumEvent, stadiumCue, control }
--   debugEnabled  developer diagnostics (broadcast for the primary session only)
--   serverSessionId  string used to build idempotent wallet transaction ids
--   hooks         { awardWallet(userId, amount, transactionId), applyRatings(inputs), onRosterChanged(session, counts),
--                   onThemeChanged(session, theme|nil), onMemberJoined(player, session),
--                   onMemberLeft(player, session), onMatchFinished(session, result) }
local MatchSession = {}

function MatchSession.new(config)
	assert(type(config) == "table" and type(config.id) == "string", "MatchSession needs an id")
	local deps = config.deps
	local hooks = config.hooks or {}
	local sessionId = config.id
	local isPrimary = config.isPrimary == true
	local debugEnabled = config.debugEnabled == true
	local serverSessionId = config.serverSessionId or "server"

	local StadiumProfile2D = deps.StadiumProfile2D
	local Physics2D = deps.Physics2D
	local PhysicsCore2D = Physics2D.MatchCore
	local ClassicStadium2D = deps.ClassicStadium2D
	local MatchRules2D = deps.MatchRules2D
	local LocalMatch2D = deps.LocalMatch2D
	local MatchAudioEvents = deps.MatchAudioEvents
	local MatchPerformance = deps.MatchPerformance
	local MatchBotAI = deps.MatchBotAI
	-- Catalogue of pitch looks (GuiStadiumScene). Optional: without it every match is "normal".
	local MapCatalog = deps.MapCatalog
	local ShopCatalog = deps.ShopCatalog
	local PlayStyles = deps.PlayStyles
	local ReplayDirector = deps.ReplayDirector
	local MatchGoalQuality = deps.MatchGoalQuality
	local RosterAllocator = deps.RosterAllocator
	local NetCodec = deps.NetCodec
	local BallSoundGate = deps.BallSoundGate
	local LabRegression = deps.LabRegression
	local AdminCommandConfig = deps.AdminCommandConfig

	local snapshotRemote = config.remotes.snapshot
	local stateStream = config.remotes.stateStream
	local stadiumEventRemote = config.remotes.stadiumEvent
	local stadiumCueRemote = config.remotes.stadiumCue
	local controlRemote = config.remotes.control

	local session = { id = sessionId, isPrimary = isPrimary }
	local destroyed = false

	local network = deps.NetServer.new()
	local lastAppliedMasks = {}
	local controlRequests = {}
	local matchPerformance = MatchPerformance.new(StadiumProfile2D)
	-- Judges how good each goal was from the play that led to it. It only reads the match: a failure here
	-- is ignored and never touches the score, the rewards or the rules. The latest verdict is kept in
	-- `session.lastGoalQuality`, and `hooks.goalQuality(verdict)` is called for each one (for the replay).
	local goalQualityJudge = deps.MatchGoalQuality and deps.MatchGoalQuality.new(StadiumProfile2D) or nil
	-- Each bot keeps a stable temperament (frio, impulsivo, lider, sombra, metronomo, relampago):
	-- same team plan, same physics, different ways of playing the same role.
	local botController = MatchBotAI.new(StadiumProfile2D, { temperaments = true })
	local botInputsBuffer = {}
	-- Activity and goal maps of the humans, for their profiles.
	local profileTracker = deps.ProfileData and deps.ProfileData.tracker(StadiumProfile2D.Bounds) or nil
	local localMatch
	local matchAudioEvents
	local matchId = 0
	-- One visual pitch is rolled per match; normal has a relative 10% weight bonus.
	local currentMap = "normal"
	local rollMap

	-- Normal 4v4 sessions use PhysicsCore2D. Allocate the legacy state only when a debug
	-- scenario explicitly selects the retired 2D solver.
	local state
	local matchState = MatchRules2D.newMatch()
	local currentInput = { x = 0, y = 0, kick = false }
	local currentInputs = { [1] = currentInput }
	local lastCoreKickInputs = {}
	local touchingCoreBall = {}
	local playerUserSlots = {}
	local slotUserIds = {}
	local slotBotIds = {}
	-- Cosmetic ids are tied to bot slots, so round resets do not reroll a bot's accessory.
	local botCosmeticsBySlot = {}
	-- Play styles are applied by the server only: humans get the one they equipped, bots always play Equilibrado.
	local function applySlotStyle(slot)
		local disc = state and state.players and state.players[slot]
		if not disc then return end
		local userId = slotUserIds[slot]
		local id = nil
		if userId ~= nil and slotBotIds[slot] == nil and hooks.styleOf then
			id = hooks.styleOf(userId)
		end
		PlayStyles.apply(disc, id)
	end

	local breakawayAssistStates = {}
	-- Teams explicitly filled by an admin stay filled as humans replace or leave bot slots.
	local forcedFullTeams = { red = false, blue = false }
	-- /bot remove (legacy /nobot) disables automatic balancing until an admin explicitly adds bots again.
	local botBalancingEnabled = true
	local nextBotIdentity = -100000
	local teamPreferences = {}
	local sessionTheme = nil
	-- UserId -> Player for everyone holding a slot: the only recipients of live match traffic.
	local participants = {}
	-- Watchers: receive this match's traffic, hold no slot and can never send input.
	local spectators = {}
	-- Seats kept for players who lost their connection: userId -> { slot, team, matchId }. A bot may
	-- cover the slot meanwhile; no other human may take it.
	local reserved = {}
	local lastKick = false
	local facingX, facingY = 1, 0
	local controlledPlayer = nil
	local accumulator = 0
	local stepDt = 1 / Physics2D.Config.tickRate
	local recording = debugEnabled
	local historyCapacity = 3600
	local historyBuffer = {}
	local historyWrite = 1
	local historyCount = 0
	local events = {}
	local eventCapacity = 300
	local pairMode = false
	local crowdMode = false
	local legacyMode = false
	local speedRunRemaining = 0
	local touchingBall = false
	local touchingPlayers = false
	local touchingCrowdPairs = {}
	local adminCommandTicks = {}
	local metrics = {
		kickAttempts = 0,
		successfulKicks = 0,
		ballContacts = 0,
		ballWallBounces = 0,
		playerWallBounces = 0,
		lastKickSuccessTick = -1,
		playerContacts = 0,
		maxPlayerPenetration = 0,
		maxPlayerCorrection = 0,
		lastPlayerContactTick = -1,
		lastPlayerImpulse = 0,
		crowdContacts = 0,
		crowdContactsP1P2 = 0,
		crowdContactsP1Ball = 0,
		crowdContactsP2Ball = 0,
		crowdPeakPenetration = 0,
		crowdLastResidualPenetration = 0,
		crowdWorstResidualPenetration = 0,
		crowdLastSolverIterations = 0,
		crowdMaxSolverIterations = 0,
		lastCollisionSubsteps = 0,
		maxCollisionSubsteps = 0,
		regressionRan = false,
		regressionPassed = 0,
		regressionFailed = 0,
		regressionTotal = 0,
	}
	local function clearHistory()
		table.clear(historyBuffer)
		historyWrite, historyCount = 1, 0
	end
	local function logEvent(kind, data, eventTick)
		if not debugEnabled then
			return
		end
		local event = data or {}
		event.kind = kind
		event.tick = eventTick or state.tick + 1
		table.insert(events, event)
		if #events > eventCapacity then
			table.remove(events, 1)
		end
	end
	local SOUND_RULE_EVENTS = {
		goalScored = true,
		kickoffReset = true,
		kickoffComplete = true,
		kickoffTimeout = true,
		matchFinished = true,
	}

	-- Live match traffic goes only to this session's members. Developer diagnostics keeps
	-- broadcasting for the primary session so a spectating lab client still sees the pitch.
	local function sendToMatch(remote, ...)
		if debugEnabled and isPrimary then
			remote:FireAllClients(...)
			return
		end
		for _, player in participants do
			remote:FireClient(player, ...)
		end
		for _, player in spectators do
			remote:FireClient(player, ...)
		end
	end

	local function publishStadiumEvent(kind, data, eventTick, targetPlayer)
		if kind == "ballImpact" then
			-- Frequent and only meaningful right now: two values on the unreliable channel.
			sendToMatch(stadiumCueRemote, data.impactType == "kick", data.ballSpeed)
			return
		end
		local payload = table.clone(data or {})
		local round = localMatch and localMatch.round or 0
		payload.kind = kind
		payload.matchId = matchId
		payload.round = round
		payload.tick = eventTick or payload.tick or state.tick
		payload.eventId = string.format("%d:%d:%d:%s", matchId, round, payload.tick, kind)
		if targetPlayer then
			stadiumEventRemote:FireClient(targetPlayer, kind, payload)
		else
			sendToMatch(stadiumEventRemote, kind, payload)
		end
	end

	-- Rolls the look of a NEW match and tells everyone who is watching it.
	rollMap = function(eventTick)
		local picked = "normal"
		if MapCatalog and MapCatalog.pickMap then
			picked = MapCatalog.pickMap(math.random())
		end
		currentMap = picked
		publishStadiumEvent("mapTheme", { map = picked }, eventTick)
		return picked
	end

	local function sendBreakawayAssist(player, active, carrierSlot)
		publishStadiumEvent("breakawayAssist", {
			active = active == true,
			carrierSlot = active and carrierSlot or nil,
		}, state and state.tick or 0, player)
	end

	-- Only emit reliable state transitions to the human who actually received extra acceleration.
	-- The physics core clears this map each tick after applying input and the speed cap.
	local function syncBreakawayAssistState()
		local applied = state.coreWorld and state.coreWorld.lastBreakawayAssistApplied or {}
		local playing = matchState and matchState.phase == "playing"
		for slot = 1, StadiumProfile2D.PlayerCount do
			local effect = playing and applied[slot] or nil
			local active = effect ~= nil and effect.strength > 1e-8
			local previous = breakawayAssistStates[slot]
			local userId = slotUserIds[slot]
			if active then
				local carrierSlot = effect.carrierId
				if not previous or previous.carrierSlot ~= carrierSlot or previous.userId ~= userId then
					if previous and previous.userId and previous.userId ~= userId then
						local oldPlayer = participants[previous.userId]
						if oldPlayer then sendBreakawayAssist(oldPlayer, false) end
					end
					breakawayAssistStates[slot] = { userId = userId, carrierSlot = carrierSlot }
					local recipient = userId and participants[userId]
					if recipient then sendBreakawayAssist(recipient, true, carrierSlot) end
				end
			elseif previous then
				local recipient = previous.userId and participants[previous.userId]
				if recipient then sendBreakawayAssist(recipient, false) end
				breakawayAssistStates[slot] = nil
			end
		end
	end

	-- A small read-only picture of the running match for the room browser: positions normalised to the
	-- stadium bounds (-1..1), score and clock. It carries no input, slot or account data.
	local function preview()
		local bounds = StadiumProfile2D.Bounds
		local discs = {}
		for slot, disc in ipairs(state.players or {}) do
			if disc.ownerUserId ~= nil then
				table.insert(discs, {
					slot = slot,
					team = disc.team,
					x = disc.x / bounds.halfWidth,
					y = disc.y / bounds.halfHeight,
				})
			end
		end
		return {
			theme = sessionTheme,
			phase = matchState.phase,
			red = state.score.red,
			blue = state.score.blue,
			seconds = math.floor((localMatch and localMatch.elapsedTicks or 0) / Physics2D.Config.tickRate),
			ball = { x = state.ball.x / bounds.halfWidth, y = state.ball.y / bounds.halfHeight },
			discs = discs,
		}
	end

	-- El cliente solo necesita saber dónde dibujar el área y que no debe predecir su disco.
	local announcedFreeKick = nil
	local function freeKickPayload()
		local fk = localMatch and localMatch.freeKick
		return {
			active = fk ~= nil,
			x = fk and fk.x, y = fk and fk.y, radius = fk and fk.radius,
			takerSlot = fk and fk.takerSlot,
		}
	end
	local function syncFreeKick()
		local fk = localMatch and localMatch.freeKick
		if fk ~= announcedFreeKick then
			announcedFreeKick = fk
			publishStadiumEvent("freeKick", freeKickPayload(), state.tick)
		end
	end

	-- Cada gol lleva el efecto del goleador. Autogoles y bots usan el clásico.
	local announcedGoalTick = nil
	local function announceGoalEffect()
		local match = localMatch and localMatch.match
		local goal = match and match.phase == "goalPause" and match.lastGoal
		if not goal or goal.tick == announcedGoalTick then
			return
		end
		announcedGoalTick = goal.tick
		local touch, id = goal.lastTouch, nil
		if touch and touch.team == goal.team and hooks.goalEffectOf then
			for slot, disc in ipairs(localMatch.state.players) do
				if disc.id == touch.playerId then
					local userId = slotUserIds[slot]
					id = userId and hooks.goalEffectOf(userId)
				end
			end
		end
		publishStadiumEvent("goalEffect", { tick = goal.tick, id = id }, state.tick)
	end

	local function sendStadiumSync(player)
		publishStadiumEvent("matchSync", {
			phase = matchState.phase,
			score = table.clone(state.score),
			elapsedMatchTicks = localMatch and localMatch.elapsedTicks or 0,
			performance = matchPerformance:Snapshot(),
			map = currentMap,
			freeKick = freeKickPayload(),
		}, state.tick, player)
		local slot = playerUserSlots[player.UserId]
		local applied = state.coreWorld and state.coreWorld.lastBreakawayAssistApplied
		local effect = slot and applied and applied[slot]
		if matchState.phase == "playing" and effect and effect.strength > 1e-8 then
			breakawayAssistStates[slot] = { userId = player.UserId, carrierSlot = effect.carrierId }
			sendBreakawayAssist(player, true, effect.carrierId)
		end
	end

	local function clearMetrics()
		metrics.kickAttempts = 0
		metrics.successfulKicks = 0
		metrics.ballContacts = 0
		metrics.ballWallBounces = 0
		metrics.playerWallBounces = 0
		metrics.lastKickSuccessTick = -1
		metrics.playerContacts = 0
		metrics.maxPlayerPenetration = 0
		metrics.maxPlayerCorrection = 0
		metrics.lastPlayerContactTick = -1
		metrics.lastPlayerImpulse = 0
		metrics.crowdContacts = 0
		metrics.crowdContactsP1P2 = 0
		metrics.crowdContactsP1Ball = 0
		metrics.crowdContactsP2Ball = 0
		metrics.crowdPeakPenetration = 0
		metrics.crowdLastResidualPenetration = 0
		metrics.crowdWorstResidualPenetration = 0
		metrics.crowdLastSolverIterations = 0
		metrics.crowdMaxSolverIterations = 0
		metrics.lastCollisionSubsteps = 0
		metrics.maxCollisionSubsteps = 0
		metrics.regressionRan = false
		metrics.regressionPassed = 0
		metrics.regressionFailed = 0
		metrics.regressionTotal = 0
		table.clear(events)
		clearHistory()
		touchingBall = false
		touchingPlayers = false
		touchingCrowdPairs = {}
	end
	local function finite(n)
		return typeof(n) == "number" and n == n and math.abs(n) < 1e6
	end

	-- Menu clients read the team sizes from replicated attributes; they own no slot yet.
	local function publishRoster()
		local red, blue, redBots, blueBots = 0, 0, 0, 0
		for slot in pairs(slotUserIds) do
			if slot <= StadiumProfile2D.PlayersPerTeam then
				red += 1
				if slotBotIds[slot] then redBots += 1 end
			else
				blue += 1
				if slotBotIds[slot] then blueBots += 1 end
			end
		end
		if hooks.onRosterChanged then
			hooks.onRosterChanged(session, { red = red, blue = blue, redBots = redBots, blueBots = blueBots })
		end
	end

	-- Team colours follow the votes of the players on the pitch. A tie keeps the colours already in
	-- play (a join or leave must not reshuffle them); only the first draw is random.
	local function publishTeamTheme()
		if next(slotUserIds) == nil and next(reserved) == nil then
			sessionTheme = nil -- nobody is voting: back to the default look
			if hooks.onThemeChanged then hooks.onThemeChanged(session, nil) end
			return
		end
		local redBlue, blackWhite = 0, 0
		for _, userId in pairs(slotUserIds) do
			local preference = teamPreferences[userId]
			if preference == "redBlue" then redBlue += 1
			elseif preference == "blackWhite" then blackWhite += 1 end
		end
		local theme
		if redBlue > blackWhite then theme = "redBlue"
		elseif blackWhite > redBlue then theme = "blackWhite"
		else theme = sessionTheme
			or (math.random(1, 2) == 1 and "redBlue" or "blackWhite") end
		sessionTheme = theme
		if hooks.onThemeChanged then hooks.onThemeChanged(session, theme) end
	end

	local function assignMatchSlot(player, preferredTeam)
		local existing = playerUserSlots[player.UserId]
		if existing then return existing end
		local own = reserved[player.UserId]
		-- A seat from another match is void, and asking for the other side gives the kept one up.
		if own and (own.matchId ~= matchId or preferredTeam ~= nil and preferredTeam ~= own.team) then
			reserved[player.UserId], own = nil, nil
		end
		local held, occupied = {}, table.clone(slotUserIds)
		for userId, seat in pairs(reserved) do
			if userId ~= player.UserId and seat.matchId == matchId then
				held[seat.slot] = true
				occupied[seat.slot] = occupied[seat.slot] or userId
			end
		end
		-- A human replaces a bot in the selected team before an empty slot is used.
		local botSlot, ownFree
		if own then
			preferredTeam = own.team
			if slotBotIds[own.slot] then
				botSlot = own.slot
			elseif slotUserIds[own.slot] == nil then
				ownFree = own.slot
			end
		end
		if preferredTeam and not botSlot and not ownFree then
			local first = preferredTeam == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
			local last = first + StadiumProfile2D.PlayersPerTeam - 1
			for slot = first, last do
				if slotBotIds[slot] and not held[slot] then botSlot = slot break end
			end
		end
		local slot = botSlot or ownFree or RosterAllocator.nextSlot(
			occupied, StadiumProfile2D.PlayerCount, StadiumProfile2D.PlayersPerTeam, preferredTeam
		)
		if not slot then return nil end
		if botSlot then
			local botId = slotBotIds[slot]
			botController:RemoveBot(slot)
			matchPerformance:UnregisterSlot(slot, botId, true)
			slotBotIds[slot], slotUserIds[slot] = nil, nil
			botCosmeticsBySlot[slot] = nil
			if state.players and state.players[slot] then
				RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
				PlayStyles.apply(state.players[slot]) -- a freed slot never keeps its previous player's style
				state.players[slot].isBot = false
				state.players[slot].cosmetic = nil
			end
		end
		local playerDisc = state.players and state.players[slot]
		if not playerDisc then return nil end
		-- Activate before reserving the slot in the roster tables. If activation fails,
		-- the player must not be left as a phantom participant who can never receive a snapshot.
		RosterAllocator.activate(playerDisc, player.UserId)
		playerDisc.isBot = false
		reserved[player.UserId] = nil
		playerUserSlots[player.UserId] = slot
		slotUserIds[slot] = player.UserId
		participants[player.UserId] = player
		matchPerformance:RegisterPlayer(
			player.UserId, player.Name, player.DisplayName, slot,
			slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", false,
			localMatch ~= nil and localMatch.elapsedTicks == 0 and matchState.phase == "kickoff"
		)
		player:SetAttribute("SimpleSoccerInMatch", matchState.phase ~= "finished")
		player:SetAttribute("SimpleSoccerWatchingMatch", nil)
		network:release(slot)
		currentInputs[slot] = { x = 0, y = 0, kick = false }
		lastCoreKickInputs[slot] = nil
		touchingCoreBall[slot] = nil
		applySlotStyle(slot)
		publishRoster()
		if hooks.onMemberJoined then hooks.onMemberJoined(player, session) end
		return slot
	end

	local function buildPerformanceRoster()
		local roster = {}
		for slot = 1, StadiumProfile2D.PlayerCount do
			local userId = slotUserIds[slot]
			local player = userId and participants[userId]
			if slotBotIds[slot] then
				table.insert(roster, {
					userId = userId, name = "BOT", displayName = "BOT", slot = slot,
					team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", isBot = true,
				})
			elseif player then
				table.insert(roster, {
					userId = userId, name = player.Name, displayName = player.DisplayName, slot = slot,
					team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", isBot = false,
				})
			end
		end
		return roster
	end

	local function clearSlotControl(slot)
		network:release(slot)
		currentInputs[slot] = { x = 0, y = 0, kick = false }
		lastCoreKickInputs[slot] = nil
		touchingCoreBall[slot] = nil
		lastAppliedMasks[slot] = 0
	end

	local function addBotSlot(slot)
		if slotUserIds[slot] ~= nil or not state.players or not state.players[slot] then return false end
		nextBotIdentity -= 1
		local botId = nextBotIdentity
		local team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"
		local disc = state.players[slot]
		local existingCosmeticCounts = {}
		for existingSlot in pairs(slotBotIds) do
			local cosmeticId = botCosmeticsBySlot[existingSlot]
			if cosmeticId then
				existingCosmeticCounts[cosmeticId] = (existingCosmeticCounts[cosmeticId] or 0) + 1
			end
		end
		local cosmeticId = ShopCatalog
			and ShopCatalog.rollBotCosmetic(math.random, existingCosmeticCounts) or nil
		botCosmeticsBySlot[slot] = cosmeticId
		RosterAllocator.deactivate(disc, state.spawnPoints and state.spawnPoints[slot])
		PlayStyles.apply(disc) -- a freed slot never keeps its previous player's style
		disc.ownerUserId, disc.enabled, disc.isBot = botId, true, true
		disc.cosmetic = cosmeticId
		slotUserIds[slot], slotBotIds[slot] = botId, botId
		botController:AddBot(slot, team, botId)
		matchPerformance:RegisterPlayer(botId, "BOT", "BOT", slot, team, true)
		clearSlotControl(slot)
		return true
	end

	local function removeBotSlot(slot)
		local botId = slotBotIds[slot]
		if not botId then return false end
		botController:RemoveBot(slot)
		matchPerformance:UnregisterSlot(slot, botId, true)
		slotBotIds[slot], slotUserIds[slot] = nil, nil
		botCosmeticsBySlot[slot] = nil
		if state.players and state.players[slot] then
			RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
			PlayStyles.apply(state.players[slot]) -- a freed slot never keeps its previous player's style
			state.players[slot].isBot = false
			state.players[slot].cosmetic = nil
		end
		clearSlotControl(slot)
		return true
	end

	local function reconcileBots()
		if not state.coreWorld or not state.players or not botBalancingEnabled then
			return false
		end
		local humans = { red = 0, blue = 0 }
		for slot, userId in pairs(slotUserIds) do
			if slotBotIds[slot] == nil and userId ~= nil then
				humans[slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"] += 1
			end
		end
		local desired = { red = 0, blue = 0 }
		if humans.red > humans.blue then
			desired.blue = humans.red - humans.blue
		elseif humans.blue > humans.red then
			desired.red = humans.blue - humans.red
		end
		for _, team in ipairs({ "red", "blue" }) do
			if forcedFullTeams[team] then
				desired[team] = math.max(desired[team], StadiumProfile2D.PlayersPerTeam - humans[team])
			end
			desired[team] = math.clamp(desired[team], 0, StadiumProfile2D.PlayersPerTeam - humans[team])
		end
		local changed = false
		for _, team in ipairs({ "red", "blue" }) do
			local slots = {}
			for slot in pairs(slotBotIds) do
				if (slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue") == team then
					table.insert(slots, slot)
				end
			end
			table.sort(slots, function(a, b) return a > b end)
			while #slots > desired[team] do
				if removeBotSlot(table.remove(slots)) then changed = true end
			end
		end
		for _, team in ipairs({ "red", "blue" }) do
			local current = 0
			for slot in pairs(slotBotIds) do
				if (slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue") == team then current += 1 end
			end
			while current < desired[team] do
				local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
				local last = first + StadiumProfile2D.PlayersPerTeam - 1
				local freeSlot
				for slot = first, last do
					if slotUserIds[slot] == nil then freeSlot = slot break end
				end
				if not freeSlot or not addBotSlot(freeSlot) then break end
				current += 1
				changed = true
			end
		end
		if changed then
			publishRoster()
			publishTeamTheme()
			publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
		end
		return changed
	end

	local function addBotsToTeam(team, requestedCount)
		if (team ~= "red" and team ~= "blue") or not state.coreWorld or not state.players then
			return 0
		end
		local count = math.clamp(math.floor(tonumber(requestedCount) or 0), 0, StadiumProfile2D.PlayersPerTeam)
		if count <= 0 then
			return 0
		end

		botBalancingEnabled = true
		local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
		local last = first + StadiumProfile2D.PlayersPerTeam - 1
		local added = 0
		for slot = first, last do
			if added >= count then
				break
			end
			if slotUserIds[slot] == nil and addBotSlot(slot) then
				added += 1
			end
		end

		if added > 0 then
			publishRoster()
			publishTeamTheme()
			publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
		end
		return added
	end

	local function fillTeamWithBots(team)
		if (team ~= "red" and team ~= "blue") or not state.coreWorld or not state.players then
			return 0
		end
		botBalancingEnabled = true
		forcedFullTeams[team] = true
		local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
		local last = first + StadiumProfile2D.PlayersPerTeam - 1
		local occupied = 0
		for slot = first, last do
			if slotUserIds[slot] ~= nil then
				occupied += 1
			end
		end
		local added = 0
		for slot = first, last do
			if occupied >= StadiumProfile2D.PlayersPerTeam then
				break
			end
			if slotUserIds[slot] == nil and addBotSlot(slot) then
				occupied += 1
				added += 1
			end
		end
		if added > 0 then
			publishRoster()
			publishTeamTheme()
			publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
		end
		return added
	end

	local function removeAllBots()
		if not state.coreWorld or not state.players then
			return 0
		end

		botBalancingEnabled = false
		forcedFullTeams.red = false
		forcedFullTeams.blue = false

		local removed = 0
		for slot = 1, StadiumProfile2D.PlayerCount do
			if removeBotSlot(slot) then
				removed += 1
			end
		end

		if removed > 0 then
			publishRoster()
			publishTeamTheme()
			publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
		end
		return removed
	end

	-- Frees the match slot a human holds (leaving the server or going back to the waiting room).
	local function releaseMatchSlot(player)
		local wasMember = participants[player.UserId] ~= nil
		local slot = playerUserSlots[player.UserId]
		local assistState = slot and breakawayAssistStates[slot]
		if assistState then
			sendBreakawayAssist(player, false)
			breakawayAssistStates[slot] = nil
		end
		participants[player.UserId] = nil
		if slot then
			matchPerformance:UnregisterSlot(slot, player.UserId)
			network:release(slot)
			playerUserSlots[player.UserId] = nil
			slotUserIds[slot] = nil
			publishRoster()
			publishTeamTheme()
			currentInputs[slot] = { x = 0, y = 0, kick = false }
			lastCoreKickInputs[slot] = nil
			touchingCoreBall[slot] = nil
			if state.players and state.players[slot] then
				RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
				PlayStyles.apply(state.players[slot]) -- a freed slot never keeps its previous player's style
			end
		end
		if wasMember and hooks.onMemberLeft then
			hooks.onMemberLeft(player, session)
		end
		return slot
	end

	-- Once the final result has been on screen for a moment, everybody goes back to the shared waiting
	-- room. Nobody is placed in the next match automatically: they press JUGAR in the lobby if they want in.
	local LOBBY_RETURN_TICKS = 360
	local lobbyReturnAt, lobbyReturnResult = nil, nil
	local function sendHumansToLobby(result)
		table.clear(reserved)
		for userId, player in pairs(table.clone(participants)) do
			releaseMatchSlot(player)
			teamPreferences[userId] = nil
			if player.Parent then
				player:SetAttribute("SimpleSoccerInMatch", nil)
				player:SetAttribute("SimpleSoccerWatchingMatch", nil)
				controlRemote:FireClient(player, "matchLeft", {
					winner = result and result.winner or nil,
					draw = result and result.draw == true or false,
					red = result and result.red or nil,
					blue = result and result.blue or nil,
				})
			end
		end
		reconcileBots()
	end

	local function allocateInput(playerSlot, x, y, kick)
		if not finite(x) or not finite(y) then
			return nil
		end
		local magnitude = math.sqrt(x * x + y * y)
		if magnitude > 1 then
			x, y = x / magnitude, y / magnitude
		end
		local value = { x = x, y = y, kick = kick == true }
		local old = currentInputs[playerSlot] or { x = 0, y = 0, kick = false }
		if x ~= old.x or y ~= old.y or value.kick ~= old.kick then
			logEvent("input", { playerId = playerSlot, x = x, y = y, kick = value.kick })
		end
		currentInputs[playerSlot] = value
		return value
	end
	local function receiveInput(player, x, y, kick)
		local slot = playerUserSlots[player.UserId]
		if state.coreWorld then
			if slot then
				network:receive(slot, x, state.tick)
			end
			return
		end
		local slot = playerUserSlots[player.UserId]
		if not slot then
			return
		end
		if pairMode or crowdMode or legacyMode then
			if player ~= controlledPlayer then
				return
			end
			local value = allocateInput(1, x, y, kick)
			if value then
				currentInput = value
			end
			if value and x * x + y * y > 0.01 then
				local magnitude = math.sqrt(x * x + y * y)
				facingX, facingY = x / magnitude, y / magnitude
			end
			return
		end
		local value = allocateInput(slot, x, y, kick)
		if value and slot == 1 then
			currentInput = value
		end
	end

	local function speed(d)
		return math.sqrt(d.vx * d.vx + d.vy * d.vy)
	end

	local function makeCoreState()
		local world = PhysicsCore2D.newWorld({
			tickRate = Physics2D.Config.tickRate,
			fieldHalfWidth = Physics2D.Config.fieldHalfWidth,
			fieldHalfHeight = Physics2D.Config.fieldHalfHeight,
			useBounds = false,
			solverMode = "classicDiscrete",
			continuousCollisionSubsteps = true,
			maxSubsteps = Physics2D.Config.maxCollisionSubsteps,
			-- Must match NetPrediction so the client forecasts the same chase the server simulates.
			breakawayAssist = StadiumProfile2D.BreakawayAssist,
		})
		-- Preserve stadium order: ball, static posts, then eight player discs.
		local ball = PhysicsCore2D.addDisc(world, {
			id = "ball",
			kind = "ball",
			x = 0,
			y = 0,
			radius = Physics2D.Config.ballRadius,
			invMass = Physics2D.Config.ballInvMass,
			damping = Physics2D.Config.ballDamping,
			traceMotion = true,
			bCoef = Physics2D.Config.ballBounce,
			kickable = true,
			collisionGroup = ClassicStadium2D.Groups.ball,
		})
		local stadiumGeometry = ClassicStadium2D.install(PhysicsCore2D, world)
		local spawnPoints = table.clone(StadiumProfile2D.SpawnPoints)
		local players = {}
		local playerCollisionMasks = {}
		for slot = 1, StadiumProfile2D.PlayerCount do
			local position = spawnPoints[slot]
			local disc = PhysicsCore2D.addDisc(world, {
				id = slot,
				kind = "player",
				team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue",
				x = position.x,
				y = position.y,
				radius = Physics2D.Config.playerRadius,
				invMass = Physics2D.Config.playerInvMass,
				damping = Physics2D.Config.playerDamping,
				kickDamping = Physics2D.Config.playerKickDamping,
				bCoef = Physics2D.Config.playerBounce,
				acceleration = Physics2D.Config.playerAcceleration,
				kickAcceleration = Physics2D.Config.playerKickAcceleration,
				kickStrength = Physics2D.Config.kickStrength,
				kickback = Physics2D.Config.kickback,
				kickRangeExtra = Physics2D.Config.kickRangeExtra,
				collisionGroup = slot <= StadiumProfile2D.PlayersPerTeam and ClassicStadium2D.Groups.red or ClassicStadium2D.Groups.blue,
				collisionMask = StadiumProfile2D.CollisionMasks.player,
				enabled = slotUserIds[slot] ~= nil,
			})
			disc.ownerUserId = slotUserIds[slot]
			disc.isBot = slotBotIds[slot] ~= nil
			disc.cosmetic = disc.isBot and botCosmeticsBySlot[slot] or nil
			players[slot] = disc
			playerCollisionMasks[slot] = disc.collisionMask
		end
		return {
			tick = 0,
			player = players[1],
			player2 = players[StadiumProfile2D.PlayersPerTeam + 1],
			players = players,
			ball = ball,
			score = { red = 0, blue = 0 },
			coreWorld = world,
			stadiumGeometry = stadiumGeometry,
			spawnPoints = spawnPoints,
			playerCollisionMasks = playerCollisionMasks,
		}
	end

	local function newState(pairEnabled, crowdEnabled, legacyPhysicsEnabled, startWithKickoff)
		local useLegacy = pairEnabled == true or crowdEnabled == true or legacyPhysicsEnabled == true
		local new = useLegacy and Physics2D.newState() or makeCoreState()
		if not new.coreWorld then
			new.player.ownerUserId = controlledPlayer and controlledPlayer.UserId or nil
		end
		pairMode = pairEnabled == true
		crowdMode = crowdEnabled == true
		legacyMode = legacyPhysicsEnabled == true
		state = new
		for styledSlot = 1, StadiumProfile2D.PlayerCount do
			applySlotStyle(styledSlot)
		end
		matchPerformance:Reset(buildPerformanceRoster())
		if profileTracker then profileTracker:reset() end
		matchId += 1
		table.clear(breakawayAssistStates)
		-- Control request timestamps use match ticks, which start over here.
		table.clear(controlRequests)
		localMatch = new.coreWorld and LocalMatch2D.attach(new, {
			startWithKickoff = startWithKickoff == true,
			endRules = MatchRules2D.endConfig,
			-- Lets observers (the simulator) tell this match apart from the ones of other sessions.
			sessionId = sessionId,
		}) or nil
		matchState = localMatch and localMatch.match or MatchRules2D.newMatch()
		-- Keep lobby membership mutually exclusive with the active match, except during intermission.
		for _, participant in pairs(participants) do
			participant:SetAttribute("SimpleSoccerInMatch", matchState.phase ~= "finished")
			participant:SetAttribute("SimpleSoccerWatchingMatch", nil)
		end
		matchAudioEvents = localMatch
			and MatchAudioEvents.new(StadiumProfile2D, { ballSoundGate = BallSoundGate })
			or nil
		network:epoch(matchId, localMatch and localMatch.round or 0)
		lastAppliedMasks = {}
		currentInputs = {}
		for slot = 1, StadiumProfile2D.PlayerCount do
			currentInputs[slot] = { x = 0, y = 0, kick = false }
		end
		currentInput = currentInputs[1]
		lastCoreKickInputs = {}
		touchingCoreBall = {}
		lastKick = false
		facingX, facingY = 1, 0
		accumulator = 0
		speedRunRemaining = 0
		clearMetrics()
		touchingCrowdPairs = {}
		botController:Reset()
		for slot, botId in pairs(slotBotIds) do
			if state.players and state.players[slot] then
				botController:AddBot(slot, slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", botId)
			end
		end
		rollMap(state.tick)
		return new
	end

	publishRoster()
	newState(false, false, false, true)

	-- Developer scenarios (EnableSimpleSoccerDiagnostics only).
	function session:RunDebugCommand(player, command)
		if destroyed or not debugEnabled or player ~= controlledPlayer then
			return
		end
		if command == "reset" then
			newState(false, false, false, true)
			logEvent("scenarioReset", { scenario = "default" })
		elseif command == "setupKick" then
			local new = newState(false)
			new.player.x = -27
			logEvent("scenarioReset", { scenario = "kickFromRest", separation = 27 })
		elseif command == "setupWall" then
			local new = newState(false)
			new.ball.x = 0
			new.ball.y = 156
			new.ball.vy = 5
			logEvent("scenarioReset", { scenario = "ballWallBounce", ballY = new.ball.y, ballVy = new.ball.vy })
		elseif command == "setupGoalTest" then
			local new = newState(false)
			new.ball.x = 340
			new.ball.y = 0
			new.ball.vx = 12
			logEvent(
				"scenarioReset",
				{ scenario = "goalCrossing", ballX = new.ball.x, ballY = new.ball.y, ballVx = new.ball.vx }
			)
		elseif command == "setupSpeedRun" then
			local new = newState(false)
			new.player.x = -200
			new.player.y = 100
			currentInput = { x = 1, y = 0, kick = false }
			currentInputs[1] = currentInput
			speedRunRemaining = 120
			logEvent(
				"scenarioReset",
				{ scenario = "freeAccelerationRun", playerX = -200, playerY = 100, inputX = 1, inputY = 0 }
			)
		elseif command == "setupBallFastCrossing" then
			local new = newState(false, false, true)
			new.player.x = -40
			new.player.vx = 100
			new.ball.x = 0
			new.ball.y = 0
			logEvent("scenarioReset", { scenario = "fastPlayerBallCrossing", playerX = -40, playerVx = 100, ballX = 0 })
		elseif command == "setupBallFastDiagonal" then
			local new = newState(false, false, true)
			new.player.x = -40
			new.player.y = -40
			new.player.vx = 100
			new.player.vy = 100
			new.ball.x = 0
			new.ball.y = 0
			logEvent("scenarioReset", {
				scenario = "fastDiagonalPlayerBallCrossing",
				playerX = -40,
				playerY = -40,
				playerVx = 100,
				playerVy = 100,
				ballX = 0,
				ballY = 0,
			})
		elseif command == "setupMultiWall" then
			local new = newState(false, false, true)
			new.player.y = 100
			new.ball.x = 0
			new.ball.y = 0
			new.ball.vx = 3000
			logEvent("scenarioReset", { scenario = "multiWallBouncesInTick", ballX = 0, ballVx = 3000 })
		elseif command == "setupPairHeadOn" then
			local new = newState(true)
			new.player.x = -40
			new.player.vx = 2
			new.player2.x = 40
			new.player2.vx = -2
			logEvent("scenarioReset", { scenario = "playerHeadOn", p1x = -40, p1vx = 2, p2x = 40, p2vx = -2 })
		elseif command == "setupPairFastCrossing" then
			local new = newState(true)
			new.player.x = -40
			new.player.vx = 80
			new.player2.x = 40
			new.player2.vx = -80
			logEvent("scenarioReset", { scenario = "fastPairCrossing", p1x = -40, p1vx = 80, p2x = 40, p2vx = -80 })
		elseif command == "setupPairOblique" then
			local new = newState(true)
			new.player.x = -40
			new.player.y = -10
			new.player.vx = 2
			new.player2.x = 0
			new.player2.y = 15
			new.player2.vy = -0.8
			logEvent(
				"scenarioReset",
				{ scenario = "playerOblique", p1x = -40, p1y = -10, p1vx = 2, p2x = 0, p2y = 15, p2vy = -0.8 }
			)
		elseif command == "setupPairOverlap" then
			local new = newState(true)
			new.player.x = 0
			new.player.y = 0
			new.player2.x = 0
			new.player2.y = 0
			logEvent("scenarioReset", { scenario = "playerCoincidentCenters" })
		elseif command == "setupCrowdOverlap" then
			local new = newState(false, true)
			new.player.x = -14
			new.player2.x = 14
			new.ball.x = 0
			new.ball.y = 0
			logEvent("scenarioReset", { scenario = "threeDiscOverlap", p1x = -14, p2x = 14, ballX = 0 })
		elseif command == "setupCrowdApproach" then
			local new = newState(false, true)
			new.player.x = -32
			new.player.vx = 2
			new.player2.x = 32
			new.player2.vx = -2
			new.ball.x = 0
			new.ball.y = 0
			logEvent(
				"scenarioReset",
				{ scenario = "twoPlayersApproachBall", p1x = -32, p1vx = 2, p2x = 32, p2vx = -2, ballX = 0 }
			)
		elseif command == "runRegressionSuite" then
			local report = LabRegression.Run(Physics2D)
			metrics.regressionRan = true
			metrics.regressionPassed = report.passed
			metrics.regressionFailed = report.failed
			metrics.regressionTotal = report.total
			logEvent(
				"regressionSuiteCompleted",
				{ passed = report.passed, failed = report.failed, total = report.total, allPassed = report.allPassed }
			)
		elseif command == "toggleRecording" then
			recording = not recording
			logEvent("recordingChanged", { recording = recording })
		end
	end

	local function snapshot()
		local p, p2, b = state.player, state.player2, state.ball
		local dx, dy = p.x - b.x, p.y - b.y
		local p2dx, p2dy = p.x - p2.x, p.y - p2.y
		local p2bdx, p2bdy = p2.x - b.x, p2.y - b.y
		local playerSnapshots = {}
		local redCount, blueCount, occupiedCount = 0, 0, 0
		if state.players then
			for slot, disc in ipairs(state.players) do
				if disc.ownerUserId ~= nil then
					occupiedCount += 1
					if disc.team == "red" then
						redCount += 1
					elseif disc.team == "blue" then
						blueCount += 1
					end
				end
				table.insert(playerSnapshots, {
					playerId = slot,
					team = disc.team,
					ownerUserId = disc.ownerUserId,
					isBot = slotBotIds[slot] ~= nil,
					cosmetic = slotBotIds[slot] and botCosmeticsBySlot[slot] or nil,
					x = disc.x,
					y = disc.y,
					vx = disc.vx,
					vy = disc.vy,
					speed = speed(disc),
					radius = disc.radius,
					collisionGroup = disc.collisionGroup,
					collisionMask = disc.collisionMask,
					ack = network.queues[slot] and network.queues[slot].ack or 0,
					kickHeld = disc.kickHeld,
					kickArmed = disc.kickArmed,
					kickCooldown = disc.kickCooldown,
					needsKickRelease = localMatch and localMatch.needsKickRelease[slot] or false,
					inputMask = lastAppliedMasks[slot] or 0,
				})
			end
		end
		return {
			tick = state.tick,
			gameTime = state.tick / Physics2D.Config.tickRate,
			matchId = matchId,
			round = localMatch and localMatch.round or 0,
			elapsedMatchTicks = localMatch and localMatch.elapsedTicks or 0,
			winner = matchState.winner,
			matchPhase = matchState.phase,
			pauseTicksRemaining = matchState.remainingTicks,
			kickoffTeam = matchState.kickoffTeam,
			lastGoal = matchState.lastGoal,
			lastTouch = matchState.lastTouch,
			player = { x = p.x, y = p.y, vx = p.vx, vy = p.vy, speed = speed(p), radius = p.radius },
			player2 = { x = p2.x, y = p2.y, vx = p2.vx, vy = p2.vy, speed = speed(p2), radius = p2.radius },
			players = playerSnapshots,
			playerCount = StadiumProfile2D.PlayerCount,
			occupiedPlayerCount = occupiedCount,
			redCount = redCount,
			blueCount = blueCount,
			ball = {
				x = b.x,
				y = b.y,
				vx = b.vx,
				vy = b.vy,
				speed = speed(b),
				radius = b.radius,
				collisionGroup = b.collisionGroup,
				collisionMask = b.collisionMask,
			},
			score = { red = state.score.red, blue = state.score.blue },
			ownerUserId = p.ownerUserId,
			physicsDiscCount = state.coreWorld and #state.coreWorld.discs or 0,
			input = { x = currentInput.x, y = currentInput.y, kick = currentInput.kick },
			separation = math.sqrt(dx * dx + dy * dy),
			playerSeparation = math.sqrt(p2dx * p2dx + p2dy * p2dy),
			player2BallSeparation = math.sqrt(p2bdx * p2bdx + p2bdy * p2bdy),
			touchingBall = not pairMode and math.sqrt(dx * dx + dy * dy) <= p.radius + b.radius + 0.02,
			touchingPlayer2Ball = crowdMode and math.sqrt(p2bdx * p2bdx + p2bdy * p2bdy) <= p2.radius + b.radius + 0.02,
			touchingPlayers = math.sqrt(p2dx * p2dx + p2dy * p2dy) <= p.radius + p2.radius + 0.02,
			pairMode = pairMode,
			crowdMode = crowdMode,
			coreMode = state.coreWorld ~= nil,
			legacyMode = legacyMode,
			ballActive = not pairMode,
			metrics = debugEnabled and table.clone(metrics) or nil,
			networkStats = debugEnabled and table.clone(network.stats) or nil,
			debugEnabled = debugEnabled,
			profileId = state.stadiumGeometry and state.stadiumGeometry.profileId or "legacy",
			recording = recording,
			historySamples = historyCount,
		}
	end

	function session:GetLastGoalQuality()
		return session.lastGoalQuality
	end

	function session:Preview()
		if destroyed then
			return nil
		end
		return preview()
	end

	-- Control channel requests (join / ready / ping) from a player who belongs to, or wants to
	-- join, this session. The manager decides which session a request reaches.
	function session:HandleControl(player, kind, nonce, preference)
		if destroyed then
			if kind == "join" then
				controlRemote:FireClient(player, "busy")
			end
			return
		end
		local previous = controlRequests[player.UserId] or -100
		if state.tick - previous < 15 then
			if kind == "join" then
				controlRemote:FireClient(player, "busy")
			end
			return
		end
		if kind == "join" then
			-- Studio can briefly expose UserId 0 before assigning its synthetic negative ID.
			if type(player.UserId) ~= "number" or player.UserId == 0 or player.UserId % 1 ~= 0 then
				controlRemote:FireClient(player, "busy")
				return
			end
			-- The second argument is the side picked in the menu; anything else is rejected.
			if (nonce ~= nil and nonce ~= "red" and nonce ~= "blue")
				or (preference ~= "redBlue" and preference ~= "blackWhite" and preference ~= "both")
			then
				controlRemote:FireClient(player, "invalid")
				return
			end
			teamPreferences[player.UserId] = preference
			-- Protect the network callback from an allocator/runtime exception. If the
			-- slot was reserved before the exception, recover that authoritative slot.
			local allocationOk, slot = pcall(assignMatchSlot, player, nonce)
			if not allocationOk then
				warn("Simple Soccer join allocation failed for " .. tostring(player.UserId) .. ": " .. tostring(slot))
				slot = playerUserSlots[player.UserId]
				if not slot then
					teamPreferences[player.UserId] = nil
					controlRemote:FireClient(player, "busy")
					return
				end
			end
			if not slot then
				teamPreferences[player.UserId] = nil
				controlRemote:FireClient(player, "full")
				return
			end
			controlRequests[player.UserId] = state.tick

			-- Acknowledge immediately after the roster slot is authoritative. Do not let
			-- optional roster/theme/performance broadcasts turn a successful join into a
			-- client-side timeout.
			controlRemote:FireClient(player, "joined", slot)

			local snapshotOk, s = pcall(snapshot)
			if snapshotOk then
				s.resync = true
				local sent, sendFailure = pcall(function()
					snapshotRemote:FireClient(player, s)
				end)
				if not sent then
					warn("Simple Soccer join snapshot failed for " .. tostring(player.UserId) .. ": " .. tostring(sendFailure))
				end
			else
				warn("Simple Soccer join snapshot build failed for " .. tostring(player.UserId) .. ": " .. tostring(s))
			end

			local syncOk, syncFailure = pcall(function()
				reconcileBots()
				publishTeamTheme()
				publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
				sendStadiumSync(player)
			end)
			if not syncOk then
				warn("Simple Soccer post-join sync failed for " .. tostring(player.UserId) .. ": " .. tostring(syncFailure))
			end
		elseif kind == "ready" and spectators[player.UserId] then
			-- A watcher whose picture went stale (or who just opened the pitch) asks for the current state.
			controlRequests[player.UserId] = state.tick
			local s = snapshot()
			s.resync = true
			snapshotRemote:FireClient(player, s)
			sendStadiumSync(player)
		elseif kind == "ready" then
			local slot = playerUserSlots[player.UserId]
			if not slot then
				return
			end
			controlRequests[player.UserId] = state.tick
			if network.queues[slot] then
				network.queues[slot].pending = {}
			end
			local s = snapshot()
			s.resync = true
			snapshotRemote:FireClient(player, s)
			sendStadiumSync(player)
		elseif kind == "ping" and type(nonce) == "number" and nonce % 1 == 0 and nonce >= 0 and nonce < 4294967296 then
			controlRequests[player.UserId] = state.tick
			controlRemote:FireClient(player, "pong", nonce, state.tick)
		end
	end

	function session:DebugState(request)
		local current = snapshot()
		if request == "regression" then
			return LabRegression.Run(Physics2D)
		end
		if request == "summary" then
			return {
				current = current,
				metrics = table.clone(metrics),
				eventCount = #events,
				historyCount = historyCount,
				recording = recording,
			}
		end
		local chronological = {}
		local limit = type(request) == "table" and math.clamp(request.limit or 600, 1, 1200) or 600
		local hasAfterTick = type(request) == "table" and type(request.afterTick) == "number"
		local afterTick = hasAfterTick and request.afterTick or -1
		local first = historyCount < historyCapacity and 1 or historyWrite
		local skip = hasAfterTick and 0 or math.max(0, historyCount - limit)
		for i = skip + 1, historyCount do
			local index = ((first + i - 2) % historyCapacity) + 1
			local sample = historyBuffer[index]
			if sample and sample.tick > afterTick then
				table.insert(chronological, table.clone(sample))
				if #chronological >= limit then
					break
				end
			end
		end
		local eventCopies = {}
		for _, event in events do
			table.insert(eventCopies, table.clone(event))
		end
		return {
			current = current,
			metrics = table.clone(metrics),
			events = eventCopies,
			history = chronological,
			recording = recording,
		}
	end

	-- Stadium sounds come only from interactions the authoritative simulation confirmed.
	local function publishAll(audioEvents)
		for _, audioEvent in ipairs(audioEvents) do
			if debugEnabled then
				logEvent(audioEvent.kind, table.clone(audioEvent), audioEvent.tick)
			end
			publishStadiumEvent(audioEvent.kind, audioEvent, audioEvent.tick)
		end
	end
	local function awardMatchMoney(result)
		local round = result.round or (localMatch and localMatch.round or 0)
		-- The default session keeps its historic transaction ids; every other session adds its own id
		-- so two matches that reach the same match number can never collide in the wallet ledger.
		local transactionId = isPrimary
			and string.format("%s:%d:%d", serverSessionId, matchId, round)
			or string.format("%s:%s:%d:%d", serverSessionId, sessionId, matchId, round)
		if session._paidTransactions[transactionId] then
			return
		end
		session._paidTransactions[transactionId] = true

		-- Stat ratings: the match as numbers, once per match (the transaction guard above). The hook runs in
		-- its own thread and can never break the end of the match.
		if hooks.applyRatings then
			local inputs = matchPerformance:RatingInputs()
			local ok, failure = pcall(hooks.applyRatings, inputs)
			if not ok then
				warn("Stat ratings hook failed: " .. tostring(failure))
			end
		end

		if profileTracker and hooks.applyProfile then
			local ok, failure = pcall(hooks.applyProfile, profileTracker:finish())
			if not ok then
				warn("Profile maps hook failed: " .. tostring(failure))
			end
		end

		local standings = matchPerformance:Snapshot().players
		local topRecord = standings[1]
		local mvpUserId = topRecord and not topRecord.isBot and topRecord.userId or nil
		for _, record in ipairs(standings) do
			if not record.isBot and type(record.userId) == "number" then
				local reward = MatchPerformance.CalculateMoney(record, {
					won = matchState.winner ~= nil and record.team == matchState.winner,
					isMvp = record.userId == mvpUserId,
				})
				if hooks.awardWallet then
					hooks.awardWallet(record.userId, reward, transactionId)
				end
				if hooks.countCardMatch and record.playedFullMatch == true then
					hooks.countCardMatch(record.userId, transactionId)
				end
			end
		end
	end
	session._paidTransactions = {}

	-- A goal worth showing: hold the match in its goal pause long enough for the replay and tell every client
	-- which ticks to play back. Clients keep the authoritative path themselves, so no motion data is sent here.
	local GRADE_TITLES = { epico = "Gol de gran factura", bueno = "Gol destacado" }
	function session.announceReplay(verdict)
		if not (ReplayDirector and verdict.highlight and localMatch and matchState and matchState.phase == "goalPause") then
			return
		end
		local window = verdict.window or {}
		local goalTick = window.goalTick
		if type(goalTick) ~= "number" then
			return
		end
		session.replayHistory = session.replayHistory or { count = 0 }
		if not ReplayDirector.mayReplay(session.replayHistory, goalTick) then
			return
		end
		session.replayHistory.count += 1
		session.replayHistory.lastTick = goalTick
		session.replaySkip = ReplayDirector.newSkip()
		local startTick, endTick = ReplayDirector.clipTicks(window, goalTick)
		local hold = ReplayDirector.holdTicks(startTick, goalTick, endTick)
		matchState.remainingTicks += hold
		local labels = {}
		for _, tag in ipairs(verdict.tags or {}) do
			local text = MatchGoalQuality and MatchGoalQuality.TagLabels and MatchGoalQuality.TagLabels[tag]
			if text and #labels < 3 then
				table.insert(labels, text)
			end
		end
		local function nameOf(slot)
			if type(slot) ~= "number" then
				return nil
			end
			if slotBotIds[slot] then
				return "BOT"
			end
			local userId = slotUserIds[slot]
			local member = userId and participants[userId]
			return member and member.DisplayName or nil
		end
		local details = verdict.details or {}
		local scorer = nameOf(details.scorerSlot)
		local assist = nameOf(details.assistSlot)
		if assist == scorer then
			assist = nil
		end
		publishStadiumEvent("goalReplay", {
			scorer = scorer, assist = assist,
			startTick = startTick, goalTick = goalTick, endTick = endTick, holdTicks = hold,
			grade = verdict.grade, score = verdict.score,
			title = GRADE_TITLES[verdict.grade] or "Gol destacado", detail = table.concat(labels, " · "),
			team = verdict.team,
		}, goalTick)
	end

	local function publishMatchAudio(result)
		for _, ruleEvent in ipairs(result.ruleEvents or {}) do
			if ruleEvent.kind == "matchStarted" then
				session.replayHistory = { count = 0 }
				session.replaySkip = nil
				matchPerformance:Reset(buildPerformanceRoster())
				if profileTracker then profileTracker:reset() end
				publishStadiumEvent("performanceReset", matchPerformance:Snapshot(), ruleEvent.tick)
				-- A new match: a new pitch. This is cosmetic only.
				rollMap(ruleEvent.tick)
			end
		end
		if profileTracker then
			profileTracker:observe(result, state, function(slot)
				return slotBotIds[slot] == nil and slotUserIds[slot] or nil
			end)
		end
		for _, award in ipairs(matchPerformance:Observe(result, state)) do
			publishStadiumEvent("performanceAward", award, award.tick)
		end
		if goalQualityJudge then
			local judged, verdicts = pcall(function()
				return goalQualityJudge:Observe(result, state)
			end)
			if judged then
				for _, verdict in ipairs(verdicts) do
					session.lastGoalQuality = verdict
					session.announceReplay(verdict)
					if hooks.goalQuality then
						pcall(hooks.goalQuality, verdict)
					end
				end
			else
				warn("Simple Soccer goal quality failed: " .. tostring(verdicts))
			end
		end
		local ball = state.ball
		for _, event in ipairs(result.physicsEvents) do
			if event.kind == "kick" and event.targetId == "ball" then
				local shooter = state.players[event.playerId]
				publishAll(matchAudioEvents:ObserveBallKick(ball, shooter, state.tick))
				publishAll(matchAudioEvents:ObserveKick(ball, shooter, state.tick))
			elseif event.kind == "discContact" then
				local playerId
				if event.discA == "ball" and type(event.discB) == "number" then
					playerId = event.discB
				elseif event.discB == "ball" and type(event.discA) == "number" then
					playerId = event.discA
				end
				if playerId then
					publishAll(matchAudioEvents:ObserveBallContact(ball, state.players[playerId], event, state.tick))
				end
			end
		end
		local matchFinished = false
		for _, event in ipairs(result.ruleEvents) do
			if debugEnabled then
				logEvent(event.kind, table.clone(event), event.tick)
			end
			if event.kind == "matchFinished" then
				matchFinished = true
			end
			if SOUND_RULE_EVENTS[event.kind] then
				publishStadiumEvent(event.kind, event, event.tick)
			end
		end
		if matchFinished then
			awardMatchMoney(result)
		end
		publishAll(matchAudioEvents:Step(ball, result.phase, state.tick))
	end

	-- Laboratory counters and event log for the 4v4 core. Never runs on a normal server.
	local function recordCoreDiagnostics(result)
		local p, b = state.player, state.ball
		local coreInputs, kickAttempts = result.inputs, {}
		for slot = 1, StadiumProfile2D.PlayerCount do
			local input = coreInputs[slot] or {}
			if input.kick and not lastCoreKickInputs[slot] then
				table.insert(kickAttempts, slot)
			end
			lastCoreKickInputs[slot] = input.kick == true
		end
		local coreEvents, coreSubsteps = result.physicsEvents, result.substeps
		local stepInfo = {
			substeps = coreSubsteps,
			ballWallBounces = 0,
			playerWallBounces = 0,
			playerBallContacts = 0,
			lastPlayerBallContact = nil,
		}
		local acceptedKicks, currentTouches, contactsByPlayer = {}, {}, {}
		for _, event in ipairs(coreEvents) do
			if event.kind == "kick" then
				acceptedKicks[event.playerId] = true
				metrics.successfulKicks += 1
				metrics.lastKickSuccessTick = state.tick
				logEvent("kickApplied", {
					playerId = event.playerId,
					targetId = event.targetId,
					normalX = event.normalX,
					normalY = event.normalY,
				}, state.tick)
			elseif event.kind == "boundaryContact" then
				local count = event.count or 1
				if event.discId == "ball" then
					stepInfo.ballWallBounces += count
				elseif type(event.discId) == "number" then
					stepInfo.playerWallBounces += count
				end
			elseif
				event.kind == "planeContact"
				or event.kind == "segmentContact"
				or event.kind == "vertexContact"
			then
				if event.discId == "ball" then
					stepInfo.ballWallBounces += 1
				elseif type(event.discId) == "number" then
					stepInfo.playerWallBounces += 1
				end
			elseif event.kind == "discContact" then
				local playerId
				if event.discA == "ball" and type(event.discB) == "number" then
					playerId = event.discB
				elseif event.discB == "ball" and type(event.discA) == "number" then
					playerId = event.discA
				end
				if playerId then
					stepInfo.playerBallContacts += 1
					local nx, ny = event.normalX, event.normalY
					if event.discA == "ball" then
						nx, ny = -nx, -ny
					end
					local contact = {
						playerId = playerId,
						normalX = nx,
						normalY = ny,
						penetration = event.penetration,
						normalSpeedBefore = event.normalSpeedBefore,
						impulse = event.impulse,
					}
					stepInfo.lastPlayerBallContact = contact
					contactsByPlayer[playerId] = contact
					currentTouches[playerId] = true
				elseif type(event.discA) == "number" and type(event.discB) == "number" then
					metrics.playerContacts += 1
					metrics.lastPlayerContactTick = state.tick
					metrics.maxPlayerPenetration = math.max(metrics.maxPlayerPenetration, event.penetration or 0)
					metrics.lastPlayerImpulse = event.impulse or 0
					logEvent("playerPlayerContact", {
						playerA = event.discA,
						playerB = event.discB,
						normalX = event.normalX,
						normalY = event.normalY,
						penetration = event.penetration,
						normalSpeedBefore = event.normalSpeedBefore,
						impulse = event.impulse,
					}, state.tick)
				end
			end
		end
		metrics.kickAttempts += #kickAttempts
		for _, slot in ipairs(kickAttempts) do
			local accepted = acceptedKicks[slot] == true
			local actor = state.players[slot]
			local separation = math.sqrt((actor.x - b.x) ^ 2 + (actor.y - b.y) ^ 2)
			logEvent("kickAttempt", {
				playerId = slot,
				accepted = accepted,
				separation = separation,
				playerX = actor.x,
				playerY = actor.y,
				ballX = b.x,
				ballY = b.y,
			}, state.tick)
		end
		for slot, actor in ipairs(state.players) do
			local dx, dy = actor.x - b.x, actor.y - b.y
			local touching = math.sqrt(dx * dx + dy * dy) <= actor.radius + b.radius + 0.02
			if currentTouches[slot] and not touchingCoreBall[slot] then
				metrics.ballContacts += 1
				local contact = contactsByPlayer[slot] or {}
				logEvent("playerBallContact", {
					playerId = slot,
					separation = actor.radius + b.radius - (contact.penetration or 0),
					normalX = contact.normalX,
					normalY = contact.normalY,
					normalSpeedBefore = contact.normalSpeedBefore,
					impulse = contact.impulse,
					playerX = actor.x,
					playerY = actor.y,
					ballX = b.x,
					ballY = b.y,
				}, state.tick)
			end
			touchingCoreBall[slot] = touching
		end
		if result.roundChanged or result.phase == "goalPause" then
			touchingCoreBall = {}
			touchingBall = false
			lastCoreKickInputs = {}
		end
		metrics.lastCollisionSubsteps = stepInfo.substeps
		metrics.maxCollisionSubsteps = math.max(metrics.maxCollisionSubsteps, stepInfo.substeps)
		if stepInfo.ballWallBounces > 0 then
			metrics.ballWallBounces += stepInfo.ballWallBounces
			logEvent("ballBoundaryBounce", {
				count = stepInfo.ballWallBounces,
				x = b.x,
				y = b.y,
				vx = b.vx,
				vy = b.vy,
				substeps = stepInfo.substeps,
			}, state.tick)
		end
		if stepInfo.playerWallBounces > 0 then
			metrics.playerWallBounces += stepInfo.playerWallBounces
			logEvent("playerBoundaryBounce", {
				count = stepInfo.playerWallBounces,
				x = p.x,
				y = p.y,
				vx = p.vx,
				vy = p.vy,
				substeps = stepInfo.substeps,
			}, state.tick)
		end
		local separation = math.sqrt((p.x - b.x) ^ 2 + (p.y - b.y) ^ 2)
		touchingBall = separation <= p.radius + b.radius + 0.02
		return stepInfo
	end

	-- With nobody on the pitch the match is rewound once and then left alone.
	local idle = true
	-- Advance this session by one frame. The manager calls it once per Heartbeat for every session.
	function session:Step(dt)
		if destroyed then
			return
		end
		if not debugEnabled and next(participants) == nil and next(spectators) == nil and next(reserved) == nil then
			if not idle then
				idle = true
				newState(false, false, false, true)
			end
			accumulator = 0
			return
		end
		idle = false
		local publishState
		accumulator += dt
		local iterations = 0
		while accumulator >= stepDt and iterations < 8 do
			local p, p2, b = state.player, state.player2, state.ball
			local pairResolution = nil
			local crowdResiduals = nil
			local physicsStepInfo = nil

			if pairMode then
				local _, resolution = Physics2D.stepPlayerPair(state)
				pairResolution = resolution
				local separation = math.sqrt((p.x - p2.x) ^ 2 + (p.y - p2.y) ^ 2)
				local nowTouching = separation <= p.radius + p2.radius + 0.02
				if resolution then
					metrics.maxPlayerPenetration = math.max(metrics.maxPlayerPenetration, resolution.penetration)
					metrics.maxPlayerCorrection =
						math.max(metrics.maxPlayerCorrection, resolution.correctionA + resolution.correctionB)
					if resolution and not touchingPlayers and (nowTouching or resolution.swept == true) then
						metrics.playerContacts += 1
						metrics.lastPlayerContactTick = state.tick
						metrics.lastPlayerImpulse = resolution.impulse
						logEvent("playerPlayerContact", {
							separation = resolution.swept and (p.radius + p2.radius - resolution.penetration) or separation,
							postStepSeparation = separation,
							penetration = resolution.penetration,
							correctionA = resolution.correctionA,
							correctionB = resolution.correctionB,
							normalX = resolution.normalX,
							normalY = resolution.normalY,
							normalSpeedBefore = resolution.normalSpeedBefore,
							impulse = resolution.impulse,
							swept = resolution.swept == true,
							impactFraction = resolution.impactFraction,
							p1x = p.x,
							p1y = p.y,
							p1vx = p.vx,
							p1vy = p.vy,
							p2x = p2.x,
							p2y = p2.y,
							p2vx = p2.vx,
							p2vy = p2.vy,
						}, state.tick)
					end
				end
				touchingPlayers = nowTouching
			elseif crowdMode then
				local _, impacts, residuals, maxResidual, iterationsUsed =
					Physics2D.stepThreeBody(state, Physics2D.Config.collisionIterations)
				crowdResiduals = residuals
				metrics.crowdLastSolverIterations = iterationsUsed
				metrics.crowdMaxSolverIterations = math.max(metrics.crowdMaxSolverIterations, iterationsUsed)
				local pairDefinitions = {
					{ key = "player1-player2", a = p, b = p2, metric = "crowdContactsP1P2" },
					{ key = "player1-ball", a = p, b = b, metric = "crowdContactsP1Ball" },
					{ key = "player2-ball", a = p2, b = b, metric = "crowdContactsP2Ball" },
				}
				for _, definition in pairDefinitions do
					local dx, dy = definition.a.x - definition.b.x, definition.a.y - definition.b.y
					local separation = math.sqrt(dx * dx + dy * dy)
					local isTouching = separation <= definition.a.radius + definition.b.radius + 0.02
					local impact = impacts[definition.key]
					if impact then
						metrics.crowdPeakPenetration = math.max(metrics.crowdPeakPenetration, impact.maxPenetration)
					end
					if isTouching and not touchingCrowdPairs[definition.key] then
						metrics.crowdContacts += 1
						metrics[definition.metric] += 1
						logEvent("threeDiscContact", {
							pair = definition.key,
							separation = separation,
							penetration = impact and impact.maxPenetration or 0,
							correctionA = impact and impact.correctionA or 0,
							correctionB = impact and impact.correctionB or 0,
							normalX = impact and impact.normalX or 0,
							normalY = impact and impact.normalY or 0,
							normalSpeedBefore = impact and impact.normalSpeedBefore or 0,
							impulseTotal = impact and impact.impulseTotal or 0,
							peakImpulseIncrement = impact and impact.peakImpulseIncrement or 0,
							lastImpulse = impact and impact.lastImpulse or 0,
							resolutionCount = impact and impact.resolutionCount or 0,
							residualPenetration = residuals[definition.key] or 0,
							p1x = p.x,
							p1y = p.y,
							p1vx = p.vx,
							p1vy = p.vy,
							p2x = p2.x,
							p2y = p2.y,
							p2vx = p2.vx,
							p2vy = p2.vy,
							ballX = b.x,
							ballY = b.y,
							ballVx = b.vx,
							ballVy = b.vy,
						}, state.tick)
					end
					touchingCrowdPairs[definition.key] = isTouching
				end
				metrics.crowdLastResidualPenetration = maxResidual
				metrics.crowdWorstResidualPenetration = math.max(metrics.crowdWorstResidualPenetration, maxResidual)
				touchingPlayers = touchingCrowdPairs["player1-player2"] == true
			elseif state.coreWorld then
				network:epoch(matchId, localMatch.round, state.tick)
				currentInputs = network:consume(state.tick + 1)
				local botInputs = botController:Step(state, state.tick + 1, localMatch.match, botInputsBuffer)
				for slot, input in pairs(botInputs) do currentInputs[slot] = input end
				if speedRunRemaining > 0 then
					currentInputs[1] = { x = 1, y = 0, kick = false }
				end
				currentInput = currentInputs[1]
				local wasIntermission = matchState.phase == "finished"
				local result = localMatch:step(currentInputs)
				syncFreeKick()
				announceGoalEffect()
				local isIntermission = result.phase == "finished"
				if wasIntermission ~= isIntermission then
					for _, participant in pairs(participants) do
						participant:SetAttribute("SimpleSoccerInMatch", not isIntermission)
					end
				end
				for slot, input in pairs(result.inputs) do
					lastAppliedMasks[slot] = NetCodec.mask(input.x, input.y, input.kick)
				end
				network:epoch(matchId, localMatch.round, state.tick)
				syncBreakawayAssistState()
				publishMatchAudio(result)
				local restarted = false
				for _, ruleEvent in ipairs(result.ruleEvents or {}) do
					if ruleEvent.kind == "matchFinished" then
						lobbyReturnAt = state.tick + LOBBY_RETURN_TICKS
						lobbyReturnResult = {
							winner = ruleEvent.winner,
							draw = ruleEvent.draw,
							red = state.score.red,
							blue = state.score.blue,
						}
					elseif ruleEvent.kind == "matchStarted" then
						restarted = true
					end
				end
				if lobbyReturnAt and (state.tick >= lobbyReturnAt or restarted) then
					lobbyReturnAt = nil
					sendHumansToLobby(lobbyReturnResult)
					-- Tell the owner of the session (the room layer) that this match is over, once,
					-- after the members were sent back to the menu.
					if hooks.onMatchFinished then
						local finished = lobbyReturnResult
						task.spawn(function()
							local ok, failure = pcall(hooks.onMatchFinished, session, finished)
							if not ok then
								warn("Simple Soccer onMatchFinished failed: " .. tostring(failure))
							end
						end)
					end
				end
				if debugEnabled then
					physicsStepInfo = recordCoreDiagnostics(result)
				end
				if speedRunRemaining > 0 then
					speedRunRemaining -= 1
					if speedRunRemaining == 0 then
						currentInput = { x = 0, y = 0, kick = false }
						currentInputs[1] = currentInput
						logEvent(
							"speedRunFinished",
							{ ticks = 120, playerX = p.x, playerVx = p.vx, playerSpeed = speed(p) },
							state.tick
						)
					end
				end
			else
				if currentInput.kick and not lastKick then
					metrics.kickAttempts += 1
					local dx, dy = b.x - p.x, b.y - p.y
					local separation = math.sqrt(dx * dx + dy * dy)
					local accepted = Physics2D.tryKick(state, facingX, facingY)
					if accepted then
						metrics.successfulKicks += 1
						metrics.lastKickSuccessTick = state.tick + 1
					end
					logEvent("kickAttempt", {
						accepted = accepted,
						separation = separation,
						playerX = p.x,
						playerY = p.y,
						ballX = b.x,
						ballY = b.y,
					})
				end
				lastKick = currentInput.kick
				local _, stepInfo = Physics2D.step(state, currentInput)
				physicsStepInfo = stepInfo
				if speedRunRemaining > 0 then
					speedRunRemaining -= 1
					if speedRunRemaining == 0 then
						currentInput = { x = 0, y = 0, kick = false }
						currentInputs[1] = currentInput
						logEvent(
							"speedRunFinished",
							{ ticks = 120, playerX = p.x, playerVx = p.vx, playerSpeed = speed(p) },
							state.tick
						)
					end
				end
				metrics.lastCollisionSubsteps = stepInfo.substeps
				metrics.maxCollisionSubsteps = math.max(metrics.maxCollisionSubsteps, stepInfo.substeps)
				if stepInfo.ballWallBounces > 0 then
					metrics.ballWallBounces += stepInfo.ballWallBounces
					logEvent("ballBoundaryBounce", {
						count = stepInfo.ballWallBounces,
						x = b.x,
						y = b.y,
						vx = b.vx,
						vy = b.vy,
						substeps = stepInfo.substeps,
					}, state.tick)
				end
				if stepInfo.playerWallBounces > 0 then
					metrics.playerWallBounces += stepInfo.playerWallBounces
					logEvent("playerBoundaryBounce", {
						count = stepInfo.playerWallBounces,
						x = p.x,
						y = p.y,
						vx = p.vx,
						vy = p.vy,
						substeps = stepInfo.substeps,
					}, state.tick)
				end
				local separation = math.sqrt((p.x - b.x) ^ 2 + (p.y - b.y) ^ 2)
				local nowTouching = separation <= p.radius + b.radius + 0.02
				if stepInfo.playerBallContacts > 0 and not touchingBall then
					metrics.ballContacts += 1
					local contact = stepInfo.lastPlayerBallContact or {}
					logEvent("playerBallContact", {
						separation = p.radius + b.radius - (contact.penetration or 0),
						postStepSeparation = separation,
						contactsThisTick = stepInfo.playerBallContacts,
						substep = contact.substep,
						substeps = stepInfo.substeps,
						normalX = contact.normalX,
						normalY = contact.normalY,
						normalSpeedBefore = contact.normalSpeedBefore,
						impulse = contact.impulse,
						penetration = contact.penetration,
						playerX = p.x,
						playerY = p.y,
						ballX = b.x,
						ballY = b.y,
					}, state.tick)
				end
				touchingBall = nowTouching
			end

			accumulator -= stepDt
			iterations += 1
			local current = recording and snapshot() or nil
			publishState = current
			if recording then
				historyBuffer[historyWrite] = {
					tick = current.tick,
					gameTime = current.gameTime,
					pairMode = pairMode,
					crowdMode = crowdMode,
					inputX = current.input.x,
					inputY = current.input.y,
					kick = current.input.kick,
					playerX = p.x,
					playerY = p.y,
					playerVx = p.vx,
					playerVy = p.vy,
					playerSpeed = current.player.speed,
					player2X = p2.x,
					player2Y = p2.y,
					player2Vx = p2.vx,
					player2Vy = p2.vy,
					player2Speed = current.player2.speed,
					players = current.players,
					ballX = b.x,
					ballY = b.y,
					ballVx = b.vx,
					ballVy = b.vy,
					ballSpeed = current.ball.speed,
					separation = current.separation,
					playerSeparation = current.playerSeparation,
					player2BallSeparation = current.player2BallSeparation,
					pairPenetration = pairResolution and pairResolution.penetration or 0,
					crowdContacts = metrics.crowdContacts,
					crowdResidual = metrics.crowdLastResidualPenetration,
					solverIterations = metrics.crowdLastSolverIterations,
					physicsSubsteps = physicsStepInfo and physicsStepInfo.substeps or 0,
					residualP1P2 = crowdResiduals and crowdResiduals["player1-player2"] or 0,
					residualP1Ball = crowdResiduals and crowdResiduals["player1-ball"] or 0,
					residualP2Ball = crowdResiduals and crowdResiduals["player2-ball"] or 0,
					pairNormalX = pairResolution and pairResolution.normalX or 0,
					pairNormalY = pairResolution and pairResolution.normalY or 0,
					pairImpulse = pairResolution and pairResolution.impulse or 0,
					touchingBall = current.touchingBall,
					touchingPlayers = current.touchingPlayers,
				}
				historyWrite = (historyWrite % historyCapacity) + 1
				historyCount = math.min(historyCapacity, historyCount + 1)
			end
		end
		-- Eight ticks is the catch-up budget. If the server is still behind after using it
		-- (overload or a long stall), drop the backlog instead of carrying it forever.
		if iterations >= 8 and accumulator >= stepDt then
			accumulator = 0
		end
		-- The compact 4v4 state is sent every 60 Hz simulation tick; clients interpolate it at render rate.
		if iterations > 0 and (not state.coreWorld or state.tick - network.lastStateTick >= 1) then
			local current = publishState or snapshot()
			network:publish(current, function(s)
				sendToMatch(snapshotRemote, s)
			end, function(b)
				sendToMatch(stateStream, b)
			end)
		end
	end

	-- Public API ----------------------------------------------------------------------------------

	function session:SetController(player)
		-- Joining the Roblox server opens the menu; it does not consume a 4v4 slot.
		-- The actual roster allocation happens only after the player presses Jugar.
		if controlledPlayer == nil then
			controlledPlayer = player
		end
	end

	function session:ReceiveInput(player, x, y, kick)
		if destroyed then
			return
		end
		receiveInput(player, x, y, kick)
	end

	-- Spectators see this session's traffic only. They are not members: input from them is dropped
	-- because routing is by membership, and they cannot take a seat while they only watch.
	function session:AddSpectator(player)
		if destroyed or participants[player.UserId] then
			return false
		end
		spectators[player.UserId] = player
		player:SetAttribute("SimpleSoccerWatchingMatch", true)
		local ok, s = pcall(snapshot)
		if ok then
			s.resync = true
			pcall(function()
				snapshotRemote:FireClient(player, s)
			end)
		end
		pcall(sendStadiumSync, player)
		return true
	end

	function session:RemoveSpectator(player)
		local wasSpectating = spectators[player.UserId] ~= nil
		spectators[player.UserId] = nil
		if wasSpectating and player.Parent then
			player:SetAttribute("SimpleSoccerWatchingMatch", nil)
		end
	end

	function session:IsSpectator(player)
		return spectators[player.UserId] ~= nil
	end

	function session:Spectators()
		local list = {}
		for _, player in pairs(spectators) do
			table.insert(list, player)
		end
		return list
	end

	function session:SpectatorCount()
		local count = 0
		for _ in pairs(spectators) do
			count += 1
		end
		return count
	end

	function session:IsMember(player)
		return participants[player.UserId] ~= nil
	end

	function session:LeavePlayer(player)
		local userId = player.UserId
		if destroyed or participants[userId] == nil then return false, "not-in-match" end
		reserved[userId] = nil
		controlRequests[userId] = nil
		adminCommandTicks[userId] = nil
		teamPreferences[userId] = nil
		releaseMatchSlot(player)
		if player.Parent then
			player:SetAttribute("SimpleSoccerInMatch", nil)
			player:SetAttribute("SimpleSoccerWatchingMatch", nil)
		end
		reconcileBots()
		return true
	end

	function session:SlotOf(player)
		return playerUserSlots[player.UserId]
	end

	-- "red" / "blue" for the seat this player holds right now, nil when they hold none.
	function session:TeamOf(player)
		local slot = playerUserSlots[player.UserId]
		if not slot then
			return nil
		end
		return slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"
	end

	function session:MatchId()
		return matchId
	end

	-- Keeps the seat this player holds right now, to be taken back with a normal join. Call it
	-- before the seat is released. Returns false when there is no seat or the match is over.
	function session:ReserveSeat(player)
		local slot = playerUserSlots[player.UserId]
		if destroyed or not slot or matchState.phase == "finished" then
			return false
		end
		reserved[player.UserId] = { slot = slot, team = self:TeamOf(player), matchId = matchId }
		return true
	end

	function session:HasReservation(userId)
		local seat = reserved[userId]
		return seat ~= nil and seat.matchId == matchId
	end

	function session:ReleaseReservation(userId)
		reserved[userId] = nil
	end

	function session:ParticipantCount()
		local count = 0
		for _ in pairs(participants) do
			count += 1
		end
		return count
	end

	-- A human asks to skip the goal replay. The film is cut for everyone once most of the humans ask.
	function session:VoteReplaySkip(player)
		local skip = session.replaySkip
		if not skip or destroyed or participants[player.UserId] == nil
			or not (matchState and matchState.phase == "goalPause") then
			return false
		end
		local ids = {}
		for _, member in pairs(participants) do
			table.insert(ids, member.UserId)
		end
		if not skip:vote(player.UserId, ids) then
			return false
		end
		session.replaySkip = nil
		matchState.remainingTicks = math.min(matchState.remainingTicks, ReplayDirector.SKIP_GRACE)
		publishStadiumEvent("goalReplaySkip", {}, state.tick)
		return true
	end

	function session:Members()
		local list = {}
		for _, player in pairs(participants) do
			table.insert(list, player)
		end
		return list
	end

	function session:Tick()
		return state.tick
	end

	-- Bot commands typed by an authorised admin (/fill, /bot, /nobot). The shell has already
	-- checked authorisation and parsed the message.
	function session:HandleAdmin(player, parsed)
		if destroyed or not state.coreWorld then
			return
		end
		local previous = adminCommandTicks[player.UserId]
		if previous and state.tick - previous < 15 then
			return
		end
		adminCommandTicks[player.UserId] = state.tick

		-- /nobot is independent of the admin's team slot.
		if parsed.action == "removeAll" then
			removeAllBots()
			return
		end

		if parsed.action == "freeKick" then
			local slot = playerUserSlots[player.UserId]
			if slot and localMatch and localMatch:startFreeKick(slot) then
				syncFreeKick()
			end
			return
		end

		local targetTeam = AdminCommandConfig.ResolveTargetTeam(
			parsed.team, playerUserSlots[player.UserId], StadiumProfile2D.PlayersPerTeam
		)
		if not targetTeam then
			return
		end

		if parsed.action == "fill" then
			fillTeamWithBots(targetTeam)
		elseif parsed.action == "add" then
			addBotsToTeam(targetTeam, parsed.count)
		end
	end

	-- A player left the server (or was removed from this session by the manager).
	function session:ForgetPlayer(player)
		spectators[player.UserId] = nil
		if player.Parent then player:SetAttribute("SimpleSoccerWatchingMatch", nil) end
		controlRequests[player.UserId] = nil
		adminCommandTicks[player.UserId] = nil
		teamPreferences[player.UserId] = nil
		releaseMatchSlot(player)
		if player == controlledPlayer then
			controlledPlayer = nil
			for _, candidate in ipairs(config.listPlayers and config.listPlayers() or {}) do
				if candidate ~= player then
					controlledPlayer = candidate
					break
				end
			end
			currentInput = { x = 0, y = 0, kick = false }
			if state.coreWorld then
				-- Removing the controller must not clear input owned by a different slot.
				currentInput = currentInputs[1] or currentInput
			else
				currentInputs[1] = currentInput
			end
			lastKick = false
			if state.players then
				local newSlot = controlledPlayer and playerUserSlots[controlledPlayer.UserId]
				if newSlot and state.players[newSlot] then
					state.players[newSlot].ownerUserId = controlledPlayer.UserId
				end
			elseif state.player then
				state.player.ownerUserId = controlledPlayer and controlledPlayer.UserId or nil
			end
		end
		if not destroyed then
			reconcileBots()
		end
	end

	function session:Snapshot()
		return snapshot()
	end

	-- Read-only summary for the public /score chat command (see UserCommandConfig). It exposes
	-- only information already visible on the HUD: phase, score and elapsed match clock.
	function session:ScoreSummary()
		local seconds = math.floor((localMatch and localMatch.elapsedTicks or 0) / Physics2D.Config.tickRate)
		return {
			phase = matchState.phase,
			red = state.score.red,
			blue = state.score.blue,
			seconds = seconds,
		}
	end

	-- Read-only view for tests and tooling: nothing in here may be used to drive the session.
	function session:Inspect()
		local roster = { humans = 0, bots = 0, red = 0, blue = 0 }
		for slot, userId in pairs(slotUserIds) do
			if userId ~= nil then
				roster[slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"] += 1
				if slotBotIds[slot] then roster.bots += 1 else roster.humans += 1 end
			end
		end
		return {
			id = sessionId,
			destroyed = destroyed,
			tick = state.tick,
			matchId = matchId,
			round = localMatch and localMatch.round or 0,
			phase = matchState.phase,
			score = { red = state.score.red, blue = state.score.blue },
			participants = session:ParticipantCount(),
			spectators = session:SpectatorCount(),
			roster = roster,
			state = state,
			localMatch = localMatch,
			theme = sessionTheme,
			map = currentMap,
		}
	end

	-- Ends the session: members are sent back to the menu, bots are dropped, and from here on every
	-- call is a no-op. Other sessions are never touched.
	function session:Destroy(reason)
		if destroyed then
			return
		end
		for userId, player in pairs(table.clone(participants)) do
			releaseMatchSlot(player)
			teamPreferences[userId] = nil
			if player.Parent then
				player:SetAttribute("SimpleSoccerInMatch", nil)
				player:SetAttribute("SimpleSoccerWatchingMatch", nil)
				controlRemote:FireClient(player, "matchLeft", { closed = true, reason = reason or "closed" })
			end
		end
		for userId, watcher in pairs(table.clone(spectators)) do
			spectators[userId] = nil
			if watcher.Parent then
				watcher:SetAttribute("SimpleSoccerWatchingMatch", nil)
				-- A watcher of a match that was played to the end also gets its result.
				local result = reason == "match-finished" and lobbyReturnResult or nil
				controlRemote:FireClient(watcher, "matchLeft", {
					closed = true,
					spectator = true,
					reason = reason or "closed",
					winner = result and result.winner or nil,
					draw = result and result.draw == true or nil,
					red = result and result.red or nil,
					blue = result and result.blue or nil,
				})
			end
		end
		destroyed = true
		table.clear(reserved)
		for slot in pairs(table.clone(slotBotIds)) do
			botController:RemoveBot(slot)
		end
		table.clear(slotBotIds)
		table.clear(slotUserIds)
		table.clear(controlRequests)
		publishTeamTheme()
		publishRoster()
	end

	return session
end

return MatchSession
