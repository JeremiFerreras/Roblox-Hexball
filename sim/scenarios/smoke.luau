-- Boot, both ways into a match, and a short 1 v 1.
local Scenario = { title = "Menu, entradas y un 1 contra 1" }

local function gearHasSize(gear)
	return gear ~= nil and gear.Size.X.Scale > 0 and gear.Size.Y.Scale > 0
end

function Scenario.run(sim)
	local a = sim:addPlayer("Ana")
	sim:run(0.2)
	sim:screenshot(a, "01-carga")
	local ready = sim:waitUntil(15, function()
		return a.menu ~= nil and sim:findGui(a, "SimpleSoccerBoot") == nil
	end)
	sim:check("flow: the main menu appears", ready)
	sim:run(2.5)
	sim:screenshot(a, "02-menu")
	local mainMenuGui = sim:findGui(a, "SimpleSoccerMainMenu")
	local homeSettingsButton = mainMenuGui and mainMenuGui:FindFirstChild("SettingsButton", true)
	sim:check("visual: main-menu settings gear has a nonzero size",
		gearHasSize(homeSettingsButton and homeSettingsButton:FindFirstChild("Gear")))
	sim:record("menu-demo", a, 6, 15)

	-- The settings window opens over the menu and closes again.
	sim:tap(a, "SettingsButton")
	sim:run(1)
	sim:screenshot(a, "03-configuracion")
	local settingsGui = sim:findGui(a, "SimpleSoccerSettings")
	local settingsHeader = settingsGui and settingsGui:FindFirstChild("Header", true)
	sim:check("visual: settings-window header gear has a nonzero size",
		gearHasSize(settingsHeader and settingsHeader:FindFirstChild("Gear")))
	sim:tap(a, "CloseButton")
	sim:run(0.8)

	sim:tap(a, "PlayButton")
	sim:run(0.9)
	sim:screenshot(a, "04-equipos")
	sim:tap(a, "BackButton")
	sim:run(1)
	sim:check("flow: VOLVER returns to the home page", a.menu.page == "home")
	sim:screenshot(a, "05-menu-al-volver")
	sim:check("flow: home showcase is rebuilt after JUGAR → VOLVER",
		a.menu.show ~= nil and a.menu.renderer ~= nil)

	sim:join(a, "red", "play")
	sim:run(1.2)
	local hudGui = sim:findGui(a, "SimpleSoccerHUD")
	local hudSettings = hudGui and hudGui:FindFirstChild("SettingsGear", true)
	sim:check("visual: match HUD settings gear has a nonzero size",
		gearHasSize(hudSettings and hudSettings:FindFirstChild("Gear")))
	sim:screenshot(a, "06-saque")

	local b = sim:addPlayer("Beto")
	sim:waitUntil(15, function()
		return b.menu ~= nil and sim:findGui(b, "SimpleSoccerBoot") == nil
	end)
	sim:run(0.4)
	sim:tap(b, "LobbyButton")
	sim:run(1)
	sim:screenshot(b, "07-lobby")
	local page = sim:findGui(b, "LobbyPage")
	local menuLobbyGearButton = page and page:FindFirstChild("SettingsGear", true)
	sim:check("visual: main-menu lobby settings gear has a nonzero size",
		gearHasSize(menuLobbyGearButton and menuLobbyGearButton:FindFirstChild("Gear")))
	local lobbyGui = sim:findGui(b, "SimpleSoccerLobby")
	local lobbySettings = lobbyGui and lobbyGui:FindFirstChild("SettingsGear", true)
	sim:check("visual: lobby settings gear has a nonzero size",
		gearHasSize(lobbySettings and lobbySettings:FindFirstChild("Gear")))
	local lobbyBack = page and page:FindFirstChild("LobbyBackButton", true)
	sim:check("flow: lobby page provides a VOLVER button", lobbyBack ~= nil)
	sim:tap(b, "LobbyBackButton")
	sim:run(1)
	sim:check("flow: lobby VOLVER returns to home", b.menu.page == "home")
	sim:check("flow: returning from lobby rebuilds the home showcase",
		b.menu.show ~= nil and b.menu.renderer ~= nil)
	sim:screenshot(b, "08-menu-desde-lobby")
	sim:tap(b, "LobbyButton")
	sim:run(1)
	sim:screenshot(b, "09-lobby-reopen")
	sim:tap(b, "BlueLobbyPlate")
	local inside = sim:waitUntil(8, function()
		return sim.system.record(b.menu.gui).destroyed == true
	end)
	sim:check("flow: choosing a team puts the player on the pitch", inside, "Beto desde el lobby")
	b.joined = inside

	local before = sim.stats.kicks
	a.bot, b.bot = true, true
	sim:run(25)
	sim:screenshot(a, "08-partido")
	sim:screenshot(b, "09-partido-azul")
	sim:check("physics: players can kick the ball", sim.stats.kicks > before, tostring(sim.stats.kicks - before))
end

return Scenario
