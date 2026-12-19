-- Client-only visual trail built from the same interpolated ball pose that is rendered.
-- This module does not read, predict, or mutate gameplay physics.
local BallTrail = {}
BallTrail.__index = BallTrail

local TRAIL_LENGTH = 14
local STEP_SECONDS = 0.05
local HISTORY_CAPACITY = 128 -- 0.7 s of trail needs ~100 samples even at 144 Hz
local MAX_SAMPLE_GAP = 0.25
local TIME_EPSILON = 1e-6
-- Frame-time guard: if the average frame is slower than this (about 48 fps) the trail drops to every second dot,
-- which halves the Frames the UI engine has to move each frame. Latched until the next match.
local SLOW_FRAME_SECONDS = 1 / 48
local SLOW_FRAME_SMOOTHING = 0.04
local SLOW_FRAME_WARMUP = 90

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e12
end

local function resetSamples(self)
    self.head = 0
    self.count = 0
    for index = 1, TRAIL_LENGTH do
        local dot = self.dots[index]
        if dot then
            dot.visible = false
        end
    end
end

function BallTrail.new()
    local dots = table.create(TRAIL_LENGTH)
    for index = 1, TRAIL_LENGTH do
        dots[index] = {
            x = 0,
            y = 0,
            visible = false,
            strength = 1 - index / (TRAIL_LENGTH + 1),
        }
    end

    return setmetatable({
        enabled = true,
        samples = table.create(HISTORY_CAPACITY),
        head = 0,
        count = 0,
        dots = dots,
        matchId = nil,
        round = nil,
        replayMode = nil,
        stride = 1,
        frameAverage = 0,
        frameCount = 0,
    }, BallTrail)
end

-- Called once per rendered frame with the frame time. Cheap: one multiply-add.
function BallTrail:observe(dt)
    if type(dt) ~= "number" or dt ~= dt or dt <= 0 or dt > 0.25 then
        return
    end
    self.frameCount += 1
    self.frameAverage += (dt - self.frameAverage) * SLOW_FRAME_SMOOTHING
    if self.stride == 1 and self.frameCount > SLOW_FRAME_WARMUP and self.frameAverage > SLOW_FRAME_SECONDS then
        self.stride = 2
    end
end

-- Clears the time window but keeps the allocated sample/dot records for reuse.
function BallTrail:clear()
    resetSamples(self)
    self.matchId = nil
    self.round = nil
    self.replayMode = nil
end

function BallTrail:setEnabled(enabled)
    if type(enabled) ~= "boolean" or self.enabled == enabled then
        return false
    end
    self.enabled = enabled
    self:clear()
    return true
end

local function pushSample(self, x, y, now)
    local previous = self.count > 0 and self.samples[self.head] or nil
    if previous then
        local elapsed = now - previous.time
        if elapsed <= 0 then
            if math.abs(elapsed) <= TIME_EPSILON then
                previous.x, previous.y = x, y
                return
            end
            resetSamples(self)
        elseif elapsed > MAX_SAMPLE_GAP then
            resetSamples(self)
        end
    end

    self.head = self.head % HISTORY_CAPACITY + 1
    local sample = self.samples[self.head]
    if not sample then
        sample = {}
        self.samples[self.head] = sample
    end
    sample.time, sample.x, sample.y = now, x, y
    self.count = math.min(self.count + 1, HISTORY_CAPACITY)
end

-- Returns 14 renderer-ready dots, or nil when the effect is disabled/hidden.
-- Context changes (new match/round or entering/leaving replay) start a fresh trail.
function BallTrail:sample(x, y, now, matchId, round, replayMode, visible, ballRadius)
    if not self.enabled or visible ~= true
        or not finite(x) or not finite(y) or not finite(now) then
        self:clear()
        return nil
    end

    replayMode = replayMode == true
    if self.matchId ~= matchId or self.round ~= round or self.replayMode ~= replayMode then
        resetSamples(self)
        self.stride, self.frameAverage, self.frameCount = 1, 0, 0
        self.matchId = matchId
        self.round = round
        self.replayMode = replayMode
    end

    pushSample(self, x, y, now)

    local radius = finite(ballRadius) and math.max(0, ballRadius) or 10
    local radiusSquared = radius * radius
    local samples, count, dots = self.samples, self.count, self.dots
    local stride = self.stride

    -- One backwards walk through the history serves every dot: targets get older each step, so the
    -- (newer, older) pair only ever moves forward. This replaces 14 separate scans.
    local offset = 0
    local newer = samples[self.head]
    local older = count > 1 and samples[(self.head - 2) % HISTORY_CAPACITY + 1] or nil
    local step = 1
    while step <= TRAIL_LENGTH do
        local targetTime = now - step * STEP_SECONDS
        while older and older.time > targetTime + TIME_EPSILON do
            newer = older
            offset += 1
            older = offset + 1 < count and samples[(self.head - offset - 2) % HISTORY_CAPACITY + 1] or nil
        end
        local trailX, trailY
        if older then
            local span = newer.time - older.time
            if span > TIME_EPSILON then
                local alpha = math.clamp((targetTime - older.time) / span, 0, 1)
                trailX = older.x + (newer.x - older.x) * alpha
                trailY = older.y + (newer.y - older.y) * alpha
            end
        elseif math.abs(newer.time - targetTime) <= TIME_EPSILON then
            trailX, trailY = newer.x, newer.y
        end
        if trailX == nil then
            -- History does not reach this far back, so it reaches no further for the older dots either.
            for rest = step, TRAIL_LENGTH do
                dots[rest].visible = false
            end
            break
        end
        local dot = dots[step]
        local dx, dy = trailX - x, trailY - y
        dot.x, dot.y = trailX, trailY
        -- hidden when it sits under the ball, or skipped by the frame-time guard
        dot.visible = (stride == 1 or step % stride == 0) and dx * dx + dy * dy > radiusSquared * 0.04
        step += 1
    end

    return self.dots
end

BallTrail.TRAIL_LENGTH = TRAIL_LENGTH
BallTrail.STEP_SECONDS = STEP_SECONDS
BallTrail.HISTORY_CAPACITY = HISTORY_CAPACITY

return BallTrail
