-- Goal quality: decides how good a goal was, from the play that led to it.
--
-- It only judges; it never changes the score, the money or the rules. A later replay mechanic reads the
-- verdict (`score`, `grade`, `highlight`, `tags`, `window`) to decide what is worth showing.
--
-- What it looks at, in order of weight:
--   * the attack: the team's build-up (passes, players involved, ground covered, time) or the individual
--     skill (defenders beaten, feints, the ball played off a wall), whichever is stronger, plus the other;
--   * the finish: distance, placement, speed, whether it squeezed past defenders, whether it was taken
--     under pressure;
--   * the defence it overcame: goal-side defenders, defenders close to the ball and shot lane. This only
--     counts for what the attackers actually beat, so a crowded defence nobody got past earns nothing;
--   * gifts: an empty goal, a tap-in, a rival who simply pushed the ball to the attacker. A gift lowers the
--     score by at most GIFT_MAX points, so a good goal after a rival's error is still a good goal.
-- An own goal is worth nothing; a rival's deflection of a real shot is capped.
--
-- Usage: `local q = GoalQuality.new(profile)`, call `q:Observe(result, state)` every tick with what the match
-- step returned (the same arguments MatchPerformance:Observe takes); it returns the evaluations of the goals
-- confirmed in that tick (normally none or one).
local GoalQuality = {}
GoalQuality.__index = GoalQuality

GoalQuality.Grades = {
	{ id = "epico", min = 75 },
	{ id = "bueno", min = 55 },
	{ id = "normal", min = 30 },
	{ id = "caramelo", min = 0 },
}
GoalQuality.HighlightScore = 55
GoalQuality.GIFT_MAX = 25
GoalQuality.DEFLECTION_CAP = 40

-- Spanish names for the tags, for whatever shows them.
GoalQuality.TagLabels = {
	jugada_colectiva = "Jugada colectiva",
	regate = "Regate",
	finta = "Finta",
	pared = "Pared",
	remate_lejano = "Remate lejano",
	esquinado = "Esquinado",
	bajo_presion = "Bajo presión",
	entre_defensas = "Entre defensas",
	desvio = "Desvío",
	autogol = "Autogol",
	regalo = "Regalo del rival",
	porteria_vacia = "Sin oposición",
}

local HISTORY_SECONDS = 9
local CHAIN_MAX_SECONDS = 12   -- how far back an attack can start
local CHAIN_MAX_GAP_SECONDS = 4 -- a ball loose this long between two touches of the team starts a new attack
local TOUCH_MERGE_TICKS = 6     -- touches this close by the same player are one carry
local LEAD_IN_SECONDS = 0.75    -- the replay window starts this long before the attack
local DEFAULT_WALL_Y = 170
local WALL_BAND = 14

local function clamp01(v)
	if v ~= v then
		return 0
	end
	return math.clamp(v, 0, 1)
end

local function dist(ax, ay, bx, by)
	local dx, dy = ax - bx, ay - by
	return math.sqrt(dx * dx + dy * dy)
end

-- Distance from point (px,py) to the segment (ax,ay)-(bx,by).
local function segmentDistance(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local len2 = dx * dx + dy * dy
	if len2 < 1e-9 then
		return dist(px, py, ax, ay)
	end
	local t = math.clamp(((px - ax) * dx + (py - ay) * dy) / len2, 0, 1)
	return dist(px, py, ax + dx * t, ay + dy * t)
end

function GoalQuality.new(profile, options)
	assert(type(profile) == "table" and type(profile.Goals) == "table", "stadium goal profile is required")
	options = options or {}
	local tickRate = options.tickRate or 60
	local self = setmetatable({
		profile = profile,
		tickRate = tickRate,
		wallY = options.wallY or DEFAULT_WALL_Y,
		capacity = math.floor(tickRate * HISTORY_SECONDS),
		samples = {},   -- chronological { tick, bx, by, bvx, bvy, players = { [slot] = { x, y, team, isBot } } }
		touches = {},   -- chronological { tick, lastTick, slot, team, kick }
		walls = {},     -- ticks where the ball bounced off a side wall
		lastTick = nil,
	}, GoalQuality)
	return self
end

function GoalQuality:Reset()
	self.samples, self.touches, self.walls, self.lastTick = {}, {}, {}, nil
end

function GoalQuality:_record(result, state, tick)
	local ball = state.ball
	if not ball then
		return
	end
	local players = {}
	for slot, disc in pairs(state.players or {}) do
		if type(slot) == "number" and type(disc.x) == "number" then
			players[slot] = { x = disc.x, y = disc.y, team = disc.team, isBot = disc.isBot == true }
		end
	end
	local previous = self.samples[#self.samples]
	local sample = { tick = tick, bx = ball.x, by = ball.y, bvx = ball.vx or 0, bvy = ball.vy or 0, players = players }
	-- A side-wall bounce: the vertical speed flips while the ball is at the wall.
	if previous and math.abs(previous.bvy) > 0.8 and previous.bvy * sample.bvy < 0
		and math.abs(ball.y) >= self.wallY - WALL_BAND then
		table.insert(self.walls, tick)
	end
	for _, event in ipairs(result.physicsEvents or {}) do
		if event.kind == "boundaryContact" and event.discId == (ball.id or "ball") and math.abs(ball.y) >= self.wallY - WALL_BAND then
			if self.walls[#self.walls] ~= tick then
				table.insert(self.walls, tick)
			end
		end
	end
	table.insert(self.samples, sample)
	while #self.samples > self.capacity do
		table.remove(self.samples, 1)
	end
	while self.walls[1] and self.walls[1] < tick - self.capacity do
		table.remove(self.walls, 1)
	end

	local ballId = ball.id or "ball"
	for _, event in ipairs(result.physicsEvents or {}) do
		local slot, isKick
		if event.kind == "kick" and event.targetId == ballId then
			slot, isKick = event.playerId, true
		elseif event.kind == "discContact" then
			if event.discA == ballId and type(event.discB) == "number" then
				slot = event.discB
			elseif event.discB == ballId and type(event.discA) == "number" then
				slot = event.discA
			end
		end
		local disc = slot and (state.players or {})[slot]
		if disc and (disc.team == "red" or disc.team == "blue") then
			local last = self.touches[#self.touches]
			if last and last.slot == slot and tick - last.lastTick <= TOUCH_MERGE_TICKS then
				last.lastTick = tick
				last.kick = last.kick or isKick == true
			else
				table.insert(self.touches, { tick = tick, lastTick = tick, slot = slot, team = disc.team, kick = isKick == true })
			end
		end
	end
	while self.touches[1] and self.touches[1].lastTick < tick - self.capacity do
		table.remove(self.touches, 1)
	end
end

function GoalQuality:_sampleAt(tick)
	local samples = self.samples
	for i = #samples, 1, -1 do
		if samples[i].tick <= tick then
			return samples[i], i
		end
	end
	return samples[1], 1
end

local function opponentsOf(sample, team)
	local list = {}
	for slot, p in pairs(sample.players) do
		if p.team ~= team then
			list[slot] = p
		end
	end
	return list
end

-- Verdict for a goal. `goalEvent` is the `goalScored` rule event (team, lastTouch).
function GoalQuality:Evaluate(goalEvent, goalTick)
	local goals = self.profile.Goals
	local team = goalEvent.team
	local scoringTeams = goals.scoringTeams or { right = "red", left = "blue" }
	local dir = scoringTeams.right == team and 1 or -1
	local goalX = dir == 1 and goals.rightX or goals.leftX
	local halfGoal = goals.halfHeight or 64
	local rate = self.tickRate

	local verdict = {
		team = team,
		goalTick = goalTick,
		score = 0,
		grade = "caramelo",
		highlight = false,
		tags = {},
		factors = { team = 0, skill = 0, shot = 0, overcame = 0, gift = 0 },
		details = {},
		window = { fromTick = goalTick, goalTick = goalTick },
	}
	local function finish(score)
		score = math.floor(math.clamp(score, 0, 100) + 0.5)
		verdict.score = score
		for _, grade in ipairs(GoalQuality.Grades) do
			if score >= grade.min then
				verdict.grade = grade.id
				break
			end
		end
		local special = table.find(verdict.tags, "pared") or table.find(verdict.tags, "finta")
		verdict.highlight = score >= GoalQuality.HighlightScore or (special ~= nil and score >= 45)
		return verdict
	end

	local touches = self.touches
	local shooterIndex = #touches
	local deflected = false
	local last = touches[shooterIndex]
	if not last then
		-- Nothing recorded (a goal right after a reset): nothing to praise.
		table.insert(verdict.tags, "regalo")
		return finish(10)
	end
	if last.team ~= team then
		-- The ball went in off a rival. If our team had just sent a real shot, it is still our goal.
		local index = shooterIndex - 1
		while index >= 1 and touches[index].team ~= team do
			index -= 1
		end
		local shotTouch = touches[index]
		local shotSample = shotTouch and self:_sampleAt(shotTouch.lastTick + 1)
		local onTarget = false
		if shotTouch and shotSample and goalTick - shotTouch.lastTick <= rate * 2 then
			local vx = shotSample.bvx
			if vx * dir > 1 then
				local yCross = shotSample.by + shotSample.bvy * ((goalX - shotSample.bx) / vx)
				onTarget = math.abs(yCross) <= halfGoal
			end
		end
		if not onTarget then
			table.insert(verdict.tags, "autogol")
			verdict.details.scorerSlot = last.slot
			return finish(0)
		end
		deflected = true
		shooterIndex = index
		table.insert(verdict.tags, "desvio")
		last = shotTouch
	end
	verdict.details.scorerSlot = last.slot

	-- The attack: our team's touches since the rival last had the ball.
	local chainStart = shooterIndex
	while chainStart > 1 do
		local before, now = touches[chainStart - 1], touches[chainStart]
		if before.team ~= team or now.tick - before.lastTick > rate * CHAIN_MAX_GAP_SECONDS
			or last.lastTick - before.tick > rate * CHAIN_MAX_SECONDS then
			break
		end
		chainStart -= 1
	end
	local chain = {}
	for i = chainStart, shooterIndex do
		table.insert(chain, touches[i])
	end
	local rivalBefore = chainStart > 1 and touches[chainStart - 1] or nil
	local startTick = chain[1].tick
	local shotTick = last.lastTick
	verdict.window = {
		fromTick = math.max(self.samples[1] and self.samples[1].tick or startTick, startTick - math.floor(rate * LEAD_IN_SECONDS)),
		goalTick = goalTick,
	}

	local involved, passes, seen = 0, 0, {}
	for i, touch in ipairs(chain) do
		if not seen[touch.slot] then
			seen[touch.slot] = true
			involved += 1
		end
		if i > 1 and chain[i - 1].slot ~= touch.slot then
			passes += 1
		end
	end
	if passes >= 1 then
		verdict.details.assistSlot = nil
		for i = #chain, 2, -1 do
			if chain[i - 1].slot ~= chain[i].slot then
				verdict.details.assistSlot = chain[i - 1].slot
				break
			end
		end
	end

	local atShot = self:_sampleAt(shotTick)
	local afterShot = self:_sampleAt(shotTick + 1)
	local atStart = self:_sampleAt(startTick)
	if not atShot then
		return finish(10)
	end

	-- Chain samples (a little before the first touch up to the shot).
	local chainSamples = {}
	for _, s in ipairs(self.samples) do
		if s.tick >= startTick - 30 and s.tick <= shotTick then
			table.insert(chainSamples, s)
		end
	end

	-- ===== Shot =====
	local shooter = atShot.players[last.slot]
	local bx, by = atShot.bx, atShot.by
	local vx, vy = afterShot.bvx, afterShot.bvy
	if vx * dir < 0.5 then
		vx, vy = atShot.bvx, atShot.bvy
	end
	local speed = math.sqrt(vx * vx + vy * vy)
	local shotDistance = math.abs(goalX - bx)
	local yCross = by
	if vx * dir > 0.3 then
		yCross = by + vy * ((goalX - bx) / vx)
	end
	local placement
	local crossFrac = math.abs(yCross) / math.max(1, halfGoal - 8)
	if crossFrac > 1.05 then
		placement = 0.5 -- in off a post: lucky, not placed
	else
		placement = clamp01((crossFrac - 0.35) / 0.6)
	end
	local distanceScore = clamp01((shotDistance - 60) / 220)
	local speedScore = clamp01((speed - 3) / 6)
	local rivals = opponentsOf(atShot, team)
	local laneGap, nearestToShooter = math.huge, math.huge
	local goalSide, closeToBall = 0, 0
	local ballDepth = bx * dir
	local nearestToBall = math.huge
	for _, rival in pairs(rivals) do
		laneGap = math.min(laneGap, segmentDistance(rival.x, rival.y, bx, by, goalX, yCross))
		local toBall = dist(rival.x, rival.y, bx, by)
		nearestToBall = math.min(nearestToBall, toBall)
		if shooter then
			nearestToShooter = math.min(nearestToShooter, dist(rival.x, rival.y, shooter.x, shooter.y))
		end
		if rival.x * dir > ballDepth + 6 and math.abs(rival.y - by) < 110 then
			goalSide += 1
		end
		if toBall <= 60 then
			closeToBall += 1
		end
	end
	if nearestToShooter == math.huge then nearestToShooter = nearestToBall end
	local laneTight = laneGap == math.huge and 0 or clamp01(1 - laneGap / 45)
	local pressure = nearestToShooter == math.huge and 0 or clamp01(1 - (nearestToShooter - 22) / 90)
	local shotMerit = 0.30 * distanceScore + 0.25 * placement + 0.20 * speedScore + 0.25 * laneTight
	shotMerit = clamp01(shotMerit + 0.15 * pressure)

	-- ===== Skill: defenders beaten, feints, wall plays =====
	local beaten, beatenSlots = 0, {}
	local rivalSlots = {}
	for slot in pairs(opponentsOf(atShot, team)) do
		table.insert(rivalSlots, slot)
	end
	for _, slot in ipairs(rivalSlots) do
		local aheadAt, minGap = nil, math.huge
		local counted = false
		for index, s in ipairs(chainSamples) do
			local p = s.players[slot]
			if p then
				local depth, ballD = p.x * dir, s.bx * dir
				minGap = math.min(minGap, dist(p.x, p.y, s.bx, s.by))
				if depth > ballD + 6 and math.abs(p.y - s.by) < 85 then
					aheadAt = aheadAt or index
				elseif aheadAt and depth < ballD - 10 and not counted then
					counted = true
					local weight = minGap <= 80 and 1 or (minGap <= 130 and 0.4 or 0)
					if weight > 0 then
						beaten += weight
						beatenSlots[slot] = index
					end
				end
			end
		end
	end

	-- How much defence there was to beat depends on the match: against one rival, that one is all of it.
	local rivalCount = #rivalSlots
	local maxDefenders = math.min(2, math.max(1, rivalCount))
	local engaged = 0
	for _, slot in ipairs(rivalSlots) do
		for _, s in ipairs(chainSamples) do
			local p = s.players[slot]
			if p and dist(p.x, p.y, s.bx, s.by) <= 130 then
				engaged += 1
				break
			end
		end
	end
	local beatenNorm = clamp01(beaten / maxDefenders)

	-- Feints: the carrier changes direction sharply with a rival close and the rival keeps going the old way.
	local finta, lastFinta = 0, -100
	local function carrierAt(tick)
		local holder
		for _, touch in ipairs(chain) do
			if touch.tick <= tick then holder = touch end
		end
		return holder and holder.slot
	end
	for index = 11, #chainSamples - 10, 3 do
		local s = chainSamples[index]
		local slot = carrierAt(s.tick)
		local pBefore = chainSamples[index - 10].players[slot or -1]
		local pNow = s.players[slot or -1]
		local pAfter = chainSamples[index + 10].players[slot or -1]
		if pBefore and pNow and pAfter and index - lastFinta >= 20 then
			local ox, oy = pNow.x - pBefore.x, pNow.y - pBefore.y
			local nx, ny = pAfter.x - pNow.x, pAfter.y - pNow.y
			local om, nm = math.sqrt(ox * ox + oy * oy), math.sqrt(nx * nx + ny * ny)
			if om >= 8 and nm >= 8 then
				local cosAngle = (ox * nx + oy * ny) / (om * nm)
				if cosAngle <= math.cos(math.rad(55)) then
					for rivalSlot, rival in pairs(opponentsOf(s, team)) do
						local rAfter = chainSamples[index + 15] and chainSamples[index + 15].players[rivalSlot]
						if rAfter and dist(rival.x, rival.y, pNow.x, pNow.y) <= 95 then
							local rx, ry = rAfter.x - rival.x, rAfter.y - rival.y
							if (rx * ox + ry * oy) / om > 4 then -- he went on with the old direction
								finta += 1
								lastFinta = index
								break
							end
						end
					end
				end
			end
		end
	end

	-- The ball played off the side wall by the same player before and after, with a rival involved.
	local wallPlay = false
	for _, wallTick in ipairs(self.walls) do
		if wallTick >= startTick and wallTick <= shotTick then
			local before, after
			for _, touch in ipairs(chain) do
				if touch.lastTick <= wallTick then before = touch end
				if not after and touch.tick >= wallTick then after = touch end
			end
			if before and after and before.slot == after.slot then
				-- A real play: a rival was close when the ball was sent off the wall, or one got beaten.
				local s = self:_sampleAt(before.lastTick)
				local engaged = beaten >= 0.4
				for _, rival in pairs(opponentsOf(s, team)) do
					if dist(rival.x, rival.y, s.bx, s.by) <= 130 then
						engaged = true
					end
				end
				if engaged then
					wallPlay = true
				end
			end
		end
	end

	local longRange = (shotDistance >= 200 and speedScore >= 0.5) and 0.25 or 0
	local individual = clamp01(longRange + 0.40 * beatenNorm + 0.30 * clamp01(finta / 1.5) + (wallPlay and 0.30 or 0))
	-- ===== Team effort =====
	local progress = clamp01(((atShot.bx - atStart.bx) * dir) / 450)
	local duration = (shotTick - startTick) / rate
	local teamEffort = 0.40 * clamp01(passes / 4) + 0.20 * clamp01((involved - 1) / 3)
		+ 0.25 * progress + 0.15 * clamp01((duration - 0.8) / 5)
	local build = math.max(teamEffort, individual) * 0.7 + math.min(teamEffort, individual) * 0.3

	-- ===== Defence overcame =====
	local resistance = 0.35 * clamp01(engaged / maxDefenders)
		+ 0.25 * clamp01(goalSide / math.min(3, math.max(1, rivalCount)))
		+ 0.20 * clamp01(closeToBall / maxDefenders) + 0.20 * laneTight
	local achievement = clamp01(0.5 * beatenNorm + 0.5 * shotMerit)
	local overcame = resistance * achievement

	-- ===== Gifts =====
	local gift = 0
	local walkedIn = math.sqrt(afterShot.bvx ^ 2 + afterShot.bvy ^ 2) < 3
	-- Nobody near is only a gift when the shot was close: a hard shot from far out into space still took skill.
	if rivalCount == 0 or (goalSide == 0 and nearestToBall > 110 and shotDistance < 200) then
		gift += 0.5
		table.insert(verdict.tags, "porteria_vacia")
	end
	if shotDistance < 95 and walkedIn and closeToBall == 0 then
		gift += 0.3
	end
	if #chain == 1 and rivalBefore and startTick - rivalBefore.lastTick <= rate and beaten == 0 and finta == 0 then
		gift += 0.5 -- the rival touched it and it simply came to the scorer
		table.insert(verdict.tags, "regalo")
	end
	if duration < 0.5 and passes == 0 and beaten == 0 and shotDistance < 200 and closeToBall == 0 then
		gift += 0.3
	end
	gift = clamp01(gift)

	local score = 100 * (0.35 * build + 0.35 * shotMerit + 0.30 * overcame) - GoalQuality.GIFT_MAX * gift
	if deflected then
		score = math.min(score, GoalQuality.DEFLECTION_CAP)
	end

	local tags = verdict.tags
	if passes >= 3 and involved >= 3 then table.insert(tags, "jugada_colectiva") end
	if beaten >= 1 then table.insert(tags, "regate") end
	if finta >= 1 then table.insert(tags, "finta") end
	if wallPlay then table.insert(tags, "pared") end
	if shotDistance >= 220 and speedScore >= 0.5 then table.insert(tags, "remate_lejano") end
	if placement >= 0.8 then table.insert(tags, "esquinado") end
	if pressure >= 0.6 then table.insert(tags, "bajo_presion") end
	if laneTight >= 0.5 then table.insert(tags, "entre_defensas") end

	verdict.factors = { team = teamEffort, skill = individual, shot = shotMerit, overcame = overcame, gift = gift }
	verdict.details.passes, verdict.details.involved = passes, involved
	verdict.details.beaten, verdict.details.feints, verdict.details.wallPlay = beaten, finta, wallPlay
	verdict.details.shotDistance, verdict.details.shotSpeed = shotDistance, speed
	verdict.details.goalSideDefenders, verdict.details.nearestDefender = goalSide, nearestToBall
	verdict.details.seconds = duration
	return finish(score)
end

-- Feed one match step. Returns the evaluations of the goals confirmed in it.
function GoalQuality:Observe(result, state)
	local out = {}
	if type(result) ~= "table" or type(state) ~= "table" then
		return out
	end
	local tick = state.tick or (state.coreWorld and state.coreWorld.tick) or 0
	if self.lastTick and tick < self.lastTick then
		self:Reset() -- the match was restarted
	end
	self.lastTick = tick
	if result.phase ~= "playing" and result.phase ~= "goalPause" then
		return out
	end
	self:_record(result, state, tick)
	for _, event in ipairs(result.ruleEvents or {}) do
		if event.kind == "goalScored" and (event.team == "red" or event.team == "blue") then
			table.insert(out, self:Evaluate(event, event.tick or tick))
			-- The next attack starts from scratch.
			self.touches, self.walls = {}, {}
		elseif event.kind == "matchStarted" then
			self:Reset()
		end
	end
	return out
end

return GoalQuality
