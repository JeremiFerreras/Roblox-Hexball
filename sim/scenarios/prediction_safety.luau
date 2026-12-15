-- Whole-world prediction under pressure: eight people with pings from 20 to 300 ms, seven different
-- play styles (the server applies them; each client only knows its own), and one client that is told the WRONG
-- style on purpose. The harness measures local prediction safety and verifies that every client gets finite poses
-- for all seven remote discs from the same predicted physics timeline.
local Scenario = { title = "Predicción del mundo completo: 8 jugadores, pings de 20 a 300 ms y estilos distintos" }

local PLAYERS = {
	-- name, one-way delay ms, jitter ms, loss, server style, style the client believes (nil = the real one)
	{ "P020", 10, 2, 0, "equilibrado" },
	{ "P060", 30, 5, 0, "conductor" },
	{ "P100", 50, 8, 0, "rematador" },
	{ "P140", 70, 12, 0, "firme" },
	{ "P180", 90, 15, 0.01, "distribuidor" },
	{ "P240", 120, 30, 0.02, "recuperador" },
	{ "P300", 150, 40, 0.03, "defensor" },
	{ "WRNG", 40, 6, 0, "firme", "equilibrado" },
}

local function mirrorShopRemote(sim, client)
	local remotes = client.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
	if remotes:FindFirstChild("Shop") then
		return remotes:FindFirstChild("Shop")
	end
	local copy = sim.system.create(client, "RemoteEvent", "Shop")
	copy.Parent = remotes
	client.paths[sim.system.fullName(copy)] = copy
	sim.server.paths[sim.system.fullName(copy)] = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
		:WaitForChild("Remotes"):WaitForChild("Shop")
	return copy
end

function Scenario.run(sim)
	local store = sim.server.service("DataStoreService"):GetDataStore("SimpleSoccerWallet_v1")
	local clients = {}
	for index, spec in ipairs(PLAYERS) do
		local userId = 7000 + index
		-- The saved record is what the real game reads when the person connects.
		store:UpdateAsync("player:" .. userId, function()
			return { balance = 0, styleOwned = { spec[5] }, styleEquipped = spec[5] }
		end)
		local client = sim:addPlayer(spec[1], {
			userId = userId,
			network = { delay = spec[2], jitter = spec[3], loss = spec[4] },
		})
		client.shopRemote = mirrorShopRemote(sim, client)
		clients[index] = client
	end
	sim:check("styles: every wallet loads", sim:waitUntil(15, function()
		for _, client in ipairs(clients) do
			if client.serverPlayer:GetAttribute("SimpleSoccerMoneyReady") ~= true then
				return false
			end
		end
		return true
	end))
	sim:run(2)
	for index, spec in ipairs(PLAYERS) do
		if spec[6] then
			-- The client is told a style the server does not apply: the forecast cannot match the server.
			sim:fireOn(clients[index].shopRemote, "OnClientEvent", "styles", spec[6], true, "")
		end
	end
	sim:run(0.5)
	for index, client in ipairs(clients) do
		sim:join(client, index % 2 == 1 and "red" or "blue")
		client.bot = true
	end
	sim:run(60)

	-- A stall of the state stream on one client (1.2 s late, then back to normal): the forecast must not keep
	-- running ahead of a frozen world, and the recovery must not draw anything overlapping.
	local stalled = clients[4]
	local link = sim.network.links[stalled]
	local normal = link.delay
	link.delay = 1.2
	sim:run(1.5)
	link.delay = normal
	sim:run(8)

	-- The kill switch: with PredictionEnabled = false the disc is drawn on the shared timeline only.
	local lab = clients[1].service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
	local before = #clients[1].pred.frames
	lab:SetAttribute("PredictionEnabled", false)
	sim:run(4)
	sim:check("prediction: PredictionEnabled = false stops drawing the prediction",
		#clients[1].pred.frames == before, tostring(#clients[1].pred.frames - before) .. " frames after")
	lab:SetAttribute("PredictionEnabled", true)
	sim:run(10)
	sim:check("prediction: and turning it back on resumes it", #clients[1].pred.frames > before)
	local allRemotePredicted, remoteDetails = true, {}
	for index, client in ipairs(clients) do
		local pred = client.pred or {}
		local complete = (pred.remoteFrames or 0) > 0 and (pred.remoteSlots or 0) >= 7
			and (pred.invalidRemoteFrames or 0) == 0
		allRemotePredicted = allRemotePredicted and complete
		remoteDetails[#remoteDetails + 1] = string.format("%s:%d/%d", client.name,
			pred.remoteSlots or 0, pred.remoteFrames or 0)
	end
	sim:check("prediction: every client forecasts seven finite remote disc poses",
		allRemotePredicted, table.concat(remoteDetails, ", "))
	sim:check("physics: the match advances", sim.stats.kicks > 0)
end

return Scenario
