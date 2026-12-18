-- Cartas de gol: barra del lobby, compra, apertura y carta gratis, con el remoto y la billetera reales.
local Scenario = { title = "Cartas de gol: compra, sorteo en el servidor y apertura" }

-- El remoto lo crea el servidor al arrancar; el simulador arma cada cliente desde el lugar guardado.
local function mirror(sim, client)
	local remotes = client.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
	if not remotes:FindFirstChild("Cards") then
		local copy = sim.system.create(client, "RemoteEvent", "Cards")
		copy.Parent = remotes
		client.paths[sim.system.fullName(copy)] = copy
		sim.server.paths[sim.system.fullName(copy)] = sim.server.service("ReplicatedStorage")
			:WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes"):WaitForChild("Cards")
	end
end

function Scenario.run(sim)
	local store = sim.server.service("DataStoreService"):GetDataStore("SimpleSoccerWallet_v1")
	local ana = sim:addPlayer("Ana")
	mirror(sim, ana)
	sim:run(5)
	local server = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
		:WaitForChild("Cards")
	sim:fireOn(server, "OnServerEvent", ana.serverPlayer, "state")
	sim:run(0.5)
	local widget = sim:findGui(ana, "CardProgress")
	sim:check("cards: the lobby shows the progress bar", widget ~= nil)
	sim:screenshot(ana, "01-lobby")
	sim:check("cards: the widget opens the panel", sim:tap(ana, "CardProgress"))
	sim:run(0.5)
	local buy = sim:findGui(ana, "Buy")
	sim:check("cards: without money it says how much is missing", buy ~= nil and string.find(buy.Text, "faltan") ~= nil)
	sim:screenshot(ana, "02-panel")
	sim:tap(ana, "Close")

	-- Con saldo: se compra, se abre sola la carta y se equipa.
	local beto = sim:addPlayer("zeozatoyt")
	mirror(sim, beto)
	sim:run(5)
	sim:fireOn(beto.serverPlayer, "Chatted", "/mn 1000")
	sim:run(1)
	sim:fireOn(server, "OnServerEvent", beto.serverPlayer, "state")
	sim:run(0.5)
	sim:tap(beto, "CardProgress")
	sim:run(0.5)
	sim:check("cards: buying", sim:tap(beto, "Buy"))
	sim:run(0.5)
	sim:screenshot(beto, "03a-sube")
	sim:run(1)
	sim:screenshot(beto, "03b-tension")
	sim:run(1.25)
	sim:screenshot(beto, "03c-giro")
	sim:run(2.5)
	sim:screenshot(beto, "03-carta")
	local saved = store:GetAsync("player:" .. beto.userId)
	sim:check("cards: 750 charged and one effect stored together", saved.balance == 250 and #saved.fxOwned == 1,
		string.format("%s %s", tostring(saved.balance), tostring(saved.fxOwned and #saved.fxOwned)))
	sim:check("cards: equip from the card", sim:tap(beto, "Wear"))
	sim:run(1)
	saved = store:GetAsync("player:" .. beto.userId)
	sim:check("cards: the effect stays equipped and seen", saved.fxEquipped == saved.fxOwned[1] and saved.cardUnseen == "")
	sim:fireOn(server, "OnServerEvent", beto.serverPlayer, "buy")
	sim:run(1)
	sim:check("cards: no money, no card", #store:GetAsync("player:" .. beto.userId).fxOwned == 1)

	-- En partida: el gol lleva el efecto equipado y la cuarta partida completa regala otra carta.
	local key = "player:" .. beto.userId
	-- El rival llega con 3 de 4: esta partida le da la carta gratis.
	store:UpdateAsync("player:5001", function()
		return { balance = 0, recentTransactions = {}, cardProgress = 3 }
	end)
	local rival = sim:addPlayer("Rival", { userId = 5001 })
	mirror(sim, rival)
	sim:run(3)
	-- Solo cuenta quien estaba desde el saque inicial: el rival entra primero.
	sim:join(rival, "blue", "play")
	sim:join(beto, "red", "play")
	sim:check("cards: both on the pitch", sim:waitUntil(30, function()
		local humans = 0
		for _, p in ipairs(sim.match and sim.match.state.players or {}) do
			humans += p.ownerUserId ~= nil and 1 or 0
		end
		return humans == 2
	end))
	sim:run(1)
	local match = sim.match
	match.match.phase, match.match.kickoffTeam, match.match.remainingTicks = "playing", nil, 0
	local scorer
	for _, p in ipairs(match.state.players) do
		if p.ownerUserId == beto.userId then
			scorer = p
		end
	end
	match.match.lastTouch = { playerId = scorer.id, team = "red", tick = 1, kind = "kick" }
	local ball = match.state.ball
	ball.x, ball.y, ball.vx, ball.vy = 340, 0, 7, 0
	sim:check("cards: the goal counts", sim:waitUntil(5, function() return match.match.phase == "goalPause" end))
	sim:run(0.5)
	local stadium = sim:findGui(beto, "SimpleSoccerStadium2D")
	sim:screenshot(beto, "04-gol")
	sim:check("cards: the scorer's effect is the one drawn",
		stadium ~= nil and stadium:FindFirstChild("GoalRing", true) == nil)
	sim:check("cards: the kickoff follows", sim:waitUntil(20, function() return match.match.phase == "kickoff" end))
	match.match.phase, match.match.kickoffTeam = "playing", nil
	match.elapsedTicks = 60 * 60 * 20
	sim:check("cards: the match finishes", sim:waitUntil(30, function() return match.match.phase == "finished" end))
	sim:run(2)
	local free = store:GetAsync("player:5001")
	sim:check("cards: the fourth match gives a free card", free.cardProgress == 0 and free.fxOwned ~= nil
		and #free.fxOwned == 1 and (free.cardUnseen == free.fxOwned[1] or free.cardUnseen == ""),
		string.format("%s %s %s", tostring(free.cardProgress), tostring(free.fxOwned and #free.fxOwned), tostring(free.cardUnseen)))
end

return Scenario
