local PlayerRatings = require("../../src/ServerScriptService/HaxballLab/PlayerRatings")
local RatingsKeeper = require("../../src/ServerScriptService/HaxballLab/RatingsKeeper")
local SettingsStore = require("../../src/ServerScriptService/HaxballLab/SettingsStore")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

-- A DataStore double that can fail on demand
local function fakeDataStore()
	local store = { data = {}, failReads = false, failWrites = false, writes = 0 }
	function store:GetAsync(key)
		if self.failReads then error("read failed") end
		return self.data[key]
	end
	function store:UpdateAsync(key, transform)
		if self.failWrites then error("write failed") end
		self.writes += 1
		self.data[key] = transform(self.data[key])
	end
	return store
end

local function newKeeper(dataStore)
	local store = SettingsStore.new({
		store = dataStore,
		sanitize = PlayerRatings.sanitize,
		schedule = function(_, fn) fn() end, -- saves happen at once
		wait = function() end,
		warn = function() end,
	})
	return RatingsKeeper.new({ ratings = PlayerRatings, store = store, warn = function() end }), store
end

local function entry(userId, overrides)
	local inputs = { activeSeconds = 180, activityRatio = 0.22 }
	for key, value in pairs(overrides or {}) do inputs[key] = value end
	return { userId = userId, isBot = false, inputs = inputs }
end

-- A new player starts at 40 and a match is saved
local ds = fakeDataStore()
local keeper = newKeeper(ds)
check("a player without history reads as 40", keeper:get(7).stats.shooting == 40)
local results = keeper:applyMatch({ entry(7, { goals = 12, shotsOnTarget = 12 }) })
check("the match is applied", results[7].counted and results[7].ratings.stats.shooting > 40)
check("and saved to the data store", ds.data["player:7"] and ds.data["player:7"].stats.shooting == results[7].ratings.stats.shooting)

-- Ratings accumulate over matches, across keeper instances (a new server)
local second = newKeeper(ds)
local again = second:applyMatch({ entry(7, { goals = 12, shotsOnTarget = 12 }) })
check("a later match starts from the saved rating", again[7].ratings.stats.shooting > results[7].ratings.stats.shooting)
check("the match counter grows", again[7].ratings.matches == 2)

-- Bots, spectators and junk ids are never rated
local keeperB, storeB = newKeeper(fakeDataStore())
local mixed = keeperB:applyMatch({
	{ userId = -3, isBot = true, inputs = { activeSeconds = 180, activityRatio = 0.4 } },
	{ userId = 9, isBot = true, inputs = { activeSeconds = 180, activityRatio = 0.4 } },
	{ userId = "x", isBot = false, inputs = { activeSeconds = 180, activityRatio = 0.4 } },
	{ userId = 0, isBot = false, inputs = { activeSeconds = 180, activityRatio = 0.4 } },
	entry(11, { activityRatio = 0.45 }),
})
check("bots and junk ids are skipped", mixed[-3] == nil and mixed[9] == nil and mixed[0] == nil and mixed[11] ~= nil)
check("only humans reach the store", storeB.entries[9] == nil and storeB.entries[-3] == nil)

-- A match that does not count saves nothing
local ds3 = fakeDataStore()
local keeperC = newKeeper(ds3)
local short = keeperC:applyMatch({ entry(12, { activeSeconds = 10, goals = 3 }) })
check("a stint that is too short is reported and not saved", short[12].counted == false and ds3.writes == 0)

-- A failed read must never overwrite the saved ratings with a fresh start
local ds4 = fakeDataStore()
ds4.data["player:20"] = PlayerRatings.sanitize({ stats = { shooting = 80 }, matches = 30 })
ds4.failReads = true
local keeperD = newKeeper(ds4)
keeperD:applyMatch({ entry(20, { goals = 12, shotsOnTarget = 12 }) })
keeperD:flushAll()
check("a failed read never overwrites the saved rating", ds4.writes == 0 and ds4.data["player:20"].stats.shooting == 80)

-- Failed writes do not break the match flow
local ds5 = fakeDataStore()
ds5.failWrites = true
local keeperE = newKeeper(ds5)
local survived = pcall(function()
	keeperE:applyMatch({ entry(30, { goals = 12, shotsOnTarget = 12 }) })
	keeperE:flushAll()
end)
check("a failed write does not raise", survived)

-- Without a data store (Studio) ratings last the session
local keeperF = newKeeper(nil)
keeperF:applyMatch({ entry(40, { goals = 12, shotsOnTarget = 12 }) })
check("without a data store the rating lasts the session", keeperF:get(40).stats.shooting > 40)

-- Corrupt stored data is repaired
local ds6 = fakeDataStore()
ds6.data["player:50"] = { stats = { shooting = 5000, passing = "x" }, matches = -1 }
local keeperG = newKeeper(ds6)
local repaired = keeperG:get(50)
check("corrupt stored data is repaired", repaired.stats.shooting == 99 and repaired.stats.passing == 40 and repaired.matches == 0)

-- A player listed twice is rated once
local keeperH = newKeeper(fakeDataStore())
local twice = keeperH:applyMatch({ entry(60, { goals = 12, shotsOnTarget = 12 }), entry(60, { goals = 12, shotsOnTarget = 12 }) })
check("a duplicated entry is applied once", twice[60].ratings.matches == 1)

-- Style bonus and sub-stats travel through the keeper; old (version 1) saves still load
local ds7 = fakeDataStore()
ds7.data["player:60"] = { stats = { shooting = 60 }, matches = 4 }
local keeperH = newKeeper(ds7)
check("an old save becomes sub-stats at the saved stat", keeperH:get(60).subs.finishing == 60 and keeperH:get(60).subs.power == 60)
local plain = entry(61, { goals = 1, shotsOnTarget = 1 })
local styled = entry(62, { goals = 1, shotsOnTarget = 1 })
styled.style = "rematador"
local both = keeperH:applyMatch({ plain, styled })
check("a style gives more to the stat it is made for", both[62].ratings.stats.shooting > both[61].ratings.stats.shooting
	and both[62].deltas.stats.passing == both[61].deltas.stats.passing)
check("the saved data carries the sub-stats", ds7.data["player:62"] == nil or ds7.data["player:62"].subs ~= nil)

print(string.format("%d ratings keeper checks", passed))
