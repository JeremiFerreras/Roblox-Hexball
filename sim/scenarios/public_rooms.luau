local Scenario = { title = "Salas públicas · capacidad y ciclo de vida" }

function Scenario.run(sim)
	local root = sim.server.service("ServerScriptService")
	local folder = root:WaitForChild("SimpleSoccerServerCore")
	local Registry = sim.server.require(folder:WaitForChild("PublicRoomRegistry"))

	local clock = 100
	local nextId = 0
	local created, started, closed = {}, {}, {}
	local registry = Registry.new({
		maxPublicRooms = 4,
		maxPlayersPerRoom = 8,
		finishedRetentionSeconds = 8,
		now = function() return clock end,
		newId = function()
			nextId += 1
			return "public-test-" .. tostring(nextId)
		end,
		createSession = function(id, config)
			created[id] = config
			return true
		end,
		startSession = function(id, view)
			started[id] = view.playerCount
			return true
		end,
		closeSession = function(id, reason)
			closed[id] = reason
		end,
	})

	local first = registry:createPublic(101, "  Cancha Norte  ", "Capitán")
	sim:check("rooms: public room has a stable ID and waiting state",
		first ~= nil and first.id == "public-test-1" and first.status == "waiting")
	sim:check("rooms: creator owns the first player slot",
		first ~= nil and first.ownerUserId == 101 and first.playerCount == 1
			and first.members[1].userId == 101 and first.members[1].role == "player")
	sim:check("rooms: room names are normalized",
		first ~= nil and first.name == "Cancha Norte")

	for id = 102, 108 do
		local joined = registry:join(first.id, id, "player", "Jugador " .. tostring(id))
		sim:check("rooms: player joins public room", joined ~= nil, tostring(id))
	end
	local full = registry:get(first.id)
	local overflow, overflowReason = registry:join(first.id, 109, "player", "Noveno")
	sim:check("rooms: room enforces an eight-player cap",
		full.playerCount == 8 and full.openSlots == 0 and overflow == nil and overflowReason == "room-full")

	local spectator = registry:join(first.id, 110, "spectator", "Espectador")
	sim:check("rooms: spectator does not consume a player slot",
		spectator ~= nil and spectator.playerCount == 8 and spectator.spectatorCount == 1)
	local wrongHost, hostReason = registry:start(first.id, 102)
	sim:check("rooms: only the creator can start a waiting room",
		wrongHost == nil and hostReason == "host-only")
	local startedRoom = registry:start(first.id, 101)
	sim:check("rooms: host starts one authoritative session",
		startedRoom ~= nil and startedRoom.status == "active" and started[first.id] == 8)

	local left, leftView = registry:leave(first.id, 101)
	local afterHostLeaves = registry:get(first.id)
	sim:check("rooms: active match survives its creator leaving",
		left == true and type(leftView) == "table" and afterHostLeaves.status == "active"
			and afterHostLeaves.ownerUserId == nil and closed[first.id] == nil)
	local late = registry:join(first.id, 111, "player", "Entrada tardía")
	sim:check("rooms: late joining uses the freed player capacity",
		late ~= nil and late.playerCount == 8 and late.openSlots == 0)

	local second = registry:createPublic(201, "Cancha Sur", "Anfitrión 2")
	local waitingJoin = registry:join(second.id, 202, "player", "Invitado 2")
	local hostLeft, transferView = registry:leave(second.id, 201)
	sim:check("rooms: waiting-room host transfers ownership safely",
		hostLeft == true and transferView.ownerUserId == 202 and registry:get(second.id).status == "waiting")

	local third = registry:createPublic(301, "Cancha Este", "Anfitrión 3")
	local fourth = registry:createPublic(401, "Cancha Oeste", "Anfitrión 4")
	local fifth, limitReason = registry:createPublic(501, "Quinta", "Anfitrión 5")
	sim:check("rooms: the server caps public rooms at four",
		third ~= nil and fourth ~= nil and fifth == nil and limitReason == "room-limit"
			and #registry:listPublic() == 4)

	local finishOk = registry:finish(first.id, { red = 2, blue = 1 })
	sim:check("rooms: finished match closes its session once",
		finishOk == true and closed[first.id] == "match-finished" and registry:get(first.id).status == "finished")
	local listedFinished = false
	for _, room in ipairs(registry:listPublic()) do
		if room.id == first.id then listedFinished = true end
	end
	sim:check("rooms: finished rooms disappear from the public browser", not listedFinished)

	sim:check("rooms: the players of a finished match are free at once",
		registry:getRoomIdForPlayer(first.ownerUserId) == nil)

	-- The history card is retained briefly, but its former live slot is immediately reusable.
	local replacement = registry:createPublic(501, "Cancha Nueva", "Anfitrión 5")
	sim:check("rooms: finished history does not consume a live public-room slot",
		replacement ~= nil and #registry:listPublic() == 4)

	clock += 9
	registry:prune()
	sim:check("rooms: finished metadata expires after retention",
		registry:get(first.id) == nil and #registry:listPublic() == 4)

	local denied = registry:join("missing-room", 999, "player", "No existe")
	sim:check("rooms: stale room IDs cannot be joined", denied == nil)
	registry:destroy()
	sim:check("rooms: shutdown closes remaining room sessions",
		closed[second.id] == "registry-destroyed" and closed[third.id] == "registry-destroyed"
			and closed[fourth.id] == "registry-destroyed"
			and closed[replacement.id] == "registry-destroyed")
end

return Scenario
