-- Estilos: permanent play styles through the real shop remote and the emulated DataStore.
-- Purchases are server-checked, switching is free, the choice is saved, and nobody else can read it.
local Scenario = { title = "Estilos: compra, cambio gratis, guardado y privacidad" }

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
	sim:check("styles: the wallet loads",
		sim:waitUntil(10, function() return player:GetAttribute("SimpleSoccerMoneyReady") == true end))

	local function ask(action, id)
		sim:fireOn(shop, "OnServerEvent", player, action, id)
		sim:run(0.35)
	end
	local function money() return player:GetAttribute("SimpleSoccerMoney") end
	local function savedRecord()
		sim:run(3)
		return store:GetAsync("player:" .. tostring(admin.userId))
	end
	local function leaks(word)
		for name, value in pairs(player:GetAttributes()) do
			if string.find(string.lower(tostring(name) .. "=" .. tostring(value)), word, 1, true) then
				return true
			end
		end
		return false
	end

	ask("buystyle", "firme")
	sim:check("styles: buying without money is refused", money() == 0)

	sim:fireOn(player, "Chatted", "/mn 1000")
	sim:run(0.5)
	sim:check("styles: admin grant", money() == 1000, tostring(money()))

	ask("buystyle", "conductor")
	sim:check("styles: a style above the balance is refused", money() == 1000)

	ask("buystyle", "firme")
	sim:check("styles: an affordable style is charged once", money() == 500, tostring(money()))
	ask("buystyle", "firme")
	ask("buystyle", "firme")
	sim:check("styles: repeating the purchase never charges twice", money() == 500)

	ask("buystyle", "equilibrado")
	ask("buystyle", "nope")
	ask("buystyle", nil)
	sim:check("styles: the free default and unknown ids change nothing", money() == 500)

	ask("equipstyle", "rematador")
	local record = savedRecord()
	sim:check("styles: equipping one you do not own changes nothing",
		type(record) == "table" and record.styleEquipped == "firme")

	ask("equipstyle", "equilibrado")
	ask("equipstyle", "firme")
	ask("equipstyle", "equilibrado")
	sim:check("styles: switching is free", money() == 500)

	sim:check("styles: no replicated attribute reveals the style",
		not leaks("firme") and not leaks("equilibrado") and not leaks("style"))

	record = savedRecord()
	sim:check("styles: ownership and the worn style are saved",
		type(record) == "table" and type(record.styleOwned) == "table" and table.find(record.styleOwned, "firme") ~= nil
			and record.styleEquipped == "equilibrado" and record.balance == 500)

	ask("equipstyle", "firme")
	sim:run(3)
	sim:removePlayer(admin)
	sim:run(0.3)
	local again = sim:addPlayer("zeozatoyt", { userId = admin.userId })
	mirrorShopRemote(sim, again)
	sim:check("styles: coming back keeps money",
		sim:waitUntil(10, function() return again.serverPlayer:GetAttribute("SimpleSoccerMoneyReady") == true end)
			and again.serverPlayer:GetAttribute("SimpleSoccerMoney") == 500)
	local after = store:GetAsync("player:" .. tostring(admin.userId))
	sim:check("styles: the saved style survives a new session",
		type(after) == "table" and after.styleEquipped == "firme" and table.find(after.styleOwned, "firme") ~= nil)

	-- The shop's Estilos tab, through the real client UI.
	sim:waitUntil(20, function()
		return again.menu ~= nil and sim:findGui(again, "SimpleSoccerBoot") == nil
	end)
	sim:run(2)
	sim:tap(again, again.menu.shopButton)
	sim:run(1)
	sim:tap(again, "Tab_styles")
	sim:run(0.6)
	local function actionText(id)
		local row = sim:findGui(again, "Style_" .. id)
		local action = row and row:FindFirstChild("Action", true)
		return action and action.Text or "missing"
	end
	sim:screenshot(again, "01-tienda-estilos")
	sim:check("styles ui: the worn style says Equipado, owned ones Equipar, others show their price",
		actionText("firme") == "Equipado" and actionText("equilibrado") == "Equipar",
		actionText("firme") .. " / " .. actionText("equilibrado"))
	sim:check("styles ui: prices are shown", actionText("conductor") == "$1,500" or actionText("conductor") == "$1500",
		actionText("conductor"))
	-- Hovering a style grows its card, its icon and its button.
	local hoverRow = sim:findGui(again, "Style_rematador")
	sim:fireOn(hoverRow:FindFirstChild("Hit"), "MouseEnter", 0, 0)
	sim:run(0.5)
	local cardScale = hoverRow:FindFirstChild("Card"):FindFirstChildOfClass("UIScale")
	local tileScale = hoverRow:FindFirstChild("Badge", true):FindFirstChildOfClass("UIScale")
	local buttonScale = hoverRow:FindFirstChild("Action", true):FindFirstChildOfClass("UIScale")
	sim:screenshot(again, "02-estilo-hover")
	sim:check("styles ui: hovering grows the card, the icon and the buy button",
		cardScale.Scale > 1.02 and tileScale.Scale > 1.15 and buttonScale.Scale > 1.04,
		string.format("%.2f %.2f %.2f", cardScale.Scale, tileScale.Scale, buttonScale.Scale))
	sim:fireOn(hoverRow:FindFirstChild("Hit"), "MouseLeave", 0, 0)
	sim:run(0.5)
	sim:check("styles ui: leaving returns them to normal size", cardScale.Scale < 1.005 and tileScale.Scale < 1.005,
		string.format("%.3f %.3f", cardScale.Scale, tileScale.Scale))
	local row = sim:findGui(again, "Style_equilibrado")
	sim:tap(again, row:FindFirstChild("Action", true))
	sim:run(1)
	sim:check("styles ui: tapping an owned style wears it for free", actionText("equilibrado") == "Equipado"
		and actionText("firme") == "Equipar", actionText("equilibrado") .. " / " .. actionText("firme"))
	sim:run(3)
	after = store:GetAsync("player:" .. tostring(admin.userId))
	sim:check("styles ui: the change was saved", type(after) == "table" and after.styleEquipped == "equilibrado")
end

return Scenario
