-- Phase 4: from the Hub into a real public room using only on-screen buttons.
local Bots = require("../runtime/bots")

local Scenario = { title = "Navegador de salas y sala de espera desde la interfaz" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local sessions = sim.server.require(folder:WaitForChild("MatchSessionManager")).Current
	local rooms = sim.server.require(folder:WaitForChild("RoomManager")).Current

	local ana = sim:addPlayer("Ana")
	local beto = sim:addPlayer("Beto")
	local cami = sim:addPlayer("Cami")
	local function ready(client)
		return sim:waitUntil(20, function()
			return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
		end)
	end
	sim:check("flow: the menus appear", ready(ana) and ready(beto) and ready(cami))
	sim:run(0.5)
	local function press(client, name)
		sim:tap(client, name)
		sim:run(1)
	end
	local function label(client, name)
		local found = sim:findGui(client, name)
		return found and found.Text
	end
	local function onPitch(client)
		return sim:waitUntil(10, function()
			return Bots.ownSlot(client) ~= nil and sim:findGui(client, "SimpleSoccerMainMenu") == nil
		end)
	end

	press(ana, "PlayButton")
	sim:screenshot(ana, "01-navegador-vacio")
	sim:check("browser: JUGAR opens an empty browser", ana.menu.page == "browser"
		and sim:findGui(ana, "Empty").Visible == true and label(ana, "Counter") == "0/4 SALAS")

	press(ana, "CreateButton")
	sim:screenshot(ana, "02-sala-anfitrion")
	local list = rooms:List()
	sim:check("browser: CREAR SALA makes a real room and shows its waiting room", #list == 1
		and sim:findGui(ana, "WaitingPanel").Visible == true and label(ana, "RoomTitle") == "SALA DE ANA",
		tostring(label(ana, "RoomTitle")))
	sim:check("waiting: the host can start", label(ana, "StartButton") == "EMPEZAR PARTIDA")

	press(beto, "PlayButton")
	sim:screenshot(beto, "03-lista-con-sala")
	sim:check("browser: another player sees the real occupancy", label(beto, "Occupancy") == "1/8",
		tostring(label(beto, "Occupancy")))
	press(beto, "JoinButton")
	sim:check("waiting: joining balances the sides", beto.menu.rooms.model:myRoom() ~= nil
		and beto.menu.rooms.model:myRoom().myTeam == "blue")
	sim:check("waiting: a guest cannot start", sim:findGui(beto, "StartButton"):GetAttribute("Enabled") == false)
	press(beto, "SwitchRed")
	sim:check("waiting: a guest changes side", beto.menu.rooms.model:myRoom().myTeam == "red")
	press(beto, "SwitchBlue")
	sim:screenshot(beto, "04-sala-invitado")
	sim:screenshot(ana, "05-sala-dos")

	sim:tap(ana, "StartButton")
	local anaIn, betoIn = onPitch(ana), onPitch(beto)
	sim:check("start: both members reach the pitch", anaIn and betoIn)
	if not (anaIn and betoIn) then
		return
	end
	sim:check("start: each takes the side chosen in the waiting room", Bots.ownSlot(ana) <= 4
		and Bots.ownSlot(beto) > 4, tostring(Bots.ownSlot(ana)) .. " / " .. tostring(Bots.ownSlot(beto)))
	local roomId = list[1].id
	local session = sessions:Get(roomId)
	sim:check("start: they play in the room's own match", session ~= nil
		and sessions:SessionOf(ana.serverPlayer) == session and sessions:SessionOf(beto.serverPlayer) == session)
	sim:run(3)
	sim:screenshot(ana, "06-partido-de-sala")

	press(cami, "PlayButton")
	sim:screenshot(cami, "07-lista-en-juego")
	sim:check("browser: a running room is shown as such", label(cami, "Occupancy") == "2/8")
	press(cami, "WatchButton")
	sim:run(1)
	sim:screenshot(cami, "08a-vista-en-vivo")
	local model = cami.menu.rooms.model
	sim:check("watch: the eye shows a live picture without taking a place", sim:findGui(cami, "PreviewPanel").Visible
		and model.preview ~= nil and #model.preview.discs >= 2 and rooms:List()[1].playerCount == 2
		and rooms:List()[1].spectatorCount == 0 and sessions:SessionOf(cami.serverPlayer) == nil)
	local first = model.preview
	local ball = sim:findGui(cami, "PreviewBall")
	ana.bot, beto.bot = true, true
	sim:run(4)
	sim:screenshot(cami, "08b-vista-en-vivo")
	sim:check("watch: the picture keeps following the match", model.preview ~= nil and model.preview ~= first
		and model.preview.seconds >= first.seconds and ball ~= nil and ball.Visible,
		string.format("new %s, seconds %s -> %s, ball %s", tostring(model.preview ~= first), tostring(first.seconds),
			tostring(model.preview and model.preview.seconds), tostring(ball and ball.Visible)))
	-- Layout of the mini pitch: the ball must be drawn inside it.
	local pitch = sim:findGui(cami, "PreviewPanel"):FindFirstChild("Pitch", true)
	local at, origin, size = ball.AbsolutePosition, pitch.AbsolutePosition, pitch.AbsoluteSize
	sim:check("watch: the mini pitch has a real size and holds the ball", size.X > 200 and size.Y > 90
		and at.X >= origin.X - 10 and at.X <= origin.X + size.X and at.Y >= origin.Y - 10 and at.Y <= origin.Y + size.Y,
		string.format("pitch %.0fx%.0f", size.X, size.Y))
	ana.bot, beto.bot = false, false
	press(cami, "PreviewClose")
	sim:run(0.5)
	local stopped = model.preview
	sim:run(0.5)
	sim:check("watch: closing returns to the list and stops the pictures", model.watching == nil and stopped == nil
		and model.preview == nil and sim:findGui(cami, "RoomBrowserPage").Visible)
	press(cami, "JoinButton")
	sim:screenshot(cami, "08-equipo-tardio")
	sim:check("late: joining a running match asks for a side", cami.menu.page == "teams")
	sim:tap(cami, "RedTeam")
	local camiIn = onPitch(cami)
	sim:check("late: the latecomer takes a seat in that match", camiIn and sessions:SessionOf(cami.serverPlayer) == session)

	local tall = sim:addPlayer("Vera", { viewport = { 390, 844 }, touch = true, inset = 58 })
	ready(tall)
	sim:run(0.5)
	press(tall, "PlayButton")
	sim:screenshot(tall, "09-movil-vertical-lista")
	press(tall, "CreateButton")
	sim:screenshot(tall, "10-movil-vertical-sala")
	sim:check("mobile: a portrait phone creates a room", #rooms:List() == 2)
	press(tall, "LeaveButton")
	sim:check("waiting: SALIR closes the empty room and returns to the list", #rooms:List() == 1
		and tall.menu.rooms.model:myRoom() == nil and tall.menu.page == "browser")
	sim:removePlayer(tall)

	local wide = sim:addPlayer("Hugo", { viewport = { 844, 390 }, touch = true, inset = 58 })
	ready(wide)
	sim:run(0.5)
	press(wide, "PlayButton")
	sim:screenshot(wide, "11-movil-horizontal-lista")
	press(wide, "CreateButton")
	sim:screenshot(wide, "12-movil-horizontal-sala")
	press(wide, "LeaveButton")
	press(wide, "BrowserBack")
	sim:check("browser: VOLVER returns to the Hub", wide.menu.page == "home")
end

return Scenario
