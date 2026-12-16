local Performance = require("../../src/ServerScriptService/HaxballLab/MatchPerformance")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")

local function roster()
    return {
        { userId = 101, name = "Red One", displayName = "Red One", slot = 1, team = "red" },
        { userId = 102, name = "Red Two", displayName = "Red Two", slot = 2, team = "red" },
        { userId = 103, name = "Red Three", displayName = "Red Three", slot = 3, team = "red" },
        { userId = 105, name = "Blue One", displayName = "Blue One", slot = 5, team = "blue" },
    }
end

local function newPerformance()
    local p = Performance.new(Profile)
    p:Reset(roster())
    return p
end

local function state(tick, ballX, ballY, ballVx, ballVy, positions)
    local players = {}
    for slot, position in pairs(positions) do
        players[slot] = {
            id = slot,
            team = slot <= 4 and "red" or "blue",
            x = position[1],
            y = position[2],
        }
    end
    return {
        tick = tick,
        ball = { id = "ball", x = ballX, y = ballY, vx = ballVx, vy = ballVy },
        players = players,
    }
end

local function observe(performance, tick, physicsEvents, ruleEvents, current)
    return performance:Observe({
        physicsEvents = physicsEvents or {},
        ruleEvents = ruleEvents or {},
        phase = ruleEvents and #ruleEvents > 0 and "goalPause" or "playing",
    }, current or state(tick, 0, 0, 0, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 180, 0 }, [5] = { 340, 0 },
    }))
end

local function awardHas(awards, eventName, userId, points)
    for _, award in ipairs(awards) do
        if award.eventName == eventName and award.userId == userId and award.points == points then
            return true
        end
    end
    return false
end

local passed = 0
local function check(name, condition)
    assert(condition, "FAIL " .. name)
    passed += 1
    print("PASS " .. name)
end

-- A two-pass move: the last passer gets the assist and the previous passer gets the pre-assist.
do
    local p = newPerformance()
    observe(p, 100, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(100, -90, 0, 3.5, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    local firstPass = observe(p, 101, {
        { kind = "discContact", discA = "ball", discB = 2, normalSpeedBefore = -1, impulse = 0.4 },
    }, nil, state(101, 0, 0, 3, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    check("progressive pass awards the passer", awardHas(firstPass, "Pase progresivo", 101, 9))

    observe(p, 110, {
        { kind = "kick", targetId = "ball", playerId = 2 },
    }, nil, state(110, 10, 0, 4, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    local secondPass = observe(p, 111, {
        { kind = "discContact", discA = "ball", discB = 3, normalSpeedBefore = -1, impulse = 0.5 },
    }, nil, state(111, 140, 0, 4, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    check("penetrating pass receives key-pass value", awardHas(secondPass, "Pase clave", 102, 15))

    observe(p, 120, {
        { kind = "kick", targetId = "ball", playerId = 3 },
    }, nil, state(120, 220, 0, 4, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    local goal = observe(p, 121, {}, {
        { kind = "goalScored", team = "red", tick = 121, lastTouch = { playerId = 3, team = "red" } },
    }, state(121, 370, 0, 4, 0, {
        [1] = { -100, 0 }, [2] = { 0, 0 }, [3] = { 140, 0 }, [5] = { 340, 0 },
    }))
    check("goal gives 125 to scorer", awardHas(goal, "Gol", 103, 125))
    check("direct assist goes to last passer", awardHas(goal, "Asistencia directa", 102, 65))
    check("pre-assist goes to previous passer", awardHas(goal, "Preasistencia", 101, 25))
end

-- An opponent's deflection followed by a teammate reception becomes an indirect assist.
do
    local p = newPerformance()
    observe(p, 200, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(200, -30, 0, 3, 0, {
        [1] = { -40, 0 }, [2] = { 90, 0 }, [3] = { 180, 0 }, [5] = { 120, 8 },
    }))
    observe(p, 201, {
        { kind = "discContact", discA = "ball", discB = 5, normalSpeedBefore = -1.1, impulse = 0.5 },
    }, nil, state(201, 80, 8, 2.5, 0.4, {
        [1] = { -40, 0 }, [2] = { 90, 0 }, [3] = { 180, 0 }, [5] = { 120, 8 },
    }))
    observe(p, 202, {
        { kind = "discContact", discA = "ball", discB = 2, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(202, 90, 8, 2, 0.2, {
        [1] = { -40, 0 }, [2] = { 90, 0 }, [3] = { 180, 0 }, [5] = { 120, 8 },
    }))
    observe(p, 210, {
        { kind = "kick", targetId = "ball", playerId = 2 },
    }, nil, state(210, 210, 0, 4, 0, {
        [1] = { -40, 0 }, [2] = { 180, 0 }, [3] = { 240, 0 }, [5] = { 120, 8 },
    }))
    local goal = observe(p, 211, {}, {
        { kind = "goalScored", team = "red", tick = 211, lastTouch = { playerId = 2, team = "red" } },
    }, state(211, 370, 0, 4, 0, {
        [1] = { -40, 0 }, [2] = { 180, 0 }, [3] = { 240, 0 }, [5] = { 120, 8 },
    }))
    check("deflected pass still completes as indirect assist", awardHas(goal, "Asistencia indirecta", 101, 45))
end

-- An opponent touch followed by a controlled kick is an interception, not an assist.
do
    local p = newPerformance()
    observe(p, 300, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(300, -30, 0, 3, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { 140, 0 },
    }))
    observe(p, 301, {
        { kind = "discContact", discA = "ball", discB = 5, normalSpeedBefore = -1, impulse = 0.4 },
    }, nil, state(301, 80, 0, 2, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { 140, 0 },
    }))
    local interception = observe(p, 310, {
        { kind = "kick", targetId = "ball", playerId = 5 },
    }, nil, state(310, 130, 0, -3, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { 140, 0 },
    }))
    check("confirmed opposition control awards key interception", awardHas(interception, "Intercepción clave", 105, 22))
end

-- A defender blocking a projected on-target shot earns a defensive award.
do
    local p = newPerformance()
    observe(p, 400, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(400, 210, 0, 4, 0, {
        [1] = { 200, 0 }, [2] = { 100, 0 }, [3] = { 150, 0 }, [5] = { 340, 0 },
    }))
    local block = observe(p, 401, {
        { kind = "discContact", discA = "ball", discB = 5, normalSpeedBefore = -1.2, impulse = 0.6 },
    }, nil, state(401, 340, 0, 2, 0, {
        [1] = { 200, 0 }, [2] = { 100, 0 }, [3] = { 150, 0 }, [5] = { 340, 0 },
    }))
    check("last-defender block awards decisive save", awardHas(block, "Parada decisiva", 105, 40))
end

-- A body challenge only counts when the challenger actually wins the ball.
do
    local p = newPerformance()
    observe(p, 500, {
        { kind = "discContact", discA = "ball", discB = 1, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(500, -35, 0, 1, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { -25, 0 },
    }))
    local tackle = observe(p, 501, {
        { kind = "discContact", discA = 1, discB = 5, normalSpeedBefore = -0.7, impulse = 0.2 },
        { kind = "discContact", discA = "ball", discB = 5, normalSpeedBefore = -0.7, impulse = 0.3 },
    }, nil, state(501, -28, 0, 0.5, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { -25, 0 },
    }))
    check("successful near-ball challenge awards won tackle", awardHas(tackle, "Entrada ganada", 105, 12))
end

-- A safe pass is still a useful football action, but it earns no standalone points.
do
    local p = newPerformance()
    observe(p, 600, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(600, -95, 0, 1.5, 0, {
        [1] = { -100, 0 }, [2] = { -90, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    local safe = observe(p, 601, {
        { kind = "discContact", discA = "ball", discB = 2, normalSpeedBefore = -0.5, impulse = 0.1 },
    }, nil, state(601, -90, 0, 1.1, 0, {
        [1] = { -100, 0 }, [2] = { -90, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    check("short horizontal pass earns no points", #safe == 0 and p:Snapshot().players[1].points == 0)
end

-- A -> B -> A -> B cannot score repeatedly for reaching the same forward point.
do
    local p = newPerformance()
    observe(p, 650, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(650, -95, 0, 2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    local first = observe(p, 651, {
        { kind = "discContact", discA = "ball", discB = 2, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(651, -40, 0, 2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    check("first real forward pass earns points", awardHas(first, "Pase progresivo", 101, 9))
    observe(p, 660, {
        { kind = "kick", targetId = "ball", playerId = 2 },
    }, nil, state(660, -40, 0, -2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    local returnPass = observe(p, 661, {
        { kind = "discContact", discA = "ball", discB = 1, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(661, -100, 0, -2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    check("backward return pass earns no points", #returnPass == 0)
    observe(p, 670, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(670, -100, 0, 2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    local repeated = observe(p, 671, {
        { kind = "discContact", discA = "ball", discB = 2, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(671, -40, 0, 2, 0, {
        [1] = { -100, 0 }, [2] = { -40, 0 }, [3] = { 100, 0 }, [5] = { 340, 0 },
    }))
    check("repeating the same forward lane earns no extra points", #repeated == 0)
end

-- An intercepted pass in the defensive third is penalized, while a midfield loss is not.
do
    local p = newPerformance()
    observe(p, 680, {
        { kind = "kick", targetId = "ball", playerId = 1 },
    }, nil, state(680, -170, 0, 3, 0, {
        [1] = { -180, 0 }, [2] = { -60, 0 }, [3] = { 80, 0 }, [5] = { -70, 0 },
    }))
    observe(p, 681, {
        { kind = "discContact", discA = "ball", discB = 5, normalSpeedBefore = -1, impulse = 0.4 },
    }, nil, state(681, -70, 0, 2, 0, {
        [1] = { -180, 0 }, [2] = { -60, 0 }, [3] = { 80, 0 }, [5] = { -70, 0 },
    }))
    local interception = observe(p, 690, {
        { kind = "kick", targetId = "ball", playerId = 5 },
    }, nil, state(690, -60, 0, 2, 0, {
        [1] = { -180, 0 }, [2] = { -60, 0 }, [3] = { 80, 0 }, [5] = { -70, 0 },
    }))
    check("own-third loss gets a moderate deduction", awardHas(interception, "Pérdida crítica", 101, -18))
    check("intercepting the advanced pass is rewarded", awardHas(interception, "Intercepción clave", 105, 22))
end

-- An opponent who immediately kicks after taking the ball still causes a recorded turnover.
do
    local p = newPerformance()
    observe(p, 700, {
        { kind = "discContact", discA = "ball", discB = 1, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(700, -170, 0, 0.8, 0, {
        [1] = { -180, 0 }, [2] = { -60, 0 }, [3] = { 80, 0 }, [5] = { -70, 0 },
    }))
    local turnover = observe(p, 701, {
        { kind = "kick", targetId = "ball", playerId = 5 },
    }, nil, state(701, -70, 0, 2, 0, {
        [1] = { -180, 0 }, [2] = { -60, 0 }, [3] = { 80, 0 }, [5] = { -70, 0 },
    }))
    check("immediate kick confirms the recovery", awardHas(turnover, "Recuperación", 105, 8))
    check("immediate kick in own third penalizes the previous carrier", awardHas(turnover, "Pérdida crítica", 101, -18))
end

-- Ordinary midfield loss is not punished.
do
    local p = newPerformance()
    observe(p, 710, {
        { kind = "discContact", discA = "ball", discB = 1, normalSpeedBefore = -0.8, impulse = 0.3 },
    }, nil, state(710, 5, 0, 0.8, 0, {
        [1] = { 0, 0 }, [2] = { 80, 0 }, [3] = { 180, 0 }, [5] = { 20, 0 },
    }))
    local turnover = observe(p, 711, {
        { kind = "kick", targetId = "ball", playerId = 5 },
    }, nil, state(711, 20, 0, 2, 0, {
        [1] = { 0, 0 }, [2] = { 80, 0 }, [3] = { 180, 0 }, [5] = { 20, 0 },
    }))
    check("midfield loss does not deduct points", not awardHas(turnover, "Pérdida peligrosa", 101, -12)
        and not awardHas(turnover, "Pérdida crítica", 101, -18))
end

-- An own goal is a fixed -50 deduction, not a goal award.
do
    local p = newPerformance()
    local ownGoal = observe(p, 695, {}, {
        { kind = "goalScored", team = "red", tick = 695, lastTouch = { playerId = 5, team = "blue" } },
    }, state(695, -370, 0, -4, 0, {
        [1] = { -200, 0 }, [2] = { -100, 0 }, [3] = { 150, 0 }, [5] = { -340, 0 },
    }))
    check("own goal subtracts 50 points", awardHas(ownGoal, "Autogol", 105, -50))
    check("own goal is not counted as a scored goal", p:Snapshot().players[4].goals == 0)
end

-- Match reset clears the scoreboard and the ranking remains points-first.
do
    local p = newPerformance()
    observe(p, 700, {}, {
        { kind = "goalScored", team = "red", tick = 700, lastTouch = { playerId = 1, team = "red" } },
    }, state(700, 370, 0, 4, 0, {
        [1] = { 200, 0 }, [2] = { 100, 0 }, [3] = { 150, 0 }, [5] = { 340, 0 },
    }))
    local before = p:Snapshot()
    check("MVP snapshot sorts the highest point total first", before.players[1].userId == 101 and before.players[1].points == 125)
    local after = p:Reset(roster())
    check("new match resets every player to zero", #after.players == 4 and after.players[1].points == 0)
end

-- Intermission is scoreless even if the lobby produces player collisions.
do
    local p = newPerformance()
    local awards = p:Observe({
        phase = "finished",
        physicsEvents = {
            { kind = "discContact", discA = 1, discB = 5, normalSpeedBefore = -1, impulse = 1 },
        },
        ruleEvents = {},
    }, state(800, -30, 0, 1, 0, {
        [1] = { -40, 0 }, [2] = { 80, 0 }, [3] = { 160, 0 }, [5] = { -25, 0 },
    }))
    check("intermission collisions cannot award points", #awards == 0 and p:Snapshot().players[1].points == 0)
end

-- Money rewards use the final score and achievements, with a one-time own-goal penalty.
do
    local earned, details = Performance.CalculateMoney({
        points = 400,
        playedFullMatch = true,
        goals = 1,
        assists = 2,
        preAssists = 1,
        passes = 5,
        interceptions = 2,
        defensiveActions = 2,
        keyPasses = 1,
        recoveries = 2,
        progressiveCarries = 2,
        ownGoals = 1,
    }, { won = true, isMvp = true })
    check("money formula stacks positive match bonuses and the own-goal penalty", earned == 241
        and details.base == 180 and math.abs(details.bonusPercent - 0.46) < 1e-9
        and math.abs(details.penaltyPercent - 0.12) < 1e-9)
end

do
    local earned = Performance.CalculateMoney({
        points = 80,
        playedFullMatch = false,
        ownGoals = 1,
    }, {})
    check("mid-match joiners do not receive the full-match base", earned == 18)
    local zero = Performance.CalculateMoney({ points = -35, playedFullMatch = false, ownGoals = 1 }, {})
    check("negative match points never create a negative wallet balance", zero == 0)
end

-- The $80 full-match reward requires staying from match start until the final whistle.
do
    local p = newPerformance()
    local before = p:Snapshot()
    check("players present at match reset qualify for the full-match base",
        before.players[1].playedFullMatch == true)
    p:UnregisterSlot(1, 101)
    local afterLeave = p:Snapshot()
    local leftRecord
    for _, record in ipairs(afterLeave.players) do
        if record.userId == 101 then leftRecord = record end
    end
    check("leaving before the final whistle removes full-match eligibility",
        leftRecord ~= nil and leftRecord.playedFullMatch == false)
    p:RegisterPlayer(106, "Late Joiner", "Late Joiner", 4, "red", false)
    local afterJoin = p:Snapshot()
    local lateRecord
    for _, record in ipairs(afterJoin.players) do
        if record.userId == 106 then lateRecord = record end
    end
    check("players joining after match start do not qualify for the full-match base",
        lateRecord ~= nil and lateRecord.playedFullMatch == false)
end

-- Fair negatives: a negative must describe something that really happened, where it happened.
local function kick(slot) return { kind = "kick", targetId = "ball", playerId = slot } end
local function touch(slot, approach, impulse)
    return { kind = "discContact", discA = "ball", discB = slot, normalSpeedBefore = -approach, impulse = impulse }
end
local function total(awards, userId)
    local sum = 0
    for _, a in ipairs(awards) do if a.userId == userId then sum += a.points end end
    return sum
end
do
    -- A clearance is never a loss, even when a rival ends up with the ball.
    local p = newPerformance()
    local pos = { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { -120, 10 } }
    local clear = observe(p, 100, { kick(1) }, nil, state(100, -240, 0, 5, 0, pos))
    observe(p, 110, { touch(5, 1, 0.4) }, nil, state(110, -120, 10, 2, 0, pos))
    local after = observe(p, 130, { kick(5) }, nil, state(130, -110, 10, 3, 0, pos))
    check("a clearance is rewarded", awardHas(clear, "Despeje", 101, 5))
    check("a rival winning a cleared ball does not punish the clearer", total(after, 101) == 0)
end
do
    -- The loss is judged where the player touched the ball, not where they stand later.
    local p = newPerformance()
    observe(p, 100, { touch(1, 1, 0.3) }, nil, state(100, -250, 0, 0, 0, { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { 100, 0 } }))
    local later = observe(p, 150, { touch(5, 1, 0.3) }, nil, state(150, -240, 0, 0, 0,
        { [1] = { 150, 0 }, [2] = { 0, 0 }, [5] = { -240, 0 } }))
    check("a quick turnover in our own box is still a critical loss", awardHas(later, "Pérdida crítica", 101, -18))
    local q = newPerformance()
    observe(q, 100, { touch(1, 1, 0.3) }, nil, state(100, 200, 0, 0, 0, { [1] = { 200, 0 }, [2] = { 0, 0 }, [5] = { 340, 0 } }))
    local upfield = observe(q, 150, { touch(5, 1, 0.3) }, nil, state(150, 210, 0, 0, 0,
        { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { 210, 0 } }))
    check("a player who lost it upfield is not punished for standing in their own box now", total(upfield, 101) == 0)
end
do
    -- A ball that rolled free for seconds is nobody's loss and nobody's recovery.
    local p = newPerformance()
    observe(p, 100, { touch(1, 1, 0.3) }, nil, state(100, -250, 0, 0, 0, { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { 100, 0 } }))
    local late = observe(p, 580, { touch(5, 1, 0.3) }, nil, state(580, -250, 0, 0, 0,
        { [1] = { -200, 0 }, [2] = { 0, 0 }, [5] = { -245, 0 } }))
    check("a rival touching a ball that was free for 8 s costs nobody points", total(late, 101) == 0 and total(late, 105) == 0)
end
do
    -- A feather-light brush neither wins the ball nor loses it.
    local p = newPerformance()
    observe(p, 100, { touch(1, 1, 0.3) }, nil, state(100, -250, 0, 0, 0, { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { 100, 0 } }))
    local brush = observe(p, 105, { touch(5, 0.1, 0.02) }, nil, state(105, -245, 0, 0.5, 0, { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { -240, 0 } }))
    check("a light brush from a rival gives and takes nothing", total(brush, 101) == 0 and total(brush, 105) == 0)
end
do
    -- A defender deflecting a shot that was already going in did not score an own goal.
    local p = newPerformance()
    local pos = { [1] = { -300, 10 }, [2] = { 100, 0 }, [5] = { -190, 0 } }
    observe(p, 100, { kick(5) }, nil, state(100, -200, 0, -6, 0, pos))
    local deflect = observe(p, 112, { touch(1, 3, 0.3) }, nil, state(112, -300, 8, -4, 0, pos))
    local goal = observe(p, 120, {}, { { kind = "goalScored", team = "blue", tick = 120, lastTouch = { playerId = 1, team = "red" } } },
        state(120, -400, 8, -4, 0, pos))
    check("a deflection that keeps the shot on target is not a save", total(deflect, 1 + 100) == 0)
    check("the shooter gets the goal, the defender no own goal", awardHas(goal, "Gol", 105, 125) and total(goal, 101) == 0)
end
do
    -- A real own goal (no rival shot involved) still costs 35.
    local p = newPerformance()
    local goal = observe(p, 200, {}, { { kind = "goalScored", team = "blue", tick = 200, lastTouch = { playerId = 1, team = "red" } } },
        state(200, -400, 0, -2, 0, { [1] = { -380, 0 }, [2] = { 0, 0 }, [5] = { 100, 0 } }))
    check("a genuine own goal is still -50", awardHas(goal, "Autogol", 101, -50))
end
do
    -- A shot that is stopped (the ball no longer heads into the goal) is still a save.
    local p = newPerformance()
    local pos = { [1] = { -300, 10 }, [2] = { 100, 0 }, [5] = { -190, 0 } }
    observe(p, 100, { kick(5) }, nil, state(100, -200, 0, -6, 0, pos))
    local stop = observe(p, 112, { touch(1, 3, 0.3) }, nil, state(112, -290, 8, 1.5, 0, pos))
    check("a stopped shot is still rewarded", awardHas(stop, "Corte clave", 101, 28) or awardHas(stop, "Parada decisiva", 101, 40))
end

-- Balance: on-target shots, clearances and carries.
do
    local p = newPerformance()
    local pos = { [1] = { 200, 0 }, [2] = { 0, 0 }, [5] = { -300, 0 } }
    local shot = observe(p, 100, { kick(1) }, nil, state(100, 210, 0, 6, 0, pos))
    check("an on-target shot that is not a goal earns +8", awardHas(shot, "Tiro a puerta", 101, 8))
    local again = observe(p, 130, { kick(1) }, nil, state(130, 210, 0, 6, 0, pos))
    check("on-target shots cannot be farmed inside 3 s", total(again, 101) == 0)
    local later = observe(p, 300, { kick(1) }, nil, state(300, 210, 0, 6, 0, pos))
    check("a later on-target shot counts again", awardHas(later, "Tiro a puerta", 101, 8))
    local wide = observe(newPerformance(), 100, { kick(1) }, nil, state(100, 210, 0, 6, 4, pos))
    check("a shot that misses the goal earns nothing", total(wide, 101) == 0)
    -- The stats count every on-target shot, also the one inside the 3 s window that earns no points.
    local function shotsOf(performance, userId)
        for _, record in ipairs(performance:Snapshot().players) do
            if record.userId == userId then return record.shotsOnTarget end
        end
    end
    check("shots on target are counted in the snapshot, farmed ones included", shotsOf(p, 101) == 3)
    check("a shot that misses is not counted", shotsOf(newPerformance(), 101) == 0)
    check("the award payload carries the running count", (function()
        local fresh = newPerformance()
        local first = observe(fresh, 100, { kick(1) }, nil, state(100, 210, 0, 6, 0, pos))
        for _, award in ipairs(first) do
            if award.eventName == "Tiro a puerta" then return award.shotsOnTarget == 1 end
        end
        return false
    end)())
end
do
    local p = newPerformance()
    local pos = { [1] = { -250, 0 }, [2] = { 0, 0 }, [5] = { 300, 0 } }
    local first = observe(p, 100, { kick(1) }, nil, state(100, -240, 0, 5, 0, pos))
    local quick = observe(p, 160, { kick(1) }, nil, state(160, -240, 0, 5, 0, pos))
    local slow = observe(p, 400, { kick(1) }, nil, state(400, -240, 0, 5, 0, pos))
    check("clearances are +5 with a 4 s pause", awardHas(first, "Despeje", 101, 5) and total(quick, 101) == 0
        and awardHas(slow, "Despeje", 101, 5))
end

-- Rating inputs: movement, beaten rivals and body duels.
do
    local function inputsOf(performance, userId)
        for _, entry in ipairs(performance:RatingInputs()) do
            if entry.userId == userId then return entry.inputs end
        end
    end
    local function stateAt(tick, ball, positions)
        return state(tick, ball[1], ball[2], 0, 0, positions)
    end

    -- Movement: running at full speed vs standing still, measured over consecutive ticks.
    local runner = newPerformance()
    for tick = 1, 120 do
        observe(runner, tick, {}, nil, stateAt(tick, { 0, 0 }, { [1] = { tick * 2.4 - 400, 0 }, [2] = { 0, 200 }, [5] = { 340, 0 } }))
    end
    local run, idle = inputsOf(runner, 101), inputsOf(runner, 102)
    check("a full-speed runner has an activity ratio near 1", run.activityRatio > 0.95 and run.activityRatio <= 1.01)
    check("time on the pitch is counted in seconds", math.abs(run.activeSeconds - 119 / 60) < 0.05)
    check("a static player has an activity ratio of 0", idle.activityRatio == 0)

    -- A kickoff teleport is not running
    local teleport = newPerformance()
    observe(teleport, 1, {}, nil, stateAt(1, { 0, 0 }, { [1] = { -300, 0 } }))
    observe(teleport, 2, {}, nil, stateAt(2, { 0, 0 }, { [1] = { 300, 0 } }))
    check("a jump across the pitch adds no distance", inputsOf(teleport, 101).activityRatio == 0)

    -- Pauses re-anchor: nothing is counted across a goal pause
    local paused = newPerformance()
    observe(paused, 1, {}, nil, stateAt(1, { 0, 0 }, { [1] = { -300, 0 } }))
    paused:Observe({ physicsEvents = {}, ruleEvents = {}, phase = "kickoff" }, stateAt(2, { 0, 0 }, { [1] = { -300, 0 } }))
    observe(paused, 3, {}, nil, stateAt(3, { 0, 0 }, { [1] = { -299, 0 } }))
    check("a pause breaks the movement chain", inputsOf(paused, 101).activeSeconds == 0)

    -- Sub-stat inputs: how fast, how far, and where the player was while his team had the ball.
    local shots = newPerformance()
    local pos = { [1] = { 200, 0 }, [2] = { 0, 0 }, [5] = { 340, 0 } }
    observe(shots, 100, { kick(1) }, nil, state(100, 210, 0, 6, 0, pos))      -- 160 from the goal line: long
    observe(shots, 400, { kick(1) }, nil, state(400, 330, 0, 8, 0, pos))      -- 40 from it: close
    local shotInputs = inputsOf(shots, 101)
    check("every on-target shot adds its ball speed", shotInputs.shotPowerCount == 2 and math.abs(shotInputs.shotPowerSum - 14) < 1e-9)
    check("only the shot from far counts as a long shot", shotInputs.longShotsOnTarget == 1)
    local scored = newPerformance()
    observe(scored, 100, { kick(1) }, nil, state(100, 210, 0, 6, 0, pos))
    observe(scored, 130, {}, { { kind = "goalScored", team = "red", tick = 130, lastTouch = { playerId = 1, team = "red" } } }, state(130, 370, 0, 6, 0, pos))
    check("a goal from a long shot is a long goal", inputsOf(scored, 101).longGoals == 1)
    local closeGoal = newPerformance()
    observe(closeGoal, 100, { kick(1) }, nil, state(100, 330, 0, 8, 0, pos))
    observe(closeGoal, 130, {}, { { kind = "goalScored", team = "red", tick = 130, lastTouch = { playerId = 1, team = "red" } } }, state(130, 370, 0, 8, 0, pos))
    check("a close goal is not a long goal", inputsOf(closeGoal, 101).longGoals == 0)

    local attack = newPerformance()
    observe(attack, 1, { kick(1) }, nil, stateAt(1, { 0, 0 }, { [1] = { 150, 0 }, [2] = { 0, 0 }, [5] = { 340, 0 } }))
    for tick = 2, 61 do
        observe(attack, tick, {}, nil, stateAt(tick, { 0, 0 }, { [1] = { 150 + tick * 0.5, 0 }, [2] = { 0, 0 }, [5] = { 340, 0 } }))
    end
    local up, back, rival = inputsOf(attack, 101), inputsOf(attack, 102), inputsOf(attack, 105)
    check("a player in the attacking zone while his team has the ball is credited", up.possessionSeconds > 0.9 and up.attackSeconds == up.possessionSeconds)
    check("a teammate further back shares the possession time but not the attack", back.possessionSeconds == up.possessionSeconds and back.attackSeconds == 0)
    check("the rival has no possession time", rival.possessionSeconds == 0)
    check("moving time counts only real movement", up.movingSeconds > 0.9 and back.movingSeconds == 0)

    -- Bots do not accumulate rating inputs
    local withBot = Performance.new(Profile)
    withBot:Reset({
        { userId = 101, name = "A", displayName = "A", slot = 1, team = "red" },
        { userId = -1, name = "BOT", displayName = "BOT", slot = 5, team = "blue", isBot = true },
    })
    for tick = 1, 10 do
        observe(withBot, tick, {}, nil, stateAt(tick, { 0, 0 }, { [1] = { tick, 0 }, [5] = { 300 + tick, 0 } }))
    end
    local botFlag
    for _, entry in ipairs(withBot:RatingInputs()) do if entry.userId == -1 then botFlag = entry end end
    check("a bot is flagged and never moves the distance counters", botFlag.isBot and botFlag.inputs.activeSeconds == 0)

    -- Beating a rival: carrier takes the ball past a defender who was level with him
    local beat = newPerformance()
    local ball = { 0, 0 }
    observe(beat, 100, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(100, ball, { [1] = { 0, 0 }, [5] = { 30, 0 } }))
    for tick = 101, 130 do
        observe(beat, tick, {}, nil, stateAt(tick, { (tick - 100) * 3, 0 }, { [1] = { (tick - 100) * 3, 0 }, [5] = { 30, 0 } }))
    end
    observe(beat, 131, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(131, { 90, 0 }, { [1] = { 90, 0 }, [5] = { 30, 0 } }))
    check("leaving a close rival behind counts as a beaten rival", inputsOf(beat, 101).dribblesWon == 1)
    check("the beaten rival is not penalised in his own stats", inputsOf(beat, 105).dribblesLost == 0)

    -- Losing the ball to the rival without a body duel
    local lost = newPerformance()
    observe(lost, 100, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(100, { 0, 0 }, { [1] = { 0, 0 }, [5] = { 30, 0 } }))
    observe(lost, 110, {}, nil, stateAt(110, { 0, 0 }, { [1] = { 0, 0 }, [5] = { 30, 0 } }))
    observe(lost, 120, { { kind = "kick", targetId = "ball", playerId = 5 } }, nil, stateAt(120, { 20, 0 }, { [1] = { 0, 0 }, [5] = { 30, 0 } }))
    check("a rival taking the ball counts as a lost dribble", inputsOf(lost, 101).dribblesLost == 1)

    -- A rival far away is never a challenge
    local far = newPerformance()
    observe(far, 100, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(100, { 0, 0 }, { [1] = { 0, 0 }, [5] = { 300, 0 } }))
    for tick = 101, 140 do
        observe(far, tick, {}, nil, stateAt(tick, { (tick - 100) * 3, 0 }, { [1] = { (tick - 100) * 3, 0 }, [5] = { 300, 0 } }))
    end
    check("passing nobody close is not beating a rival", inputsOf(far, 101).dribblesWon == 0)

    -- Body duels, judged by the ball
    local function duel(winner)
        local d = newPerformance()
        local pos = { [1] = { 0, 0 }, [5] = { 22, 0 } }
        observe(d, 100, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(100, { 5, 0 }, pos))
        observe(d, 101, { { kind = "discContact", discA = 1, discB = 5 } }, nil, stateAt(101, { 5, 0 }, pos))
        -- repeated contact in the same duel must not multiply it
        observe(d, 102, { { kind = "discContact", discA = 5, discB = 1 } }, nil, stateAt(102, { 5, 0 }, pos))
        if winner == 5 then
            observe(d, 120, { { kind = "kick", targetId = "ball", playerId = 5 } }, nil, stateAt(120, { 20, 0 }, pos))
        end
        observe(d, 160, {}, nil, stateAt(160, { 5, 0 }, pos))
        return d
    end
    local kept = duel(1)
    check("keeping the ball after a contact wins the duel", inputsOf(kept, 101).duelsWon == 1 and inputsOf(kept, 105).duelsLost == 1)
    local stolen = duel(5)
    check("taking the ball after a contact wins the duel", inputsOf(stolen, 105).duelsWon == 1 and inputsOf(stolen, 101).duelsLost == 1)
    check("repeated contacts count one duel", inputsOf(kept, 101).duelsWon + inputsOf(kept, 101).duelsLost == 1)
    check("a duel with a lost ball is not also a lost dribble", inputsOf(stolen, 101).dribblesLost == 0)

    -- A bump with the ball far away is not a duel
    local away = newPerformance()
    local pos = { [1] = { 0, 0 }, [5] = { 22, 0 } }
    observe(away, 100, { { kind = "kick", targetId = "ball", playerId = 1 } }, nil, stateAt(100, { 5, 0 }, pos))
    observe(away, 101, { { kind = "discContact", discA = 2, discB = 5 } }, nil, stateAt(101, { 5, 0 }, { [1] = { 0, 0 }, [2] = { 200, 0 }, [5] = { 222, 0 } }))
    observe(away, 160, {}, nil, stateAt(160, { 5, 0 }, pos))
    check("a bump beside nobody with the ball is not a duel", inputsOf(away, 102).duelsWon == 0 and inputsOf(away, 102).duelsLost == 0)

    check("rating inputs are separate from the network snapshot", (function()
        local record = runner:Snapshot().players[1]
        return record.duelsWon == nil and record.distance == nil and record.activeTicks == nil
    end)())
end

print(string.format("PASS %d match performance checks", passed))
