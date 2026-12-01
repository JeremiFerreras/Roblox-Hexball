-- Server-authoritative match bot. Uses the same directional and kick inputs as a human.
-- A delayed observation and delayed command queue prevent zero-ping, instant reactions.
local BotAI = {}
BotAI.__index = BotAI
local OBSERVATION_DELAY = 5 -- about 83 ms
local COMMAND_DELAY = 2     -- about 33 ms
local THINK_MIN = 4         -- next decision in 4-6 fixed ticks
local HISTORY = 20
local KICK_RETRY = 15
local SUPPORT_LANES = { -1.35, 1.35, -0.45, 0.45 }

local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
local function sign(v) return v<0 and -1 or v>0 and 1 or 0 end
local function dist(x,y) return math.sqrt(x*x+y*y) end
local function unit(x,y)
	local d=dist(x,y)
	if d<1e-6 then return 0,0 end
	return x/d,y/d
end

local function capture(state,tick,match)
	local players={}
	for slot,p in ipairs(state.players or {}) do
		if p.enabled~=false and p.ownerUserId~=nil then
			players[slot]={slot=slot,team=p.team,isBot=p.isBot==true,x=p.x,y=p.y,
				vx=p.vx or 0,vy=p.vy or 0,radius=p.radius or 15}
		end
	end
	local b=state.ball
	return {tick=tick,phase=match and match.phase or "playing",kickoffTeam=match and match.kickoffTeam,
		score={red=state.score.red or 0,blue=state.score.blue or 0},
		ball={x=b.x,y=b.y,vx=b.vx or 0,vy=b.vy or 0,radius=b.radius or 10,enabled=b.enabled~=false},
		players=players}
end

local function closest(players,point,filter)
	local best,bestDistance
	for _,p in pairs(players) do
		if not filter or filter(p) then
			local d=dist(p.x-point.x,p.y-point.y)
			if bestDistance==nil or d<bestDistance then best,bestDistance=p,d end
		end
	end
	return best,bestDistance or math.huge
end

function BotAI.new(profile)
	assert(type(profile)=="table" and type(profile.Goals)=="table","stadium profile required")
	return setmetatable({profile=profile,bots={},history={}},BotAI)
end
function BotAI:AddBot(slot,team,identity)
	local seed=math.abs(math.floor(identity or slot*7919))%2147483646+1
	-- A newly spawned bot must not read a delayed snapshot of the human (or
	-- previous bot) that occupied this slot before the roster changed.
	for _,observation in pairs(self.history) do
		if observation.players then observation.players[slot]=nil end
	end
	self.bots[slot]={slot=slot,team=team,seed=seed,skill=0.50,pressure=0.25,
		nextThink=0,nextKick=0,pending={},command={x=0,y=0},kickUntil=-1,lane=SUPPORT_LANES[((slot-1)%4)+1],restTarget=nil,restUntil=0}
end
function BotAI:RemoveBot(slot) self.bots[slot]=nil end
function BotAI:Reset() table.clear(self.bots);table.clear(self.history) end
function BotAI:random(bot)
	bot.seed=(bot.seed*48271)%2147483647
	return bot.seed/2147483647
end

function BotAI:steer(me,target,bot,tick)
	local dx,dy=target.x-me.x,target.y-me.y
	if dist(dx,dy)<5 then return 0,0 end
	local ux,uy=unit(dx,dy)
	-- A small, bounded curve avoids a mechanical straight-line approach.
	local bend=math.sin((tick+bot.seed%101)*0.073)*(3+(1-bot.skill)*4)
	dx,dy=dx-uy*bend,dy+ux*bend
	local nx,ny=unit(dx,dy)
	return math.abs(nx)>0.38 and sign(nx) or 0,math.abs(ny)>0.38 and sign(ny) or 0
end

function BotAI:approachBall(frame,me,bot,targetX,targetY)
	local b=frame.ball
	local ux,uy=unit(targetX-b.x,targetY-b.y)
	if ux==0 and uy==0 then ux=me.team=="red" and 1 or -1 end
	local back=25+self:random(bot)*3
	local x,y=self:steer(me,{x=b.x-ux*back,y=b.y-uy*back},bot,frame.tick)
	local gap=dist(b.x-me.x,b.y-me.y)
	local forward=(b.x-me.x)*ux+(b.y-me.y)*uy
	local ballSpeed=dist(b.vx or 0,b.vy or 0)
	local alreadyTravelling=forward>2 and ballSpeed>3.5
		and (b.vx*ux+b.vy*uy)>2.8
	local kick=gap<=me.radius+b.radius+4 and forward>2
		and frame.tick>=bot.nextKick and not alreadyTravelling
	if kick then bot.nextKick=frame.tick+KICK_RETRY end
	return {x=x,y=y,kick=kick}
end

function BotAI:support(frame,me,bot,attack,carrier)
	local p=carrier or frame.ball
	local lead=carrier and clamp((carrier.vx or 0)*7,-18,18) or 0
	return {x=clamp(p.x+attack*(carrier and 95 or 75)+lead,-335,335),
		y=clamp(p.y+bot.lane*(carrier and 60 or 78),-142,142)}
end

function BotAI:findPass(frame,me,mates,attack)
	local best,bestScore
	for _,mate in ipairs(mates) do
		if mate.slot~=me.slot then
			local dx,dy=mate.x-frame.ball.x,mate.y-frame.ball.y
			local d,progress=dist(dx,dy),dx*attack
			if progress>24 and d>=48 and d<=225 then
				local _,space=closest(frame.players,{x=mate.x,y=mate.y},function(p)return p.team~=me.team end)
				local score=progress-d*0.16+clamp(space,0,110)*0.22
				-- Prefer involving a human teammate when the passing lane is comparable.
				if not mate.isBot then score+=14 end
				if space<28 then score-=(28-space)*1.4 end
				if bestScore==nil or score>bestScore then
					bestScore=score
					best={x=mate.x+clamp((mate.vx or 0)*7,-24,24),y=mate.y+(mate.vy or 0)*5,isBot=mate.isBot==true}
				end
			end
		end
	end
	return best,bestScore
end

function BotAI:attack(frame,me,bot,attack,mates,opponents)
	local b=frame.ball
	local goalX=attack==1 and self.profile.Goals.rightX or self.profile.Goals.leftX
	local goalDistance=math.abs(goalX-b.x)
	local pass,passScore=self:findPass(frame,me,mates,attack)
	local rival=closest(frame.players,b,function(p)return p.team~=me.team end)
	local rivalGap=rival and dist(rival.x-b.x,rival.y-b.y) or math.huge
	-- Occasional rebound or feint when the geometry/opponent suggests an opening.
	if pass and math.abs(b.y)>82 and self:random(bot)<0.06 then
		local wallY=sign(b.y)*170
		return self:approachBall(frame,me,bot,pass.x,2*wallY-pass.y)
	end
	if rival and rivalGap<88 and self:random(bot)<(0.06+bot.skill*0.04) then
		local side=rival.y>=b.y and -1 or 1
		return self:approachBall(frame,me,bot,clamp(b.x+attack*48,-330,330),
			clamp(b.y+side*(48+self:random(bot)*24),-142,142))
	end
	local humanPassBonus=pass and not pass.isBot and 0.14 or 0
	if pass and passScore and passScore>28 and goalDistance>92
		and self:random(bot)<clamp(0.22+(bot.skill-0.5)*0.9+humanPassBonus,0.15,0.42) then
		return self:approachBall(frame,me,bot,pass.x,pass.y)
	end
	if goalDistance<205 or (goalDistance<285 and (not pass or self:random(bot)<0.32)) then
		local noise=10+(0.56-bot.skill)*34
		local shotY=clamp((self:random(bot)-0.5)*noise*2,-52,52)
		return self:approachBall(frame,me,bot,goalX,shotY)
	end
	local upper,lower=0,0
	for _,opponent in ipairs(opponents) do
		if opponent.x*attack>b.x*attack then
			if opponent.y>=b.y then upper+=1 else lower+=1 end
		end
	end
	local lane=upper<=lower and -1 or 1
	return self:approachBall(frame,me,bot,clamp(b.x+attack*(92+self:random(bot)*34),-330,330),
		clamp(b.y+lane*(52+self:random(bot)*22),-135,135))
end

function BotAI:defend(frame,me,bot,attack,carrier,mateDistance)
	local b=frame.ball
	local ownGoal=attack==1 and self.profile.Goals.leftX or self.profile.Goals.rightX
	-- Keep clamp bounds ordered for both attack directions. The previous
	-- expression passed (higher, lower) on blue, which mirrored its defense
	-- incorrectly and sent blue defenders toward their own goal.
	local goalSide=ownGoal+attack*42
	local tx=clamp(b.x-attack*82,math.min(goalSide,b.x),math.max(goalSide,b.x))
	local ty=clamp(b.y+bot.lane*32,-135,135)
	if carrier then
		local carrierGoalSide=ownGoal+attack*34
		tx=clamp(carrier.x-attack*42,math.min(carrierGoalSide,carrier.x),math.max(carrierGoalSide,carrier.x))
		ty=clamp(carrier.y+bot.lane*28,-140,140)
	end
	if b.vx*attack < -0.35 then
		local lineX=ownGoal+attack*84
		local t=(lineX-b.x)/b.vx
		if t>0 and t<90 then tx=lineX;ty=clamp(b.y+b.vy*t,-145,145) end
	end
	if mateDistance<48 then
		local coverGoalSide=ownGoal+attack*55
		local coverBallSide=b.x-attack*25
		local coverTarget=b.x-attack*115
		tx=clamp(coverTarget,math.min(coverGoalSide,coverBallSide),math.max(coverGoalSide,coverBallSide))
		ty=clamp(b.y+bot.lane*72,-138,138)
	end
	return self:steer(me,{x=tx,y=ty},bot,frame.tick)
end

function BotAI:decide(frame,bot)
	local me=frame.players[bot.slot]
	if not me then return {x=0,y=0,kick=false} end
	if frame.phase=="finished" then
		local target=bot.restTarget
		if not target or frame.tick >= (bot.restUntil or 0)
			or dist(me.x-target.x,me.y-target.y)<12 then
			local attack=bot.team=="red" and 1 or -1
			target={x=-attack*(120+self:random(bot)*130),y=-85+self:random(bot)*170}
			bot.restTarget=target
			bot.restUntil=frame.tick+45+math.floor(self:random(bot)*90)
		end
		local x,y=self:steer(me,target,bot,frame.tick)
		return {x=x,y=y,kick=false}
	end
	if not frame.ball.enabled or frame.phase~="playing" then return {x=0,y=0,kick=false} end

	local team,attack=bot.team,bot.team=="red" and 1 or -1
	local mates,opponents={},{}
	for _,p in pairs(frame.players) do
		if p.team==team then table.insert(mates,p) else table.insert(opponents,p) end
	end
	local nearestMate,mateDistance=closest(frame.players,frame.ball,
		function(p)return p.team==team and p.slot~=bot.slot end)
	local humanMate,humanMateDistance=closest(frame.players,frame.ball,
		function(p)return p.team==team and p.slot~=bot.slot and not p.isBot end)
	local myDistance=dist(frame.ball.x-me.x,frame.ball.y-me.y)
	-- When a human is already close to the loose ball, let them make the play.
	-- The bot opens a passing angle instead of racing its own teammate.
	local humanHasPriority=humanMate~=nil and humanMateDistance<125
		and humanMateDistance<=myDistance+24
	local carrier,carrierDistance=closest(frame.players,frame.ball)
	local ourPossession=carrier and carrier.team==team and carrierDistance<=38
	local rivalPossession=carrier and carrier.team~=team and carrierDistance<=38

	local scoreFor=frame.score[team] or 0
	local other=team=="red" and "blue" or "red"
	local scoreAgainst=frame.score[other] or 0
	local danger=rivalPossession and frame.ball.x*attack<95 and 1 or 0
	bot.pressure=clamp(bot.pressure*0.965+danger*0.035,0,1)
	-- Opponent strength is a gentle, gradual adjustment (skill remains within ±0.06).
	local desiredSkill=clamp(0.50+(scoreAgainst-scoreFor)*0.012+(bot.pressure-0.25)*0.10,0.44,0.56)
	bot.skill+=(desiredSkill-bot.skill)*0.045

	if frame.kickoffTeam and frame.kickoffTeam~=team then
		local x,y=self:steer(me,self:support(frame,me,bot,attack,nil),bot,frame.tick)
		return {x=x,y=y,kick=false}
	end

	if ourPossession then
		if carrier.slot==bot.slot then
			-- If the human is already close enough to contest the ball, give
			-- them room rather than repeatedly tapping it away from their feet.
			if humanMate and humanMateDistance<=52 then
				local x,y=self:steer(me,self:support(frame,me,bot,attack,humanMate),bot,frame.tick)
				return {x=x,y=y,kick=false}
			end
			return self:attack(frame,me,bot,attack,mates,opponents)
		end
		local supportCarrier=(humanHasPriority and humanMate) or carrier
		local x,y=self:steer(me,self:support(frame,me,bot,attack,supportCarrier),bot,frame.tick)
		return {x=x,y=y,kick=false}
	end

	if rivalPossession then
		-- Select a single presser. A nearby human gets priority; bots close
		-- enough to be level use slot order as a stable tie-breaker.
		local tiedWithMate=nearestMate~=nil and math.abs(mateDistance-myDistance)<=6
		local humanHasPressPriority=humanMate~=nil and humanMateDistance<=myDistance+10
		local shouldCover=humanHasPressPriority or (nearestMate~=nil and (
			mateDistance<myDistance-6
			or (tiedWithMate and (not nearestMate.isBot or nearestMate.slot<bot.slot))
		))
		if shouldCover then
			local cover={
				x=clamp(carrier.x-attack*78,-335,335),
				y=clamp(carrier.y+bot.lane*66,-142,142),
			}
			local x,y=self:steer(me,cover,bot,frame.tick)
			return {x=x,y=y,kick=false}
		end
		local x,y=self:defend(frame,me,bot,attack,carrier,mateDistance)
		return {x=x,y=y,kick=false}
	end

	if humanHasPriority then
		local x,y=self:steer(me,self:support(frame,me,bot,attack,humanMate),bot,frame.tick)
		return {x=x,y=y,kick=false}
	end
	if mateDistance+12<myDistance then
		local x,y=self:steer(me,self:support(frame,me,bot,attack,nearestMate),bot,frame.tick)
		return {x=x,y=y,kick=false}
	end

	local predicted={x=frame.ball.x+frame.ball.vx*3,y=frame.ball.y+frame.ball.vy*3}
	local rival=closest(frame.players,frame.ball,function(p)return p.team~=team end)
	if rival and dist(rival.x-frame.ball.x,rival.y-frame.ball.y)<90 then
		local side=rival.y>=frame.ball.y and -1 or 1
		predicted.y=clamp(predicted.y+side*13,-145,145)
	end
	local x,y=self:steer(me,predicted,bot,frame.tick)
	local kick=myDistance<=me.radius+frame.ball.radius+4 and frame.tick>=bot.nextKick
		and (math.abs(frame.ball.vx)+math.abs(frame.ball.vy)<2.8)
	if kick then bot.nextKick=frame.tick+KICK_RETRY end
	return {x=x,y=y,kick=kick}
end

function BotAI:Step(state,tick,match)
	local result={}
	if next(self.bots)==nil then return result end
	self.history[tick]=capture(state,tick,match)
	for oldTick in pairs(self.history) do if oldTick<tick-HISTORY then self.history[oldTick]=nil end end
	for slot,bot in pairs(self.bots) do
		while bot.pending[1] and bot.pending[1].due<=tick do
			local command=table.remove(bot.pending,1)
			bot.command.x,bot.command.y=command.input.x,command.input.y
			bot.kickUntil=command.input.kick and tick or -1
		end
		if tick>=bot.nextThink then
			local oldView=self.history[tick-OBSERVATION_DELAY]
			if oldView then table.insert(bot.pending,{due=tick+COMMAND_DELAY,input=self:decide(oldView,bot)}) end
			bot.seed=(bot.seed*48271)%2147483647
			bot.nextThink=tick+THINK_MIN+math.floor(bot.seed/2147483647*3)
		end
		result[slot]={x=bot.command.x or 0,y=bot.command.y or 0,kick=tick<=(bot.kickUntil or -1)}
	end
	return result
end
return BotAI
