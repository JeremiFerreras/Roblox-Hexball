-- Phase 3: public rooms driven through RoomManager (registry + sessions) on the real server code.
local Scenario = { title = "Salas públicas · ciclo completo sobre sesiones reales" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local Manager = sim.server.require(folder:WaitForChild("MatchSessionManager"))
	local Rooms = sim.server.require(folder:WaitForChild("RoomManager"))
	local sessions, rooms = Manager.Current, Rooms.Current
	rooms:DisableManaged() -- these checks start from an empty server; managed_rooms covers the server-kept rooms
	sim:check("rooms: the server publishes its room manager", sessions ~= nil and rooms ~= nil)
	if not rooms then
		return
	end

	-- Virtual clock for the room layer; the simulator advances it alongside the game.
	local clock = 1000
	rooms.now = function()
		return clock
	end
	rooms.emptyGrace = 3
	local function advance(seconds)
		clock += seconds
		sim:run(seconds)
	end

	local names = { "Host", "P2", "Spec", "Outsider", "C1", "C2", "C3" }
	local c = {}
	for _, name in ipairs(names) do
		c[name] = sim:addPlayer(name)
	end
	sim:waitUntil(20, function()
		for _, client in pairs(c) do
			if client.menu == nil then
				return false
			end
		end
		return true
	end)
	sim:run(0.5)
	local function sp(name)
		return c[name].serverPlayer
	end

	local main = sessions:Get("main")

	-- Create, list, join.
	local view, reason = rooms:Create(sp("Host"), "Cancha Norte")
	sim:check("rooms: a room is created in the waiting state with its own session",
		view ~= nil and view.status == "waiting" and sessions:Get(view.id) ~= nil and sessions:Count() == 2,
		tostring(reason))
	local roomId = view and view.id
	local again, againReason = rooms:Create(sp("Host"), "Otra")
	sim:check("rooms: a player cannot create a second room", again == nil and againReason == "already-in-room")
	local joined = rooms:Join(sp("P2"), roomId, "player")
	local watching = rooms:Join(sp("Spec"), roomId, "spectator")
	sim:check("rooms: players and spectators can join", joined ~= nil and watching ~= nil
		and watching.playerCount == 2 and watching.spectatorCount == 1)
	local listed = rooms:List()
	sim:check("rooms: the live list shows the room with real capacity",
		#listed == 1 and listed[1].id == roomId and listed[1].openSlots == 6)
	sim:check("rooms: only registered players may take a seat",
		rooms:CanSeat(sp("P2"), roomId) == true and rooms:CanSeat(sp("Spec"), roomId) == false
			and rooms:CanSeat(sp("Outsider"), roomId) == false)

	-- Start: host only.
	local nonHost, nonHostReason = rooms:Start(sp("P2"), roomId)
	sim:check("rooms: only the host starts the match", nonHost == nil and nonHostReason == "host-only")
	local started = rooms:Start(sp("Host"), roomId)
	sim:check("rooms: the host starts the room", started ~= nil and started.status == "active")

	-- The spectator watches the room's match: counted, not seated, not a member.
	local watchedSession = sessions:Get(roomId)
	sim:check("spectators: a watcher is counted by the session but holds no seat",
		watchedSession:IsSpectator(sp("Spec")) and not watchedSession:IsMember(sp("Spec"))
			and watchedSession:Inspect().spectators == 1 and sessions:SessionOf(sp("Spec")) == nil)
	sim:check("spectators: the main match has no spectators", main:Inspect().spectators == 0)

	-- Seats: both players sit in the room's match, not in the default one.
	local session = sessions:Get(roomId)
	session:HandleControl(sp("Host"), "join", "red", "both")
	session:HandleControl(sp("P2"), "join", "blue", "both")
	sim:run(1)
	sim:check("rooms: seated players belong to the room session only",
		sessions:SessionOf(sp("Host")) == session and sessions:SessionOf(sp("P2")) == session
			and not main:IsMember(sp("Host")))
	local listedRoom = rooms:List()[1]
	sim:check("rooms: the room's roster reaches its list entry, not the global lab attributes",
		listedRoom ~= nil and listedRoom.roster ~= nil and listedRoom.roster.red == 1 and listedRoom.roster.blue == 1,
		listedRoom and listedRoom.roster and (listedRoom.roster.red .. "/" .. listedRoom.roster.blue) or "nil")
	local lab = sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame")
	sim:check("rooms: the default match's roster attributes are untouched by the room",
		(lab:GetAttribute("RosterRed") or 0) == 0 and (lab:GetAttribute("RosterBlue") or 0) == 0)
	local busy, busyReason = rooms:Create(sp("Host"), "x")
	sim:check("rooms: a seated player cannot start another room", busy == nil)
	local late = rooms:Join(sp("Outsider"), roomId, "player")
	sim:check("rooms: late join of an active room is allowed", late ~= nil and late.playerCount == 3)
	rooms:Leave(sp("Outsider"))

	-- Capacity: four live rooms, the fifth is refused.
	local second = rooms:Create(sp("C1"), "Dos")
	local third = rooms:Create(sp("C2"), "Tres")
	local fourth = rooms:Create(sp("C3"), "Cuatro")
	local fifth, fifthReason = rooms:Create(sp("Outsider"), "Cinco")
	sim:check("capacity: four public rooms exist, the fifth is refused",
		second and third and fourth and fifth == nil and fifthReason == "room-limit" and sessions:Count() == 5,
		tostring(fifthReason))

	-- Waiting room that empties disappears together with its session.
	rooms:Leave(sp("C1"))
	sim:check("cleanup: an emptied waiting room is removed with its session",
		rooms:Registry():get(second.id) == nil and sessions:Get(second.id) == nil and sessions:Count() == 4)

	-- Host leaves a waiting room that still has players: host passes on.
	rooms:Join(sp("Outsider"), third.id, "player")
	rooms:Leave(sp("C2"))
	local passed = rooms:Registry():get(third.id)
	sim:check("rooms: the host role passes to the next player",
		passed ~= nil and passed.ownerUserId == sp("Outsider").UserId and passed.status == "waiting")

	-- A leaving player frees the seat; an active room nobody is in gets finished and closed.
	rooms:Leave(sp("P2"))
	sim:check("rooms: leaving releases the seat", sessions:SessionOf(sp("P2")) == nil and not session:IsMember(sp("P2")))
	rooms:Leave(sp("Host"))
	rooms:Leave(sp("Spec"))
	sim:check("spectators: leaving the room removes the watcher", not watchedSession:IsSpectator(sp("Spec")))
	advance(2)
	sim:check("cleanup: before the grace period the empty active room still exists",
		rooms:Registry():get(roomId) ~= nil and rooms:Registry():get(roomId).status == "active")
	advance(4)
	local gone = rooms:Registry():get(roomId)
	sim:check("cleanup: an empty active room is finished and its session closed",
		(gone == nil or gone.status == "finished") and sessions:Get(roomId) == nil)

	-- End of a match finishes the room exactly once.
	rooms:Start(sp("Outsider"), third.id)
	local thirdSession = sessions:Get(third.id)
	local finished = rooms:OnMatchFinished(thirdSession, { winner = "red" })
	local repeated, repeatedReason = rooms:OnMatchFinished(thirdSession, { winner = "red" })
	sim:check("lifecycle: a finished match finishes its room once",
		finished == true and repeated == false and sessions:Get(third.id) == nil, tostring(repeatedReason))
	local primaryFinish = rooms:OnMatchFinished(main, {})
	sim:check("lifecycle: the default match is never finished by the room layer", primaryFinish == false)

	-- Finished records expire and stop counting against the limit.
	advance(10)
	sim:check("cleanup: finished room records expire", rooms:Registry():get(third.id) == nil)
	rooms:Leave(sp("Outsider"))
	rooms:Leave(sp("C3"))
	sim:run(1)
	sim:check("cleanup: no room sessions are left; the default match kept running",
		sessions:Count() == 1 and sessions:Primary() == main and not main:Inspect().destroyed
			and main:Inspect().participants == 0, tostring(sessions:Count()))
	local reborn = rooms:Create(sp("C1"), "Nueva")
	sim:check("capacity: a new room can be created after the others closed", reborn ~= nil)
	rooms:Leave(sp("C1"))
	sim:run(0.5)
end

return Scenario
