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
local stub = {
	resets = {}, restores = {}, kicks = 0, advanced = 0, pushed = 0,
	remotePoses = { [1] = { x = 101, y = 202 } },
}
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
	function self:advance()
		stub.advanced += 1
		return stub.actor or { x = -123, y = 45 }, { x = 9, y = 8 }, stub.remotePoses
	end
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
	showEmote = function() end,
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
check("the build function makes the eight-player lobby world with its fixed obstacles", predictedWorld.discs ~= nil and #predictedWorld.discs == 1 + LobbyWorld.PlayerCount + #LobbyWorld.Obstacles)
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
check("remote discs use the predicted world pose", frame.players[1].x == 101 and frame.players[1].y == 202)
check("the ball uses the predicted ball", frame.ball.x == 9 and frame.ball.y == 8)
check("input is streamed to the lobby input remote", count(log, "input") >= 1)
client:onKickEdge({ X = 0, Y = 0 }, true)
check("a kick edge is sent at once and recorded for prediction", stub.kicks == 1 and count(log, "input") >= 2)

-- Staleness: ask the server to resend the roster.
clock += 2
client:update(0.016, { X = 0, Y = 0 }, false)
local staleFrame = rendered[#rendered]
check("a silent server triggers a 'ready' request", count(log, "control", "ready") == 1)
check("stale lobby snapshots fall back to the shared remote timeline",
	staleFrame.players[1].x == 1 and staleFrame.players[1].y == -1)

-- Treadmill ------------------------------------------------------------------------------------------------------
do
	check("the prediction is given the treadmill push", type(stub.options.beforeStep) == "function")
	local pushWorld = stub.options.build()
	local belt = LobbyWorld.Belt
	local runner = pushWorld.discs[2]
	runner.kind = "player"
	runner.x, runner.y = (belt.minX + belt.maxX) / 2, (belt.minY + belt.maxY) / 2
	check("the belt starts at level 1", client.beltLevel == 1)
	stub.options.beforeStep(pushWorld)
	check("beforeStep pushes a disc on the belt backwards at the current level", runner.gravityX == LobbyWorld.beltPush(1))
	local levels = {}
	client.onBeltLevel = function(level) table.insert(levels, level) end
	client:handleControl("belt", 6)
	check("a belt event updates the level and tells the UI", client.beltLevel == 6 and levels[1] == 6)
	stub.options.beforeStep(pushWorld)
	check("the prediction follows the new level", runner.gravityX == LobbyWorld.beltPush(6))
	client:handleControl("belt", 6)
	check("the same level twice is not announced again", #levels == 1)
	client:handleControl("belt", 99)
	check("levels outside 1..10 are clamped", client.beltLevel == 10)
	client:handleControl("belt", "fast")
	client:handleControl("belt", nil)
	check("garbage belt events are ignored", client.beltLevel == 10 and #levels == 2)
	runner.x = 0
	stub.options.beforeStep(pushWorld)
	check("off the belt the push is cleared", runner.gravityX == 0)

	local before = count(log, "control", "belt")
	check("E/Q does nothing while the local disc is not on the belt", client.onBelt == false and client:requestBelt(1) == false
		and count(log, "control", "belt") == before)
	stub.actor = { x = (belt.minX + belt.maxX) / 2, y = (belt.minY + belt.maxY) / 2 }
	clock += 1
	client:update(0.016, { X = 0, Y = 0 }, false)
	check("update notices the local disc is on the belt", client.onBelt == true)
	check("requestBelt asks the server with +1", client:requestBelt(1) == true and count(log, "control", "belt") == before + 1
		and log[#log][2] == 1)
	check("requests are rate limited", client:requestBelt(1) == false and count(log, "control", "belt") == before + 1)
	clock += 1
	check("and -1 is accepted later", client:requestBelt(-1) == true and log[#log][2] == -1)
	clock += 1
	check("only +1 and -1 are valid", client:requestBelt(2) == false and client:requestBelt(0) == false and client:requestBelt(nil) == false)
	stub.actor = nil
	clock += 1
	client:update(0.016, { X = 0, Y = 0 }, false)
	check("leaving the belt clears the flag", client.onBelt == false)
end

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

-- Intermission room -> menu lobby: enter, leave, enter again before the server answered. It replies in order
-- (entered, left, entered) and the stale 'left' must not throw the new visit out.
do
	client:leave()
	local leaves = count(log, "control", "leave")
	client:enter()
	client:handleControl("left")
	check("a 'left' owed to our own earlier leave does not end the new visit", client.entering and not client.active)
	client:handleControl("entered", 4)
	check("the new visit then becomes active and is not undone", client.active and count(log, "control", "leave") == leaves)
	client:leave()

	-- Same, but the first enter had not been answered yet when we left.
	local before = count(log, "control", "leave")
	client:enter()
	client:leave()
	client:enter()
	client:handleControl("entered", 4)
	check("the answer to the abandoned visit is skipped", not client.active and client.entering)
	client:handleControl("left")
	client:handleControl("entered", 5)
	check("only the last visit's answer opens the room", client.active and client.slot == 5 and count(log, "control", "leave") == before + 1)
	client:handleControl("left")
	check("a real eviction afterwards still ends the visit", not client:isInside())
end

-- The old team-plate event is gone: nothing reaches the UI and nothing breaks.
client:enter()
client:handleControl("entered", 1)
-- GESTOS emoji ----------------------------------------------------------------------------------------------------
do
	local seen = {}
	client.onEmote = function(userId, index) table.insert(seen, { userId, index }) end
	client:handleControl("emote", 1001, 3)
	check("an emote event from the room is passed to the UI", #seen == 1 and seen[1][1] == 1001 and seen[1][2] == 3)
	client:handleControl("emote", 1001, 999)
	client:handleControl("emote", "x", 3)
	client:handleControl("emote", 1001, 2.5)
	client:handleControl("emote", 1001, nil)
	check("garbage emote events are ignored", #seen == 1)
	local before = count(log, "control", "emote")
	check("requestEmote sends only the list position", client:requestEmote(5) == true and count(log, "control", "emote") == before + 1)
	check("and it is rate limited", client:requestEmote(6) == false and count(log, "control", "emote") == before + 1)
	check("positions outside the list are never sent", client:requestEmote(0) == false and client:requestEmote(#LobbyWorld.Emotes + 1) == false
		and client:requestEmote(1.5) == false and client:requestEmote("1") == false)
	local saved
	client.onRecents = function(list) saved = list end
	client:handleControl("recents", { 3, 3, 99, "x", 7, 1.5, 2 })
	check("saved recents are cleaned (known, whole, no repeats) before reaching the UI", saved and #saved == 3 and saved[1] == 3 and saved[2] == 7 and saved[3] == 2)
	saved = nil
	client:handleControl("recents", "garbage")
	check("garbage recents are ignored", saved == nil)
	client.onRecents = nil
	client.onEmote = nil
end

client:handleControl("plate", "blue")
check("an unknown control event is ignored", client.beltLevel == 1)

print(string.format("LOBBY_CLIENT_TESTS_OK passed=%d", passed))
