-- Observe the AI in a live match with a manually controlled human teammate.
-- Test opponents use the harness' ordinary input driver; the partner uses keyboard inputs.
local Scenario = { title = "Compañero humano e IA en partido" }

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
	-- blue1 is intentionally NOT an automated test player: we drive it manually.
	sim:run(0.5)

	local blueSlot=require("../runtime/bots").ownSlot(blue1)
	local botSlot
	for slot,disc in ipairs(sim.match.state.players) do
		if slot>4 and disc.isBot then botSlot=slot break end
	end
	sim:check("bot-play: a human and one bot share the underfilled team",
		blueSlot~=nil and botSlot~=nil,
		string.format("human slot %s, bot slot %s",tostring(blueSlot),tostring(botSlot)))
	if not blueSlot or not botSlot then return end

	local human=sim.match.state.players[blueSlot]
	local humanStart={x=human.x,y=human.y}
	sim:keyboardDrive(blue1,-1,0,false)
	sim:run(1.4)
	sim:keyboardDrive(blue1,0,0,false)
	local humanMovement=distance(humanStart,human)
	sim:check("bot-play: manual teammate input reaches the match",humanMovement>8,
		string.format("human moved %.1f units",humanMovement))

	-- Capture an actual sequence while a human moves, the bot chooses support/attack,
	-- and the two automated opponents pressure the other side.
	sim:keyboardDrive(blue1,-1,0,false)
	sim:record("ai-companion-human",blue1,8,15)
	sim:keyboardDrive(blue1,0,0,false)

	local previous={x=sim.match.state.players[botSlot].x,y=sim.match.state.players[botSlot].y}
	local pathLength=0
	local closeSamples=0
	local teammateDistance=0
	local botClosest=0
	local humanClosest=0
	local validSamples=0
	for index=1,48 do
		if index%16<8 then sim:keyboardDrive(blue1,0,1,false)
		else sim:keyboardDrive(blue1,-1,0,false) end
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
	sim:keyboardDrive(blue1,0,0,false)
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
