-- Temperaments: who each bot is. The shared plan, roles and physics must stay identical; only the
-- way each bot plays its role may differ. Without the flag (every existing suite) everything is
-- bit-for-bit neutral.
local BotAI = require("../../src/ServerScriptService/HaxballLab/MatchBotAI")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")

local passed = 0
local function check(name, condition, detail)
	assert(condition, "FAIL " .. name .. (detail and (": " .. detail) or ""))
	passed += 1
	print("PASS " .. name)
end

local function newAI(temperaments)
	return BotAI.new(Profile, { analyticTrajectory = true, useKeeper = false, temperaments = temperaments == true })
end

local function frame(players, ball, tick)
	return {
		tick = tick or 30,
		phase = "playing",
		kickoffTeam = nil,
		score = { red = 0, blue = 0 },
		ball = { x = ball.x, y = ball.y, vx = ball.vx or 0, vy = ball.vy or 0, radius = 10, enabled = true },
		players = players,
	}
end

local function disc(slot, team, x, y, isBot)
	return {
		slot = slot, team = team, x = x, y = y,
		vx = 0, vy = 0, radius = 15, isBot = isBot == true,
		ownerUserId = isBot and -slot or (100 + slot),
	}
end

-- Assignment and neutrality ------------------------------------------------------------------------------------------
do
	local plain = newAI(false)
	plain:AddBot(1, "red", -11)
	check("without the flag every bot is neutral", plain.bots[1].temperament == nil)
	check("neutral describe has no temperament", plain:describe(1).temperament == nil)

	local ai = newAI(true)
	ai:AddBot(1, "red", -11)
	ai:AddBot(2, "red", -12)
	ai:AddBot(5, "blue", -13)
	check("with the flag every bot has a temperament",
		ai.bots[1].temperament ~= nil and ai.bots[2].temperament ~= nil and ai.bots[5].temperament ~= nil)
	local again = newAI(true)
	again:AddBot(1, "red", -11)
	check("the temperament is stable for the same identity",
		again.bots[1].temperament.name == ai.bots[1].temperament.name)
	check("describe exposes the temperament", ai:describe(1).temperament ~= nil)
	check("three bots in a room do not collapse into one temperament",
		ai.bots[1].temperament.name ~= ai.bots[2].temperament.name
			or ai.bots[2].temperament.name ~= ai.bots[5].temperament.name)
	for _, bot in pairs(ai.bots) do
		local t = bot.temperament
		check("temperament " .. t.name .. " defines every knob",
			t.patience ~= nil and t.composure ~= nil and t.passEagerness ~= nil
				and t.shotPatience ~= nil and t.creativity ~= nil and t.expressiveness ~= nil
				and t.react ~= nil and t.humanHelp ~= nil)
	end
end

-- The team plan is blind to temperament --------------------------------------------------------------------------------
do
	local function room(ai)
		ai:AddBot(1, "red", -1)
		ai:AddBot(2, "red", -2)
		ai:AddBot(3, "red", -3)
		ai:AddBot(5, "blue", -5)
		ai:AddBot(6, "blue", -6)
		ai:AddBot(7, "blue", -7)
		local f = frame({
			[4] = disc(4, "red", 0, 0, false),
			[1] = disc(1, "red", -250, 0, true),
			[2] = disc(2, "red", -180, 20, true),
			[3] = disc(3, "red", -330, 0, true),
			[5] = disc(5, "blue", 150, 0, true),
			[6] = disc(6, "blue", 100, 60, true),
			[7] = disc(7, "blue", 300, 0, true),
		}, { x = -96, y = 0 })
		ai:prepareFrame(f)
		-- Roles are assigned by decide(), not just by constructing the shared team plan.
		for slot = 1, 8 do
			local bot = ai.bots[slot]
			if bot then
				ai:decide(f, bot)
			end
		end
		return f
	end
	local neutral, flavored = newAI(false), newAI(true)
	local fn, ff = room(neutral), room(flavored)
	local planA, planB = fn.plans.red, ff.plans.red
	check("the presser does not change with temperaments",
		planA.pressSlot == planB.pressSlot, tostring(planA.pressSlot) .. " vs " .. tostring(planB.pressSlot))
	check("blocker and keeper slots do not change either",
		planA.blockerSlot == planB.blockerSlot and planA.keeperSlot == planB.keeperSlot)
	local sameRoles = true
	for slot = 1, 8 do
		if (neutral.bots[slot] and neutral.bots[slot].role) ~= (flavored.bots[slot] and flavored.bots[slot].role) then
			sameRoles = false
		end
	end
	check("decided roles are identical with and without temperaments", sameRoles)
end

-- Aim composure: same seed, exactly scaled envelope. Identity 4 + slot 1 selects Frio. -------------------------------
do
	local function envelope(temperaments)
		local ai = newAI(temperaments)
		ai:AddBot(1, "red", 4)
		local bot = ai.bots[1]
		bot.rivalGap = 10 -- maximum pressure heat
		local worst = 0
		for _ = 1, 400 do
			worst = math.max(worst, math.abs(ai:aimError(bot, 1)))
		end
		return worst, bot.temperament and bot.temperament.name or nil
	end
	local cold, temperament = envelope(true)
	local neutral = envelope(false)
	check("the aim test selected Frio", temperament == "frio")
	check("a steadier temperament tightens the aim envelope", cold < neutral * 0.95,
		string.format("cold %.2f vs neutral %.2f", cold, neutral))
end

-- Mark patience: the colder bot waits longer before the lunge. Identity 3 + slot 2 selects Frio. ----------------------
do
	local function patience(temperaments)
		local ai = newAI(temperaments)
		ai:AddBot(2, "red", 3)
		ai:AddBot(1, "red", -1)
		local f = frame({
			[5] = disc(5, "blue", -100, 0, false),
			[1] = disc(1, "red", -250, 0, true),
			[2] = disc(2, "red", -120, 0, true),
		}, { x = -104, y = 0 })
		ai:prepareFrame(f)
		ai:decide(f, ai.bots[2])
		return ai.bots[2].markPatience, ai.bots[2].temperament and ai.bots[2].temperament.name or nil
	end
	local cold, temperament = patience(true)
	local neutral = patience(false)
	check("the patience test selected Frio", temperament == "frio")
	check("a colder bot marks patiently before committing", cold ~= nil and neutral ~= nil and cold >= neutral,
		string.format("cold %s vs neutral %s", tostring(cold), tostring(neutral)))
end

-- Expressiveness is a frequency control: low values must produce longer gaps between flicks. -------------------------
do
	local function firstFlickDelay(expressiveness)
		local ai = newAI(true)
		ai:AddBot(1, "red", 1000)
		local bot = ai.bots[1]
		bot.temperament = table.clone(bot.temperament)
		bot.temperament.expressiveness = expressiveness
		bot.command.flick = "idle"
		ai:applyMicroFlick(bot, 0, { x = 0, y = 0, kick = false })
		return bot.nextFlick
	end
	local metronomeDelay = firstFlickDelay(0.25)
	local impulsiveDelay = firstFlickDelay(1.45)
	check("low expressiveness means rarer micro-flicks", metronomeDelay > impulsiveDelay,
		string.format("low=%d high=%d", metronomeDelay, impulsiveDelay))
end

print(string.format("PASS %d temperament checks", passed))
