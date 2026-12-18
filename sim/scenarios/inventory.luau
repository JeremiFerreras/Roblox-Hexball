-- Inventario (mochila), pestaña "Efectos de gol" de la tienda y el comando /goalfx.
local Scenario = { title = "Inventario, tienda de efectos y /goalfx" }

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
	local beto = sim:addPlayer("zeozatoyt")
	mirror(sim, beto)
	sim:run(5)
	local cards = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
		:WaitForChild("Cards")
	sim:fireOn(cards, "OnServerEvent", beto.serverPlayer, "state")
	sim:run(0.5)
	sim:screenshot(beto, "01-dock")
	sim:check("inventory: the button sits next to the room list", sim:findGui(beto, "InventoryButton") ~= nil)
	sim:check("inventory: it opens", sim:tap(beto, "InventoryButton"))
	sim:run(0.6)
	sim:check("inventory: the panel exists", sim:findGui(beto, "Window") ~= nil)
	sim:screenshot(beto, "02-goalfx")
	sim:tap(beto, "Tab_cosmetics")
	sim:run(0.4)
	sim:screenshot(beto, "03-cosmeticos")
	sim:tap(beto, "Close")
	sim:run(0.3)

	sim:fireOn(beto.serverPlayer, "Chatted", "/goalfx")
	sim:run(1)
	sim:screenshot(beto, "04-goalfx-sube")
	sim:run(4.5)
	sim:screenshot(beto, "05-goalfx-carta")
	local saved = store:GetAsync("player:" .. beto.userId)
	sim:check("goalfx: the command keeps one real card", saved ~= nil and #(saved.fxOwned or {}) == 1)
end

return Scenario
