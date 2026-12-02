-- One human against a three-human team, with two balancing bots on the short side.
-- Measure whether the two bots split their roles rather than chasing the same ball.
local Scenario = { title = "Dos bots acompañan a un humano en 1v3" }

local function distance(a,b)
	local dx,dy=a.x-b.x,a.y-b.y
	return math.sqrt(dx*dx+dy*dy)
end
local function sign(v)
	return v<0 and -1 or v>0 and 1 or 0
end

function Scenario.run(sim)
	local reds={}
	for index=1,3 do
		reds[index]=sim:addPlayer("Rival "..index)
		sim:join(reds[index],"red","play")
		reds[index].bot=true
	end
	local human=sim:addPlayer("Humano azul")
	sim:join(human,"blue","play")
	sim:run(0.5)

	local humanSlot=require("../runtime/bots").ownSlot(human)
	local botSlots={}
	for slot,disc in ipairs(sim.match.state.players) do
		if slot>4 and disc.isBot then table.insert(botSlots,slot) end
	end
	table.sort(botSlots)
	sim:check("bot-squad: 1v3 creates exactly two bots beside the human",
		humanSlot~=nil and #botSlots==2,
		string.format("human slot %s, bot slots %d",tostring(humanSlot),#botSlots))
	if not humanSlot or #botSlots~=2 then return end

	local botA,botB=botSlots[1],botSlots[2]
	local frameCount=0
	local pathA,pathB,humanPath=0,0,0
	local pairGapTotal,pairCloseSamples,bothNearBall,humanClosest=0,0,0,0
	local botAClosest,botBClosest,samples=0,0,0,0
	local rivalGapTotal,rivalCloseA,rivalCloseB=0,0,0
	local previousA,previousB,previousHuman=nil,nil,nil
	local contactEpisodes={human=0,a=0,b=0}
	local lastContact={}

	local previousOnTick=sim.onTick
	sim.onTick=function(match,result)
		if previousOnTick then previousOnTick(match,result) end
		for _,event in ipairs(result.physicsEvents or {}) do
			if event.kind=="discContact"
				and type(event.discA)=="number" and type(event.discB)=="number" then
				local actor,other
				if event.discA==botA or event.discA==botB then actor,other=event.discA,event.discB
				elseif event.discB==botA or event.discB==botB then actor,other=event.discB,event.discA end
				if actor then
					local pairKey=tostring(actor)..":"..tostring(other)
					local tick=event.tick or match.state.tick
					if not lastContact[pairKey] or tick-lastContact[pairKey]>15 then
						local counters=actor==botA and "a" or "b"
						if other==humanSlot then
							contactEpisodes.human+=1
						else
							local rival=match.state.players[other]
							if rival and rival.team=="red" then contactEpisodes[counters]+=1 end
						end
					end
					lastContact[pairKey]=tick
				end
			end
		end
	end

	human.script=function(harness,client)
		frameCount+=1
		local state=harness.match.state
		local me=state.players[humanSlot]
		local a=state.players[botA]
		local b=state.players[botB]
		local ball=state.ball
		if not me or not a or not b or not ball then return end
		local dx,dy=ball.x-me.x,ball.y-me.y
		local gap=math.sqrt(dx*dx+dy*dy)
		local x,y,kick=0,0,false
		if ball.enabled~=false and gap>42 then
			x=math.abs(dx/gap)>0.32 and sign(dx) or 0
			y=math.abs(dy/gap)>0.32 and sign(dy) or 0
		elseif ball.enabled~=false and gap<46 then
			kick=frameCount%42<9
		end
		harness:keyboardDrive(client,x,y,kick)
		if frameCount%6==0 then
			if previousA then pathA+=distance(previousA,a) end
			if previousB then pathB+=distance(previousB,b) end
			if previousHuman then humanPath+=distance(previousHuman,me) end
			previousA,previousB,previousHuman={x=a.x,y=a.y},{x=b.x,y=b.y},{x=me.x,y=me.y}
			local pairGap=distance(a,b)
			pairGapTotal+=pairGap
			if pairGap<50 then pairCloseSamples+=1 end
			local da,db,dh=distance(a,ball),distance(b,ball),distance(me,ball)
			if da<60 and db<60 then bothNearBall+=1 end
			local botMin=math.min(da,db)
			if dh+7<botMin then humanClosest+=1
			elseif da+7<db then botAClosest+=1
			elseif db+7<da then botBClosest+=1 end
			local nearestA,nearestB=math.huge,math.huge
			for slot=1,4 do
				local rival=state.players[slot]
				if rival and rival.ownerUserId~=nil then
					nearestA=math.min(nearestA,distance(a,rival))
					nearestB=math.min(nearestB,distance(b,rival))
				end
			end
			if nearestA<math.huge then
				rivalGapTotal+=(nearestA+nearestB)/2
				if nearestA<50 then rivalCloseA+=1 end
				if nearestB<50 then rivalCloseB+=1 end
			end
			samples+=1
		end
	end

	sim:record("ai-two-bots-one-human",human,18,15)
	human.script=nil
	sim.onTick=previousOnTick
	local averagePairGap=samples>0 and pairGapTotal/samples or 0
	local pairCloseRatio=samples>0 and pairCloseSamples/samples or 1
	local bothNearRatio=samples>0 and bothNearBall/samples or 1
	local humanClosestRatio=samples>0 and humanClosest/samples or 0
	local botAClosestRatio=samples>0 and botAClosest/samples or 0
	local botBClosestRatio=samples>0 and botBClosest/samples or 0
	local averageRivalGap=samples>0 and rivalGapTotal/samples or 0
	sim:metric("bot squad","bot A path length",pathA,"field units")
	sim:metric("bot squad","bot B path length",pathB,"field units")
	sim:metric("bot squad","human path length",humanPath,"field units")
	sim:metric("bot squad","average bot-to-bot gap",averagePairGap,"field units")
	sim:metric("bot squad","samples bots within 50 units",pairCloseRatio*100,"%")
	sim:metric("bot squad","both bots within 60 units of ball",bothNearRatio*100,"%")
	sim:metric("bot squad","human closest to ball",humanClosestRatio*100,"%")
	sim:metric("bot squad","bot A closest to ball",botAClosestRatio*100,"%")
	sim:metric("bot squad","bot B closest to ball",botBClosestRatio*100,"%")
	sim:metric("bot squad","average nearest rival gap",averageRivalGap,"field units")
	sim:metric("bot squad","bot A within 50 units of rival",samples>0 and rivalCloseA/samples*100 or 0,"%")
	sim:metric("bot squad","bot B within 50 units of rival",samples>0 and rivalCloseB/samples*100 or 0,"%")
	sim:metric("bot squad","bot A-rival contact episodes",contactEpisodes.a)
	sim:metric("bot squad","bot B-rival contact episodes",contactEpisodes.b)
	sim:metric("bot squad","bot-human contact episodes",contactEpisodes.human)
	sim:metric("bot squad","sample count",samples,"samples")

	sim:check("bot-squad: both balancing bots are active",
		pathA>80 and pathB>80,
		string.format("paths %.1f / %.1f",pathA,pathB))
	sim:check("bot-squad: the two bots do not constantly overlap",
		pairCloseRatio<0.60,
		string.format("%.0f%% of samples within 50 units",pairCloseRatio*100))
	sim:check("bot-squad: the two bots do not constantly swarm the ball",
		bothNearRatio<0.75,
		string.format("%.0f%% of samples with both within 60 units",bothNearRatio*100))
	sim:check("bot-squad: human still gets a meaningful share of ball initiative",
		humanClosestRatio>0.05,
		string.format("human %.0f%%, bot A %.0f%%, bot B %.0f%%",
			humanClosestRatio*100,botAClosestRatio*100,botBClosestRatio*100))
end

return Scenario
