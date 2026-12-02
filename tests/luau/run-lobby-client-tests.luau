-- Headless test of LobbyClient's enter/leave/decode/predict flow with stubbed Roblox-side dependencies.
local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local LobbyWorld = require("../../src/ReplicatedStorage/HaxballLab/LobbyWorld")
local Codec = require("../../src/ReplicatedStorage/HaxballLab/NetCodec")
local LobbyRoom = require("../../src/ServerScriptService/HaxballLab/LobbyRoom")
local LobbyClient = require("../../src/ReplicatedStorage/HaxballLab/LobbyClient")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function remote(log, name)
	return { FireServer = function(_, ...) table.insert(log, { name = name, ... }) end }
end
local function count(log, name, first)
	local n = 0
	for _, entry in ipairs(log) do
		if entry.name == name and (first == nil or entry[1] == first) then
			n += 1
		end
	end
	return n
end

-- Stubs for the modules that need Roblox's `script.Parent`.
local stub = { resets = {}, restores = {}, kicks = 0, advanced = 0, pushed = 0 }
local NetInputClient = { new = function()
	local self = { matchId = nil, round = nil, pending = {} }
	function self:reset(matchId, round, ack) self.matchId, self.round = matchId, round; table.insert(stub.resets, { matchId, round, ack }) end
	function self:confirm() return true, {} end
	function self:sample(mask) return { mask = mask } end
	function self:packet() return buffer.create(4) end
	return self
end }
local NetPrediction = { new = function(options)
	stub.options = options
	local self = { world = {} }
	function self:restore(s, slot) table.insert(stub.restores, { s.tick, slot }) end
	function self:recordKickEdge() stub.kicks += 1 end
	function self:advance() stub.advanced += 1; return { x = -123, y = 45 }, { x = 9, y = 8 } end
	function self:visual(actor, ball) return actor, ball end
	return self
end }
local SnapshotBuffer = { new = function()
	local self = {}
	function self:push() stub.pushed += 1 return true end
	function self:sample()
		local players = {}
		for slot = 1, 8 do players[slot] = { x = slot, y = -slot } end
		return { players = players, ball = { x = 1, y = 2 } }
	end
	return self
end }

local log, clock = {}, 100
local client = LobbyClient.new({
	remotes = { control = remote(log, "control"), input = remote(log, "input"), state = remote(log, "state") },
	userId = 7,
	Core = Core, Profile = Profile, LobbyWorld = LobbyWorld, Codec = Codec,
	NetInputClient = NetInputClient, NetPrediction = NetPrediction, SnapshotBuffer = SnapshotBuffer,
	clock = function() return clock end,
})
local changes, rendered, localSlots = {}, {}, {}
client.onChanged = function(active) table.insert(changes, active) end
local fullCalls, failCalls = 0, 0
client.onFull = function() fullCalls += 1 end
client.onFailed = function() failCalls += 1 end
local view = {
	setLocalSlot = function(_, slot) table.insert(localSlots, slot) end,
	render = function(_, frame, now) table.insert(rendered, frame) end,
}
client:attachView(view)

-- A real room produces the server's snapshots/states.
local room = LobbyRoom.new({ Core = Core, Profile = Profile, LobbyWorld = LobbyWorld, Codec = Codec })
room:join(3)
local mySlot = room:join(7)
for _ = 1, 5 do room:step({}) end
local function snapshot() return room:snapshot(function() return 0 end) end

check("entering asks the server once", client:enter() == true and client:enter() == false and count(log, "control", "enter") == 1)
check("the prediction is built from the lobby world, not the match", stub.options ~= nil and stub.options.build ~= nil and stub.options.playerBase == 0)
local predictedWorld = stub.options.build()
check("the build function makes the eight-player lobby world", predictedWorld.discs ~= nil and #predictedWorld.discs == 9)
check("states are ignored before the server confirms", (function() client:handleState(buffer.create(10)) return client.latest == nil end)())

client:handleControl("entered", mySlot)
check("'entered' makes the player active and tells the UI", client.active and not client.entering and changes[1] == true)
client:handleControl("snapshot", snapshot())
check("the roster snapshot finds our own slot by user id", client.slot == mySlot and client.latest ~= nil)
check("the view learns which disc is ours", localSlots[#localSlots] == mySlot)
check("input and prediction were reset to the lobby epoch",
	stub.resets[#stub.resets][1] == LobbyWorld.Id and stub.resets[#stub.resets][2] == LobbyWorld.Round
		and stub.restores[#stub.restores][2] == mySlot)

-- Streaming states through the real codec.
for _ = 1, 3 do room:step({}) end
local s2 = snapshot()
client:handleState(Codec.encodeState(s2))
check("a newer state packet is accepted", client.latest.tick == s2.tick and stub.pushed == 2)
client:handleState(Codec.encodeState(snapshot()))
check("a repeated tick is not accepted twice", stub.pushed == 2)
local old = snapshot(); old.tick = s2.tick - 2
client:handleState(Codec.encodeState(old))
check("an older tick is rejected", client.latest.tick == s2.tick)

-- Frame update.
clock += 0.016
client:update(0.016, { X = 1, Y = 0 }, false)
local frame = rendered[#rendered]
check("update renders every owned player, hides empty slots",
	frame.players[mySlot] ~= nil and frame.players[1] ~= nil and frame.players[3] == nil and frame.players[8] == nil)
check("the local disc uses the predicted position", frame.players[mySlot].x == -123 and frame.players[mySlot].y == 45)
check("remote discs use the interpolated position", frame.players[1].x == 1 and frame.players[1].y == -1)
check("the ball uses the predicted ball", frame.ball.x == 9 and frame.ball.y == 8)
check("input is streamed to the lobby input remote", count(log, "input") >= 1)
client:onKickEdge({ X = 0, Y = 0 }, true)
check("a kick edge is sent at once and recorded for prediction", stub.kicks == 1 and count(log, "input") >= 2)

-- Staleness: ask the server to resend the roster.
clock += 2
client:update(0.016, { X = 0, Y = 0 }, false)
check("a silent server triggers a 'ready' request", count(log, "control", "ready") == 1)

-- Leaving and being evicted.
client:leave()
check("leaving tells the server and resets", count(log, "control", "leave") == 1 and not client.active and changes[2] == false and client.slot == nil)
check("update does nothing outside the room", client:update(0.016, { X = 0, Y = 0 }, false) == false)

client:enter()
client:handleControl("entered", 1)
client:handleControl("left")
check("an eviction from the server ends the visit", not client:isInside() and changes[#changes] == false)

client:enter()
client:handleControl("full")
check("a full room is reported and nobody is left half-inside", fullCalls == 1 and not client:isInside())

client:enter()
clock += 9
client:update(0.016, { X = 0, Y = 0 }, false)
check("no answer in time fails cleanly and releases the slot request", failCalls == 1 and not client:isInside())
local leavesBefore = count(log, "control", "leave")
client:handleControl("entered", 2)
check("a late 'entered' after giving up is undone on the server", count(log, "control", "leave") == leavesBefore + 1 and not client.active)

local plates = {}
client.onPlate = function(team) plates[#plates + 1] = team end
client:handleControl("plate", "red")
check("a plate event outside the room is ignored", #plates == 0)
client:enter()
client:handleControl("entered", 1)
client:handleControl("plate", "blue")
client:handleControl("plate", "green")
check("a plate event inside the room reaches the UI, bad teams do not", plates[1] == "blue" and #plates == 1)

print(string.format("LOBBY_CLIENT_TESTS_OK passed=%d", passed))
