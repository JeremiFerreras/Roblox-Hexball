-- Headless tests for goal quality: scripted plays (keyframes for the ball and every player) are fed to the
-- judge tick by tick, then the verdict of the goal is checked.
local GoalQuality = require("../../src/ServerScriptService/HaxballLab/MatchGoalQuality")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")

local passed = 0
local function check(name, condition, detail)
	if not condition then
		error("FAIL " .. name .. (detail and (" -- " .. tostring(detail)) or ""), 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function lerp(a, b, t) return a + (b - a) * t end

-- play.keys: { { t, ball = {x,y}, p = { [slot] = {x,y} } } ... } (linear in between)
-- play.touches: { { t, slot, kick } }   play.goal = { t, team, lastSlot }
-- Players: slots 1-4 red, 5-8 blue.
local function team(slot) return slot <= 4 and "red" or "blue" end

local function run(play)
	local q = GoalQuality.new(Profile)
	local keys = play.keys
	local last = keys[#keys].t
	local evaluations = {}
	for tick = 0, play.goal.t do
		local k = 1
		while keys[k + 1] and keys[k + 1].t <= tick do k += 1 end
		local a, b = keys[k], keys[math.min(k + 1, #keys)]
		local f = a == b and 0 or (tick - a.t) / (b.t - a.t)
		local function at(t)
			local ka = 1
			while keys[ka + 1] and keys[ka + 1].t <= t do ka += 1 end
			local x0, x1 = keys[ka], keys[math.min(ka + 1, #keys)]
			local ff = x0 == x1 and 0 or (t - x0.t) / (x1.t - x0.t)
			return x0, x1, ff
		end
		local state = { tick = tick, players = {} }
		local x0, x1, ff = at(tick)
		local n0, n1, nf = at(tick + 1)
		state.ball = {
			id = "ball",
			x = lerp(x0.ball[1], x1.ball[1], ff), y = lerp(x0.ball[2], x1.ball[2], ff),
		}
		state.ball.vx = lerp(n0.ball[1], n1.ball[1], nf) - state.ball.x
		state.ball.vy = lerp(n0.ball[2], n1.ball[2], nf) - state.ball.y
		for slot, pos in pairs(x0.p) do
			local q1 = x1.p[slot] or pos
			state.players[slot] = {
				x = lerp(pos[1], q1[1], ff), y = lerp(pos[2], q1[2], ff), team = team(slot), isBot = false,
			}
		end
		local events = {}
		for _, touch in ipairs(play.touches or {}) do
			if touch.t == tick then
				table.insert(events, touch.kick and { kind = "kick", targetId = "ball", playerId = touch.slot }
					or { kind = "discContact", discA = "ball", discB = touch.slot })
			end
		end
		local rules = {}
		if tick == play.goal.t then
			table.insert(rules, { kind = "goalScored", team = play.goal.team or "red", tick = tick,
				lastTouch = { playerId = play.goal.lastSlot, team = team(play.goal.lastSlot), tick = tick } })
		end
		local out = q:Observe({ physicsEvents = events, ruleEvents = rules, phase = #rules > 0 and "goalPause" or "playing" }, state)
		for _, e in ipairs(out) do table.insert(evaluations, e) end
	end
	return evaluations[1], q
end
local function hasTag(v, tag) return table.find(v.tags, tag) ~= nil end

-- Plays ---------------------------------------------------------------------------------------------------
-- A team goal: five touches, three players, two defenders beaten, a hard shot into the corner past a defender.
local teamGoal = {
	keys = {
		{ t = 0, ball = { -250, 0 }, p = { [1] = { -255, 0 }, [2] = { -200, -60 }, [3] = { -150, 40 }, [4] = { -300, 80 }, [5] = { -190, -20 }, [6] = { -100, 60 }, [7] = { 200, 10 }, [8] = { 250, -40 } } },
		{ t = 60, ball = { -150, -60 }, p = { [1] = { -230, 0 }, [2] = { -155, -60 }, [3] = { -100, 40 }, [4] = { -250, 80 }, [5] = { -100, -50 }, [6] = { -60, 60 }, [7] = { 200, 10 }, [8] = { 250, -40 } } },
		{ t = 120, ball = { -40, 40 }, p = { [1] = { -150, 0 }, [2] = { -100, -50 }, [3] = { -45, 40 }, [4] = { -200, 80 }, [5] = { -130, 0 }, [6] = { 30, 60 }, [7] = { 200, 10 }, [8] = { 250, -40 } } },
		{ t = 180, ball = { 60, -20 }, p = { [1] = { -50, 0 }, [2] = { 58, -20 }, [3] = { 30, 40 }, [4] = { -100, 80 }, [5] = { -80, 0 }, [6] = { -10, 30 }, [7] = { 200, 10 }, [8] = { 250, -40 } } },
		{ t = 240, ball = { 150, 30 }, p = { [1] = { 60, 0 }, [2] = { 120, -20 }, [3] = { 145, 30 }, [4] = { 0, 80 }, [5] = { 0, 0 }, [6] = { 60, 30 }, [7] = { 200, 10 }, [8] = { 250, -40 } } },
		{ t = 270, ball = { 370, 50 }, p = { [1] = { 80, 0 }, [2] = { 140, -20 }, [3] = { 200, 30 }, [4] = { 20, 80 }, [5] = { 20, 0 }, [6] = { 80, 30 }, [7] = { 210, 20 }, [8] = { 250, -40 } } },
	},
	touches = { { t = 0, slot = 1 }, { t = 60, slot = 2 }, { t = 120, slot = 3 }, { t = 180, slot = 2 }, { t = 240, slot = 3, kick = true } },
	goal = { t = 270, lastSlot = 3 },
}
local good = run(teamGoal)
check("a team goal with beaten defenders and a placed shot is a good goal", good.score >= 60 and good.highlight, good.score)
check("it is marked as a team move that beat defenders", hasTag(good, "jugada_colectiva") and hasTag(good, "regate") and good.details.beaten >= 2)
check("the details name the scorer and the last passer", good.details.scorerSlot == 3 and good.details.assistSlot == 2)
check("the replay window starts before the attack and ends at the goal", good.window.goalTick == 270 and good.window.fromTick <= 0 + 1)

-- A tap-in into an empty goal: one touch, nobody around.
local tapIn = run({
	keys = {
		{ t = 0, ball = { 330, 10 }, p = { [1] = { 322, 10 }, [5] = { -200, 0 }, [6] = { -250, 50 } } },
		{ t = 25, ball = { 370, 10 }, p = { [1] = { 340, 10 }, [5] = { -200, 0 }, [6] = { -250, 50 } } },
	},
	touches = { { t = 0, slot = 1 } },
	goal = { t = 25, lastSlot = 1 },
})
check("a tap-in into an empty goal is a candy", tapIn.grade == "caramelo" and tapIn.score < 30 and not tapIn.highlight, tapIn.score)
check("it is flagged as having no opposition", hasTag(tapIn, "porteria_vacia"))

-- Own goal: the rival's last touch, no shot of ours: worth nothing.
local ownGoal = run({
	keys = {
		{ t = 0, ball = { 250, 0 }, p = { [1] = { 100, 0 }, [5] = { 240, 0 } } },
		{ t = 30, ball = { 370, 0 }, p = { [1] = { 100, 0 }, [5] = { 300, 0 } } },
	},
	touches = { { t = 5, slot = 5 } },
	goal = { t = 30, lastSlot = 5 },
})
check("an own goal is worth nothing", ownGoal.score == 0 and hasTag(ownGoal, "autogol") and not ownGoal.highlight)

-- 1v1: the rival just pushes the ball in front of the attacker, who taps it in: not epic.
local pushed = run({
	keys = {
		{ t = 0, ball = { 200, 0 }, p = { [1] = { 150, 0 }, [5] = { 190, 0 } } },
		{ t = 30, ball = { 320, 10 }, p = { [1] = { 280, 10 }, [5] = { 200, 10 } } },
		{ t = 55, ball = { 370, 10 }, p = { [1] = { 340, 10 }, [5] = { 200, 10 } } },
	},
	touches = { { t = 0, slot = 5 }, { t = 30, slot = 1 } },
	goal = { t = 55, lastSlot = 1 },
})
check("a ball the rival simply pushed to the attacker is a gift, not a highlight", pushed.score < 30 and not pushed.highlight, pushed.score)
check("it is tagged as a gift", hasTag(pushed, "regalo"))

-- 1v1 against one defender: a feint to one side, then the other, the ball played off the wall, shot to the corner.
-- Red 1 runs towards the wall side; the defender follows the fake; a pass off the wall gets past him.
local solo = {
	keys = {
		{ t = 0, ball = { -60, 0 }, p = { [1] = { -66, 0 }, [5] = { 30, 0 } } },
		{ t = 30, ball = { -14, 40 }, p = { [1] = { -20, 40 }, [5] = { 10, 45 } } },     -- fake: the defender closes in and follows it
		{ t = 60, ball = { 36, -40 }, p = { [1] = { 30, -40 }, [5] = { 15, 75 } } },     -- cut back the other way; the defender went on
		{ t = 74, ball = { 80, -168 }, p = { [1] = { 60, -90 }, [5] = { 30, 40 } } },    -- a pass off the wall
		{ t = 90, ball = { 120, -110 }, p = { [1] = { 115, -105 }, [5] = { 60, -30 } } },
		{ t = 110, ball = { 200, -20 }, p = { [1] = { 190, -22 }, [5] = { 90, -20 } } },
		{ t = 135, ball = { 370, 40 }, p = { [1] = { 200, -10 }, [5] = { 130, 0 } } },
	},
	touches = { { t = 0, slot = 1 }, { t = 30, slot = 1 }, { t = 62, slot = 1, kick = true },
		{ t = 90, slot = 1 }, { t = 110, slot = 1, kick = true } },
	goal = { t = 135, lastSlot = 1 },
}
local soloVerdict = run(solo)
check("a solo play with a feint and the wall is recognised as such", hasTag(soloVerdict, "finta") and hasTag(soloVerdict, "pared"),
	table.concat(soloVerdict.tags, ","))
check("and it is a highlight", soloVerdict.highlight and soloVerdict.score >= 45, soloVerdict.score)

-- Same finish without any of that, defender far away: clearly lower.
local plain = run({
	keys = {
		{ t = 0, ball = { 60, 0 }, p = { [1] = { 54, 0 }, [5] = { -150, 0 } } },
		{ t = 100, ball = { 150, 20 }, p = { [1] = { 144, 22 }, [5] = { -100, 0 } } },
		{ t = 125, ball = { 370, 52 }, p = { [1] = { 160, 20 }, [5] = { -60, 5 } } },
	},
	touches = { { t = 0, slot = 1 }, { t = 100, slot = 1, kick = true } },
	goal = { t = 125, lastSlot = 1 },
})
check("the same finish with nobody to beat is worth clearly less", plain.score + 15 <= soloVerdict.score, plain.score .. " vs " .. soloVerdict.score)

-- The rival's effort only counts for what the attackers beat: a crowded defence nobody got past earns nothing extra.
local function longShot(defenders)
	local players = { [1] = { 0, 0 } }
	for slot, pos in pairs(defenders) do players[slot] = pos end
	return run({
		keys = {
			{ t = 0, ball = { 100, 0 }, p = players },
			{ t = 40, ball = { 370, 40 }, p = players },
		},
		touches = { { t = 0, slot = 1, kick = true } },
		goal = { t = 40, lastSlot = 1 },
	})
end
local lonely = longShot({ [5] = { -200, 0 } })
local crowded = longShot({ [5] = { 250, 10 }, [6] = { 300, -30 }, [7] = { 200, 50 } })
check("shooting through a crowded defence is worth more than into open space", crowded.score > lonely.score, crowded.score .. " vs " .. lonely.score)

-- A good finish after a rival error stays a good finish: the gift costs at most GIFT_MAX points.
local function finishAfter(withRivalTouch)
	local touches = { { t = 40, slot = 1, kick = true } }
	if withRivalTouch then table.insert(touches, 1, { t = 30, slot = 5 }) end
	return run({
		keys = {
			{ t = 0, ball = { 120, 0 }, p = { [1] = { 100, 0 }, [5] = { 110, 5 }, [6] = { 230, 30 }, [7] = { 200, -30 } } },
			{ t = 40, ball = { 150, 20 }, p = { [1] = { 144, 22 }, [5] = { 110, 5 }, [6] = { 230, 30 }, [7] = { 200, -30 } } },
			{ t = 70, ball = { 370, 52 }, p = { [1] = { 160, 20 }, [5] = { 110, 5 }, [6] = { 230, 30 }, [7] = { 200, -30 } } },
		},
		touches = touches,
		goal = { t = 70, lastSlot = 1 },
	})
end
local noGift, gifted = finishAfter(false), finishAfter(true)
check("a rival's error never adds points", gifted.score <= noGift.score)
check("a rival's error costs at most the gift limit", noGift.score - gifted.score <= GoalQuality.GIFT_MAX, noGift.score - gifted.score)
check("a good finish after a rival's error is still a normal goal at least", gifted.score >= 30, gifted.score)

-- A rival deflection of a real shot: still the shooter's goal, but never above the cap.
local deflection = run({
	keys = {
		{ t = 0, ball = { 100, 0 }, p = { [1] = { 94, 0 }, [5] = { 330, 20 } } },
		{ t = 30, ball = { 322, 30 }, p = { [1] = { 150, 0 }, [5] = { 322, 20 } } },
		{ t = 40, ball = { 370, 25 }, p = { [1] = { 150, 0 }, [5] = { 322, 20 } } },
	},
	touches = { { t = 0, slot = 1, kick = true }, { t = 30, slot = 5 } },
	goal = { t = 40, lastSlot = 5 },
})
check("a deflected real shot is not an own goal but is capped", hasTag(deflection, "desvio") and not hasTag(deflection, "autogol")
	and deflection.score <= GoalQuality.DEFLECTION_CAP and deflection.details.scorerSlot == 1, deflection.score)

-- Robustness and invariants.
do
	local q = GoalQuality.new(Profile)
	check("garbage input yields nothing", #q:Observe(nil, nil) == 0 and #q:Observe({}, {}) == 0 and #q:Observe({ phase = "playing" }, { tick = 1 }) == 0)
	local lonelyGoal = q:Evaluate({ kind = "goalScored", team = "blue" }, 100)
	check("a goal with no history does not error and is not praised", lonelyGoal.score <= 15 and not lonelyGoal.highlight)
	for name, v in pairs({ team = good, tapIn = tapIn, pushed = pushed, solo = soloVerdict, plain = plain, lonely = lonely, crowded = crowded, noGift = noGift, gifted = gifted, deflection = deflection }) do
		print(string.format("  %-10s %3d %-8s %s", name, v.score, v.grade, table.concat(v.tags, ",")))
	end
	local all = { good, tapIn, ownGoal, pushed, soloVerdict, plain, lonely, crowded, noGift, gifted, deflection }
	local ok = true
	for _, v in ipairs(all) do
		ok = ok and v.score >= 0 and v.score <= 100 and v.score == math.floor(v.score)
			and (v.grade == "epico" or v.grade == "bueno" or v.grade == "normal" or v.grade == "caramelo")
			and v.window.fromTick <= v.window.goalTick
	end
	check("scores are whole numbers from 0 to 100 with a valid grade and window", ok)
	local again = run(teamGoal)
	-- Replays are for any goal with some merit, not only the spectacular ones.
check("an ordinary goal (normal grade) is shown", crowded.grade == "normal" and crowded.highlight, crowded.score)
check("a deflection that went in is shown", deflection.highlight, deflection.score)
check("a decent long shot into open space now qualifies at the lowered threshold", lonely.score >= GoalQuality.HighlightScore and lonely.score < 30 and lonely.grade == "normal" and lonely.highlight, lonely.score)
check("normal grade and replay threshold both start at 20", GoalQuality.HighlightScore == 20 and GoalQuality.HighlightScore == GoalQuality.Grades[3].min)
check("a wall play or feint can qualify from 15 points", GoalQuality.SpecialScore == 15)
check("lowering the score threshold keeps the confidence guard", GoalQuality.MinConfidence == 0.5)
check("the same play always gets the same verdict", again.score == good.score and again.grade == good.grade)
	check("attack merit outweighs the opposition: a flawless team goal scores above any gifted one", good.score > pushed.score + 25)
end

-- False-positive guards ------------------------------------------------------------------------------------
-- A jittery jogger with the ball and rivals standing still: no feint, no wall play, no beaten defenders.
do
	local keys = {}
	for i = 0, 12 do
		local x = -100 + i * 15
		local jitter = (i % 2 == 0) and 14 or -14
		table.insert(keys, { t = i * 10, ball = { x + 6, jitter }, p = { [1] = { x, jitter }, [5] = { 0, 20 }, [6] = { 60, -30 } } })
	end
	table.insert(keys, { t = 160, ball = { 370, 30 }, p = { [1] = { 100, 0 }, [5] = { 0, 20 }, [6] = { 60, -30 } } })
	local jog = run({ keys = keys, touches = { { t = 0, slot = 1 }, { t = 140, slot = 1, kick = true } }, goal = { t = 160, lastSlot = 1 } })
	check("a jittery carrier against idle rivals gets no feint or wall tag", not hasTag(jog, "finta") and not hasTag(jog, "pared"), table.concat(jog.tags, ","))
	check("idle rivals count as no one beaten", jog.details.beaten == 0, jog.details.beaten)
	check("the verdict carries a confidence between 0 and 1", jog.confidence >= 0 and jog.confidence <= 1)
end

-- Two players shoving the ball back and forth on the spot do not make a team move.
do
	local keys, touches = {}, {}
	for i = 0, 8 do
		local who = (i % 2 == 0) and 1 or 2
		table.insert(keys, { t = i * 12, ball = { 100 + (i % 2) * 6, 0 }, p = { [1] = { 96, 0 }, [2] = { 108, 0 }, [5] = { -100, 0 } } })
		table.insert(touches, { t = i * 12, slot = who })
	end
	table.insert(keys, { t = 130, ball = { 370, 20 }, p = { [1] = { 100, 0 }, [2] = { 108, 0 }, [5] = { -100, 0 } } })
	local pingPong = run({ keys = keys, touches = touches, goal = { t = 130, lastSlot = 2 } })
	check("ping-pong between two players is not counted as passes", pingPong.details.passes == 0, pingPong.details.passes)
end

-- The rules' last touch wins over our own log.
do
	local verdict = run({
		keys = {
			{ t = 0, ball = { 250, 0 }, p = { [1] = { 100, 0 }, [5] = { 240, 0 } } },
			{ t = 12, ball = { 226, 0 }, p = { [1] = { 100, 0 }, [5] = { 240, 0 } } },
			{ t = 30, ball = { 370, 0 }, p = { [1] = { 100, 0 }, [5] = { 300, 0 } } },
		},
		touches = { { t = 5, slot = 1 } },
		goal = { t = 30, lastSlot = 5 }, -- the rules say the rival touched last
	})
	check("when the rules say the rival touched last it is an own goal", verdict.score == 0 and hasTag(verdict, "autogol"), verdict.score)
end

-- A shaky reading (no touches known at all) never becomes a highlight.
do
	local verdict = run({
		keys = {
			{ t = 0, ball = { 100, 0 }, p = { [1] = { 90, 0 }, [5] = { -50, 0 } } },
			{ t = 40, ball = { 370, 30 }, p = { [1] = { 200, 0 }, [5] = { -50, 0 } } },
		},
		touches = {},
		goal = { t = 40, lastSlot = 1 },
	})
	check("a goal we could not read well is not a highlight", not verdict.highlight and verdict.confidence < 1, verdict.confidence)
end

-- Blue attacks the other way.
do
	local mirrored = { keys = {}, touches = teamGoal.touches, goal = { t = 270, team = "blue", lastSlot = 7 } }
	local map = { [1] = 5, [2] = 6, [3] = 7, [4] = 8, [5] = 1, [6] = 2, [7] = 3, [8] = 4 }
	for _, key in ipairs(teamGoal.keys) do
		local copy = { t = key.t, ball = { -key.ball[1], -key.ball[2] }, p = {} }
		for slot, pos in pairs(key.p) do copy.p[map[slot]] = { -pos[1], -pos[2] } end
		table.insert(mirrored.keys, copy)
	end
	mirrored.touches = {}
	for _, touch in ipairs(teamGoal.touches) do table.insert(mirrored.touches, { t = touch.t, slot = map[touch.slot], kick = touch.kick }) end
	local verdict = run(mirrored)
	check("the same play mirrored for blue gets the same score", verdict.score == good.score and verdict.team == "blue", verdict.score)
end

print(string.format("%d goal quality checks passed", passed))
