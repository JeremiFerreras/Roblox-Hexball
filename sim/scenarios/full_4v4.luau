-- Eight players, one person who stays in the menu and one who arrives when the match is full.
local Scenario = { title = "4 contra 4 completo, espectador y sala llena" }

function Scenario.run(sim)
	local spectator = sim:addPlayer("Mirón")
	local players = {}
	for index = 1, 8 do
		players[index] = sim:addPlayer("J" .. index)
	end
	for index, client in ipairs(players) do
		sim:join(client, index % 2 == 1 and "red" or "blue", index % 4 == 0 and "lobby" or "play")
		client.bot = true
	end
	local late = sim:addPlayer("Tarde")
	sim:waitUntil(15, function()
		return late.menu ~= nil and sim:findGui(late, "SimpleSoccerBoot") == nil
	end)
	sim:run(0.4)
	sim:tap(late, "PlayButton")
	sim:run(1.2)
	sim:screenshot(late, "01-equipos-llenos")
	local red = late.menu.cards.red
	sim:check("flow: a full team cannot be chosen", red.players == 4 and red.card.Active == false
		and red.action.Text == "LLENO", string.format("%d players, action %s", red.players, red.action.Text))

	sim:run(8)
	sim:screenshot(players[1], "02-partido")
	sim:record("partido-4v4", players[1], 14, 15)
	sim:run(25)
	sim:screenshot(players[2], "03-partido-azul")

	local link = sim.network.links[spectator]
	local live = 0
	for _, name in ipairs({ "StateStream", "StadiumCue", "StadiumEvent", "Snapshot" }) do
		local meter = link.meter.down[name]
		live = live + (meter and meter.messages or 0)
	end
	sim:check("network: someone in the menu receives no live match traffic", live == 0, live .. " messages")

	-- A departing human is immediately replaced by an AI to preserve team balance.
	sim:removePlayer(players[7])
	sim:run(1.5)
	local botSlot
	for slot, disc in ipairs(sim.match.state.players) do
		if slot <= 4 and disc.isBot then botSlot = slot break end
	end
	sim:check("flow: a departing player is replaced by a bot",
		red.players == 4 and red.bots == 1 and red.card.Active == true
			and red.action.Text == "CAMBIAR BOT",
		string.format("%d players, %d bots, action %s", red.players, red.bots, red.action.Text))
	sim:tap(late, "RedTeam")
	local inside = sim:waitUntil(8, function()
		return sim.system.record(late.menu.gui).destroyed == true
	end)
	local lateSlot = require("../runtime/bots").ownSlot(late)
	sim:check("flow: a late human takes the bot's exact slot",
		inside and lateSlot == botSlot and red.bots == 0,
		string.format("bot slot %s, human slot %s, remaining bots %s",
			tostring(botSlot), tostring(lateSlot), tostring(red.bots)))
	late.joined, late.bot = inside, true
	sim:run(8)
	sim:screenshot(late, "04-relevo")
end

return Scenario
