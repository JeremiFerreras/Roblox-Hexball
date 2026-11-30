-- Boot, both ways into a match, and a short 1 v 1.
local Scenario = { title = "Menu, entradas y un 1 contra 1" }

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
	sim:record("menu-demo", a, 6, 15)

	-- The settings window opens over the menu and closes again.
	sim:tap(a, "SettingsButton")
	sim:run(1)
	sim:screenshot(a, "03-configuracion")
	sim:tap(a, "CloseButton")
	sim:run(0.8)

	sim:tap(a, "PlayButton")
	sim:run(0.9)
	sim:screenshot(a, "04-equipos")
	sim:tap(a, "BackButton")
	sim:run(1)
	sim:check("flow: VOLVER returns to the home page", a.menu.page == "home")
	sim:screenshot(a, "05-menu-al-volver")
	if a.menu.show == nil or a.menu.renderer == nil then
		sim:finding("Menú: tras JUGAR → VOLVER la demostración del inicio no se reconstruye "
			.. "(showTeams destruye el renderer y nadie lo vuelve a crear).")
	end

	sim:join(a, "red", "play")
	sim:run(1.2)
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
	if page and not page:FindFirstChild("BackButton", true) then
		sim:finding("Menú: la página LOBBY no tiene botón para volver al inicio (showHome ignora la página lobby).")
	end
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
