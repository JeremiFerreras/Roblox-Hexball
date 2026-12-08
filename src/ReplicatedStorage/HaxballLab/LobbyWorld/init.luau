-- Shared lobby room. Layout constants plus the physics world, built identically by the
-- authoritative server and by the client prediction so both simulate exactly the same room.
-- Pure Luau: no Roblox services. Logical units and orientation match the stadium (y points up).
--
-- A big open 2D plaza seen from above (the camera follows your disc, it never shows the whole room):
--
--   +y  ┌────────────────────────────────────────────────────────────┐
--       │  [vitrina]        [estatua]  conos             ┌──────────┐ │
--       │  ┌────────────┐                               [ ]  cancha  [ ]  <- mini goals
--       │  │ cinta  ← ← │   (open floor)                 └──────────┘ │
--       │  └────────────┘                                              │
--       │                 · · · ·  <- waiting spots                    │
--   -y  └────────────────────────────────────────────────────────────┘
--
-- The practice court walls only stop the ball (collision mask 1): players walk in and out freely.
-- The treadmill is a floor zone: a disc standing on it is pushed backwards (-x) with a strength set by
-- the belt level (1..10). Obstacles (statue, cones) are fixed discs that stop players and the ball.
local LobbyWorld = {}

LobbyWorld.PlayerCount = 8
-- Epoch used on the wire. The lobby world is never restarted, so it never changes.
LobbyWorld.Id = 1
LobbyWorld.Round = 0

-- Whole room. The camera shows a window of View.HEIGHT units tall, so most of it is off screen at any time.
LobbyWorld.Room = { halfWidth = 900, halfHeight = 520 }

-- Where player discs can stand (walls, sitting in front of the decorated border).
LobbyWorld.Walk = { minX = -860, maxX = 860, minY = -480, maxY = 480 }

-- Practice court: the match pitch (740x340) at 0.6 scale, so it keeps the original proportions, with a
-- goal pocket at each end (mouth 78 = the same 38% of the height as the real 128 of 340).
LobbyWorld.Court = {
	minX = 338,
	maxX = 782,
	minY = 18,
	maxY = 222,
	centerX = 560,
	centerY = 120,
	goalHalfHeight = 39, -- the goal mouth is 78 units tall
	goalDepth = 28,
}

-- Treadmill (cinta de correr): the belt carries discs towards -x. Running +x keeps you in place.
-- Levels 1..10 push with level * step per tick; the runner's own acceleration is 0.1, so level 10
-- (0.09) leaves almost no room to advance.
LobbyWorld.Belt = {
	minX = -720,
	maxX = -440,
	minY = 60,
	maxY = 130,
	levels = 10,
	step = 0.009,
	-- Seconds the belt keeps its level after the last runner left; then it goes back to level 1.
	idleSeconds = 2,
}

function LobbyWorld.onBelt(x, y)
	local belt = LobbyWorld.Belt
	return x >= belt.minX and x <= belt.maxX and y >= belt.minY and y <= belt.maxY
end

-- Clamp to a valid belt level (whole number between 1 and Belt.levels).
function LobbyWorld.clampBeltLevel(level)
	local belt = LobbyWorld.Belt
	if type(level) ~= "number" or level ~= level then
		return 1
	end
	return math.clamp(math.floor(level + 0.5), 1, belt.levels)
end

-- Velocity added each tick (x axis) to a disc standing on the belt at `level`.
function LobbyWorld.beltPush(level)
	return -LobbyWorld.clampBeltLevel(level) * LobbyWorld.Belt.step
end

-- Sets the belt push on every player disc of `world` from its current position. Server and client
-- prediction both call this right before Core.stepWorld, so they stay identical.
function LobbyWorld.applyBelt(world, level)
	local push = LobbyWorld.beltPush(level)
	for _, disc in ipairs(world.discs) do
		if disc.kind == "player" then
			disc.gravityX = LobbyWorld.onBelt(disc.x, disc.y) and push or 0
		end
	end
end

-- Fixed round obstacles: a player statue on its pedestal and a row of training cones.
-- They are discs with no mass, added after the players, so slot order never changes.
LobbyWorld.Obstacles = {
	{ id = "lobby:statue", kind = "statue", x = -80, y = 330, radius = 26 },
}
for index = 0, 5 do
	table.insert(LobbyWorld.Obstacles, {
		id = "lobby:cone:" .. (index + 1),
		kind = "cone",
		x = -380 + index * 100,
		y = -100,
		radius = 7,
	})
end

-- Two team plates on the floor at the top centre (replaced by the JUGAR button in the new lobby UI).
LobbyWorld.Plates = {
	red = { minX = -125, maxX = -15, minY = 400, maxY = 460 },
	blue = { minX = 15, maxX = 125, minY = 400, maxY = 460 },
}

-- "red", "blue" or nil: the plate under a disc centre.
function LobbyWorld.plateAt(x, y)
	for team, plate in pairs(LobbyWorld.Plates) do
		if x >= plate.minX and x <= plate.maxX and y >= plate.minY and y <= plate.maxY then
			return team
		end
	end
	return nil
end

LobbyWorld.BallSpawn = { x = LobbyWorld.Court.centerX, y = LobbyWorld.Court.centerY }

-- Eight waiting spots in the middle of the plaza, in two rows of four. A newcomer takes the freest one.
LobbyWorld.Spawns = {
	{ x = -150, y = -230 }, { x = -50, y = -230 }, { x = 50, y = -230 }, { x = 150, y = -230 },
	{ x = -150, y = -300 }, { x = -50, y = -300 }, { x = 50, y = -300 }, { x = 150, y = -300 },
}

-- The ball counts as "in the goal" once its centre is this far past the goal line.
LobbyWorld.GoalLineMargin = 6

local WALL_BOUNCE_PLAYER = 0.2
local COURT_BOUNCE = 1
local NET_BOUNCE = 0.1

-- Which pocket the ball sits in ("left", "right") or nil. Pure function of the ball position.
function LobbyWorld.goalSide(x, y)
	local court = LobbyWorld.Court
	if math.abs(y - court.centerY) > court.goalHalfHeight then
		return nil
	end
	if x <= court.minX - LobbyWorld.GoalLineMargin then
		return "left"
	elseif x >= court.maxX + LobbyWorld.GoalLineMargin then
		return "right"
	end
	return nil
end

-- True while (x, y) is on the practice court (goal pockets included).
function LobbyWorld.onCourt(x, y)
	local court = LobbyWorld.Court
	return x >= court.minX - court.goalDepth
		and x <= court.maxX + court.goalDepth
		and y >= court.minY
		and y <= court.maxY
end

-- Flat description of the static geometry, shared by the physics and the tests.
function LobbyWorld.geometry(Profile)
	local groups, masks = Profile.CollisionGroups, Profile.CollisionMasks
	local walk, court = LobbyWorld.Walk, LobbyWorld.Court
	local wall, everything, ballOnly = groups.wall, masks.all, groups.ball

	local planes = {
		{ id = "lobby:wall:left", normalX = 1, normalY = 0, offset = walk.minX },
		{ id = "lobby:wall:right", normalX = -1, normalY = 0, offset = -walk.maxX },
		{ id = "lobby:wall:bottom", normalX = 0, normalY = 1, offset = walk.minY },
		{ id = "lobby:wall:top", normalX = 0, normalY = -1, offset = -walk.maxY },
	}
	for _, plane in ipairs(planes) do
		plane.bCoef = WALL_BOUNCE_PLAYER
		plane.collisionGroup = wall
		plane.collisionMask = everything
	end

	local mouthTop = court.centerY + court.goalHalfHeight
	local mouthBottom = court.centerY - court.goalHalfHeight
	local leftBack = court.minX - court.goalDepth
	local rightBack = court.maxX + court.goalDepth
	local function segment(id, x1, y1, x2, y2, bounce)
		return {
			id = "lobby:court:" .. id,
			x1 = x1,
			y1 = y1,
			x2 = x2,
			y2 = y2,
			bCoef = bounce,
			collisionGroup = wall,
			collisionMask = ballOnly,
		}
	end
	local segments = {
		segment("top", court.minX, court.maxY, court.maxX, court.maxY, COURT_BOUNCE),
		segment("bottom", court.minX, court.minY, court.maxX, court.minY, COURT_BOUNCE),
		segment("left:upper", court.minX, court.maxY, court.minX, mouthTop, COURT_BOUNCE),
		segment("left:lower", court.minX, mouthBottom, court.minX, court.minY, COURT_BOUNCE),
		segment("right:upper", court.maxX, court.maxY, court.maxX, mouthTop, COURT_BOUNCE),
		segment("right:lower", court.maxX, mouthBottom, court.maxX, court.minY, COURT_BOUNCE),
		segment("goalL:top", court.minX, mouthTop, leftBack, mouthTop, NET_BOUNCE),
		segment("goalL:back", leftBack, mouthTop, leftBack, mouthBottom, NET_BOUNCE),
		segment("goalL:bottom", leftBack, mouthBottom, court.minX, mouthBottom, NET_BOUNCE),
		segment("goalR:top", court.maxX, mouthTop, rightBack, mouthTop, NET_BOUNCE),
		segment("goalR:back", rightBack, mouthTop, rightBack, mouthBottom, NET_BOUNCE),
		segment("goalR:bottom", rightBack, mouthBottom, court.maxX, mouthBottom, NET_BOUNCE),
	}
	-- A fast kick moves the ball further per tick than its radius, so thin segments alone can be skipped.
	-- Ball-only planes around court + goal pockets are half-spaces: no speed can get through them.
	local function backstop(id, normalX, normalY, offset, bounce)
		return {
			id = "lobby:ball:" .. id,
			normalX = normalX,
			normalY = normalY,
			offset = offset,
			bCoef = bounce,
			collisionGroup = wall,
			collisionMask = ballOnly,
		}
	end
	table.insert(planes, backstop("left", 1, 0, leftBack, NET_BOUNCE))
	table.insert(planes, backstop("right", -1, 0, -rightBack, NET_BOUNCE))
	table.insert(planes, backstop("bottom", 0, 1, court.minY, COURT_BOUNCE))
	table.insert(planes, backstop("top", 0, -1, -court.maxY, COURT_BOUNCE))
	return { planes = planes, segments = segments }
end

function LobbyWorld.install(Core, world, Profile)
	local geometry = LobbyWorld.geometry(Profile)
	for _, plane in ipairs(geometry.planes) do
		Core.addPlane(world, plane)
	end
	for _, segment in ipairs(geometry.segments) do
		Core.addSegment(world, segment)
	end
	return geometry
end

-- Disc order matters to the solver and to the prediction: the ball first, then the eight players, then fixed obstacles.
-- options.enabled[slot] decides which player discs start active (default: none).
-- Returns the world and { ball, players, playerBase } where player `slot` is world.discs[playerBase + slot].
function LobbyWorld.newWorld(Core, Profile, options)
	options = options or {}
	local active = Profile.PhysicsBaseline.active
	local world = Core.newWorld({
		tickRate = Profile.Simulation.tickRate.value,
		useBounds = false,
		solverMode = "classicDiscrete",
	})
	local ball = Core.addDisc(world, {
		id = "ball",
		kind = "ball",
		x = LobbyWorld.BallSpawn.x,
		y = LobbyWorld.BallSpawn.y,
		radius = active.ball.radius,
		invMass = active.ball.invMass,
		damping = active.ball.damping,
		bCoef = active.ball.bounce,
		kickable = true,
		collisionGroup = Profile.CollisionGroups.ball,
	})
	LobbyWorld.install(Core, world, Profile)
	local players = {}
	for slot = 1, LobbyWorld.PlayerCount do
		local spawn = LobbyWorld.Spawns[slot]
		players[slot] = Core.addDisc(world, {
			id = slot,
			kind = "player",
			team = "red",
			x = spawn.x,
			y = spawn.y,
			radius = active.player.radius,
			invMass = active.player.invMass,
			damping = active.player.damping,
			kickDamping = active.player.kickDamping,
			bCoef = active.player.bounce,
			acceleration = active.player.acceleration,
			kickAcceleration = active.player.kickAcceleration,
			kickStrength = active.player.kickStrength,
			kickback = active.player.kickback,
			kickRangeExtra = active.kickRangeExtra,
			collisionGroup = Profile.CollisionGroups.red,
			collisionMask = Profile.CollisionMasks.player,
			enabled = options.enabled ~= nil and options.enabled[slot] == true,
		})
	end
	-- Fixed obstacles come last: they never shift a player's disc index.
	for _, obstacle in ipairs(LobbyWorld.Obstacles) do
		Core.addDisc(world, {
			id = obstacle.id,
			kind = "post",
			x = obstacle.x,
			y = obstacle.y,
			radius = obstacle.radius,
			invMass = 0,
			damping = 1,
			bCoef = 0.5,
			collisionGroup = Profile.CollisionGroups.post,
			collisionMask = Profile.CollisionMasks.post,
		})
	end
	return world, { ball = ball, players = players, playerBase = 1 }
end

return LobbyWorld
