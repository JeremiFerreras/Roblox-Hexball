-- A goal judged worth showing: the match pauses, the HUD goes away, two black bars come in and the exact path of
-- the goal is played again before the kickoff. The judge's threshold is lowered so any goal qualifies.
local Scenario = { title = "Replay de gol: pausa, barras negras, HUD apagado y camino exacto" }

function Scenario.options(bundle)
	local key = "ServerScriptService/HaxballLab/MatchGoalQuality/init.luau"
	local source = assert(bundle.sources[key], "MatchGoalQuality source not found")
	local replaced
	source, replaced = string.gsub(source, "GoalQuality.HighlightScore = 30", "GoalQuality.HighlightScore = 0")
	assert(replaced == 1, "goal_replay: HighlightScore not found; update the scenario")
	bundle.sources[key] = source
	return {}
end

function Scenario.run(sim)
	local players = {}
	for index = 1, 4 do
		players[index] = sim:addPlayer("J" .. index, { viewport = { 1280, 720 } })
	end
	for index, client in ipairs(players) do
		sim:join(client, index % 2 == 1 and "red" or "blue", index > 2 and "lobby" or "play")
		client.bot = true
	end
	local watcher = players[1]

	local goalAt, pausedTicks, lastPhase = nil, 0, nil
	local nextShot = 0
	sim.onTick = function(match)
		local phase = match.match.phase
		local state = match.state
		if phase == "goalPause" then
			pausedTicks += 1
			goalAt = goalAt or sim.scheduler.now
		elseif phase == "playing" and not goalAt and sim.scheduler.now > 14 and sim.scheduler.now >= nextShot then
			-- Send the ball at the right-hand goal now and then until one goes in.
			nextShot = sim.scheduler.now + 1.2
			local ball = state.ball
			ball.x, ball.y, ball.vx, ball.vy = 300, 0, 7, 0
		end
		lastPhase = phase
	end

	sim:check("replay: a goal is scored", sim:waitUntil(120, function() return goalAt ~= nil end))
	local replayGui = nil
	-- Poll in small steps: the film is a few seconds long and the checks below look at its first moments.
	local seen = false
	for _ = 1, 160 do
		replayGui = sim:findGui(watcher, "SimpleSoccerReplay")
		if replayGui ~= nil and replayGui.Enabled then
			seen = true
			break
		end
		sim:run(0.05)
	end
	sim:check("replay: the film starts after the goal", seen)
	if not seen then
		return
	end
	sim:run(0.15)
	local hud = sim:findGui(watcher, "SimpleSoccerHUD")
	sim:check("replay: the HUD is off while it plays", hud ~= nil and hud.Enabled == false)
	local top, bottom = replayGui:FindFirstChild("TopBar"), replayGui:FindFirstChild("BottomBar")
	sim:check("replay: two black bars frame the picture", top ~= nil and bottom ~= nil
		and top.BackgroundColor3.R == 0 and top.BackgroundColor3.G == 0 and top.BackgroundColor3.B == 0 and top.Position.Y.Scale == 0
		and bottom.Position.Y.Scale > 0.8)
	local tag = bottom and bottom:FindFirstChild("ReplayTag")
	sim:check("replay: it says what it is", tag ~= nil and string.find(tag.Text, "Repetici", 1, true) ~= nil)
	local scorer = top and top:FindFirstChild("Scorer")
	sim:check("replay: it names the scorer", scorer ~= nil and string.find(scorer.Text, "Gol", 1, true) == 1, scorer and scorer.Text)
	sim:check("replay: a recording mark, progress line and slow-motion badge exist",
		replayGui:FindFirstChild("RecDot", true) ~= nil and replayGui:FindFirstChild("Progress", true) ~= nil
		and replayGui:FindFirstChild("SlowBadge", true) ~= nil)
	sim:screenshot(watcher, "01-replay-bars")
	local progress = replayGui:FindFirstChild("Progress", true)
	sim:check("replay: the progress line advances", progress ~= nil and progress.Size.X.Scale > 0 and progress.Size.X.Scale < 1,
		progress and tostring(progress.Size.X.Scale))
	sim:screenshot(watcher, "02-replay-later")
	local sawSlow = sim:waitUntil(12, function()
		local badge = replayGui:FindFirstChild("SlowBadge", true)
		return badge ~= nil and badge.Visible
	end)
	sim:check("replay: the slow-motion badge shows near the goal", sawSlow)
	sim:screenshot(watcher, "03-replay-slow")
	local ended = sim:waitUntil(20, function() return replayGui.Enabled == false end)
	sim:check("replay: it ends and the bars leave", ended)
	hud = sim:findGui(watcher, "SimpleSoccerHUD")
	sim:check("replay: the HUD comes back", hud ~= nil and hud.Enabled == true)
	local resumed = sim:waitUntil(10, function() return lastPhase == "kickoff" or lastPhase == "playing" end)
	sim:check("replay: the match goes on to the kickoff afterwards", resumed)
end

return Scenario
