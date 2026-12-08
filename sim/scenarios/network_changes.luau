-- A connection and a server that change during play: ping up and down, two server hitches, and a
-- player who stays in the menu and must receive no match traffic.
local Scenario = { title = "Red cambiante: sube y baja el ping, tirones del servidor" }

function Scenario.options()
	return {
		network = { delay = 40, jitter = 10, loss = 0.01 },
		-- The hitches themselves cannot be hidden; the limits cover them and nothing more.
		smoothness = { frozenPct = 1.5, jumpPct = 0.2, delayP95Ms = 90, ballErrorP95 = 1 },
	}
end

function Scenario.run(sim)
	local players = {}
	for index = 1, 4 do
		players[index] = sim:addPlayer("J" .. index)
	end
	local watcher = sim:addPlayer("Menu")
	for index, client in ipairs(players) do
		sim:join(client, index % 2 == 1 and "red" or "blue")
		client.bot = true
	end
	local function all(delay)
		for _, client in ipairs(players) do
			sim:setPing(client, delay)
		end
	end
	sim:run(10)
	all(120)
	sim:run(10)
	sim:screenshot(players[1], "01-ping-alto")
	all(40)
	sim:run(10)
	sim:stallServer(0.3)
	sim:run(8)
	sim:stallServer(0.3)
	sim:run(8)
	sim:screenshot(players[1], "02-tras-tirones")
	local judged = players[1].smooth.frames
	sim:check("smoothness: the changing network was actually measured", judged >= 600, judged .. " frames")
	local meter = sim.network.links[watcher].meter.down.StateStream
	sim:check("network: a player in the menu receives no match state", meter == nil,
		meter and (meter.messages .. " packets") or "")
end

return Scenario
