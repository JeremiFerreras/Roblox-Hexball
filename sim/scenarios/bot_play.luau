-- A manually driven human teammate plays while the balancing bot supports them.
-- Position metrics and the recorded clip cover the exact same 18-second live sequence.
local Scenario = { title = "Compañero humano e IA en partido" }

local function distance(a,b)
	local dx,dy=a.x-b.x,a.y-b.y
	return math.sqrt(dx*dx+dy*dy)
end
local function sign(v)
	return v<0 and -1 or v>0 and 1 or 0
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
	-- blue1 is not a test bot. Its input driver represents an ordinary human
	-- following the ball imperfectly and taking a short moment to attempt a kick.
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

	local frameCount=0
	local botPath,humanPath=0,0
	local teammateDistance,closeSamples,botClosest,humanClosest,samples=0,0,0,0,0
	local rivalDistanceTotal,rivalCloseSamples=0,0
	local botHumanContactEpisodes,botRivalContactEpisodes=0,0
	local lastBotContactTick={}
	local previousBot,previousHuman=nil,nil
	-- Observation only: which role the bot was playing whenever it stood next to its teammate.
	local core=sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local BotAI=sim.server.require(core:WaitForChild("MatchBotAI"))
	local decide=BotAI.decide
	local role="?"
	BotAI.decide=function(self,frame,bot,...)
		local input=decide(self,frame,bot,...)
		if bot.slot==botSlot then role=tostring(bot.role) end
		return input
	end
	local roleSamples,roleClose={},{}
	local previousOnTick=sim.onTick
	sim.onTick=function(match,result)
		if previousOnTick then previousOnTick(match,result) end
		for _,event in ipairs(result.physicsEvents or {}) do
			if event.kind=="discContact"
				and type(event.discA)=="number" and type(event.discB)=="number" then
				local other
				if event.discA==botSlot then other=event.discB
				elseif event.discB==botSlot then other=event.discA end
				if other then
					local tick=event.tick or match.state.tick
					local last=lastBotContactTick[other]
					if not last or tick-last>15 then
						if other==blueSlot then
							botHumanContactEpisodes+=1
						else
							local opponent=match.state.players[other]
							if opponent and opponent.team~=match.state.players[botSlot].team then
								botRivalContactEpisodes+=1
							end
						end
					end
					lastBotContactTick[other]=tick
				end
			end
		end
	end
	blue1.script=function(harness,client)
		frameCount+=1
		local state=harness.match.state
		local human=state.players[blueSlot]
		local bot=state.players[botSlot]
		local ball=state.ball
		if not human or not bot or not ball then return end
		local dx,dy=ball.x-human.x,ball.y-human.y
		local gap=math.sqrt(dx*dx+dy*dy)
		local x,y,kick=0,0,false
		if ball.enabled~=false and gap>42 then
			x=math.abs(dx/gap)>0.32 and sign(dx) or 0
			y=math.abs(dy/gap)>0.32 and sign(dy) or 0
		elseif ball.enabled~=false and gap<46 then
			kick=frameCount%42<9
		end
		harness:keyboardDrive(client,x,y,kick)

		-- Sample on the same frames as the recorded match, not in a separate
		-- scripted movement phase after the clip.
		if frameCount%6==0 then
			if previousBot then botPath+=distance(previousBot,bot) end
			if previousHuman then humanPath+=distance(previousHuman,human) end
			previousBot={x=bot.x,y=bot.y}
			previousHuman={x=human.x,y=human.y}
			local separation=distance(bot,human)
			teammateDistance+=separation
			roleSamples[role]=(roleSamples[role] or 0)+1
			if separation<44 then closeSamples+=1 roleClose[role]=(roleClose[role] or 0)+1 end
			local botBall=distance(bot,ball)
			local humanBall=distance(human,ball)
			if botBall+7<humanBall then botClosest+=1
			elseif humanBall+7<botBall then humanClosest+=1 end
			local nearestRival=math.huge
			for _,opponent in ipairs(state.players) do
				if opponent and opponent.ownerUserId~=nil and opponent.team~=bot.team then
					nearestRival=math.min(nearestRival,distance(bot,opponent))
				end
			end
			if nearestRival<math.huge then
				rivalDistanceTotal+=nearestRival
				if nearestRival<50 then rivalCloseSamples+=1 end
			end
			samples+=1
		end
	end

	sim:record("ai-companion-human",blue1,18,15)
	blue1.script=nil
	sim.onTick=previousOnTick
	local averageSeparation=samples>0 and teammateDistance/samples or 0
	local closeRatio=samples>0 and closeSamples/samples or 1
	local botClosestRatio=samples>0 and botClosest/samples or 0
	local humanClosestRatio=samples>0 and humanClosest/samples or 0
	local averageRivalGap=samples>0 and rivalDistanceTotal/samples or 0
	local rivalCloseRatio=samples>0 and rivalCloseSamples/samples or 0
	sim:metric("bot gameplay","AI path length",botPath,"field units")
	sim:metric("bot gameplay","human path length",humanPath,"field units")
	sim:metric("bot gameplay","average teammate separation",averageSeparation,"field units")
	sim:metric("bot gameplay","samples within 44 units",closeRatio*100,"%")
	sim:metric("bot gameplay","bot closer to ball",botClosestRatio*100,"%")
	sim:metric("bot gameplay","human closer to ball",humanClosestRatio*100,"%")
	sim:metric("bot gameplay","average nearest rival gap",averageRivalGap,"field units")
	sim:metric("bot gameplay","samples within 50 units of rival",rivalCloseRatio*100,"%")
	sim:metric("bot gameplay","bot-human contact episodes",botHumanContactEpisodes)
	sim:metric("bot gameplay","bot-rival contact episodes",botRivalContactEpisodes)
	sim:metric("bot gameplay","sample count",samples,"samples")

	sim:check("bot-play: the human input driver actually plays the ball",humanPath>100,
		string.format("human moved %.1f field units",humanPath))
	sim:check("bot-play: AI moves instead of standing still",botPath>100,
		string.format("bot moved %.1f field units",botPath))
	sim:check("bot-play: AI stays within useful passing distance on average",averageSeparation<130,
		string.format("average teammate gap %.1f units",averageSeparation))
	local roles={}
	for name,count in pairs(roleSamples) do
		table.insert(roles,string.format("%s %d/%d",name,roleClose[name] or 0,count))
	end
	table.sort(roles)
	sim:finding("bot-play roles (close/all): "..table.concat(roles,", "))
	BotAI.decide=decide
	sim:check("bot-play: AI does not constantly crowd its teammate",closeRatio<0.5,
		string.format("%.0f%% of samples within 44 units",closeRatio*100))
	sim:check("bot-play: human retains meaningful ball initiative",
		humanClosestRatio>0.20 and botClosestRatio<0.70,
		string.format("human closest %.0f%%, bot closest %.0f%%",humanClosestRatio*100,botClosestRatio*100))
end

return Scenario
