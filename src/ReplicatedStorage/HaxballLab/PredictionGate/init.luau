-- Decides how much of the locally predicted pose of the player's own disc may be drawn.
--
-- The prediction runs the local disc ahead of the server timeline (by about the round trip), while every
-- other disc and the ball are drawn on the buffered, interpolated timeline. Away from them that is exactly
-- what makes the controls feel instant. Close to them the two timelines disagree, and drawing both would
-- show the local disc overlapping a disc or the ball that, on the server, it has not reached yet.
--
-- So the drawn pose is a blend of the shared-timeline pose (what the game drew before prediction existed)
-- and the predicted pose, with a weight that is 0 or 1 at the extremes:
--   * contact: the weight falls to 0 as the disc, predicted or shared, nears the ball or any other disc;
--   * error:   the weight falls to 0 as the forecast stops matching the server (a style the client does
--              not know about, an opponent that changed direction, packet loss);
--   * a drawn overlap with anything snaps the weight to 0 on the spot.
-- The weight falls quickly and comes back slowly, so a doubtful moment never flickers between the two.
-- It never draws something worse than the shared timeline: at weight 0 the result is exactly that pose.
--
-- Pure arithmetic, no Roblox services: the match client and the tests share it.
local Gate = {}
Gate.__index = Gate

local DEFAULTS = {
	-- Gap between disc edges (logical units) at or below which only the shared timeline is drawn.
	contactNear = 6,
	-- Gap at or above which the prediction is trusted fully. Between the two the trust is linear.
	contactFar = 40,
	-- Reconciliation error (logical units) up to which the forecast is trusted fully, and from which not at all.
	errorTrusted = 1.5,
	errorDistrusted = 7,
	-- Seconds to lose all trust, and to win it all back.
	fallSeconds = 0.1,
	riseSeconds = 0.35,
}

function Gate.new(config)
	local self = setmetatable({ weight = 0, config = table.clone(DEFAULTS) }, Gate)
	if config then
		for key, value in pairs(config) do
			assert(DEFAULTS[key] ~= nil, "unknown PredictionGate option " .. tostring(key))
			self.config[key] = value
		end
	end
	assert(self.config.contactFar > self.config.contactNear, "contactFar must exceed contactNear")
	assert(self.config.errorDistrusted > self.config.errorTrusted, "errorDistrusted must exceed errorTrusted")
	return self
end

-- Forget everything: the next prediction starts from zero trust (a new round, a pause, a replay).
function Gate:reset()
	self.weight = 0
end

local function ramp(value, low, high)
	if value <= low then
		return 0
	elseif value >= high then
		return 1
	end
	return (value - low) / (high - low)
end

-- Smallest distance between the edges of a disc at (x, y) with `radius` and every entry of others[1..count]
-- (tables with x, y, radius). Negative means they overlap.
local function smallestGap(x, y, radius, others, count)
	local gap = math.huge
	for i = 1, count do
		local other = others[i]
		local dx, dy = other.x - x, other.y - y
		local edge = math.sqrt(dx * dx + dy * dy) - radius - other.radius
		if edge < gap then
			gap = edge
		end
	end
	return gap
end

-- predicted: where the local disc is according to the forecast; shared: where the shared timeline puts it.
-- others[1..count]: the ball and every other occupied disc as they are drawn (shared timeline).
-- errorUnits: distance between the last forecast and the server's answer for the same tick (nil = unknown).
-- Returns the pose to draw and the weight of the prediction in it (0..1).
function Gate:resolve(predictedX, predictedY, sharedX, sharedY, radius, others, count, errorUnits, dt)
	local config = self.config
	dt = math.max(0, dt or 0)

	-- Contact is judged on both poses: the predicted disc may have moved on from something the shared
	-- timeline still shows it touching, and drawing it apart from that would misrepresent the contact.
	local gap = math.min(
		smallestGap(predictedX, predictedY, radius, others, count),
		smallestGap(sharedX, sharedY, radius, others, count)
	)
	local contactTrust = ramp(gap, config.contactNear, config.contactFar)
	local errorTrust = 1
	if errorUnits ~= nil then
		errorTrust = 1 - ramp(errorUnits, config.errorTrusted, config.errorDistrusted)
	end
	local target = math.min(contactTrust, errorTrust)

	local weight = self.weight
	if target < weight then
		weight = math.max(target, weight - dt / config.fallSeconds)
	elseif target > weight then
		weight = math.min(target, weight + dt / config.riseSeconds)
	end

	local deltaX, deltaY = predictedX - sharedX, predictedY - sharedY
	local x = sharedX + deltaX * weight
	local y = sharedY + deltaY * weight

	-- Last line of defence: whatever the blend produced must not be drawn overlapping anything. Take the
	-- largest weight that does not overlap; the shared pose (weight 0) is a consistent timeline, so it is
	-- the floor and is never worse than what the game drew before prediction existed.
	if weight > 0 and smallestGap(x, y, radius, others, count) < 0 then
		local low, high = 0, weight
		for _ = 1, 6 do
			local middle = (low + high) * 0.5
			if smallestGap(sharedX + deltaX * middle, sharedY + deltaY * middle, radius, others, count) < 0 then
				high = middle
			else
				low = middle
			end
		end
		weight = low
		x = sharedX + deltaX * weight
		y = sharedY + deltaY * weight
	end

	self.weight = weight
	return x, y, weight
end

return Gate
