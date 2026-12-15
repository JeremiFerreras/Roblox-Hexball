-- Issue #10: JUEGO RÁPIDO enters a public room straight from the menu, without showing the room list.
local Bots = require("../runtime/bots")

local Scenario = { title = "Juego rápido: entra a la mejor sala sin abrir la lista" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local sessions = sim.server.require(folder:WaitForChild("MatchSessionManager")).Current
	local rooms = sim.server.require(folder:WaitForChild("RoomManager")).Current

	local ana = sim:addPlayer("Ana")
	local beto = sim:addPlayer("Beto")
	local function ready(client)
		return sim:waitUntil(20, function()
			return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
		end)
	end
	sim:check("flow: the menus appear", ready(ana) and ready(beto))
	sim:run(2)
	local function onPitch(client)
		return sim:waitUntil(15, function()
			return Bots.ownSlot(client) ~= nil and sim:findGui(client, "SimpleSoccerMainMenu") == nil
		end)
	end

	local list = rooms:List()
	local salaOne
	for _, room in ipairs(list) do
		if room.slot == 1 then salaOne = room end
	end
	sim:check("quick: the server keeps Sala 1", salaOne ~= nil, tostring(#list))
	if not salaOne then
		return
	end

	local sawList = false
	sim:tap(ana, "PlayButton")
	local anaIn = sim:waitUntil(15, function()
		if ana.menu and ana.menu.page == "browser" then
			sawList = true
		end
		return Bots.ownSlot(ana) ~= nil and sim:findGui(ana, "SimpleSoccerMainMenu") == nil
	end)
	sim:check("quick: the first player reaches the pitch", anaIn)
	sim:check("quick: the room list was never opened", sawList == false)
	if not anaIn then
		return
	end
	local function counts()
		local one, two = 0, 0
		for _, room in ipairs(rooms:List()) do
			if room.slot == 1 then one = room.playerCount end
			if room.slot == 2 then two = room.playerCount end
		end
		return one, two
	end
	local inOne, inTwo = counts()
	sim:check("quick: with everything empty the player goes to Sala 1 (red side)", inOne == 1 and inTwo == 0
		and Bots.ownSlot(ana) <= 4, tostring(inOne) .. "/" .. tostring(inTwo))

	-- Ana is in Sala 1 now: the second player should follow the person, and take the side with fewer people.
	sim:tap(beto, "PlayButton")
	local betoIn = onPitch(beto)
	sim:check("quick: the second player reaches the pitch too", betoIn)
	if betoIn then
		inOne, inTwo = counts()
		sim:check("quick: the second player joins the same room, on the other side",
			inOne == 2 and inTwo == 0 and Bots.ownSlot(beto) > 4, tostring(inOne) .. "/" .. tostring(inTwo))
		sim:screenshot(beto, "01-juego-rapido-dentro")
	end
end

return Scenario
