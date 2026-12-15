-- Phase 2: two matches run in the same server at the same time and share neither state nor traffic.
local Scenario = { title = "Sesiones independientes · dos partidas simultáneas" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local Manager = sim.server.require(folder:WaitForChild("MatchSessionManager"))
	local manager = Manager.Current
	sim:check("sessions: the server publishes its session manager", manager ~= nil)
	if not manager then
		return
	end

	-- This scenario counts sessions from a bare server: the server-kept rooms have their own scenario.
	local Rooms = sim.server.require(folder:WaitForChild("RoomManager"))
	if Rooms.Current then
		Rooms.Current:DisableManaged()
	end

	-- Room A is the default match used by the Hub flow: two humans join through the real menu.
	local a1, a2 = sim:addPlayer("A1"), sim:addPlayer("A2")
	local menuOnly = sim:addPlayer("Menu")
	sim:join(a1, "red", "play")
	sim:join(a2, "blue", "play")
	local main = manager:Get("main")
	sim:check("sessions: the default match exists and is the primary session",
		main ~= nil and manager:Primary() == main and manager:Count() == 1)

	-- Room B is a second session created through the manager; its players are routed there.
	local room, reason = manager:Create("room-b", {})
	sim:check("sessions: a second session can be created", room ~= nil and manager:Count() == 2, tostring(reason))
	local duplicate, duplicateReason = manager:Create("room-b", {})
	sim:check("sessions: a session id cannot be reused", duplicate == nil and duplicateReason == "duplicate-id")

	local b1, b2 = sim:addPlayer("B1"), sim:addPlayer("B2")
	sim:waitUntil(15, function()
		return b1.menu ~= nil and b2.menu ~= nil
	end)
	sim:run(0.5)
	local joinedSession = manager:ResolveForJoin(b1.serverPlayer, "room-b")
	sim:check("sessions: a join request for a room reaches that room", joinedSession == room)
	room:HandleControl(b1.serverPlayer, "join", "red", "both")
	room:HandleControl(b2.serverPlayer, "join", "blue", "both")
	sim:check("sessions: players are members of their own session only",
		room:IsMember(b1.serverPlayer) and room:IsMember(b2.serverPlayer)
			and not main:IsMember(b1.serverPlayer) and not room:IsMember(a1.serverPlayer)
			and main:IsMember(a1.serverPlayer) and main:IsMember(a2.serverPlayer))
	sim:check("sessions: the manager maps each player to the right session",
		manager:SessionOf(a1.serverPlayer) == main and manager:SessionOf(b2.serverPlayer) == room
			and manager:SessionOf(menuOnly.serverPlayer) == nil)
	-- A repeated request must never move a player to another session.
	sim:check("sessions: a joined player keeps their session on a new request",
		manager:ResolveForJoin(a1.serverPlayer, "room-b") == main)
	local missing, missingReason = manager:ResolveForJoin(menuOnly.serverPlayer, "no-such-room")
	sim:check("sessions: an unknown room id is rejected", missing == nil and missingReason == "missing")

	sim:run(6)
	local mainView, roomView = main:Inspect(), room:Inspect()
	sim:check("isolation: each session has its own physics state and ball",
		mainView.state ~= roomView.state and mainView.state.ball ~= roomView.state.ball
			and mainView.localMatch ~= roomView.localMatch)
	sim:check("isolation: each session has its own roster",
		mainView.participants == 2 and roomView.participants == 2
			and mainView.roster.humans == 2 and roomView.roster.humans == 2)
	sim:check("isolation: both matches advance their own clock", mainView.tick > 60 and roomView.tick > 60
		and mainView.tick ~= roomView.tick, string.format("main %d, room %d", mainView.tick, roomView.tick))

	-- Moving the ball in one match must not move it in the other.
	local mainBallX = mainView.state.ball.x
	roomView.state.ball.x = 120
	roomView.state.ball.y = 40
	sim:run(1)
	local afterMain, afterRoom = main:Inspect(), room:Inspect()
	sim:check("isolation: moving the ball in one match does not move the other",
		math.abs(afterMain.state.ball.x - mainBallX) < 1 and afterRoom.state.ball.x > 60,
		string.format("main %.1f, room %.1f", afterMain.state.ball.x, afterRoom.state.ball.x))
	sim:check("isolation: scores are independent", afterMain.score.red == 0 and afterMain.score.blue == 0
		and afterRoom.score.red == 0 and afterRoom.score.blue == 0)

	-- Traffic: members of the default match decode that match's clock; someone in the menu hears nothing.
	local function live(client)
		local meter = sim.network.links[client].meter.down
		local total = 0
		for _, name in ipairs({ "StateStream", "StadiumCue", "StadiumEvent", "Snapshot" }) do
			total += meter[name] and meter[name].messages or 0
		end
		return total
	end
	local beforeMenu = live(menuOnly)
	sim:run(2)
	sim:check("network: a player in no session receives no live match traffic", live(menuOnly) == beforeMenu
		and live(menuOnly) <= 4, tostring(live(menuOnly)))
	sim:check("network: members of the second session receive their match traffic",
		live(b1) > 0 and live(b2) > 0)
	local decoded = a1.state and a1.state.tick
	sim:check("network: a member of the default match decodes that match's clock, not the other's",
		decoded ~= nil and math.abs(decoded - main:Tick()) <= 20 and math.abs(decoded - room:Tick()) > 20,
		string.format("decoded %s, main %d, room %d", tostring(decoded), main:Tick(), room:Tick()))

	-- Closing one session releases its players and leaves the other one running.
	local mainTickBefore = main:Tick()
	local closed, closeReason = manager:Destroy("room-b", "test")
	sim:run(1.5)
	sim:check("lifecycle: a room session can be closed", closed == true and manager:Count() == 1
		and manager:Get("room-b") == nil, tostring(closeReason))
	sim:check("lifecycle: closing a session releases its members",
		manager:SessionOf(b1.serverPlayer) == nil and room:Inspect().destroyed == true
			and room:ParticipantCount() == 0)
	sim:check("lifecycle: the other match keeps running and keeps its players",
		main:Tick() > mainTickBefore + 60 and main:IsMember(a1.serverPlayer) and main:IsMember(a2.serverPlayer))
	local primaryClosed, primaryReason = manager:Destroy("main", "test")
	sim:check("lifecycle: the default match cannot be closed", primaryClosed == false and primaryReason == "primary")

	-- Capacity and registry integration.
	for index = 1, 4 do
		manager:Create("fill-" .. index, {})
	end
	local over, overReason = manager:Create("one-too-many", {})
	sim:check("capacity: the server caps live sessions", manager:Count() == 5 and over == nil
		and overReason == "session-limit", tostring(manager:Count()))
	for index = 1, 4 do
		manager:Destroy("fill-" .. index, "test")
	end
	local hooks = manager:RegistryHooks()
	local created = hooks.createSession("hook-room", { name = "Hook" })
	sim:check("registry: createSession hook builds a session", created == true and manager:Get("hook-room") ~= nil)
	hooks.closeSession("hook-room", "match-finished")
	sim:check("registry: closeSession hook removes it once", manager:Get("hook-room") == nil
		and manager:Count() == 1)
	sim:run(1)
	sim:check("simulator: prediction history stays isolated by match id", sim.truthCollisions == 0,
		tostring(sim.truthCollisions) .. " ambiguous history ticks")
end

return Scenario
