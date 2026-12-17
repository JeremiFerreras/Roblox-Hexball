local PlayerRatings = require("../../src/ServerScriptService/HaxballLab/PlayerRatings")
local RatingsKeeper = require("../../src/ServerScriptService/HaxballLab/RatingsKeeper")
local SettingsStore = require("../../src/ServerScriptService/HaxballLab/SettingsStore")
local ProfileData = require("../../src/ServerScriptService/HaxballLab/ProfileData")
local LikeStore = require("../../src/ServerScriptService/HaxballLab/LikeStore")
local ProfileService = require("../../src/ServerScriptService/HaxballLab/ProfileService")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end
local function quiet() end

local bounds = { halfWidth = 420, halfHeight = 200 }
check("top-left of the pitch is the first cell", ProfileData.cellOf(-420, 200, "red", bounds) == 1)
check("bottom-right is the last cell", ProfileData.cellOf(420, -200, "red", bounds) == ProfileData.Cells)
check("blue is mirrored onto the same attacking side", ProfileData.cellOf(300, -50, "blue", bounds) == ProfileData.cellOf(-300, 50, "red", bounds))
check("outside the pitch is clamped", ProfileData.cellOf(9999, 9999, "red", bounds) == ProfileData.Columns)

local users = { [1] = 11, [5] = 55 }
local function userOf(slot) return users[slot] end
local function state(tick)
	return { tick = tick, players = { [1] = { x = 200, y = 0, team = "red" }, [5] = { x = -100, y = 0, team = "blue" }, [6] = { x = 0, y = 0, team = "blue" } } }
end
local function sum(grid)
	local total = 0
	for _, value in pairs(grid) do total += value end
	return total
end

local tracker = ProfileData.tracker(bounds)
for tick = 1, 90 do
	tracker:observe({ phase = "playing" }, state(tick), userOf)
end
tracker:observe({ phase = "goalPause" }, state(91), userOf)
local played = tracker:finish()
check("positions are sampled twice a second while playing", sum(played[11].heat) == 3 and sum(played[55].heat) == 3)
check("empty and bot slots are not tracked", played[nil] == nil and sum(played[11].goals) == 0)
check("finishing starts over", next(tracker:finish()) == nil)

local function goal(team, toucher, toucherTeam, kicks)
	local t = ProfileData.tracker(bounds)
	for _, kick in ipairs(kicks) do
		t:observe({ phase = "playing", physicsEvents = { { kind = "kick", targetId = "ball", playerId = kick } } }, state(10), userOf)
	end
	t:observe({ phase = "goalPause", ruleEvents = { { kind = "goalScored", team = team, lastTouch = { playerId = toucher, team = toucherTeam } } } }, state(40), userOf)
	return t:finish()
end
local scored = goal("red", 1, "red", { 1 })
check("a goal is marked where it was struck", scored[11].goals[ProfileData.cellOf(200, 0, "red", bounds)] == 1)
check("a deflection keeps the goal with the shooter", sum(goal("red", 5, "blue", { 1 })[11].goals) == 1)
check("an own goal leaves no mark", next(goal("red", 5, "blue", {})) == nil)
check("a bot's goal marks nobody", next(goal("blue", 6, "blue", { 6 })) == nil)

local total = ProfileData.add(nil, scored[11])
total = ProfileData.add(total, scored[11])
check("matches add up", sum(total.goals) == 2)
local heavy = ProfileData.add(nil, { heat = { [1] = ProfileData.MaxHeat }, goals = {} })
heavy = ProfileData.add(heavy, { heat = { [1] = 500, [2] = 100 }, goals = {} })
check("the heat map is rescaled instead of growing for ever", heavy.heat[1] == ProfileData.MaxHeat and heavy.heat[2] < 100)
check("junk is not a profile", ProfileData.sanitize("x") == nil)
local clean = ProfileData.sanitize({ heat = { -5, 0 / 0, "a" }, goals = { 2.9 } })
check("stored values are cleaned", clean.heat[1] == 0 and clean.heat[2] == 0 and clean.heat[3] == 0 and clean.goals[1] == 2 and #clean.heat == ProfileData.Cells)

local function fakeDataStore()
	local store = { data = {}, fail = false }
	function store:GetAsync(key)
		if self.fail then error("read failed") end
		return self.data[key]
	end
	function store:UpdateAsync(key, transform)
		if self.fail then error("write failed") end
		local value = transform(self.data[key])
		if value ~= nil then self.data[key] = value end
	end
	return store
end

for label, dataStore in pairs({ memory = false, stored = fakeDataStore() }) do
	local likes = LikeStore.new({ store = dataStore or nil, warn = quiet })
	check(label .. ": first like counts", likes:give(1, 2) == "liked" and likes:total(1) == 1)
	check(label .. ": a second one does not", likes:give(1, 2) == "already" and likes:total(1) == 1)
	check(label .. ": another player adds one", likes:give(1, 3) == "liked" and likes:total(1) == 2)
	check(label .. ": nobody likes themselves", likes:give(1, 1) == "failed" and likes:total(1) == 2)
	check(label .. ": it is remembered", likes:hasLiked(1, 2) == true and likes:hasLiked(2, 1) == false)
	if dataStore then
		local other = LikeStore.new({ store = dataStore, warn = quiet })
		check("another server cannot count the same like twice", other:give(1, 2) == "already" and other:total(1) == 2)
		dataStore.fail = true
		check("a failed write is reported, not counted", other:give(1, 9) == "failed" and other:total(1) == nil)
	end
end

local sent, now = {}, 0
local here = { [1] = { name = "ana", displayName = "Ana" }, [2] = { name = "beto", displayName = "Beto" } }
local service = ProfileService.new({
	ratings = PlayerRatings,
	keeper = RatingsKeeper.new({ ratings = PlayerRatings, store = SettingsStore.new({ sanitize = PlayerRatings.sanitize, schedule = quiet, wait = quiet }) }),
	data = ProfileData,
	activity = SettingsStore.new({ sanitize = ProfileData.sanitize, schedule = quiet, wait = quiet }),
	likes = LikeStore.new({}),
	identityOf = function(id) return here[id] end,
	countryOf = function(id) return id == 1 and "DO" or nil end,
	send = function(to, ...) table.insert(sent, { to, ... }) end,
	clock = function() return now end,
})
local function ask(who, action, target)
	now += 1
	table.clear(sent)
	service:handle(who, action, target)
	return sent[1]
end
local own = ask(1, "get", 1)[3]
check("own profile has identity, country and six stats", own.displayName == "Ana" and own.name == "ana" and own.country == "DO" and #own.stats == 6)
check("profile sends its provisional OVR derived from the ratings", own.ovr == 40)
check("the profile carries the career totals", type(own.totals) == "table" and own.totals.matches == 0 and own.totals.goals == 0 and own.totals.assists == 0)
check("own profile shows the like total and no like button state", own.own == true and own.likes == 0 and own.liked == nil)
local other = ask(1, "get", 2)[3]
check("someone else's profile hides the total", other.own == false and other.likes == nil and other.liked == false and other.country == nil)
check("a like is accepted", ask(1, "like", 2)[4] == "liked")
check("then the profile says so", ask(1, "get", 2)[3].liked == true)
check("and its owner sees the total", ask(2, "get", 2)[3].likes == 1)
check("liking yourself is ignored", ask(1, "like", 1) == nil)
check("an absent player is reported gone", ask(1, "get", 99)[2] == "gone")
check("junk requests are ignored", ask(1, "get", "2") == nil and ask(1, "delete", 2) == nil and ask(1, "get", 0 / 0) == nil)
ask(1, "get", 2)
table.clear(sent)
service:handle(1, "get", 2)
check("requests are throttled", #sent == 0)
service:applyMatch({ [1] = { heat = { [3] = 4 }, goals = { [5] = 1 } }, [-7] = { heat = {}, goals = {} } })
local after = ask(2, "get", 1)[3]
check("a finished match shows on the maps", after.heat[3] == 4 and after.goals[5] == 1)

-- What the last match changed is saved with the ratings and reaches the profile.
local played90 = PlayerRatings.apply(PlayerRatings.new(), { activeSeconds = 600, activityRatio = 1, movingSeconds = 600 }, nil)
check("a counted match keeps what it changed", played90.last.subs.pace > 0 and played90.last.stats.mobility > 0)
local reloaded = PlayerRatings.sanitize(played90)
check("and it survives saving", reloaded.last.subs.pace == played90.last.subs.pace)
local skipped = PlayerRatings.apply(played90, { activeSeconds = 1 }, nil)
check("a match that does not count leaves the last changes", skipped.last.subs.pace == played90.last.subs.pace)
check("old saves have no changes", PlayerRatings.sanitize({ stats = {} }).last == nil)

local Poses = require("../../src/ReplicatedStorage/HaxballLab/AvatarPoses")
check("there are several gestures", #Poses.Gestures >= 4)
for index, gesture in ipairs(Poses.Gestures) do
	local start, finish = Poses.gesture(index, 0), Poses.gesture(index, Poses.duration(index))
	local ordered = true
	for key = 2, #gesture.keys do
		ordered = ordered and gesture.keys[key][1] > gesture.keys[key - 1][1]
	end
	check(gesture.name .. " starts and ends standing with the ball at rest", ordered and start.lift == 0 and finish.lift == 0
		and finish.yaw % 360 == 0 and finish.joints.RightHip[1] == 0 and finish.ball[1] == Poses.BallRest[1]
		and finish.ball[2] == Poses.BallRest[2])
end
local repeats = false
for previous = 1, #Poses.Gestures do
	for step = 0, 99 do
		local picked = Poses.pick(previous, step / 100)
		repeats = repeats or picked == previous or picked < 1 or picked > #Poses.Gestures
	end
end
check("the next gesture is never the same one", not repeats)

local interpolationDoesNotOvershoot = true
local interpolationPassesThroughKeys = true
local interpolationHasContinuousSpeed = true
local epsilon = 0.0001
local function near(a, b, tolerance)
	return math.abs(a - b) <= tolerance
end
local function within(value, a, b)
	return value >= math.min(a, b) - 0.001 and value <= math.max(a, b) + 0.001
end
local function continuous(left, center, right)
	local leftSpeed = (center - left) / epsilon
	local rightSpeed = (right - center) / epsilon
	return math.abs(leftSpeed - rightSpeed) <= 2
end

for index, gesture in ipairs(Poses.Gestures) do
	for keyIndex, key in ipairs(gesture.keys) do
		local sampled = Poses.gesture(index, key[1])
		for _, joint in ipairs(Poses.Joints) do
			local expected = key[2][joint] or { 0, 0, 0 }
			for axis = 1, 3 do
				interpolationPassesThroughKeys = interpolationPassesThroughKeys
					and near(sampled.joints[joint][axis], expected[axis], 0.00001)
			end
		end
		interpolationPassesThroughKeys = interpolationPassesThroughKeys
			and near(sampled.lift, key[2].lift or 0, 0.00001)
			and near(sampled.yaw, key[2].yaw or 0, 0.00001)
		local expectedBall = key[2].ball or Poses.BallRest
		for axis = 1, 3 do
			interpolationPassesThroughKeys = interpolationPassesThroughKeys
				and near(sampled.ball[axis], expectedBall[axis], 0.00001)
		end
		if keyIndex > 1 and keyIndex < #gesture.keys then
			local before = Poses.gesture(index, key[1] - epsilon)
			local after = Poses.gesture(index, key[1] + epsilon)
			interpolationHasContinuousSpeed = interpolationHasContinuousSpeed
				and continuous(before.yaw, sampled.yaw, after.yaw)
				and continuous(before.joints.RightShoulder[3], sampled.joints.RightShoulder[3], after.joints.RightShoulder[3])
				and continuous(before.ball[2], sampled.ball[2], after.ball[2])
		end
	end

	for segment = 2, #gesture.keys do
		local a, b = gesture.keys[segment - 1], gesture.keys[segment]
		for step = 1, 9 do
			local time = a[1] + (b[1] - a[1]) * step / 10
			local sampled = Poses.gesture(index, time)
			for _, joint in ipairs(Poses.Joints) do
				local left = a[2][joint] or { 0, 0, 0 }
				local right = b[2][joint] or { 0, 0, 0 }
				for axis = 1, 3 do
					interpolationDoesNotOvershoot = interpolationDoesNotOvershoot
						and within(sampled.joints[joint][axis], left[axis], right[axis])
				end
			end
			interpolationDoesNotOvershoot = interpolationDoesNotOvershoot
				and within(sampled.lift, a[2].lift or 0, b[2].lift or 0)
				and within(sampled.yaw, a[2].yaw or 0, b[2].yaw or 0)
			local leftBall = a[2].ball or Poses.BallRest
			local rightBall = b[2].ball or Poses.BallRest
			for axis = 1, 3 do
				interpolationDoesNotOvershoot = interpolationDoesNotOvershoot
					and within(sampled.ball[axis], leftBall[axis], rightBall[axis])
			end
		end
	end
end

check("cubic interpolation preserves every authored keyframe exactly", interpolationPassesThroughKeys)
check("cubic interpolation has continuous speed at intermediate keys", interpolationHasContinuousSpeed)
check("cubic interpolation never overshoots authored joint or ball values", interpolationDoesNotOvershoot)

print(string.format("%d profile checks passed", passed))
