-- Phase 6: private rooms from the Hub, with buttons: made on a public server, entered with a code,
-- and the reserved server that only lets in who was admitted.
local Bots = require("../runtime/bots")

local Scenario = { title = "Salas privadas: crear, invitar con código y servidor reservado" }

function Scenario.run(sim)
	local server = sim.server
	local folder = server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local rooms = server.require(folder:WaitForChild("RoomManager")).Current
	rooms:DisableManaged() -- these checks start from an empty server; managed_rooms covers the server-kept rooms
	local memory = server.service("MemoryStoreService"):GetHashMap("SimpleSoccerPrivate")

	local function enter(name, config)
		local client = sim:addPlayer(name, config)
		sim:waitUntil(20, function()
			return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
		end)
		sim:run(1)
		return client
	end
	local function press(client, name)
		sim:tap(client, name)
		sim:run(1)
	end
	local function text(client, name)
		local found = sim:findGui(client, name)
		return found and found.Text or ""
	end
	local function write(client, name, value)
		sim:findGui(client, name).Text = value
	end
	local function trips(client)
		local mine = {}
		for _, trip in ipairs(server.teleports or {}) do
			if trip.userId == client.userId then
				table.insert(mine, trip)
			end
		end
		return mine
	end

	-- Public server -----------------------------------------------------------
	local ana, beto = enter("Ana"), enter("Beto")
	press(ana, "RoomListButton")
	press(ana, "PrivateButton")
	sim:screenshot(ana, "01-sala-privada")
	press(ana, "PrivateCreate")
	sim:check("private: a room with no lock is not made", #trips(ana) == 0
		and string.find(text(ana, "PrivateMessage"), "solo amigos") ~= nil, text(ana, "PrivateMessage"))
	press(ana, "FriendsToggle")
	write(ana, "NewPassword", "gol123")
	press(ana, "PrivateCreate")
	local made = trips(ana)[1]
	local entry = memory:GetAsync("server:private-1")
	sim:check("private: its maker is sent to a reserved server", made ~= nil and made.accessCode == "access-1"
		and entry ~= nil, text(ana, "PrivateMessage"))
	if not made or not entry then
		return
	end
	local code = entry.code
	sim:check("private: no public list shows it", #rooms:List() == 0)

	press(beto, "RoomListButton")
	press(beto, "PrivateButton")
	write(beto, "JoinCode", " " .. string.lower(code) .. " ")
	write(beto, "JoinPassword", "gol123")
	press(beto, "PrivateJoin")
	sim:screenshot(beto, "02-solo-amigos")
	sim:check("private: a stranger is refused by a friends-only room", #trips(beto) == 0
		and string.find(text(beto, "PrivateMessage"), "amigos") ~= nil, text(beto, "PrivateMessage"))
	server.friends = { [beto.userId .. ":" .. ana.userId] = true }
	write(beto, "JoinPassword", "mal000")
	press(beto, "PrivateJoin")
	local wrongPasswordMessage = string.lower(text(beto, "PrivateMessage"))
	sim:check("private: a wrong password is refused", #trips(beto) == 0
		and string.find(wrongPasswordMessage, "contraseña", 1, true) ~= nil
		and string.find(wrongPasswordMessage, "correct", 1, true) ~= nil, text(beto, "PrivateMessage"))
	write(beto, "JoinPassword", "gol123")
	press(beto, "PrivateJoin")
	local joined = trips(beto)[1]
	sim:check("private: the friend with the password is sent there", joined ~= nil and joined.accessCode == "access-1",
		text(beto, "PrivateMessage"))

	local phone = enter("Fede", { viewport = { 390, 844 }, touch = true, inset = 58 })
	press(phone, "RoomListButton")
	sim:screenshot(phone, "03-movil-navegador")
	press(phone, "PrivateButton")
	sim:screenshot(phone, "04-movil-sala-privada")
	press(phone, "PrivateBack")
	sim:check("private: VOLVER returns to the public list on a phone",
		sim:findGui(phone, "RoomBrowserPage").Visible == true)

	-- The same place, now running as the reserved server -----------------------
	local anaId, betoId = ana.userId, beto.userId
	sim:removePlayer(phone)
	sim:removePlayer(beto)
	sim:removePlayer(ana)
	sim:run(1)
	server.game.PrivateServerId = "private-1"
	server.teleports = {}

	local eva = enter("Eva")
	sim:run(2)
	local turned = trips(eva)[1]
	sim:check("reserved: who was not admitted is sent back to a public server", turned ~= nil
		and turned.accessCode == "" and turned.jobId == "")
	sim:check("reserved: who was not admitted opens no room", #rooms:List() == 0)
	-- The server reports the refusal; here it was meant to happen, so exactly that warning is taken out.
	local reported = 0
	for index = #server.warnings, 1, -1 do
		if string.find(server.warnings[index].message, "private arrival refused: not-admitted", 1, true) then
			table.remove(server.warnings, index)
			reported += 1
		end
	end
	sim:check("reserved: the refused arrival is reported by the server", reported == 1, tostring(reported))
	press(eva, "RoomListButton")
	press(eva, "CreateButton")
	sim:check("reserved: who was not admitted cannot make one either", #rooms:List() == 0)
	sim:removePlayer(eva)

	local host = enter("Ana", { userId = anaId })
	sim:run(2)
	local view = rooms:List()[1]
	sim:screenshot(host, "05-sala-de-espera-con-codigo")
	sim:check("reserved: its maker lands in the room, with the code to share", view ~= nil
		and rooms:RoomOf(host.serverPlayer) == view.id and sim:findGui(host, "WaitingPanel").Visible == true,
		view and view.id or "no room")
	local hint = sim:findGui(host, "WaitingPanel"):FindFirstChild("Message")
	sim:check("reserved: the room is titled as private", string.upper(text(host, "RoomTitle")) == "SALA PRIVADA", text(host, "RoomTitle"))
	sim:check("reserved: the waiting room shows the code", hint ~= nil and string.find(hint.Text, code) ~= nil,
		hint and hint.Text)

	local guest = enter("Beto", { userId = betoId })
	sim:run(2)
	view = rooms:List()[1]
	sim:check("reserved: the guest joins the same room", #rooms:List() == 1 and view.playerCount == 2
		and rooms:RoomOf(guest.serverPlayer) == view.id)
	press(guest, "LeaveButton")
	sim:screenshot(guest, "06-salir-al-hub")
	sim:check("reserved: outside the room the way out is offered", string.upper(text(guest, "PrivateButton")) == "SALIR AL HUB",
		text(guest, "PrivateButton"))
	press(guest, "PrivateButton")
	local out = trips(guest)[1]
	sim:check("reserved: SALIR AL HUB leads to a public server", out ~= nil and out.accessCode == "" and out.jobId == "")
	sim:removePlayer(guest)
	sim:run(1)

	sim:tap(host, "StartButton")
	local playing = sim:waitUntil(10, function()
		return Bots.ownSlot(host) ~= nil and sim:findGui(host, "SimpleSoccerMainMenu") == nil
	end)
	sim:check("reserved: the private match starts", playing)
	if not playing then
		return
	end
	sim:run(2)
	sim:screenshot(host, "07-partido-privado")
	sim:removePlayer(host)
	sim:run(1.5)
	local notes = server.service("MemoryStoreService"):GetHashMap("SimpleSoccerRejoin")
	local note = notes:GetAsync("rejoin:" .. anaId)
	sim:check("reserved: the note to come back carries the way into the private server", note ~= nil
		and note.accessCode == "access-1")
end

return Scenario
