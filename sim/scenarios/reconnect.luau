-- Phase 5: a player loses the connection in the middle of a room match, comes back and takes the seat again.
local Bots = require("../runtime/bots")

local Scenario = { title = "Desconexión, cobertura con bot y reconexión a la plaza" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local sessions = sim.server.require(folder:WaitForChild("MatchSessionManager")).Current
	local rooms = sim.server.require(folder:WaitForChild("RoomManager")).Current
	rooms:DisableManaged() -- these checks start from an empty server; managed_rooms covers the server-kept rooms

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
	local function onPitch(client)
		return sim:waitUntil(10, function()
			return Bots.ownSlot(client) ~= nil and sim:findGui(client, "SimpleSoccerMainMenu") == nil
		end)
	end
	local function offered(client)
		local found = sim:findGui(client, "ResumeButton")
		return found ~= nil and found.Visible == true
	end

	local ana, beto = enter("Ana"), enter("Beto")
	sim:check("reconnect: nobody is offered a seat they never lost", not offered(ana) and not offered(beto))
	press(ana, "RoomListButton")
	press(ana, "CreateButton")
	press(beto, "RoomListButton")
	press(beto, "JoinButton")
	sim:tap(ana, "StartButton")
	local started = onPitch(ana) and onPitch(beto)
	sim:check("reconnect: two players start a room match", started)
	if not started then
		return
	end
	local roomId = rooms:RoomOf(ana.serverPlayer)
	local session = sessions:Get(roomId)
	local slot = Bots.ownSlot(beto)
	local betoId = beto.userId

	sim:removePlayer(beto)
	sim:run(1.5)
	local view = rooms:List()[1]
	sim:check("disconnect: the match carries on in the same session", view.status == "active"
		and sessions:Get(roomId) == session and view.playerCount == 1)
	sim:check("disconnect: a bot covers the side that lost a player", view.roster ~= nil and (view.roster.blueBots or 0) >= 1,
		string.format("blue bots %s", tostring(view.roster and view.roster.blueBots)))
	sim:check("disconnect: the seat is kept", view.reservedCount == 1 and session:HasReservation(betoId))
	local notes = sim.server.service("MemoryStoreService"):GetHashMap("SimpleSoccerRejoin")
	local note = notes:GetAsync("rejoin:" .. betoId)
	sim:check("across servers: a note says where the seat is", note ~= nil and note.jobId == "simulation-server"
		and note.accessCode == nil)

	local back = enter("Beto", { userId = betoId })
	sim:screenshot(back, "01-volver-a-tu-partido")
	sim:check("reconnect: the Hub offers the way back", offered(back), tostring(sim:findGui(back, "ResumeButton").Text))
	press(back, "ResumeButton")
	local seated = onPitch(back)
	sim:screenshot(back, "02-de-vuelta")
	sim:check("reconnect: the player is back in the same seat", seated and Bots.ownSlot(back) == slot
		and sessions:SessionOf(back.serverPlayer) == session,
		string.format("slot %s -> %s", tostring(slot), tostring(seated and Bots.ownSlot(back))))
	view = rooms:List()[1]
	sim:check("reconnect: the reservation is used up and the bot steps out", view.reservedCount == 0
		and not session:HasReservation(betoId) and view.playerCount == 2 and (view.roster.blueBots or 0) == 0)

	-- While a seat is kept: a late player takes another one, and a watcher on a phone changes nothing.
	local matchId = session:MatchId()
	sim:removePlayer(back)
	sim:run(1.5)
	local cami = enter("Cami")
	press(cami, "RoomListButton")
	press(cami, "JoinButton")
	sim:tap(cami, "BlueTeam")
	local latecomerIn = onPitch(cami)
	sim:check("held: a latecomer joins the same side without taking the kept seat", latecomerIn
		and Bots.ownSlot(cami) ~= slot and session:TeamOf(cami.serverPlayer) == "blue"
		and session:HasReservation(betoId),
		string.format("kept %s, latecomer %s", tostring(slot), tostring(latecomerIn and Bots.ownSlot(cami))))

	local dan = enter("Dan", { viewport = { 844, 390 }, touch = true, inset = 58 })
	press(dan, "RoomListButton")
	press(dan, "WatchButton")
	press(dan, "PreviewFull")
	sim:run(2)
	sim:screenshot(dan, "03-observando-movil")
	local stop = sim:findGui(dan, "StopWatching")
	local touch = sim:findGui(dan, "SimpleSoccerTouch")
	local touchShown = false
	for _, child in ipairs(touch and touch:GetChildren() or {}) do
		if child:IsA("GuiObject") and child.Visible then
			touchShown = true
		end
	end
	sim:check("held: a phone watcher gets the way out and no match controls",
		sim:findGui(dan, "SimpleSoccerSpectator").Enabled == true and stop.AbsoluteSize.Y >= 28 and not touchShown,
		string.format("button %.0f px, controls %s", stop.AbsoluteSize.Y, tostring(touchShown)))
	local danPlayer = dan.serverPlayer
	sim:removePlayer(dan)
	sim:run(1)
	view = rooms:List()[1]
	sim:check("disconnect: a watcher who drops leaves nothing behind", view.spectatorCount == 0
		and view.reservedCount == 1 and not session:IsSpectator(danPlayer))

	back = enter("Beto", { userId = betoId })
	press(back, "ResumeButton")
	sim:check("reconnect: the kept seat is still theirs after others came and went",
		onPitch(back) and Bots.ownSlot(back) == slot and session:MatchId() == matchId)

	-- Leaving on purpose keeps nothing; dropping again and picking the other side is honoured.
	rooms:Leave(cami.serverPlayer)
	sim:removePlayer(cami)
	sim:removePlayer(back)
	sim:run(1.5)
	back = enter("Beto", { userId = betoId })
	press(back, "RoomListButton")
	press(back, "JoinButton")
	sim:tap(back, "RedTeam")
	sim:check("reconnect: choosing the other side instead is honoured", onPitch(back)
		and session:TeamOf(back.serverPlayer) == "red" and not session:HasReservation(betoId)
		and rooms:List()[1].reservedCount == 0,
		tostring(session:TeamOf(back.serverPlayer)))

	-- Nobody left on the pitch: the match waits for its players well past the empty-room grace.
	local anaId, anaSlot = ana.userId, Bots.ownSlot(ana)
	sim:removePlayer(ana)
	sim:removePlayer(back)
	local tick = session:Tick()
	sim:run(30)
	view = rooms:List()[1]
	sim:check("disconnect: a match everyone dropped from is kept and not restarted", view ~= nil
		and view.status == "active" and view.reservedCount == 2 and session:Tick() > tick + 1200,
		string.format("ticks %d -> %d", tick, session:Tick()))
	sim:check("disconnect: it is still the same match", session:MatchId() == matchId)
	local again = enter("Ana", { userId = anaId, viewport = { 390, 844 }, touch = true, inset = 58 })
	sim:screenshot(again, "03-oferta-movil")
	press(again, "ResumeButton")
	sim:check("reconnect: a phone returns to the kept seat", onPitch(again) and Bots.ownSlot(again) == anaSlot)

	-- Too late: the other seat is released.
	sim:run(35)
	view = rooms:List()[1]
	sim:check("expiry: after 60 seconds the seat is free again", view ~= nil and view.reservedCount == 0
		and not session:HasReservation(betoId))
	local late = enter("Beto", { userId = betoId })
	sim:check("expiry: a late return is offered nothing", not offered(late))

	-- Leaving the server with nobody coming back ends the room.
	sim:removePlayer(late)
	sim:removePlayer(again)
	sim:run(85)
	local ended = true
	for _, room in ipairs(rooms:List()) do
		if room.id == roomId and room.status == "active" then
			ended = false
		end
	end
	sim:check("expiry: an abandoned match is closed", ended and sessions:Get(roomId) == nil)

	-- A waiting room holds nothing for anyone: there is no match to come back to.
	local eli = enter("Eli")
	press(eli, "RoomListButton")
	press(eli, "CreateButton")
	local eliId, eliRoom = eli.userId, rooms:RoomOf(eli.serverPlayer)
	sim:removePlayer(eli)
	sim:run(1.5)
	local returned = enter("Eli", { userId = eliId })
	sim:check("waiting: dropping from a waiting room keeps no seat", eliRoom ~= nil
		and rooms:Registry():get(eliRoom) == nil and not offered(returned))

	-- Landing on another server: the note left by the first one offers the trip back.
	local farId = 5555
	notes:SetAsync("rejoin:" .. farId, { jobId = "other-server", name = "Sala lejana",
		expires = 1767225600 + math.floor(sim.scheduler.now) + 55 }, 55)
	local far = enter("Fay", { userId = farId })
	sim:screenshot(far, "04-volver-desde-otro-servidor")
	sim:check("across servers: another server offers the way back", offered(far))
	sim.server.teleportFails = 3
	press(far, "ResumeButton")
	sim:run(5)
	local failedTripMessage = string.lower((sim:findGui(far, "HubStatus") or {}).Text or "")
	sim:check("across servers: a failed teleport says so and can be tried again",
		sim.server.teleports == nil and offered(far)
			and string.find(failedTripMessage, "no se pudo", 1, true) ~= nil
			and string.find(failedTripMessage, "otra vez", 1, true) ~= nil,
		tostring(sim:findGui(far, "HubStatus") and sim:findGui(far, "HubStatus").Text))
	-- The server reports the trips that failed; here they were meant to, so exactly that warning is taken out.
	local reported = 0
	for index = #sim.server.warnings, 1, -1 do
		if string.find(sim.server.warnings[index].message, "Teleport failed after 3 attempts", 1, true) then
			table.remove(sim.server.warnings, index)
			reported += 1
		end
	end
	sim:check("across servers: the failed trip is reported by the server", reported == 1, tostring(reported))
	press(far, "ResumeButton")
	local trip = sim.server.teleports and sim.server.teleports[1]
	sim:check("across servers: the player is sent to the server holding the seat", trip ~= nil
		and trip.userId == farId and trip.jobId == "other-server" and trip.accessCode == "",
		tostring(trip and trip.jobId))
end

return Scenario
