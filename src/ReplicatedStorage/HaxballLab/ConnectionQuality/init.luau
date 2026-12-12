-- Connection quality for the Tab panel: Buena / Inestable / Mala from the round trip to the server.
-- Pure (colours are { r, g, b } lists), so the thresholds can be tested. Ping is the smoothed round trip in ms; jitter is how much it varies
-- (p95 minus the median of the recent samples), which is what makes a connection "unstable" while the average
-- still looks fine.
local ConnectionQuality = {}

ConnectionQuality.Levels = {
	good = { id = "good", label = "BUENA", detail = "Conexión estable", color = { 98, 214, 122 } },
	unstable = { id = "unstable", label = "INESTABLE", detail = "La conexión varía y puede afectar la partida", color = { 240, 196, 76 } },
	bad = { id = "bad", label = "MALA", detail = "Conexión deficiente", color = { 232, 98, 86 } },
}

-- good: ping < UNSTABLE_PING and jitter < UNSTABLE_JITTER; bad: ping >= BAD_PING or jitter >= BAD_JITTER.
ConnectionQuality.UNSTABLE_PING = 120
ConnectionQuality.UNSTABLE_JITTER = 45
ConnectionQuality.BAD_PING = 220
ConnectionQuality.BAD_JITTER = 120
ConnectionQuality.MIN_SAMPLES = 5

local function finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Level id ("good" | "unstable" | "bad"), or nil while there is no measurement yet.
function ConnectionQuality.classify(pingMs, jitterMs)
	if not finite(pingMs) or pingMs < 0 then
		return nil
	end
	local jitter = finite(jitterMs) and math.max(0, jitterMs) or 0
	if pingMs >= ConnectionQuality.BAD_PING or jitter >= ConnectionQuality.BAD_JITTER then
		return "bad"
	end
	if pingMs >= ConnectionQuality.UNSTABLE_PING or jitter >= ConnectionQuality.UNSTABLE_JITTER then
		return "unstable"
	end
	return "good"
end

-- Jitter from one NetMetrics sample summary ({ count, p50, p95 }); 0 with too few samples to say.
function ConnectionQuality.jitterOf(summary)
	if type(summary) ~= "table" or (summary.count or 0) < ConnectionQuality.MIN_SAMPLES
		or not finite(summary.p50) or not finite(summary.p95) then
		return 0
	end
	return math.max(0, summary.p95 - summary.p50)
end

-- Everything the panel draws: { level, label, detail, color, pingMs, jitterMs }. A missing ping gives level nil.
function ConnectionQuality.describe(pingMs, summary)
	local jitter = ConnectionQuality.jitterOf(summary)
	local id = ConnectionQuality.classify(pingMs, jitter)
	local level = id and ConnectionQuality.Levels[id]
	return {
		level = id,
		label = level and level.label or "MIDIENDO...",
		detail = level and level.detail or "Esperando datos del servidor",
		color = level and level.color or { 170, 180, 166 },
		pingMs = finite(pingMs) and math.floor(pingMs + 0.5) or nil,
		jitterMs = math.floor(jitter + 0.5),
	}
end

return ConnectionQuality
