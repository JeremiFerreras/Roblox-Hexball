-- Frame probe: tells, for every slow frame, how much of it was this client's scripts (and which section) and
-- how much happened outside them (rendering, the engine, the server sharing the machine in Studio).
-- Off by default; the client toggles it with F8. While it is off, begin/mark/note do nothing.
local Probe = {}
Probe.__index = Probe

Probe.SPIKE_FRAME_SECONDS = 1 / 30 -- a frame this long is a visible hitch
Probe.SPIKE_SCRIPT_SECONDS = 0.008 -- scripts alone this long are a problem too
Probe.REPORT_SECONDS = 5
Probe.NOTE_WINDOW = 0.6 -- events this recent are listed with a spike
Probe.MIN_SECTION_MS = 0.3
Probe.MAX_NOTES = 24

function Probe.new(clock, output)
    return setmetatable({
        clock = clock or os.clock,
        output = output or print,
        enabled = false,
        sections = {},
        order = {},
        notes = {},
        frames = {},
        spikes = 0,
        lastSpikeAt = -math.huge,
        previousScriptSeconds = 0,
        windowStartedAt = 0,
        open = false,
        frameStart = 0,
        mark_ = 0,
    }, Probe)
end

function Probe:setEnabled(on)
    on = on == true
    if self.enabled == on then
        return
    end
    self.enabled = on
    table.clear(self.frames)
    table.clear(self.notes)
    self.spikes = 0
    self.open = false
    self.previousScriptSeconds = 0
    self.windowStartedAt = self.clock()
    self.output(on and "[FrameProbe] ON: slow frames will be listed with their breakdown (F8 to stop)"
        or "[FrameProbe] OFF")
end

function Probe:isEnabled()
    return self.enabled
end

-- Marks something that may explain a spike (a kick, a goal, a replay starting...).
function Probe:note(tag)
    if not self.enabled then
        return
    end
    local notes = self.notes
    notes[#notes + 1] = { tag = tag, at = self.clock() }
    if #notes > Probe.MAX_NOTES then
        table.remove(notes, 1)
    end
end

function Probe:begin(dt)
    if not self.enabled then
        return
    end
    if self.open then
        self:finish()
    end
    local now = self.clock()
    self.open = true
    self.dt = dt
    self.frameStart, self.mark_ = now, now
    for name in pairs(self.sections) do
        self.sections[name] = 0
    end
end

-- Charges the time since the previous mark to `name`.
function Probe:mark(name)
    if not self.open then
        return
    end
    local now = self.clock()
    local sections = self.sections
    if sections[name] == nil then
        self.order[#self.order + 1] = name
        sections[name] = 0
    end
    sections[name] += now - self.mark_
    self.mark_ = now
end

local function percentile(sorted, fraction)
    if #sorted == 0 then
        return 0
    end
    return sorted[math.clamp(math.ceil(#sorted * fraction), 1, #sorted)]
end

function Probe:finish()
    if not self.open then
        return
    end
    self.open = false
    local scriptSeconds = self.mark_ - self.frameStart
    local dt = self.dt
    local now = self.mark_
    -- What the previous frame's scripts did not account for: the engine, rendering, other scripts.
    local outsideSeconds = math.max(0, dt - self.previousScriptSeconds)
    self.previousScriptSeconds = scriptSeconds
    self.frames[#self.frames + 1] = { dt = dt, script = scriptSeconds }

    local spike = dt >= Probe.SPIKE_FRAME_SECONDS or scriptSeconds >= Probe.SPIKE_SCRIPT_SECONDS
    if spike then
        self.spikes += 1
        if now - self.lastSpikeAt >= 0.2 then
            self.lastSpikeAt = now
            self.output(self:describe(dt, scriptSeconds, outsideSeconds, now))
        end
    end
    if now - self.windowStartedAt >= Probe.REPORT_SECONDS then
        self.output(self:summary(now))
        table.clear(self.frames)
        self.spikes = 0
        self.windowStartedAt = now
    end
end

function Probe:describe(dt, scriptSeconds, outsideSeconds, now)
    local parts = {}
    for _, name in ipairs(self.order) do
        local ms = (self.sections[name] or 0) * 1000
        if ms >= Probe.MIN_SECTION_MS then
            parts[#parts + 1] = { name = name, ms = ms }
        end
    end
    table.sort(parts, function(a, b)
        return a.ms > b.ms
    end)
    local text = {}
    for index = 1, math.min(5, #parts) do
        text[index] = string.format("%s %.1f", parts[index].name, parts[index].ms)
    end
    local recent = {}
    for _, note in ipairs(self.notes) do
        if now - note.at <= Probe.NOTE_WINDOW then
            recent[#recent + 1] = string.format("%s(-%dms)", note.tag, math.floor((now - note.at) * 1000))
        end
    end
    local verdict = scriptSeconds >= dt * 0.6 and "SCRIPTS" or "OUTSIDE SCRIPTS (render/engine/server)"
    return string.format("[FrameProbe] frame %.1f ms | scripts %.1f ms | outside previous frame's scripts %.1f ms -> %s | %s | events: %s",
        dt * 1000, scriptSeconds * 1000, outsideSeconds * 1000, verdict,
        #text > 0 and table.concat(text, ", ") or "no section over 0.3 ms",
        #recent > 0 and table.concat(recent, " ") or "none")
end

function Probe:summary(now)
    local frames = self.frames
    local count = #frames
    if count == 0 then
        return "[FrameProbe] no frames in the last window"
    end
    local dts, scriptSum, dtSum, worst = {}, 0, 0, 0
    for index, frame in ipairs(frames) do
        dts[index] = frame.dt
        scriptSum += frame.script
        dtSum += frame.dt
        worst = math.max(worst, frame.dt)
    end
    table.sort(dts)
    return string.format("[FrameProbe] %.0f fps | frame avg %.1f p95 %.1f max %.1f ms | scripts avg %.2f ms | slow frames %d/%d",
        count / math.max(1e-6, dtSum), dtSum / count * 1000, percentile(dts, 0.95) * 1000, worst * 1000,
        scriptSum / count * 1000, self.spikes, count)
end

return Probe
