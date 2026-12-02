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
		local lobby = sim:findGui(watcher, "SimpleSoccerLobby")
		local hud = sim:findGui(watcher, "SimpleSoccerHUD")
		sim:check("visual: the intermission shows the lobby and hides the scoreboard",
			lobby ~= nil and lobby.Enabled and hud ~= nil and not hud.Enabled)
		local mvp = sim:findGui(watcher, "MatchMVPBoard")
		sim:check("visual: MVP board is mounted inside the intermission lobby",
			mvp ~= nil and lobby ~= nil and mvp.Parent == lobby and mvp.Visible)
		local visibleRanks = 0
		if mvp then
			for index = 1, 8 do
				local row = mvp:FindFirstChild("Rank_" .. tostring(index))
				if row and row.Visible then visibleRanks += 1 end
			end
		end
		sim:check("visual: MVP table displays all four match positions", visibleRanks == 4,
			"visible ranks: " .. tostring(visibleRanks))
		if mvp then
			local x, y, width, height = sim.layout.rect(mvp)
			sim:check("visual: MVP board fits inside the desktop screen",
				x >= 0 and y >= 0 and x + width <= watcher.viewport.X and y + height <= watcher.viewport.Y,
				string.format("rect %.1f, %.1f, %.1f × %.1f", x, y, width, height))
			local plaques = {}
			for _, name in ipairs({ "RedLobbyPlaque", "BlueLobbyPlaque" }) do
				local plaque = sim:findGui(watcher, name)
				if plaque then table.insert(plaques, plaque) end
			end
			local clearOfPlaques = true
			for _, plaque in ipairs(plaques) do
				local px, py, pw, ph = sim.layout.rect(plaque)
				if not (x + width <= px or px + pw <= x or y + height <= py or py + ph <= y) then
					clearOfPlaques = false
				end
			end
			sim:check("visual: MVP board does not cover the team plaques", clearOfPlaques)
			sim:check("visual: four-player MVP board stays compact", height <= 200,
				string.format("height %.1f", height))
			sim:check("visual: MVP board stays on the side opposite the practice court",
				x + width < watcher.viewport.X * 0.45)
		end
		local ball = sim:findGui(watcher, "Ball")
		if ball then
			sim:check("visual: no ball during the intermission", ball.Visible == false)
		end
		local again = sim:waitUntil(20, function()
			return restartedAt ~= nil
		end)
		sim:check("rules: a new match starts after the intermission", again)
		if again then
			local length = restartedAt - finishedAt
			sim:metric("rules", "intermission length", length, "s")
			sim:check("rules: the intermission lasts what the profile says",
				math.abs(length - RULES.restartSeconds) < 0.1, string.format("%.2f s", length))
			sim:metric("rules", "largest movement during the intermission", moved, "units")
			sim:check("physics: players can move during the intermission", moved > 20, string.format("%.1f", moved))
			sim:check("rules: the new match starts 0-0",
				sim.match.state.score.red == 0 and sim.match.state.score.blue == 0)
			sim:run(1.5)
			sim:screenshot(watcher, "02-nuevo-partido")
			sim:check("visual: the scoreboard returns after the intermission", hud.Enabled and not lobby.Enabled)
		end
		-- A second match, to catch state left over from the first.
		finishedAt, restartedAt = nil, nil
		local second = sim:waitUntil(150, function()
			return sim.stats.finished >= 2
		end)
		sim:check("rules: a second match also finishes", second)
		sim:run(2)
		sim:screenshot(watcher, "03-segundo-final")
	end
end

return Scenario
