-- Phase 7 head start: the real wallet and shop on the server, through the real remote and the emulated
-- DataStore. Nothing here changes the game; it only checks that purchases are safe.
local Scenario = { title = "Billetera y tienda: compra, doble cobro, fondos, equipar y guardado" }

local function owned(player)
	local text = player:GetAttribute("SimpleSoccerOwned")
	return type(text) == "string" and text or ""
end

-- The server creates the Shop remote when it starts and Roblox replicates it. The simulator builds each
-- client from the saved place, so the scenario adds the same remote to the client it talks to.
local function mirrorShopRemote(sim, client)
	local remotes = client.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
	if remotes:FindFirstChild("Shop") then
		return
	end
	local copy = sim.system.create(client, "RemoteEvent", "Shop")
	copy.Parent = remotes
	client.paths[sim.system.fullName(copy)] = copy
	-- Client messages travel up by path, so the server's own runtime-made remote must be findable too.
	sim.server.paths[sim.system.fullName(copy)] = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
		:WaitForChild("Remotes"):WaitForChild("Shop")
end

function Scenario.run(sim)
	local lab = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
	local shop = lab:WaitForChild("Remotes"):WaitForChild("Shop")
	local store = sim.server.service("DataStoreService"):GetDataStore("SimpleSoccerWallet_v1")

	local admin = sim:addPlayer("zeozatoyt")
	local player = admin.serverPlayer
	mirrorShopRemote(sim, admin)
	sim:check("wallet: the wallet loads for a signed-in player",
		sim:waitUntil(10, function() return player:GetAttribute("SimpleSoccerMoneyReady") == true end))
	sim:check("wallet: a new wallet starts at zero with nothing owned",
		player:GetAttribute("SimpleSoccerMoney") == 0 and owned(player) == "")

	local function ask(action, id)
		sim:fireOn(shop, "OnServerEvent", player, action, id)
		sim:run(0.35) -- longer than the server's purchase cooldown
	end

	-- A purchase with no money is refused and changes nothing.
	ask("buy", "headband")
	sim:check("shop: buying without funds is refused", player:GetAttribute("SimpleSoccerMoney") == 0 and owned(player) == "")

	sim:fireOn(player, "Chatted", "/mn 1500")
	sim:run(0.5)
	sim:check("wallet: the admin grant adds exactly the amount", player:GetAttribute("SimpleSoccerMoney") == 1500,
		tostring(player:GetAttribute("SimpleSoccerMoney")))

	ask("buy", "headband")
	sim:check("shop: an affordable item is bought at its price and worn",
		player:GetAttribute("SimpleSoccerMoney") == 1100 and owned(player) == "headband"
			and player:GetAttribute("SimpleSoccerCosmetic") == "headband",
		tostring(player:GetAttribute("SimpleSoccerMoney")) .. " / " .. owned(player))

	ask("buy", "headband")
	ask("buy", "headband")
	sim:check("shop: repeating a purchase never charges twice", player:GetAttribute("SimpleSoccerMoney") == 1100
		and owned(player) == "headband")

	ask("buy", "crown")
	sim:check("shop: an item above the balance is refused", player:GetAttribute("SimpleSoccerMoney") == 1100
		and owned(player) == "headband")

	ask("buy", "not_real")
	ask("buy", nil)
	sim:check("shop: unknown ids change nothing", player:GetAttribute("SimpleSoccerMoney") == 1100
		and owned(player) == "headband")

	ask("equip", "santa")
	sim:check("shop: equipping something not owned is refused", player:GetAttribute("SimpleSoccerCosmetic") == "headband")
	ask("equip", "")
	sim:check("shop: equipping nothing removes the cosmetic", player:GetAttribute("SimpleSoccerCosmetic") == "")
	ask("equip", "headband")
	sim:check("shop: an owned cosmetic can be worn again", player:GetAttribute("SimpleSoccerCosmetic") == "headband")

	-- The queued changes reach the store.
	sim:run(3)
	local saved = store:GetAsync("player:" .. tostring(admin.userId))
	sim:check("wallet: the balance and the cosmetic are saved", type(saved) == "table" and saved.balance == 1100
		and type(saved.owned) == "table" and table.find(saved.owned, "headband") ~= nil and saved.equipped == "headband",
		type(saved) == "table" and tostring(saved.balance) or tostring(saved))

	-- The same person connecting again finds the same wallet.
	sim:removePlayer(admin)
	sim:run(0.3)
	local again = sim:addPlayer("zeozatoyt", { userId = admin.userId })
	mirrorShopRemote(sim, again)
	sim:check("wallet: coming back shows the same balance and cosmetic",
		sim:waitUntil(10, function() return again.serverPlayer:GetAttribute("SimpleSoccerMoneyReady") == true end)
			and again.serverPlayer:GetAttribute("SimpleSoccerMoney") == 1100 and owned(again.serverPlayer) == "headband")
end

return Scenario
