-- Coordinated, server-authoritative 4v4 bot AI.
-- One team plan is derived from each delayed observation so bots share a press,
-- defensive marks, support lanes and a dedicated goalkeeper instead of
-- independently chasing the same ball position.
local BotAI = {}
BotAI.__index = BotAI

local OBSERVATION_DELAY = 3 -- nearest 60 Hz tick to 52 ms: 50 ms
local COMMAND_DELAY = 2     -- about 33 ms; intentionally unchanged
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
local LAG_TICKS = OBSERVATION_DELAY + COMMAND_DELAY -- 5 ticks (about 83 ms) to command application
local APPLIED_RING = 16 -- must be larger than LAG_TICKS
-- Tight marking: the presser shadows the carrier goal-side at MARK_DISTANCE (centre to centre; two discs touch
-- at about 30) instead of glueing itself to him. It only commits to the ball when there is a reason (the ball
-- is loose, our goal is in danger, or it has marked for a while) and then backs off for TACKLE_COOLDOWN.
local MARK_DISTANCE = 54
local MARK_PATIENCE_MIN = 40    -- ticks of marking before a lunge at a controlled ball can happen
local MARK_PATIENCE_SPREAD = 40 -- plus up to this many, different for every attempt
local LUNGE_MAX_TICKS = 36      -- a lunge that has not won the ball by now is abandoned
local TACKLE_COOLDOWN = 80      -- ticks the presser keeps its distance after a lunge
local DANGER_DEPTH = 120        -- ball this close to our own goal: no more waiting
local SHOT_BLOCK_DEPTH = 230
local MARK_REASSIGN_TICKS = 45
-- Ball close to our own goal with the bot on the field side of it: walk round the ball (never through it)
-- to stand between the ball and the goal, then clear it. Pushing it from the field side is an own goal.
local OWN_GOAL_DANGER_DEPTH = 135 -- ball this close to our goal line (along the pitch) is in the danger zone
local ORBIT_MARGIN = 20           -- extra room between the bot's edge and the ball while it walks round
local ORBIT_MAX_TICKS = 66 -- a walk round the ball that lasts longer than this is given up (1.1 s)
local ORBIT_BLOCK_TICKS = 50 -- ...and the bot clears the ball safely for this long instead
local ORBIT_MAX_STEP = 0.95       -- radians of the ring walked ahead of the bot at each decision

-- Team shape: stable positional roles with contextual, slow formation changes.
-- The shape is a guide, not a rigid grid; every spot is scored against live space and passing lanes.
local SUBROLE_MIN_TICKS = 360 -- 6 seconds
local SUBROLE_MAX_TICKS = 540 -- 9 seconds
local FORMATION_MIN_TICKS = 600 -- 10 seconds
local FORMATION_MAX_TICKS = 960 -- 16 seconds
local FORMATION_CONFIRM_TICKS = 180 -- keep a tactical change for 3 seconds before committing
local FORMATION_HOLD_TICKS = 480 -- avoid switching back immediately
local SPOT_MIN_SPACING = 92 -- soft planning distance; not a hard separation wall
local FORMATIONS = {
	rombo = {
		[2] = { "libero", "medio" },
		[3] = { "libero", "medio", "delantero" },
		[4] = { "libero", "medio", "medio", "delantero" },
	},
	piramide = {
		[2] = { "libero", "delantero" },
		[3] = { "libero", "delantero", "delantero" },
		[4] = { "libero", "medio", "delantero", "delantero" },
	},
	bloque = {
		[2] = { "libero", "medio" },
		[3] = { "libero", "libero", "medio" },
		[4] = { "libero", "libero", "medio", "delantero" },
	},
}
local ROLE_DEPTH = { libero = 1, medio = 2, delantero = 3 }
local ROLE_PRIORITY = { delantero = 1, medio = 2, libero = 3 }
local SUBROLES = {
	libero = { "barrendero", "contencion", "constructor" },
	medio = { "organizador", "banda", "interior" },
	delantero = { "punta", "falso9", "extremo", "desmarque" },
}
-- Progress is measured from our own goal toward the rival goal. Bands stop the
-- libero wandering forward and stop the delantero dropping into the goal area.
local SUBROLE_SHAPE = {
	barrendero = { band = { -310, -85 }, attack = { dp = -185, y = "follow", yk = 0.20 }, defend = { dp = -145, y = "goal" } },
	contencion = { band = { -295, -55 }, attack = { dp = -155, y = "follow", yk = 0.30 }, defend = { dp = -105, y = "goal" } },
	constructor = { band = { -280, 45 }, attack = { dp = -105, y = "weak", yw = 72 }, defend = { dp = -135, y = "follow", yk = 0.38 } },
	organizador = { band = { -210, 170 }, attack = { dp = -42, y = "weak", yw = 82 }, defend = { dp = -72, y = "follow", yk = 0.52 } },
	banda = { band = { -175, 220 }, attack = { dp = 32, y = "side", yw = 126 }, defend = { dp = -52, y = "side", yw = 100 } },
	interior = { band = { -145, 235 }, attack = { dp = 58, y = "half", yw = 66 }, defend = { dp = -38, y = "half", yw = 56 } },
	punta = { band = { -35, 300 }, attack = { dp = 122, y = "centre" }, defend = { dp = 62, y = "weak", yw = 42 } },
	falso9 = { band = { -90, 260 }, attack = { dp = 28, y = "centre" }, defend = { dp = 22, y = "follow", yk = 0.34 } },
	extremo = { band = { -45, 300 }, attack = { dp = 112, y = "side", yw = 128 }, defend = { dp = 55, y = "side", yw = 108 } },
	desmarque = { band = { -65, 290 }, attack = { dp = 92, y = "weak", yw = 98 }, defend = { dp = 48, y = "weak", yw = 78 } },
}
-- Eleven nearby alternatives let each player find a lane without snapping to a distant waypoint.
local SPOT_OFFSETS = {
	{ 0, 0 }, { 38, 0 }, { -38, 0 }, { 0, 46 }, { 0, -46 },
	{ 38, 46 }, { 38, -46 }, { -38, 46 }, { -38, -46 }, { 0, 82 }, { 0, -82 },
}


-- Match the eight legal digital directions accepted by NetCodec from keyboard users.
local DIGITAL_INPUT = true
local DIGITAL_DEAD_ZONE = 0.15
local DIGITAL_THRESHOLD = 0.3827 -- sin(22.5 degrees), sector boundary for eight directions
local ZONE_ATTACK_RADIUS = 48
local ZONE_DEFEND_RADIUS = 34
local ZONE_STAY_ADVANTAGE = 8
local PASS_FLIGHT_LIMIT = 96
-- A human who stands still next to a still ball stops being a reason for the bots to wait.
local HUMAN_IDLE_TICKS = 45          -- no longer takes first-contest priority after 0.75 s
local HUMAN_IDLE_CARRIER_TICKS = 75  -- no longer holds possession after 1.25 s

-- Zones instead of points. The planned point is only the CENTRE of an elliptical zone
-- (rx along the attack axis, ry across the pitch) that glides with the play (see SUBROLE_ZONE).
local ZONE_CENTER_SMOOTH = 0.35        -- share of the distance the zone centre moves per team think
local ZONE_STAY_ADVANTAGE_DEFEND = 6   -- a defender re-positions for a smaller improvement than an attacker
local ZONE_BLOCKER_RX = 46             -- the libero that blocks the shot also holds a zone
local ZONE_BLOCKER_RY = 62
-- zone sizes { rx, ry } by sub-role: wingers have a narrow strip, organisers a wide one.
local SUBROLE_ZONE = {
	barrendero  = { attack = { 70, 95 },  defend = { 62, 92 } },
	contencion  = { attack = { 66, 90 },  defend = { 58, 85 } },
	constructor = { attack = { 64, 92 },  defend = { 60, 88 } },
	organizador = { attack = { 70, 100 }, defend = { 64, 92 } },
	banda       = { attack = { 66, 62 },  defend = { 60, 66 } },
	interior    = { attack = { 66, 78 },  defend = { 60, 74 } },
	punta       = { attack = { 62, 74 },  defend = { 56, 72 } },
	falso9      = { attack = { 68, 84 },  defend = { 60, 78 } },
	extremo     = { attack = { 64, 58 },  defend = { 58, 62 } },
	desmarque   = { attack = { 64, 80 },  defend = { 58, 76 } },
}

-- Human touch. Never stiff, never worse: HUMANIZE = false switches all of it off.
local HUMANIZE = true
local HUMAN_WANDER = 5                 -- drift of the point a calm bot aims at, in units
local FLICK_IDLE_GAP = { 40, 110 }     -- ticks between twitches of a settled bot (0.7-1.8 s)
local FLICK_RUN_GAP = { 50, 140 }      -- ticks between wobbles while running in the open
local FLICK_JINK_GAP = { 100, 220 }    -- ticks between side taps of a free dribbler
local ATTENTION_LAPSE = 0.04           -- chance that a calm bot repeats its previous order once

-- Who this bot is. A temperament changes HOW a role is played, never WHICH role the team plan
-- assigns, and never the physics: the shared plan, press assignment and skill band stay unchanged.
-- Every trade is compensated so a mixed team keeps the same strength curve.
-- Enabled only when the session asks for it; deterministic suites remain neutral without the flag.
local TEMPERAMENT_ORDER = { "frio", "impulsivo", "lider", "sombra", "metronomo", "relampago" }
local TEMPERAMENTS = {
	frio = {
		name = "frio",
		patience = 26,         -- ticks added before a tackle lunge: contests fewer balls
		composure = 0.80,      -- steadier aim under pressure
		passEagerness = -4,    -- releases the simple ball earlier
		shotPatience = 12,     -- needs a cleaner look before shooting
		creativity = 0.70,     -- less solo drift and jinking
		expressiveness = 0.45, -- rarer micro-twitches
		react = 0.85,          -- adapts to the scoreline a touch slower
		humanHelp = 1.0,
	},
	impulsivo = {
		name = "impulsivo",
		patience = -14,        -- lunges sooner: wins more balls, leaves more space behind
		composure = 1.25,      -- scattergun aim when rushed
		passEagerness = 4,     -- holds the ball a little longer than it should
		shotPatience = -10,    -- shoots from worse looks
		creativity = 1.20,
		expressiveness = 1.45,
		react = 1.15,
		humanHelp = 1.0,
	},
	lider = {
		name = "lider",
		patience = 4,
		composure = 0.95,
		passEagerness = -2,
		shotPatience = 4,
		creativity = 0.95,
		expressiveness = 0.80,
		react = 1.0,
		humanHelp = 1.8,       -- feeds an active human noticeably earlier
	},
	sombra = {
		name = "sombra",
		patience = 12,
		composure = 1.05,
		passEagerness = 0,
		shotPatience = 6,
		creativity = 1.35,     -- wide off-ball drift, frequent jinks
		expressiveness = 0.90,
		react = 0.90,
		humanHelp = 1.0,
	},
	metronomo = {
		name = "metronomo",
		patience = 8,
		composure = 0.90,
		passEagerness = 0,
		shotPatience = 2,
		creativity = 0.55,     -- almost no drift: metronomic positioning
		expressiveness = 0.25,
		react = 1.0,
		humanHelp = 1.0,
	},
	relampago = {
		name = "relampago",
		patience = -8,
		composure = 1.15,
		passEagerness = -3,    -- vertical: releases the early ball
		shotPatience = -6,
		creativity = 1.10,
		expressiveness = 1.30,
		react = 1.35,          -- the scoreline moves it fastest (inside the same band)
		humanHelp = 1.0,
	},
}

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

-- Bounded coasting forecast: assumes no new input while the pass is travelling.
local function projectedPosition(player, ticks, damping)
	local vx, vy = player.vx or 0, player.vy or 0
	local multiplier = damping >= 0.9999 and ticks
		or (1 - damping ^ math.max(0, ticks)) / math.max(1e-4, 1 - damping)
	return player.x + clamp(vx * multiplier, -55, 55),
		player.y + clamp(vy * multiplier, -55, 55)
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

-- deps (optional): { PhysicsCore2D = ..., ClassicStadium2D = ..., analyticTrajectory = true, temperaments = true }.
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
		useKeeper = deps.useKeeper == true,
		temperaments = deps.temperaments == true,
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
		ballDamping = ballPhysics.damping or 0.99,
		ballKickSpeed = (playerPhysics.kickStrength or 5) * (ballPhysics.invMass or 1),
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
		-- Stable for the same identity and roster slot across matches.
		temperament = self.temperaments
			and TEMPERAMENTS[TEMPERAMENT_ORDER[(seed + slot) % #TEMPERAMENT_ORDER + 1]]
			or nil,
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
		teamRole = nil,
		subRole = nil,
		formation = nil,
		possessionSince = nil,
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
	self.humanIdle = nil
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
	local composure = bot.temperament and bot.temperament.composure or 1
	local amplitude = base * (1 + heat * 1.3) * composure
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

	-- A human who stands still with a still ball does not hold possession forever.
	if carrier and not carrier.isBot then
		local still = dist(carrier.vx or 0, carrier.vy or 0) < 0.3
			and dist(frame.ball.vx or 0, frame.ball.vy or 0) < 0.6
		local idle = self.humanIdle
		if not still then
			self.humanIdle = nil
		elseif idle == nil or idle.slot ~= carrier.slot then
			self.humanIdle = { slot = carrier.slot, since = frame.tick }
		elseif frame.tick - idle.since >= HUMAN_IDLE_CARRIER_TICKS then
			carrier = nil
		end
	elseif frame.phase ~= "playing" or currentCarrier == nil or currentCarrier.isBot then
		self.humanIdle = nil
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

-- Stable team-wide random source. It is only used to break symmetry and rotate sub-roles.
function BotAI:teamRandom(sticky)
	sticky.seed = ((sticky.seed or 7331) * 48271) % 2147483647
	return sticky.seed / 2147483647
end

-- The shape, not the scoreboard alone, decides the formation. Protect a real lead or
-- a dangerous deep phase; only stretch the team when we need a goal and can attack.
function BotAI:desiredFormation(frame, team, attack, lead)
	local progress = frame.ball.x * attack
	local ownPossession = frame.possessionTeam == team
	local rivalPossession = frame.possessionTeam ~= nil and not ownPossession
	if lead <= -2 and (ownPossession or progress > -60) then
		return "piramide"
	elseif lead == -1 and ownPossession and progress > 5 then
		return "piramide"
	elseif lead >= 2 and (rivalPossession or progress < 85) then
		return "bloque"
	elseif rivalPossession and progress < -115 and lead >= -1 then
		return "bloque"
	end
	return "rombo"
end

-- The libero should not abandon the back line to chase a ball that is already away from goal.
-- This is a preference, not a prohibition: a clear interception advantage can still send them.
function BotAI:pressPenalty(sticky, slot, frame, attack)
	local shape = sticky.shape
	local entry = shape and shape.members and shape.members[slot]
	if entry and entry.role == "libero" and frame.ball.x * attack > -140 then
		return 18
	end
	return 0
end

function BotAI:assignShapeRoles(shape, sticky, tick, ordered, roles, possessionChanged)
	local previous = shape.members or {}
	local members, usedSub, usedSide = {}, {}, {}

	-- Keep a sub-role while it is still fresh. Duplicate sub-roles in the same line
	-- are rotated out, which creates natural width without assigning fixed left/right bots.
	for index, bot in ipairs(ordered) do
		local role = roles[index]
		local old = previous[bot.slot]
		local pool = SUBROLES[role]
		local forceRotate = possessionChanged and self:teamRandom(sticky) < 0.35
		if old and old.role == role and tick < (old.subUntil or 0) and not forceRotate
			and table.find(pool, old.sub) and not usedSub[role .. ":" .. old.sub] then
			members[bot.slot] = old
			usedSub[role .. ":" .. old.sub] = true
			if old.side then
				usedSide[old.side] = true
			end
		end
	end

	for index, bot in ipairs(ordered) do
		if not members[bot.slot] then
			local role = roles[index]
			local old = previous[bot.slot]
			local pool = SUBROLES[role]
			local options = {}
			for _, name in ipairs(pool) do
				local repeated = old and old.role == role and old.sub == name
				if not usedSub[role .. ":" .. name] and not repeated then
					table.insert(options, name)
				end
			end
			if #options == 0 then
				for _, name in ipairs(pool) do
					if not usedSub[role .. ":" .. name] then
						table.insert(options, name)
					end
				end
			end
			if #options == 0 then
				options = pool
			end
			local sub = options[math.floor(self:teamRandom(sticky) * #options) + 1]
			usedSub[role .. ":" .. sub] = true

			local side
			if old and old.role == role and old.side and not usedSide[old.side] then
				side = old.side
			elseif usedSide[1] and not usedSide[-1] then
				side = -1
			elseif usedSide[-1] and not usedSide[1] then
				side = 1
			else
				side = self:teamRandom(sticky) < 0.5 and -1 or 1
			end
			usedSide[side] = true
			members[bot.slot] = {
				role = role,
				sub = sub,
				side = side,
				subUntil = tick + SUBROLE_MIN_TICKS
					+ math.floor(self:teamRandom(sticky) * (SUBROLE_MAX_TICKS - SUBROLE_MIN_TICKS)),
			}
		end
	end
	shape.members = members
	shape.rolesFormation = shape.formation
end

-- Sub-roles rotate independently of the main role. The slot keeps its tactical identity
-- through brief position crossings; only formation changes are allowed to reassign the line.
function BotAI:refreshShapeSubroles(shape, sticky, tick, possessionChanged)
	local ordered = {}
	for slot, entry in pairs(shape.members or {}) do
		table.insert(ordered, { slot = slot, entry = entry })
	end
	table.sort(ordered, function(a, b)
		local pa, pb = ROLE_PRIORITY[a.entry.role], ROLE_PRIORITY[b.entry.role]
		if pa ~= pb then
			return pa < pb
		end
		return a.slot < b.slot
	end)

	local used = {}
	for _, item in ipairs(ordered) do
		local entry = item.entry
		local role = entry.role
		local pool = SUBROLES[role]
		local key = role .. ":" .. tostring(entry.sub)
		local duplicate = used[key] == true
		local forceRotate = possessionChanged and self:teamRandom(sticky) < 0.35
		if duplicate or tick >= (entry.subUntil or 0) or forceRotate then
			local options = {}
			for _, name in ipairs(pool) do
				if name ~= entry.sub and not used[role .. ":" .. name] then
					table.insert(options, name)
				end
			end
			if #options == 0 then
				for _, name in ipairs(pool) do
					if not used[role .. ":" .. name] then
						table.insert(options, name)
					end
				end
			end
			if #options > 0 then
				entry.sub = options[math.floor(self:teamRandom(sticky) * #options) + 1]
				entry.subUntil = tick + SUBROLE_MIN_TICKS
					+ math.floor(self:teamRandom(sticky) * (SUBROLE_MAX_TICKS - SUBROLE_MIN_TICKS))
			end
			key = role .. ":" .. tostring(entry.sub)
		end
		used[key] = true
	end
end

function BotAI:shapeAnchor(attack, entry, phase, ballProgress, ball, ownGoalProgress)
	local profile = SUBROLE_SHAPE[entry.sub]
	local rule = phase == "attack" and profile.attack or profile.defend
	local progress = clamp(ballProgress + rule.dp, profile.band[1], profile.band[2])
	local y
	if rule.y == "follow" then
		y = ball.y * (rule.yk or 0.3)
	elseif rule.y == "goal" then
		local span = math.max(60, ballProgress - ownGoalProgress)
		local t = clamp((ballProgress - progress) / span, 0, 1)
		y = ball.y * (1 - t)
	elseif rule.y == "weak" then
		local weakSide = math.abs(ball.y) > 25 and (ball.y > 0 and -1 or 1) or entry.side
		y = weakSide * (rule.yw or 80)
	elseif rule.y == "side" then
		y = entry.side * (rule.yw or 120)
	elseif rule.y == "half" then
		y = entry.side * (rule.yw or 60) + ball.y * 0.25
	else
		y = ball.y * 0.18
	end
	return clamp(progress * attack, -FIELD_X + 48, FIELD_X - 48),
		clamp(y, -FIELD_Y + 32, FIELD_Y - 32), profile.band
end

function BotAI:pickShapeSpot(frame, team, attack, band, desiredX, desiredY, source, taken, mode, last)
	local desiredProgress = desiredX * attack
	local best, bestValue
	for _, offset in ipairs(SPOT_OFFSETS) do
		local progress = clamp(desiredProgress + offset[1], band[1], band[2])
		local cx = clamp(progress * attack, -FIELD_X + 48, FIELD_X - 48)
		local cy = clamp(desiredY + offset[2], -FIELD_Y + 32, FIELD_Y - 32)
		local value = -dist(cx - desiredX, cy - desiredY) * (mode == "attack" and 0.42 or 0.58)

		if mode == "attack" and source then
			local lx, ly = cx - source.x, cy - source.y
			local length = dist(lx, ly)
			local ux, uy = unit(lx, ly)
			local laneClearance, rivalSpace = 78, 160
			for _, other in pairs(frame.players) do
				if other.team ~= team then
					if length > 1 then
						local ox, oy = other.x - source.x, other.y - source.y
						local along = ox * ux + oy * uy
						if along > 0 and along < length then
							local across = math.abs(ox * uy - oy * ux)
							laneClearance = math.min(laneClearance, across - (other.radius or 15) - 12)
						end
					end
					rivalSpace = math.min(rivalSpace, dist(other.x - cx, other.y - cy))
				end
			end
			value += clamp(laneClearance, -35, 70) * 0.62
				+ clamp(rivalSpace, 0, 130) * 0.34
			if length < 68 then
				value -= (68 - length) * 0.75
			elseif length > 245 then
				value -= (length - 245) * 0.42
			end
		end

		-- Spacing is deliberately a soft cost: teammates may come close for a one-two,
		-- but the planner prefers a free lane when two spots are otherwise equivalent.
		for _, point in ipairs(taken) do
			local gap = dist(point.x - cx, point.y - cy)
			if gap < SPOT_MIN_SPACING then
				value -= (SPOT_MIN_SPACING - gap) * 0.95
			end
		end
		if last then
			value -= dist(cx - last.x, cy - last.y) * 0.075
		end
		if bestValue == nil or value > bestValue then
			best, bestValue = { x = cx, y = cy }, value
		end
	end
	return best.x, best.y
end

function BotAI:buildShape(frame, team, attack, plan, sticky)
	local bots = plan.bots
	local count = #bots
	if count < 2 or count > 4 then
		sticky.shape = nil
		return nil
	end
	if sticky.seed == nil then
		sticky.seed = team == "red" and 7331 or 9137
	end

	local tick = frame.tick
	local ball = frame.ball
	local ballProgress = ball.x * attack
	local ownGoalX = attack == 1 and self.profile.Goals.leftX or self.profile.Goals.rightX
	local ownGoalProgress = ownGoalX * attack
	local otherTeam = team == "red" and "blue" or "red"
	local lead = (frame.score[team] or 0) - (frame.score[otherTeam] or 0)
	local scoreKey = (frame.score.red or 0) .. ":" .. (frame.score.blue or 0)
	local slots = {}
	for _, bot in ipairs(bots) do
		table.insert(slots, bot.slot)
	end
	local rosterKey = table.concat(slots, ",")

	local shape = sticky.shape
	if shape == nil or shape.rosterKey ~= rosterKey or shape.scoreKey ~= scoreKey then
		shape = {
			formation = "rombo",
			formationLockUntil = tick + FORMATION_HOLD_TICKS,
			nextFormationCheck = tick + FORMATION_MIN_TICKS
				+ math.floor(self:teamRandom(sticky) * (FORMATION_MAX_TICKS - FORMATION_MIN_TICKS)),
			members = {},
			spots = {},
			rosterKey = rosterKey,
			scoreKey = scoreKey,
			lastPossession = frame.possessionTeam,
		}
		sticky.shape = shape
	else
		shape.spots = shape.spots or {}
		if tick >= (shape.nextFormationCheck or 0) then
			local wanted = self:desiredFormation(frame, team, attack, lead)
			if wanted == shape.formation then
				shape.formationCandidate = nil
				shape.formationCandidateSince = nil
				shape.nextFormationCheck = tick + FORMATION_MIN_TICKS
					+ math.floor(self:teamRandom(sticky) * (FORMATION_MAX_TICKS - FORMATION_MIN_TICKS))
			elseif tick < (shape.formationLockUntil or 0) then
				shape.formationCandidate = wanted
				shape.formationCandidateSince = tick
				shape.nextFormationCheck = shape.formationLockUntil
			elseif shape.formationCandidate == wanted
				and tick - (shape.formationCandidateSince or tick) >= FORMATION_CONFIRM_TICKS then
				shape.formation = wanted
				shape.formationCandidate = nil
				shape.formationCandidateSince = nil
				shape.formationLockUntil = tick + FORMATION_HOLD_TICKS
				shape.nextFormationCheck = tick + FORMATION_MIN_TICKS
					+ math.floor(self:teamRandom(sticky) * (FORMATION_MAX_TICKS - FORMATION_MIN_TICKS))
			else
				shape.formationCandidate = wanted
				shape.formationCandidateSince = tick
				shape.nextFormationCheck = tick + FORMATION_CONFIRM_TICKS
			end
		end
	end

	local ordered = {}
	for _, bot in ipairs(bots) do
		table.insert(ordered, bot)
	end
	table.sort(ordered, function(a, b)
		local ap, bp = a.x * attack, b.x * attack
		if math.abs(ap - bp) > 1e-4 then
			return ap < bp
		end
		return a.slot < b.slot
	end)

	local possessionChanged = false
	if frame.possessionTeam ~= nil then
		possessionChanged = shape.lastPossession ~= nil and shape.lastPossession ~= frame.possessionTeam
		shape.lastPossession = frame.possessionTeam
	end
	if shape.rolesFormation ~= shape.formation or shape.members == nil then
		local roles = table.clone(FORMATIONS[shape.formation][count])
		table.sort(roles, function(a, b) return ROLE_DEPTH[a] < ROLE_DEPTH[b] end)
		self:assignShapeRoles(shape, sticky, tick, ordered, roles, false)
	else
		self:refreshShapeSubroles(shape, sticky, tick, possessionChanged)
	end

	local rivalHasBall = plan.possessionTeam ~= nil and plan.possessionTeam ~= team
	if rivalHasBall and plan.carrier then
		local carrierDepth = (plan.carrier.x - ownGoalX) * attack
		if carrierDepth < SHOT_BLOCK_DEPTH then
			local bestLibero, bestGoalGap
			for slot, entry in pairs(shape.members) do
				local player = frame.players[slot]
				if entry.role == "libero" and player and slot ~= plan.pressSlot then
					local goalGap = dist(player.x - ownGoalX, player.y)
					if bestGoalGap == nil or goalGap < bestGoalGap then
						bestLibero, bestGoalGap = slot, goalGap
					end
				end
			end
			if bestLibero then
				plan.blockerSlot = bestLibero
			end
		end
	end

	local phase = plan.possessionTeam == team and "attack"
		or rivalHasBall and "defend"
		or (ballProgress > -55 and "attack" or "defend")
	local source = plan.possessionTeam == team and plan.carrier or ball
	local taken = {}
	local function reserve(player)
		if player then
			table.insert(taken, { x = player.x, y = player.y })
		end
	end
	if plan.possessionTeam == team then
		reserve(plan.carrier)
	end
	reserve(plan.pressSlot and frame.players[plan.pressSlot])
	reserve(plan.plannedReceiverSlot and frame.players[plan.plannedReceiverSlot])
	reserve(plan.blockerSlot and frame.players[plan.blockerSlot])
	reserve(plan.humanSupportTarget)
	for _, member in ipairs(plan.members) do
		if not member.isBot and (member.slot == plan.humanFocusSlot
			or dist(member.x - frame.ball.x, member.y - frame.ball.y) <= 95) then
			reserve(member)
		end
	end

	local queue = {}
	for _, bot in ipairs(bots) do
		local entry = shape.members[bot.slot]
		local busy = bot.slot == plan.pressSlot
			or bot.slot == plan.plannedReceiverSlot
			or bot.slot == plan.humanSupportSlot
			or (plan.possessionTeam == team and plan.carrier ~= nil and plan.carrier.slot == bot.slot)
			or (phase == "defend" and bot.slot == plan.blockerSlot)
		if entry and not busy then
			table.insert(queue, { bot = bot, entry = entry })
		end
	end
	table.sort(queue, function(a, b)
		local pa, pb = ROLE_PRIORITY[a.entry.role], ROLE_PRIORITY[b.entry.role]
		if pa ~= pb then
			return pa < pb
		end
		return a.bot.slot < b.bot.slot
	end)

	local previousSpots = shape.spots or {}
	local spots = {}
	for _, item in ipairs(queue) do
		local anchorX, anchorY, band = self:shapeAnchor(attack, item.entry, phase, ballProgress, ball, ownGoalProgress)
		local desiredX, desiredY = anchorX, anchorY
		local mode = phase == "attack" and "attack" or "defend"
		if phase == "defend" then
			local mark = plan.marks[item.bot.slot]
			if rivalHasBall and plan.carrier and mark and plan.blockerSlot ~= item.bot.slot
				and dist(mark.x - ball.x, mark.y - ball.y) <= 260 then
				local carrier = plan.carrier
				local lx = carrier.x + (mark.x - carrier.x) * 0.62
				local ly = carrier.y + (mark.y - carrier.y) * 0.62
				local goalSide = mark.x - attack * 20
				if (lx - goalSide) * attack > 0 then
					lx = goalSide
				end
				desiredX = clamp(clamp(lx * attack, band[1], band[2]) * attack,
					-FIELD_X + 48, FIELD_X - 48)
				desiredY = clamp(ly, -FIELD_Y + 32, FIELD_Y - 32)
			end
		end
		local x, y = self:pickShapeSpot(frame, team, attack, band, desiredX, desiredY,
			source, taken, mode, previousSpots[item.bot.slot])
		-- The planned point is only the CENTRE of the zone. It glides (low-pass) instead of jumping
		-- every time the ball moves, and the zone has its own depth/width per sub-role.
		local last = previousSpots[item.bot.slot]
		if last then
			x = last.x + (x - last.x) * ZONE_CENTER_SMOOTH
			y = last.y + (y - last.y) * ZONE_CENTER_SMOOTH
		end
		local size = SUBROLE_ZONE[item.entry.sub] or SUBROLE_ZONE.organizador
		local dims = mode == "attack" and size.attack or size.defend
		spots[item.bot.slot] = {
			x = x,
			y = y,
			rx = dims[1],
			ry = dims[2],
			radius = math.max(dims[1], dims[2]),
		}
		table.insert(taken, { x = x, y = y })
	end

	shape.spots = spots
	shape.phase = phase
	return shape
end

function BotAI:shapeTarget(frame, me, bot, plan)
	local shape = plan.shape
	if not shape then
		bot.teamRole, bot.subRole, bot.formation = nil, nil, nil
		return nil
	end
	local entry = shape.members and shape.members[me.slot]
	if entry then
		bot.teamRole, bot.subRole, bot.formation = entry.role, entry.sub, shape.formation
	end
	return shape.spots and shape.spots[me.slot]
end

-- Distance from a point to the segment a-b.
local function segmentGap(px, py, ax, ay, bx, by)
	local abx, aby = bx - ax, by - ay
	local lengthSq = abx * abx + aby * aby
	if lengthSq < 1e-6 then
		return dist(px - ax, py - ay)
	end
	local t = clamp(((px - ax) * abx + (py - ay) * aby) / lengthSq, 0, 1)
	return dist(px - (ax + abx * t), py - (ay + aby * t))
end

-- Choose a good location INSIDE a tactical zone, rather than occupying one exact point.
-- The zone is an ellipse (rx along the attack axis, ry across the pitch). Attackers look for open lanes
-- and space; defenders look for COVERAGE of whatever enters their zone. Current occupancy is sticky
-- unless a materially better position opens.
function BotAI:opportunityTarget(frame, me, bot, attack, carrier, zone, phase)
	if not zone then
		return { x = me.x, y = me.y }
	end
	local fallback = zone.radius or (phase == "attack" and ZONE_ATTACK_RADIUS or ZONE_DEFEND_RADIUS)
	local rx = clamp(zone.rx or fallback, 18, 120)
	local ry = clamp(zone.ry or fallback, 18, 120)
	local cx, cy = zone.x, zone.y
	local centerProgress = cx * attack

	-- Normalised ellipse test (scale > 1 widens the zone).
	local function inside(x, y, scale)
		local dp = (x * attack - centerProgress) / (rx * scale)
		local dl = (y - cy) / (ry * scale)
		return dp * dp + dl * dl <= 1
	end
	-- Pull any point back onto the zone boundary.
	local function project(x, y)
		local dp = (x * attack - centerProgress) / rx
		local dl = (y - cy) / ry
		local d = math.sqrt(dp * dp + dl * dl)
		if d > 1 then
			dp, dl = dp / d, dl / d
		end
		return clamp((centerProgress + dp * rx) * attack, -self.playerBoundX, self.playerBoundX),
			clamp(cy + dl * ry, -self.playerBoundY, self.playerBoundY)
	end

	local candidates, seen = {}, {}
	local function add(x, y)
		x, y = project(x, y)
		local key = tostring(math.floor(x * 10 + 0.5)) .. ":" .. tostring(math.floor(y * 10 + 0.5))
		if not seen[key] then
			seen[key] = true
			table.insert(candidates, { x = x, y = y })
		end
	end
	local alreadyInZone = inside(me.x, me.y, 0.82)
	if alreadyInZone then
		add(me.x, me.y)
	end
	add(cx, cy)
	for ring = 1, 2 do
		local k = ring == 1 and 0.48 or 0.88
		for index = 0, 7 do
			local angle = index * math.pi / 4
			add((centerProgress + math.cos(angle) * rx * k) * attack, cy + math.sin(angle) * ry * k)
		end
	end

	local plan = frame.plans and frame.plans[me.team]
	local ball = frame.ball
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local rivalCarrier = plan and plan.possessionTeam ~= nil and plan.possessionTeam ~= me.team
		and plan.carrier or nil

	-- Defence: what is inside (or at the edge of) my zone? Rivals other than the carrier are threats;
	-- a rival that a teammate is clearly closer to is that teammate's job (hand-over).
	local threats = {}
	if phase == "defend" then
		for _, opponent in pairs(frame.players) do
			if opponent.team ~= me.team and (not rivalCarrier or opponent.slot ~= rivalCarrier.slot)
				and inside(opponent.x, opponent.y, 1.25) then
				local depth = (opponent.x - ownGoalX) * attack
				local danger = clamp(1.45 - depth / 330, 0.45, 1.45)
				local mine = dist(opponent.x - me.x, opponent.y - me.y)
				local best = mine
				for _, mate in pairs(frame.players) do
					if mate.team == me.team and mate.slot ~= me.slot then
						best = math.min(best, dist(mate.x - opponent.x, mate.y - opponent.y))
					end
				end
				table.insert(threats, {
					player = opponent,
					danger = danger,
					weight = mine <= best + 18 and 1 or 0.45,
				})
			end
		end
		-- Ideal points that the scoring below can choose (projected into the zone).
		for _, threat in ipairs(threats) do
			local t = threat.player
			if rivalCarrier then
				add(rivalCarrier.x + (t.x - rivalCarrier.x) * 0.58 - attack * 8,
					rivalCarrier.y + (t.y - rivalCarrier.y) * 0.58)
			end
			local gx, gy = unit(ownGoalX - t.x, -t.y)
			add(t.x + gx * 34, t.y + gy * 34)
		end
		if rivalCarrier and inside(rivalCarrier.x, rivalCarrier.y, 1.15) then
			local gx, gy = unit(ownGoalX - rivalCarrier.x, -rivalCarrier.y)
			add(rivalCarrier.x + gx * 88, rivalCarrier.y + gy * 88)
		end
		add(ball.x + (ownGoalX - ball.x) * 0.45, ball.y + (0 - ball.y) * 0.45)
	end

	local source = carrier or frame.ball
	local function score(point)
		local nearestOpponent, nearestMate = 145, math.huge
		for _, player in pairs(frame.players) do
			if player.team ~= me.team then
				nearestOpponent = math.min(nearestOpponent, dist(player.x - point.x, player.y - point.y))
			elseif player.slot ~= me.slot then
				nearestMate = math.min(nearestMate, dist(player.x - point.x, player.y - point.y))
			end
		end

		local value
		if phase == "defend" then
			value = 0
			-- Coverage of the best threat: cut the carrier's pass, or stand goal-side of the rival.
			local bestCover = 0
			for _, threat in ipairs(threats) do
				local t = threat.player
				local cover = 0
				if rivalCarrier then
					local lx, ly = t.x - rivalCarrier.x, t.y - rivalCarrier.y
					local length = dist(lx, ly)
					if length > 20 then
						local ux, uy = lx / length, ly / length
						local px, py = point.x - rivalCarrier.x, point.y - rivalCarrier.y
						local along = px * ux + py * uy
						local across = math.abs(px * uy - py * ux)
						if along > length * 0.12 and along < length * 0.92 then
							cover = math.max(cover, clamp(1 - across / 40, 0, 1) * 30)
						end
					end
				end
				local gx, gy = unit(ownGoalX - t.x, -t.y)
				local markGap = dist(point.x - (t.x + gx * 34), point.y - (t.y + gy * 34))
				cover = math.max(cover, clamp(1 - markGap / 60, 0, 1) * 20)
				bestCover = math.max(bestCover, cover * threat.danger * threat.weight)
			end
			value += bestCover
			-- Second defender: behind whoever presses, on the carrier -> our goal line.
			if rivalCarrier and inside(rivalCarrier.x, rivalCarrier.y, 1.15) then
				local gx, gy = unit(ownGoalX - rivalCarrier.x, -rivalCarrier.y)
				local qx, qy = rivalCarrier.x + gx * 88, rivalCarrier.y + gy * 88
				value += clamp(1 - dist(point.x - qx, point.y - qy) / 75, 0, 1) * 26
			end
			-- Between the ball and our goal when nothing else asks for this bot.
			local lineGap = segmentGap(point.x, point.y, ball.x, ball.y, ownGoalX, 0)
			value += clamp(1 - lineGap / 80, 0, 1) * (#threats == 0 and 18 or 8)
			-- Do not stand on the rival, do not stack on a teammate.
			if nearestOpponent < 24 then
				value -= (24 - nearestOpponent) * 0.5
			end
			if nearestMate < 56 then
				value -= (56 - nearestMate) * 0.9
			end
			value -= dist(point.x - cx, point.y - cy) * 0.08
		else
			value = clamp(nearestOpponent, 0, 145) * 0.30
			if nearestMate < 68 then
				value -= (68 - nearestMate) * 0.9
			elseif nearestMate < 180 then
				value += 4
			else
				value -= math.min(12, (nearestMate - 180) * 0.08)
			end

			if source then
				local dx, dy = point.x - source.x, point.y - source.y
				local gap = dist(dx, dy)
				if gap < 62 then
					value -= (62 - gap) * 0.55
				elseif gap <= 225 then
					value += 10
				else
					value -= (gap - 225) * 0.16
				end
				value += clamp(dx * attack, -85, 145) * 0.10
				if gap > 1 then
					local ux, uy = dx / gap, dy / gap
					local clearance = 82
					local lookahead = math.min(12, math.ceil(self:passTravelTicks(gap) * 0.5))
					for _, opponent in pairs(frame.players) do
						if opponent.team ~= me.team then
							local ox, oy = projectedPosition(opponent, lookahead, self.playerDamping)
							local rx2, ry2 = ox - source.x, oy - source.y
							local along = rx2 * ux + ry2 * uy
							if along > 0 and along < gap then
								local across = math.abs(rx2 * uy - ry2 * ux)
								clearance = math.min(clearance, across - (opponent.radius or 15) - 12)
							end
						end
					end
					value += clamp(clearance, -42, 82) * 0.52
				end
			end
		end
		value -= dist(point.x - me.x, point.y - me.y) * 0.14
		return value
	end

	local best, bestScore
	for _, point in ipairs(candidates) do
		local value = score(point)
		if bestScore == nil or value > bestScore then
			best, bestScore = point, value
		end
	end
	local stayed = false
	if alreadyInZone then
		local currentScore = score({ x = me.x, y = me.y })
		local advantage = phase == "defend" and ZONE_STAY_ADVANTAGE_DEFEND or ZONE_STAY_ADVANTAGE
		if best == nil or bestScore < currentScore + advantage then
			best = { x = me.x, y = me.y }
			stayed = true
		end
	end
	best = best or { x = cx, y = cy }

	-- A bot that stays keeps a FIXED rest anchor: the human drift (moveTo) oscillates around it
	-- instead of walking the bot around the zone.
	if stayed then
		local held = bot.holdAnchor
		if held == nil or dist(held.x - me.x, held.y - me.y) > 16 or not inside(held.x, held.y, 0.9) then
			held = { x = me.x, y = me.y }
			bot.holdAnchor = held
		end
		best = { x = held.x, y = held.y }
	else
		bot.holdAnchor = nil
	end

	-- Read by moveTo in this same decision: how much human drift this target may carry.
	local amplitude = HUMANIZE and math.min(HUMAN_WANDER, math.min(rx, ry) * 0.12) or 0
	bot.zoneWander = stayed and amplitude or amplitude * 0.5
	bot.zoneWanderTick = frame.tick

	bot.zoneDecisionCount = (bot.zoneDecisionCount or 0) + 1
	if dist(best.x - me.x, best.y - me.y) > 8 then
		bot.zoneRepositionCount = (bot.zoneRepositionCount or 0) + 1
	end
	bot.lastZoneTarget = {
		x = best.x, y = best.y, centerX = cx, centerY = cy, radius = math.max(rx, ry),
		rx = rx, ry = ry,
	}
	return best
end
-- Return one shared tactical plan for every bot on a team.
-- Production uses no dedicated goalkeeper; the deepest libero owns the last defensive line.
-- A keeper remains available through useKeeper for alternate modes and regression coverage.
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

	local sticky = self.teamState[team]
	local keeperSlot = self.useKeeper and #bots >= 2 and bots[#bots].slot or nil
	local passReceiverSlot = nil
	local plannedReceiverSlot = nil
	local passPlan = nil
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local rivalHasBall = frame.possessionTeam ~= nil and frame.possessionTeam ~= team

	-- Assign the receiver before the kick, then confirm the same lane after release.
	if frame.possessionTeam == nil or frame.possessionTeam == team then
		local ballSpeed = dist(frame.ball.vx or 0, frame.ball.vy or 0)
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
					local targetX = intent.targetX or receiver.x
					local targetY = intent.targetY or receiver.y
					local sourceX, sourceY = intent.sourceX or frame.ball.x, intent.sourceY or frame.ball.y
					local routeX, routeY = targetX - sourceX, targetY - sourceY
					local routeLength = dist(routeX, routeY)
					if routeLength > 1 then
						local ux, uy = routeX / routeLength, routeY / routeLength
						local travelledX, travelledY = frame.ball.x - sourceX, frame.ball.y - sourceY
						local travelled = travelledX * ux + travelledY * uy
						local laneError = math.abs(travelledX * uy - travelledY * ux)
						local along = (frame.ball.vx or 0) * ux + (frame.ball.vy or 0) * uy
						local across = math.abs((frame.ball.vx or 0) * uy - (frame.ball.vy or 0) * ux)
						local carrierStillInControl = frame.carrier and frame.carrier.slot == passer.slot
						local inFlight = not frame.carrier and ballSpeed > 1.2 and travelled > 6
							and travelled <= routeLength + 65 and laneError <= 34
							and along > 1.0 and across <= math.max(1.2, along * 0.7)
						if carrierStillInControl then
							-- A fast dribble can follow the planned route; do not treat it as a released pass.
							plannedReceiverSlot = receiver.slot
							passPlan = {
								passerSlot = passer.slot, receiverSlot = receiver.slot,
								targetX = targetX, targetY = targetY, inFlight = false,
							}
							break
						elseif inFlight then
							passReceiverSlot = receiver.slot
							plannedReceiverSlot = receiver.slot
							passPlan = {
								passerSlot = passer.slot, receiverSlot = receiver.slot,
								targetX = targetX, targetY = targetY, inFlight = true,
							}
							break
						end
					end
				end
			end
		end
	end

	-- Only a configured keeper owns the box as a permanent role. Without one, the
	-- team shares the defensive work and the libero becomes the last line as needed.
	local keeperEngaged = false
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
	if frame.possessionTeam ~= team and not passReceiverSlot and not keeperEngaged then
		for _, player in ipairs(bots) do
			if player.slot ~= keeperSlot then
				local target, sampleTick, eta = self:findInterception(frame, player)
				local score = eta + sampleTick * 0.035
					+ self:pressPenalty(sticky, player.slot, frame, attack)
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

	-- Keep one presser through near-equal races; swap only when another bot has a real advantage.
	if pressCandidate and sticky.pressSlot and sticky.pressSlot ~= pressCandidate.slot then
		local incumbent
		for _, player in ipairs(bots) do
			if player.slot == sticky.pressSlot and player.slot ~= keeperSlot then
				incumbent = player
				break
			end
		end
		if incumbent then
			local target, sampleTick, eta = self:findInterception(frame, incumbent)
			local score = eta + sampleTick * 0.035
				+ self:pressPenalty(sticky, incumbent.slot, frame, attack)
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

	-- A human is not a fixed role. They only take the first contest when their
	-- current movement shows intent, or they are already close enough to touch.
	-- A stationary human outside contact range must not make every bot wait for them.
	local humanHasPriority = false
	local humanPressSlot = nil
	local humanBestEta = math.huge
	local humanBestDistance = math.huge
	local humanCarrier = frame.carrier and frame.carrier.team == team and not frame.carrier.isBot
		and frame.carrier or nil
	for _, human in ipairs(humans) do
		local _, _, eta = self:findInterception(frame, human)
		local dx, dy = frame.ball.x - human.x, frame.ball.y - human.y
		local initialDistance = dist(dx, dy)
		local ux, uy = unit(dx, dy)
		local vx, vy = human.vx or 0, human.vy or 0
		local speed = dist(vx, vy)
		local velocityTowardBall = vx * ux + vy * uy
		local alreadyContesting = initialDistance <= CONTROL_RADIUS + 16
		local movingIntoContest = speed >= 0.55 and velocityTowardBall >= 0.35
		-- A human standing still next to a still ball is not about to play it forever.
		sticky.humanStill = sticky.humanStill or {}
		local ballIsStill = dist(frame.ball.vx or 0, frame.ball.vy or 0) < 0.6
		if speed < 0.3 and ballIsStill then
			sticky.humanStill[human.slot] = sticky.humanStill[human.slot] or frame.tick
		else
			sticky.humanStill[human.slot] = nil
		end
		local stillTicks = sticky.humanStill[human.slot] and frame.tick - sticky.humanStill[human.slot] or 0
		local hasIntent = (alreadyContesting or movingIntoContest) and stillTicks < HUMAN_IDLE_TICKS
		if hasIntent and initialDistance <= PRESSURE_RADIUS + 25 then
			if eta < humanBestEta - 1e-4
				or (math.abs(eta - humanBestEta) <= 1e-4 and initialDistance < humanBestDistance) then
				humanBestDistance = initialDistance
				humanBestEta = eta
				humanPressSlot = human.slot
			end
		end
	end
	if frame.possessionTeam ~= team and humanPressSlot
		and (pressEta == nil or humanBestEta <= pressEta + (sticky.humanPriority and 14 or 6)) then
		humanHasPriority = true
	end
	sticky.humanPriority = humanHasPriority

	local pressSlot = nil
	if frame.possessionTeam ~= team and not humanHasPriority and pressCandidate then
		pressSlot = pressCandidate.slot
	end

	-- One bot becomes a moving outlet/cover around an active human. The remaining
	-- bots keep their independent shape, marks and defensive responsibilities.
	local humanFocus = humanCarrier or (humanHasPriority and frame.players[humanPressSlot] or nil)
	local humanFocusMode = humanCarrier and "carry"
		or humanFocus and (rivalHasBall and "defend" or "press") or nil
	local humanSupportSlot, humanSupportTarget = nil, nil
	if humanFocus then
		local idealGap = humanFocusMode == "carry" and 122 or 132
		local candidateScores = {}
		local bestSupportScore
		for _, botPlayer in ipairs(bots) do
			if botPlayer.slot ~= keeperSlot and botPlayer.slot ~= pressSlot
				and botPlayer.slot ~= plannedReceiverSlot then
				local gap = dist(botPlayer.x - humanFocus.x, botPlayer.y - humanFocus.y)
				local opponentSpace = 150
				for _, opponent in ipairs(opponents) do
					opponentSpace = math.min(opponentSpace,
						dist(opponent.x - botPlayer.x, opponent.y - botPlayer.y))
				end
				local score = math.abs(gap - idealGap) * 0.62
					+ math.max(0, 58 - opponentSpace) * 0.48
				if botPlayer.slot == sticky.humanSupportSlot then
					score -= 10
				end
				candidateScores[botPlayer.slot] = score
				if bestSupportScore == nil or score < bestSupportScore then
					humanSupportSlot, bestSupportScore = botPlayer.slot, score
				end
			end
		end
		local previous = sticky.humanSupportSlot
		if previous and candidateScores[previous] and humanSupportSlot ~= previous
			and candidateScores[previous] <= (bestSupportScore or math.huge) + 15 then
			humanSupportSlot = previous
		end
		sticky.humanSupportSlot = humanSupportSlot
	else
		sticky.humanSupportSlot = nil
	end

	-- Mark the most goal-side opponents first. The presser handles the carrier;
	-- the remaining bots cover runners instead of all collapsing on the ball.
	local markable = {}
	for _, opponent in ipairs(opponents) do
		if not (rivalHasBall and frame.carrier and opponent.slot == frame.carrier.slot) then
			table.insert(markable, opponent)
		end
	end
	local coverBots = {}
	for _, player in ipairs(bots) do
		if player.slot ~= keeperSlot and player.slot ~= pressSlot
			and player.slot ~= humanSupportSlot then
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

	local plan = {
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
		plannedReceiverSlot = plannedReceiverSlot,
		passPlan = passPlan,
		humanHasPriority = humanHasPriority,
		humanPressSlot = humanPressSlot,
		marks = marks,
		blockerSlot = blockerSlot,
		humanFocus = humanFocus,
		humanFocusMode = humanFocusMode,
		humanFocusSlot = humanFocus and humanFocus.slot or nil,
		humanSupportSlot = humanSupportSlot,
	}
	if humanFocus and humanSupportSlot then
		local supportPlayer = frame.players[humanSupportSlot]
		local supportBot = self.bots[humanSupportSlot]
		if supportPlayer and supportBot then
			humanSupportTarget = self:humanOutletTarget(
				frame, supportPlayer, supportBot, attack, humanFocus, humanFocusMode
			)
			plan.humanSupportTarget = humanSupportTarget
		end
	end
	if not self.useKeeper then
		plan.shape = self:buildShape(frame, team, attack, plan, sticky)
	end
	return plan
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
	-- Human drift: only when opportunityTarget asked for it in this very decision (calm zone roles).
	if bot.zoneWanderTick == frame.tick and (bot.zoneWander or 0) > 0 then
		spaced = self:wander(bot, frame.tick, spaced, bot.zoneWander)
	end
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
	return { x = x, y = y, kick = false, settled = dist(spaced.x - me.x, spaced.y - me.y) <= 38 }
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

	-- The longer the bot has been trying to line up, the more tolerant the kicking cone becomes.
	local patience = clamp((frame.tick - (bot.chaseStart or frame.tick)) / FRUSTRATION_TICKS, 0, 1)
	local slack = 1 + patience * 0.75
	local aligned
	if charging then
		-- A tackle may touch the ball immediately, but not send it back towards our own goal.
		aligned = gap > 1e-6 and (dx * attackDir) >= -0.3 * gap
	elseif contested then
		aligned = forward > 6 and lateral <= forward * 0.6 * slack
	else
		aligned = forward > 10 and lateral <= math.max(7, forward * 0.32) * slack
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

-- Give an active human one nearby support option without assuming their role or
-- path. The bot reads the human's actual movement, scores several outlet pockets,
-- and keeps a soft side preference so the support lane does not oscillate.
function BotAI:humanOutletTarget(frame, me, bot, attack, human, mode)
	local vx, vy = human.vx or 0, human.vy or 0
	local speed = dist(vx, vy)
	local headingX, headingY
	if mode == "defend" then
		local ownGoalX = attack == 1 and self.profile.Goals.leftX or self.profile.Goals.rightX
		headingX, headingY = unit(ownGoalX - human.x, -human.y)
	elseif speed >= 0.55 then
		headingX, headingY = unit(vx, vy)
	elseif mode == "press" then
		headingX, headingY = unit(frame.ball.x - human.x, frame.ball.y - human.y)
	else
		headingX, headingY = attack, 0
	end
	if headingX == 0 and headingY == 0 then
		headingX, headingY = attack, 0
	end
	local sideX, sideY = -headingY, headingX
	local candidates = {
		{ forward = 92, lateral = 72 },
		{ forward = 112, lateral = -72 },
		{ forward = 148, lateral = 0 },
		{ forward = 28, lateral = 122 },
		{ forward = 28, lateral = -122 },
		{ forward = -72, lateral = 86 },
		{ forward = -72, lateral = -86 },
		{ forward = 72, lateral = 0 },
	}
	local best, bestScore, bestSide
	for _, candidate in ipairs(candidates) do
		local x = clamp(human.x + headingX * candidate.forward + sideX * candidate.lateral,
			-FIELD_X + 48, FIELD_X - 48)
		local y = clamp(human.y + headingY * candidate.forward + sideY * candidate.lateral,
			-FIELD_Y + 32, FIELD_Y - 32)
		local humanGap = dist(x - human.x, y - human.y)
		local nearestOpponent, nearestMate = 160, math.huge
		local laneClearance = 86
		local routeX, routeY = x - human.x, y - human.y
		local routeLength = math.max(1, dist(routeX, routeY))
		local routeUx, routeUy = routeX / routeLength, routeY / routeLength
		for _, other in pairs(frame.players) do
			if other.team ~= me.team then
				nearestOpponent = math.min(nearestOpponent, dist(other.x - x, other.y - y))
				local ox, oy = other.x - human.x, other.y - human.y
				local along = ox * routeUx + oy * routeUy
				if along > 0 and along < routeLength then
					local across = math.abs(ox * routeUy - oy * routeUx)
					laneClearance = math.min(laneClearance, across - (other.radius or 15) - 12)
				end
			elseif other.slot ~= me.slot and other.slot ~= human.slot then
				nearestMate = math.min(nearestMate, dist(other.x - x, other.y - y))
			end
		end
		local score = 38 - math.abs(humanGap - 126) * 0.28
		score += clamp(nearestOpponent, 0, 150) * 0.38
		score += clamp(laneClearance, -38, 76) * 0.46
		score -= math.max(0, 72 - nearestMate) * 0.72
		score -= dist(x - me.x, y - me.y) * 0.12
		score += clamp((x - human.x) * attack, -85, 150) * 0.09
		if mode == "press" then
			score += clamp((x - frame.ball.x) * attack, -80, 150) * 0.07
		end
		local chosenSide = candidate.lateral >= 0 and 1 or -1
		if bot.outletSide == chosenSide then
			score += 5
		end
		if bestScore == nil or score > bestScore then
			best, bestScore, bestSide = { x = x, y = y }, score, chosenSide
		end
	end
	bot.outletSide = bestSide or bot.outletSide
	best = best or { x = human.x + attack * 110, y = human.y + 75 }
	best.radius = 36
	return best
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
		local targetX = carrier.x + gx * standOff
		local targetY = carrier.y + gy * standOff
		local entry = plan.shape and plan.shape.members and plan.shape.members[me.slot]
		local roleProfile = entry and SUBROLE_SHAPE[entry.sub]
		if roleProfile then
			targetX = clamp(targetX * attack, roleProfile.band[1], roleProfile.band[2]) * attack
		end
		return {
			x = clamp(targetX, -FIELD_X + 48, FIELD_X - 48),
			y = clamp(targetY, -FIELD_Y + 32, FIELD_Y - 32),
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

function BotAI:passTravelTicks(distance)
	local speed = math.max(0.5, self.ballKickSpeed or 5)
	local damping = clamp(self.ballDamping or 0.99, 0.90, 1)
	local travelled = 0
	for tick = 1, PASS_FLIGHT_LIMIT do
		travelled += speed
		if travelled >= distance then
			return tick
		end
		speed *= damping
	end
	return PASS_FLIGHT_LIMIT
end

function BotAI:findPass(frame, me, mates, attack, bot)
	local best, bestScore
	for _, mate in ipairs(mates) do
		if mate.slot ~= me.slot then
			local initialGap = dist(mate.x - frame.ball.x, mate.y - frame.ball.y)
			local travelTicks = self:passTravelTicks(initialGap)
			local targetX, targetY = projectedPosition(mate, math.min(travelTicks, 14), self.playerDamping)
			local dx, dy = targetX - frame.ball.x, targetY - frame.ball.y
			local d, progress = dist(dx, dy), dx * attack
			-- Evaluate the receiver's projected arrival pocket and the likely interception lane.
			if d >= 58 and d <= 275 and progress >= -85 and progress <= 235 then
				local arrivalTicks = math.min(travelTicks, 16)
				local space = 160
				for _, opponent in pairs(frame.players) do
					if opponent.team ~= me.team then
						local ox, oy = projectedPosition(opponent, arrivalTicks, self.playerDamping)
						space = math.min(space, dist(ox - targetX, oy - targetY))
					end
				end

				local passUx, passUy = unit(dx, dy)
				local laneClearance = 85
				local blockerTicks = math.min(12, math.ceil(travelTicks * 0.5))
				for _, blocker in pairs(frame.players) do
					if blocker.slot ~= me.slot and blocker.slot ~= mate.slot then
						local bx, by = projectedPosition(blocker, blockerTicks, self.playerDamping)
						local ox, oy = bx - frame.ball.x, by - frame.ball.y
						local along = ox * passUx + oy * passUy
						if along > 0 and along < d then
							local across = math.abs(ox * passUy - oy * passUx)
							local reactionMargin = math.min(12, travelTicks * 0.12)
							laneClearance = math.min(laneClearance,
								across - (blocker.radius or 15) - 12 - reactionMargin)
						end
					end
				end

				local score = clamp(progress, -85, 150) * 0.40
					+ clamp(space, 0, 150) * 0.36
					+ clamp(laneClearance, -42, 78) * 0.62
					- d * 0.085
					- math.max(0, travelTicks - 45) * 0.18
				if progress < -5 then
					score -= 12 + math.abs(progress) * 0.38
				end
				if not mate.isBot then
					-- Help a human only when their movement or arrival pocket shows
					-- that the pass is useful. A stationary/unavailable player gets no
					-- automatic preference over a better bot option.
					local humanUx, humanUy = unit(targetX - mate.x, targetY - mate.y)
					local humanSpeed = dist(mate.vx or 0, mate.vy or 0)
					local movingIntoPocket = humanSpeed >= 0.5
						and (mate.vx or 0) * humanUx + (mate.vy or 0) * humanUy >= 0.25
					local humanHelp = bot and bot.temperament and bot.temperament.humanHelp or 1
					if movingIntoPocket and space >= 42 and laneClearance >= -5 then
						score += 5 * humanHelp
					elseif space >= 78 and laneClearance >= 24 then
						score += 2 * humanHelp
					end
				end
				if space < 38 then
					score -= (38 - space) * 1.2
				end

				if bestScore == nil or score > bestScore then
					bestScore = score
					best = {
						x = targetX,
						y = targetY,
						targetX = targetX,
						targetY = targetY,
						travelTicks = travelTicks,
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

	local targetX = clamp(ball.x + attack * 125, -FIELD_X + 20, FIELD_X - 20)
	local targetY = clamp(ball.y + bestSide * 52, -FIELD_Y + 30, FIELD_Y - 30)
	if (targetX - ball.x) * attack < 24 then
		-- There is no room ahead at the end line: cut across the goal face instead of circling backwards.
		targetX = clamp(ball.x + attack * 24, -self.playerBoundX, self.playerBoundX)
		targetY = clamp(ball.y - (ball.y >= 0 and 1 or -1) * 70, -FIELD_Y + 30, FIELD_Y - 30)
	end
	return { x = targetX, y = targetY, side = bestSide }
end

function BotAI:attack(frame, me, bot, attack, mates, opponents)
	local ball = frame.ball
	local goalX = attack == 1 and self.profile.Goals.rightX or self.profile.Goals.leftX
	local goalDistance = math.abs(goalX - ball.x)
	local shotY, shotClearance, shotScore, shotGoalX = self:selectShot(frame, me, attack, opponents, bot)
	local pass, passScore = self:findPass(frame, me, mates, attack, bot)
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
		if not receiver or receiver.team ~= me.team or not pass or passScore == nil
			or passScore < (intent.score or 38) - 18 then
			refreshIntent = true
		elseif pass.receiverSlot ~= intent.receiverSlot and passScore > (intent.score or 0) + 10 then
			refreshIntent = true
		elseif pass.receiverSlot == intent.receiverSlot then
			intent.targetX, intent.targetY = pass.targetX, pass.targetY
			intent.score, intent.travelTicks = passScore, pass.travelTicks
		end
	end
	if stuck then
		refreshIntent = true
	end

	if refreshIntent then
		local rivalGap = math.huge
		for _, rival in ipairs(opponents) do
			rivalGap = math.min(rivalGap, dist(rival.x - ball.x, rival.y - ball.y))
		end
		local heldFor = frame.tick - (bot.possessionSince or frame.tick)
		local pressured = rivalGap < 78
		local temperament = bot.temperament
		local passThreshold = (stuck and 25 or pressured and 28 or heldFor > 36 and 33 or 39)
			+ (temperament and temperament.passEagerness or 0)
		local shouldPass = pass and passScore
			and passScore > passThreshold
			and (stuck or goalDistance > 185 or shotClearance <= 8 or shotScore < 8)
		if shouldPass then
			bot.attackIntent = {
				kind = "pass",
				receiverSlot = pass.receiverSlot,
				sourceX = ball.x,
				sourceY = ball.y,
				targetX = pass.targetX,
				targetY = pass.targetY,
				score = passScore,
				travelTicks = pass.travelTicks,
				noiseX = self:aimError(bot, 0.35),
				noiseY = self:aimError(bot, 0.35),
			}
		elseif goalDistance <= shotRange
			and shotClearance > 12 + (temperament and temperament.shotPatience or 0) then
			bot.attackIntent = { kind = "shot", y = clamp(shotY + self:aimError(bot, 1), -shotLimit, shotLimit) }
		elseif goalDistance <= 155
			and shotClearance > -12 + (temperament and temperament.shotPatience or 0) then
			bot.attackIntent = { kind = "shot", y = clamp(shotY + self:aimError(bot, 1), -shotLimit, shotLimit) }
		else
			local preferredSide = stuck and intent and intent.kind == "dribble"
				and -(intent.side or 1) or nil
			local dribble = self:dribbleTarget(frame, me, bot, attack, opponents, preferredSide)
			bot.attackIntent = { kind = "dribble", side = dribble.side }
		end
		bot.attackIntentAt = frame.tick
		bot.attackIntentUntil = frame.tick
			+ (bot.attackIntent.kind == "pass" and 54 or (stuck and 12 or 18))
		bot.attackStuckSamples = 0
	end

	intent = bot.attackIntent

	-- Where does this carrier really want to send the ball?
	local aimX, aimY, aimMode
	if intent and intent.kind == "pass" then
		local receiver = frame.players[intent.receiverSlot]
		if receiver and receiver.team == me.team then
			local targetX = clamp(intent.targetX or receiver.x, -self.playerBoundX, self.playerBoundX)
			local targetY = clamp(intent.targetY or receiver.y, -self.playerBoundY, self.playerBoundY)
			aimX, aimY = targetX + (intent.noiseX or 0), targetY + (intent.noiseY or 0)
		end
	end
	if aimX == nil and intent and intent.kind == "shot" then
		aimX, aimY = shotGoalX, intent.y or shotY
	end
	if aimX == nil then
		local dribble = self:dribbleTarget(frame, me, bot, attack, opponents, intent and intent.side or nil)
		aimX, aimY, aimMode = dribble.x, dribble.y, "carry"
	end

	-- In front of our own goal never play the ball backwards: clear it forward instead.
	local ownGoalX = attack == 1 and self.profile.Goals.leftX or self.profile.Goals.rightX
	if (ball.x - ownGoalX) * attack <= OWN_GOAL_DANGER_DEPTH and (aimX - ball.x) * attack < 0 then
		aimX, aimY = self:clearanceTarget(frame, attack, opponents)
		aimMode = nil
	end

	local guard = self:ownGoalGuard(frame, me, bot, attack, { opponents = opponents }, true, aimX, aimY)
	if guard then
		return guard
	end
	return self:approachBall(frame, me, bot, aimX, aimY, aimMode)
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
			x = clamp(predictedX + gx * MARK_DISTANCE, -FIELD_X, FIELD_X),
			y = clamp(predictedY + gy * MARK_DISTANCE, -FIELD_Y + 25, FIELD_Y - 25),
		}
	end

	return frame.ball
end

-- Own-goal guard. In our danger zone, get behind the ball relative to the direction the bot really wants
-- to play it. If that approach keeps failing, stop orbiting and clear the ball safely for a short period.
-- aimX / aimY are optional; loose-ball callers keep the traditional clearance direction.
function BotAI:ownGoalGuard(frame, me, bot, attack, plan, orbitOnly, aimX, aimY)
	local ball = frame.ball
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local ballDepth = (ball.x - ownGoalX) * attack
	if ballDepth > OWN_GOAL_DANGER_DEPTH then
		bot.orbitDir, bot.orbitSince = nil, nil
		return nil
	end

	local clearX, clearY = self:clearanceTarget(frame, attack, plan and plan.opponents or {})
	-- The walk round the ball kept failing: take it out safely instead of walking round it again.
	if frame.tick < (bot.orbitBlockedUntil or 0) then
		return self:approachBall(frame, me, bot, clearX, clearY, "tackle")
	end

	local targetX, targetY = clearX, clearY
	if aimX ~= nil and aimY ~= nil and (aimX - ball.x) * attack >= 0 then
		targetX, targetY = aimX, aimY
	end
	local ux, uy = unit(targetX - ball.x, targetY - ball.y)
	local sum = me.radius + ball.radius
	local dx, dy = ball.x - me.x, ball.y - me.y
	local forward = dx * ux + dy * uy
	local lateral = math.abs(dx * uy - dy * ux)
	if forward > sum * 0.8 and lateral <= math.max(10, forward * 0.45) then
		bot.orbitDir, bot.orbitSince = nil, nil
		if orbitOnly then
			return nil
		end
		return self:approachBall(frame, me, bot, targetX, targetY)
	end

	if bot.orbitSince == nil or frame.tick - (bot.orbitTick or -100) > 12 then
		bot.orbitSince = frame.tick
	end
	if frame.tick - bot.orbitSince > ORBIT_MAX_TICKS then
		bot.orbitSince, bot.orbitDir = nil, nil
		bot.orbitBlockedUntil = frame.tick + ORBIT_BLOCK_TICKS
		return self:approachBall(frame, me, bot, clearX, clearY, "tackle")
	end

	local ring = sum + ORBIT_MARGIN
	local a0 = math.atan2(me.y - ball.y, me.x - ball.x)
	local a1 = math.atan2(-uy, -ux) -- bearing of the spot behind the ball
	local delta = math.atan2(math.sin(a1 - a0), math.cos(a1 - a0))
	if math.abs(delta) > 2.5 or math.abs(delta) < 1e-3 then
		-- Right in front of the ball: pick a side once and keep it, so the bot cannot flip while walking round.
		if bot.orbitDir == nil or frame.tick - (bot.orbitTick or -100) > 40 then
			bot.orbitDir = ball.y > 0 and -1 or 1
			if attack == -1 then
				bot.orbitDir = -bot.orbitDir
			end
		end
		delta = bot.orbitDir * math.max(math.abs(delta), 2.5)
	else
		bot.orbitDir = delta > 0 and 1 or -1
	end
	bot.orbitTick = frame.tick
	local step = clamp(delta, -ORBIT_MAX_STEP, ORBIT_MAX_STEP)
	local gap = dist(me.x - ball.x, me.y - ball.y)
	local radius = math.max(ring, math.min(gap, ring + 40))
	local waypoint = {
		x = clamp(ball.x + math.cos(a0 + step) * radius, -self.playerBoundX, self.playerBoundX),
		y = clamp(ball.y + math.sin(a0 + step) * radius, -self.playerBoundY, self.playerBoundY),
	}
	local x, y = self:steer(me, waypoint, bot, frame.tick)
	return { x = x, y = y, kick = false }
end
function BotAI:looseBallPlay(frame, me, bot, attack, plan)
	local guard = self:ownGoalGuard(frame, me, bot, attack, plan, false)
	if guard then
		bot.engaged = true
		return guard
	end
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
	local ball = frame.ball
	local tick = frame.tick
	local gap = dist(ball.x - me.x, ball.y - me.y)
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local ownDepth = (ball.x - ownGoalX) * attack

	-- Tight marking: stay in range, goal-side, and wait for a reason to go for the ball.
	local reach = me.radius + ball.radius + 18
	local wasEngaged = bot.engaged == true
	if not bot.markSince then
		bot.markSince = tick
		bot.markPatience = MARK_PATIENCE_MIN + math.floor(self:random(bot) * MARK_PATIENCE_SPREAD)
			+ (bot.temperament and bot.temperament.patience or 0)
	end
	local loose = carrier == nil
		or dist(ball.x - carrier.x, ball.y - carrier.y) > carrier.radius + ball.radius + 12
	local ready = tick >= (bot.tackleUntil or 0)
	-- A carrier with a still ball is not going anywhere: do not wait the full marking patience.
	local carrierStill = carrier ~= nil
		and dist(carrier.vx or 0, carrier.vy or 0) < 0.35
		and dist(ball.vx or 0, ball.vy or 0) < 0.6
	if carrierStill then
		bot.stillSince = bot.stillSince or tick
	else
		bot.stillSince = nil
	end
	local idleCarrier = bot.stillSince ~= nil and tick - bot.stillSince >= 45
	local reason = loose or ownDepth < DANGER_DEPTH or idleCarrier
		or tick - bot.markSince >= bot.markPatience
	local engaged
	if wasEngaged then
		engaged = gap <= reach + ENGAGE_EXIT and tick - (bot.engagedSince or tick) < LUNGE_MAX_TICKS
	else
		engaged = ready and reason and gap <= reach
	end
	if engaged and not wasEngaged then
		bot.engagedSince = tick
	end
	if wasEngaged and not engaged then
		-- The duel is over (won, lost or given up): back off and start counting patience again.
		bot.tackleUntil = tick + (idleCarrier and 30 or TACKLE_COOLDOWN)
		bot.markSince = nil
	end
	bot.engaged = engaged

	if engaged then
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
		projected.humanFocus = plan.humanFocus and players[plan.humanFocus.slot] or nil
		if projected.humanFocus and plan.humanSupportSlot then
			local supportPlayer = players[plan.humanSupportSlot]
			local supportBot = self.bots[plan.humanSupportSlot]
			if supportPlayer and supportBot then
				local attack = team == "red" and 1 or -1
				projected.humanSupportTarget = self:humanOutletTarget({
					players = players,
					ball = predictedBall,
				}, supportPlayer, supportBot, attack, projected.humanFocus, plan.humanFocusMode)
			end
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

	-- Distance to the closest rival and to the ball, and where the ball is (for the human touches).
	-- aimError reads bot.rivalGap; without this line the pressure error never applied.
	local nearestRival = math.huge
	for _, other in pairs(frame.players) do
		if other.team ~= me.team then
			nearestRival = math.min(nearestRival, dist(other.x - me.x, other.y - me.y))
		end
	end
	bot.rivalGap = nearestRival
	bot.ballGap = dist(frame.ball.x - me.x, frame.ball.y - me.y)
	bot.faceX, bot.faceY = unit(frame.ball.x - me.x, frame.ball.y - me.y)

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
	if isCarrier then
		bot.possessionSince = bot.possessionSince or frame.tick
	else
		bot.possessionSince = nil
	end
	if not isPresser and not isCarrier then
		bot.engaged = false
	end
	if not isPresser then
		bot.markSince = nil
		bot.stillSince = nil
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
	bot.skill += (desiredSkill - bot.skill) * 0.045 * (bot.temperament and bot.temperament.react or 1)

	self:shapeTarget(frame, me, bot, plan)

	if frame.kickoffTeam and frame.kickoffTeam ~= team then
		if isKeeper then
			bot.role = "keeper"
			return self:keeperPlay(frame, me, bot, attack, plan)
		end
		bot.role = "shape"
		return self:moveTo(frame, me, bot, self:kickoffSpot(me, attack), 0.4)
	end

	if plan.passPlan and plan.passPlan.receiverSlot == bot.slot
		and not isKeeper and not rivalPossession then
		if plan.passPlan.inFlight then
			bot.role = "receive"
			local intercept = self:findInterception(frame, me)
			return self:moveTo(frame, me, bot, intercept, 0.18, 1)
		end
		bot.role = "offer"
		local receiveZone = { x = plan.passPlan.targetX, y = plan.passPlan.targetY, radius = 28 }
		local target = self:opportunityTarget(frame, me, bot, attack, carrier, receiveZone, "attack")
		return self:moveTo(frame, me, bot, target, 0.12, 0.75)
	end

	if plan.humanSupportSlot == bot.slot and plan.humanFocus and plan.humanSupportTarget
		and not isKeeper then
		local mode = plan.humanFocusMode
		bot.role = mode == "carry" and "human-outlet" or mode == "defend" and "human-cover" or "human-outlet"
		local phase = mode == "defend" and "defend" or "attack"
		local target = self:opportunityTarget(frame, me, bot, attack,
			plan.humanFocus, plan.humanSupportTarget, phase)
		return self:moveTo(frame, me, bot, target, 0.16, 0.72)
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
		local spot = self:shapeTarget(frame, me, bot, plan)
		if not spot then
			spot = self:supportTarget(frame, me, bot, attack, carrier)
			spot.radius = ZONE_ATTACK_RADIUS
		end
		local target = self:opportunityTarget(frame, me, bot, attack, carrier, spot, "attack")
		return self:moveTo(frame, me, bot, target, 0.16, 0.68)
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
		local spot = plan.blockerSlot ~= bot.slot and self:shapeTarget(frame, me, bot, plan) or nil
		if not spot then
			-- The shot blocker (libero) owns the lane carrier -> goal as a zone, not as a point.
			spot = self:coverTarget(frame, me, bot, attack, plan)
			spot.rx, spot.ry = ZONE_BLOCKER_RX, ZONE_BLOCKER_RY
			spot.radius = math.max(ZONE_BLOCKER_RX, ZONE_BLOCKER_RY)
		end
		local target = self:opportunityTarget(frame, me, bot, attack, carrier, spot, "defend")
		return self:moveTo(frame, me, bot, target, 0.16, 0.72)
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
		-- The selected outlet already helps the human. The rest of the team keeps
		-- its own lanes instead of copying the human's route.
		bot.role = "shape"
		local spot = self:shapeTarget(frame, me, bot, plan)
		if not spot then
			spot = self:supportTarget(frame, me, bot, attack, nil)
			spot.radius = ZONE_ATTACK_RADIUS
		end
		local zoneTarget = self:opportunityTarget(frame, me, bot, attack, nil, spot, "attack")
		return self:moveTo(frame, me, bot, zoneTarget, 0.18, 0.68)
	end

	bot.role = "shape"
	local spot = self:shapeTarget(frame, me, bot, plan)
	if not spot then
		spot = self:coverTarget(frame, me, bot, attack, plan)
		spot.radius = ZONE_DEFEND_RADIUS
	end
	local phase = plan.shape and plan.shape.phase or "defend"
	local target = self:opportunityTarget(frame, me, bot, attack, nil, spot, phase)
	return self:moveTo(frame, me, bot, target, 0.18, 0.68)
end

-- Slow drift of the point a calm bot aims at: two slow sines, never more than ~1.35 x `amplitude`
-- per axis, and none at all when a rival is on top of the bot.
function BotAI:wander(bot, tick, target, amplitude)
	if not HUMANIZE or amplitude <= 0.1 then
		return target
	end
	if bot.wanderA == nil then
		bot.wanderA = self:random(bot) * 6.2832
		bot.wanderB = self:random(bot) * 6.2832
	end
	local calm = clamp(((bot.rivalGap or 200) - 45) / 60, 0, 1)
	local amp = amplitude * calm * ((bot.temperament and bot.temperament.creativity) or 1)
	local t = tick / 60
	return {
		x = target.x + math.sin(t * 0.83 + bot.wanderA) * amp + math.sin(t * 1.91 + bot.wanderB) * amp * 0.35,
		y = target.y + math.cos(t * 0.61 + bot.wanderB) * amp + math.sin(t * 1.43 + bot.wanderA) * amp * 0.30,
	}
end

-- A "calm" bot has nothing urgent to do: no rival close, ball far away, off-ball role.
function BotAI:isCalm(bot)
	local role = bot.role
	return (role == "cover" or role == "support" or role == "shape")
		and (bot.rivalGap or 0) >= 90 and (bot.ballGap or 0) >= 110
end

-- Which micro-flick (if any) this order may carry. Anything critical returns nil, so the human touch
-- never makes a bot worse at pressing, receiving, kicking or marking closely.
function BotAI:flickMode(bot, decided)
	if not HUMANIZE or decided.kick then
		return nil
	end
	local role = bot.role
	local rivalGap = bot.rivalGap or 0
	local mode = nil
	if (role == "cover" or role == "support" or role == "shape" or role == "offer"
		or role == "human-outlet" or role == "human-cover") and rivalGap >= 60 then
		if decided.settled then
			mode = "idle"
		elseif (role == "cover" or role == "support" or role == "shape")
			and rivalGap >= 120 and (bot.ballGap or 0) >= 100 then
			mode = "run"
		end
	elseif role == "carrier" and rivalGap >= 95 and bot.attackIntent
		and bot.attackIntent.kind == "dribble" then
		mode = "jink"
	end
	if mode then
		decided.fx, decided.fy = bot.faceX or 0, bot.faceY or 0
	end
	return mode
end

-- Replace the output of this tick by a short, legal 8-way keyboard tap. Called from Step for every
-- bot, after the delayed order was turned into a digital input and before it is recorded.
function BotAI:applyMicroFlick(bot, tick, input)
	local mode = HUMANIZE and bot.command.flick or nil
	if mode == nil or input.kick then
		bot.flickUntil = nil
		return
	end
	if bot.flickUntil ~= nil and tick <= bot.flickUntil then
		input.x, input.y = bot.flickX, bot.flickY
		return
	end
	bot.flickUntil = nil
	if bot.nextFlick == nil then
		local expr = (bot.temperament and bot.temperament.expressiveness) or 1
		bot.nextFlick = tick + 25 + math.floor(self:random(bot) * 70 / expr)
	end
	if tick < bot.nextFlick then
		return
	end

	local vx, vy, duration, gap
	if mode == "idle" then
		local fx, fy = bot.command.fx or 0, bot.command.fy or 0
		local roll = self:random(bot)
		local side = self:random(bot) < 0.5 and -1 or 1
		if roll < 0.42 then
			vx, vy = -fy * side, fx * side      -- sidestep, perpendicular to the ball
		elseif roll < 0.68 then
			vx, vy = fx, fy                     -- small nudge towards the ball
		elseif roll < 0.82 then
			vx, vy = -fx, -fy                   -- small step back
		else
			vx, vy = 0, 0                       -- a brief pause: keys released
		end
		duration = 2 + math.floor(self:random(bot) * 3)     -- 2..4 ticks
		gap = FLICK_IDLE_GAP
	else
		local cx, cy = bot.command.x or 0, bot.command.y or 0
		if dist(cx, cy) < 0.4 then
			bot.nextFlick = tick + 20
			return
		end
		cx, cy = unit(cx, cy)
		local side = self:random(bot) < 0.5 and -1 or 1
		if mode == "run" then
			-- Adjacent sector (45 degrees) for a tick or two: a slightly imperfect path.
			local s = 0.7071 * side
			vx, vy = cx * 0.7071 - cy * s, cx * s + cy * 0.7071
			duration = 1 + math.floor(self:random(bot) * 2)  -- 1..2 ticks
			gap = FLICK_RUN_GAP
		else
			-- "jink": a quick side tap while dribbling in free space.
			vx, vy = -cy * side, cx * side
			duration = 2 + math.floor(self:random(bot) * 2)  -- 2..3 ticks
			gap = FLICK_JINK_GAP
		end
	end

	vx, vy = digitalize(vx, vy)
	bot.flickX, bot.flickY = vx, vy
	bot.flickUntil = tick + duration - 1
	local expr = (bot.temperament and bot.temperament.expressiveness) or 1
	-- Higher expressiveness means shorter intervals; low values (e.g. Metronomo) twitch less.
	bot.nextFlick = tick + duration + math.floor(gap[1] / expr)
		+ math.floor(self:random(bot) * (gap[2] - gap[1]) / expr)
	input.x, input.y = vx, vy
end
-- Read-only snapshot of what a bot is doing and why.
function BotAI:describe(slot)
	local bot = self.bots[slot]
	if not bot then
		return nil
	end
	return {
		temperament = bot.temperament and bot.temperament.name or nil,
		role = bot.role, teamRole = bot.teamRole, subRole = bot.subRole, formation = bot.formation,
		intent = bot.attackIntent and bot.attackIntent.kind or nil,
		engaged = bot.engaged, swingSide = bot.swingSide, chargeUntil = bot.chargeUntil,
		orbitDir = bot.orbitDir, orbitSince = bot.orbitSince, orbitBlockedUntil = bot.orbitBlockedUntil,
		rivalGap = bot.rivalGap, ballGap = bot.ballGap,
		humanPriority = self.teamState[bot.team] and self.teamState[bot.team].humanPriority or nil,
	}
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
			bot.command.flick = command.input.flick
			bot.command.fx, bot.command.fy = command.input.fx, command.input.fy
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
				local decided
				-- Rarely a calm bot misses one look at the play (about 80 ms) and repeats its last order.
				-- Never twice in a row, never with a rival or the ball close.
				local lapse = HUMANIZE and bot.lastDecided ~= nil and not bot.lapsedLast
					and self:isCalm(bot) and self:random(bot) < ATTENTION_LAPSE
				bot.lapsedLast = lapse == true
				if lapse then
					decided = bot.lastDecided
				else
					decided = self:decide(oldView, bot)
					decided.flick = self:flickMode(bot, decided)
					bot.lastDecided = decided
				end
				table.insert(bot.pending, {
					due = tick + COMMAND_DELAY,
					input = decided,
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
		-- Micro-flick on top of the order; recorded below, so lagView replays what really happened.
		self:applyMicroFlick(bot, tick, input)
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
