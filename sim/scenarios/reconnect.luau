-- Phase 5: a player loses the connection in the middle of a room match, comes back and takes the seat again.
local Bots = require("../runtime/bots")

local Scenario = { title = "Desconexión, cobertura con bot y reconexión a la plaza" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local sessions = sim.server.require(folder:WaitForChild("MatchSessionManager")).Current
	local rooms = sim.server.require(folder:WaitForChild("RoomManager")).Current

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
	press(ana, "PlayButton")
	press(ana, "CreateButton")
	press(beto, "PlayButton")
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
end

return Scenario
