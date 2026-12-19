-- Render-only interpolation. It never advances authoritative or predicted physics.
local SnapshotBuffer = {}
SnapshotBuffer.__index = SnapshotBuffer

local RATE = 60
-- Two ticks (33.3 ms) keep an interpolation window when Roblox coalesces 60 Hz
-- state updates into roughly 30 Hz delivery bursts. Jitter raises this automatically.
local MIN_DELAY = 2
local MAX_DELAY = 10
local CAPACITY = 32
-- The clock anchor is the earliest delivery seen in the last ANCHOR_SECONDS, so it can move back when
-- the ping rises or the server drops ticks. The buffer size covers the lateness of recent packets.
local ANCHOR_SECONDS = 0.75
local LATENESS_SECONDS = 3
local HISTORY = 240
local ANCHOR_FALL_PER_PACKET = 0.25
-- Playback speed limits while the cursor converges on its target: it slows down, it never stops.
local MIN_SPEED = 0.85
local MAX_SPEED = 1.15
local SPEED_GAIN = 0.08
-- This many packets in a row, all late by about the same amount, are a clock step (higher ping, dropped
-- server ticks), not jitter.
local SHIFT_PACKETS = 12
local SHIFT_MIN_TICKS = 2.5
local SHIFT_SPREAD_TICKS = 3
local EPSILON = 1e-6
-- When no newer state arrives (loss, a server hitch) the drawn bodies used to stop dead at the last state and then
-- lurch when the next one came. They now keep gliding on their last velocity for up to this many ticks (66 ms),
-- slowing down smoothly (an ease-out, so a wrong guess costs at most about half of that travel), and the next
-- state takes over from the same tangent. Beyond the limit they hold still, as before.
local MAX_EXTRAPOLATE_TICKS = 4
-- Below this speed (units per tick) an opposite sign of velocity is noise, not a bounce or a kick.
local TURN_MIN_SPEED = 0.75

local function pose(d)
    d = d or {}
    return {
        x = d.x or 0,
        y = d.y or 0,
        vx = d.vx or 0,
        vy = d.vy or 0,
    }
end

local function frame(s)
    local players = {}
    for i, disc in ipairs(s.players or {}) do
        players[i] = pose(disc)
    end
    return {
        tick = s.tick,
        ball = pose(s.ball),
        player = pose(s.player),
        player2 = pose(s.player2),
        players = players,
    }
end

function SnapshotBuffer.new()
    return setmetatable({
        frames = {},
        delayTicks = MIN_DELAY,
        targetDelay = MIN_DELAY,
        -- Fixed-size rings: arrival time, clock sample and lateness of the latest packets.
        times = {},
        samples = {},
        lateness = {},
        head = 0,
        shiftCount = 0,
        clockSteps = 0,
        underflows = 0,
        rebuffers = 0,
        renderFps = nil,
    }, SnapshotBuffer)
end

-- Detects a clock step. Re-anchors without counting those packets as jitter and returns true.
function SnapshotBuffer:_shifted(offset)
    if self.offset - offset < SHIFT_MIN_TICKS then
        self.shiftCount = 0
        return false
    end
    if self.shiftCount == 0 then
        self.shiftLow, self.shiftHigh = offset, offset
    else
        self.shiftLow = math.min(self.shiftLow, offset)
        self.shiftHigh = math.max(self.shiftHigh, offset)
    end
    self.shiftCount += 1
    if self.shiftHigh - self.shiftLow > SHIFT_SPREAD_TICKS then
        self.shiftCount = 0
        return false
    end
    if self.shiftCount < SHIFT_PACKETS then
        return false
    end
    self.offset = self.shiftHigh
    self.clockSteps += 1
    -- Forget the old clock samples and the lateness measured against the old clock.
    for back = 0, HISTORY - 1 do
        local i = (self.head - 1 - back) % HISTORY + 1
        if not self.times[i] then
            break
        end
        if back < self.shiftCount then
            self.lateness[i] = 0
        else
            self.times[i] = math.min(self.times[i], self.times[self.head] - ANCHOR_SECONDS - 1e-3)
        end
    end
    self.shiftCount = 0
    return true
end

-- Records one packet and returns the anchor target. Also updates the buffer size it calls for:
-- the third latest packet of the window decides, so one or two outliers do not add delay.
function SnapshotBuffer:_observe(offset, now)
    local head = self.head % HISTORY + 1
    self.head = head
    self.times[head], self.samples[head] = now, offset

    local anchor = offset
    for i, at in ipairs(self.times) do
        if now - at <= ANCHOR_SECONDS and self.samples[i] > anchor then
            anchor = self.samples[i]
        end
    end
    -- Lateness against the clock in use, capped so a stall does not read as endless jitter.
    self.lateness[head] = math.clamp(math.max(self.offset, anchor) - offset, 0, MAX_DELAY)

    local first, second, third = 0, 0, 0
    for i, at in ipairs(self.times) do
        if now - at <= LATENESS_SECONDS then
            local late = self.lateness[i]
            if late > first then
                first, second, third = late, first, second
            elseif late > second then
                second, third = late, second
            elseif late > third then
                third = late
            end
        end
    end
    -- One tick between packets, plus how late they come, with no extra margin beyond that.
    self.targetDelay = math.clamp(1 + third, MIN_DELAY, MAX_DELAY)
    return anchor
end

-- Only validated authoritative snapshots enter this buffer.
function SnapshotBuffer:push(s, now)
    if self.latest and (
        s.matchId < self.matchId
        or s.matchId == self.matchId and (
            s.round < self.round
            or s.round == self.round and s.tick <= self.latest.tick
        )
    ) then
        return false
    end

    -- Only a new match, a new round (the kickoff reset teleports every disc) or another snapshot mode breaks
    -- continuity. A phase change alone (goal pause, kickoff end) moves nothing, so the buffer keeps its frames
    -- and the cursor keeps moving instead of freezing and then jumping ahead.
    local reset = self.matchId ~= s.matchId
        or self.round ~= s.round
        or self.coreMode ~= s.coreMode
    local offset = s.tick - now * RATE

    if reset then
        -- A kickoff or a goal pause does not change the network: keep the learnt buffer size.
        local sameMatch = self.matchId == s.matchId
        self.frames = {}
        self.cursor = s.tick
        if not sameMatch then
            self.delayTicks = MIN_DELAY
            self.targetDelay = MIN_DELAY
            table.clear(self.lateness)
            table.clear(self.times)
            table.clear(self.samples)
            self.head = 0
            self.shiftCount = 0
        else
            -- Old clock samples belong to the previous round.
            for i in ipairs(self.times) do
                self.times[i] = -math.huge
            end
        end
        self.shiftCount = 0
        self.lastSample = now
        self.started = false
        self.starved = false
        self.offset = offset
        local head = self.head % HISTORY + 1
        self.head = head
        self.times[head], self.samples[head], self.lateness[head] = now, offset, 0
    else
        local gap = now - self.arrivedAt
        local tickGap = s.tick - self.latest.tick
        local anchor = self:_observe(offset, now)

        -- A true authority stall re-anchors at once. Otherwise the clock moves by small steps.
        if gap > 0.5 and tickGap < gap * RATE * 0.5 then
            self.offset = offset
        elseif self:_shifted(offset) then
            self.targetDelay = math.min(self.targetDelay, self.delayTicks)
        elseif anchor > self.offset then
            -- One unusually early packet must not move the clock several ticks at once.
            self.offset = math.min(anchor, self.offset + 1)
        else
            self.offset = math.max(anchor, self.offset - ANCHOR_FALL_PER_PACKET)
        end
    end

    self.matchId, self.round = s.matchId, s.round
    self.phase, self.coreMode = s.matchPhase, s.coreMode
    self.latest = frame(s)
    self.arrivedAt = now
    table.insert(self.frames, self.latest)
    if #self.frames > CAPACITY then
        table.remove(self.frames, 1)
    end
    return true
end

-- Server tick estimate derived from the presentation anchor. A single late packet cannot move
-- it backwards, and forward corrections are limited to one tick per packet (except after
-- a real authority stall). Client prediction uses it as its clock.
function SnapshotBuffer:estimatedTick(now)
    if not self.latest or not self.offset then
        return nil
    end
    return now * RATE + self.offset
end

-- Cubic Hermite interpolation with velocity tangents measured in logical units per game tick.
-- Tangents are limited per axis to avoid large visual overshoot around collisions.
-- A velocity that reverses between two states means a bounce or a kick happened in between. A spline would round
-- the corner off (the ball is drawn short of the wall, or curves back early); the real path is two straight legs:
-- out at v0 to the turning point, back at v1. The turn tick follows from both endpoints, with no wall position
-- needed. Returns nil whenever the figures do not describe a clean turn, and the caller keeps the spline.
local function turnAxis(p0, p1, v0, v1, alpha, duration)
    local s0, s1 = math.abs(v0), math.abs(v1)
    if s0 < TURN_MIN_SPEED or s1 < TURN_MIN_SPEED or v0 * v1 >= 0 then
        return nil
    end
    local sign = v0 > 0 and 1 or -1
    local turnAt = ((p1 - p0) * sign + s1 * duration) / (s0 + s1)
    if turnAt ~= turnAt or turnAt < 0 or turnAt > duration then
        return nil
    end
    local t = alpha * duration
    if t <= turnAt then
        return p0 + sign * s0 * t
    end
    return p1 + sign * s1 * (duration - t)
end

local function hermiteAxis(p0, p1, v0, v1, alpha, duration)
    local delta = p1 - p0
    local tangent0 = v0 * duration
    local tangent1 = v1 * duration

    if math.abs(delta) > EPSILON then
        -- A tangent pointing against the segment would make the disc visibly reverse
        -- before the authoritative collision has actually happened.
        if tangent0 * delta < 0 then tangent0 = 0 end
        if tangent1 * delta < 0 then tangent1 = 0 end

        -- Fritsch-Carlson limiter: retain the velocity curve without overshooting
        -- the interval endpoints when the body is moving monotonically.
        local a = tangent0 / delta
        local b = tangent1 / delta
        local magnitude = a * a + b * b
        if magnitude > 9 then
            local limiter = 3 / math.sqrt(magnitude)
            tangent0 = limiter * a * delta
            tangent1 = limiter * b * delta
        end
    elseif v0 * v1 >= 0 then
        -- Equal endpoints with same-direction tangents are normally a stationary
        -- contact. Do not invent a loop between identical authoritative positions.
        tangent0, tangent1 = 0, 0
    end

    local t2 = alpha * alpha
    local t3 = t2 * alpha
    local h00 = 2 * t3 - 3 * t2 + 1
    local h10 = t3 - 2 * t2 + alpha
    local h01 = -2 * t3 + 3 * t2
    local h11 = t3 - t2
    local value = h00 * p0 + h10 * tangent0 + h01 * p1 + h11 * tangent1

    -- If a collision changes direction between samples, allow a small velocity-based
    -- excursion, but never a large spline loop that can cross half the field.
    local excursion = math.max(math.abs(v0), math.abs(v1)) * duration * 0.25
    local low = math.min(p0, p1) - excursion
    local high = math.max(p0, p1) + excursion
    local turned = turnAxis(p0, p1, v0, v1, alpha, duration)
    if turned then
        -- Same bound as the spline: a clean turn may overshoot the endpoints by the excursion, no more.
        return math.clamp(turned, low, high)
    end
    return math.clamp(value, low, high)
end

-- Writes into a table owned by the buffer: sampling runs every rendered frame and must not
-- allocate. The returned poses are only valid until the next sample() call.
local function interpolateInto(out, a, b, alpha, duration)
    out.x = hermiteAxis(a.x, b.x, a.vx, b.vx, alpha, duration)
    out.y = hermiteAxis(a.y, b.y, a.vy, b.vy, alpha, duration)
    return out
end

function SnapshotBuffer:sample(now)
    if not self.latest then
        return nil
    end

    local dt = math.max(0, now - self.lastSample)
    self.lastSample = math.max(now, self.lastSample)
    if dt > 1e-4 then
        local measuredFps = 1 / dt
        self.renderFps = self.renderFps
            and self.renderFps * 0.85 + measuredFps * 0.15
            or measuredFps
    end

    local target = self.targetDelay
    -- Add buffer quickly when delivery jitter rises; remove it slowly to avoid
    -- continuously moving the presentation clock forward and backward.
    self.delayTicks += math.clamp(target - self.delayTicks, -dt * 0.5, dt * 3)

    local age = math.max(0, now - self.arrivedAt)
    local estimated = now * RATE + self.offset

    -- Interpolate every phase and both the legacy and 4v4 snapshot paths.
    -- Match/round changes already reset the buffer in push(); there is no reason
    -- to snap to the latest packet merely because the match is at kickoff or pause.
    if #self.frames == 1 then
        self.cursor = self.latest.tick
    else
        local desired = estimated - self.delayTicks
        if self.cursor < self.frames[1].tick then
            self.cursor = self.frames[1].tick
        end
        if self.cursor < self.latest.tick - MAX_DELAY - 2 then
            self.cursor = math.max(self.cursor, self.latest.tick - self.delayTicks)
            self.rebuffers += 1
        end

        -- Wait for the buffer to fill once; after that keep moving and only adjust the speed.
        if not self.started and desired > self.cursor then
            self.started = true
            self.cursor = math.max(self.cursor, math.min(desired, self.latest.tick))
        elseif self.started then
            local error_ = desired - (self.cursor + dt * RATE)
            local speed = math.clamp(1 + error_ * SPEED_GAIN, MIN_SPEED, MAX_SPEED)
            self.cursor += dt * RATE * speed
        end
    end

    local starved = #self.frames > 1
        and self.started
        and estimated - self.delayTicks > self.latest.tick + 1e-6
    if starved and not self.starved then
        self.underflows += 1
    end
    self.starved = starved

    self.cursor = math.clamp(self.cursor, self.frames[1].tick, self.latest.tick + (starved and MAX_EXTRAPOLATE_TICKS or 0))
    local ahead = math.max(0, self.cursor - self.latest.tick)
    local a, b = self.frames[1], self.latest
    for i = 2, #self.frames do
        if self.frames[i].tick >= self.cursor then
            a, b = self.frames[i - 1], self.frames[i]
            break
        end
    end

    local alpha = b.tick > a.tick
        and math.clamp((self.cursor - a.tick) / (b.tick - a.tick), 0, 1)
        or 1
    -- Travel (in ticks of motion) of the glide past the last state: starts at full speed, ends at rest.
    local glide = ahead > 0 and (ahead - ahead * ahead / (2 * MAX_EXTRAPOLATE_TICKS)) or 0
    local durationTicks = math.max(b.tick - a.tick, 1)
    local result = self.result
    if not result then
        result = {
            ball = { x = 0, y = 0 },
            player = { x = 0, y = 0 },
            player2 = { x = 0, y = 0 },
            players = {},
        }
        self.result = result
    end
    interpolateInto(result.ball, a.ball, b.ball, alpha, durationTicks)
    interpolateInto(result.player, a.player, b.player, alpha, durationTicks)
    interpolateInto(result.player2, a.player2, b.player2, alpha, durationTicks)
    if glide > 0 then
        result.ball.x += b.ball.vx * glide
        result.ball.y += b.ball.vy * glide
        result.player.x += b.player.vx * glide
        result.player.y += b.player.vy * glide
        result.player2.x += b.player2.vx * glide
        result.player2.y += b.player2.vy * glide
    end
    local players = result.players
    local count = #b.players
    for i = 1, count do
        local out = players[i]
        if not out then
            out = { x = 0, y = 0 }
            players[i] = out
        end
        interpolateInto(out, a.players[i] or b.players[i], b.players[i], alpha, durationTicks)
        if glide > 0 then
            out.x += b.players[i].vx * glide
            out.y += b.players[i].vy * glide
        end
    end
    for i = count + 1, #players do
        players[i] = nil
    end

    local sourceGap = math.max(0, b.tick - a.tick)
    local status = self.status
    if not status then
        status = {}
        self.status = status
    end
    status.tick = self.cursor
    status.delayMs = self.delayTicks / RATE * 1000
    status.ageMs = age * 1000
    status.renderLagMs = math.max(0, estimated - self.cursor) / RATE * 1000
    status.renderFps = self.renderFps
    status.sourceRateHz = sourceGap > 0 and RATE / sourceGap or 0
    status.interpolation = "cubic-hermite"
    status.underflows = self.underflows
    status.rebuffers = self.rebuffers
    status.clockSteps = self.clockSteps
    status.frames = #self.frames
    status.sourceGapTicks = sourceGap
    return result, status
end

return SnapshotBuffer
