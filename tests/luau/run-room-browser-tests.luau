-- Headless checks for the room browser model (Phase 4 foundation).
--   luau tests/luau/run-room-browser-tests.luau
local Model = require("../../src/ReplicatedStorage/HaxballLab/RoomBrowserModel")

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
check("occupancy and status texts are ready to draw", rows[1].occupancy == "3/8" and rows[1].statusText == "EN ESPERA"
	and rows[2].statusText == "JUGANDO" and rows[1].ownerName == "Ana")
check("roster text only when the server sent it", rows[1].rosterText == nil and rows[2].rosterText == "4 vs 4")
check("a room with open slots can be played, a full one cannot, both can be watched",
	rows[1].canPlay == true and rows[2].canPlay == false and rows[2].fullHint ~= nil
		and rows[1].canWatch == true and rows[2].canWatch == true)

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
check("unknown reasons never leak internals", model.message == "No se pudo completar la acción.")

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

print(string.format("ROOM_BROWSER_TESTS_OK passed=%d", passed))
