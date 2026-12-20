-- A phone: portrait menu, landscape match, on-screen stick and kick button.
local Scenario = { title = "Móvil táctil (844×390 y 390×844)" }

function Scenario.run(sim)
	local portrait = sim:addPlayer("Vertical", { viewport = { 390, 844 }, touch = true, inset = 58 })
	sim:waitUntil(15, function()
		return portrait.menu ~= nil and sim:findGui(portrait, "SimpleSoccerBoot") == nil
	end)
	sim:run(2)
	sim:screenshot(portrait, "01-menu-vertical")
	local function box(name)
		local item = sim:findGui(portrait, name)
		return item.AbsolutePosition, item.AbsoluteSize
	end
	local function apart(a, b)
		local ap, as = box(a)
		local bp, bs = box(b)
		return ap.X + as.X <= bp.X or bp.X + bs.X <= ap.X or ap.Y + as.Y <= bp.Y or bp.Y + bs.Y <= ap.Y
	end
	local panelAt, panelSize = box("HubBrandPanel")
	sim:check("portrait: the title panel is fully on screen", panelAt.X >= 0 and panelAt.X + panelSize.X <= 390,
		string.format("x %.0f width %.0f", panelAt.X, panelSize.X))
	sim:check("portrait: settings, wallet and title do not overlap", apart("HubWallet", "SettingsButton")
		and apart("HubBrandPanel", "HubWallet"))
	local dockAt, dockSize = box("PlayDock")
	local tiles = { "InventoryButton", "ShopButton", "PlayButton", "RoomListButton" }
	local fits = true
	for _, name in ipairs(tiles) do
		local at, size = box(name)
		fits = fits and at.X >= 0 and at.X + size.X <= 390
	end
	sim:check("portrait: the dock (mochila, tienda, juego rapido, salas) is fully on screen and its tiles do not overlap",
		fits and apart("InventoryButton", "ShopButton") and apart("ShopButton", "PlayButton")
			and apart("PlayButton", "RoomListButton"))
	sim:tap(portrait, "RoomListButton")
	sim:run(1)
	sim:screenshot(portrait, "02-salas-vertical")
	portrait.menu:showTeams()
	sim:run(1)
	sim:screenshot(portrait, "02b-equipos-vertical")
	sim:removePlayer(portrait)

	local phone = sim:addPlayer("Movil", { viewport = { 844, 390 }, touch = true, inset = 58 })
	sim:waitUntil(15, function()
		return phone.menu ~= nil and sim:findGui(phone, "SimpleSoccerBoot") == nil
	end)
	sim:run(2)
	sim:screenshot(phone, "03-menu")
	sim:tap(phone, "RoomListButton")
	sim:run(1)
	sim:screenshot(phone, "04-salas")
	phone.menu:showTeams()
	sim:run(1)
	sim:screenshot(phone, "04b-equipos")
	sim:tap(phone, "BlueTeam")
	local inside = sim:waitUntil(8, function()
		return sim.system.record(phone.menu.gui).destroyed == true
	end)
	sim:check("flow: choosing a team puts the player on the pitch", inside, "móvil")
	phone.joined = inside
	sim:check("touch: the default Roblox controls are disabled", phone.controlsDisabled == true)
	-- This scenario tests the phone's input mapping, not an AI opponent's match
	-- pressure. Joining red replaces the balancing bot before joystick checks.
	local rival = sim:addPlayer("Rival")
	sim:join(rival, "red", "play")
	-- Keep the opponent stationary while checking the phone's raw touch events.
	-- Otherwise it can score during the directional sweep and put the match into kickoff pause,
	-- where movement and kick input are correctly ignored. Enable its driver after input checks.
	sim:run(3.5)
	local botCount = 0
	for _, disc in ipairs(sim.match.state.players) do
		if disc.isBot then botCount += 1 end
	end
	sim:check("touch: joystick test is isolated from balancing bots", botCount == 0,
		tostring(botCount) .. " balancing bots")

	local function me()
		local slot = require("../runtime/bots").ownSlot(phone)
		return slot and sim.match.state.players[slot]
	end
	local player = me()
	if sim:check("touch: the player is on the server", player ~= nil) then
		for _, test in ipairs({ { "right", 1, 0 }, { "up", 0, 1 }, { "left", -1, 0 }, { "down", 0, -1 } }) do
			local x, y = player.x, player.y
			sim:touchDrive(phone, test[2], test[3], false)
			sim:run(0.7)
			if test[1] == "right" then
				sim:screenshot(phone, "05-joystick")
			end
			local moved = (player.x - x) * test[2] + (player.y - y) * test[3]
			sim:check("touch: the stick moves the player where it points", moved > 8,
				string.format("%s moved %.1f", test[1], moved))
			sim:touchDrive(phone, 0, 0, false)
			sim:run(0.5)
		end
		sim:touchDrive(phone, 0, 0, true)
		sim:run(0.25)
		sim:check("touch: the kick button reaches the server", player.kickHeld == true)
		sim:screenshot(phone, "06-boton-tiro")
		sim:touchDrive(phone, 0, 0, false)
		sim:run(0.25)
		sim:check("touch: releasing the button stops the kick", player.kickHeld == false)
	end
	-- Issue #3: the touch layout can be customised from Configuración.
	sim:tap(phone, "SettingsGear")
	sim:run(1)
	local settings = sim:findGui(phone, "SimpleSoccerSettings")
	local section = settings and settings:FindFirstChild("Section_Controles táctiles", true)
	sim:check("touch settings: phones get a touch-controls section", section ~= nil)
	-- The simulator does not scroll: hide the other sections so the touch one is in view.
	local scroll = settings and settings:FindFirstChild("Sections", true)
	if scroll then
		for _, child in ipairs(scroll:GetChildren()) do
			if child:IsA("GuiObject") and child ~= section then child.Visible = false end
		end
	end
	sim:run(0.1)
	local header = section and section:FindFirstChild("Header")
	if header then sim:tap(phone, header) end
	sim:run(0.6)
	for _, name in ipairs({ "Slider_touch_stickScale", "Slider_touch_kickScale", "Slider_touch_opacity", "MoveTouchControls", "ResetTouchControls" }) do
		sim:check("touch settings: " .. name .. " exists", settings ~= nil and settings:FindFirstChild(name, true) ~= nil)
	end
	sim:screenshot(phone, "08-ajustes-tactiles")
	-- The phone is short enough that the footer covers this button in the simulator, which cannot scroll.
	local moveButton = settings and settings:FindFirstChild("MoveTouchControls", true)
	if moveButton then sim:fireOn(moveButton, "Activated") end
	sim:run(0.6)
	local overlay = sim:findGui(phone, "EditOverlay")
	sim:check("touch settings: the drag editor opens", overlay ~= nil)
	sim:screenshot(phone, "09-editor-tactil")
	sim:tap(phone, "Done")
	sim:run(0.4)
	sim:check("touch settings: Listo closes the editor", sim:findGui(phone, "EditOverlay") == nil)
	rival.bot = true
	phone.bot = true
	local before = sim.stats.kicks
	sim:run(20)
	sim:screenshot(phone, "07-partido")
	sim:record("movil", phone, 6, 15)
	sim:metric("touch", "kicks made with the touch button", sim.stats.kicks - before)
end

return Scenario
