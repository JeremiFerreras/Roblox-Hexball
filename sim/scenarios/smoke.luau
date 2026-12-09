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

	-- The lobby is the home page itself: a 2D plaza with the practice court, a treadmill and a statue.
	local lobbyView = sim:findGui(a, "LobbyRoomView")
	sim:check("flow: the home page is the 2D lobby (court, treadmill, statue)",
		lobbyView ~= nil and lobbyView.Visible == true
			and lobbyView:FindFirstChild("PracticeCourt", true) ~= nil
			and lobbyView:FindFirstChild("TreadmillBelt", true) ~= nil
			and lobbyView:FindFirstChild("StatuePedestal", true) ~= nil)
	sim:check("flow: no 3D hub controls are left (no LOBBY button, no team plates)",
		sim:findGui(a, "LobbyButton") == nil and sim:findGui(a, "RedLobbyPlate") == nil)
	local dock = a.menu.playDock
	sim:check("flow: JUGAR is a small green button at the bottom centre",
		dock ~= nil and dock.Visible == true and dock.AnchorPoint.X == 0.5 and dock.AnchorPoint.Y == 1
			and a.menu.playButton.BackgroundColor3.G > a.menu.playButton.BackgroundColor3.R
			and dock.Size.X.Scale <= 0.2)
	local lobby = a.menu.options.lobby
	sim:check("flow: the player stands in the shared lobby", lobby ~= nil and lobby:isInside())
	if lobby and lobby.active then
		lobby.onBelt = true
		a.menu:update(0)
		sim:check("flow: on the treadmill JUGAR disappears and E no longer opens it",
			dock.Visible == false and (function()
				a.menu:_play()
				return a.menu.page == "home"
			end)())
		lobby.onBelt = false
		a.menu:update(0)
		sim:check("flow: off the treadmill JUGAR is back", dock.Visible == true)
	end
	-- The intro texts stay while the player stands still and fade out over a couple of seconds once they move.
	local title = sim:findGui(a, "GameTitle")
	local stillShown = title ~= nil and title.TextTransparency < 0.05
	if lobby then
		local realX, realY = lobby.localX, lobby.localY
		a.menu.introOrigin = nil
		lobby.localX, lobby.localY = 0, 0
		a.menu:_fadeIntro(100)
		local standing = title.TextTransparency < 0.05
		lobby.localX = 40
		a.menu:_fadeIntro(101)
		a.menu:_fadeIntro(102.25)
		local half = title.TextTransparency
		a.menu:_fadeIntro(104)
		sim:check("flow: title and online count fade out gradually after the first move (about 2.5 s)",
			stillShown and standing and half > 0.3 and half < 0.7 and a.menu.panel.Visible == false
				and a.menu.playersOnline.Visible == false)
		a.menu.panel.Visible, a.menu.playersOnline.Visible = true, true
		a.menu.introDone, a.menu.introStart = false, nil
		for _, item in ipairs(a.menu.introItems or {}) do
			item.object[item.property] = item.base
		end
		a.menu.introOrigin = nil
		lobby.localX, lobby.localY = realX, realY
	end
	sim:screenshot(a, "03b-lobby-2d")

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
