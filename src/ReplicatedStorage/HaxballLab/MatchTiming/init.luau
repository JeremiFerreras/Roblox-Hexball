-- Match clock and end-of-match rules. Pure functions (no Roblox APIs): the server decides the
-- result with `evaluate`, the HUD only formats what `clock` describes, and CI tests both.
--
-- Rules (see StadiumReference2D.MatchRules):
--   * Regular time is a fixed limit (4:00). The clock only runs once the kickoff has been taken.
--   * Lead of `mercyLead` goals or more (5-0) ends the match at once: win for the leader.
--   * At the limit the leader wins. If tied: golden goal for `overtimeSeconds` (first goal wins),
--     and if nobody scores in that extra time (40 s) the match ends in a draw.
local MatchTiming = {}

local TICK_RATE = 60

-- spec: Profile.MatchRules (seconds). Returns the tick-based config used by the server.
function MatchTiming.config(spec)
	assert(type(spec) == "table", "match rules are required")
	local function whole(value)
		assert(type(value) == "number" and value == value and value >= 0, "match rule must be a nonnegative number")
		return math.floor(value * TICK_RATE + 0.5)
	end
	return {
		timeLimitTicks = whole(spec.timeLimitSeconds),
		overtimeTicks = whole(spec.overtimeSeconds),
		restartTicks = whole(spec.restartSeconds),
		mercyLead = spec.mercyLead or 0,
	}
end

-- Decision for the current score/time. Returns:
--   { finished = false, overtime = bool }
--   { finished = true, winner = "red"|"blue"|nil, reason = "mercy"|"time"|"draw" }
function MatchTiming.evaluate(score, elapsedTicks, config)
	local lead = score.red - score.blue
	local leader = lead > 0 and "red" or lead < 0 and "blue" or nil
	if config.mercyLead > 0 and math.abs(lead) >= config.mercyLead then
		return { finished = true, winner = leader, reason = "mercy" }
	end
	if config.timeLimitTicks > 0 and elapsedTicks >= config.timeLimitTicks then
		if leader then
			return { finished = true, winner = leader, reason = "time" }
		end
		if elapsedTicks >= config.timeLimitTicks + config.overtimeTicks then
			return { finished = true, winner = nil, reason = "draw" }
		end
		return { finished = false, overtime = true }
	end
	return { finished = false, overtime = false }
end

function MatchTiming.format(seconds)
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- HUD description. mode: "regular" | "warning" (last 30 s) | "overtime" | "final".
-- `main` is the highlighted part and `suffix` the soft part beside it ("2:15" + "/ 4:30").
function MatchTiming.clock(elapsedTicks, phase, score, config)
	local limit = config.timeLimitTicks
	if limit <= 0 then
		return { mode = "regular", overtime = false, main = MatchTiming.format(elapsedTicks / TICK_RATE), suffix = "" }
	end
	local limitText = "/ " .. MatchTiming.format(limit / TICK_RATE)
	if phase == "finished" then
		return {
			mode = "final",
			overtime = elapsedTicks > limit,
			main = MatchTiming.format(math.min(elapsedTicks, limit) / TICK_RATE),
			suffix = limitText,
		}
	end
	if elapsedTicks >= limit and score.red == score.blue then
		local remaining = math.max(0, config.overtimeTicks - (elapsedTicks - limit))
		return {
			mode = "overtime",
			overtime = true,
			main = "GOL DE ORO",
			suffix = MatchTiming.format(math.ceil(remaining / TICK_RATE)),
		}
	end
	local warning = limit - elapsedTicks <= 30 * TICK_RATE
	return {
		mode = warning and "warning" or "regular",
		overtime = false,
		main = MatchTiming.format(math.min(elapsedTicks, limit) / TICK_RATE),
		suffix = limitText,
	}
end

return MatchTiming
