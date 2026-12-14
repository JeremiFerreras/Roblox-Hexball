-- Per-player stat ratings, from 40 to 99, that move a little after every match.
--
-- Six stats: mobility, shooting, passing, dribbling, defense and physical. Each one is built from sub-stats
-- (goals and shots on target for shooting, duels won and lost for physical...), which are the per-match
-- numbers MatchPerformance:RatingInputs() reports. There is NO single overall rating here: a stat is a stat.
--
-- Rules (pure functions, no Roblox services, so the whole thing is unit-tested):
--   * Every stat starts at 40 and can never leave 40..99.
--   * A match can raise a stat by 6 at most, and only a perfect match in that stat gets the 6. Close to 99 the
--     same performance is worth less (diminishing returns), so 99 is very hard to reach.
--   * A bad match lowers a stat by 5 at most: losing is a bit gentler than winning, never frustrating.
--   * A stat with no evidence in the match (a defender who never shot) does not move: no actions, no change.
--     Mobility is always measured, so standing still always costs.
--   * Short stints count less, and a stint under MinActiveSeconds does not count at all.
-- Every threshold lives in PlayerRatings.Tuning: they are first values, meant to be tuned with real matches.
local PlayerRatings = {}

PlayerRatings.Min = 40
PlayerRatings.Max = 99
PlayerRatings.MaxGain = 6
PlayerRatings.MaxDrop = 5
PlayerRatings.Version = 1

PlayerRatings.Stats = { "mobility", "shooting", "passing", "dribbling", "defense", "physical" }
PlayerRatings.Labels = {
	mobility = "Movilidad",
	shooting = "Disparo",
	passing = "Pase",
	dribbling = "Regate",
	defense = "Defensa",
	physical = "Físico",
}

PlayerRatings.Tuning = {
	-- Seconds on the pitch below which the match does not count, and the stint that counts fully.
	MinActiveSeconds = 45,
	FullActiveSeconds = 150,
	-- Diminishing returns: the gain is multiplied by (1 - t) ^ HeadroomExponent, with t = how far the rating is
	-- from 40 towards 99, but never by less than HeadroomFloor. About 25 perfect matches take a stat to 99.
	HeadroomExponent = 0.7,
	HeadroomFloor = 0.06,
	-- Mobility: distance covered as a share of what a full-speed run would cover in the same time.
	Mobility = { neutral = 0.22, perfect = 0.45 },
	-- Action stats: weighted net actions per active minute; `perfect` is the rate that earns the full +6.
	Shooting = { perfect = 1.6, goals = 3, shotsOnTarget = 1 },
	Passing = { perfect = 2.0, passes = 1, keyPasses = 1, assists = 3, preAssists = 1.5, losses = -1.5 },
	Dribbling = { perfect = 1.5, dribblesWon = 2, progressiveCarries = 1, dribblesLost = -1.5 },
	Defense = { perfect = 2.0, interceptions = 1.5, defensiveActions = 1.5, recoveries = 1, ownGoals = -4 },
	Physical = { perfect = 1.5, duelsWon = 1.5, duelsLost = -1 },
}

local function clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

local function round1(value)
	return math.floor(value * 10 + 0.5) / 10
end

local function number(value)
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return 0
	end
	return value
end

-- A fresh set of ratings.
function PlayerRatings.new()
	local stats = {}
	for _, id in ipairs(PlayerRatings.Stats) do
		stats[id] = PlayerRatings.Min
	end
	return { version = PlayerRatings.Version, matches = 0, stats = stats }
end

-- Whatever was stored (or sent) becomes a valid set of ratings, or nil when it is not a table at all.
function PlayerRatings.sanitize(data)
	if type(data) ~= "table" then
		return nil
	end
	local clean = PlayerRatings.new()
	local stats = type(data.stats) == "table" and data.stats or {}
	for _, id in ipairs(PlayerRatings.Stats) do
		local value = stats[id]
		if type(value) == "number" and value == value then
			clean.stats[id] = round1(clamp(value, PlayerRatings.Min, PlayerRatings.Max))
		end
	end
	local matches = number(data.matches)
	clean.matches = math.floor(clamp(matches, 0, 1000000))
	return clean
end

-- How well the match went in each stat, from -1 (as bad as it gets) to 1 (perfect). nil = not measured.
function PlayerRatings.performance(inputs)
	local tuning = PlayerRatings.Tuning
	local minutes = math.max(number(inputs.activeSeconds) / 60, 1 / 60)
	local result = {}

	local ratio = clamp(number(inputs.activityRatio), 0, 1)
	local mobility = tuning.Mobility
	if ratio >= mobility.neutral then
		result.mobility = clamp((ratio - mobility.neutral) / (mobility.perfect - mobility.neutral), 0, 1)
	else
		result.mobility = -clamp((mobility.neutral - ratio) / mobility.neutral, 0, 1)
	end

	local function actions(id, group)
		local net, seen = 0, false
		for name, weight in pairs(group) do
			if name ~= "perfect" then
				local count = number(inputs[name])
				if count ~= 0 then
					seen = true
				end
				net += count * weight
			end
		end
		if not seen then
			result[id] = 0
			return
		end
		result[id] = clamp(net / minutes / group.perfect, -1, 1)
	end
	actions("shooting", tuning.Shooting)
	actions("passing", tuning.Passing)
	actions("dribbling", tuning.Dribbling)
	actions("defense", tuning.Defense)
	actions("physical", tuning.Physical)
	return result
end

-- How much of the full gain a rating can still earn: 1 at 40, shrinking towards the floor as it nears 99.
function PlayerRatings.headroom(rating)
	local tuning = PlayerRatings.Tuning
	local t = clamp((number(rating) - PlayerRatings.Min) / (PlayerRatings.Max - PlayerRatings.Min), 0, 1)
	return math.max(tuning.HeadroomFloor, (1 - t) ^ tuning.HeadroomExponent)
end

-- Applies one match. Returns the new ratings, the change per stat and whether the match counted.
-- `ratings` is not modified. `inputs` comes from MatchPerformance:RatingInputs() (activeSeconds, activityRatio,
-- goals, shotsOnTarget, passes, keyPasses, assists, preAssists, losses, interceptions, defensiveActions,
-- recoveries, ownGoals, progressiveCarries, dribblesWon, dribblesLost, duelsWon, duelsLost).
function PlayerRatings.apply(ratings, inputs)
	local current = PlayerRatings.sanitize(ratings) or PlayerRatings.new()
	local deltas = {}
	for _, id in ipairs(PlayerRatings.Stats) do
		deltas[id] = 0
	end
	local tuning = PlayerRatings.Tuning
	local activeSeconds = type(inputs) == "table" and number(inputs.activeSeconds) or 0
	if activeSeconds < tuning.MinActiveSeconds then
		return current, deltas, false
	end

	local weight = clamp(activeSeconds / tuning.FullActiveSeconds, 0, 1)
	local performance = PlayerRatings.performance(inputs)
	for _, id in ipairs(PlayerRatings.Stats) do
		local score = performance[id] or 0
		local change
		if score >= 0 then
			change = score * PlayerRatings.MaxGain * PlayerRatings.headroom(current.stats[id])
		else
			change = score * PlayerRatings.MaxDrop
		end
		local before = current.stats[id]
		local after = round1(clamp(before + change * weight, PlayerRatings.Min, PlayerRatings.Max))
		current.stats[id] = after
		deltas[id] = round1(after - before)
	end
	current.matches += 1
	return current, deltas, true
end

return PlayerRatings
