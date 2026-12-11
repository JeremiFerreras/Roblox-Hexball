-- Phase 7 head start: the wallet when the DataStore misbehaves, and the one-time refund of retired cosmetics.
-- Real server code on the emulated DataStore; nothing in the game changes.
local Scenario = { title = "Billetera: fallos temporales del DataStore y reembolso de retirados" }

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
	local function ready(client)
		return sim:waitUntil(15, function()
			return client.serverPlayer:GetAttribute("SimpleSoccerMoneyReady") == true
		end)
	end

	-- 1. A read that fails once is retried and the saved balance still arrives.
	store:UpdateAsync("player:5001", function()
		return { balance = 700, owned = {}, recentTransactions = {} }
	end)
	local realGet, readFailures = store.GetAsync, 0
	store.GetAsync = function(self, key)
		if readFailures < 1 then
			readFailures += 1
			error("simulated read failure")
		end
		return realGet(self, key)
	end
	local reader = sim:addPlayer("Lector", { userId = 5001 })
	local loaded = ready(reader)
	store.GetAsync = realGet
	sim:check("recovery: a failed read is retried and the saved balance loads",
		loaded and readFailures == 1 and reader.serverPlayer:GetAttribute("SimpleSoccerMoney") == 700,
		tostring(reader.serverPlayer:GetAttribute("SimpleSoccerMoney")))

	-- 2. Writes that fail twice keep the session balance and reach the store once, without duplicates.
	local admin = sim:addPlayer("zeozatoyt", { userId = 5003 })
	mirrorShopRemote(sim, admin)
	local player = admin.serverPlayer
	ready(admin)
	local realUpdate, writeFailures = store.UpdateAsync, 0
	store.UpdateAsync = function(self, key, transform)
		if writeFailures < 2 then
			writeFailures += 1
			error("simulated write failure")
		end
		return realUpdate(self, key, transform)
	end
	sim:fireOn(player, "Chatted", "/mn 1000")
	sim:run(0.5)
	sim:check("recovery: while the store fails the session balance is already available",
		player:GetAttribute("SimpleSoccerMoney") == 1000, tostring(player:GetAttribute("SimpleSoccerMoney")))
	sim:fireOn(shop, "OnServerEvent", player, "buy", "headband")
	sim:run(0.5)
	sim:check("recovery: a purchase made during the failure is applied in the session",
		player:GetAttribute("SimpleSoccerMoney") == 600 and player:GetAttribute("SimpleSoccerOwned") == "headband")
	sim:run(10)
	store.UpdateAsync = realUpdate
	local saved = store:GetAsync("player:5003")
	sim:check("recovery: after the failures the store holds the exact balance, with no loss or duplicate",
		writeFailures == 2 and type(saved) == "table" and saved.balance == 600
			and type(saved.owned) == "table" and #saved.owned == 1 and saved.owned[1] == "headband",
		type(saved) == "table" and tostring(saved.balance) or tostring(saved))
	sim:check("recovery: the session balance still equals the stored one", player:GetAttribute("SimpleSoccerMoney") == 600)

	-- 3. Cosmetics that left the shop are refunded once and removed.
	store:UpdateAsync("player:5002", function()
		return { balance = 100, owned = { "shades", "mustache" }, recentTransactions = {} }
	end)
	local refunded = sim:addPlayer("Reembolso", { userId = 5002 })
	ready(refunded)
	sim:run(4)
	local data = store:GetAsync("player:5002")
	sim:check("refund: retired cosmetics return their price once",
		refunded.serverPlayer:GetAttribute("SimpleSoccerMoney") == 1600 and type(data) == "table" and data.balance == 1600,
		tostring(refunded.serverPlayer:GetAttribute("SimpleSoccerMoney")))
	sim:check("refund: the retired items are gone from the stored list",
		type(data) == "table" and table.find(data.owned or {}, "shades") == nil and table.find(data.owned or {}, "mustache") == nil)
	sim:check("refund: each refund is recorded as a transaction",
		type(data) == "table" and table.find(data.recentTransactions or {}, "retire-shades") ~= nil
			and table.find(data.recentTransactions or {}, "retire-mustache") ~= nil)

	-- Coming back must not refund again.
	sim:removePlayer(refunded)
	sim:run(0.3)
	local second = sim:addPlayer("Reembolso", { userId = 5002 })
	ready(second)
	sim:run(3)
	local after = store:GetAsync("player:5002")
	sim:check("refund: coming back does not refund a second time",
		second.serverPlayer:GetAttribute("SimpleSoccerMoney") == 1600 and type(after) == "table" and after.balance == 1600)
end

return Scenario
