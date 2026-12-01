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

-- Low-value safe passes still count, without awarding for ordinary ball contact.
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
    check("safe pass awards three points", awardHas(safe, "Pase seguro", 101, 3))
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

print(string.format("PASS %d match performance checks", passed))
