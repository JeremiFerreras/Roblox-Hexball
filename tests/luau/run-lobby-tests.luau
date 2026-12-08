-- Headless tests for the shared lobby room: layout, physics containment, joining, goals and the wire format.
-- Run with the plain Luau CLI: luau tests/luau/run-lobby-tests.luau
local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local LobbyWorld = require("../../src/ReplicatedStorage/HaxballLab/LobbyWorld")
local Codec = require("../../src/ReplicatedStorage/HaxballLab/NetCodec")
local LobbyRoom = require("../../src/ServerScriptService/HaxballLab/LobbyRoom")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function newRoom()
	return LobbyRoom.new({ Core = Core, Profile = Profile, LobbyWorld = LobbyWorld, Codec = Codec })
end

local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local walk, court = LobbyWorld.Walk, LobbyWorld.Court
local playerRadius = Profile.PhysicsBaseline.active.player.radius
local ballRadius = Profile.PhysicsBaseline.active.ball.radius

-- Layout ---------------------------------------------------------------------------------------
check("lobby holds exactly eight players", LobbyWorld.PlayerCount == 8 and #LobbyWorld.Spawns == 8)
check("the lobby is a big plaza: at least twice the stadium in each direction",
	LobbyWorld.Room.halfWidth >= Profile.Bounds.halfWidth * 2 and LobbyWorld.Room.halfHeight >= Profile.Bounds.halfHeight * 2)
check("walkable area sits inside the view with room for the walls",
	walk.minX > -LobbyWorld.Room.halfWidth and walk.maxX < LobbyWorld.Room.halfWidth
		and walk.minY > -LobbyWorld.Room.halfHeight and walk.maxY < LobbyWorld.Room.halfHeight)
check("a decorated border remains around the walkable area", LobbyWorld.Room.halfHeight - walk.maxY >= 20 and LobbyWorld.Room.halfWidth - walk.maxX >= 20)
check("practice court is smaller than the match pitch",
	(court.maxX - court.minX) < Profile.PlayArea.width and (court.maxY - court.minY) < Profile.PlayArea.height)
check("practice court keeps the match pitch proportions",
	math.abs((court.maxX - court.minX) / (court.maxY - court.minY) - Profile.PlayArea.width / Profile.PlayArea.height) < 0.03
		and math.abs(court.goalHalfHeight / (court.maxY - court.minY) - Profile.Goals.halfHeight / Profile.PlayArea.height) < 0.02)
check("practice court and both goal pockets are inside the walkable area",
	court.minX - court.goalDepth > walk.minX and court.maxX + court.goalDepth < walk.maxX
		and court.minY > walk.minY and court.maxY < walk.maxY)
check("goal mouths fit inside the court height",
	court.centerY - court.goalHalfHeight > court.minY and court.centerY + court.goalHalfHeight < court.maxY)
check("goal mouth is wide enough for the ball", court.goalHalfHeight * 2 >= ballRadius * 2 + 20)
check("goal pocket is deep enough to hold the ball", court.goalDepth >= ballRadius * 2)
check("court is on the right half of the room", court.minX - court.goalDepth > 0)

local spawnsOk, spawnsApart, spawnsOffCourt = true, true, true
for index, spawn in ipairs(LobbyWorld.Spawns) do
	spawnsOk = spawnsOk
		and spawn.x - playerRadius >= walk.minX and spawn.x + playerRadius <= walk.maxX
		and spawn.y - playerRadius >= walk.minY and spawn.y + playerRadius <= walk.maxY
	spawnsOffCourt = spawnsOffCourt and not LobbyWorld.onCourt(spawn.x, spawn.y)
	for other = index + 1, #LobbyWorld.Spawns do
		spawnsApart = spawnsApart and distance(spawn, LobbyWorld.Spawns[other]) >= playerRadius * 2 + 20
	end
end
check("every waiting spot is inside the walkable area", spawnsOk)
check("waiting spots are far enough apart to never overlap", spawnsApart)
check("waiting spots are in the middle of the plaza, away from the court", spawnsOffCourt)

local geometry = LobbyWorld.geometry(Profile)
check("geometry has four room walls, four ball-only backstops and twelve court/net segments",
	#geometry.planes == 8 and #geometry.segments == 12)
local wallsStopPlayers, courtStopsOnlyBall = true, true
for _, plane in ipairs(geometry.planes) do
	local stopsPlayers = bit32.band(Profile.CollisionGroups.red, plane.collisionMask) ~= 0
	if string.find(plane.id, "lobby:wall:", 1, true) then
		wallsStopPlayers = wallsStopPlayers and stopsPlayers
	else
		courtStopsOnlyBall = courtStopsOnlyBall and not stopsPlayers
			and bit32.band(Profile.CollisionGroups.ball, plane.collisionMask) ~= 0
	end
end
for _, segment in ipairs(geometry.segments) do
	courtStopsOnlyBall = courtStopsOnlyBall
		and bit32.band(Profile.CollisionGroups.red, segment.collisionMask) == 0
		and bit32.band(Profile.CollisionGroups.ball, segment.collisionMask) ~= 0
end
check("room walls stop players", wallsStopPlayers)
check("court walls stop the ball but let players walk through", courtStopsOnlyBall)

local world, info = LobbyWorld.newWorld(Core, Profile)
check("ball is the first disc and players follow in slot order",
	world.discs[1] == info.ball and info.playerBase == 1 and world.discs[info.playerBase + 3] == info.players[3])
check("lobby world uses the classic discrete solver without bounds",
	world.config.solverMode == "classicDiscrete" and world.useBounds == false)
check("ball starts at the centre of the practice court",
	info.ball.x == court.centerX and info.ball.y == court.centerY)
check("player discs start disabled until somebody joins", not info.players[1].enabled)

-- Joining and leaving ----------------------------------------------------------------------------
do
	local room = newRoom()
	check("an empty room reports zero players", room:count() == 0 and not room:isFull())
	local slots = {}
	for userId = 101, 108 do
		slots[#slots + 1] = room:join(userId)
	end
	check("eight players fill slots one to eight in order", #slots == 8 and slots[1] == 1 and slots[8] == 8)
	check("the room is full after eight players", room:isFull() and room:count() == 8)
	check("a ninth player is rejected without disturbing anyone", room:join(109) == nil and room:slotOf(105) == 5)
	check("joining twice returns the same slot", room:join(103) == 3)
	local apart = true
	for a = 1, 8 do
		for b = a + 1, 8 do
			apart = apart and distance(room.discs[a], room.discs[b]) >= playerRadius * 2
		end
	end
	check("eight fresh arrivals never spawn overlapping", apart)
	check("leaving frees the slot and disables the disc",
		room:leave(104) == 4 and not room.discs[4].enabled and room.discs[4].ownerUserId == nil and not room:isFull())
	check("leaving twice does nothing", room:leave(104) == nil)
	check("the next arrival takes the lowest free slot", room:join(110) == 4 and room.discs[4].ownerUserId == 110)
end

-- Physics containment ------------------------------------------------------------------------------
-- Players hammer random directions and kicks; nobody and nothing may ever leave its area.
do
	math.randomseed(7)
	local room = newRoom()
	for userId = 1, 8 do
		room:join(userId)
	end
	local outsidePlayer, ballEscaped = nil, nil
	local inputs = {}
	local worstBallX, worstBallY = 0, 0
	for tick = 1, 20000 do
		if tick % 20 == 1 then
			for slot = 1, 8 do
				-- Half of the players chase the ball, the rest wander; everybody kicks often.
				local disc = room.discs[slot]
				if slot % 2 == 0 then
					local dx, dy = room.ball.x - disc.x, room.ball.y - disc.y
					inputs[slot] = {
						x = dx > 4 and 1 or dx < -4 and -1 or 0,
						y = dy > 4 and 1 or dy < -4 and -1 or 0,
						kick = math.random() < 0.6,
					}
				else
					inputs[slot] = { x = math.random(-1, 1), y = math.random(-1, 1), kick = math.random() < 0.5 }
				end
			end
		end
		room:step(inputs)
		for slot = 1, 8 do
			local disc = room.discs[slot]
			if disc.x < walk.minX - 0.01 or disc.x > walk.maxX + 0.01 or disc.y < walk.minY - 0.01 or disc.y > walk.maxY + 0.01 then
				outsidePlayer = outsidePlayer or string.format("tick %d slot %d at %.1f,%.1f", tick, slot, disc.x, disc.y)
			end
		end
		local ball = room.ball
		local inside = ball.x >= court.minX - court.goalDepth - 0.01 and ball.x <= court.maxX + court.goalDepth + 0.01
			and ball.y >= court.minY - 0.01 and ball.y <= court.maxY + 0.01
		if not inside then
			ballEscaped = ballEscaped or string.format("tick %d ball at %.1f,%.1f", tick, ball.x, ball.y)
		end
		worstBallX = math.max(worstBallX, math.abs(ball.x - court.centerX))
		worstBallY = math.max(worstBallY, math.abs(ball.y - court.centerY))
	end
	check("20000 ticks of chaos: no player ever leaves the room (" .. tostring(outsidePlayer) .. ")", outsidePlayer == nil)
	check("20000 ticks of chaos: the ball never leaves the practice court (" .. tostring(ballEscaped) .. ")", ballEscaped == nil)
	check("the ball really was played around the court", worstBallX > 60 and worstBallY > 30)
	check("the lobby produced goals while being played", room.goals >= 1)
end

-- Players walk in and out of the court; only the ball is held back.
do
	local room = newRoom()
	local slot = room:join(1)
	local disc = room.discs[slot]
	room.ball.x, room.ball.y = court.centerX, court.maxY - 12 -- park the ball away from the path
	local enteredCourt, crossedLine = false, false
	for _ = 1, 1500 do
		-- Walk right along the line y = court.centerY, straight through the left goal pocket and court.
		local dy = court.centerY - disc.y
		room:step({ [slot] = { x = 1, y = math.abs(dy) > 3 and (dy > 0 and 1 or -1) or 0, kick = false } })
		if disc.x > court.minX + 40 and LobbyWorld.onCourt(disc.x, disc.y) then
			enteredCourt = true
		end
		if disc.x > court.maxX - 30 then
			crossedLine = true
		end
	end
	check("a player can walk onto the practice court", enteredCourt)
	check("a player can cross the whole court", crossedLine)
end

-- Kicking and the practice goals ------------------------------------------------------------------------
do
	local room = newRoom()
	local slot = room:join(1)
	local disc, ball = room.discs[slot], room.ball
	-- Stand just left of the ball and kick it towards the right goal mouth.
	disc.x, disc.y = ball.x - 24, ball.y
	local before = ball.x
	local kicked = false
	for tick = 1, 30 do
		local result = room:step({ [slot] = { x = tick < 3 and 1 or 0, y = 0, kick = tick >= 2 and tick <= 4 } })
		for _, event in ipairs(result.physicsEvents) do
			kicked = kicked or (event.kind == "kick" and event.targetId == "ball")
		end
	end
	check("an accepted kick is reported as a physics event", kicked)
	check("a kick sends the ball away from the player", ball.x > before + 5 and math.abs(ball.vx) > 0.5)
	check("the toucher is remembered as the last touch", room.lastTouch ~= nil and room.lastTouch.playerId == slot)
end

do
	local room = newRoom()
	local slot = room:join(1)
	local disc, ball = room.discs[slot], room.ball
	-- A ball rolling into the right pocket is a goal, once, and then the ball returns to the centre.
	ball.x, ball.y, ball.vx, ball.vy = court.maxX - 30, court.centerY, 3, 0
	disc.x, disc.y = -300, 0
	local goals, firstGoal, lastSide = 0, nil, nil
	for tick = 1, LobbyRoom.GoalResetTicks + 20 do
		local result = room:step({})
		if result.goal then
			goals += 1
			firstGoal = firstGoal or tick
			lastSide = result.goal.side
		end
	end
	check("the ball rolling into the right pocket scores exactly once", goals == 1 and lastSide == "right")
	check("the goal is published as a blue-side lastGoal", room.lastGoal ~= nil and room.lastGoal.team == "blue")
	check("the ball returns to the centre of the court after a goal",
		ball.x == LobbyWorld.BallSpawn.x and ball.y == LobbyWorld.BallSpawn.y and ball.vx == 0 and ball.vy == 0)
	-- Left pocket, after the cooldown has run out.
	for _ = 1, LobbyRoom.GoalCooldownTicks do
		room:step({})
	end
	ball.x, ball.y, ball.vx, ball.vy = court.minX + 30, court.centerY, -3, 0
	local leftGoal = false
	for _ = 1, 60 do
		local result = room:step({})
		leftGoal = leftGoal or (result.goal ~= nil and result.goal.side == "left")
	end
	check("a second goal in the left pocket is celebrated once the cooldown ends", leftGoal and room.lastGoal.team == "red")
	check("goals are counted", room.goals == 2)
end

do
	-- A ball in the net must not score twice while it is still there.
	local room = newRoom()
	room:join(1)
	room.ball.x, room.ball.y, room.ball.vx, room.ball.vy = court.maxX + 12, court.centerY, 0, 0
	local goals = 0
	for _ = 1, 100 do
		local result = room:step({})
		if result.goal then
			goals += 1
		end
	end
	check("a ball sitting in the net scores only once", goals == 1)
end

-- Strong kicks into every wall ---------------------------------------------------------------------------------
do
	local contained = true
	local directions = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }
	for _, direction in ipairs(directions) do
		local room = newRoom()
		local slot = room:join(1)
		local disc, ball = room.discs[slot], room.ball
		for _ = 1, 40 do
			-- Park the player against the ball on the opposite side, then run into it and kick repeatedly.
			disc.x, disc.y = ball.x - direction[1] * 22, ball.y - direction[2] * 22
			disc.vx, disc.vy = direction[1] * 3, direction[2] * 3
			for tick = 1, 12 do
				room:step({ [slot] = { x = direction[1], y = direction[2], kick = tick % 2 == 1 } })
				if ball.x < court.minX - court.goalDepth - 0.01 or ball.x > court.maxX + court.goalDepth + 0.01
					or ball.y < court.minY - 0.01 or ball.y > court.maxY + 0.01 then
					contained = false
				end
			end
		end
	end
	check("repeated hard kicks in eight directions never push the ball out of the court", contained)
end

-- Team plates ----------------------------------------------------------------------------------------------------
do
	local red, blue = LobbyWorld.Plates.red, LobbyWorld.Plates.blue
	check("both plates sit inside the walkable floor",
		red.minX >= walk.minX and blue.maxX <= walk.maxX and red.minY >= walk.minY and red.maxY <= walk.maxY
			and blue.minY >= walk.minY and blue.maxY <= walk.maxY)
	check("the plates are at the top centre, mirrored around the middle",
		red.maxX < 0 and blue.minX > 0 and red.minX == -blue.maxX and red.maxX == -blue.minX and red.minY > court.maxY)
	check("the plates do not overlap each other or the practice court",
		red.maxX < blue.minX and blue.minY > court.maxY and red.minY > court.maxY)
	check("plates are large enough to stand on", red.maxX - red.minX >= playerRadius * 4 and red.maxY - red.minY >= playerRadius * 3)
	check("the waiting spots are not on a plate", (function()
		for _, spawn in ipairs(LobbyWorld.Spawns) do
			if LobbyWorld.plateAt(spawn.x, spawn.y) then return false end
		end
		return true
	end)())
	check("plateAt tells red from blue and the open floor",
		LobbyWorld.plateAt(-70, 430) == "red" and LobbyWorld.plateAt(70, 430) == "blue" and LobbyWorld.plateAt(0, 430) == nil
			and LobbyWorld.plateAt(-300, 0) == nil)

	local room = newRoom()
	local slot = room:join(1)
	local disc = room.discs[slot]
	local function stand(x, y, ticks)
		local fired
		for _ = 1, ticks do
			disc.x, disc.y, disc.vx, disc.vy = x, y, 0, 0
			local result = room:step({})
			for _, plate in ipairs(result.plates) do fired = plate end
		end
		return fired
	end
	check("walking across a plate does not fire", stand(-70, 430, LobbyRoom.PlateDwellTicks - 1) == nil)
	stand(-300, 0, 2)
	local fired = stand(-70, 430, LobbyRoom.PlateDwellTicks)
	check("standing on the red plate fires once with the team, slot and user",
		fired ~= nil and fired.team == "red" and fired.slot == slot and fired.userId == 1)
	check("it does not fire again while the player stays on it", stand(-70, 430, 120) == nil)
	stand(-300, 0, 2)
	check("stepping off re-arms the plate", stand(70, 430, LobbyRoom.PlateDwellTicks) ~= nil)
	stand(-300, 0, 2)
	room:leave(1)
	check("a player who left cannot fire plates", stand(-70, 430, 60) == nil)
end

-- Treadmill, statue and cones ----------------------------------------------------------------------------------
do
	local belt = LobbyWorld.Belt
	check("the treadmill has ten levels", belt.levels == 10)
	check("the treadmill is inside the walkable area and away from the court",
		belt.minX > walk.minX and belt.maxX < walk.maxX and belt.minY > walk.minY and belt.maxY < walk.maxY
			and belt.maxX < court.minX - court.goalDepth)
	check("the treadmill is wide enough to run on", belt.maxX - belt.minX >= 200 and belt.maxY - belt.minY >= playerRadius * 2 + 20)
	check("level 10 stays just below the runner's own acceleration, so you can still hold your place",
		-LobbyWorld.beltPush(10) < Profile.PhysicsBaseline.active.player.acceleration and -LobbyWorld.beltPush(10) > 0)
	check("each level pushes harder than the one before", (function()
		for level = 2, 10 do
			if not (LobbyWorld.beltPush(level) < LobbyWorld.beltPush(level - 1)) then return false end
		end
		return true
	end)())
	check("the push is towards -x (backwards for a runner heading +x)", LobbyWorld.beltPush(1) < 0)
	check("belt levels are clamped to 1..10 and bad values fall back to 1",
		LobbyWorld.clampBeltLevel(0) == 1 and LobbyWorld.clampBeltLevel(11) == 10 and LobbyWorld.clampBeltLevel(5.4) == 5
			and LobbyWorld.clampBeltLevel(0 / 0) == 1 and LobbyWorld.clampBeltLevel(nil) == 1 and LobbyWorld.clampBeltLevel("7") == 1)
	check("onBelt tells the belt from the open floor",
		LobbyWorld.onBelt(-580, 95) and not LobbyWorld.onBelt(-580, 200) and not LobbyWorld.onBelt(0, 95)
			and not LobbyWorld.onBelt(belt.maxX + 1, 95))
	local spawnsClear = true
	for _, spawn in ipairs(LobbyWorld.Spawns) do
		spawnsClear = spawnsClear and not LobbyWorld.onBelt(spawn.x, spawn.y)
	end
	check("nobody spawns on the treadmill", spawnsClear)

	local obstaclesOk, obstaclesApart, obstaclesClear = true, true, true
	for index, obstacle in ipairs(LobbyWorld.Obstacles) do
		obstaclesOk = obstaclesOk and obstacle.x - obstacle.radius > walk.minX + playerRadius * 2
			and obstacle.x + obstacle.radius < walk.maxX - playerRadius * 2
			and obstacle.y - obstacle.radius > walk.minY + playerRadius * 2
			and obstacle.y + obstacle.radius < walk.maxY - playerRadius * 2
		for other = index + 1, #LobbyWorld.Obstacles do
			local o = LobbyWorld.Obstacles[other]
			obstaclesApart = obstaclesApart and distance(obstacle, o) >= obstacle.radius + o.radius + playerRadius * 2 + 4
		end
		for _, spawn in ipairs(LobbyWorld.Spawns) do
			obstaclesClear = obstaclesClear and distance(obstacle, spawn) >= obstacle.radius + playerRadius + 20
		end
		obstaclesClear = obstaclesClear and not LobbyWorld.onBelt(obstacle.x, obstacle.y) and not LobbyWorld.onCourt(obstacle.x, obstacle.y)
	end
	check("obstacles leave a lane for players on every side", obstaclesOk)
	check("a player disc can always pass between two obstacles", obstaclesApart)
	check("obstacles never sit on a waiting spot, the belt or the court", obstaclesClear)
	check("there is a statue and a row of six cones", #LobbyWorld.Obstacles == 7 and LobbyWorld.Obstacles[1].kind == "statue")

	local obstacleWorld, obstacleInfo = LobbyWorld.newWorld(Core, Profile)
	local first = obstacleWorld.discs[1 + LobbyWorld.PlayerCount + 1]
	check("fixed obstacles are added after the eight players, as massless posts",
		#obstacleWorld.discs == 1 + LobbyWorld.PlayerCount + #LobbyWorld.Obstacles and first.kind == "post" and first.invMass == 0
			and obstacleWorld.discs[obstacleInfo.playerBase + 8] == obstacleInfo.players[8])

	-- A runner walks straight into the statue and the cone line: never through.
	local room = newRoom()
	local slot = room:join(1)
	local disc = room.discs[slot]
	local statue = LobbyWorld.Obstacles[1]
	disc.x, disc.y = statue.x, statue.y - 120
	local closest = math.huge
	for _ = 1, 240 do
		room:step({ [slot] = { x = 0, y = 1, kick = false } })
		closest = math.min(closest, distance(disc, statue))
	end
	check("a player running into the statue is stopped by it", closest >= statue.radius + playerRadius - 1)
	local cone = LobbyWorld.Obstacles[3]
	disc.x, disc.y, disc.vx, disc.vy = cone.x, cone.y - 100, 0, 0
	closest = math.huge
	for _ = 1, 240 do
		room:step({ [slot] = { x = 0, y = 1, kick = false } })
		closest = math.min(closest, distance(disc, cone))
	end
	check("a player running into a cone is stopped by it", closest >= cone.radius + playerRadius - 1)
	-- The ball bounces off a cone too.
	local ballRoom = newRoom()
	ballRoom:join(1)
	local ball = ballRoom.ball
	ball.x, ball.y, ball.vx, ball.vy = cone.x, cone.y - 60, 0, 3
	local ballClosest = math.huge
	for _ = 1, 60 do
		ballRoom:step({})
		ballClosest = math.min(ballClosest, distance(ball, cone))
		if ball.y < -480 then break end
	end
	check("the ball cannot pass through a cone", ballClosest >= cone.radius + ballRadius - 1.5)
end

do
	-- Standing still on the belt carries the player back, harder at higher levels.
	local function drift(level, input)
		local room = newRoom()
		local slot = room:join(1)
		room.beltLevel = level
		local disc = room.discs[slot]
		local belt = LobbyWorld.Belt
		disc.x, disc.y, disc.vx, disc.vy = belt.maxX - 20, (belt.minY + belt.maxY) / 2, 0, 0
		local startX = disc.x
		for _ = 1, 40 do
			room:step({ [slot] = { x = input, y = 0, kick = false } })
		end
		return disc.x - startX, room
	end
	local d1 = drift(1, 0)
	local d5 = drift(5, 0)
	local d10 = drift(10, 0)
	check("an idle runner is carried backwards", d1 < -0.5)
	check("a higher level carries the runner back faster", d10 < d5 and d5 < d1)
	local run10 = drift(10, 1)
	local run1 = drift(1, 1)
	check("running forward gets you ahead at level 1 and barely at level 10", run1 > 20 and run10 < run1 and run10 > -10)
	-- Off the belt there is no push at all.
	local room = newRoom()
	local slot = room:join(1)
	local disc = room.discs[slot]
	room.beltLevel = 10
	disc.x, disc.y, disc.vx, disc.vy = 0, 200, 0, 0
	for _ = 1, 40 do
		room:step({})
	end
	check("the belt does nothing to a player standing next to it", disc.x == 0 and disc.vx == 0)
	check("the push is cleared as soon as the player leaves the belt", disc.gravityX == 0)

	-- Changing the speed.
	local r = newRoom()
	local s1, s2 = r:join(1), r:join(2)
	local belt = LobbyWorld.Belt
	r.discs[s1].x, r.discs[s1].y = (belt.minX + belt.maxX) / 2, (belt.minY + belt.maxY) / 2
	check("the belt starts at level 1", r.beltLevel == 1)
	check("a runner on the belt raises the level by one", r:changeBelt(1, 1) == 2 and r.beltLevel == 2)
	check("and lowers it by one", r:changeBelt(1, -1) == 1)
	check("the level cannot go below 1", r:changeBelt(1, -1) == nil and r.beltLevel == 1)
	for _ = 1, 9 do
		r:changeBelt(1, 1)
	end
	check("the level tops out at 10", r.beltLevel == 10 and r:changeBelt(1, 1) == nil and r.beltLevel == 10)
	check("somebody not on the belt cannot change the speed", r:changeBelt(2, -1) == nil and r.beltLevel == 10)
	check("a stranger who is not in the room cannot change it", r:changeBelt(999, -1) == nil)
	check("only +1 and -1 are accepted", r:changeBelt(1, 0) == nil and r:changeBelt(1, 5) == nil and r:changeBelt(1, nil) == nil
		and r:changeBelt(1, "1") == nil and r.beltLevel == 10)
	-- The belt keeps its speed while somebody runs, then goes back to level 1 shortly after they leave.
	local held = true
	for _ = 1, LobbyRoom.BeltIdleTicks * 2 do
		r.discs[s1].x, r.discs[s1].y = (belt.minX + belt.maxX) / 2, (belt.minY + belt.maxY) / 2
		r:step({})
		held = held and r.beltLevel == 10
	end
	check("the belt keeps its level while somebody is on it", held)
	r.discs[s1].x, r.discs[s1].y = 0, 200
	local reset, resetTick = nil, nil
	for tick = 1, LobbyRoom.BeltIdleTicks + 30 do
		local result = r:step({})
		if result.beltLevel and not reset then
			reset, resetTick = result.beltLevel, tick
		end
	end
	check("it returns to level 1 once the belt has been empty for two seconds",
		reset == 1 and r.beltLevel == 1 and resetTick >= LobbyRoom.BeltIdleTicks - 1 and resetTick <= LobbyRoom.BeltIdleTicks + 1)
	check("it does not announce a reset when nothing changed", r:step({}).beltLevel == nil)
end

-- Wire format ---------------------------------------------------------------------------------------------------
do
	local room = newRoom()
	for userId = 11, 13 do
		room:join(userId)
	end
	room.ball.x, room.ball.y, room.ball.vx, room.ball.vy = 200.5, -60.25, 1.5, -0.75
	for tick = 1, 5 do
		room:step({ [1] = { x = 1, y = 0, kick = false } })
	end
	room.lastGoal = { team = "blue", tick = 4 }
	local snapshot = room:snapshot(function(slot)
		return slot * 10
	end)
	check("the lobby snapshot is a full eight-player core state", snapshot.coreMode and #snapshot.players == 8
		and snapshot.matchPhase == "playing" and snapshot.matchId == LobbyWorld.Id and snapshot.round == LobbyWorld.Round)
	check("owners are published per slot", snapshot.players[1].ownerUserId == 11 and snapshot.players[3].ownerUserId == 13
		and snapshot.players[4].ownerUserId == nil and snapshot.occupiedPlayerCount == 3)
	local bytes = Codec.encodeState(snapshot)
	check("the lobby state fits the standard state packet", buffer.len(bytes) == Codec.STATE_BYTES)
	local decoded = Codec.decodeState(bytes, snapshot)
	check("the lobby state decodes with its own bootstrap", decoded ~= nil)
	check("decoded ball matches the server ball", decoded ~= nil and decoded.ball.x == snapshot.ball.x and decoded.ball.y == snapshot.ball.y
		and decoded.ball.vx == snapshot.ball.vx and decoded.ball.vy == snapshot.ball.vy)
	check("decoded players keep their position, ack and input", decoded ~= nil
		and decoded.players[1].x == snapshot.players[1].x and decoded.players[2].y == snapshot.players[2].y
		and decoded.players[2].ack == 20 and decoded.players[1].inputMask == Codec.mask(1, 0, false))
	check("decoded goal marker carries the side as a team", decoded ~= nil and decoded.lastGoal ~= nil
		and decoded.lastGoal.team == "blue" and decoded.lastGoal.tick == 4)
	-- NetServer:publish streams the compact v2 packet; the lobby client must decode it with the same bootstrap.
	local v2 = Codec.decodeState(Codec.encodeStateV2(snapshot), snapshot)
	check("the v2 stream packet decodes the lobby state", v2 ~= nil and v2.tick == snapshot.tick
		and math.abs(v2.ball.x - snapshot.ball.x) < 0.01 and v2.players[1].ownerUserId == 11 and v2.players[2].ack == 20)
end

-- Server and client simulate the same room ------------------------------------------------------------------------
do
	local server = newRoom()
	for userId = 1, 4 do
		server:join(userId)
	end
	-- The client prediction builds the world with the same function; stepping identical inputs must agree.
	local clientWorld, clientInfo = LobbyWorld.newWorld(Core, Profile)
	-- Two runners start on the treadmill so the belt push is part of the comparison.
	for slot = 1, 2 do
		local spot = { x = LobbyWorld.Belt.maxX - 40 - slot * 5, y = LobbyWorld.Belt.minY + 25 + slot * 18 }
		server.discs[slot].x, server.discs[slot].y = spot.x, spot.y
	end
	for slot = 1, 4 do
		clientInfo.players[slot].enabled = true
		clientInfo.players[slot].x, clientInfo.players[slot].y = server.discs[slot].x, server.discs[slot].y
	end
	math.randomseed(99)
	local worst = 0
	for tick = 1, 3000 do
		local inputs, serverInputs = {}, {}
		for slot = 1, 4 do
			local input = { x = math.random(-1, 1), y = math.random(-1, 1), kick = math.random() < 0.3 }
			inputs[slot] = { x = input.x, y = input.y, kick = input.kick }
			serverInputs[slot] = { x = input.x, y = input.y, kick = input.kick }
		end
		server:step(serverInputs)
		LobbyWorld.applyBelt(clientWorld, server.beltLevel)
		Core.stepWorld(clientWorld, inputs)
		worst = math.max(worst, distance(server.ball, clientInfo.ball))
		for slot = 1, 4 do
			worst = math.max(worst, distance(server.discs[slot], clientInfo.players[slot]))
		end
	end
	check("server room and client prediction world stay identical over 3000 ticks", worst < 1e-9)
end

print(string.format("LOBBY_TESTS_OK passed=%d", passed))
