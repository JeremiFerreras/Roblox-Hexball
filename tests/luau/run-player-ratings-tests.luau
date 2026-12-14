local PlayerRatings = require("../../src/ServerScriptService/HaxballLab/PlayerRatings")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

local function near(a, b)
	return math.abs(a - b) < 0.051
end

-- A full 3-minute stint with nothing special: the ratio sits exactly on the neutral mobility.
local function quiet(overrides)
	local inputs = { activeSeconds = 180, activityRatio = PlayerRatings.Tuning.Mobility.neutral }
	for key, value in pairs(overrides or {}) do
		inputs[key] = value
	end
	return inputs
end

-- Fresh ratings
local fresh = PlayerRatings.new()
local allForty = true
for _, id in ipairs(PlayerRatings.Stats) do
	allForty = allForty and fresh.stats[id] == 40 and PlayerRatings.Labels[id] ~= nil
end
check("six stats start at 40", #PlayerRatings.Stats == 6 and allForty and fresh.matches == 0)
check("there is no overall rating field", fresh.overall == nil and fresh.ovr == nil)

-- A perfect match in one stat is worth exactly +6, and only that stat moves
local after, deltas, counted = PlayerRatings.apply(fresh, quiet({ goals = 12, shotsOnTarget = 12 }))
check("a perfect shooting match gives +6", counted and near(deltas.shooting, 6) and near(after.stats.shooting, 46))
check("stats without evidence do not move", deltas.passing == 0 and deltas.dribbling == 0
	and deltas.defense == 0 and deltas.physical == 0)
check("the input ratings are not modified", fresh.stats.shooting == 40 and fresh.matches == 0)
check("the match is counted", after.matches == 1)

-- Never more than +6 per match, however absurd the numbers
local _, huge = PlayerRatings.apply(fresh, quiet({ goals = 1000000, passes = 1000000, activityRatio = 1 }))
check("no stat rises more than 6", huge.shooting <= 6 and huge.passing <= 6 and huge.mobility <= 6)

-- Mobility: standing still costs, running earns
local _, still = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { mobility = 60 } }), quiet({ activityRatio = 0 }))
check("a static player loses 5 mobility", near(still.mobility, -5))
local _, runner = PlayerRatings.apply(fresh, quiet({ activityRatio = 0.45 }))
check("a very active player gains +6 mobility", near(runner.mobility, 6))
local _, neutral = PlayerRatings.apply(fresh, quiet())
check("neutral activity changes nothing", neutral.mobility == 0)

-- Losing hurts less than winning pays, and the floor holds
local _, bad = PlayerRatings.apply(PlayerRatings.sanitize({ stats = { passing = 70 } }), quiet({ losses = 100 }))
check("a terrible match costs at most 5", near(bad.passing, -5))
local floorAfter = PlayerRatings.apply(fresh, quiet({ losses = 100, ownGoals = 50, duelsLost = 100 }))
check("stats never go under 40", floorAfter.stats.passing == 40 and floorAfter.stats.defense == 40
	and floorAfter.stats.physical == 40)

-- Diminishing returns: the same perfect match is worth less near the top
local high = PlayerRatings.sanitize({ stats = { shooting = 90 } })
local _, highDelta = PlayerRatings.apply(high, quiet({ goals = 12, shotsOnTarget = 12 }))
check("a perfect match at 90 gives less than at 40", highDelta.shooting < 4 and highDelta.shooting > 0)
local nearTop = PlayerRatings.sanitize({ stats = { shooting = 99 } })
local capped = PlayerRatings.apply(nearTop, quiet({ goals = 12, shotsOnTarget = 12 }))
check("99 is the ceiling", capped.stats.shooting == 99)

-- 99 takes many perfect matches
local rating, matches = PlayerRatings.new(), 0
while rating.stats.shooting < 99 and matches < 500 do
	rating = PlayerRatings.apply(rating, quiet({ goals = 12, shotsOnTarget = 12 }))
	matches += 1
end
check("reaching 99 takes more than 20 perfect matches", rating.stats.shooting >= 98.9 and matches > 20)

-- Short stints
local _, tiny = PlayerRatings.apply(fresh, { activeSeconds = 20, activityRatio = 0.45, goals = 5 })
check("a stint under 45 seconds does not count", tiny.mobility == 0 and tiny.shooting == 0)
local _, tinyCounted = PlayerRatings.apply(fresh, { activeSeconds = 20, activityRatio = 0.45 })
check("and it is reported as not counted", select(3, PlayerRatings.apply(fresh, { activeSeconds = 20 })) == false
	and tinyCounted.mobility == 0)
local _, half = PlayerRatings.apply(fresh, quiet({ activeSeconds = 75, goals = 12, shotsOnTarget = 12 }))
check("half a stint earns half the change", near(half.shooting, 3))

-- Sub-stats add up inside a stat
local _, partial = PlayerRatings.apply(fresh, quiet({ passes = 3 }))
check("sub-stats add up inside one stat", partial.passing > 0 and partial.passing < 6)
local _, mixed = PlayerRatings.apply(fresh, quiet({ passes = 3, losses = 2 }))
check("losses take away from passing", mixed.passing < partial.passing)

-- Sanitize
check("sanitize rejects non-tables", PlayerRatings.sanitize(nil) == nil and PlayerRatings.sanitize("x") == nil)
local clean = PlayerRatings.sanitize({ stats = { mobility = 500, shooting = -3, passing = 0 / 0, defense = "x" }, matches = -4 })
check("sanitize clamps and repairs", clean.stats.mobility == 99 and clean.stats.shooting == 40
	and clean.stats.passing == 40 and clean.stats.defense == 40 and clean.matches == 0)
check("sanitize rounds to one decimal", PlayerRatings.sanitize({ stats = { physical = 55.5678 } }).stats.physical == 55.6)
local junk = PlayerRatings.apply({ stats = "no" }, nil)
check("apply survives junk ratings and junk inputs", junk.stats.physical == 40 and junk.matches == 0)

print(string.format("%d player ratings checks", passed))
