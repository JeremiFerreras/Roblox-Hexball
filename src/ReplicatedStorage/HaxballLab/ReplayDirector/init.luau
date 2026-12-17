-- Goal replays: what to keep, which stretch to show and how to film it. Pure maths, no Roblox services, so the
-- server (how long to hold the match) and the client (what to draw) use the same numbers and tests can run it.
--
-- The server's goal judge says a goal deserves a replay and gives the tick window. Every client already receives
-- the authoritative state of the match, so each one keeps the last seconds of it (the Recorder) and, when the
-- order arrives, plays that exact path back: nothing extra travels on the network.
--
-- The clip always has a run-up (at least 2.5 s before the goal when it exists, at most 5 s) so the ball never
-- appears from nowhere. The film plays at normal speed, slows down for the last moments and eases out after.
local Director = {}

Director.TICK_RATE = 60
Director.MIN_LEAD = 150     -- ticks of run-up the clip tries to keep (2.5 s)
Director.MAX_LEAD = 300     -- ... and never exceeds (5 s)
Director.MIN_USABLE = 100   -- a recording with less run-up than this is not worth showing (1.7 s)
Director.POST = 70            -- ticks after the goal: the ball in the net and the whole goal effect
Director.SLOW_MAX = 45      -- the slow part never lasts more than this many clip ticks
Director.SLOW_SPEED = 0.6
Director.POST_SPEED = 0.9
Director.KICK_JUMP = 1.5    -- ball speed change in one tick that counts as a kick (a hard kick adds about 5)
Director.APPROACH_SLOW = 36 -- slow part when the goal came without a final kick (the ball just arrived)
Director.CAPACITY = 960     -- recorded ticks (16 s)
Director.MAX_PER_MATCH = 8  -- replays per match
Director.MIN_GAP = 900      -- ticks between two replays (15 s)
Director.EXTRA_HOLD = 15    -- the server keeps the match paused this long after the film ends

-- Which ticks to show for a goal: { startTick, endTick }.
function Director.clipTicks(window, goalTick)
	local from = window and window.fromTick or goalTick
	local start = math.min(from, goalTick - Director.MIN_LEAD)
	start = math.max(start, goalTick - Director.MAX_LEAD)
	return start, goalTick + Director.POST
end

-- Whether a replay may be shown now. history = { count = replays shown this match, lastTick = tick of the last one }.
function Director.mayReplay(history, goalTick)
	if history.count >= Director.MAX_PER_MATCH then
		return false
	end
	return history.lastTick == nil or goalTick - history.lastTick >= Director.MIN_GAP
end

-- Skip vote: the film is for everyone, so it is cut short only when most of the people watching ask for it.
-- Pure bookkeeping; the session feeds it the human members and acts when `vote` says the majority is reached.
local Skip = {}
Skip.__index = Skip
Director.SKIP_GRACE = 45 -- ticks the match stays paused after a skip, so every client can leave the film

function Director.newSkip()
	return setmetatable({ voted = {}, count = 0, done = false }, Skip)
end

-- voterIds: userIds of the humans in the match right now. Returns true the moment the majority is reached.
function Skip:vote(userId, voterIds)
	if self.done or self.voted[userId] then
		return false
	end
	local present = false
	for _, id in ipairs(voterIds) do
		if id == userId then present = true break end
	end
	if not present then
		return false
	end
	self.voted[userId] = true
	-- Count only people still in the match (someone may have left since voting).
	local count = 0
	for _, id in ipairs(voterIds) do
		if self.voted[id] then count += 1 end
	end
	self.count = count
	if count >= math.floor(#voterIds / 2) + 1 then
		self.done = true
		return true
	end
	return false
end

-- Longest the film can take, in ticks of real time. The server holds the match that long (plus a margin).
function Director.maxPlaybackTicks(startTick, goalTick, endTick)
	local pre = math.max(0, goalTick - startTick - Director.SLOW_MAX)
	return math.ceil(pre + Director.SLOW_MAX / Director.SLOW_SPEED + (endTick - goalTick) / Director.POST_SPEED)
end

-- Extra ticks the server must add to the goal pause so the replay fits.
function Director.holdTicks(startTick, goalTick, endTick)
	-- The film starts once the clip's last tick has arrived: POST ticks after the goal.
	return Director.POST + Director.maxPlaybackTicks(startTick, goalTick, endTick) + Director.EXTRA_HOLD
end

-- Recorder ---------------------------------------------------------------------------------------------------------

local Recorder = {}
Recorder.__index = Recorder

function Director.newRecorder(capacity)
	local self = setmetatable({ capacity = capacity or Director.CAPACITY, ring = {}, head = 0, count = 0 }, Recorder)
	return self
end

function Recorder:clear()
	self.head, self.count, self.matchId = 0, 0, nil
end

-- Keeps the poses of one authoritative snapshot (anything with tick, matchId, ball and players).
function Recorder:push(s)
	if type(s) ~= "table" or type(s.tick) ~= "number" or not s.ball or not s.players then
		return false
	end
	local last = self:_last()
	if last and (s.matchId ~= self.matchId or s.tick <= last.tick) then
		if s.matchId ~= self.matchId or s.tick < last.tick then
			self:clear()
		else
			return false -- the same tick again
		end
	end
	self.matchId = s.matchId
	self.head = self.head % self.capacity + 1
	local frame = self.ring[self.head]
	if not frame then
		frame = { p = {} }
		self.ring[self.head] = frame
	end
	frame.tick, frame.bx, frame.by = s.tick, s.ball.x, s.ball.y
	local p = frame.p
	local n = 0
	for slot, disc in ipairs(s.players) do
		p[slot * 2 - 1], p[slot * 2] = disc.x, disc.y
		n = slot
	end
	for i = n * 2 + 1, #p do
		p[i] = nil
	end
	frame.slots = n
	self.count = math.min(self.count + 1, self.capacity)
	return true
end

function Recorder:_last()
	return self.count > 0 and self.ring[self.head] or nil
end

function Recorder:lastTick()
	local last = self:_last()
	return last and last.tick or nil
end

-- Copies the frames from startTick to endTick (oldest first) so later recording cannot overwrite them.
-- Returns nil when what was recorded cannot make a coherent clip.
function Recorder:extract(startTick, goalTick, endTick)
	local frames = {}
	for i = 1, self.count do -- oldest to newest
		local frame = self.ring[(self.head - (self.count - i) - 1) % self.capacity + 1]
		if frame.tick >= startTick and frame.tick <= endTick then
			local copy = { tick = frame.tick, bx = frame.bx, by = frame.by, slots = frame.slots, p = table.clone(frame.p) }
			table.insert(frames, copy)
		end
	end
	if #frames < 2 then
		return nil
	end
	if frames[1].tick > goalTick - Director.MIN_USABLE or frames[#frames].tick < goalTick then
		return nil
	end
	return frames
end

-- Film plan ---------------------------------------------------------------------------------------------------------

-- Finds the last kick before the goal: the tick where the ball's velocity changes abruptly.
local function lastKickTick(frames, goalTick)
	local best
	for i = #frames, 3, -1 do
		local c = frames[i]
		if c.tick <= goalTick and c.tick >= goalTick - Director.SLOW_MAX then
			local a, b = frames[i - 2], frames[i - 1]
			local dt1, dt2 = b.tick - a.tick, c.tick - b.tick
			if dt1 > 0 and dt2 > 0 then
				local v1x, v1y = (b.bx - a.bx) / dt1, (b.by - a.by) / dt1
				local v2x, v2y = (c.bx - b.bx) / dt2, (c.by - b.by) / dt2
				local jump = math.sqrt((v2x - v1x) ^ 2 + (v2y - v1y) ^ 2)
				if jump >= Director.KICK_JUMP then
					best = b.tick
					-- keep walking back: the first tick of the same kick is the true contact
				elseif best then
					break
				end
			end
		end
	end
	return best
end

-- Describes the film: how clip ticks map to playback seconds and how the camera behaves.
function Director.plan(frames, startTick, goalTick, endTick)
	local mode = "approach"
	local kickTick = lastKickTick(frames, goalTick)
	local slowStart = goalTick - Director.APPROACH_SLOW
	if kickTick then
		mode = "shot"
		slowStart = math.max(goalTick - Director.SLOW_MAX, kickTick - 4)
	end
	slowStart = math.max(slowStart, frames[1].tick + 1)
	local first = frames[1].tick
	local segments = {
		{ from = first, to = slowStart, speed = 1 },
		{ from = slowStart, to = goalTick, speed = Director.SLOW_SPEED },
		{ from = goalTick, to = frames[#frames].tick, speed = Director.POST_SPEED },
	}
	local seconds = 0
	for _, segment in ipairs(segments) do
		segment.startSeconds = seconds
		seconds += math.max(0, segment.to - segment.from) / Director.TICK_RATE / segment.speed
		segment.endSeconds = seconds
	end
	return { mode = mode, kickTick = kickTick, slowStart = slowStart, goalTick = goalTick, segments = segments,
		duration = seconds, firstTick = first, lastTick = frames[#frames].tick }
end

-- Player -----------------------------------------------------------------------------------------------------------

local Player = {}
Player.__index = Player

function Director.newPlayer(frames, plan)
	return setmetatable({ frames = frames, plan = plan, time = 0, cursor = 1 }, Player)
end

function Player:done()
	return self.time >= self.plan.duration
end

function Player:advance(dt)
	self.time = math.min(self.plan.duration, self.time + math.max(0, dt))
end

-- Clip tick (fractional) shown at the current playback time.
function Player:tick()
	local plan = self.plan
	for _, segment in ipairs(plan.segments) do
		if self.time <= segment.endSeconds then
			local span = segment.endSeconds - segment.startSeconds
			local alpha = span > 0 and (self.time - segment.startSeconds) / span or 1
			return segment.from + (segment.to - segment.from) * math.clamp(alpha, 0, 1)
		end
	end
	return plan.lastTick
end

-- Playback speed right now (1 = normal, below 1 = slow motion).
function Player:speed()
	for _, segment in ipairs(self.plan.segments) do
		if self.time <= segment.endSeconds then
			return segment.speed
		end
	end
	return 1
end

-- How much of the film has played, 0 to 1.
function Player:progress()
	local duration = self.plan.duration
	return duration > 0 and math.clamp(self.time / duration, 0, 1) or 1
end

-- Fills out = { ball = {x,y}, players = { [slot] = {x,y} } } with the poses at the current time.
function Player:sample(out)
	local frames = self.frames
	local tick = self:tick()
	local i = self.cursor
	if i > #frames - 1 or frames[i].tick > tick then
		i = 1
	end
	while i < #frames - 1 and frames[i + 1].tick <= tick do
		i += 1
	end
	self.cursor = i
	local a, b = frames[i], frames[i + 1]
	local span = b.tick - a.tick
	local alpha = span > 0 and math.clamp((tick - a.tick) / span, 0, 1) or 0
	out.ball = out.ball or {}
	out.ball.x = a.bx + (b.bx - a.bx) * alpha
	out.ball.y = a.by + (b.by - a.by) * alpha
	out.players = out.players or {}
	local slots = math.max(a.slots, b.slots)
	for slot = 1, slots do
		local pose = out.players[slot]
		if not pose then
			pose = {}
			out.players[slot] = pose
		end
		local ax, ay = a.p[slot * 2 - 1], a.p[slot * 2]
		local bx, by = b.p[slot * 2 - 1], b.p[slot * 2]
		if ax and bx then
			pose.x, pose.y = ax + (bx - ax) * alpha, ay + (by - ay) * alpha
		else
			pose.x, pose.y = ax or bx, ay or by
		end
	end
	return out
end

local function easeOut(t)
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) ^ 3
end

-- Camera zoom at the current time (1 = the normal match view). A shot is announced with a quick punch-in on the
-- kick that then settles; a goal without a final kick gets a slow push-in towards the ball instead.
function Player:zoom()
	local plan = self.plan
	local tick = self:tick()
	local slowSeconds = plan.segments[2].startSeconds
	if plan.mode == "shot" and plan.kickTick then
		local kickSeconds = plan.segments[2].startSeconds
		local sinceKick = self.time - kickSeconds
		if sinceKick < 0 then
			return 1 + 0.06 * easeOut((self.time - (kickSeconds - 1.2)) / 1.2)
		end
		local punch = easeOut(sinceKick / 0.14)
		local settle = easeOut((sinceKick - 0.14) / 0.6)
		return 1.06 + 0.64 * punch - 0.22 * settle
	end
	local lead = 1.6
	local progress = (self.time - (slowSeconds - lead)) / (plan.segments[2].endSeconds - (slowSeconds - lead))
	local zoom = 1 + 0.5 * easeOut(progress)
	if tick > plan.goalTick then
		zoom -= 0.1 * easeOut((tick - plan.goalTick) / Director.POST)
	end
	return zoom
end

return Director
