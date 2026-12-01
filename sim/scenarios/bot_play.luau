-- Observe the AI in a live 2v2-equivalent match, with one human teammate and two test opponents.
-- The scenario reports movement and spacing instead of assuming that roster balance proves good play.
local Scenario = { title = "Comportamiento de IA con compañero humano" }

local function distance(a,b)
	local dx,dy=a.x-b.x,a.y-b.y
	return math.sqrt(dx*dx+dy*dy)
end

function Scenario.run(sim)
	local red1=sim:addPlayer("Rival 1")
	local red2=sim:addPlayer("Rival 2")
	local blue1=sim:addPlayer("Compañero")
	sim:join(red1,"red","play")
	red1.bot=true
	sim:join(red2,"red","play")
	red2.bot=true
	sim:join(blue1,"blue","play")
	blue1.bot=true
	sim:run(0.5)

	local blueSlot=require("../runtime/bots").ownSlot(blue1)
	local botSlot
	for slot,disc in ipairs(sim.match.state.players) do
		if slot>4 and disc.isBot then botSlot=slot break end
	end
	sim:check("bot-play: a human and bot share the underfilled team",
		blueSlot~=nil and botSlot~=nil,
		string.format("human slot %s, bot slot %s",tostring(blueSlot),tostring(botSlot)))
	if not blueSlot or not botSlot then return end

	local previous={x=sim.match.state.players[botSlot].x,y=sim.match.state.players[botSlot].y}
	local pathLength=0
	local closeSamples=0
	local teammateDistance=0
	local botClosest=0
	local humanClosest=0
	local validSamples=0
	for _=1,48 do
		sim:run(0.25)
		local state=sim.match.state
		local bot=state.players[botSlot]
		local mate=state.players[blueSlot]
		local ball=state.ball
		if bot and mate and bot.ownerUserId~=nil and mate.ownerUserId~=nil then
			pathLength+=distance(previous,bot)
			previous={x=bot.x,y=bot.y}
			local separation=distance(bot,mate)
			teammateDistance+=separation
			if separation<44 then closeSamples+=1 end
			local botBall=distance(bot,ball)
			local humanBall=distance(mate,ball)
			if botBall+7<humanBall then botClosest+=1
			elseif humanBall+7<botBall then humanClosest+=1 end
			validSamples+=1
		end
	end
	local averageSeparation=validSamples>0 and teammateDistance/validSamples or 0
	local closeRatio=validSamples>0 and closeSamples/validSamples or 1
	local botClosestRatio=validSamples>0 and botClosest/validSamples or 0
	local humanClosestRatio=validSamples>0 and humanClosest/validSamples or 0
	sim:metric("bot gameplay","AI path length",pathLength,"field units")
	sim:metric("bot gameplay","average teammate separation",averageSeparation,"field units")
	sim:metric("bot gameplay","samples near teammate",closeRatio*100,"%")
	sim:metric("bot gameplay","bot closer to ball",botClosestRatio*100,"%")
	sim:metric("bot gameplay","human closer to ball",humanClosestRatio*100,"%")

	sim:check("bot-play: AI moves instead of standing still",pathLength>100,
		string.format("%.1f field units in 12 seconds",pathLength))
	sim:check("bot-play: AI does not constantly crowd its teammate",closeRatio<0.65,
		string.format("%.0f%% of samples within 44 units",closeRatio*100))
	sim:check("bot-play: AI leaves some ball initiative to its human teammate",
		humanClosestRatio>0.03 or botClosestRatio<0.95,
		string.format("human closest %.0f%%, bot closest %.0f%%",humanClosestRatio*100,botClosestRatio*100))
end

return Scenario
