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
	-- Mostrar ping: off at first; turning it on shows a small see-through white "NN ms" top right.
	local pingLabel = sim:findGui(a, "PingMeter")
	sim:check("ping: the readout exists but starts hidden", pingLabel ~= nil and pingLabel.Visible == false)
	sim:tap(a, "PingButton")
	sim:run(1.2)
	pingLabel = sim:findGui(a, "PingMeter")
	sim:check("ping: the setting button turns the readout on",
		pingLabel ~= nil and pingLabel.Visible == true and string.match(pingLabel.Text, "^%-?%-?%d* ms$") ~= nil,
		pingLabel and pingLabel.Text or "missing")
	sim:check("ping: white, slightly transparent, top-right corner",
		pingLabel ~= nil and pingLabel.TextColor3.R == 1 and pingLabel.TextColor3.G == 1 and pingLabel.TextColor3.B == 1
			and pingLabel.TextTransparency > 0 and pingLabel.TextTransparency < 0.6
			and pingLabel.AnchorPoint.X == 1 and pingLabel.AnchorPoint.Y == 0 and pingLabel.Position.X.Scale == 1)
	sim:screenshot(a, "02b-ajustes-ping")
	sim:tap(a, "CloseButton")
	sim:run(0.8)
	sim:screenshot(a, "02c-ping-esquina")

	sim:tap(a, "RoomListButton")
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
			and (lobbyView:FindFirstChild("RonaldoStatuePedestal", true) ~= nil or lobbyView:FindFirstChild("MessiStatuePedestal", true) ~= nil))
	sim:check("flow: no 3D hub controls are left (no LOBBY button, no team plates)",
		sim:findGui(a, "LobbyButton") == nil and sim:findGui(a, "RedLobbyPlate") == nil)
	local dock = a.menu.playDock
	sim:check("flow: JUEGO RÁPIDO is a green 16:9 button at the bottom centre, with a square room-list button beside it",
		dock ~= nil and dock.Visible == true and dock.AnchorPoint.X == 0.5 and dock.AnchorPoint.Y == 1
			and a.menu.playButton.BackgroundColor3.G > a.menu.playButton.BackgroundColor3.R
			and math.abs(a.menu.playButton.Size.X.Offset / a.menu.playButton.Size.Y.Offset - 16 / 9) < 0.02
			and a.menu.listButton.Size.X.Offset == a.menu.listButton.Size.Y.Offset
			and a.menu.listButton:FindFirstChild("Icon_list") ~= nil)
	local playX = a.menu.playButton.AbsolutePosition.X + a.menu.playButton.AbsoluteSize.X / 2
	local dockX = dock.AbsolutePosition.X + dock.AbsoluteSize.X / 2
	local shop = a.menu.shopButton
	sim:check("dock: quick play is centred, with TIENDA on its left and SALAS on its right, all square tiles of equal height",
		math.abs(playX - dockX) < 1 and shop ~= nil and shop.Parent == dock
			and shop.AbsolutePosition.X + shop.AbsoluteSize.X <= a.menu.playButton.AbsolutePosition.X
			and a.menu.listButton.AbsolutePosition.X >= a.menu.playButton.AbsolutePosition.X + a.menu.playButton.AbsoluteSize.X
			and shop.Size.X.Offset == shop.Size.Y.Offset and shop.Size.Y.Offset == a.menu.listButton.Size.Y.Offset
			and shop:FindFirstChild("Caption") ~= nil)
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
	-- GESTOS: a small side panel; picking an emoji shows it above your disc and lists it under RECIENTES.
	local panel = sim:findGui(a, "EmotePanel")
	sim:check("emotes: the GESTOS panel exists, starts closed and lists the emoji sections",
		panel ~= nil and panel.Visible == false and sim:findGui(a, "HeaderCARAS") ~= nil and sim:findGui(a, "HeaderFUTBOL") ~= nil)
	sim:tap(a, "GesturesButton")
	sim:run(0.5)
	sim:check("emotes: GESTOS opens the panel without covering the middle of the screen",
		panel.Visible == true and panel.AbsolutePosition.X + panel.AbsoluteSize.X < 400)
	sim:screenshot(a, "03c-gestos")
	sim:tap(a, "Emote3")
	sim:run(1)
	local bubble = sim:findGui(a, "EmoteBubble1")
	sim:check("emotes: the emoji appears above the local disc and goes to RECIENTES",
		bubble ~= nil and bubble.Visible == true and bubble:FindFirstChild("Emoji").Text == "😂"
			and sim:findGui(a, "Recent1").Visible == true and sim:findGui(a, "Recent1").Text == "😂")
	sim:screenshot(a, "03d-emoji")
	sim:run(3.5)
	sim:check("emotes: the emoji disappears after a few seconds", sim:findGui(a, "EmoteBubble1").Visible == false)
	sim:tap(a, "GesturesButton")
	sim:run(0.2)
	sim:check("emotes: GESTOS again closes the panel", panel.Visible == false)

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
	-- The play-style badge is refreshed by every snapshot; its glyph (dozens of Frames) must not be rebuilt each time.
	sim:run(2)
	local badge = sim:findGui(a, "OwnPlayStyle")
	local glyph = badge and badge:FindFirstChild("Glyph")
	local before = sim.stats.kicks
	a.bot, b.bot = true, true
	sim:run(25)
	sim:check("performance: the play-style glyph is not rebuilt on every snapshot",
		glyph ~= nil and badge:FindFirstChild("Glyph") == glyph)
	sim:screenshot(a, "04-partido-rojo")
	sim:screenshot(b, "05-partido-azul")
	sim:check("physics: players can kick the ball", sim.stats.kicks > before,
		tostring(sim.stats.kicks - before))
end

return Scenario
