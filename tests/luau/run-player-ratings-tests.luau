local PlayerRatings = require("../../src/ServerScriptService/HaxballLab/PlayerRatings")
-- Las comprobaciones de abajo miden el ritmo normal; la colocación se prueba al final.
local placementBoost = PlayerRatings.Tuning.PlacementBoost
PlayerRatings.Tuning.PlacementBoost = 1

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

local function near(a, b)
	return math.abs(a - b) < 0.051
end

-- A full 3-minute stint with nothing special: both mobility sub-stats sit exactly on neutral.
local function quiet(overrides)
	local inputs = {
		activeSeconds = 180,
		activityRatio = PlayerRatings.Tuning.Pace.neutral,
		movingSeconds = 180 * PlayerRatings.Tuning.Stamina.neutral,
	}
	for key, value in pairs(overrides or {}) do
		inputs[key] = value
	end
	return inputs
end

-- Structure: six stats, each with at least two sub-stats, every sub-stat labelled and explained
local fresh = PlayerRatings.new()
local allForty = true
local subCount = 0
local everyStatHasTwo = true
for _, id in ipairs(PlayerRatings.Stats) do
	allForty = allForty and fresh.stats[id] == 40 and PlayerRatings.Labels[id] ~= nil
	local subs = PlayerRatings.Subs[id]
	everyStatHasTwo = everyStatHasTwo and #subs >= 2
	for _, sub in ipairs(subs) do
		subCount += 1
		allForty = allForty and fresh.subs[sub] == 40 and PlayerRatings.SubLabels[sub] ~= nil
			and PlayerRatings.SubExplanations[sub] ~= nil and PlayerRatings.StatOfSub[sub] == id
	end
end
check("six stats start at 40", #PlayerRatings.Stats == 6 and allForty and fresh.matches == 0)
local weightTotal = 0
for _, weight in pairs(PlayerRatings.OverallWeights) do
	weightTotal += weight
end
check("OVR weights include all six stats and sum to 100%", math.abs(weightTotal - 1) < 0.00001
	and #PlayerRatings.Stats == 6)
check("a balanced set of 94s displays 94 OVR", PlayerRatings.overall({
	mobility = 94, shooting = 94, passing = 94, dribbling = 94, defense = 94, physical = 94,
}) == 94)
check("the three weakest stats temper a highly specialized OVR", PlayerRatings.overall({
	mobility = 99, shooting = 99, passing = 99, dribbling = 40, defense = 40, physical = 40,
}) == 68)
check("OVR is derived and is not added to saved rating data", fresh.ovr == nil and fresh.overall == nil)
check("every stat has at least two sub-stats", everyStatHasTwo and subCount == #PlayerRatings.SubList and subCount >= 12)
check("there is no overall rating field", fresh.overall == nil and fresh.ovr == nil)

-- A perfect match in one sub-stat is worth exactly +6 to it, and only that one moves
local after, deltas, counted = PlayerRatings.apply(fresh, quiet({ goals = 12, shotsOnTarget = 12 }))
check("a perfect finishing match gives +6 to finishing", counted and near(deltas.subs.finishing, 6) and near(after.subs.finishing, 46))
check("a stat is the average of its sub-stats", near(after.stats.shooting, (46 + 40 + 40 + 40) / 4))
check("sub-stats without evidence do not move", deltas.subs.accuracy == 0 and deltas.subs.efficiency == 0
	and deltas.subs.anticipation == 0 and deltas.subs.duels == 0 and deltas.subs.longShots == 0)
check("the input ratings are not modified", fresh.subs.finishing == 40 and fresh.matches == 0)
check("the match is counted", after.matches == 1)

-- Career totals: goals and assists of the matches that counted, kept across saves
local scorer = quiet({ goals = 3, assists = 2, shotsOnTarget = 3 })
local once = PlayerRatings.apply(fresh, scorer)
local twice = PlayerRatings.apply(once, quiet({ goals = 1, assists = 0 }))
check("a new player has no goals or assists", fresh.goals == 0 and fresh.assists == 0)
check("a match adds its goals and assists", once.goals == 3 and once.assists == 2 and once.matches == 1)
check("totals add up over matches", twice.goals == 4 and twice.assists == 2 and twice.matches == 2)
local short, _, shortCounted = PlayerRatings.apply(fresh, { activeSeconds = 5, goals = 9, assists = 9 })
check("a match that does not count adds nothing", shortCounted == false and short.goals == 0 and short.assists == 0 and short.matches == 0)
local huge = PlayerRatings.apply(fresh, quiet({ goals = 1e9, assists = 1e9 }))
check("one match cannot inflate the totals", huge.goals == PlayerRatings.Tuning.MaxCountedPerMatch and huge.assists == PlayerRatings.Tuning.MaxCountedPerMatch)
check("saves from before the totals load with zero", PlayerRatings.sanitize({ matches = 7, subs = {}, stats = {} }).goals == 0
	and PlayerRatings.sanitize({ matches = 7 }).assists == 0 and PlayerRatings.sanitize({ matches = 7 }).matches == 7)
check("junk totals are cleaned", PlayerRatings.sanitize({ goals = -5, assists = "x" }).goals == 0 and PlayerRatings.sanitize({ goals = -5, assists = "x" }).assists == 0
	and PlayerRatings.sanitize({ goals = 2.9 }).goals == 2)

-- No stat ever rises more than 6 in a match, however absurd the numbers (and styles cannot beat that either)
local everything = quiet({
	goals = 1e6, shotsOnTarget = 1e6, passes = 1e6, keyPasses = 1e6, assists = 1e6, dribblesWon = 1e6,
	progressiveCarries = 1e6, interceptions = 1e6, defensiveActions = 1e6, recoveries = 1e6, duelsWon = 1e6,
	longGoals = 1e6, longShotsOnTarget = 1e6, shotPowerSum = 1e7, shotPowerCount = 1e6, possessionSeconds = 100,
	attackSeconds = 100, activityRatio = 1, movingSeconds = 180,
})
for _, style in ipairs({ "none", "firme", "defensor", "recuperador", "distribuidor", "conductor", "rematador" }) do
	local _, huge = PlayerRatings.apply(fresh, everything, style)
	local worst = 0
	for _, value in pairs(huge.subs) do worst = math.max(worst, value) end
	for _, value in pairs(huge.stats) do worst = math.max(worst, value) end
	check("nothing rises more than 6 in one match (" .. style .. ")", worst <= 6.0001)
end

-- Mobility: standing still costs, running earns
local rested = PlayerRatings.sanitize({ stats = { mobility = 60 } })
local _, still = PlayerRatings.apply(rested, quiet({ activityRatio = 0, movingSeconds = 0 }))
check("a static player at 60 loses less than at 40", near(still.stats.mobility, -2.7))
local _, runner = PlayerRatings.apply(fresh, quiet({ activityRatio = 0.45, movingSeconds = 180 * 0.85 }))
check("a very active player gains +6 mobility", near(runner.stats.mobility, 6))
local _, neutral = PlayerRatings.apply(fresh, quiet())
check("neutral activity changes nothing", neutral.stats.mobility == 0)
local _, jogger = PlayerRatings.apply(fresh, quiet({ activityRatio = 0.45, movingSeconds = 180 * 0.5 }))
check("pace and constancy are rated separately", near(jogger.subs.pace, 6) and jogger.subs.stamina == 0)

-- Losing hurts less than winning pays, and the floor holds
local _, bad = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { passing = 70 } }), quiet({ passes = 1, losses = 20 }))
check("a terrible passing match costs less at 70", bad.subs.accuracy < -1.4 and bad.subs.accuracy >= -1.8 and bad.stats.passing >= -5)
local floorAfter = PlayerRatings.apply(fresh, quiet({ losses = 100, ownGoals = 50, duelsLost = 100, dribblesLost = 50 }))
check("ratings never go under 40", floorAfter.stats.passing == 40 and floorAfter.stats.defense == 40
	and floorAfter.stats.physical >= 40 and floorAfter.stats.dribbling == 40 and floorAfter.subs.duels == 40)

-- Ratios need enough attempts to mean anything
local _, oneLoss = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { passing = 70 } }), quiet({ losses = 1 }))
check("one lost ball is not enough to judge accuracy", oneLoss.subs.accuracy == 0)
local _, clean = PlayerRatings.apply(fresh, quiet({ passes = 10, losses = 0 }))
check("clean passing earns accuracy", near(clean.subs.accuracy, 6))
local _, dribbler = PlayerRatings.apply(fresh, quiet({ dribblesWon = 3, dribblesLost = 0 }))
check("beating rivals earns dribbling efficiency and carrying", near(dribbler.subs.efficiency, 6) and dribbler.subs.carrying > 0)
local _, duelist = PlayerRatings.apply(fresh, quiet({ duelsWon = 4, duelsLost = 0 }))
check("winning duels earns physical", near(duelist.subs.duels, 6) and duelist.subs.intervention > 0)
local _, lostDuels = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { physical = 70 } }), quiet({ duelsWon = 0, duelsLost = 5 }))
check("losing duels costs duel rating but fighting is never punished", lostDuels.subs.duels < 0 and lostDuels.subs.intervention >= 0)

-- Shooting sub-stats
local _, power = PlayerRatings.apply(fresh, quiet({ shotPowerSum = 17, shotPowerCount = 2 }))
check("hard shots earn power", near(power.subs.power, 6) or power.subs.power > 5)
local _, soft = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { shooting = 70 } }), quiet({ shotPowerSum = 6, shotPowerCount = 2 }))
check("weak shots lose power", soft.subs.power < 0)
local _, farShots = PlayerRatings.apply(fresh, quiet({ longShotsOnTarget = 3, longGoals = 1 }))
check("long shots earn their own sub-stat", farShots.subs.longShots > 0 and farShots.subs.finishing == 0)
local _, upfront = PlayerRatings.apply(fresh, quiet({ possessionSeconds = 100, attackSeconds = 40 }))
check("being in the attack while the team has the ball earns positioning", near(upfront.subs.positioning, 6))
local _, defender = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { shooting = 70 } }), quiet({ possessionSeconds = 100, attackSeconds = 0 }))
check("a player who stays back never loses shooting for it", defender.subs.positioning == 0)
local _, brief = PlayerRatings.apply(fresh, quiet({ possessionSeconds = 5, attackSeconds = 5 }))
check("a few seconds of possession are not enough to judge positioning", brief.subs.positioning == 0)

-- Defense and passing sub-stats
local _, cutter = PlayerRatings.apply(fresh, quiet({ interceptions = 4, recoveries = 2, defensiveActions = 2 }))
check("interceptions earn anticipation and recoveries earn recovery", cutter.subs.anticipation > 0 and cutter.subs.recovery > 0)
local _, ownGoal = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { defense = 70 } }), quiet({ ownGoals = 1 }))
check("an own goal hurts anticipation", ownGoal.subs.anticipation < 0)
local _, maker = PlayerRatings.apply(fresh, quiet({ keyPasses = 3, assists = 1, preAssists = 1 }))
check("key passes and assists earn creation", maker.subs.creation > 0)

-- Play styles help the stats they are made for
local middling = quiet({ goals = 1, shotsOnTarget = 1, passes = 5, losses = 1, duelsWon = 2, duelsLost = 1 })
local _, plain = PlayerRatings.apply(fresh, middling)
local _, striker = PlayerRatings.apply(fresh, middling, "rematador")
local _, wall = PlayerRatings.apply(fresh, middling, "firme")
local _, passer = PlayerRatings.apply(fresh, middling, "distribuidor")
check("the striker style gains more shooting", striker.stats.shooting > plain.stats.shooting)
check("the firm style gains more physical", wall.stats.physical > plain.stats.physical)
check("the passer style gains more passing", passer.stats.passing > plain.stats.passing)
check("a style does not help the stats it is not for", striker.stats.passing == plain.stats.passing
	and wall.stats.shooting == plain.stats.shooting)
local _, lossStriker = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { passing = 70 } }), quiet({ passes = 1, losses = 20 }), "distribuidor")
local _, lossPlain = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { passing = 70 } }), quiet({ passes = 1, losses = 20 }))
check("styles do not soften the drops", lossStriker.subs.accuracy == lossPlain.subs.accuracy)
local _, mystery = PlayerRatings.apply(fresh, middling, "inventado")
check("an unknown style changes nothing", mystery.stats.shooting == plain.stats.shooting and mystery.stats.physical == plain.stats.physical)
check("the default style changes nothing", PlayerRatings.styleBonus("equilibrado", "finishing") == 1 and PlayerRatings.styleBonus(nil, "pace") == 1)

-- Diminishing returns: the same perfect match is worth less near the top
local high = PlayerRatings.sanitize({ subs = { finishing = 90 } })
local _, highDelta = PlayerRatings.apply(high, quiet({ goals = 12, shotsOnTarget = 12 }))
check("a perfect match at 90 gives much less than at 40", highDelta.subs.finishing < 2 and highDelta.subs.finishing > 0)
local nearTop = PlayerRatings.sanitize({ subs = { finishing = 99 } })
local capped = PlayerRatings.apply(nearTop, quiet({ goals = 12, shotsOnTarget = 12 }))
check("99 is the ceiling", capped.subs.finishing == 99)

-- How long 99 takes: hard but possible. A sub-stat that earns 80% of a perfect match every time.
local function matchesTo(score, target, bonus)
	local rating, matches = 40, 0
	while rating < target and matches < 5000 do
		local gain = math.min(PlayerRatings.MaxGain, score * PlayerRatings.MaxGain * PlayerRatings.headroom(rating) * (bonus or 1))
		rating = math.floor((rating + gain) * 10 + 0.5) / 10
		matches += 1
	end
	return matches
end
local toNinety, toTop = matchesTo(0.8, 90), matchesTo(0.8, 98.95)
check("a very good player reaches 90 in a few dozen matches", toNinety >= 25 and toNinety <= 50)
check("and 99 in about a hundred: hard, but possible", toTop >= 70 and toTop <= 130)
check("even perfect matches every time need more than 50 for 99", matchesTo(1, 98.95) > 50)
check("an average player (40% of perfect) does not get near the top soon", matchesTo(0.4, 90) > 60)
check("a style shortens the road in its own stat", matchesTo(0.8, 98.95, 1.3) < toTop)
local career, careerMatches = PlayerRatings.new(), 0
while career.subs.finishing < 98.95 and careerMatches < 600 do
	career = PlayerRatings.apply(career, quiet({ goals = 12, shotsOnTarget = 12 }))
	careerMatches += 1
end
check("repeated perfect matches do reach 99 through the real apply", career.subs.finishing >= 98.9 and careerMatches > 50)

-- Short stints
local _, tiny = PlayerRatings.apply(fresh, { activeSeconds = 20, activityRatio = 0.45, goals = 5 })
check("a stint under 45 seconds does not count", tiny.stats.mobility == 0 and tiny.stats.shooting == 0)
check("and it is reported as not counted", select(3, PlayerRatings.apply(fresh, { activeSeconds = 20 })) == false)
local _, half = PlayerRatings.apply(fresh, quiet({ activeSeconds = 75, goals = 12, shotsOnTarget = 12, movingSeconds = 75 * 0.5 }))
check("half a stint earns half the change", near(half.subs.finishing, 3))

-- Sanitize and migration
check("sanitize rejects non-tables", PlayerRatings.sanitize(nil) == nil and PlayerRatings.sanitize("x") == nil)
local repaired = PlayerRatings.sanitize({ subs = { pace = 500, finishing = -3, accuracy = 0 / 0, recovery = "x" }, matches = -4 })
check("sanitize clamps and repairs", repaired.subs.pace == 99 and repaired.subs.finishing == 40
	and repaired.subs.accuracy == 40 and repaired.subs.recovery == 40 and repaired.matches == 0)
check("stats are always recomputed from the sub-stats", repaired.stats.mobility == (99 + 40) / 2 or near(repaired.stats.mobility, 69.5))
local old = PlayerRatings.sanitize({ version = 1, stats = { shooting = 62.4, physical = 55 }, matches = 9 })
check("a version 1 save becomes sub-stats at the saved stat", old.subs.finishing == 62.4 and old.subs.positioning == 62.4
	and old.subs.duels == 55 and old.stats.shooting == 62.4 and old.matches == 9 and old.version == PlayerRatings.Version)
check("sanitize rounds to one decimal", PlayerRatings.sanitize({ subs = { duels = 55.5678 } }).subs.duels == 55.6)
local junk = PlayerRatings.apply({ stats = "no" }, nil)
check("apply survives junk ratings and junk inputs", junk.stats.physical == 40 and junk.matches == 0)

-- Colocación: tres partidas, con más peso al principio y calibración progresiva de las seis estadísticas.
PlayerRatings.Tuning.PlacementBoost = placementBoost
check("placement ends after three counted matches", PlayerRatings.Tuning.PlacementMatches == 3)
check("placement multipliers taper from 2.5x to normal",
	near(PlayerRatings.placement(0), 2.5)
	and near(PlayerRatings.placement(1), 2)
	and near(PlayerRatings.placement(2), 1.5)
	and PlayerRatings.placement(3) == 1
	and PlayerRatings.placement(500) == 1)

local placementInputs = quiet({ activityRatio = 0.45, movingSeconds = 180 * 0.85 })
local placementCareer = PlayerRatings.new()
for matchNumber = 1, 3 do
	local nextCareer, placementDeltas, placementCounted = PlayerRatings.apply(placementCareer, placementInputs)
	local allSixMoved = placementCounted
	for _, stat in ipairs(PlayerRatings.Stats) do
		allSixMoved = allSixMoved and placementDeltas.stats[stat] > 0
	end
	check("placement match " .. matchNumber .. " calibrates all six stats", allSixMoved)
	placementCareer = nextCareer
end
local fourthCareer, fourthDeltas = PlayerRatings.apply(placementCareer, placementInputs)
local evidenceOnly = fourthDeltas.stats.mobility > 0
for _, stat in ipairs(PlayerRatings.Stats) do
	if stat ~= "mobility" then
		evidenceOnly = evidenceOnly and fourthDeltas.stats[stat] == 0
	end
end
check("fourth match returns to evidence-only progression", evidenceOnly)

local poorStartingRatings = PlayerRatings.new()
for _, sub in ipairs(PlayerRatings.SubList) do
	poorStartingRatings.subs[sub] = 50
end
local poorFirst, poorFirstDeltas = PlayerRatings.apply(poorStartingRatings,
	quiet({ activityRatio = 0, movingSeconds = 0 }))
local allSixDropped, maxDrop = true, 0
for _, stat in ipairs(PlayerRatings.Stats) do
	allSixDropped = allSixDropped and poorFirstDeltas.stats[stat] < 0
end
for _, delta in pairs(poorFirstDeltas.subs) do
	maxDrop = math.max(maxDrop, -delta)
end
check("a poor first match also calibrates all six stats downward", allSixDropped)
check("placement never breaks the -5 per-sub-stat loss cap", maxDrop <= PlayerRatings.MaxDrop)

print(string.format("%d player ratings checks", passed))
