-- The presentation clock must keep the drawn motion continuous when delivery is not.
local SnapshotBuffer = require("../../src/ReplicatedStorage/HaxballLab/SnapshotBuffer")

local passed = 0
local function check(name, condition, detail)
    if not condition then error("FAIL " .. name .. " " .. tostring(detail or ""), 2) end
    passed += 1
    print("PASS " .. name)
end

-- One packet per tick for `seconds`, drawn at 60 FPS. `delivery(tick)` gives the one-way delay in
-- seconds and `serverTick(i)` the tick number carried by the i-th packet.
local function play(seconds, delivery, serverTick, measureFrom)
    local buffer = SnapshotBuffer.new()
    local total = math.floor(seconds * 60)
    local nextPacket, lastCursor = 1, nil
    local slowest, fastest = math.huge, -math.huge
    -- Average ticks received but not drawn yet: near zero means every late packet shows.
    local headroom, measured = 0, 0
    for frame = 1, total do
        local now = frame / 60 + 0.004
        while nextPacket <= total and nextPacket / 60 + delivery(nextPacket) <= now do
            local tick = serverTick and serverTick(nextPacket) or nextPacket
            buffer:push({
                matchId = 1, round = 1, tick = tick, matchPhase = "playing", coreMode = true,
                ball = { x = tick, y = 0, vx = 1, vy = 0 }, players = {},
            }, nextPacket / 60 + delivery(nextPacket))
            nextPacket += 1
        end
        local poses, status = buffer:sample(now)
        if poses then
            if lastCursor and now >= measureFrom then
                local advance = status.tick - lastCursor
                slowest, fastest = math.min(slowest, advance), math.max(fastest, advance)
                headroom += buffer.latest.tick - status.tick
                measured += 1
            end
            lastCursor = status.tick
        end
    end
    return buffer, slowest, fastest, headroom / math.max(1, measured)
end

local steady, slow, fast = play(6, function() return 0.04 end, nil, 2)
check("a clean stream plays at one tick per frame", slow > 0.97 and fast < 1.03, slow .. " " .. fast)
check("a clean stream keeps a small buffer", steady.delayTicks < 3, steady.delayTicks)

-- The ping rises by 80 ms for good: after settling there must be a full buffer again.
local rose, riseSlow, riseFast, riseRoom = play(10, function(i) return i < 240 and 0.04 or 0.12 end, nil, 8)
check("a higher ping does not leave playback starved", riseSlow > 0.9 and riseFast < 1.1, riseSlow .. " " .. riseFast)
check("a higher ping is a clock step, not jitter", rose.delayTicks < 4, rose.delayTicks)
check("a higher ping gets its buffer back", riseRoom > 0.8, riseRoom)
check("the clock step is counted for diagnostics", rose.clockSteps == 1, rose.clockSteps)

-- The server dropped 10 ticks after a stall: every later packet is that much behind real time.
local function dropped(i) return i < 240 and i or i - 10 end
local after, dropSlow, dropFast, dropRoom = play(8, function() return 0.04 end, dropped, 6)
check("dropped server ticks do not leave playback starved", dropSlow > 0.9 and dropFast < 1.1, dropSlow .. " " .. dropFast)
check("dropped server ticks get their buffer back", dropRoom > 0.8, dropRoom)
check("dropped server ticks do not grow the buffer", after.delayTicks < 4, after.delayTicks)

-- Uneven delivery (0 to 50 ms extra): a bigger buffer, and still no frozen frame once learnt.
local noisy, noisySlow, noisyFast = play(10, function(i) return 0.04 + (i * 7919 % 50) / 1000 end, nil, 4)
check("jitter enlarges the buffer", noisy.delayTicks > 3 and noisy.delayTicks <= 10, noisy.delayTicks)
check("jitter never freezes or jumps the picture", noisySlow > 0.8 and noisyFast < 1.2, noisySlow .. " " .. noisyFast)

-- A new round of the same match keeps what was learnt about the network.
local learnt = noisy.delayTicks
noisy:push({ matchId = 1, round = 2, tick = 700, matchPhase = "playing", coreMode = true,
    ball = { x = 0, y = 0 }, players = {} }, 20)
check("a new round keeps the buffer size", noisy.delayTicks == learnt, noisy.delayTicks)
noisy:push({ matchId = 2, round = 1, tick = 1, matchPhase = "playing", coreMode = true,
    ball = { x = 0, y = 0 }, players = {} }, 21)
check("a new match starts from the smallest buffer", noisy.delayTicks == 2, noisy.delayTicks)

-- A bounce between two states is drawn as a corner at the wall, not a rounded curve that stops short of it.
do
    local WALL, SPEED, TICKS = 97, 5, 60 * 12
    local states, x, v = {}, 0, SPEED
    for t = 0, TICKS do
        states[t] = { x = x, vx = v }
        x += v
        if x > WALL then x = 2 * WALL - x v = -v elseif x < 0 then x = -x v = -v end
    end
    local buffer, peak, trough = SnapshotBuffer.new(), -math.huge, math.huge
    local nextTick = 0
    for frame = 1, 240 * 11 do
        local now = frame / 240
        -- 30 Hz delivery: every other tick, 40 ms after it was produced.
        while nextTick <= TICKS and nextTick / 60 + 0.04 <= now do
            buffer:push({ matchId = 1, round = 1, tick = nextTick, matchPhase = "playing", coreMode = true,
                ball = { x = states[nextTick].x, y = 0, vx = states[nextTick].vx, vy = 0 }, players = {} }, now)
            nextTick += 2
        end
        local poses = buffer:sample(now)
        if poses and now > 4 then
            peak = math.max(peak, poses.ball.x)
            trough = math.min(trough, poses.ball.x)
        end
    end
    check("a bounce reaches the wall instead of stopping short", peak > WALL - 0.75, peak)
    check("a bounce never crosses the wall by more than the spline bound", peak <= WALL + 2.5 and trough >= -2.5, peak .. " " .. trough)
end

-- When the stream stops (loss, a server hitch) the drawn ball keeps gliding for a few ticks, then holds still,
-- and never goes further than the velocity allows.
do
    local buffer = SnapshotBuffer.new()
    local now = 0
    for tick = 1, 40 do
        now = tick / 60
        buffer:push({ matchId = 1, round = 1, tick = tick, matchPhase = "playing", coreMode = true,
            ball = { x = tick * 3, y = 0, vx = 3, vy = 0 }, players = {} }, now)
        buffer:sample(now + 0.004)
    end
    local lastX = buffer:sample(now + 0.004).ball.x
    local startX = lastX
    local maxStep, finalX = 0, lastX
    for frame = 1, 60 do
        local poses = buffer:sample(now + 0.004 + frame / 60)
        maxStep = math.max(maxStep, poses.ball.x - finalX)
        finalX = poses.ball.x
    end
    check("a stalled stream keeps the ball gliding past the last state", finalX > 40 * 3 - 0.5, finalX)
    check("the glide is bounded to about four ticks of motion", finalX <= 40 * 3 + 4 * 3 + 0.01, finalX)
    check("the glide never moves faster than the ball did", maxStep <= 3 * 1.2, maxStep)
    check("the stalled ball ends at rest", math.abs(buffer:sample(now + 5).ball.x - finalX) < 0.01)
end

print(string.format("PASS %d smoothness checks", passed))
