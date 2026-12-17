-- Per-player stat ratings, from 40 to 99, that move a little after every match.
--
-- Six stats (movilidad, disparo, pase, regate, defensa, físico), each one the average of its sub-stats (two to
-- four per stat, see PlayerRatings.Subs). The sub-stats are what is really rated and saved; a stat is just their
-- average, so it can never rise more than its best sub-stat. A provisional OVR is derived for display, never persisted.
--
-- Rules (pure functions, no Roblox services, so the whole thing is unit-tested):
--   * Every sub-stat starts at 40 and can never leave 40..99.
--   * Outside placement, a sub-stat can gain up to 6 or lose up to 5 per match.
--     During the first three counted matches, gains and ordinary drops are accelerated.
--   * A small, fading placement signal calibrates all six stats when some sub-stats have no direct evidence;
--     after placement, those sub-stats stay unchanged until the player performs the relevant actions.
--   * Close to 99, the same performance is worth less (diminishing returns), so 99 takes a long career.
--   * Play styles help the stats they are made for: a bonus on the gain of those sub-stats (never past +6).
--   * Short stints count less, and a stint under MinActiveSeconds does not count at all.
-- Every threshold lives in PlayerRatings.Tuning: they are first values, meant to be tuned with real matches.
local PlayerRatings = {}

PlayerRatings.Min = 40
PlayerRatings.Max = 99
PlayerRatings.MaxGain = 6
PlayerRatings.MaxDrop = 5
PlayerRatings.Version = 2

PlayerRatings.Stats = { "mobility", "shooting", "passing", "dribbling", "defense", "physical" }

-- Provisional OVR for the profile badge. Keep the calculation isolated so its future dynamic version
-- can replace this function without changing saved ratings or the UI.
PlayerRatings.OverallWeights = {
	mobility = 0.18,
	shooting = 0.18,
	passing = 0.17,
	dribbling = 0.17,
	defense = 0.15,
	physical = 0.15,
}
PlayerRatings.OverallBalanceWeight = 0.10
PlayerRatings.Labels = {
	mobility = "Movilidad",
	shooting = "Disparo",
	passing = "Pase",
	dribbling = "Regate",
	defense = "Defensa",
	physical = "Físico",
}

-- Sub-stats of each stat, in display order.
PlayerRatings.Subs = {
	mobility = { "pace", "stamina" },
	shooting = { "finishing", "longShots", "power", "positioning" },
	passing = { "accuracy", "creation" },
	dribbling = { "efficiency", "carrying" },
	defense = { "anticipation", "recovery" },
	physical = { "duels", "intervention" },
}
PlayerRatings.SubLabels = {
	pace = "Ritmo", stamina = "Constancia",
	finishing = "Definición", longShots = "Tiros lejanos", power = "Potencia de disparo", positioning = "Posicionamiento",
	accuracy = "Precisión", creation = "Creación",
	efficiency = "Eficacia", carrying = "Conducción",
	anticipation = "Anticipación", recovery = "Recuperación",
	duels = "Duelos ganados", intervention = "Intervención",
}
PlayerRatings.SubExplanations = {
	pace = "Distancia recorrida frente a lo que correrías a máxima velocidad.",
	stamina = "Cuánto del tiempo en cancha estás realmente en movimiento.",
	finishing = "Goles y tiros a puerta por minuto.",
	longShots = "Tiros a puerta y goles desde lejos.",
	power = "Velocidad de tus tiros a puerta.",
	positioning = "Cuánto apareces en zona de remate cuando tu equipo tiene el balón.",
	accuracy = "Pases completados frente a balones perdidos.",
	creation = "Pases clave, asistencias y preasistencias por minuto.",
	efficiency = "Regates ganados frente a regates perdidos.",
	carrying = "Avances con balón y rivales superados por minuto.",
	anticipation = "Intercepciones (y autogoles en contra) por minuto.",
	recovery = "Acciones defensivas y balones recuperados por minuto.",
	duels = "Duelos físicos ganados frente a perdidos.",
	intervention = "Con qué frecuencia te metes en duelos junto al balón.",
}

-- Which stat each sub-stat belongs to.
local statOfSub = {}
for stat, subs in pairs(PlayerRatings.Subs) do
	for _, sub in ipairs(subs) do
		statOfSub[sub] = stat
	end
end
PlayerRatings.StatOfSub = statOfSub

PlayerRatings.Tuning = {
	-- Seconds on the pitch below which the match does not count, and the stint that counts fully.
	MinActiveSeconds = 45,
	FullActiveSeconds = 150,
	-- Most goals (or assists) one match can add to the career totals.
	MaxCountedPerMatch = 30,
	-- Diminishing returns: the gain is multiplied by (1 - t) ^ HeadroomExponent, with t = how far the rating is
	-- from 40 towards 99, but never by less than HeadroomFloor. Measured by simulation (see the tests), for a
	-- sub-stat that keeps earning 80% of a perfect match: about 18 matches to reach 80, 37 for 90, 60 for 95 and
	-- 90-100 for 99. Perfect matches every time would still need ~65. It is a ranking goal for a top player,
	-- not a myth.
	HeadroomExponent = 1.5,
	HeadroomFloor = 0.04,
	DropFloor = 0.35,
	-- Colocación: 1.ª partida x2.5, 2.ª x2, 3.ª x1.5; desde la 4.ª, ritmo normal.
	PlacementMatches = 3,
	PlacementBoost = 2.5,
	-- Peso de la señal global que rellena evidencia ausente durante la colocación; baja con cada partida.
	PlacementCalibrationWeight = 0.25,
	-- Ratio sub-stats: `neutral` changes nothing, `perfect` earns the full +6; `min` = attempts needed to count.
	Pace = { neutral = 0.22, perfect = 0.45 },
	Stamina = { neutral = 0.5, perfect = 0.85 },
	Positioning = { neutral = 0.15, perfect = 0.4, minPossessionSeconds = 20 },
	Power = { neutral = 5.5, perfect = 8.5 },
	Accuracy = { neutral = 0.7, perfect = 0.92, min = 3 },
	Efficiency = { neutral = 0.5, perfect = 0.85, min = 2 },
	Duels = { neutral = 0.5, perfect = 0.8, min = 3 },
	-- Rate sub-stats: weighted net actions per active minute; `perfect` is the rate that earns the full +6.
	Finishing = { perfect = 1.6, goals = 3, shotsOnTarget = 1 },
	LongShots = { perfect = 0.7, longGoals = 3, longShotsOnTarget = 1 },
	Creation = { perfect = 1.4, keyPasses = 1, assists = 3, preAssists = 1.5 },
	Carrying = { perfect = 1.6, progressiveCarries = 1, dribblesWon = 2 },
	Anticipation = { perfect = 1.0, interceptions = 1.5, ownGoals = -4 },
	Recovery = { perfect = 1.8, defensiveActions = 1.5, recoveries = 1 },
	Intervention = { perfect = 1.2, duelsWon = 1, duelsLost = 1 },
}

-- Gain multiplier of a style on the stat or sub-stat it is made for (a sub-stat entry wins over its stat's).
-- The gain still never passes +6; the drops are not softened. Ids are PlayStyles ids.
PlayerRatings.StyleBonus = {
	firme = { physical = 1.35 },
	defensor = { defense = 1.2, physical = 1.15 },
	recuperador = { recovery = 1.35, mobility = 1.1 },
	distribuidor = { passing = 1.3 },
	conductor = { dribbling = 1.3, mobility = 1.1 },
	rematador = { shooting = 1.3 },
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

local function allSubs()
	local list = {}
	for _, stat in ipairs(PlayerRatings.Stats) do
		for _, sub in ipairs(PlayerRatings.Subs[stat]) do
			table.insert(list, sub)
		end
	end
	return list
end
PlayerRatings.SubList = allSubs()

-- A stat is the average of its sub-stats.
function PlayerRatings.statsOf(subs)
	local stats = {}
	for _, stat in ipairs(PlayerRatings.Stats) do
		local total, count = 0, 0
		for _, sub in ipairs(PlayerRatings.Subs[stat]) do
			total += subs[sub] or PlayerRatings.Min
			count += 1
		end
		stats[stat] = round1(total / count)
	end
	return stats
end

-- Temporary OVR: 90% weighted average + 10% average of the three weakest stats.
-- This is a derived display value; it is intentionally not added to saves.
function PlayerRatings.overall(stats)
	local weighted, values = 0, {}
	for _, stat in ipairs(PlayerRatings.Stats) do
		local value = clamp(number(type(stats) == "table" and stats[stat]), PlayerRatings.Min, PlayerRatings.Max)
		weighted += value * PlayerRatings.OverallWeights[stat]
		table.insert(values, value)
	end
	table.sort(values)
	local weakest = (values[1] + values[2] + values[3]) / 3
	local balance = PlayerRatings.OverallBalanceWeight
	return math.floor(weighted * (1 - balance) + weakest * balance + 0.5)
end

-- A fresh set of ratings.
function PlayerRatings.new()
	local subs = {}
	for _, sub in ipairs(PlayerRatings.SubList) do
		subs[sub] = PlayerRatings.Min
	end
	-- goals / assists: career totals of the matches that counted (saves from before them start at 0).
	return { version = PlayerRatings.Version, matches = 0, goals = 0, assists = 0, subs = subs, stats = PlayerRatings.statsOf(subs) }
end

-- Whatever was stored (or sent) becomes a valid set of ratings, or nil when it is not a table at all.
-- Version 1 saves only had the six stats: each of their sub-stats starts at the saved stat.
function PlayerRatings.sanitize(data)
	if type(data) ~= "table" then
		return nil
	end
	local clean = PlayerRatings.new()
	local savedSubs = type(data.subs) == "table" and data.subs or {}
	local savedStats = type(data.stats) == "table" and data.stats or {}
	for _, stat in ipairs(PlayerRatings.Stats) do
		for _, sub in ipairs(PlayerRatings.Subs[stat]) do
			local value = savedSubs[sub]
			if type(value) ~= "number" then
				value = savedStats[stat]
			end
			if type(value) == "number" and value == value then
				clean.subs[sub] = round1(clamp(value, PlayerRatings.Min, PlayerRatings.Max))
			end
		end
	end
	clean.stats = PlayerRatings.statsOf(clean.subs)
	clean.matches = math.floor(clamp(number(data.matches), 0, 1000000))
	clean.goals = math.floor(clamp(number(data.goals), 0, 1000000))
	clean.assists = math.floor(clamp(number(data.assists), 0, 1000000))
	-- What the last counted match changed, for the +/- next to each number in the profile.
	local last = type(data.last) == "table" and data.last or nil
	if last then
		local function changes(saved, names)
			local copy = {}
			for _, name in ipairs(names) do
				copy[name] = round1(clamp(number(type(saved) == "table" and saved[name]), -PlayerRatings.Max, PlayerRatings.Max))
			end
			return copy
		end
		clean.last = { stats = changes(last.stats, PlayerRatings.Stats), subs = changes(last.subs, PlayerRatings.SubList) }
	end
	return clean
end

-- Position inside neutral..perfect as a score: 0 at neutral, 1 at perfect, down to -1 as it falls to 0.
local function share(value, range)
	if value >= range.neutral then
		return clamp((value - range.neutral) / (range.perfect - range.neutral), 0, 1)
	end
	return -clamp((range.neutral - value) / range.neutral, 0, 1)
end

-- How well the match went in each sub-stat, from -1 (as bad as it gets) to 1 (perfect). nil = not measured.
function PlayerRatings.performance(inputs)
	local tuning = PlayerRatings.Tuning
	local minutes = math.max(number(inputs.activeSeconds) / 60, 1 / 60)
	local result = {}

	-- Rate: weighted net actions per active minute against the `perfect` rate. No actions at all = no evidence.
	local function rate(id, group, gainOnly)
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
			return
		end
		local score = clamp(net / minutes / group.perfect, -1, 1)
		result[id] = gainOnly and math.max(score, 0) or score
	end
	-- Ratio of good over all attempts, once there are enough attempts to mean something.
	local function ratio(id, good, bad, range)
		local total = number(inputs[good]) + number(inputs[bad])
		if total >= range.min then
			result[id] = share(number(inputs[good]) / total, range)
		end
	end

	-- Mobility is always measured.
	result.pace = share(clamp(number(inputs.activityRatio), 0, 1), tuning.Pace)
	local activeSeconds = math.max(number(inputs.activeSeconds), 1)
	result.stamina = share(clamp(number(inputs.movingSeconds) / activeSeconds, 0, 1), tuning.Stamina)

	rate("finishing", tuning.Finishing)
	rate("longShots", tuning.LongShots, true)
	if number(inputs.shotPowerCount) > 0 then
		result.power = share(number(inputs.shotPowerSum) / number(inputs.shotPowerCount), tuning.Power)
	end
	local possession = number(inputs.possessionSeconds)
	if possession >= tuning.Positioning.minPossessionSeconds then
		-- Being up front never costs: a defender does not lose shooting for defending.
		result.positioning = math.max(share(clamp(number(inputs.attackSeconds) / possession, 0, 1), tuning.Positioning), 0)
	end
	ratio("accuracy", "passes", "losses", tuning.Accuracy)
	rate("creation", tuning.Creation, true)
	ratio("efficiency", "dribblesWon", "dribblesLost", tuning.Efficiency)
	rate("carrying", tuning.Carrying, true)
	rate("anticipation", tuning.Anticipation)
	rate("recovery", tuning.Recovery, true)
	ratio("duels", "duelsWon", "duelsLost", tuning.Duels)
	rate("intervention", tuning.Intervention, true)
	return result
end

-- How much of the full gain a rating can still earn: 1 at 40, shrinking towards the floor as it nears 99.
function PlayerRatings.headroom(rating)
	local tuning = PlayerRatings.Tuning
	local t = clamp((number(rating) - PlayerRatings.Min) / (PlayerRatings.Max - PlayerRatings.Min), 0, 1)
	return math.max(tuning.HeadroomFloor, (1 - t) ^ tuning.HeadroomExponent)
end

-- Multiplicador de subida según las partidas ya contadas.
function PlayerRatings.placement(matches)
	local tuning = PlayerRatings.Tuning
	local left = clamp(1 - number(matches) / tuning.PlacementMatches, 0, 1)
	return 1 + (tuning.PlacementBoost - 1) * left
end

-- Gain multiplier of a play style on a sub-stat.
function PlayerRatings.styleBonus(styleId, sub)
	local bonuses = type(styleId) == "string" and PlayerRatings.StyleBonus[styleId]
	if not bonuses then
		return 1
	end
	return bonuses[sub] or bonuses[statOfSub[sub]] or 1
end

-- Applies one match. Returns the new ratings, the change per stat and per sub-stat ({ stats, subs }) and whether
-- the match counted. `ratings` is not modified. `inputs` comes from MatchPerformance:RatingInputs();
-- `styleId` is the PlayStyles id the player wore (nil = none).
function PlayerRatings.apply(ratings, inputs, styleId)
	local current = PlayerRatings.sanitize(ratings) or PlayerRatings.new()
	local before = current.stats
	local deltas = { stats = {}, subs = {} }
	for _, stat in ipairs(PlayerRatings.Stats) do
		deltas.stats[stat] = 0
	end
	for _, sub in ipairs(PlayerRatings.SubList) do
		deltas.subs[sub] = 0
	end
	local tuning = PlayerRatings.Tuning
	local activeSeconds = type(inputs) == "table" and number(inputs.activeSeconds) or 0
	if activeSeconds < tuning.MinActiveSeconds then
		return current, deltas, false
	end

	local weight = clamp(activeSeconds / tuning.FullActiveSeconds, 0, 1)
	local performance = PlayerRatings.performance(inputs)
	local placement = PlayerRatings.placement(current.matches)
	local calibrationBlend = 0
	if current.matches < tuning.PlacementMatches and tuning.PlacementBoost > 1 then
		calibrationBlend = tuning.PlacementCalibrationWeight
			* clamp((placement - 1) / (tuning.PlacementBoost - 1), 0, 1)
	end

	-- Average each category first, then average the categories with evidence. This gives each of the six stats
	-- the same voice, regardless of how many sub-stats it contains.
	local calibrationTotal, calibrationCount = 0, 0
	if calibrationBlend > 0 then
		for _, stat in ipairs(PlayerRatings.Stats) do
			local statTotal, statCount = 0, 0
			for _, sub in ipairs(PlayerRatings.Subs[stat]) do
				local value = performance[sub]
				if type(value) == "number" then
					statTotal += value
					statCount += 1
				end
			end
			if statCount > 0 then
				calibrationTotal += statTotal / statCount
				calibrationCount += 1
			end
		end
	end
	local calibrationScore = calibrationCount > 0 and calibrationTotal / calibrationCount or 0

	for _, sub in ipairs(PlayerRatings.SubList) do
		local score = performance[sub] or 0
		if calibrationBlend > 0 then
			-- Direct evidence keeps 75% of its weight on match one; the shared estimate fades to zero by match four.
			score = score * (1 - calibrationBlend) + calibrationScore * calibrationBlend
		end
		local change
		if score >= 0 then
			change = math.min(
				PlayerRatings.MaxGain * placement,
				score * PlayerRatings.MaxGain * PlayerRatings.headroom(current.subs[sub]) * PlayerRatings.styleBonus(styleId, sub)
					* clamp(type(inputs.gainScale) == "number" and inputs.gainScale or 1, 0, 1)
					* placement
			)
		else
			-- Placement accelerates ordinary drops too, but the hard per-match loss cap remains -5.
			change = math.max(-PlayerRatings.MaxDrop, score * PlayerRatings.MaxDrop
				* math.max(tuning.DropFloor, PlayerRatings.headroom(current.subs[sub])) * placement)
		end
		local old = current.subs[sub]
		local new = round1(clamp(old + change * weight, PlayerRatings.Min, PlayerRatings.Max))
		current.subs[sub] = new
		deltas.subs[sub] = round1(new - old)
	end
	current.stats = PlayerRatings.statsOf(current.subs)
	for _, stat in ipairs(PlayerRatings.Stats) do
		deltas.stats[stat] = round1(current.stats[stat] - before[stat])
	end
	current.last = deltas
	current.matches += 1
	-- A match cannot hold more than a handful of either; the cap keeps a bad input from inflating the totals.
	current.goals += math.floor(clamp(number(inputs.goals), 0, tuning.MaxCountedPerMatch))
	current.assists += math.floor(clamp(number(inputs.assists), 0, tuning.MaxCountedPerMatch))
	return current, deltas, true
end

return PlayerRatings
