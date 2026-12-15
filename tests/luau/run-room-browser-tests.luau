-- Headless checks for the room browser model (Phase 4 foundation).
--   luau tests/luau/run-room-browser-tests.luau
local Model = require("../../src/ReplicatedStorage/HaxballLab/RoomBrowserModel")
local Net = require("../../src/ReplicatedStorage/HaxballLab/RoomBrowserNet")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function room(id, status, players, extra)
	local view = { id = id, name = "Sala " .. id, status = status, playerCount = players, maxPlayers = 8, spectatorCount = 0 }
	for key, value in pairs(extra or {}) do
		view[key] = value
	end
	return view
end

local model = Model.new()
local changes = 0
model:subscribe(function() changes += 1 end)
check("a new model has no rooms and may create one", #model:rows() == 0 and model:canCreate() == true)

model:applyList({ room("a", "waiting", 3, { ownerName = "Ana" }), room("b", "active", 8, { roster = { red = 4, blue = 4 } }) })
local rows = model:rows()
check("rows follow the server list", #rows == 2 and rows[1].id == "a" and rows[2].id == "b" and changes == 1)
check("occupancy and status texts are ready to draw", rows[1].occupancy == "3/8" and rows[1].statusText == "En espera"
	and rows[2].statusText == "Jugando" and rows[1].ownerName == "Ana")
check("a running room shows its roster, a waiting one its chosen sides", rows[1].rosterText == "0 vs 0"
	and rows[2].rosterText == "4 vs 4")
check("a room with open slots can be played, a full one cannot, only a running one watched",
	rows[1].canPlay == true and rows[2].canPlay == false and rows[2].fullHint ~= nil
		and rows[1].canWatch == false and rows[2].canWatch == true)

model:applyList({ room("a", "waiting", 1), room("b", "waiting", 1), room("c", "waiting", 1), room("d", "waiting", 1) })
local allowed, why = model:canCreate()
check("with four live rooms creating is disabled with an explanation", allowed == false and why == Model.Reasons["room-limit"])

model:applyList({ room("a", "waiting", 1) })
model:setPending("create")
check("while a request is pending nothing can be pressed", model:canCreate() == false and model:rows()[1].canPlay == false
	and model:rows()[1].canWatch == false)
model:applyResult({ action = "create", ok = true, room = { id = "a" } })
check("a successful create records our room and ends pending", model.myRoomId == "a" and model.pending == nil)
check("inside a room we cannot create, play or watch another one", model:canCreate() == false
	and model:rows()[1].isMine == true and model:rows()[1].canPlay == false and model:rows()[1].canWatch == false)

model:applyResult({ action = "join", ok = false, reason = "room-full" })
check("a failed request shows a Spanish message", model.message == Model.Reasons["room-full"])
model:applyResult({ action = "join", ok = false, reason = "session-create-failed:boom" })
check("unknown reasons never leak internals", model.message == "Algo salió mal. Prueba otra vez.")

model:applyList({})
check("when our room disappears the membership ends", model.myRoomId == nil and model:canCreate() == true)
model:applyList({ room("z", "waiting", 2) })
model:applyResult({ action = "join", ok = true, room = { id = "z" } })
model:applyResult({ action = "leave", ok = true })
check("leaving clears the membership", model.myRoomId == nil and model.message == nil)

model:applyList("garbage")
model:applyList({ 5, { name = "no id" }, room("ok", "waiting", 1) })
check("malformed server data is ignored", #model:rows() == 1 and model:rows()[1].id == "ok")
model:applyResult(nil)
check("a nil result is ignored", true)
for reason in pairs(Model.Reasons) do
	check("message for " .. reason .. " is text", type(Model.messageFor(reason)) == "string" and #Model.messageFor(reason) > 3)
end

-- Net wrapper ----------------------------------------------------------------------------------------------------
local sent, clock = {}, 100
local remote = { FireServer = function(_, ...) table.insert(sent, table.pack(...)) end }
local net2model = Model.new()
local net = Net.new({ remote = remote, model = net2model, clock = function() return clock end })
local function tick(seconds) clock += seconds end
check("requestList sends roomList and does not block the buttons", net:requestList() and sent[1][1] == "roomList"
	and net2model.pending == nil)
check("asking for the list never swallows the next press", net:create(string.rep("x", 60)) == true and #sent == 2)
net2model:applyResult({ ok = false })
sent[2] = nil
tick(1)
check("create trims the name to the server limit and marks the request pending",
	net:create(string.rep("x", 60)) and sent[2][1] == "roomCreate" and #sent[2][2] == Net.NAME_LIMIT and net2model.pending == "create")
check("a double press inside the interval is dropped", net:leave() == false and #sent == 2)
tick(1)
net2model:applyResult({ action = "create", ok = true, room = { id = "r1" } })
local blocked, blockedReason = net:create("again")
check("creating while in a room is refused locally with a reason", blocked == false and blockedReason ~= nil and #sent == 2)
check("join sends the room id and a safe role", net:join("r2", "spectator") and sent[3][1] == "roomJoin"
	and sent[3][2] == "r2" and sent[3][3] == "spectator")
tick(1)
net:join("r3", "anything")
check("an unknown role falls back to player", sent[4][3] == "player")
check("a non-string room id is never sent", net:join(5) == false and #sent == 4)
tick(1)
check("start and leave send their orders", net:start() and sent[5][1] == "roomStart")
tick(1)
check("leave sends roomLeave", net:leave() and sent[6][1] == "roomLeave")
check("handle consumes room messages and ignores the rest",
	net:handle("roomList", { room("q", "waiting", 1) }) == true and #net2model.rows(net2model) == 1
		and net:handle("roomResult", { action = "leave", ok = true }) == true and net:handle("joined", 3) == false)

-- Waiting room and entry to the pitch --------------------------------------------------------------------------
local function member(userId, team, name)
	return { userId = userId, role = "player", team = team, displayName = name }
end
local mine = Model.new(7)
local seats = { member(3, "red", "Ana"), member(7, "blue", "Yo") }
mine:applyList({ room("w", "waiting", 2, { ownerUserId = 3, members = seats }) })
local view = mine:myRoom()
check("a waiting row counts the chosen sides", mine:rows()[1].rosterText == "1 vs 1")
check("membership follows the member list", mine.myRoomId == "w" and view ~= nil and view.myTeam == "blue")
check("the waiting room shows both sides and marks host and me", #view.teams.red == 1 and view.teams.red[1].isHost
	and view.teams.blue[1].isYou and view.perTeam == 4)
check("only the host may start; I may switch side", view.canStart == false and view.canSwitch.red == true
	and view.canSwitch.blue == false)
mine:applyList({ room("w", "waiting", 1, { ownerUserId = 7, members = { member(7, "blue", "Yo") } }) })
check("a handed-over host role enables starting", mine:myRoom().canStart == true)
check("no entry while waiting", mine:takeEntry() == nil)
mine:applyList({ room("w", "active", 1, { members = { member(7, "blue", "Yo") } }) })
local entry = mine:takeEntry()
check("the start of my room asks once for my seat", entry ~= nil and entry.roomId == "w" and entry.team == "blue"
	and mine:takeEntry() == nil)
check("a running room I belong to offers re-entry", mine:myRoom().canEnter == true and mine:myRoom().canStart == false)
mine:applyList({})
check("a removed room clears the waiting room", mine:myRoom() == nil)
mine:applyResult({ action = "join", ok = true, room = room("late", "active", 3, { members = { member(7, "red", "Yo") } }) })
local lateEntry = mine:takeEntry()
check("joining a running match asks to choose a side", lateEntry ~= nil and lateEntry.roomId == "late" and lateEntry.team == nil)
local calls = 0
local off = mine:subscribe(function() calls += 1 end)
mine:applyList({})
off()
mine:applyList({})
check("a listener can unsubscribe", calls == 1)

-- Live preview ------------------------------------------------------------------------------------------------
tick(1)
check("watching sends roomWatch and does not block the buttons", net:watch("p1") and sent[#sent][1] == "roomWatch"
	and sent[#sent][2] == "p1" and net2model.watching == "p1" and net2model.pending == nil)
check("pictures of the watched room are kept", net:handle("roomPreview", { id = "p1", red = 2 }) == true
	and net2model.preview.red == 2)
net2model:applyPreview({ id = "other", red = 9 })
check("pictures of another room are ignored", net2model.preview.red == 2)
net2model:applyPreview({ id = "p1", closed = true })
check("a finished room closes the preview with a message", net2model.watching == nil and net2model.preview == nil
	and net2model.message == Model.Reasons["room-finished"])

-- Watching a whole match ----------------------------------------------------------------------------------
local seat = member(7, "red", "Yo")
seat.role = "spectator"
seat.team = nil
mine:applyList({})
mine:applyResult({ action = "join", ok = true, room = room("tv", "active", 2, { members = { seat } }) })
mine:applyList({ room("tv", "active", 2, { members = { seat } }) })
check("joining to watch asks once for the pitch and never for a seat", mine:takeSpectate() == "tv"
	and mine:takeSpectate() == nil and mine:takeEntry() == nil and mine.spectating == "tv")
check("a watcher has no waiting room", mine:myRoom() == nil)
mine:applyResult({ action = "leave", ok = true, room = {} })
check("leaving ends the watching", mine.spectating == nil and mine.myRoomId == nil)
mine:applyResult({ action = "join", ok = true, room = room("tv", "active", 2, { members = { seat } }) })
mine:applyList({})
check("a watched room that disappears ends the watching", mine.spectating == nil and mine:takeSpectate() == nil)

-- A seat kept after a lost connection -----------------------------------------------------------------------
mine:applyList({})
mine:applyReservation({ roomId = "back", name = "Sala de Yo", team = "blue", seconds = 60 }, 100)
local offer = mine:resumeOffer(130)
check("a kept seat is offered with the time left", offer ~= nil and offer.seconds == 30 and offer.name == "Sala de Yo")
check("an expired offer disappears", mine:resumeOffer(160) == nil)
mine:applyResult({ action = "resume", ok = false, reason = "reservation-expired" })
check("a refused return says why and drops the offer", mine.message == Model.Reasons["reservation-expired"]
	and mine:resumeOffer(130) == nil)
local back = room("back", "active", 1, { members = { member(7, "blue", "Yo") } })
back.resumeTeam = "blue"
mine:applyResult({ action = "resume", ok = true, room = back })
local resumed = mine:takeEntry()
check("returning goes straight back to my side", resumed ~= nil and resumed.roomId == "back" and resumed.team == "blue"
	and mine.myRoomId == "back")
mine:applyReservation(false, 100)
check("no kept seat means no offer", mine:resumeOffer(100) == nil)

mine:applyList({ room("held", "active", 7, { reservedCount = 1 }) })
check("a seat kept for someone who dropped is not offered", mine:rows()[1].canPlay == false
	and mine:rows()[1].occupancy == "7/8")

local kept = Model.new(7)
kept:applyList({ room("s1", "active", 2, { managed = true, slot = 1 }), room("s2", "active", 0, { managed = true, slot = 2 }) })
local keptAllowed, keptWhy = kept:canCreate()
check("with server-kept rooms the public create button is off and says why",
	kept:serverManaged() == true and keptAllowed == false and keptWhy == Model.Reasons["managed-only"])
check("server-kept rooms are flagged in their rows", kept:rows()[1].managed == true and kept:rows()[2].managed == true)
check("without server-kept rooms nothing is flagged", Model.new(7):serverManaged() == false)

local withPrivate = Model.new(7)
withPrivate:applyList({
	room("s1", "active", 2, { managed = true, slot = 1 }),
	room("private:ABC234", "waiting", 1, { isPrivate = true, code = "ABC234", lock = "both", ownerName = "Ana", members = {} }),
	room("private:XYZ789", "waiting", 3, { isPrivate = true, code = "XYZ789", lock = "friends", ownerName = "Beto", members = {} }),
})
local prow = withPrivate:rows()[2]
check("a listed private room shows its lock and asks for a password only when it has one",
	prow.isPrivate and prow.lockText == "Amigos y contraseña" and prow.needsPassword == true and prow.code == "ABC234"
	and withPrivate:rows()[3].needsPassword == false and withPrivate:rows()[3].lockText == "Solo amigos")
check("private rows can be joined but not watched", prow.canPlay == true and prow.canWatch == false)
check("private rooms of other servers do not count against the server's own rooms",
	withPrivate:liveCount() == 1 and withPrivate:privateCount() == 2)


do
	local function pick(rooms, myRoom)
		local quick = Model.new()
		quick.myRoomId = myRoom
		quick:applyList(rooms)
		quick.myRoomId = myRoom
		return quick:quickPlayChoice()
	end
	local function members(red, blue)
		local list, id = {}, 0
		for _ = 1, red do id += 1 list[#list + 1] = { userId = id, role = "player", team = "red" } end
		for _ = 1, blue do id += 1 list[#list + 1] = { userId = id, role = "player", team = "blue" } end
		return list
	end
	local function pub(id, slot, red, blue, extra)
		local view = room(id, "waiting", red + blue, { slot = slot, managed = true, members = members(red, blue) })
		for key, value in pairs(extra or {}) do view[key] = value end
		return view
	end
	check("quick play: with no rooms there is nowhere to go", select(2, pick({})) == "no-room-available")
	check("quick play: everything empty goes to room 1", pick({ pub("r2", 2, 0, 0), pub("r1", 1, 0, 0), pub("r3", 3, 0, 0) }) == "r1")
	check("quick play: more people wins", pick({ pub("r1", 1, 1, 0), pub("r2", 2, 2, 2) }) == "r2")
	-- 2 people against 2 bots (a running match: roster counts the bots) against 2 against 2 people.
	local withBots = room("r1", "active", 2, { slot = 1, managed = true, roster = { red = 4, blue = 4, redBots = 2, blueBots = 2 },
		members = members(1, 1) })
	check("quick play: bots are not people", pick({ withBots, pub("r2", 2, 2, 2) }) == "r2")
	check("quick play: same people, the better balance wins", pick({ pub("r1", 1, 3, 0), pub("r2", 2, 2, 1) }) == "r2")
	check("quick play: a tie goes to the lowest slot even when listed later", pick({ pub("r2", 2, 1, 1), pub("r1", 1, 1, 1) }) == "r1")
	check("quick play: full rooms, finished rooms and private rooms are skipped",
		pick({ pub("r1", 1, 4, 4), room("r2", "finished", 2, { slot = 2 }), pub("r3", 3, 1, 0, { isPrivate = true }), pub("r4", 4, 0, 1) }) == "r4")
	check("quick play: seats kept for players who lost connection are not on offer",
		pick({ pub("r1", 1, 3, 4, { reservedCount = 1 }), pub("r2", 2, 0, 0) }) == "r2")
	check("quick play: a side with no human seat left cannot be joined",
		select(1, pick({ pub("r1", 1, 4, 3, { maxPlayers = 8, playerCount = 7 }) })) == "r1"
			and select(2, pick({ pub("r1", 1, 4, 3) })) == "blue")
	check("quick play: it joins the side with fewer people", select(2, pick({ pub("r1", 1, 1, 2) })) == "red")
	check("quick play: someone already in a room is not sent anywhere", select(2, pick({ pub("r1", 1, 0, 0) }, "r1")) == "already-in-room")
	check("quick play: the roster stands in for members", pick({ room("r1", "active", 0, { slot = 1, roster = { red = 4, blue = 4, redBots = 4, blueBots = 4 } }),
		room("r2", "active", 1, { slot = 2, roster = { red = 4, blue = 4, redBots = 3, blueBots = 4 } }) }) == "r2")
	local fresh = Model.new()
	check("quick play: lists are numbered so a caller can wait for a newer one", (fresh.listRevision or 0) == 0
		and (function() fresh:applyList({}) return fresh.listRevision end)() == 1)
end

print(string.format("ROOM_BROWSER_TESTS_OK passed=%d", passed))
