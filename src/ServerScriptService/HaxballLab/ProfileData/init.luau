-- Where each player is active on the pitch and where their goals were kicked from, as two coarse grids.
-- Pure (no Roblox services): the tracker reads the running match, sanitize cleans what is stored.
-- Both grids are seen as "my team attacks to the right": the blue side is mirrored, so a career that
-- alternates sides still adds up.
local ProfileData = {}

ProfileData.Version = 1
ProfileData.Columns = 28
ProfileData.Rows = 16
ProfileData.Cells = ProfileData.Columns * ProfileData.Rows
-- One position sample every half second of play.
ProfileData.SampleTicks = 30
-- Past this many samples in one cell, the whole heat map is halved: recent play keeps counting.
ProfileData.MaxHeat = 4000
local MAX_GOALS = 100000
-- A defender's deflection keeps the goal with the attacker who shot this recently (ticks).
local DEFLECTION_TICKS = 240

local function count(value, limit)
	if type(value) ~= "number" or value ~= value then
		return 0
	end
	return math.floor(math.clamp(value, 0, limit))
end

local function grid(saved, limit)
	local list = {}
	for index = 1, ProfileData.Cells do
		list[index] = count(type(saved) == "table" and saved[index] or 0, limit)
	end
	return list
end

function ProfileData.new()
	return { version = ProfileData.Version, heat = grid(nil, 0), goals = grid(nil, 0) }
end

function ProfileData.sanitize(data)
	if type(data) ~= "table" then
		return nil
	end
	return { version = ProfileData.Version, heat = grid(data.heat, ProfileData.MaxHeat), goals = grid(data.goals, MAX_GOALS) }
end

-- Grid cell of a pitch position (world units, centre origin, y up). Row 1 is the top of the map.
function ProfileData.cellOf(x, y, team, bounds)
	if team == "blue" then
		x, y = -x, -y
	end
	local column = math.clamp(math.floor((x + bounds.halfWidth) / (bounds.halfWidth * 2) * ProfileData.Columns), 0, ProfileData.Columns - 1)
	local row = math.clamp(math.floor((bounds.halfHeight - y) / (bounds.halfHeight * 2) * ProfileData.Rows), 0, ProfileData.Rows - 1)
	return row * ProfileData.Columns + column + 1
end

-- Returns `saved` plus one match.
function ProfileData.add(saved, match)
	local total = ProfileData.sanitize(saved) or ProfileData.new()
	local peak = 0
	for index = 1, ProfileData.Cells do
		total.heat[index] += count(match.heat and match.heat[index] or 0, ProfileData.MaxHeat)
		total.goals[index] = math.min(MAX_GOALS, total.goals[index] + count(match.goals and match.goals[index] or 0, MAX_GOALS))
		peak = math.max(peak, total.heat[index])
	end
	if peak > ProfileData.MaxHeat then
		for index = 1, ProfileData.Cells do
			total.heat[index] = math.floor(total.heat[index] * ProfileData.MaxHeat / peak)
		end
	end
	return total
end

local Tracker = {}
Tracker.__index = Tracker

-- One per match session. `bounds` = { halfWidth, halfHeight } of the stadium.
function ProfileData.tracker(bounds)
	return setmetatable({ bounds = bounds, players = {}, kicks = {}, teamKick = {}, ticks = 0 }, Tracker)
end

function Tracker:reset()
	table.clear(self.players)
	table.clear(self.kicks)
	table.clear(self.teamKick)
	self.ticks = 0
end

function Tracker:_entry(userId)
	local entry = self.players[userId]
	if not entry then
		entry = { heat = {}, goals = {} }
		self.players[userId] = entry
	end
	return entry
end

-- Call once per simulated tick. `userOf(slot)` gives the human in a slot, or nil (empty or bot).
function Tracker:observe(result, state, userOf)
	local players = state.players or {}
	for _, event in ipairs(result.physicsEvents or {}) do
		if event.kind == "kick" and event.targetId == "ball" then
			local shooter = players[event.playerId]
			if shooter then
				local kick = { x = shooter.x, y = shooter.y, team = shooter.team, userId = userOf(event.playerId), tick = state.tick }
				self.kicks[event.playerId] = kick
				self.teamKick[shooter.team] = kick
			end
		end
	end
	for _, event in ipairs(result.ruleEvents or {}) do
		if event.kind == "goalScored" then
			self:_goal(event, state.tick, players, userOf)
		end
	end
	if result.phase ~= "playing" then
		return
	end
	self.ticks += 1
	if self.ticks % ProfileData.SampleTicks ~= 0 then
		return
	end
	for slot, disc in pairs(players) do
		local userId = userOf(slot)
		if userId then
			local heat = self:_entry(userId).heat
			local cell = ProfileData.cellOf(disc.x, disc.y, disc.team, self.bounds)
			heat[cell] = (heat[cell] or 0) + 1
		end
	end
end

-- The mark goes where the scorer struck the ball (or stood, when the goal was not kicked). Own goals leave none.
function Tracker:_goal(event, tick, players, userOf)
	local touch = event.lastTouch
	local slot = touch and type(touch.playerId) == "number" and touch.playerId
	if not slot then
		return
	end
	local userId, x, y, team = userOf(slot), nil, nil, touch.team
	local kick = self.kicks[slot]
	if touch.team ~= event.team then
		kick = self.teamKick[event.team]
		if not (kick and tick - kick.tick <= DEFLECTION_TICKS) then
			return
		end
		userId, team = kick.userId, kick.team
	end
	if kick and kick.userId == userId and tick - kick.tick <= DEFLECTION_TICKS then
		x, y = kick.x, kick.y
	elseif players[slot] then
		x, y = players[slot].x, players[slot].y
	end
	if userId and x then
		local goals = self:_entry(userId).goals
		local cell = ProfileData.cellOf(x, y, team, self.bounds)
		goals[cell] = (goals[cell] or 0) + 1
	end
end

-- Hands over the finished match as { [userId] = { heat, goals } } and starts again from nothing.
function Tracker:finish()
	local played = self.players
	self.players = {}
	table.clear(self.kicks)
	table.clear(self.teamKick)
	self.ticks = 0
	return played
end

return ProfileData
