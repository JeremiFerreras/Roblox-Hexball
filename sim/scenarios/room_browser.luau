-- Phase 4: from the Hub into a real public room using only on-screen buttons.
local Bots = require("../runtime/bots")

local Scenario = { title = "Navegador de salas y sala de espera desde la interfaz" }

local function upper(value)
	return string.upper(value or "")
end

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local sessions = sim.server.require(folder:WaitForChild("MatchSessionManager")).Current
	local rooms = sim.server.require(folder:WaitForChild("RoomManager")).Current
	rooms:DisableManaged() -- these checks start from an empty server; managed_rooms covers the server-kept rooms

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

	press(ana, "RoomListButton")
	sim:screenshot(ana, "01-navegador-vacio")
	sim:check("browser: JUGAR opens an empty browser", ana.menu.page == "browser"
		and sim:findGui(ana, "Empty").Visible == true and upper(label(ana, "Counter")) == "0/4 SALAS")

	press(ana, "CreateButton")
	sim:screenshot(ana, "02-sala-anfitrion")
	local list = rooms:List()
	sim:check("browser: CREAR SALA makes a real room and shows its waiting room", #list == 1
		and sim:findGui(ana, "WaitingPanel").Visible == true and upper(label(ana, "RoomTitle")) == "SALA DE ANA",
		tostring(label(ana, "RoomTitle")))
	sim:check("waiting: the host can start", upper(label(ana, "StartButton")) == "EMPEZAR PARTIDA")

	press(beto, "RoomListButton")
	sim:screenshot(beto, "03-lista-con-sala")
	sim:check("browser: another player sees the real occupancy", label(beto, "Occupancy") == "1/8",
		tostring(label(beto, "Occupancy")))
	local detail = sim:findGui(beto, "Detail")
	sim:check("browser: a waiting room counts who is already in it", string.find(detail.Text, "1 vs 0", 1, true) ~= nil,
		detail.Text)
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
	local theme = session:Preview().theme
	sim:check("theme: the room's colours reach its players", theme ~= nil
		and ana.serverPlayer:GetAttribute("SimpleSoccerRoomTheme") == theme
		and beto.serverPlayer:GetAttribute("SimpleSoccerRoomTheme") == theme, tostring(theme))
	local scoreboard = theme == "blackWhite" and "NEGRO" or "ROJO"
	local shown = false
	for _, item in ipairs(ana.playerGui:GetDescendants()) do
		if item.ClassName == "TextLabel" and string.find(item.Text, scoreboard, 1, true) then
			shown = true
		end
	end
	sim:check("theme: the pitch names the teams in the room's colours", shown, scoreboard)

	press(cami, "RoomListButton")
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
	press(tall, "RoomListButton")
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
	press(wide, "RoomListButton")
	sim:screenshot(wide, "11-movil-horizontal-lista")
	press(wide, "CreateButton")
	sim:screenshot(wide, "12-movil-horizontal-sala")
	for _, button in ipairs({ "StartButton", "LeaveButton", "SwitchBlue" }) do
		local found = sim:findGui(wide, button)
		sim:check("mobile: " .. button .. " is tall enough to touch on a sideways phone", found.AbsoluteSize.Y >= 28,
			string.format("%.0f px", found.AbsoluteSize.Y))
	end
	press(wide, "LeaveButton")
	press(wide, "BrowserBack")
	sim:check("browser: VOLVER returns to the Hub", wide.menu.page == "home")
	sim:removePlayer(wide)

	-- Limits, live rows and the host role, all through the screens.
	local function enter(name)
		local client = sim:addPlayer(name)
		ready(client)
		sim:run(0.5)
		press(client, "RoomListButton")
		return client
	end
	local function inRow(client, id, button)
		local row = sim:findGui(client, "Room_" .. id)
		return row and row:FindFirstChild(button)
	end
	local function roomOf(client)
		local mine = client.menu.rooms.model:myRoom()
		return mine and mine.id
	end
	local uno = enter("Uno")
	press(uno, "CreateButton")
	local dos = enter("Dos")
	press(dos, "CreateButton")
	local dosRoom = roomOf(dos)
	local tres = enter("Tres")
	press(tres, "CreateButton")
	local fin = enter("Fin")
	sim:screenshot(fin, "13-cuatro-salas")
	-- Several screens have a "Message" label; read the browser's own.
	local why = sim:findGui(fin, "RoomBrowserPage"):FindFirstChild("Message", true).Text
	sim:check("limits: with four rooms CREAR SALA is disabled and says why", #rooms:List() == 4
		and sim:findGui(fin, "CreateButton"):GetAttribute("Enabled") == false and upper(label(fin, "Counter")) == "4/4 SALAS"
		and why ~= "", tostring(label(fin, "Counter")) .. " · " .. why)
	local kept = sim:findGui(fin, "Room_" .. dosRoom)
	press(uno, "LeaveButton")
	sim:check("live: a room that closes leaves the list and frees creation", upper(label(fin, "Counter")) == "3/4 SALAS"
		and sim:findGui(fin, "CreateButton"):GetAttribute("Enabled") == true, tostring(label(fin, "Counter")))
	sim:check("live: untouched rows are kept, not rebuilt", sim:findGui(fin, "Room_" .. dosRoom) == kept)
	sim:tap(fin, inRow(fin, dosRoom, "JoinButton"))
	sim:run(1)
	sim:check("host: the guest joined the chosen room", roomOf(fin) == dosRoom)
	press(dos, "LeaveButton")
	sim:check("host: leaving before the start hands the room to the guest", fin.menu.rooms.model:myRoom() ~= nil
		and fin.menu.rooms.model:myRoom().isHost == true
		and sim:findGui(fin, "StartButton"):GetAttribute("Enabled") == true)

	-- Watching the whole match: the real pitch, no seat, no controls, and a way back.
	local eva = enter("Eva")
	local function watchFully()
		sim:tap(eva, inRow(eva, roomId, "WatchButton"))
		sim:run(1)
		sim:screenshot(eva, "15a-vista-previa")
		press(eva, "PreviewFull")
		sim:run(2)
	end
	local seats = rooms:Registry():get(roomId).playerCount
	watchFully()
	sim:screenshot(eva, "15-observando")
	local bar = sim:findGui(eva, "SimpleSoccerSpectator")
	sim:check("spectator: VER PARTIDO COMPLETO opens the pitch with its own bar",
		sim:findGui(eva, "SimpleSoccerMainMenu") == nil and bar ~= nil and bar.Enabled == true
			and sim:findGui(eva, "SimpleSoccerHUD").Enabled == true)
	local view = rooms:Registry():get(roomId)
	sim:check("spectator: a watcher takes no seat", session:IsSpectator(eva.serverPlayer)
		and sessions:SessionOf(eva.serverPlayer) == nil and view.playerCount == seats and view.spectatorCount == 1,
		string.format("players %d, watchers %d", view.playerCount, view.spectatorCount))
	local tick = eva.state and eva.state.tick or 0
	sim:run(1)
	sim:check("spectator: the match keeps arriving", eva.state ~= nil and eva.state.tick > tick + 30
		and sim:findGui(eva, "WatchingStatus").Text == "EN VIVO · SIN CONTROLES",
		string.format("tick %d -> %s", tick, tostring(eva.state and eva.state.tick)))
	sim:check("spectator: the room's colours are used",
		eva.serverPlayer:GetAttribute("SimpleSoccerRoomTheme") == theme, tostring(theme))
	press(eva, "StopWatching")
	sim:screenshot(eva, "16-dejar-de-mirar")
	sim:check("spectator: DEJAR DE MIRAR returns to the room list and frees the watcher",
		eva.menu.page == "browser" and not session:IsSpectator(eva.serverPlayer)
			and rooms:RoomOf(eva.serverPlayer) == nil and sim:findGui(eva, "SimpleSoccerSpectator").Enabled == false
			and eva.serverPlayer:GetAttribute("SimpleSoccerRoomTheme") == nil)
	watchFully()
	sim:check("spectator: watching again works", session:IsSpectator(eva.serverPlayer))

	-- The match ends: its players come back to the Hub and can use the browser again.
	local finished = rooms:OnMatchFinished(session, { winner = "red" })
	local back = sim:waitUntil(25, function()
		-- A client keeps its last decoded match state, so the menu itself is the evidence of being back.
		return sim:findGui(ana, "SimpleSoccerMainMenu") ~= nil and ana.menu.page == "home"
	end)
	sim:check("finish: the players return to the Hub menu", finished == true and back,
		string.format("finished %s, back %s", tostring(finished), tostring(back)))
	if back then
		sim:run(1.5)
		sim:screenshot(ana, "14-vuelta-al-hub")
		press(ana, "RoomListButton")
		sim:check("finish: the browser opens again without the old room", ana.menu.page == "browser"
			and ana.menu.rooms.model:myRoom() == nil and sim:findGui(ana, "Room_" .. roomId) == nil)
		press(ana, "CreateButton")
		sim:check("finish: and a new room can be created", roomOf(ana) ~= nil)
		sim:screenshot(eva, "17-observador-al-final")
		sim:check("spectator: the end of the match returns the watcher to the Hub", eva.menu.page == "home"
			and sim:findGui(eva, "SimpleSoccerSpectator").Enabled == false
			and rooms:RoomOf(eva.serverPlayer) == nil, tostring(eva.menu.page))
	end
end

return Scenario
