-- Coordinated, server-authoritative 4v4 bot AI.
-- One team plan is derived from each delayed observation so bots share a press,
-- defensive marks, support lanes and a dedicated goalkeeper instead of
-- independently chasing the same ball position.
local BotAI = {}
BotAI.__index = BotAI

local OBSERVATION_DELAY = 5 -- about 83 ms
local COMMAND_DELAY = 2     -- about 33 ms
local THINK_MIN = 4         -- next decision in 4-6 fixed ticks
local HISTORY = 20
local KICK_RETRY = 5
local KICK_HOLD_TICKS = 3

local TEAM_LANES = { -112, -38, 38, 112 }
local FIELD_X = 335
local FIELD_Y = 145
local PRESSURE_RADIUS = 190
local TEAMMATE_AVOID_RADIUS = 86
local CONTROL_RADIUS = 31
local POSSESSION_MEMORY_TICKS = 8
local POSSESSION_MEMORY_RADIUS = 42
local INTERCEPT_HORIZON = 48
local INTERCEPT_SAMPLE_STEP = 1
local KEEPER_BOX_DEPTH = 130
-- Anti-loop tuning. Roles and approach sides are sticky so two bots (or a bot and a rival)
-- cannot trade places every think, and a bot that makes no progress breaks the standoff.
local ROLE_HOLD_TICKS = 30      -- the presser keeps the role at least this long
local PRESS_SWITCH_MARGIN = 7   -- ...and then only changes for a clearly better runner
local ENGAGE_EXIT = 26          -- extra range before a bot gives up a duel it started
local SWING_EXIT_FORWARD = 14
local SWING_HOLD_TICKS = 45
local FRUSTRATION_TICKS = 30    -- chasing the ball this long without moving it = charge
local CHARGE_TICKS = 24
-- Waiting spots (progress along the attack axis, y) outside the 75-unit kickoff
-- circle for the side that does not take the kickoff.
local KICKOFF_SPOTS = { { -110, -72 }, { -110, 72 }, { -190, 0 }, { -245, 0 } }

-- The AI observes a delayed frame and its orders take additional ticks to reach physics.
local LAG_TICKS = OBSERVATION_DELAY + COMMAND_DELAY
local APPLIED_RING = 16 -- must be larger than LAG_TICKS
local JOCKEY_DISTANCE = 40
local SHOT_BLOCK_DEPTH = 230
local MARK_REASSIGN_TICKS = 45

-- Match the eight legal digital directions accepted by NetCodec from keyboard users.
local DIGITAL_INPUT = true
local DIGITAL_DEAD_ZONE = 0.15
local DIGITAL_THRESHOLD = 0.3827 -- sin(22.5 degrees), sector boundary for eight directions

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end


local function dist(x, y)
	return math.sqrt(x * x + y * y)
end

local function unit(x, y)
	local d = dist(x, y)
	if d < 1e-6 then
		return 0, 0
	end
	return x / d, y / d
end

-- Humans send eight digital directions. PhysicsCore normalises diagonals, so the
-- bot only has to select the same sectors and release input inside the dead zone.
local function digitalize(x, y)
	local magnitude = dist(x, y)
	if magnitude < DIGITAL_DEAD_ZONE then
		return 0, 0
	end
	local nx, ny = x / magnitude, y / magnitude
	return nx > DIGITAL_THRESHOLD and 1 or nx < -DIGITAL_THRESHOLD and -1 or 0,
		ny > DIGITAL_THRESHOLD and 1 or ny < -DIGITAL_THRESHOLD and -1 or 0
end

local function finalInput(x, y)
	if DIGITAL_INPUT then
		return digitalize(x, y)
	end
	return x, y
end

-- Dependencies are resolved only when a controller is built, so the module also
-- loads in a plain Luau process (unit tests) where neither `script` nor `game` exist.
local function loadSibling(name)
	local container = script ~= nil and script.Parent or nil
	if container == nil then
		return nil
	end
	local ok, module = pcall(function()
		return require(container:WaitForChild(name))
	end)
	return ok and module or nil
end

-- Reuse an expired history frame and all of its nested records. The bot controller
-- only reads the frame at tick - OBSERVATION_DELAY; frames older than HISTORY are
-- no longer eligible for a decision and can safely become the next capture target.
local function captureInto(out, state, tick, match)
	out = out or {}
	local players = out.players or {}
	local sourcePlayers = state.players or {}
	for slot = 1, #sourcePlayers do
		local p = sourcePlayers[slot]
		if p.enabled ~= false and p.ownerUserId ~= nil then
			local player = players[slot] or {}
			player.slot = slot
			player.team = p.team
			player.isBot = p.isBot == true
			player.x = p.x
			player.y = p.y
			player.vx = p.vx or 0
			player.vy = p.vy or 0
			player.radius = p.radius or 15
			player.kickArmed = p.kickArmed == true
			players[slot] = player
		else
			players[slot] = nil
		end
	end
	for slot in pairs(players) do
		if slot > #sourcePlayers then
			players[slot] = nil
		end
	end

	local b = state.ball
	local score = out.score or {}
	score.red = state.score.red or 0
	score.blue = state.score.blue or 0
	local ball = out.ball or {}
	ball.x = b.x
	ball.y = b.y
	ball.vx = b.vx or 0
	ball.vy = b.vy or 0
	ball.radius = b.radius or 10
	ball.enabled = b.enabled ~= false

	-- prepareFrame adds derived properties later. Clear them when recycling a processed frame.
	out.ballTrajectory = nil
	out.carrier = nil
	out.carrierDistance = nil
	out.possessionTeam = nil
	out.plans = nil
	out.tick = tick
	out.phase = match and match.phase or "playing"
	out.kickoffTeam = match and match.kickoffTeam
	out.score = score
	out.ball = ball
	out.players = players
	return out
end

local function closest(players, point, filter)
	local best, bestDistance
	for _, p in pairs(players) do
		if not filter or filter(p) then
			local d = dist(p.x - point.x, p.y - point.y)
			local better = bestDistance == nil or d < bestDistance - 1e-4
			local tied = bestDistance ~= nil and math.abs(d - bestDistance) <= 1e-4
			if better or (tied and p.slot < best.slot) then
				best, bestDistance = p, d
			end
		end
	end
	return best, bestDistance or math.huge
end

local function teamSlotIndex(slot)
	return ((slot - 1) % 4) + 1
end

-- deps (optional): { PhysicsCore2D = ..., ClassicStadium2D = ..., analyticTrajectory = true }.
-- Without them the sibling modules are loaded; if that is impossible (or analyticTrajectory is
-- set) free-ball forecasts use a light analytic model with the same walls and goal mouth.
function BotAI.new(profile, deps)
	assert(type(profile) == "table" and type(profile.Goals) == "table", "stadium profile required")
	deps = deps or {}
	local baseline = profile.PhysicsBaseline and profile.PhysicsBaseline.active or {}
	local playerPhysics = baseline.player or {}
	local ballPhysics = baseline.ball or {}
	local acceleration = playerPhysics.acceleration or 0.1
	local damping = playerPhysics.damping or 0.96
	local terminalSpeed = acceleration * damping / math.max(1e-4, 1 - damping)
	local bounds = profile.Bounds or {}

	local trajectoryWorld, trajectoryBall
	local PhysicsCore2D, ClassicStadium2D
	if not deps.analyticTrajectory then
		PhysicsCore2D = deps.PhysicsCore2D or loadSibling("PhysicsCore2D")
		ClassicStadium2D = deps.ClassicStadium2D or loadSibling("ClassicStadium2D")
	end
	if PhysicsCore2D and ClassicStadium2D then
		-- Build the same classic stadium around a ball-only world. Free-ball forecasts
		-- use the live solver, posts and static segments rather than guessed walls.
		trajectoryWorld = PhysicsCore2D.newWorld({
			tickRate = profile.Simulation and profile.Simulation.tickRate and profile.Simulation.tickRate.value or 60,
			fieldHalfWidth = bounds.halfWidth or 420,
			fieldHalfHeight = bounds.halfHeight or 200,
			useBounds = false,
			solverMode = "classicDiscrete",
		})
		trajectoryBall = PhysicsCore2D.addDisc(trajectoryWorld, {
			id = "ball",
			kind = "ball",
			radius = ballPhysics.radius or 10,
			invMass = ballPhysics.invMass == nil and 1 or ballPhysics.invMass,
			damping = ballPhysics.damping or 0.99,
			bCoef = ballPhysics.bounce or 0.5,
			kickable = true,
			traceMotion = true,
			collisionGroup = profile.CollisionGroups and profile.CollisionGroups.ball or 1,
		})
		ClassicStadium2D.install(PhysicsCore2D, trajectoryWorld)
	end

	return setmetatable({
		profile = profile,
		bots = {},
		history = {},
		nextTeamThink = 0,
		thinkSeed = 9176,
		possessionMemory = nil,
		teamState = { red = {}, blue = {} },
		playerAcceleration = acceleration,
		playerKickAcceleration = playerPhysics.kickAcceleration or acceleration,
		playerDamping = damping,
		playerHardMaxSpeed = playerPhysics.maxSpeed,
		playerMaxSpeed = playerPhysics.maxSpeed or terminalSpeed,
		playerBoundX = (bounds.halfWidth or 420) - (playerPhysics.radius or 15),
		playerBoundY = (bounds.halfHeight or 200) - (playerPhysics.radius or 15),
		physicsCore = PhysicsCore2D,
		trajectoryWorld = trajectoryWorld,
		trajectoryBall = trajectoryBall,
		trajectoryMode = trajectoryWorld and "engine" or "analytic",
	}, BotAI)
end

function BotAI:AddBot(slot, team, identity)
	local seed = math.abs(math.floor(identity or slot * 7919)) % 2147483646 + 1

	-- A replacement bot must not read a delayed snapshot of the human (or
	-- previous bot) that occupied this slot before the roster changed.
	for _, observation in pairs(self.history) do
		if observation.players then
			observation.players[slot] = nil
		end
	end
	if self.possessionMemory and self.possessionMemory.slot == slot then
		self.possessionMemory = nil
	end

	self.bots[slot] = {
		slot = slot,
		team = team,
		seed = seed,
		skill = 0.50,
		pressure = 0.25,
		nextKick = 0,
		pending = {},
		command = { x = 0, y = 0 },
		output = { x = 0, y = 0, kick = false },
		kickUntil = -1,
		applied = {},
		lastKickTick = -1000,
		lane = TEAM_LANES[teamSlotIndex(slot)],
		role = "support",
		attackIntent = nil,
		attackIntentAt = nil,
		attackIntentUntil = 0,
		attackSample = nil,
		attackStuckSamples = 0,
		restTarget = nil,
		restUntil = 0,
	}
end

function BotAI:RemoveBot(slot)
	self.bots[slot] = nil
	for _, state in pairs(self.teamState) do
		if state.pressSlot == slot then
			state.pressSlot = nil
		end
	end
	for _, observation in pairs(self.history) do
		if observation.players then
			observation.players[slot] = nil
		end
	end
	if self.possessionMemory and self.possessionMemory.slot == slot then
		self.possessionMemory = nil
	end
end

function BotAI:Reset()
	table.clear(self.bots)
	table.clear(self.history)
	self.nextTeamThink = 0
	self.thinkSeed = 9176
	self.possessionMemory = nil
	self.teamState = { red = {}, blue = {} }
end

function BotAI:random(bot)
	bot.seed = (bot.seed * 48271) % 2147483647
	return bot.seed / 2147483647
end

-- Small, bounded aiming error. Weaker moods (the bot is ahead or relaxed) miss by a
-- little more, but never enough to turn a shot at goal into a clear miss.
function BotAI:aimError(bot, scale)
	local base = (2.4 + (0.58 - bot.skill) * 48) * (scale or 1)
	local gap = bot.rivalGap or 200
	local heat = clamp((70 - gap) / 70, 0, 1)
	local amplitude = base * (1 + heat * 1.3)
	return (self:random(bot) - 0.5) * 2 * amplitude
end

-- Estimate player arrival using the same acceleration/damping model as the
-- match physics. The scalar projection includes momentum toward or away from
-- the target, so a nearby bot moving the wrong way is not treated as first.
function BotAI:estimateArrivalTicks(player, target)
	local dx, dy = target.x - player.x, target.y - player.y
	local contactRadius = (player.radius or 15) + (target.radius or 0)
	local distance = dist(dx, dy)
	if distance <= contactRadius + 1 then
		return 0
	end

	local ux, uy = dx / distance, dy / distance
	local vx, vy = player.vx or 0, player.vy or 0
	local travelledX, travelledY = 0, 0

	-- Project both velocity components. A player sliding sideways must spend
	-- time turning; scalar forward speed alone makes that player look too fast.
	for tick = 1, INTERCEPT_HORIZON do
		local acceleration = tick == 1 and player.kickArmed
			and self.playerKickAcceleration or self.playerAcceleration
		vx += ux * acceleration
		vy += uy * acceleration

		if self.playerHardMaxSpeed then
			local currentSpeed = dist(vx, vy)
			if currentSpeed > self.playerHardMaxSpeed then
				local scale = self.playerHardMaxSpeed / currentSpeed
				vx, vy = vx * scale, vy * scale
			end
		end

		-- Core moves with the accelerated velocity, then applies damping.
		travelledX += vx
		travelledY += vy
		vx *= self.playerDamping
		vy *= self.playerDamping

		if dist(dx - travelledX, dy - travelledY) <= contactRadius then
			return tick
		end
	end

	local remaining = math.max(0,
		dist(dx - travelledX, dy - travelledY) - contactRadius)
	return INTERCEPT_HORIZON + remaining / math.max(0.1, self.playerMaxSpeed)
end

-- Light forecast used when the physics core is unavailable (unit tests). Straight
-- flight with damping, the ball-area walls and the goal mouth; no posts.
function BotAI:analyticTrajectory(frame)
	local goals = self.profile.Goals
	local goalHalf = goals.halfHeight or 64
	local area = self.profile.PlayArea or { minX = -370, maxX = 370, minY = -170, maxY = 170 }
	local radius = frame.ball.radius or 10
	local x, y = frame.ball.x, frame.ball.y
	local vx, vy = frame.ball.vx or 0, frame.ball.vy or 0
	local path = { [0] = { x = x, y = y, radius = radius } }

	for tick = 1, INTERCEPT_HORIZON do
		local nx, ny = x + vx, y + vy
		local scored = false
		for _, lineX in ipairs({ goals.leftX, goals.rightX }) do
			local crossed = (x < lineX and nx >= lineX) or (x > lineX and nx <= lineX)
			if crossed and math.abs(nx - x) > 1e-9 then
				local alpha = (lineX - x) / (nx - x)
				if math.abs(y + (ny - y) * alpha) <= goalHalf then
					scored = true
				end
			end
		end

		if not scored then
			local minY, maxY = area.minY + radius, area.maxY - radius
			if ny < minY then
				ny = 2 * minY - ny
				vy = -vy * 0.8
			elseif ny > maxY then
				ny = 2 * maxY - ny
				vy = -vy * 0.8
			end
			local minX, maxX = area.minX + radius, area.maxX - radius
			if math.abs(ny) > goalHalf then
				if nx < minX then
					nx = 2 * minX - nx
					vx = -vx * 0.8
				elseif nx > maxX then
					nx = 2 * maxX - nx
					vx = -vx * 0.8
				end
			end
		end

		x, y = nx, ny
		vx, vy = vx * 0.99, vy * 0.99
		path[tick] = { x = x, y = y, radius = radius, scored = scored }
		if scored then
			break
		end
	end
	return path
end

-- Simulate a ball-only copy of the live classic world. This includes the real
-- stadium planes, posts, goal geometry and the same scoring-line coordinates.
-- Future player-vs-ball impacts remain unknowable without their future inputs.
-- Outside live play (kickoff, goal pause, intermission) nothing needs forecasting.
function BotAI:buildBallTrajectory(frame)
	if frame.phase ~= "playing" or frame.ball.enabled == false then
		return { [0] = { x = frame.ball.x, y = frame.ball.y, radius = frame.ball.radius } }
	end
	local world = self.trajectoryWorld
	if not world then
		return self:analyticTrajectory(frame)
	end

	local PhysicsCore2D = self.physicsCore
	local ball = self.trajectoryBall
	local goals = self.profile.Goals
	local goalHalf = goals.halfHeight or 64

	ball.x, ball.y = frame.ball.x, frame.ball.y
	ball.vx, ball.vy = frame.ball.vx or 0, frame.ball.vy or 0
	ball.enabled = frame.ball.enabled ~= false
	ball.kickHeld, ball.kickArmed, ball.kickCooldown = false, false, 0
	world.tick = frame.tick

	local path = {
		[0] = { x = ball.x, y = ball.y, radius = ball.radius },
	}
	-- A resting free ball (kickoff, dead ball) stays put: skip 48 engine steps for the whole path.
	if ball.vx * ball.vx + ball.vy * ball.vy < 1e-6 then
		for tick = 1, INTERCEPT_HORIZON do
			path[tick] = { x = ball.x, y = ball.y, radius = ball.radius, scored = false }
		end
		return path
	end
	for tick = 1, INTERCEPT_HORIZON do
		PhysicsCore2D.stepWorld(world, {})
		local point = { x = ball.x, y = ball.y, radius = ball.radius }
		local scored = false

		-- Use the same crossing interpolation as MatchRules2D.findGoalCrossing.
		for _, segment in ipairs(world.motionSegments) do
			if segment.discId == "ball" then
				local crossings = {
					{ x = goals.rightX, from = "left" },
					{ x = goals.leftX, from = "right" },
				}
				for _, crossing in ipairs(crossings) do
					local crossed = crossing.from == "left"
						and segment.x0 < crossing.x and segment.x1 >= crossing.x
						or crossing.from == "right"
						and segment.x0 > crossing.x and segment.x1 <= crossing.x
					if crossed then
						local dx = segment.x1 - segment.x0
						if math.abs(dx) > 1e-12 then
							local alpha = (crossing.x - segment.x0) / dx
							local crossingY = segment.y0 + (segment.y1 - segment.y0) * alpha
							if math.abs(crossingY) <= goalHalf then
								scored = true
							end
						end
						break
					end
				end
				break
			end
		end

		point.scored = scored
		path[tick] = point
		if scored then
			break
		end
	end
	return path
end

-- Find the earliest reachable point on the predicted ball path. If the ball
-- is moving too quickly to catch, choose the sample with the smallest arrival
-- deficit instead of sending every bot toward its current coordinates.
function BotAI:findInterception(frame, player)
	local path = frame.ballTrajectory or { [0] = frame.ball }
	local bestPoint, bestTick, bestEta, bestScore
	local lastPoint = path[0] or frame.ball

	for sampleTick = INTERCEPT_SAMPLE_STEP, INTERCEPT_HORIZON, INTERCEPT_SAMPLE_STEP do
		local point = path[sampleTick]
		if point and not point.scored then
			lastPoint = point
			local eta = self:estimateArrivalTicks(player, point)
			local deficit = eta - sampleTick
			local score
			if deficit <= 2 then
				score = sampleTick + math.max(0, deficit) * 2
			else
				score = 1000 + deficit * 4 + sampleTick * 0.05
			end

			if bestScore == nil or score < bestScore then
				bestPoint, bestTick, bestEta, bestScore = point, sampleTick, eta, score
			end
		elseif point and point.scored then
			break
		end
	end

	return bestPoint or lastPoint, bestTick or 0, bestEta or self:estimateArrivalTicks(player, lastPoint)
end

-- Resolve possession once per shared observation. A very short grace period
-- prevents role flicker at the edge of contact, but does not call a ball 42
-- units away "controlled" for half a second.
function BotAI:prepareFrame(frame)
	frame.ballTrajectory = self:buildBallTrajectory(frame)
	local currentCarrier, currentDistance
	if frame.phase == "playing" then
		currentCarrier, currentDistance = closest(frame.players, frame.ball)
	else
		-- Do not carry possession across goal pauses, kickoffs or finished rounds.
		self.possessionMemory = nil
		currentDistance = math.huge
	end
	local memory = self.possessionMemory
	local remembered = memory and frame.players[memory.slot] or nil
	local rememberedDistance = remembered
		and dist(remembered.x - frame.ball.x, remembered.y - frame.ball.y)
		or math.huge
	local memoryAge = memory and frame.tick - memory.tick or math.huge
	local separating = false

	if remembered and rememberedDistance > CONTROL_RADIUS - 2 and memoryAge >= 2 then
		local ux, uy = unit(frame.ball.x - remembered.x, frame.ball.y - remembered.y)
		local relativeAwaySpeed =
			((frame.ball.vx or 0) - (remembered.vx or 0)) * ux
			+ ((frame.ball.vy or 0) - (remembered.vy or 0)) * uy
		separating = relativeAwaySpeed > 1.2
	end

	local memoryValid = remembered ~= nil
		and memoryAge <= POSSESSION_MEMORY_TICKS
		and rememberedDistance <= POSSESSION_MEMORY_RADIUS
		and not separating
	local carrier = nil

	if currentCarrier and currentDistance <= CONTROL_RADIUS then
		if memoryValid and currentCarrier.slot ~= remembered.slot
			and currentDistance + 5 >= rememberedDistance then
			-- Keep possession stable only while the previous player is still
			-- moving with the ball. A separating ball releases that owner.
			carrier = remembered
		else
			carrier = currentCarrier
		end
	elseif memoryValid then
		carrier = remembered
	end

	if carrier then
		self.possessionMemory = {
			team = carrier.team,
			slot = carrier.slot,
			tick = frame.tick,
		}
	else
		self.possessionMemory = nil
	end

	frame.carrier = carrier
	frame.carrierDistance = carrier and dist(carrier.x - frame.ball.x, carrier.y - frame.ball.y) or currentDistance
	frame.possessionTeam = carrier and carrier.team or nil
	frame.plans = {
		red = self:teamPlan(frame, "red", 1),
		blue = self:teamPlan(frame, "blue", -1),
	}
end

-- Return one shared tactical plan for every bot on a team.
-- The last bot slot is the goalkeeper when at least two bots are available.
-- A single remaining bot is still allowed to press. The plan is the "radio":
-- who presses, who keeps goal, who marks whom and who is about to receive a pass.
function BotAI:teamPlan(frame, team, attack)
	local members, bots, humans, opponents = {}, {}, {}, {}
	for _, player in pairs(frame.players) do
		if player.team == team then
			table.insert(members, player)
			if player.isBot then
				table.insert(bots, player)
			else
				table.insert(humans, player)
			end
		else
			table.insert(opponents, player)
		end
	end

	table.sort(members, function(a, b) return a.slot < b.slot end)
	table.sort(bots, function(a, b) return a.slot < b.slot end)
	table.sort(opponents, function(a, b)
		local aProgress, bProgress = a.x * attack, b.x * attack
		if math.abs(aProgress - bProgress) > 1e-4 then
			return aProgress < bProgress
		end
		return a.slot < b.slot
	end)

	local keeperSlot = #bots >= 2 and bots[#bots].slot or nil
	local passReceiverSlot = nil
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local rivalHasBall = frame.possessionTeam ~= nil and frame.possessionTeam ~= team

	-- Keep the intended receiver active while a bot-to-bot pass is in flight.
	if frame.possessionTeam == nil or frame.possessionTeam == team then
		local ballSpeed = dist(frame.ball.vx or 0, frame.ball.vy or 0)
		if ballSpeed > 1.2 then
			for _, passer in ipairs(bots) do
				local passerState = self.bots[passer.slot]
				local intent = passerState and passerState.attackIntent
				local intentActive = intent and intent.kind == "pass"
					and frame.tick <= (passerState.attackIntentUntil or 0)
				local senderStillRelevant = not frame.carrier or frame.carrier.slot == passer.slot
				if intentActive and senderStillRelevant then
					local receiver = frame.players[intent.receiverSlot]
					if receiver and receiver.team == team and receiver.isBot
						and receiver.slot ~= keeperSlot
						and (not frame.carrier or receiver.slot ~= frame.carrier.slot) then
						local targetX = clamp(
							receiver.x + clamp((receiver.vx or 0) * 6, -22, 22),
							-self.playerBoundX, self.playerBoundX
						)
						local targetY = clamp(
							receiver.y + clamp((receiver.vy or 0) * 5, -18, 18),
							-self.playerBoundY, self.playerBoundY
						)
						local sourceX = intent.sourceX or frame.ball.x
						local sourceY = intent.sourceY or frame.ball.y
						local routeX, routeY = targetX - sourceX, targetY - sourceY
						local routeLength = dist(routeX, routeY)
						if routeLength > 1 then
							local ux, uy = routeX / routeLength, routeY / routeLength
							local travelledX, travelledY = frame.ball.x - sourceX, frame.ball.y - sourceY
							local travelled = travelledX * ux + travelledY * uy
							local laneError = math.abs(travelledX * uy - travelledY * ux)
							local along = (frame.ball.vx or 0) * ux + (frame.ball.vy or 0) * uy
							local across = math.abs((frame.ball.vx or 0) * uy - (frame.ball.vy or 0) * ux)
							if travelled > 6 and laneError <= 26
								and along > 1.0 and across <= math.max(1.2, along * 0.45) then
								passReceiverSlot = receiver.slot
								break
							end
						end
					end
				end
			end
		end
	end

	-- The keeper owns any loose or own ball inside the box when it can win the
	-- race; nobody else is sent into the same crowded corner.
	local keeperEngaged = false
	local sticky = self.teamState[team]
	local wasEngaged = sticky.keeperEngaged == true
	if keeperSlot and not rivalHasBall then
		local keeper = frame.players[keeperSlot]
		local ballDepth = (frame.ball.x - ownGoalX) * attack
		if keeper and ballDepth < KEEPER_BOX_DEPTH + (wasEngaged and 20 or 0)
			and math.abs(frame.ball.y) < 115 + (wasEngaged and 15 or 0) then
			local keeperGap = dist(keeper.x - frame.ball.x, keeper.y - frame.ball.y)
			local rivalGap = math.huge
			for _, opponent in ipairs(opponents) do
				rivalGap = math.min(rivalGap, dist(opponent.x - frame.ball.x, opponent.y - frame.ball.y))
			end
			keeperEngaged = keeperGap <= rivalGap + (wasEngaged and 25 or 10)
		end
	end
	sticky.keeperEngaged = keeperEngaged

	local pressCandidate, pressTarget, pressTick, pressEta
	local bestPressScore = math.huge

	-- Compare actual estimated arrival times at future ball positions rather
	-- than raw distance. Only one bot can own the press role.
	if frame.possessionTeam ~= team and not passReceiverSlot and not keeperEngaged then
		for _, player in ipairs(bots) do
			if player.slot ~= keeperSlot then
				local target, sampleTick, eta = self:findInterception(frame, player)
				local score = eta + sampleTick * 0.035
				if score < bestPressScore - 1e-4
					or (math.abs(score - bestPressScore) <= 1e-4
						and (not pressCandidate or player.slot < pressCandidate.slot)) then
					pressCandidate = player
					pressTarget = target
					pressTick = sampleTick
					pressEta = eta
					bestPressScore = score
				end
			end
		end
	end

	-- Sticky press: the current presser keeps the job for a while and is replaced only by a
	-- clearly faster teammate. Without this two similar runners swap press/cover every think,
	-- which looks like one bot walking up to the ball and away again.
	if pressCandidate and sticky.pressSlot and sticky.pressSlot ~= pressCandidate.slot then
		local incumbent
		for _, player in ipairs(bots) do
			if player.slot == sticky.pressSlot and player.slot ~= keeperSlot then
				incumbent = player
			end
		end
		if incumbent then
			local target, sampleTick, eta = self:findInterception(frame, incumbent)
			local score = eta + sampleTick * 0.035
			local margin = (frame.tick - (sticky.pressSince or -1000) < ROLE_HOLD_TICKS)
				and math.huge or PRESS_SWITCH_MARGIN
			if score <= bestPressScore + margin then
				pressCandidate, pressTarget, pressTick, pressEta = incumbent, target, sampleTick, eta
				bestPressScore = score
			end
		end
	end
	if pressCandidate then
		if sticky.pressSlot ~= pressCandidate.slot then
			sticky.pressSlot = pressCandidate.slot
			sticky.pressSince = frame.tick
		end
	else
		sticky.pressSlot = nil
	end

	-- Let a human take the interception when their estimated arrival is close
	-- to or faster than the bot's. A human already moving to the ball should
	-- not have a bot cut across their line.
	local humanHasPriority = false
	local humanPressSlot = nil
	local humanBestEta = math.huge
	local humanBestDistance = math.huge
	for _, human in ipairs(humans) do
		local _, _, eta = self:findInterception(frame, human)
		local initialDistance = dist(human.x - frame.ball.x, human.y - frame.ball.y)
		if eta < humanBestEta - 1e-4
			or (math.abs(eta - humanBestEta) <= 1e-4 and initialDistance < humanBestDistance) then
			humanBestDistance = initialDistance
			humanBestEta = eta
			humanPressSlot = human.slot
		end
	end

	if humanPressSlot and humanBestDistance <= PRESSURE_RADIUS + 25
		and (pressEta == nil or humanBestEta <= pressEta + (sticky.humanPriority and 14 or 6)) then
		humanHasPriority = true
	end
	sticky.humanPriority = humanHasPriority

	local pressSlot = nil
	if frame.possessionTeam ~= team and not humanHasPriority and pressCandidate then
		pressSlot = pressCandidate.slot
	end

	-- Mark the most goal-side opponents first. The rival carrier is never a mark:
	-- the presser already owns that duel, and two bots on one man leave another free.
	local markable = {}
	for _, opponent in ipairs(opponents) do
		if not (rivalHasBall and frame.carrier and opponent.slot == frame.carrier.slot) then
			table.insert(markable, opponent)
		end
	end
	local coverBots = {}
	for _, player in ipairs(bots) do
		if player.slot ~= keeperSlot and player.slot ~= pressSlot then
			table.insert(coverBots, player)
		end
	end

	local dangerous = {}
	for index = 1, math.min(#markable, #coverBots + 1) do
		dangerous[index] = markable[index]
	end
	local marks = self:assignMarks(sticky, coverBots, dangerous, frame.tick)

	local blockerSlot = nil
	if rivalHasBall and frame.carrier then
		local carrierDepth = (frame.carrier.x - ownGoalX) * attack
		if carrierDepth < SHOT_BLOCK_DEPTH then
			local bestGap = math.huge
			for _, player in ipairs(coverBots) do
				local gap = dist(player.x - ownGoalX, player.y)
				if gap < bestGap then
					bestGap, blockerSlot = gap, player.slot
				end
			end
		end
	end

	return {
		members = members,
		bots = bots,
		opponents = opponents,
		carrier = frame.carrier,
		carrierDistance = frame.carrierDistance,
		possessionTeam = frame.possessionTeam,
		keeperSlot = keeperSlot,
		keeperEngaged = keeperEngaged,
		pressSlot = pressSlot,
		pressTarget = pressTarget,
		pressTick = pressTick,
		pressEta = pressEta,
		passReceiverSlot = passReceiverSlot,
		humanHasPriority = humanHasPriority,
		humanPressSlot = humanPressSlot,
		marks = marks,
		blockerSlot = blockerSlot,
	}
end

function BotAI:assignMarks(sticky, coverBots, dangerous, tick)
	if tick - (sticky.marksSince or -1000) >= MARK_REASSIGN_TICKS then
		sticky.marks = nil
		sticky.marksSince = tick
	end
	local previous = sticky.marks or {}
	local marks, taken = {}, {}

	for _, player in ipairs(coverBots) do
		local keptSlot = previous[player.slot]
		if keptSlot then
			for _, opponent in ipairs(dangerous) do
				if opponent.slot == keptSlot and not taken[keptSlot] then
					marks[player.slot] = opponent
					taken[keptSlot] = true
					break
				end
			end
		end
	end

	-- Greedily assign the closest remaining bot/opponent pair.
	while true do
		local bestPlayer, bestOpponent, bestGap
		for _, player in ipairs(coverBots) do
			if not marks[player.slot] then
				for _, opponent in ipairs(dangerous) do
					if not taken[opponent.slot] then
						local gap = dist(opponent.x - player.x, opponent.y - player.y)
						if bestGap == nil or gap < bestGap then
							bestPlayer, bestOpponent, bestGap = player, opponent, gap
						end
					end
				end
			end
		end
		if not bestPlayer then
			break
		end
		marks[bestPlayer.slot] = bestOpponent
		taken[bestOpponent.slot] = true
	end

	sticky.marks = {}
	for slot, opponent in pairs(marks) do
		sticky.marks[slot] = opponent.slot
	end
	return marks
end

function BotAI:separateTarget(frame, me, target, strength)
	local pushX, pushY = 0, 0
	for _, mate in pairs(frame.players) do
		if mate.team == me.team and mate.slot ~= me.slot then
			local dx, dy = me.x - mate.x, me.y - mate.y
			local d = dist(dx, dy)
			if d < TEAMMATE_AVOID_RADIUS then
				local ux, uy
				if d < 1e-4 then
					ux = me.slot < mate.slot and -1 or 1
					uy = teamSlotIndex(me.slot) % 2 == 0 and 0.35 or -0.35
				else
					ux, uy = dx / d, dy / d
				end
				local weight = (1 - d / TEAMMATE_AVOID_RADIUS)
				local amount = weight * weight * 34 * (strength or 1)
				pushX += ux * amount
				pushY += uy * amount
			end
		end
	end

	return {
		x = clamp(target.x + pushX, -FIELD_X, FIELD_X),
		y = clamp(target.y + pushY, -FIELD_Y + 25, FIELD_Y - 25),
	}
end

function BotAI:steer(me, target, bot, tick)
	local dx, dy = target.x - me.x, target.y - me.y
	local distance = dist(dx, dy)
	local acceleration = math.max(1e-4, self.playerAcceleration)
	local damping = math.max(1e-3, self.playerDamping)
	local ux, uy = unit(dx, dy)

	-- PhysicsCore accepts continuous inputs. Convert a desired velocity into
	-- acceleration after accounting for current momentum and player damping.
	local brakeAcceleration = acceleration * damping
		+ (1 - damping) * self.playerMaxSpeed * 0.5
	local desiredSpeed = math.min(
		self.playerMaxSpeed,
		math.sqrt(2 * brakeAcceleration * math.max(0, distance - 2))
	)
	local desiredVx, desiredVy = ux * desiredSpeed, uy * desiredSpeed
	local inputX = (desiredVx / damping - (me.vx or 0)) / acceleration
	local inputY = (desiredVy / damping - (me.vy or 0)) / acceleration
	local inputMagnitude = dist(inputX, inputY)
	if inputMagnitude > 1 then
		inputX, inputY = inputX / inputMagnitude, inputY / inputMagnitude
	end
	return inputX, inputY
end

-- smooth (0..1, default 0.55): low-pass on the destination so small changes between thinks
-- do not make the bot twitch; 1 follows the target exactly (keeper, pass receiver).
function BotAI:moveTo(frame, me, bot, target, spacingStrength, smooth)
	local spaced = self:separateTarget(frame, me, target, spacingStrength or 1)
	smooth = smooth or 0.55
	local last = bot.lastMoveTarget
	if smooth < 1 and last and frame.tick - (bot.lastMoveTick or -100) <= 12 then
		local sx = last.x + (spaced.x - last.x) * smooth
		local sy = last.y + (spaced.y - last.y) * smooth
		if dist(sx - last.x, sy - last.y) < 5 then
			sx, sy = last.x, last.y
		end
		spaced = { x = sx, y = sy }
	end
	bot.lastMoveTarget = spaced
	bot.lastMoveTick = frame.tick
	local x, y = self:steer(me, spaced, bot, frame.tick)
	return { x = x, y = y, kick = false }
end

-- Get behind the ball (on the far side from the target), then only kick when the
-- player-to-ball vector is aligned with the intended pass/shot. PhysicsCore kicks
-- along that vector, not along an abstract aim direction. A bot that is level with
-- or past the ball swings around it first, so it never shoves the ball the wrong
-- way (or into its own goal) on the way to the kicking spot.
function BotAI:approachBall(frame, me, bot, targetX, targetY, mode)
	local ball = frame.ball
	local ux, uy = unit(targetX - ball.x, targetY - ball.y)
	if ux == 0 and uy == 0 then
		ux = me.team == "red" and 1 or -1
	end
	local attackDir = me.team == "red" and 1 or -1

	local back = me.radius + ball.radius + 2
	local dx, dy = ball.x - me.x, ball.y - me.y
	local gap = dist(dx, dy)
	local forward = dx * ux + dy * uy
	local lateral = math.abs(dx * uy - dy * ux)
	local reach = me.radius + ball.radius + 4

	local rivalGap = math.huge
	for _, other in pairs(frame.players) do
		if other.team ~= me.team then
			rivalGap = math.min(rivalGap, dist(other.x - ball.x, other.y - ball.y))
		end
	end
	local contested = rivalGap < 48

	-- A short recovery charge breaks a genuine standoff without changing kick strength or speed.
	if gap < 90 then
		if not bot.chaseStart or frame.tick - (bot.lastApproachTick or -100) > 15 then
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		end
		bot.lastApproachTick = frame.tick
		if dist(ball.x - bot.chaseBallX, ball.y - bot.chaseBallY) > 30 then
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		elseif frame.tick - bot.chaseStart >= FRUSTRATION_TICKS then
			bot.chargeUntil = frame.tick + CHARGE_TICKS
			bot.swingSide = nil
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		end
	else
		bot.chaseStart = nil
	end

	local tackle = mode == "tackle" and gap < 46
	local charging = tackle or (bot.chargeUntil ~= nil and frame.tick < bot.chargeUntil)
	local carrying = mode == "carry" and not charging and not contested

	-- Keep the chosen swing side stable so the bot cannot orbit the ball by flipping sides.
	if bot.swingSide ~= nil and (forward >= SWING_EXIT_FORWARD or frame.tick > (bot.swingUntil or 0)) then
		bot.swingSide = nil
	end
	if bot.swingSide == nil and forward < 4 and not charging then
		local cross = dx * uy - dy * ux
		bot.swingSide = cross > 0.5 and 1 or cross < -0.5 and -1 or (me.slot % 2 == 0 and 1 or -1)
		bot.swingUntil = frame.tick + SWING_HOLD_TICKS
	end

	local target
	if charging then
		target = { x = ball.x - ux * 4, y = ball.y - uy * 4 }
	elseif bot.swingSide ~= nil then
		local side = bot.swingSide
		local swing = me.radius + ball.radius + 14
		target = {
			x = clamp(ball.x - uy * side * swing - ux * (back - 11), -self.playerBoundX, self.playerBoundX),
			y = clamp(ball.y + ux * side * swing - uy * (back - 11), -self.playerBoundY, self.playerBoundY),
		}
	elseif carrying and forward > 8 and lateral <= math.max(9, forward * 0.4) then
		-- Run through the ball; let the player-ball collision carry it instead of a long kick.
		target = {
			x = clamp(ball.x + ux * 46, -self.playerBoundX, self.playerBoundX),
			y = clamp(ball.y + uy * 46, -self.playerBoundY, self.playerBoundY),
		}
	else
		target = {
			x = clamp(ball.x - ux * back, -self.playerBoundX, self.playerBoundX),
			y = clamp(ball.y - uy * back, -self.playerBoundY, self.playerBoundY),
		}
	end

	local ballSpeed = dist(ball.vx or 0, ball.vy or 0)
	local alreadyTravelling = forward > 2 and ballSpeed > 3.5
		and ((ball.vx or 0) * ux + (ball.vy or 0) * uy) > 2.8

	local aligned
	if charging then
		-- A tackle may touch the ball immediately, but not send it back towards our own goal.
		aligned = gap > 1e-6 and (dx * attackDir) >= -0.3 * gap
	elseif contested then
		aligned = forward > 6 and lateral <= forward * 0.6
	else
		aligned = forward > 10 and lateral <= math.max(7, forward * 0.32)
	end

	local observedTick = frame.observationTick or frame.tick
	local kickVisible = observedTick - (bot.lastKickTick or -1000) > 1
	local kick = gap <= reach
		and aligned
		and not carrying
		and frame.tick >= bot.nextKick
		and kickVisible
		and (charging or not alreadyTravelling)

	if kick then
		bot.nextKick = frame.tick + KICK_RETRY
		bot.chaseStart = nil
	end

	local x, y = self:steer(me, target, bot, frame.tick)
	return { x = x, y = y, kick = kick }
end

-- Safe clearance: forward and out to the wing, never across the goal mouth.
function BotAI:clearanceTarget(frame, attack, opponents)
	local ux, uy = unit(targetX - ball.x, targetY - ball.y)
	if ux == 0 and uy == 0 then
		ux = me.team == "red" and 1 or -1
	end
	local attackDir = me.team == "red" and 1 or -1

	local back = me.radius + ball.radius + 2
	local dx, dy = ball.x - me.x, ball.y - me.y
	local gap = dist(dx, dy)
	local forward = dx * ux + dy * uy
	local lateral = math.abs(dx * uy - dy * ux)
	local reach = me.radius + ball.radius + 4

	local rivalGap = math.huge
	for _, other in pairs(frame.players) do
		if other.team ~= me.team then
			rivalGap = math.min(rivalGap, dist(other.x - ball.x, other.y - ball.y))
		end
	end
	local contested = rivalGap < 48

	-- Frustration: chasing the ball for a while without ever moving it (orbiting it, or a
	-- standoff with a rival that wants the opposite side) triggers a short direct charge.
	if gap < 90 then
		if not bot.chaseStart or frame.tick - (bot.lastApproachTick or -100) > 15 then
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		end
		bot.lastApproachTick = frame.tick
		if dist(ball.x - bot.chaseBallX, ball.y - bot.chaseBallY) > 30 then
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		elseif frame.tick - bot.chaseStart >= FRUSTRATION_TICKS then
			bot.chargeUntil = frame.tick + CHARGE_TICKS
			bot.swingSide = nil
			bot.chaseStart, bot.chaseBallX, bot.chaseBallY = frame.tick, ball.x, ball.y
		end
	else
		bot.chaseStart = nil
	end
	local charging = bot.chargeUntil ~= nil and frame.tick < bot.chargeUntil

	-- A bot level with or past the ball swings around it first. The side is chosen once and
	-- kept until the bot is clearly behind the ball, so it cannot flip sides and circle.
	if bot.swingSide ~= nil and (forward >= SWING_EXIT_FORWARD or frame.tick > (bot.swingUntil or 0)) then
		bot.swingSide = nil
	end
	if bot.swingSide == nil and forward < 4 and not charging then
		local cross = dx * uy - dy * ux
		bot.swingSide = cross > 0.5 and 1 or cross < -0.5 and -1 or (me.slot % 2 == 0 and 1 or -1)
		bot.swingUntil = frame.tick + SWING_HOLD_TICKS
	end

	local target
	if charging then
		target = { x = ball.x - ux * 4, y = ball.y - uy * 4 }
	elseif bot.swingSide ~= nil then
		local side = bot.swingSide
		local swing = me.radius + ball.radius + 14
		target = {
			x = clamp(ball.x - uy * side * swing - ux * (back - 11), -self.playerBoundX, self.playerBoundX),
			y = clamp(ball.y + ux * side * swing - uy * (back - 11), -self.playerBoundY, self.playerBoundY),
		}
	else
		-- No teammate repulsion here: moving this precision point sideways can put the bot
		-- outside the kick cone and start a repeated orbit around the ball.
		target = {
			x = clamp(ball.x - ux * back, -self.playerBoundX, self.playerBoundX),
			y = clamp(ball.y - uy * back, -self.playerBoundY, self.playerBoundY),
		}
	end

	local ballSpeed = dist(ball.vx or 0, ball.vy or 0)
	local alreadyTravelling = forward > 2 and ballSpeed > 3.5
		and ((ball.vx or 0) * ux + (ball.vy or 0) * uy) > 2.8

	local aligned
	if charging then
		-- Any contact that does not send the ball back towards our own goal.
		aligned = gap > 1e-6 and (dx * attackDir) >= -0.3 * gap
	elseif contested then
		aligned = forward > 6 and lateral <= forward * 0.6
	else
		aligned = forward > 10 and lateral <= math.max(7, forward * 0.32)
	end
	local kick = gap <= reach
		and aligned
		and frame.tick >= bot.nextKick
		and (charging or not alreadyTravelling)

	if kick then
		bot.nextKick = frame.tick + KICK_RETRY
		bot.chaseStart = nil
	end

	local x, y = self:steer(me, target, bot, frame.tick)
	return { x = x, y = y, kick = kick }
end

-- Safe clearance: forward and out to the wing, never across the goal mouth.
function BotAI:clearanceTarget(frame, attack, opponents)
	local ball = frame.ball
	local side = ball.y >= 0 and 1 or -1
	if math.abs(ball.y) < 14 then
		local upper, lower = 0, 0
		for _, opponent in ipairs(opponents) do
			if opponent.y >= ball.y then
				upper += 1
			else
				lower += 1
			end
		end
		side = upper <= lower and 1 or -1
	end
	return clamp(ball.x + attack * 170, -FIELD_X, FIELD_X), side * 118
end

-- Where the keeper stands: on the line from the goal centre to the ball, a little
-- off the goal line, and on the predicted crossing point when a shot is coming.
function BotAI:keeperSpot(frame, me, attack)
	local goals = self.profile.Goals
	local ball = frame.ball
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local maxY = (goals.halfHeight or 64) - (me.radius or 15) - 3
	local ballDepth = (ball.x - ownGoalX) * attack
	local keeperPlan = frame.plans and frame.plans[me.team]
	local rivalHasBall = keeperPlan ~= nil and keeperPlan.possessionTeam ~= nil
		and keeperPlan.possessionTeam ~= me.team
	local depth
	if rivalHasBall and ballDepth >= 0 and ballDepth < 200 then
		depth = clamp(ballDepth * 0.38, 34, 84)
	else
		depth = clamp(34 + ballDepth * 0.06, 34, 58)
	end
	local sideways = ball.y * depth / math.max(depth, ballDepth)
	local targetX = ownGoalX + attack * depth
	local reachY = depth > 58 and maxY + 22 or maxY
	local targetY = clamp(sideways * 1.15, -reachY, reachY)

	local path = frame.ballTrajectory
	if path and (ball.vx or 0) * attack < -0.5 then
		for tick = 1, INTERCEPT_HORIZON do
			local point = path[tick]
			if not point then
				break
			end
			if (point.x - targetX) * attack <= 0 then
				targetY = clamp(point.y, -maxY, maxY)
				break
			end
		end
	end
	return targetX, targetY
end

function BotAI:keeperClear(frame, me, bot, attack, plan)
	local targetX, targetY = self:clearanceTarget(frame, attack, plan.opponents)
	return self:approachBall(frame, me, bot, targetX, targetY)
end

function BotAI:keeperPlay(frame, me, bot, attack, plan)
	local rivalHasBall = plan.possessionTeam ~= nil and plan.possessionTeam ~= me.team
	if plan.keeperEngaged and not rivalHasBall then
		return self:keeperClear(frame, me, bot, attack, plan)
	end
	local x, y = self:keeperSpot(frame, me, attack)
	return self:moveTo(frame, me, bot, { x = x, y = y }, 0.2, 1)
end

-- Formation spot while the other side takes the kickoff (outside the centre circle).
function BotAI:kickoffSpot(me, attack)
	local spot = KICKOFF_SPOTS[teamSlotIndex(me.slot)]
	return { x = attack * spot[1], y = spot[2] }
end

function BotAI:supportTarget(frame, me, bot, attack, carrier)
	local base = carrier or frame.ball
	local index = teamSlotIndex(me.slot)
	local plan = frame.plans and frame.plans[me.team]
	local supportBots = {}

	if plan then
		for _, teammate in ipairs(plan.bots) do
			if teammate.slot ~= plan.keeperSlot and (not carrier or teammate.slot ~= carrier.slot) then
				table.insert(supportBots, teammate)
			end
		end
	end

	table.sort(supportBots, function(a, b) return a.slot < b.slot end)
	local supportIndex = 1
	for position, teammate in ipairs(supportBots) do
		if teammate.slot == me.slot then
			supportIndex = position
			break
		end
	end

	-- Give the first runner a short diagonal outlet and the next runner a wider,
	-- deeper lane. Both stay inside the field instead of collapsing on the end line.
	local forwardOffset
	if carrier then
		forwardOffset = supportIndex == 1 and 82 or supportIndex == 2 and 148 or 112
	else
		forwardOffset = supportIndex == 1 and 48 or supportIndex == 2 and 92 or 72
	end
	local baseProgress = base.x * attack
	local targetProgress
	if carrier and supportIndex == 2 then
		-- The second runner becomes a cut-back option near the attacking end.
		targetProgress = math.min(FIELD_X - 105, baseProgress + forwardOffset)
	else
		targetProgress = math.min(FIELD_X - 48, baseProgress + forwardOffset)
	end
	local targetX = targetProgress * attack

	local targetY
	if carrier and supportIndex == 1 then
		local lateral = clamp(base.y / 70, -1, 1)
		local centeredBias = 1 - math.abs(lateral)
		targetY = base.y * 0.42 - lateral * 48 + centeredBias * 48
	elseif carrier and supportIndex == 2 then
		local lateral = clamp(base.y / 70, -1, 1)
		local centeredBias = 1 - math.abs(lateral)
		targetY = base.y * 0.22 - lateral * 86 - centeredBias * 86
	else
		local lane = TEAM_LANES[index]
		targetY = base.y * 0.34 + lane * 0.38
	end

	return {
		x = clamp(targetX, -FIELD_X + 48, FIELD_X - 48),
		y = clamp(targetY, -FIELD_Y + 32, FIELD_Y - 32),
	}
end

-- Outlet for a bot whose human teammate is taking a loose ball: ahead of the ball and well
-- to one side, so the bot neither stands in the human's dribbling line nor follows them
-- around. The side is kept between thinks and only turns when the touchline leaves no room.
function BotAI:humanOutletTarget(frame, me, bot, attack, human)
	local ball = frame.ball
	local side = bot.outletSide or (me.y >= human.y and 1 or -1)
	if ball.y * side > FIELD_Y - 100 then
		side = -side
	end
	bot.outletSide = side

	local x = clamp(ball.x + attack * 70, -FIELD_X + 48, FIELD_X - 48)
	local y = clamp(ball.y + side * 115, -FIELD_Y + 32, FIELD_Y - 32)
	if dist(me.x - human.x, me.y - human.y) < TEAMMATE_AVOID_RADIUS then
		-- Already on top of the human: clear them first, then take up the outlet.
		y = clamp(human.y + side * 115, -FIELD_Y + 32, FIELD_Y - 32)
	end
	if dist(x - human.x, y - human.y) < TEAMMATE_AVOID_RADIUS then
		-- A corner squeezes the outlet onto the human: drop behind the play instead.
		x = clamp(human.x - attack * 120, -FIELD_X + 48, FIELD_X - 48)
	end
	return { x = x, y = y }
end

function BotAI:coverTarget(frame, me, bot, attack, plan)
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local rivalHasBall = plan.possessionTeam ~= nil and plan.possessionTeam ~= me.team
	local carrier = plan.carrier and frame.players[plan.carrier.slot] or nil

	-- A designated defender blocks the shooting lane between the carrier and our goal.
	if rivalHasBall and carrier and plan.blockerSlot == me.slot then
		local gx, gy = unit(ownGoalX - carrier.x, -carrier.y)
		local goalDistance = dist(ownGoalX - carrier.x, -carrier.y)
		local standOff = clamp(goalDistance * 0.45, 62, 120)
		return {
			x = clamp(carrier.x + gx * standOff, -FIELD_X + 48, FIELD_X - 48),
			y = clamp(carrier.y + gy * standOff, -FIELD_Y + 32, FIELD_Y - 32),
		}
	end

	local marked = plan.marks[me.slot]
	if marked then
		marked = frame.players[marked.slot] or marked
	end
	if marked and dist(marked.x - frame.ball.x, marked.y - frame.ball.y) <= 220 then
		if rivalHasBall and carrier then
			local lx = carrier.x + (marked.x - carrier.x) * 0.62
			local ly = carrier.y + (marked.y - carrier.y) * 0.62
			local goalSide = marked.x - attack * 20
			if (lx - goalSide) * attack > 0 then
				lx = goalSide
			end
			return {
				x = clamp(lx, -FIELD_X + 48, FIELD_X - 48),
				y = clamp(ly, -FIELD_Y + 32, FIELD_Y - 32),
			}
		end
		return {
			x = clamp(marked.x - attack * 38, -FIELD_X + 48, FIELD_X - 48),
			y = clamp(marked.y * 0.58 + bot.lane * 0.18, -FIELD_Y + 32, FIELD_Y - 32),
		}
	end

	local index = teamSlotIndex(me.slot)
	local ballProgress = frame.ball.x * attack
	local depth = 82 + math.abs(index - 2.5) * 16
	local coverProgress = clamp(ballProgress - depth, -FIELD_X + 48, FIELD_X - 48)
	return {
		x = coverProgress * attack,
		y = clamp(frame.ball.y * 0.28 + bot.lane * 0.42, -FIELD_Y + 32, FIELD_Y - 32),
	}
end

function BotAI:findPass(frame, me, mates, attack)
	local best, bestScore
	for _, mate in ipairs(mates) do
		if mate.slot ~= me.slot then
			local dx, dy = mate.x - frame.ball.x, mate.y - frame.ball.y
			local d, progress = dist(dx, dy), dx * attack
			-- Include square and safe backward outlets. Reject only passes that
			-- are excessively long or retreat so far that they stop being useful.
			if d >= 58 and d <= 255 and progress >= -85 and progress <= 235 then
				local _, space = closest(frame.players, { x = mate.x, y = mate.y },
					function(player) return player.team ~= me.team end)

				local passUx, passUy = unit(dx, dy)
				local laneClearance = 85
				for _, blocker in pairs(frame.players) do
					if blocker.slot ~= me.slot and blocker.slot ~= mate.slot then
						local ox, oy = blocker.x - frame.ball.x, blocker.y - frame.ball.y
						local along = ox * passUx + oy * passUy
						if along > 0 and along < d then
							local across = math.abs(ox * passUy - oy * passUx)
							laneClearance = math.min(laneClearance, across - (blocker.radius or 15) - 12)
						end
					end
				end

				local score = clamp(progress, -85, 150) * 0.42
					+ clamp(space, 0, 150) * 0.34
					+ clamp(laneClearance, -35, 75) * 0.55
					- d * 0.09
				if progress < -5 then
					score -= 12 + math.abs(progress) * 0.42
				end
				if not mate.isBot then
					score += 5
				end
				if space < 32 then
					score -= (32 - space) * 1.15
				end

				if bestScore == nil or score > bestScore then
					bestScore = score
					best = {
						x = mate.x + clamp((mate.vx or 0) * 6, -22, 22),
						y = mate.y + clamp((mate.vy or 0) * 5, -18, 18),
						receiverSlot = mate.slot,
						isBot = mate.isBot == true,
					}
				end
			end
		end
	end
	return best, bestScore
end

-- Score five legal goal-mouth lanes against the actual opponent positions.
-- An empty center lane wins deterministically; a shot is moved to a side only
-- when a defender really blocks the more central trajectory.
function BotAI:selectShot(frame, me, attack, opponents, bot)
	local goals = self.profile.Goals
	local goalX = attack == 1 and goals.rightX or goals.leftX
	local ball = frame.ball
	local half = math.max(12, (goals.halfHeight or 64) - (goals.postRadius or 8) - ball.radius - 5)
	local candidates = { 0, -half * 0.48, half * 0.48, -half * 0.84, half * 0.84 }
	local bestY, bestScore, bestClearance, bestRank = 0, -math.huge, -math.huge, -math.huge

	for _, goalY in ipairs(candidates) do
		local dx, dy = goalX - ball.x, goalY - ball.y
		local length = math.max(1, dist(dx, dy))
		local ux, uy = dx / length, dy / length
		local clearance = 80

		for _, blocker in pairs(frame.players) do
			if blocker.slot ~= me.slot then
				local ox, oy = blocker.x - ball.x, blocker.y - ball.y
				local along = ox * ux + oy * uy
				if along > 5 and along < length - 8 then
					local across = math.abs(ox * uy - oy * ux)
					local safeDistance = across - (blocker.radius or 15) - 12
					clearance = math.min(clearance, safeDistance)
				end
			end
		end

		local score = math.min(clearance, 80)
			- math.abs(goalY) * 0.12
			- math.abs(goalY - ball.y) * 0.035
		-- Randomness only breaks near-ties; a blocked lane still loses decisively.
		local rank = score + (bot and (self:random(bot) - 0.5) * 16 or 0)
		if rank > bestRank then
			bestRank, bestScore, bestY, bestClearance = rank, score, goalY, clearance
		end
	end

	return bestY, bestClearance, bestScore, goalX
end

function BotAI:dribbleTarget(frame, me, bot, attack, opponents, preferredSide)
	local ball = frame.ball
	local bestSide, bestSpace = preferredSide or 1, -math.huge
	for _, side in ipairs({ -1, 1 }) do
		if not preferredSide or side == preferredSide then
			local targetX = ball.x + attack * 105
			local targetY = clamp(ball.y + side * 58, -FIELD_Y + 30, FIELD_Y - 30)
			local nearest = 180
			for _, opponent in ipairs(opponents) do
				local d = dist(opponent.x - targetX, opponent.y - targetY)
				nearest = math.min(nearest, d)
			end
			local score = nearest - math.abs(targetY) * 0.05
			if score > bestSpace then
				bestSpace, bestSide = score, side
			end
		end
	end

	return {
		x = clamp(ball.x + attack * 125, -FIELD_X + 20, FIELD_X - 20),
		y = clamp(ball.y + bestSide * 52, -FIELD_Y + 30, FIELD_Y - 30),
		side = bestSide,
	}
end

function BotAI:attack(frame, me, bot, attack, mates, opponents)
	local ball = frame.ball
	local goalX = attack == 1 and self.profile.Goals.rightX or self.profile.Goals.leftX
	local goalDistance = math.abs(goalX - ball.x)
	local shotY, shotClearance, shotScore, shotGoalX = self:selectShot(frame, me, attack, opponents, bot)
	local pass, passScore = self:findPass(frame, me, mates, attack)
	local shotLimit = (self.profile.Goals.halfHeight or 64) - (self.profile.Goals.postRadius or 8) - ball.radius - 3
	local otherTeam = me.team == "red" and "blue" or "red"
	local lead = (frame.score[me.team] or 0) - (frame.score[otherTeam] or 0)
	local shotRange = lead <= -2 and 275 or lead >= 2 and 195 or 225

	-- Detect a carrier that keeps circling a nearly stationary ball without
	-- making progress. The recovery either finds a pass or changes the dribble lane.
	local gap = dist(me.x - ball.x, me.y - ball.y)
	local sample = bot.attackSample
	if sample and frame.tick - sample.tick <= 12
		and dist(ball.x - sample.ballX, ball.y - sample.ballY) < 14
		and gap <= 45
		and math.abs(gap - sample.gap) <= 12 then
		bot.attackStuckSamples = (bot.attackStuckSamples or 0) + 1
	else
		bot.attackStuckSamples = 0
	end
	bot.attackSample = {
		tick = frame.tick,
		ballX = ball.x,
		ballY = ball.y,
		gap = gap,
	}
	local stuck = bot.attackStuckSamples >= 2

	local intent = bot.attackIntent
	local refreshIntent = intent == nil or frame.tick >= (bot.attackIntentUntil or 0)
	if intent and intent.kind == "pass" then
		local receiver = frame.players[intent.receiverSlot]
		if not receiver or receiver.team ~= me.team then
			refreshIntent = true
		end
	end
	if stuck then
		refreshIntent = true
	end

	if refreshIntent then
		local shouldPass = pass and passScore
			and passScore > (stuck and 24 or 43)
			and (stuck or goalDistance > 185 or shotClearance <= 8 or shotScore < 8)
		if shouldPass then
			bot.attackIntent = {
				kind = "pass",
				receiverSlot = pass.receiverSlot,
				sourceX = ball.x,
				sourceY = ball.y,
				noiseX = self:aimError(bot, 0.6),
				noiseY = self:aimError(bot, 0.6),
			}
		elseif goalDistance <= shotRange and shotClearance > 12 then
			bot.attackIntent = { kind = "shot", y = clamp(shotY + self:aimError(bot, 1), -shotLimit, shotLimit) }
		elseif goalDistance <= 155 and shotClearance > -12 then
			bot.attackIntent = { kind = "shot", y = clamp(shotY + self:aimError(bot, 1), -shotLimit, shotLimit) }
		else
			local preferredSide = stuck and intent and intent.kind == "dribble"
				and -(intent.side or 1) or nil
			local dribble = self:dribbleTarget(frame, me, bot, attack, opponents, preferredSide)
			bot.attackIntent = { kind = "dribble", side = dribble.side }
		end
		bot.attackIntentAt = frame.tick
		bot.attackIntentUntil = frame.tick
			+ (bot.attackIntent.kind == "pass" and 60 or (stuck and 12 or 18))
		bot.attackStuckSamples = 0
	end

	intent = bot.attackIntent
	if intent and intent.kind == "pass" then
		local receiver = frame.players[intent.receiverSlot]
		if receiver and receiver.team == me.team then
			local targetX = clamp(
				receiver.x + clamp((receiver.vx or 0) * 6, -22, 22),
				-self.playerBoundX, self.playerBoundX
			)
			local targetY = clamp(
				receiver.y + clamp((receiver.vy or 0) * 5, -18, 18),
				-self.playerBoundY, self.playerBoundY
			)
			return self:approachBall(frame, me, bot,
				targetX + (intent.noiseX or 0), targetY + (intent.noiseY or 0))
		end
	end

	if intent and intent.kind == "shot" then
		return self:approachBall(frame, me, bot, shotGoalX, intent.y or shotY)
	end

	local preferredSide = intent and intent.side or nil
	local dribble = self:dribbleTarget(frame, me, bot, attack, opponents, preferredSide)
	return self:approachBall(frame, me, bot, dribble.x, dribble.y, "carry")
end

function BotAI:pressTarget(frame, me, bot, attack, carrier)
	if carrier then
		local predictedX = carrier.x + clamp((carrier.vx or 0) * 6, -24, 24)
		local predictedY = carrier.y + clamp((carrier.vy or 0) * 6, -24, 24)
		local goals = self.profile.Goals
		local ownGoalX = attack == 1 and goals.leftX or goals.rightX
		local gx, gy = unit(ownGoalX - predictedX, -predictedY)
		if gx == 0 and gy == 0 then
			gx = -attack
		end
		return {
			x = clamp(predictedX + gx * JOCKEY_DISTANCE, -FIELD_X, FIELD_X),
			y = clamp(predictedY + gy * JOCKEY_DISTANCE, -FIELD_Y + 25, FIELD_Y - 25),
		}
	end

	return frame.ball
end

function BotAI:looseBallPlay(frame, me, bot, attack, plan)
	local intercept = plan.pressTarget or frame.ball
	local currentGap = dist(frame.ball.x - me.x, frame.ball.y - me.y)
	local contestRange = me.radius + frame.ball.radius + 10 + (bot.engaged and ENGAGE_EXIT or 0)

	-- Get to the predicted crossing point first. Once close enough to contest
	-- the actual ball, line up a deliberate clearance/pass/shot.
	bot.engaged = currentGap <= contestRange
	if bot.engaged then
		-- Once the presser reaches a loose ball, use the same pass/shot/dribble
		-- decision tree as a controlled carrier instead of always clearing blindly.
		return self:attack(frame, me, bot, attack, plan.members, plan.opponents)
	end

	return self:moveTo(frame, me, bot, intercept, 0.35, 0.75)
end

function BotAI:pressOpponent(frame, me, bot, attack, carrier, plan)
	local target = self:pressTarget(frame, me, bot, attack, carrier)
	local gap = dist(frame.ball.x - me.x, frame.ball.y - me.y)
	local engageRange = me.radius + frame.ball.radius + 18 + (bot.engaged and ENGAGE_EXIT or 0)
	bot.engaged = gap <= engageRange
	if bot.engaged then
		local goals = self.profile.Goals
		local ownGoalX = attack == 1 and goals.leftX or goals.rightX
		local ownDepth = (frame.ball.x - ownGoalX) * attack
		if ownDepth < 150 then
			-- Winning the ball in front of our own goal: clear it wide, do not gamble.
			local clearX, clearY = self:clearanceTarget(frame, attack, plan.opponents)
			return self:approachBall(frame, me, bot, clearX, clearY)
		end
		local shotY, _, _, goalX = self:selectShot(frame, me, attack, plan.opponents, bot)
		return self:approachBall(frame, me, bot, goalX, shotY, "tackle")
	end
	return self:moveTo(frame, me, bot, target, 0.35, 0.75)
end

-- Build the state at the tick where a newly issued command will be applied.
-- The observation and command delays remain intact: only the bot's estimate is advanced.
-- Its own inputs are replayed exactly; other players coast on their observed momentum.
-- The original shared observation is never modified.
function BotAI:lagView(frame, bot)
	local observedTick = frame.tick
	if not frame.players[bot.slot] then
		return frame
	end

	local players = {}
	local damping = self.playerDamping
	local acceleration = self.playerAcceleration
	for slot, p in pairs(frame.players) do
		local x, y, vx, vy = p.x, p.y, p.vx or 0, p.vy or 0
		if slot == bot.slot then
			for tick = frame.tick, frame.tick + LAG_TICKS - 1 do
				local record = bot.applied and bot.applied[tick % APPLIED_RING]
				local ix, iy
				if record and record.tick == tick then
					ix, iy = record.x, record.y
				else
					-- The next command cannot arrive until COMMAND_DELAY ticks later.
					ix, iy = finalInput(bot.command.x or 0, bot.command.y or 0)
				end
				local magnitude = dist(ix, iy)
				if magnitude > 1 then
					ix, iy = ix / magnitude, iy / magnitude
				end
				vx += ix * acceleration
				vy += iy * acceleration
				if self.playerHardMaxSpeed then
					local currentSpeed = dist(vx, vy)
					if currentSpeed > self.playerHardMaxSpeed then
						local factor = self.playerHardMaxSpeed / currentSpeed
						vx, vy = vx * factor, vy * factor
					end
				end
				x += vx
				y += vy
				vx *= damping
				vy *= damping
			end
		else
			for _ = 1, LAG_TICKS do
				x += vx
				y += vy
				vx *= damping
				vy *= damping
			end
		end

		players[slot] = {
			slot = p.slot or slot,
			team = p.team,
			isBot = p.isBot,
			ownerUserId = p.ownerUserId,
			x = clamp(x, -self.playerBoundX, self.playerBoundX),
			y = clamp(y, -self.playerBoundY, self.playerBoundY),
			vx = vx,
			vy = vy,
			radius = p.radius,
			kickArmed = p.kickArmed,
			kickHeld = p.kickHeld,
			kickCooldown = p.kickCooldown,
		}
	end

	local path = frame.ballTrajectory or { [0] = frame.ball }
	local predictedBall = {
		x = frame.ball.x,
		y = frame.ball.y,
		vx = frame.ball.vx or 0,
		vy = frame.ball.vy or 0,
		radius = frame.ball.radius,
		enabled = frame.ball.enabled,
	}
	local latestIndex = LAG_TICKS
	while latestIndex > 0 and path[latestIndex] == nil do
		latestIndex -= 1
	end
	local latest = path[latestIndex] or path[0]
	if latest then
		predictedBall.x, predictedBall.y = latest.x, latest.y
		local before = path[math.max(0, latestIndex - 1)]
		if before then
			predictedBall.vx = latest.x - before.x
			predictedBall.vy = latest.y - before.y
		end
	end

	local shifted = { [0] = predictedBall }
	for index = 1, INTERCEPT_HORIZON - LAG_TICKS do
		local point = path[index + LAG_TICKS]
		if not point then
			break
		end
		shifted[index] = point
	end

	local function shiftList(list)
		local result = {}
		for _, player in ipairs(list or {}) do
			table.insert(result, players[player.slot] or player)
		end
		return result
	end

	local plans = {}
	for team, plan in pairs(frame.plans or {}) do
		local projected = table.clone(plan)
		projected.members = shiftList(plan.members)
		projected.bots = shiftList(plan.bots)
		projected.opponents = shiftList(plan.opponents)
		projected.carrier = plan.carrier and players[plan.carrier.slot] or nil
		projected.carrierDistance = projected.carrier
			and dist(projected.carrier.x - predictedBall.x, projected.carrier.y - predictedBall.y)
			or frame.carrierDistance

		projected.marks = {}
		for slot, opponent in pairs(plan.marks or {}) do
			projected.marks[slot] = players[opponent.slot] or opponent
		end

		if plan.pressTick ~= nil then
			local remaining = math.max(0, plan.pressTick - LAG_TICKS)
			projected.pressTick = remaining
			local target = shifted[remaining] or predictedBall
			if not target.scored then
				projected.pressTarget = { x = target.x, y = target.y }
			else
				projected.pressTarget = { x = predictedBall.x, y = predictedBall.y }
			end
			if type(plan.pressEta) == "number" then
				projected.pressEta = math.max(0, plan.pressEta - LAG_TICKS)
			end
		end
		plans[team] = projected
	end

	local carrier = frame.carrier and players[frame.carrier.slot] or nil
	return setmetatable({
		tick = observedTick + LAG_TICKS,
		observationTick = observedTick,
		players = players,
		ball = predictedBall,
		ballTrajectory = shifted,
		carrier = carrier,
		carrierDistance = carrier
			and dist(carrier.x - predictedBall.x, carrier.y - predictedBall.y)
			or math.huge,
		possessionTeam = carrier and carrier.team or nil,
		plans = plans,
	}, { __index = frame })
end

function BotAI:decide(frame, bot)
	if frame.phase == "playing" and frame.ball.enabled ~= false then
		frame = self:lagView(frame, bot)
	end
	local me = frame.players[bot.slot]
	if not me then
		return { x = 0, y = 0, kick = false }
	end

	if frame.phase ~= "playing" then
		bot.attackIntent = nil
		bot.attackIntentAt = nil
		bot.attackIntentUntil = 0
		bot.attackSample = nil
		bot.attackStuckSamples = 0
	end

	if frame.phase == "finished" then
		local target = bot.restTarget
		if not target or frame.tick >= (bot.restUntil or 0)
			or dist(me.x - target.x, me.y - target.y) < 12 then
			local attack = bot.team == "red" and 1 or -1
			target = {
				x = -attack * (120 + self:random(bot) * 130),
				y = -85 + self:random(bot) * 170,
			}
			bot.restTarget = target
			bot.restUntil = frame.tick + 45 + math.floor(self:random(bot) * 90)
		end
		local x, y = self:steer(me, target, bot, frame.tick)
		return { x = x, y = y, kick = false }
	end

	if not frame.ball.enabled or frame.phase ~= "playing" then
		return { x = 0, y = 0, kick = false }
	end

	local team = bot.team
	local attack = team == "red" and 1 or -1
	local plan = frame.plans and frame.plans[team]
	if not plan then
		return { x = 0, y = 0, kick = false }
	end
	local mates = {}
	for _, player in ipairs(plan.members) do
		table.insert(mates, player)
	end

	local carrier = plan.carrier
	local possessionTeam = plan.possessionTeam
	local ourPossession = possessionTeam == team
	local rivalPossession = possessionTeam ~= nil and possessionTeam ~= team
	local isKeeper = plan.keeperSlot == bot.slot
	local isPresser = plan.pressSlot == bot.slot
	local isCarrier = ourPossession and carrier and carrier.slot == bot.slot
	if not isPresser and not isCarrier then
		bot.engaged = false
	end
	local pendingPass = bot.attackIntent and bot.attackIntent.kind == "pass"
		and frame.tick <= (bot.attackIntentUntil or 0)
	local receiverHasBall = pendingPass and carrier
		and carrier.slot == bot.attackIntent.receiverSlot
	local passInterceptedByOther = pendingPass and carrier
		and carrier.slot ~= bot.slot
		and carrier.slot ~= bot.attackIntent.receiverSlot

	if not isCarrier and (not pendingPass or receiverHasBall or passInterceptedByOther or rivalPossession) then
		bot.attackIntent = nil
		bot.attackIntentAt = nil
		bot.attackIntentUntil = 0
		bot.attackSample = nil
		bot.attackStuckSamples = 0
	end

	local scoreFor = frame.score[team] or 0
	local other = team == "red" and "blue" or "red"
	local scoreAgainst = frame.score[other] or 0
	local ownGoalDanger = rivalPossession and frame.ball.x * attack < 95 and 1 or 0
	bot.pressure = clamp(bot.pressure * 0.965 + ownGoalDanger * 0.035, 0, 1)

	-- Skill adapts very gently and never grants a speed/physics advantage.
	local desiredSkill = clamp(0.50 + (scoreAgainst - scoreFor) * 0.018
		+ (bot.pressure - 0.25) * 0.10, 0.42, 0.58)
	bot.skill += (desiredSkill - bot.skill) * 0.045

	if frame.kickoffTeam and frame.kickoffTeam ~= team then
		if isKeeper then
			bot.role = "keeper"
			return self:keeperPlay(frame, me, bot, attack, plan)
		end
		bot.role = "shape"
		return self:moveTo(frame, me, bot, self:kickoffSpot(me, attack), 0.4)
	end

	if plan.passReceiverSlot == bot.slot and not isKeeper and not rivalPossession then
		bot.role = "receive"
		local intercept = self:findInterception(frame, me)
		return self:moveTo(frame, me, bot, intercept, 0.18, 1)
	end

	if ourPossession then
		if carrier and carrier.slot == bot.slot then
			if isKeeper and plan.keeperEngaged then
				bot.role = "keeper"
				return self:keeperPlay(frame, me, bot, attack, plan)
			end
			bot.role = "carrier"
			return self:attack(frame, me, bot, attack, mates, plan.opponents)
		end
		if isKeeper then
			bot.role = "keeper"
			return self:keeperPlay(frame, me, bot, attack, plan)
		end
		bot.role = "support"
		return self:moveTo(frame, me, bot,
			self:supportTarget(frame, me, bot, attack, carrier), 0.9)
	end

	if rivalPossession then
		if isKeeper then
			bot.role = "keeper"
			return self:keeperPlay(frame, me, bot, attack, plan)
		end
		if isPresser then
			bot.role = "press"
			return self:pressOpponent(frame, me, bot, attack, carrier, plan)
		end
		bot.role = "cover"
		return self:moveTo(frame, me, bot,
			self:coverTarget(frame, me, bot, attack, plan), 0.7)
	end

	-- Loose ball: exactly one bot is allowed to attack it. A nearby human
	-- teammate can take that responsibility; bots then fan out behind/support.
	if isKeeper then
		bot.role = "keeper"
		return self:keeperPlay(frame, me, bot, attack, plan)
	end
	if isPresser then
		bot.role = "press"
		return self:looseBallPlay(frame, me, bot, attack, plan)
	end

	if plan.humanHasPriority then
		bot.role = "human-support"
		local target
		for _, mate in pairs(frame.players) do
			if mate.slot == plan.humanPressSlot then
				target = self:humanOutletTarget(frame, me, bot, attack, mate)
				break
			end
		end
		return self:moveTo(frame, me, bot,
			target or self:supportTarget(frame, me, bot, attack, nil), 0.9)
	end

	bot.role = "shape"
	return self:moveTo(frame, me, bot,
		self:coverTarget(frame, me, bot, attack, plan), 0.8)
end

function BotAI:Step(state, tick, match, result)
	-- The match session supplies one scratch map per session. Reusing it avoids
	-- allocating a new result table every fixed simulation tick.
	if type(result) ~= "table" then
		result = {}
	else
		table.clear(result)
	end
	if next(self.bots) == nil then
		return result
	end

	-- The frame at tick - HISTORY - 1 has already aged out of the observation
	-- window. Recycle it instead of allocating a new snapshot tree on every 60 Hz tick.
	local expiredTick = tick - HISTORY - 1
	local expired = self.history[expiredTick]
	if expired then
		self.history[expiredTick] = nil
	end
	self.history[tick] = captureInto(expired, state, tick, match)
	for oldTick in pairs(self.history) do
		if oldTick < tick - HISTORY then
			self.history[oldTick] = nil
		end
	end

	-- Drain commands first, then make every bot on both teams think from the
	-- exact same delayed frame. Independent per-bot think clocks used to let
	-- one bot keep "press" while another had already switched to "cover".
	for _, bot in pairs(self.bots) do
		while bot.pending[1] and bot.pending[1].due <= tick do
			local command = table.remove(bot.pending, 1)
			bot.command.x, bot.command.y = command.input.x, command.input.y
			bot.kickUntil = command.input.kick and (tick + KICK_HOLD_TICKS - 1) or -1
		end
	end

	if tick >= self.nextTeamThink then
		local oldView = self.history[tick - OBSERVATION_DELAY]
		if oldView then
			-- Build the ball path, resolve possession and assign both team roles
			-- once. Every bot receives orders from this exact same tactical frame.
			self:prepareFrame(oldView)
			for _, bot in pairs(self.bots) do
				table.insert(bot.pending, {
					due = tick + COMMAND_DELAY,
					input = self:decide(oldView, bot),
				})
			end
		end
		self.thinkSeed = (self.thinkSeed * 48271) % 2147483647
		self.nextTeamThink = tick + THINK_MIN
			+ math.floor(self.thinkSeed / 2147483647 * 3)
	end

	for slot, bot in pairs(self.bots) do
		local input = bot.output
		input.x, input.y = finalInput(bot.command.x or 0, bot.command.y or 0)
		input.kick = tick <= (bot.kickUntil or -1)
		result[slot] = input

		local applied = bot.applied
		local index = tick % APPLIED_RING
		local record = applied[index]
		if not record then
			record = {}
			applied[index] = record
		end
		record.tick, record.x, record.y, record.kick = tick, input.x, input.y, input.kick
		if input.kick then
			bot.lastKickTick = tick
		end
	end

	return result
end

return BotAI
