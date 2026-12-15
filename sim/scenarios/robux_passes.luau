-- Phase 7: cosmetics bought with Robux, and the wallet when a purchase meets a disconnection, a failing
-- service or another server. Real server code; MarketplaceService and DataStore are emulated.
local Scenario = { title = "Compras con Robux (solo cosméticos) y billetera resistente" }

local HEADBAND, SPROUT, CROWN, SANTA, CAP, CONE = 2109384600, 2111201584, 2109558472, 2109522512, 2107801580,
	2108875389

-- The server creates the Shop remote when it starts and Roblox replicates it. The simulator builds each
-- client from the saved place, so the scenario adds the same remote to the client it talks to.
local function mirrorShopRemote(sim, client)
	-- Known to the simulated network on the server side too, so what the shop sends arrives.
	local created = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("Remotes")
		:WaitForChild("Shop")
	sim.server.paths[sim.system.fullName(created)] = created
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
	local server = sim.server
	local lab = server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
	local shop = lab:WaitForChild("Remotes"):WaitForChild("Shop")
	local market = server.service("MarketplaceService")
	local store = server.service("DataStoreService"):GetDataStore("SimpleSoccerWallet_v1")
	server.passes = { ["7001:" .. HEADBAND] = "owned" }

	local function enter(name, config)
		local client = sim:addPlayer(name, config)
		mirrorShopRemote(sim, client)
		sim:waitUntil(20, function()
			return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
		end)
		sim:run(2)
		return client
	end
	local function owns(client, id)
		local text = client.serverPlayer:GetAttribute("SimpleSoccerOwned") or ""
		return table.find(string.split(text, ","), id) ~= nil
	end
	local function money(client)
		return client.serverPlayer:GetAttribute("SimpleSoccerMoney")
	end
	local function saved(userId)
		return store:GetAsync("player:" .. userId) or {}
	end
	local function finished(client, passId)
		sim:fireOn(market, "PromptGamePassPurchaseFinished", client.serverPlayer, passId, true)
	end

	local ana = enter("Ana", { userId = 7001 })
	sim:check("passes: a pass bought before is delivered on entering", owns(ana, "headband") and money(ana) == 0
		and ana.serverPlayer:GetAttribute("SimpleSoccerCosmetic") == "")
	sim:check("shop: early startup replies do not force-build the lazy 1,300-instance window",
		sim:findGui(ana, "SimpleSoccerShop") == nil)

	-- The shop, with buttons.
	sim:tap(ana, ana.menu.shopButton)
	sim:run(1)
	local shopGui = sim:findGui(ana, "SimpleSoccerShop")
	sim:check("shop: first open builds and enables the deferred window",
		shopGui ~= nil and shopGui.Enabled)
	local row = sim:findGui(ana, "Row_sprout")
	sim:tap(ana, row:FindFirstChild("Hit"))
	sim:run(1)
	local previewNotice = sim:findGui(ana, "Notice")
	sim:check("shop: cosmetic preview stays available",
		previewNotice ~= nil and previewNotice.Text == "",
		previewNotice and previewNotice.Text or "missing preview notice")
	local robux = sim:findGui(ana, "RobuxButton")
	sim:screenshot(ana, "01-tienda-robux")
	sim:check("shop: a cosmetic not owned shows its Robux price", robux.Visible and string.find(robux.Text, "25") ~= nil,
		robux.Text)
	sim:tap(ana, "RobuxButton")
	sim:run(0.5)
	local prompt = ana.prompts and ana.prompts[1]
	sim:check("shop: pressing it opens Roblox's purchase window for that pass",
		prompt ~= nil and prompt.passId == SPROUT)

	-- The purchase signal alone proves nothing.
	finished(ana, CROWN)
	sim:run(40)
	sim:check("passes: a purchase signal without ownership gives nothing", not owns(ana, "crown"))
	server.passes["7001:" .. CROWN] = "trial"
	finished(ana, CROWN)
	sim:run(40)
	sim:check("passes: a free trial gives nothing for good", not owns(ana, "crown"))

	server.passes["7001:" .. SANTA] = "owned"
	finished(ana, SANTA)
	finished(ana, SANTA)
	sim:run(3)
	local data = saved(7001)
	local copies = 0
	for _, id in ipairs(data.owned or {}) do
		copies += id == "santa" and 1 or 0
	end
	sim:check("passes: a real purchase is delivered once, worn and saved, without touching the money",
		owns(ana, "santa") and ana.serverPlayer:GetAttribute("SimpleSoccerCosmetic") == "santa" and copies == 1
			and money(ana) == 0, tostring(copies))

	-- Disconnection in the middle of a purchase.
	server.passes["7001:" .. CAP] = "owned"
	finished(ana, CAP)
	sim:removePlayer(ana)
	sim:run(1)
	local back = enter("Ana", { userId = 7001 })
	sim:check("passes: a purchase cut by a disconnection arrives on return", owns(back, "cap"))

	-- The Marketplace is down while someone enters; "check my purchases" recovers it.
	server.passes["7002:" .. CONE] = "owned"
	server.passFails = 10000
	local beto = enter("Beto", { userId = 7002 })
	sim:run(30)
	sim:check("passes: nothing is given while Roblox cannot be asked", not owns(beto, "cone"))
	server.passFails = 0
	sim:tap(beto, beto.menu.shopButton)
	sim:run(1)
	sim:tap(beto, "Tab_passes")
	sim:run(1)
	sim:screenshot(beto, "02-revisar-compras")
	sim:tap(beto, "RestoreButton")
	sim:run(4)
	sim:check("passes: REVISAR MIS COMPRAS recovers it", owns(beto, "cone"))

	-- Coming back after changes made by another server: the stored wallet wins.
	sim:removePlayer(back)
	sim:run(1)
	store:UpdateAsync("player:7001", function(previous)
		previous.balance = 5000
		return previous
	end)
	local again = enter("Ana", { userId = 7001 })
	sim:check("wallet: coming back reads what another server saved", money(again) == 5000, tostring(money(again)))

	-- The money was spent elsewhere in the meantime: the purchase neither charges nor delivers.
	store:UpdateAsync("player:7001", function(previous)
		previous.balance = 100
		return previous
	end)
	sim:fireOn(shop, "OnServerEvent", again.serverPlayer, "buy", "beanie")
	sim:run(3)
	data = saved(7001)
	sim:check("wallet: money spent elsewhere cannot be spent twice", data.balance == 100
		and table.find(data.owned, "beanie") == nil and money(again) == 100 and not owns(again, "beanie"),
		tostring(data.balance) .. " / " .. tostring(money(again)))

	-- The store cannot be read at all: nothing is spent until it can.
	store:UpdateAsync("player:7003", function()
		return { balance = 900, owned = { "headband" }, recentTransactions = {} }
	end)
	local realGet = store.GetAsync
	store.GetAsync = function(self, key)
		if key == "player:7003" then
			error("simulated read outage")
		end
		return realGet(self, key)
	end
	local caro = enter("Caro", { userId = 7003 })
	sim:run(12)
	sim:fireOn(shop, "OnServerEvent", caro.serverPlayer, "buy", "sprout")
	sim:run(1)
	sim:check("wallet: with the store unreadable nothing is bought", not owns(caro, "sprout"))
	store.GetAsync = realGet
	sim:run(20)
	sim:check("wallet: once it reads again the saved wallet returns", money(caro) == 900 and owns(caro, "headband"),
		tostring(money(caro)))

	-- The server reports the outage; here it was meant to happen, so exactly that warning is taken out.
	local reported = 0
	for index = #server.warnings, 1, -1 do
		if string.find(server.warnings[index].message, "wallet load failed for 7003", 1, true) then
			table.remove(server.warnings, index)
			reported += 1
		end
	end
	sim:check("wallet: the outage is reported by the server", reported == 1, tostring(reported))

	local phone = enter("Dani", { userId = 7004, viewport = { 844, 390 }, touch = true, inset = 58 })
	sim:tap(phone, phone.menu.shopButton)
	sim:run(1)
	sim:screenshot(phone, "03-movil-tienda")
	local button = sim:findGui(phone, "RobuxButton")
	local _, _, _, height = sim.layout.rect(button)
	sim:check("shop: on a phone the Robux button is big enough to touch", button.Visible and height >= 28,
		string.format("%.1f", height))
end

return Scenario
