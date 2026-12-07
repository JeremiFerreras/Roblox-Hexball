-- Loading, Hub HUD, settings, team selection and a short 1v1.
local Scenario = { title = "HUB, menú y un 1 contra 1" }

local function gearHasSize(gear)
	-- Width comes from the UIAspectRatioConstraint, so only the height scale must be set.
	return gear ~= nil and gear.AbsoluteSize.X > 0 and gear.AbsoluteSize.Y > 0
end

function Scenario.run(sim)
	local a = sim:addPlayer("Ana")
	sim:run(0.2)
	local coreSettings = sim.system.record(a.service("StarterGui")).world.coreSettings
	sim:check("safety: Roblox reset button is disabled", coreSettings ~= nil and coreSettings.ResetButtonCallback == false)
	sim:check("safety: automatic character loading is disabled", sim.server.service("Players").CharacterAutoLoads == false)
	sim:screenshot(a, "01-carga")
	local ready = sim:waitUntil(20, function()
		return a.menu ~= nil and sim:findGui(a, "SimpleSoccerBoot") == nil
	end)
	sim:check("flow: the 3D Hub menu appears", ready)
	sim:run(1)
	sim:check("performance: full-screen 2D renderer is not built in the 3D Hub",
		sim:findGui(a, "SimpleSoccerStadium2D") == nil)
	sim:check("performance: room browser and private room views are not built in the Hub",
		sim:findGui(a, "RoomsPage") == nil and sim:findGui(a, "RoomBrowserPage") == nil
			and sim:findGui(a, "PrivateRoomPage") == nil and sim:findGui(a, "WaitingPanel") == nil)
	sim:screenshot(a, "02-hub-menu")

	local mainGui = sim:findGui(a, "SimpleSoccerMainMenu")
	sim:check("visual: Hub HUD has a visible JUGAR action",
		mainGui and mainGui:FindFirstChild("PlayButton", true) ~= nil)
	sim:check("visual: Hub backdrop is transparent",
		mainGui and mainGui:FindFirstChild("Backdrop", true).BackgroundTransparency == 1)
	local gear = mainGui and mainGui:FindFirstChild("SettingsButton", true)
	sim:check("visual: settings gear has nonzero size",
		gearHasSize(gear and gear:FindFirstChild("Gear")))
	sim:check("settings: dialog is not constructed during startup",
		sim:findGui(a, "SimpleSoccerSettings") == nil)

	sim:tap(a, "SettingsButton")
	sim:run(1)
	local settings = sim:findGui(a, "SimpleSoccerSettings")
	sim:check("settings: first open builds and enables the deferred dialog",
		settings ~= nil and settings.Enabled)
	local settingsGear = settings and settings:FindFirstChild("Header", true)
	sim:check("visual: settings dialog gear has nonzero size",
		gearHasSize(settingsGear and settingsGear:FindFirstChild("Gear")))
	sim:tap(a, "CloseButton")
	sim:run(0.8)

	sim:tap(a, "PlayButton")
	sim:run(0.9)
	sim:screenshot(a, "03-room-browser")
	sim:check("flow: JUGAR opens the room browser", a.menu.page == "browser")
	sim:check("performance: JUGAR mounts room views on demand",
		sim:findGui(a, "RoomsPage") ~= nil and sim:findGui(a, "RoomBrowserPage") ~= nil
			and sim:findGui(a, "PrivateRoomPage") ~= nil)
	sim:tap(a, "BrowserBack")
	sim:run(1)
	sim:check("flow: VOLVER restores the Hub HUD",
		a.menu.page == "home" and a.menu.hubStatus ~= nil)

	-- Exercise the real Hub -> shared waiting room -> Hub path, not only LobbyClient in isolation.
	sim:tap(a, "LobbyButton")
	sim:run(1)
	local lobbyView = sim:findGui(a, "LobbyRoomView")
	sim:check("flow: LOBBY opens the shared waiting room", lobbyView ~= nil and lobbyView.Visible == true)
	sim:check("flow: the shared room exposes both team plates and the practice court",
		lobbyView ~= nil
			and lobbyView:FindFirstChild("RedLobbyPlate", true) ~= nil
			and lobbyView:FindFirstChild("BlueLobbyPlate", true) ~= nil
			and lobbyView:FindFirstChild("PracticeCourt", true) ~= nil)
	sim:tap(a, "LobbyBackButton")
	sim:run(1)
	sim:check("flow: VOLVER from LOBBY returns to the Hub and unmounts the room",
		a.menu.page == "home" and sim:findGui(a, "LobbyRoomView") == nil)

	sim:join(a, "red", "play")
	local matchRenderer = sim:findGui(a, "SimpleSoccerStadium2D")
	sim:check("performance: full-screen renderer is built when the player enters a match",
		matchRenderer ~= nil and matchRenderer.Enabled == true)
	local b = sim:addPlayer("Beto")
	sim:join(b, "blue", "play")
	local before = sim.stats.kicks
	a.bot, b.bot = true, true
	sim:run(25)
	sim:screenshot(a, "04-partido-rojo")
	sim:screenshot(b, "05-partido-azul")
	sim:check("physics: players can kick the ball", sim.stats.kicks > before,
		tostring(sim.stats.kicks - before))
end

return Scenario
