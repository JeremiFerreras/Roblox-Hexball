-- Client-only visual trail built from the same interpolated ball pose that is rendered.
-- This module does not read, predict, or mutate gameplay physics.
local BallTrail = {}
BallTrail.__index = BallTrail

local TRAIL_LENGTH = 28
local STEP_SECONDS = 0.025
local HISTORY_CAPACITY = 256
local MAX_SAMPLE_GAP = 0.25
local TIME_EPSILON = 1e-6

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
            strength = (1 - (index - 1) / (TRAIL_LENGTH - 1)) ^ 1.2,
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
    }, BallTrail)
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

-- Finds the interpolated ball position at an earlier timestamp in the circular history.
local function sampleAt(self, targetTime)
    local newer, older
    for offset = 0, self.count - 1 do
        local index = (self.head - offset - 1) % HISTORY_CAPACITY + 1
        local sample = self.samples[index]
        if sample.time >= targetTime then
            newer = sample
            if math.abs(sample.time - targetTime) <= TIME_EPSILON then
                return sample.x, sample.y
            end
        else
            older = sample
            break
        end
    end

    if not newer or not older then
        return nil, nil
    end
    local span = newer.time - older.time
    if span <= TIME_EPSILON then
        return nil, nil
    end
    local alpha = math.clamp((targetTime - older.time) / span, 0, 1)
    return older.x + (newer.x - older.x) * alpha,
        older.y + (newer.y - older.y) * alpha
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

-- Returns 28 renderer-ready dots, or nil when the effect is disabled/hidden.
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
        self.matchId = matchId
        self.round = round
        self.replayMode = replayMode
    end

    pushSample(self, x, y, now)

    local radius = finite(ballRadius) and math.max(0, ballRadius) or 10
    local radiusSquared = radius * radius
    for step = 1, TRAIL_LENGTH do
        local dot = self.dots[step]
        local sampleTime = now - step * STEP_SECONDS
        local trailX, trailY = sampleAt(self, sampleTime)
        if trailX ~= nil and trailY ~= nil then
            local dx, dy = trailX - x, trailY - y
            dot.x, dot.y = trailX, trailY
            dot.visible = dx * dx + dy * dy > radiusSquared
        else
            dot.visible = false
        end
    end

    return self.dots
end

BallTrail.TRAIL_LENGTH = TRAIL_LENGTH
BallTrail.STEP_SECONDS = STEP_SECONDS
BallTrail.HISTORY_CAPACITY = HISTORY_CAPACITY

return BallTrail
