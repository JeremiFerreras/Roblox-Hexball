-- 2 v 2 over a poor mobile connection: delay, jitter and packet loss.
local Scenario = { title = "Red mala: 120 ms por sentido, ±60 ms, 8 % de pérdida" }

function Scenario.options()
	return {
		network = { delay = 120, jitter = 60, loss = 0.08 },
		smoothness = { frozenPct = 0.6, delayP95Ms = 100 },
	}
end

function Scenario.run(sim)
	local players = {}
	for index = 1, 4 do
		players[index] = sim:addPlayer("J" .. index)
	end
	for index, client in ipairs(players) do
		sim:join(client, index % 2 == 1 and "red" or "blue")
		client.bot = true
	end
	local before = players[1].decoded or 0
	sim:run(45)
	sim:screenshot(players[1], "01-partido")
	local rate = ((players[1].decoded or 0) - before) / 45
	sim:metric("network", "state packets per second received", rate, "Hz")
	sim:check("network: the state stream keeps arriving despite the loss", rate > 48, string.format("%.1f Hz", rate))
	sim:check("physics: the match advances", sim.stats.kicks > 0)
end

return Scenario
