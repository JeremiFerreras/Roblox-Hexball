local Director = require("../../src/ReplicatedStorage/HaxballLab/ReplayDirector")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

local function snapshot(tick, bx, by, matchId)
	return { tick = tick, matchId = matchId or 1, ball = { x = bx, y = by },
		players = { { x = tick * 0.1, y = 5 }, { x = -tick * 0.1, y = -5 } } }
end

-- A play: the ball rolls slowly, then a shot at tick 1000 flies into the goal at tick 1040.
local function record(recorder, fromTick, toTick, shotTick)
	local x, vx = 0, 0.5
	for tick = fromTick, toTick do
		if tick == shotTick then
			vx = 6
		end
		x += vx
		recorder:push(snapshot(tick, x, 0))
	end
end

-- Clip window -----------------------------------------------------------------------------------------------------
do
	local start, finish = Director.clipTicks({ fromTick = 900 }, 1040)
	check("a short attack still gets the minimum run-up", start == 1040 - Director.MIN_LEAD and finish == 1040 + Director.POST)
	check("the run-up of a short attack is at most 2.5 s", Director.MIN_LEAD <= 150)
	check("replays are limited per match and spaced out",
		Director.mayReplay({ count = 0 }, 1000) and not Director.mayReplay({ count = Director.MAX_PER_MATCH }, 99999)
		and not Director.mayReplay({ count = 1, lastTick = 1000 }, 1000 + Director.MIN_GAP - 1)
		and Director.mayReplay({ count = 1, lastTick = 1000 }, 1000 + Director.MIN_GAP))
	start = Director.clipTicks({ fromTick = 100 }, 1040)
	check("a long attack is cut to the maximum", start == 1040 - Director.MAX_LEAD)
	start = Director.clipTicks({ fromTick = 800 }, 1040)
	check("a normal attack keeps its own start", start == 800)
end

-- Recorder --------------------------------------------------------------------------------------------------------
do
	local recorder = Director.newRecorder(300)
	record(recorder, 1, 400, 380)
	check("the ring keeps only its capacity", recorder.count == 300 and recorder:lastTick() == 400)
	local frames = recorder:extract(200, 350, 400)
	check("extract returns the frames of the window in order", frames ~= nil and frames[1].tick == 200
		and frames[#frames].tick == 400 and frames[2].tick == 201)
	check("extract copies: later recording does not change it", (function()
		local before = frames[1].bx
		record(recorder, 401, 700, 0)
		return frames[1].bx == before
	end)())
	check("not enough run-up is refused", recorder:extract(340, 400, 460) == nil)
	check("a clip that misses the goal moment is refused", recorder:extract(560, 750, 900) == nil)
	check("the same tick twice is ignored", recorder:push(snapshot(700, 1, 1)) == false)
	recorder:push(snapshot(5, 0, 0, 2))
	check("a new match clears the recording", recorder.count == 1)
end

-- Film plan --------------------------------------------------------------------------------------------------------
do
	local recorder = Director.newRecorder()
	record(recorder, 1, 1115, 1000)
	local start, finish = Director.clipTicks({ fromTick = 800 }, 1040)
	local frames = recorder:extract(start, 1040, finish)
	check("frames cover the clip", frames ~= nil and frames[1].tick == 800 and frames[#frames].tick == finish)
	local plan = Director.plan(frames, start, 1040, finish)
	check("a final kick makes it a shot film", plan.mode == "shot" and plan.kickTick == 999)
	check("the slow part starts just before the kick", plan.slowStart == 995)
	local maxTicks = Director.maxPlaybackTicks(start, 1040, finish)
	check("the film fits the time the server holds", plan.duration * 60 <= maxTicks)
	check("the film is short but not tiny", plan.duration > 2.5 and plan.duration < 8)

	local player = Director.newPlayer(frames, plan)
	local out = {}
	player:sample(out)
	check("it starts at the first recorded tick", math.abs(player:tick() - frames[1].tick) < 1e-6
		and #out.players == 2)
	local zoomStart = player:zoom()
	-- walk to the kick
	local sawSlow = false
	local last = player:tick()
	local zoomAtKick, bestZoom = 0, 0
	while not player:done() do
		player:advance(1 / 60)
		local t = player:tick()
		local step = t - last
		if t > plan.slowStart + 5 and t < plan.goalTick - 5 and step < 0.8 then
			sawSlow = true
		end
		last = t
		bestZoom = math.max(bestZoom, player:zoom())
	end
	check("playback slows down near the goal", sawSlow)
	check("the shot punches the camera in", bestZoom > 1.5 and zoomStart < 1.1)
	check("the film ends on the last frame", math.abs(player:tick() - plan.lastTick) < 1e-6)
	player:sample(out)
	check("the last pose is the ball in the net", out.ball.x > 0)
	check("progress ends at one", player:progress() == 1)
	local again = Director.newPlayer(frames, plan)
	check("progress starts at zero and the first stretch is at normal speed", again:progress() == 0 and again:speed() == 1)
	again:advance(plan.segments[2].startSeconds + 0.05)
	check("the final stretch is slow motion", again:speed() < 1 and again:progress() > 0 and again:progress() < 1)
end

-- A goal with no final kick: a push-in instead of a punch
do
	local recorder = Director.newRecorder()
	local x = 0
	for tick = 1, 1115 do
		x += 0.8
		recorder:push(snapshot(tick, x, 0))
	end
	local start, finish = Director.clipTicks({ fromTick = 800 }, 1040)
	local frames = recorder:extract(start, 1040, finish)
	local plan = Director.plan(frames, start, 1040, finish)
	check("no kick means the approach film", plan.mode == "approach" and plan.kickTick == nil)
	local player = Director.newPlayer(frames, plan)
	local peak, jump = 0, 0
	local previous = player:zoom()
	while not player:done() do
		player:advance(1 / 60)
		local z = player:zoom()
		peak = math.max(peak, z)
		jump = math.max(jump, math.abs(z - previous))
		previous = z
	end
	check("the push-in grows smoothly", peak > 1.35 and peak < 1.6 and jump < 0.05)
end

-- Skip vote ---------------------------------------------------------------------------------------------------------
do
	local skip = Director.newSkip()
	check("one of four is not a majority", skip:vote(1, { 1, 2, 3, 4 }) == false)
	check("the same person voting twice counts once", skip:vote(1, { 1, 2, 3, 4 }) == false and skip.count == 1)
	check("two of four is not a majority", skip:vote(2, { 1, 2, 3, 4 }) == false)
	check("three of four skips", skip:vote(3, { 1, 2, 3, 4 }) == true)
	check("once decided it never fires again", skip:vote(4, { 1, 2, 3, 4 }) == false)
	local alone = Director.newSkip()
	check("a lone player decides by himself", alone:vote(7, { 7 }) == true)
	local stranger = Director.newSkip()
	check("someone not in the match cannot vote", stranger:vote(9, { 1, 2 }) == false and stranger.count == 0)
	local left = Director.newSkip()
	left:vote(1, { 1, 2, 3 })
	check("votes of people who left do not count", left:vote(2, { 2, 3 }) == false and left:vote(3, { 2, 3 }) == true)
end

print(string.format("PASS: replay director, %d checks", passed))
