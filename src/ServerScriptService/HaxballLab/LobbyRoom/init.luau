-- Authoritative state of the shared lobby: up to eight players walking around one room, with a
-- practice ball on a small court. No Roblox services, scheduler or transport (LobbyServer wires those).
local Room = {}
Room.__index = Room

-- After a goal the ball stays in the net for a moment, then returns to the centre of the court.
Room.GoalResetTicks = 120
-- Standing this long on a team plate (0.25 s) counts as stepping on it; walking across is not enough.
Room.PlateDwellTicks = 15
-- After a plate fires, the player must step off it before it can fire again.
-- No second goal can be celebrated before this many ticks have passed.
Room.GoalCooldownTicks = 240
-- The treadmill goes back to level 1 this many ticks after the last runner left it.
Room.BeltIdleTicks = 120

local function speed(disc)
	return math.sqrt(disc.vx * disc.vx + disc.vy * disc.vy)
end

-- deps: Core (PhysicsCore2D), Profile (StadiumReference2D), LobbyWorld, Codec (NetCodec).
function Room.new(deps)
	assert(deps and deps.Core and deps.Profile and deps.LobbyWorld and deps.Codec, "Core, Profile, LobbyWorld and Codec are required")
	local world, info = deps.LobbyWorld.newWorld(deps.Core, deps.Profile)
	local self = setmetatable({
		Core = deps.Core,
		LobbyWorld = deps.LobbyWorld,
		Codec = deps.Codec,
		world = world,
		ball = info.ball,
		discs = info.players,
		slotByUser = {},
		userBySlot = {},
		needsKickRelease = {},
		appliedMask = {},
		goalCooldown = 0,
		resetBallAt = nil,
		lastGoal = nil,
		lastTouch = nil,
		goals = 0,
		plateTicks = {},
		plateArmed = {},
		beltLevel = 1, -- treadmill speed, 1..LobbyWorld.Belt.levels
		beltEmptyTicks = 0, -- ticks since the last runner left the belt
	}, Room)
	for slot = 1, deps.LobbyWorld.PlayerCount do
		self.needsKickRelease[slot] = false
		self.appliedMask[slot] = 0
		self.plateTicks[slot] = 0
		self.plateArmed[slot] = true
	end
	return self
end

function Room:count()
	local n = 0
	for _ in pairs(self.userBySlot) do
		n += 1
	end
	return n
end

function Room:isFull()
	return self:count() >= self.LobbyWorld.PlayerCount
end

function Room:slotOf(userId)
	return self.slotByUser[userId]
end

-- The waiting spot farthest from everyone already standing in the room.
function Room:_freestSpawn()
	local best, bestScore = 1, -math.huge
	for index, spawn in ipairs(self.LobbyWorld.Spawns) do
		local nearest = math.huge
		for slot, disc in pairs(self.discs) do
			if disc.enabled then
				local dx, dy = disc.x - spawn.x, disc.y - spawn.y
				nearest = math.min(nearest, math.sqrt(dx * dx + dy * dy))
			end
		end
		if nearest > bestScore then
			best, bestScore = index, nearest
		end
	end
	return self.LobbyWorld.Spawns[best]
end

-- Returns the slot, or nil when the room already holds eight players.
function Room:join(userId)
	local existing = self.slotByUser[userId]
	if existing then
		return existing
	end
	local slot
	for candidate = 1, self.LobbyWorld.PlayerCount do
		if not self.userBySlot[candidate] then
			slot = candidate
			break
		end
	end
	if not slot then
		return nil
	end
	local spawn = self:_freestSpawn()
	local disc = self.discs[slot]
	disc.x, disc.y, disc.vx, disc.vy = spawn.x, spawn.y, 0, 0
	disc.kickHeld, disc.kickArmed, disc.kickCooldown = false, false, 0
	disc.enabled = true
	disc.ownerUserId = userId
	self.slotByUser[userId] = slot
	self.userBySlot[slot] = userId
	self.needsKickRelease[slot] = false
	self.appliedMask[slot] = 0
	self.plateTicks[slot], self.plateArmed[slot] = 0, true
	return slot
end

-- Returns the slot that was freed, or nil when the player was not in the room.
function Room:leave(userId)
	local slot = self.slotByUser[userId]
	if not slot then
		return nil
	end
	local disc = self.discs[slot]
	local park = self.LobbyWorld.Spawns[slot]
	disc.enabled = false
	disc.ownerUserId = nil
	disc.x, disc.y, disc.vx, disc.vy = park.x, park.y, 0, 0
	disc.kickHeld, disc.kickArmed, disc.kickCooldown = false, false, 0
	self.slotByUser[userId] = nil
	self.userBySlot[slot] = nil
	self.needsKickRelease[slot] = false
	self.appliedMask[slot] = 0
	self.plateTicks[slot], self.plateArmed[slot] = 0, true
	if self.lastTouch and self.lastTouch.playerId == slot then
		self.lastTouch = nil
	end
	return slot
end

function Room:resetBall()
	local ball, spawn = self.ball, self.LobbyWorld.BallSpawn
	ball.x, ball.y, ball.vx, ball.vy = spawn.x, spawn.y, 0, 0
	self.resetBallAt = nil
end

-- A runner changes the treadmill speed by `delta` levels (+1 faster, -1 slower). Only a player standing on
-- the belt may do it. Returns the new level, or nil when the request is not valid or nothing changed.
function Room:changeBelt(userId, delta)
	local slot = self.slotByUser[userId]
	if not slot or (delta ~= 1 and delta ~= -1) then
		return nil
	end
	local disc = self.discs[slot]
	if not self.LobbyWorld.onBelt(disc.x, disc.y) then
		return nil
	end
	local level = self.LobbyWorld.clampBeltLevel(self.beltLevel + delta)
	if level == self.beltLevel then
		return nil
	end
	self.beltLevel = level
	self.beltEmptyTicks = 0
	return level
end

-- True while at least one player disc stands on the treadmill.
function Room:beltOccupied()
	for _, disc in ipairs(self.discs) do
		if disc.enabled and disc.ownerUserId and self.LobbyWorld.onBelt(disc.x, disc.y) then
			return true
		end
	end
	return false
end

-- One fixed 60 Hz tick. `inputs[slot]` is what NetServer:consume returned ({ x, y, kick, stale, ... }).
-- Returns { physicsEvents, goal, plates, beltLevel } where goal is nil or { side = "left" | "right", slot = last toucher },
-- plates lists { slot, userId, team } for players who just stepped on a team plate and beltLevel is set only on the
-- tick the treadmill fell back to level 1 on its own.
function Room:step(inputs)
	inputs = inputs or {}
	local applied = {}
	for slot, disc in ipairs(self.discs) do
		local raw = inputs[slot] or {}
		local kick = raw.kick == true
		-- A slot that timed out must release a held kick before it counts again.
		if raw.stale and not raw.awaitingFirstInput then
			self.needsKickRelease[slot] = true
		end
		if not kick and not raw.stale then
			self.needsKickRelease[slot] = false
		end
		local input = { x = raw.x or 0, y = raw.y or 0, kick = kick and not self.needsKickRelease[slot] }
		applied[disc.id] = input
		self.appliedMask[slot] = self.Codec.mask(input.x, input.y, input.kick)
	end
	self.LobbyWorld.applyBelt(self.world, self.beltLevel)
	local _, events = self.Core.stepWorld(self.world, applied)
	local ball = self.ball
	for _, event in ipairs(events) do
		local slot, kind
		if event.kind == "kick" and event.targetId == ball.id then
			slot, kind = event.playerId, "kick"
		elseif event.kind == "discContact" then
			if event.discA == ball.id then
				slot = event.discB
			elseif event.discB == ball.id then
				slot = event.discA
			end
			kind = "contact"
		end
		if type(slot) == "number" and self.discs[slot] then
			self.lastTouch = { playerId = slot, kind = kind, tick = self.world.tick, team = "red" }
		end
	end

	local result = { physicsEvents = events, plates = {} }
	-- Nobody running: after a short pause the belt returns to its gentlest level.
	if self:beltOccupied() then
		self.beltEmptyTicks = 0
	elseif self.beltLevel ~= 1 then
		self.beltEmptyTicks += 1
		if self.beltEmptyTicks >= Room.BeltIdleTicks then
			self.beltLevel, self.beltEmptyTicks = 1, 0
			result.beltLevel = 1
		end
	end
	for slot, disc in ipairs(self.discs) do
		local team = disc.enabled and disc.ownerUserId and self.LobbyWorld.plateAt(disc.x, disc.y) or nil
		if team then
			self.plateTicks[slot] += 1
			if self.plateArmed[slot] and self.plateTicks[slot] >= Room.PlateDwellTicks then
				self.plateArmed[slot] = false
				table.insert(result.plates, { slot = slot, userId = disc.ownerUserId, team = team })
			end
		else
			self.plateTicks[slot] = 0
			self.plateArmed[slot] = true
		end
	end
	if self.goalCooldown > 0 then
		self.goalCooldown -= 1
	end
	local side = self.LobbyWorld.goalSide(ball.x, ball.y)
	if side and self.goalCooldown == 0 then
		self.goalCooldown = Room.GoalCooldownTicks
		self.resetBallAt = self.world.tick + Room.GoalResetTicks
		self.goals += 1
		-- The codec carries lastGoal as a team: the left pocket is "red", the right one "blue".
		self.lastGoal = { team = side == "left" and "red" or "blue", tick = self.world.tick }
		result.goal = { side = side, slot = self.lastTouch and self.lastTouch.playerId or nil }
	end
	if self.resetBallAt and self.world.tick >= self.resetBallAt then
		self:resetBall()
	end
	return result
end

-- Same shape the live match publishes, so NetServer:publish and NetCodec work unchanged.
-- `ackOf(slot)` returns the last input sequence number the server applied for that slot.
function Room:snapshot(ackOf)
	local world, ball = self.world, self.ball
	local players = {}
	for slot, disc in ipairs(self.discs) do
		players[slot] = {
			playerId = slot,
			team = disc.team,
			ownerUserId = disc.ownerUserId,
			x = disc.x,
			y = disc.y,
			vx = disc.vx,
			vy = disc.vy,
			speed = speed(disc),
			radius = disc.radius,
			collisionGroup = disc.collisionGroup,
			collisionMask = disc.collisionMask,
			ack = ackOf and ackOf(slot) or 0,
			kickHeld = disc.kickHeld,
			kickArmed = disc.kickArmed,
			kickCooldown = disc.kickCooldown,
			needsKickRelease = self.needsKickRelease[slot],
			inputMask = self.appliedMask[slot],
		}
	end
	return {
		tick = world.tick,
		gameTime = world.tick / 60,
		matchId = self.LobbyWorld.Id,
		round = self.LobbyWorld.Round,
		elapsedMatchTicks = 0,
		winner = nil,
		matchPhase = "playing",
		pauseTicksRemaining = 0,
		kickoffTeam = nil,
		lastGoal = self.lastGoal,
		lastTouch = self.lastTouch,
		players = players,
		playerCount = self.LobbyWorld.PlayerCount,
		occupiedPlayerCount = self:count(),
		ball = {
			x = ball.x,
			y = ball.y,
			vx = ball.vx,
			vy = ball.vy,
			speed = speed(ball),
			radius = ball.radius,
			collisionGroup = ball.collisionGroup,
			collisionMask = ball.collisionMask,
		},
		score = { red = 0, blue = 0 },
		coreMode = true,
		debugEnabled = false,
	}
end

return Room
