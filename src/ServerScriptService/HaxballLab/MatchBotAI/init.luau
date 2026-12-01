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
local PRESSURE_RADIUS = 145
local TEAMMATE_AVOID_RADIUS = 78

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
	return setmetatable({
		profile = profile,
		bots = {},
		history = {},
		nextTeamThink = 0,
		thinkSeed = 9176,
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
end

function BotAI:random(bot)
	bot.seed = (bot.seed * 48271) % 2147483647
	return bot.seed / 2147483647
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

	local carrier, carrierDistance = closest(frame.players, frame.ball)
	local possessionTeam = carrierDistance <= 42 and carrier and carrier.team or nil

	local keeperSlot = nil
	if #bots >= 2 then
		keeperSlot = bots[#bots].slot
	end

	-- Estimate arrival rather than checking distance alone. A teammate already
	-- moving toward the ball can take the press; slot order breaks exact ties.
	local pressCandidate, pressCost = nil, math.huge
	for _, player in ipairs(bots) do
		if player.slot ~= keeperSlot then
			local dx, dy = frame.ball.x - player.x, frame.ball.y - player.y
			local d = math.max(1, dist(dx, dy))
			local closingSpeed = (player.vx * dx + player.vy * dy) / d
			local cost = d - clamp(closingSpeed, -2.5, 2.5) * 16
			if cost < pressCost - 1e-4
				or (math.abs(cost - pressCost) <= 1e-4 and (not pressCandidate or player.slot < pressCandidate.slot)) then
				pressCandidate, pressCost = player, cost
			end
		end
	end

	-- A nearby human teammate keeps initiative. Bots do not race through them
	-- for a loose ball or double the pressure on an opponent.
	local nearestHuman, humanDistance = closest(frame.players, frame.ball, function(player)
		return player.team == team and not player.isBot
	end)
	local humanHasPriority = nearestHuman ~= nil
		and humanDistance <= PRESSURE_RADIUS
		and humanDistance <= pressCost + 28

	local pressSlot = nil
	if possessionTeam ~= team and not humanHasPriority and pressCandidate then
		pressSlot = pressCandidate.slot
	end

	-- Assign distinct opponents to the remaining defenders. Sorting by
	-- progress makes the most dangerous opponent (closest to our goal) first.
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
		carrier = carrier,
		carrierDistance = carrierDistance,
		possessionTeam = possessionTeam,
		keeperSlot = keeperSlot,
		pressSlot = pressSlot,
		humanHasPriority = humanHasPriority,
		marks = marks,
	}
end

-- Separation is a soft steering correction, not a physics teleport. It keeps
-- support runners from selecting the same few coordinates and helps them
-- peel away when they get shoulder-to-shoulder with a teammate.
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

	-- Read the ball's trajectory across the keeper line. The keeper shifts
	-- across the goal mouth instead of chasing the ball out of the box.
	if frame.ball.vx * attack < -0.5 then
		local t = (targetX - frame.ball.x) / frame.ball.vx
		if t > 0 and t < 48 then
			targetY = clamp(frame.ball.y + frame.ball.vy * t, -maxY, maxY)
		end
	end

	return self:moveTo(frame, me, bot, { x = targetX, y = targetY }, 0.3)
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
		-- One presser goes to the carrier's next position. The rest of the
		-- team remains in lanes or guards the goal instead of dog-piling.
		return {
			x = clamp(predictedX, -FIELD_X, FIELD_X),
			y = clamp(predictedY, -FIELD_Y + 25, FIELD_Y - 25),
		}
	end

	return nil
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
	local plan = self:teamPlan(frame, team, attack)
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
			local target = self:pressTarget(frame, me, bot, attack, carrier)
			return self:moveTo(frame, me, bot, target, 0.35)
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
		local predictedX = frame.ball.x + clamp((frame.ball.vx or 0) * 3, -28, 28)
		local predictedY = frame.ball.y + clamp((frame.ball.vy or 0) * 3, -28, 28)
		return self:approachBall(frame, me, bot,
			predictedX + attack * 100, predictedY)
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
