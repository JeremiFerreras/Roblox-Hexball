-- Server-side AI balancing, bot takeover and human replacement.
local Scenario = { title = "Equilibrio de equipos y reemplazo de bots" }

local function countRoster(state)
	local counts = { redHumans = 0, blueHumans = 0, redBots = 0, blueBots = 0 }
	for _, player in ipairs(state.players or {}) do
		if player.ownerUserId ~= nil then
			local side = player.team == "red" and "red" or "blue"
			if player.isBot then counts[side .. "Bots"] += 1
			else counts[side .. "Humans"] += 1 end
		end
	end
	return counts
end

function Scenario.run(sim)
	local red1 = sim:addPlayer("Rojo 1")
	sim:join(red1, "red", "play")
	sim:run(0.3)
	local oneVZero = countRoster(sim.match.state)
	sim:check("bots: un 1v0 añade un bot al equipo vacío",
		oneVZero.redHumans == 1 and oneVZero.blueHumans == 0
			and oneVZero.redBots == 0 and oneVZero.blueBots == 1,
		string.format("rojo %d+%d bots, azul %d+%d bots",
			oneVZero.redHumans, oneVZero.redBots, oneVZero.blueHumans, oneVZero.blueBots))

	local botSlot
	for slot, player in ipairs(sim.match.state.players) do
		if player.isBot then botSlot = slot break end
	end
	local initialBot = sim.match.state.players[botSlot]
	local botStartX, botStartY = initialBot.x, initialBot.y
	sim:run(3)
	local botMovement = math.sqrt((initialBot.x - botStartX)^2 + (initialBot.y - botStartY)^2)
	sim:check("bots: the balancing bot actually moves on the pitch", botMovement > 18,
		string.format("bot moved %.1f units", botMovement))
	local blue1 = sim:addPlayer("Azul 1")
	sim:join(blue1, "blue", "play")
	sim:run(0.3)
	local oneVOne = countRoster(sim.match.state)
	local blueSlot = require("../runtime/bots").ownSlot(blue1)
	sim:check("bots: un humano reemplaza al bot en el mismo slot",
		oneVOne.redHumans == 1 and oneVOne.blueHumans == 1
			and oneVOne.redBots == 0 and oneVOne.blueBots == 0
			and blueSlot == botSlot,
		string.format("slot bot %s, slot humano %s", tostring(botSlot), tostring(blueSlot)))

	local blue2 = sim:addPlayer("Azul 2")
	sim:join(blue2, "blue", "play")
	local blue3 = sim:addPlayer("Azul 3")
	sim:join(blue3, "blue", "play")
	sim:run(0.3)
	local oneVThree = countRoster(sim.match.state)
	sim:check("bots: un 1v3 se compensa con dos bots",
		oneVThree.redHumans == 1 and oneVThree.blueHumans == 3
			and oneVThree.redBots == 2 and oneVThree.blueBots == 0,
		string.format("rojo %d+%d bots, azul %d+%d bots",
			oneVThree.redHumans, oneVThree.redBots, oneVThree.blueHumans, oneVThree.blueBots))

	local red2 = sim:addPlayer("Rojo 2")
	sim:join(red2, "red", "play")
	sim:run(0.3)
	local twoVThree = countRoster(sim.match.state)
	local redSlot = require("../runtime/bots").ownSlot(red2)
	sim:check("bots: el humano sustituye un bot sin sumar una plaza",
		twoVThree.redHumans == 2 and twoVThree.blueHumans == 3
			and twoVThree.redBots == 1 and redSlot ~= nil,
		string.format("rojo %d+%d bots, azul %d+%d bots",
			twoVThree.redHumans, twoVThree.redBots, twoVThree.blueHumans, twoVThree.blueBots))

	sim:removePlayer(blue3)
	sim:run(0.5)
	local even = countRoster(sim.match.state)
	sim:check("bots: al volver a 2v2 se retiran todos los bots",
		even.redHumans == 2 and even.blueHumans == 2
			and even.redBots == 0 and even.blueBots == 0,
		string.format("rojo %d+%d bots, azul %d+%d bots",
			even.redHumans, even.redBots, even.blueHumans, even.blueBots))
end

return Scenario
