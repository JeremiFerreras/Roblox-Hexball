-- Coordinated, server-authoritative 4v4 bot AI.
-- One team plan is derived from each delayed observation so bots share a press,
-- defensive marks, support lanes and a dedicated last defender instead of
-- independently chasing the same ball position.
local BotAI = {}
BotAI.__index = BotAI

local OBSERVATION_DELAY = 5 -- about 83 ms
local COMMAND_DELAY = 2     -- about 33 ms
local THINK_MIN = 4         -- next decision in 4-6 fixed ticks
local HISTORY = 20
local KICK_RETRY = 15

local TEAM_LANES = { -112, -38, 38, 112 }
local FIELD_X = 335
local FIELD_Y = 145
local PRESSURE_RADIUS = 190
local TEAMMATE_AVOID_RADIUS = 86
local CONTROL_RADIUS = 31
local POSSESSION_MEMORY_TICKS = 7
local INTERCEPT_HORIZON = 48
local INTERCEPT_SAMPLE_STEP = 3

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

local function sign(v)
	return v < 0 and -1 or v > 0 and 1 or 0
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

local function capture(state, tick, match)
	local players = {}
	for slot, p in ipairs(state.players or {}) do
		if p.enabled ~= false and p.ownerUserId ~= nil then
			players[slot] = {
				slot = slot,
				team = p.team,
				isBot = p.isBot == true,
				x = p.x,
				y = p.y,
				vx = p.vx or 0,
				vy = p.vy or 0,
				radius = p.radius or 15,
			}
		end
	end

	local b = state.ball
	return {
		tick = tick,
		phase = match and match.phase or "playing",
		kickoffTeam = match and match.kickoffTeam,
		score = {
			red = state.score.red or 0,
			blue = state.score.blue or 0,
		},
		ball = {
			x = b.x,
			y = b.y,
			vx = b.vx or 0,
			vy = b.vy or 0,
			radius = b.radius or 10,
			enabled = b.enabled ~= false,
		},
		players = players,
	}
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

function BotAI.new(profile)
	assert(type(profile) == "table" and type(profile.Goals) == "table", "stadium profile required")
	local baseline = profile.PhysicsBaseline and profile.PhysicsBaseline.active or {}
	local playerPhysics = baseline.player or {}
	local ballPhysics = baseline.ball or {}
	local acceleration = playerPhysics.acceleration or 0.1
	local damping = playerPhysics.damping or 0.96
	local terminalSpeed = acceleration * damping / math.max(1e-4, 1 - damping)

	return setmetatable({
		profile = profile,
		bots = {},
		history = {},
		nextTeamThink = 0,
		thinkSeed = 9176,
		possessionMemory = nil,
		playerAcceleration = acceleration,
		playerDamping = damping,
		playerMaxSpeed = playerPhysics.maxSpeed or terminalSpeed,
		ballDamping = ballPhysics.damping or 0.99,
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

	self.bots[slot] = {
		slot = slot,
		team = team,
		seed = seed,
		skill = 0.50,
		pressure = 0.25,
		nextKick = 0,
		pending = {},
		command = { x = 0, y = 0 },
		kickUntil = -1,
		lane = TEAM_LANES[teamSlotIndex(slot)],
		role = "support",
		restTarget = nil,
		restUntil = 0,
	}
end

function BotAI:RemoveBot(slot)
	self.bots[slot] = nil
end

function BotAI:Reset()
	table.clear(self.bots)
	table.clear(self.history)
	self.nextTeamThink = 0
	self.thinkSeed = 9176
	self.possessionMemory = nil
end

function BotAI:random(bot)
	bot.seed = (bot.seed * 48271) % 2147483647
	return bot.seed / 2147483647
end

-- Estimate player arrival using the same acceleration/damping model as the
-- match physics. The scalar projection includes momentum toward or away from
-- the target, so a nearby bot moving the wrong way is not treated as first.
function BotAI:estimateArrivalTicks(player, target)
	local dx, dy = target.x - player.x, target.y - player.y
	local distance = dist(dx, dy)
	if distance <= 1 then
		return 0
	end

	local ux, uy = dx / distance, dy / distance
	local speed = (player.vx or 0) * ux + (player.vy or 0) * uy
	speed = clamp(speed, -self.playerMaxSpeed, self.playerMaxSpeed)
	local travelled = 0

	for tick = 1, INTERCEPT_HORIZON do
		speed = clamp(speed + self.playerAcceleration, -self.playerMaxSpeed, self.playerMaxSpeed)
		travelled += speed
		speed *= self.playerDamping
		if travelled >= distance then
			return tick
		end
	end

	return INTERCEPT_HORIZON + math.max(0, distance - travelled) / math.max(0.1, self.playerMaxSpeed)
end

-- Predict the loose ball with geometric damping and the playable side walls.
-- Goal crossings terminate the useful path because MatchRules immediately
-- pauses the round after the ball crosses the scoring line.
function BotAI:buildBallTrajectory(frame)
	local ball = frame.ball
	local goals = self.profile.Goals
	local wallY = (self.profile.PlayArea and self.profile.PlayArea.maxY) or 170
	local leftGoal = goals.leftX
	local rightGoal = goals.rightX
	local goalHalf = goals.halfHeight or 64

	local x, y = ball.x, ball.y
	local vx, vy = ball.vx or 0, ball.vy or 0
	local path = { [0] = { x = x, y = y } }

	for tick = 1, INTERCEPT_HORIZON do
		local previousX = x
		x += vx
		y += vy

		if y > wallY then
			y = 2 * wallY - y
			vy = -math.abs(vy)
		elseif y < -wallY then
			y = -2 * wallY - y
			vy = math.abs(vy)
		end

		if x > rightGoal and math.abs(y) > goalHalf then
			x = 2 * rightGoal - x
			vx = -math.abs(vx)
		elseif x < leftGoal and math.abs(y) > goalHalf then
			x = 2 * leftGoal - x
			vx = math.abs(vx)
		elseif (previousX <= rightGoal and x > rightGoal and math.abs(y) <= goalHalf)
			or (previousX >= leftGoal and x < leftGoal and math.abs(y) <= goalHalf) then
			path[tick] = { x = x, y = y, scored = true }
			break
		end

		path[tick] = { x = x, y = y }
		vx *= self.ballDamping
		vy *= self.ballDamping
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
	local currentCarrier, currentDistance = closest(frame.players, frame.ball)
	local carrier = nil

	if currentCarrier and currentDistance <= CONTROL_RADIUS then
		carrier = currentCarrier
		self.possessionMemory = {
			team = currentCarrier.team,
			slot = currentCarrier.slot,
			tick = frame.tick,
		}
	else
		local memory = self.possessionMemory
		if memory and frame.tick - memory.tick <= POSSESSION_MEMORY_TICKS then
			local remembered = frame.players[memory.slot]
			if remembered and dist(remembered.x - frame.ball.x, remembered.y - frame.ball.y) <= 43 then
				carrier = remembered
			end
		end
		if not carrier then
			self.possessionMemory = nil
		end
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
-- The last bot slot is the goalkeeper/anchor when at least two bots are
-- available. A single remaining bot is still allowed to press.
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
	local pressCandidate, pressTarget, pressTick, pressEta
	local bestPressScore = math.huge

	-- Compare actual estimated arrival times at future ball positions rather
	-- than raw distance. Only one bot can own the press role.
	if frame.possessionTeam ~= team then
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
		and (pressEta == nil or humanBestEta <= pressEta + 6) then
		humanHasPriority = true
	end

	local pressSlot = nil
	if frame.possessionTeam ~= team and not humanHasPriority and pressCandidate then
		pressSlot = pressCandidate.slot
	end

	-- Mark the most goal-side opponents first. The assigned marks are stable
	-- by slot and do not depend on the order returned by pairs().
	local marks = {}
	local coverBots = {}
	for _, player in ipairs(bots) do
		if player.slot ~= keeperSlot and player.slot ~= pressSlot then
			table.insert(coverBots, player)
		end
	end

	for index, player in ipairs(coverBots) do
		local opponent = opponents[math.min(index, #opponents)]
		if opponent then
			marks[player.slot] = opponent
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
		pressSlot = pressSlot,
		pressTarget = pressTarget,
		pressTick = pressTick,
		pressEta = pressEta,
		humanHasPriority = humanHasPriority,
		humanPressSlot = humanPressSlot,
		marks = marks,
	}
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
	if distance < 5 then
		return 0, 0
	end

	local ux, uy = unit(dx, dy)
	-- Keep a tiny long-range curve for natural movement, but remove the old
	-- large wobble that could turn the player away from a shot or open lane.
	local bend = math.sin((tick + bot.seed % 101) * 0.073)
		* math.min(2.2, distance * 0.018)
		* (0.35 + (1 - bot.skill) * 0.35)
	dx, dy = dx - uy * bend, dy + ux * bend
	local nx, ny = unit(dx, dy)

	return math.abs(nx) > 0.38 and sign(nx) or 0,
		math.abs(ny) > 0.38 and sign(ny) or 0
end

function BotAI:moveTo(frame, me, bot, target, spacingStrength)
	local spaced = self:separateTarget(frame, me, target, spacingStrength or 1)
	local x, y = self:steer(me, spaced, bot, frame.tick)
	return { x = x, y = y, kick = false }
end

-- Move to the back of the ball, then only kick when the player-to-ball vector
-- is actually aligned with the intended pass/shot. PhysicsCore kicks along
-- that vector, not along an abstract desired aim direction.
function BotAI:approachBall(frame, me, bot, targetX, targetY)
	local ball = frame.ball
	local ux, uy = unit(targetX - ball.x, targetY - ball.y)
	if ux == 0 and uy == 0 then
		ux = me.team == "red" and 1 or -1
	end

	local back = me.radius + ball.radius + 2
	local target = {
		x = ball.x - ux * back,
		y = ball.y - uy * back,
	}
	target = self:separateTarget(frame, me, target, 0.45)

	local dx, dy = ball.x - me.x, ball.y - me.y
	local gap = dist(dx, dy)
	local forward = dx * ux + dy * uy
	local lateral = math.abs(dx * uy - dy * ux)
	local ballSpeed = dist(ball.vx or 0, ball.vy or 0)
	local alreadyTravelling = forward > 2 and ballSpeed > 3.5
		and (ball.vx * ux + ball.vy * uy) > 2.8

	local aligned = forward > 2 and lateral <= 18 + (1 - bot.skill) * 7
	local kick = gap <= me.radius + ball.radius + 4
		and aligned
		and frame.tick >= bot.nextKick
		and not alreadyTravelling

	if kick then
		bot.nextKick = frame.tick + KICK_RETRY
	end

	local x, y = self:steer(me, target, bot, frame.tick)
	return { x = x, y = y, kick = kick }
end

function BotAI:keeperTarget(frame, me, bot, attack)
	local goals = self.profile.Goals
	local ownGoalX = attack == 1 and goals.leftX or goals.rightX
	local targetX = ownGoalX + attack * 46
	local maxY = (goals.halfHeight or 64) - (me.radius or 15) - 3
	local targetY = clamp(frame.ball.y * 0.42, -maxY, maxY)

	-- Step a little off the line only when play reaches the defensive third.
	-- The keeper still protects the mouth instead of joining the midfield press.
	if frame.ball.x * attack < ownGoalX * attack + 145 then
		targetX = ownGoalX + attack * 72
	end

	if frame.ball.vx * attack < -0.5 then
		local t = (targetX - frame.ball.x) / frame.ball.vx
		if t > 0 and t < 48 then
			targetY = clamp(frame.ball.y + frame.ball.vy * t, -maxY, maxY)
		end
	end

	return self:moveTo(frame, me, bot, { x = targetX, y = targetY }, 0.25)
end

function BotAI:supportTarget(frame, me, bot, attack, carrier)
	local base = carrier or frame.ball
	local index = teamSlotIndex(me.slot)
	local lane = TEAM_LANES[index]
	local leadX = carrier and clamp((carrier.vx or 0) * 7, -24, 24) or 0
	local leadY = carrier and clamp((carrier.vy or 0) * 5, -18, 18) or 0

	local forwardOffset
	if carrier then
		forwardOffset = (index == 2 or index == 3) and 112 or 52
	else
		forwardOffset = 58 + (index - 2.5) * 16
	end

	return {
		x = clamp(base.x + attack * forwardOffset + leadX, -FIELD_X, FIELD_X),
		y = clamp(base.y * (carrier and 0.32 or 0.42) + lane * (carrier and 0.62 or 0.58) + leadY,
			-FIELD_Y + 25, FIELD_Y - 25),
	}
end

function BotAI:coverTarget(frame, me, bot, attack, plan)
	local marked = plan.marks[me.slot]
	if marked then
		local laneBias = clamp(bot.lane * 0.16, -20, 20)
		return {
			x = clamp(marked.x - attack * 26, -FIELD_X, FIELD_X),
			y = clamp(marked.y + laneBias, -FIELD_Y + 25, FIELD_Y - 25),
		}
	end

	local index = teamSlotIndex(me.slot)
	local ballProgress = frame.ball.x * attack
	local depth = 76 + math.abs(index - 2.5) * 14
	local coverProgress = clamp(ballProgress - depth, -FIELD_X, FIELD_X)
	return {
		x = coverProgress * attack,
		y = clamp(frame.ball.y * 0.38 + bot.lane * 0.34, -FIELD_Y + 25, FIELD_Y - 25),
	}
end

function BotAI:findPass(frame, me, mates, attack)
	local best, bestScore
	for _, mate in ipairs(mates) do
		if mate.slot ~= me.slot then
			local dx, dy = mate.x - frame.ball.x, mate.y - frame.ball.y
			local d, progress = dist(dx, dy), dx * attack
			if progress > 30 and d >= 55 and d <= 235 then
				local _, space = closest(frame.players, { x = mate.x, y = mate.y },
					function(player) return player.team ~= me.team end)

				local passUx, passUy = unit(dx, dy)
				local laneClearance = 70
				for _, opponent in pairs(frame.players) do
					if opponent.team ~= me.team then
						local ox, oy = opponent.x - frame.ball.x, opponent.y - frame.ball.y
						local along = ox * passUx + oy * passUy
						if along > 0 and along < d then
							local across = math.abs(ox * passUy - oy * passUx)
							laneClearance = math.min(laneClearance, across - (opponent.radius or 15) - 12)
						end
					end
				end

				local score = progress - d * 0.14
					+ clamp(space, 0, 120) * 0.22
					+ clamp(laneClearance, -35, 55) * 0.45
				if not mate.isBot then
					score += 12
				end
				if space < 32 then
					score -= (32 - space) * 1.25
				end

				if bestScore == nil or score > bestScore then
					bestScore = score
					best = {
						x = mate.x + clamp((mate.vx or 0) * 7, -24, 24),
						y = mate.y + clamp((mate.vy or 0) * 5, -20, 20),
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
function BotAI:selectShot(frame, me, attack, opponents)
	local goals = self.profile.Goals
	local goalX = attack == 1 and goals.rightX or goals.leftX
	local ball = frame.ball
	local half = math.max(12, (goals.halfHeight or 64) - (goals.postRadius or 8) - ball.radius - 5)
	local candidates = { 0, -half * 0.48, half * 0.48, -half * 0.84, half * 0.84 }
	local bestY, bestScore, bestClearance = 0, -math.huge, -math.huge

	for _, goalY in ipairs(candidates) do
		local dx, dy = goalX - ball.x, goalY - ball.y
		local length = math.max(1, dist(dx, dy))
		local ux, uy = dx / length, dy / length
		local clearance = 80

		for _, opponent in ipairs(opponents) do
			local ox, oy = opponent.x - ball.x, opponent.y - ball.y
			local along = ox * ux + oy * uy
			if along > 5 and along < length - 8 then
				local across = math.abs(ox * uy - oy * ux)
				local safeDistance = across - (opponent.radius or 15) - 12
				clearance = math.min(clearance, safeDistance)
			end
		end

		local score = math.min(clearance, 80)
			- math.abs(goalY) * 0.12
			- math.abs(goalY - ball.y) * 0.035
		if score > bestScore then
			bestScore, bestY, bestClearance = score, goalY, clearance
		end
	end

	return bestY, bestClearance, bestScore, goalX
end

function BotAI:dribbleTarget(frame, me, bot, attack, opponents)
	local ball = frame.ball
	local bestSide, bestSpace = 1, -math.huge
	for _, side in ipairs({ -1, 1 }) do
		local targetX = ball.x + attack * 105
		local targetY = clamp(ball.y + side * 58, -FIELD_Y + 25, FIELD_Y - 25)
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

	return {
		x = clamp(ball.x + attack * 125, -FIELD_X, FIELD_X),
		y = clamp(ball.y + bestSide * 52, -FIELD_Y + 25, FIELD_Y - 25),
	}
end

function BotAI:attack(frame, me, bot, attack, mates, opponents)
	local ball = frame.ball
	local goalX = attack == 1 and self.profile.Goals.rightX or self.profile.Goals.leftX
	local goalDistance = math.abs(goalX - ball.x)
	local shotY, shotClearance, shotScore, shotGoalX = self:selectShot(frame, me, attack, opponents)
	local pass, passScore = self:findPass(frame, me, mates, attack)

	-- A clean goal lane is more valuable than a speculative pass or feint.
	-- Do not add aim randomness when the keeper/goal mouth is already open.
	if goalDistance <= 270 and shotClearance > 5 then
		return self:approachBall(frame, me, bot, shotGoalX, shotY)
	end

	-- Pass only when it advances play and the direct shot lane is blocked or
	-- the ball is still too far away for a sensible attempt.
	if pass and passScore and passScore > 46
		and (goalDistance > 145 or shotClearance <= 5 or shotScore < 0) then
		return self:approachBall(frame, me, bot, pass.x, pass.y)
	end

	-- Take a lower-confidence shot only at close range. If all lanes are
	-- blocked, carry into the side with more room rather than kicking blindly.
	if goalDistance <= 165 and shotClearance > -12 then
		return self:approachBall(frame, me, bot, shotGoalX, shotY)
	end

	local dribble = self:dribbleTarget(frame, me, bot, attack, opponents)
	return self:approachBall(frame, me, bot, dribble.x, dribble.y)
end

function BotAI:pressTarget(frame, me, bot, attack, carrier)
	if carrier then
		local predictedX = carrier.x + clamp((carrier.vx or 0) * 6, -24, 24)
		local predictedY = carrier.y + clamp((carrier.vy or 0) * 6, -24, 24)
		-- Approach from the goal side to cut off the carrier's forward lane;
		-- don't aim at the exact same center as the carrier.
		local sideBias = clamp((me.y - predictedY) * 0.18, -20, 20)
		return {
			x = clamp(predictedX - attack * 25, -FIELD_X, FIELD_X),
			y = clamp(predictedY + sideBias, -FIELD_Y + 25, FIELD_Y - 25),
		}
	end

	return frame.ball
end

function BotAI:looseBallPlay(frame, me, bot, attack, plan)
	local intercept = plan.pressTarget or frame.ball
	local currentGap = dist(frame.ball.x - me.x, frame.ball.y - me.y)
	local contestRange = me.radius + frame.ball.radius + 10

	-- Get to the predicted crossing point first. Once close enough to contest
	-- the actual ball, line up a deliberate clearance/pass/shot.
	if currentGap <= contestRange then
		local shotY, _, _, goalX = self:selectShot(frame, me, attack, plan.opponents)
		return self:approachBall(frame, me, bot, goalX, shotY)
	end

	return self:moveTo(frame, me, bot, intercept, 0.35)
end

function BotAI:pressOpponent(frame, me, bot, attack, carrier, plan)
	local target = self:pressTarget(frame, me, bot, attack, carrier)
	local gap = dist(frame.ball.x - me.x, frame.ball.y - me.y)
	if gap <= me.radius + frame.ball.radius + 18 then
		local shotY, _, _, goalX = self:selectShot(frame, me, attack, plan.opponents)
		return self:approachBall(frame, me, bot, goalX, shotY)
	end
	return self:moveTo(frame, me, bot, target, 0.35)
end

function BotAI:decide(frame, bot)
	local me = frame.players[bot.slot]
	if not me then
		return { x = 0, y = 0, kick = false }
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

	local scoreFor = frame.score[team] or 0
	local other = team == "red" and "blue" or "red"
	local scoreAgainst = frame.score[other] or 0
	local ownGoalDanger = rivalPossession and frame.ball.x * attack < 95 and 1 or 0
	bot.pressure = clamp(bot.pressure * 0.965 + ownGoalDanger * 0.035, 0, 1)

	-- Skill adapts very gently and never grants a speed/physics advantage.
	local desiredSkill = clamp(0.50 + (scoreAgainst - scoreFor) * 0.012
		+ (bot.pressure - 0.25) * 0.10, 0.44, 0.56)
	bot.skill += (desiredSkill - bot.skill) * 0.045

	if frame.kickoffTeam and frame.kickoffTeam ~= team then
		bot.role = isKeeper and "keeper" or "shape"
		return self:moveTo(frame, me, bot, self:supportTarget(frame, me, bot, attack, nil), 0.5)
	end

	if ourPossession then
		if carrier and carrier.slot == bot.slot then
			bot.role = "carrier"
			return self:attack(frame, me, bot, attack, mates, plan.opponents)
		end
		if isKeeper then
			bot.role = "keeper"
			return self:keeperTarget(frame, me, bot, attack)
		end
		bot.role = "support"
		return self:moveTo(frame, me, bot,
			self:supportTarget(frame, me, bot, attack, carrier), 0.9)
	end

	if rivalPossession then
		if isKeeper then
			bot.role = "keeper"
			return self:keeperTarget(frame, me, bot, attack)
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
		return self:keeperTarget(frame, me, bot, attack)
	end
	if isPresser then
		bot.role = "press"
		return self:looseBallPlay(frame, me, bot, attack, plan)
	end

	if plan.humanHasPriority then
		bot.role = "human-support"
		return self:moveTo(frame, me, bot,
			self:supportTarget(frame, me, bot, attack, nil), 0.9)
	end

	bot.role = "shape"
	return self:moveTo(frame, me, bot,
		self:coverTarget(frame, me, bot, attack, plan), 0.8)
end

function BotAI:Step(state, tick, match)
	local result = {}
	if next(self.bots) == nil then
		return result
	end

	self.history[tick] = capture(state, tick, match)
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
			bot.kickUntil = command.input.kick and tick or -1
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
		result[slot] = {
			x = bot.command.x or 0,
			y = bot.command.y or 0,
			kick = tick <= (bot.kickUntil or -1),
		}
	end

	return result
end

return BotAI
