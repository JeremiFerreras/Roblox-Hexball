-- Complete matches with the rules shortened: goals, golden goal, final result, lobby
-- intermission and the next match. Only the numbers in Profile.MatchRules change.
local Scenario = { title = "Ciclo completo: partidos, intermedio y reinicio (reglas acortadas)" }

local RULES = { timeLimitSeconds = 35, overtimeSeconds = 10, mercyLead = 2, restartSeconds = 8 }

function Scenario.options(bundle)
	local key = "ReplicatedStorage/HaxballLab/StadiumReference2D/init.luau"
	local source = assert(bundle.sources[key], "StadiumReference2D source not found")
	for name, value in pairs(RULES) do
		local replaced
		source, replaced = string.gsub(source, name .. " = %d+", name .. " = " .. value)
		assert(replaced == 1, "match_cycle: Profile.MatchRules." .. name .. " not found; update the scenario")
	end
	bundle.sources[key] = source
	return {}
end

function Scenario.run(sim)
	local players = {}
	for index, team in ipairs({ "red", "blue", "red", "blue" }) do
		players[index] = sim:addPlayer("J" .. index, { viewport = { 1280, 720 } })
	end
	for index, client in ipairs(players) do
		sim:join(client, index % 2 == 1 and "red" or "blue", index > 2 and "lobby" or "play")
		client.bot = true
	end
	local watcher = players[1]

	local finishedAt, startPositions, lobbyShot, restartedAt
	local moved = 0
	sim.onTick = function(match)
		local phase = match.match.phase
		if phase == "finished" then
			local ball = match.state.ball
			sim:check("rules: the ball is out of play during the intermission",
				ball.enabled == false and ball.vx == 0 and ball.vy == 0, "enabled " .. tostring(ball.enabled))
		end
		if phase == "finished" and not finishedAt then
			finishedAt = sim.scheduler.now
			startPositions = {}
			for slot, p in ipairs(match.state.players) do
				startPositions[slot] = { p.x, p.y }
			end
		elseif phase == "finished" and startPositions then
			for slot, p in ipairs(match.state.players) do
				if p.enabled ~= false then
					moved = math.max(moved, math.abs(p.x - startPositions[slot][1]) + math.abs(p.y - startPositions[slot][2]))
				end
			end
		elseif phase ~= "finished" and finishedAt and not restartedAt then
			restartedAt = sim.scheduler.now
		end
	end

	local reached = sim:waitUntil(150, function()
		return finishedAt ~= nil
	end)
	sim:check("rules: a match reaches its final result", reached)
	if reached then
		sim:run(3)
		sim:screenshot(watcher, "01-intermedio")
		sim:record("intermedio", watcher, 3, 15)
		local mvp = sim:findGui(watcher, "MatchMVPBoard")
		sim:check("visual: MVP board is visible in the result screen", mvp ~= nil and mvp.Visible)
		local visibleRanks = 0
		if mvp then
			for index = 1, 8 do
				local row = mvp:FindFirstChild("Row_" .. tostring(index), true)
				if row and row.Visible then visibleRanks += 1 end
			end
		end
		sim:check("visual: MVP table displays all four match positions", visibleRanks == 4,
			"visible ranks: " .. tostring(visibleRanks))
		local resultLabel = mvp and mvp:FindFirstChild("MatchResult")
		sim:check("visual: the result card shows the final score", resultLabel ~= nil and resultLabel.Text ~= "",
			resultLabel and resultLabel.Text or "no label")
		if mvp then
			local x, y, width, height = sim.layout.rect(mvp)
			sim:check("visual: MVP board fits inside the desktop screen",
				x >= 0 and y >= 0 and x + width <= watcher.viewport.X and y + height <= watcher.viewport.Y,
				string.format("rect %.1f, %.1f, %.1f × %.1f", x, y, width, height))
		end
		local matchHud = sim:findGui(watcher, "SimpleSoccerHUD")
		sim:check("visual: the match HUD is hidden during the intermission",
			matchHud ~= nil and matchHud.Enabled == false)
		local lobbyView = sim:findGui(watcher, "LobbyRoomView")
		local practiceBall = lobbyView and lobbyView:FindFirstChild("Ball", true)
		sim:check("visual: the shared waiting room keeps its practice ball visible",
			practiceBall ~= nil and practiceBall.Visible == true)
		-- The waiting room has its own ball on its own pitch; the match pitch must not show one.
		local matchBallShown = false
		for _, inst in ipairs(watcher.playerGui:GetDescendants()) do
			if inst.Name == "Ball" and sim:isShown(inst) then
				local node, inMatchPitch = inst, false
				while node ~= nil do
					if node.Name == "SimpleSoccerStadium2D" then inMatchPitch = true break end
					node = node.Parent
				end
				matchBallShown = matchBallShown or inMatchPitch
			end
		end
		sim:check("visual: no ball on the match pitch during the intermission", not matchBallShown)

		-- The Hub replaces the old 2D lobby: humans are sent back to the Hub menu after the result.
		local backInHub = sim:waitUntil(20, function()
			return watcher.menu ~= nil and sim.system.record(watcher.menu.gui).destroyed ~= true
		end)
		sim:check("flow: humans return to the Hub menu after the result", backInHub)
		sim:screenshot(watcher, "02-regreso-al-hub")
		-- The menu lobby must really be entered (not thrown out by a stale server reply): its room is sized by the
		-- camera, so it fills the view and our own disc is drawn in it a moment later.
		local lobbyRoom
		local lobbyWorks = sim:waitUntil(6, function()
			lobbyRoom = sim:findGui(watcher, "LobbyRoom")
			return lobbyRoom ~= nil and lobbyRoom.Size.X.Offset ~= 800
		end)
		sim:check("flow: the menu lobby opens after the match (room sized by its camera)", lobbyWorks)
		sim:screenshot(watcher, "02b-lobby-del-menu")
		sim:check("physics: players can move during the result screen", moved > 20, string.format("%.1f", moved))

		-- A second match, to catch state left over from the first: everybody queues again.
		finishedAt, restartedAt = nil, nil
		local finishedBefore = sim.stats.finished
		-- Nobody plays until the whole side is back in: a goal scored while the rest are still joining
		-- would look like a score left over from the first match.
		for _, client in ipairs(players) do
			client.bot = false
		end
		for index, client in ipairs(players) do
			client.joined = false
			sim:join(client, index % 2 == 1 and "red" or "blue", "play")
			-- Looked at as soon as the match exists: the server's own bots play while the rest join.
			if index == 1 then
				sim:check("rules: the new match starts 0-0",
					sim.match.state.score.red == 0 and sim.match.state.score.blue == 0,
					string.format("%d-%d", sim.match.state.score.red, sim.match.state.score.blue))
			end
		end
		for _, client in ipairs(players) do
			client.bot = true
		end
		local second = sim:waitUntil(150, function()
			return sim.stats.finished > finishedBefore
		end)
		sim:check("rules: a second match also finishes", second)
		sim:run(2)
		sim:screenshot(watcher, "03-segundo-final")
	end
end

return Scenario
