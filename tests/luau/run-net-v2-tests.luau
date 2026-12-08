-- Network wire v2 (f32 state, occupied slots only, tick-less inputs) and the presentation clock.
local Codec = require("../../src/ReplicatedStorage/HaxballLab/NetCodec")
local SnapshotBuffer = require("../../src/ReplicatedStorage/HaxballLab/SnapshotBuffer")
local Prediction = require("../../src/ReplicatedStorage/HaxballLab/NetPrediction")

local passed = 0
local function check(name, condition)
    if not condition then error("FAIL " .. name, 2) end
    passed += 1
    print("PASS " .. name)
end
local function near(a, b, epsilon)
    return math.abs(a - b) <= (epsilon or 1e-3)
end
local function body(x, y, vx, vy)
    return { x = x, y = y, vx = vx, vy = vy, speed = math.sqrt(vx * vx + vy * vy) }
end
local function makeState(owners)
    local players = {}
    for slot = 1, 8 do
        local d = body(slot * 10 + 0.25, -slot * 5 - 0.5, slot * 0.1, -slot * 0.05)
        d.playerId = slot
        d.team = slot <= 4 and "red" or "blue"
        d.ownerUserId = owners[slot]
        d.radius = 15
        d.collisionGroup = 2
        d.collisionMask = 3
        d.ack = slot * 100
        d.kickHeld = slot % 2 == 0
        d.kickArmed = slot % 3 == 0
        d.kickCooldown = slot
        d.needsKickRelease = slot == 5
        d.inputMask = slot % 2 == 0 and 2 or 8
        players[slot] = d
    end
    return {
        coreMode = true,
        matchId = 7,
        round = 3,
        tick = 1234,
        elapsedMatchTicks = 600,
        matchPhase = "playing",
        pauseTicksRemaining = 0,
        score = { red = 2, blue = 1 },
        lastTouch = { playerId = 2, kind = "kick", tick = 1200, team = "red" },
        ball = body(1.5, -2.5, 3, 0.5),
        players = players,
        player = players[1],
        player2 = players[5],
    }
end

-- Inputs ----------------------------------------------------------------------------------------
local reusableInput = { marker = "preserved" }
local firstInput = Codec.inputInto(reusableInput, 2 + 16)
check("inputInto reuses the caller-owned input record", firstInput == reusableInput)
check("inputInto decodes right plus kick", firstInput.x == 1 and firstInput.y == 0 and firstInput.kick == true)
local secondInput = Codec.inputInto(reusableInput, 4)
check("inputInto overwrites every live input field on reuse",
    secondInput == firstInput and secondInput.x == 0 and secondInput.y == -1
        and secondInput.kick == false and secondInput.marker == "preserved")
local independentInput = Codec.input(8)
check("Codec.input keeps returning independent records",
    independentInput ~= reusableInput and independentInput.x == 0 and independentInput.y == 1)

local commands = {}
for i = 1, 8 do
    commands[i] = { seq = 40 + i, tick = 99999, mask = i % 2 == 0 and 2 or 16 }
end
local packetBytes = Codec.encodeInputV2(70000, 65537, commands)
check("v2 input packet is 8 header bytes plus 5 per command", buffer.len(packetBytes) == 8 + 5 * 8)
local packet = Codec.decodeInputV2(packetBytes)
check(
    "v2 input round trip keeps commands and the low 16 bits of the epoch",
    packet ~= nil
        and #packet.commands == 8
        and packet.commands[3].seq == 43
        and packet.commands[3].mask == 16
        and packet.matchId == 70000 % 65536
        and packet.round == 65537 % 65536
)
local single = Codec.encodeInputV2(1, 1, { { seq = 9, tick = 0, mask = 2 } })
check("a single command packet is 13 bytes", buffer.len(single) == 13)
local badMask = buffer.fromstring(buffer.tostring(single))
buffer.writeu8(badMask, 12, 3)
check("opposite directions in one mask are rejected", Codec.decodeInputV2(badMask) == nil)
local badCount = buffer.fromstring(buffer.tostring(single))
buffer.writeu8(badCount, 2, 2)
check("a command count that disagrees with the length is rejected", Codec.decodeInputV2(badCount) == nil)
local badVersion = buffer.fromstring(buffer.tostring(single))
buffer.writeu8(badVersion, 0, 1)
check("an input packet of another generation is rejected", Codec.decodeInputV2(badVersion) == nil)
check("a non-buffer input payload is rejected", Codec.decodeInputV2("not a buffer") == nil)
local zeroSeq = Codec.encodeInputV2(1, 1, { { seq = 9, tick = 0, mask = 2 } })
buffer.writeu32(zeroSeq, 8, 0)
check("sequence zero is rejected", Codec.decodeInputV2(zeroSeq) == nil)

-- State -----------------------------------------------------------------------------------------
local allOwners = {}
for slot = 1, 8 do
    allOwners[slot] = 1000 + slot
end
local fullState = makeState(allOwners)
local fullBytes = Codec.encodeStateV2(fullState)
check("a full 4v4 v2 state is 256 bytes", buffer.len(fullBytes) == 256 and Codec.STATE_BYTES_V2 == 256)
check("the slot mask announces all eight slots", buffer.readu8(fullBytes, 2) == 255)
local bootstrap = makeState(allOwners)
local decoded = Codec.decodeState(fullBytes, bootstrap)
check("v2 state decodes through the shared entry point", decoded ~= nil and #decoded.players == 8)
check(
    "f32 positions and velocities stay within 1e-3 of the f64 originals",
    near(decoded.ball.x, 1.5)
        and near(decoded.ball.vy, 0.5)
        and near(decoded.players[3].x, 30.25)
        and near(decoded.players[3].y, -15.5)
        and near(decoded.players[7].vx, 0.7)
)
check(
    "acks, flags, masks and cooldowns are exact",
    decoded.players[4].ack == 400
        and decoded.players[4].kickHeld == true
        and decoded.players[3].kickArmed == true
        and decoded.players[5].needsKickRelease == true
        and decoded.players[6].inputMask == 2
        and decoded.players[8].kickCooldown == 8
        and decoded.players[2].collisionMask == 3
)
check(
    "header fields survive the round trip",
    decoded.tick == 1234
        and decoded.elapsedMatchTicks == 600
        and decoded.score.red == 2
        and decoded.score.blue == 1
        and decoded.matchPhase == "playing"
        and decoded.lastTouch ~= nil
        and decoded.lastTouch.kind == "kick"
        and decoded.lastTouch.team == "red"
        and decoded.player == decoded.players[1]
        and decoded.player2 == decoded.players[5]
)

-- Only occupied slots travel; a bot (negative owner id) counts as occupied.
local partialOwners = { [1] = 1001, [5] = 1005, [6] = -100001 }
local partialState = makeState(partialOwners)
local partialBytes = Codec.encodeStateV2(partialState)
check(
    "three occupied slots are 56 + 3 * 25 bytes",
    buffer.len(partialBytes) == 131 and Codec.stateBytes(buffer.readu8(partialBytes, 2)) == 131
)
local partialBase = makeState(partialOwners)
partialBase.players[2].x, partialBase.players[2].y = 999, 888
local partialDecoded = Codec.decodeState(partialBytes, partialBase)
check(
    "occupied slots take the packet values",
    partialDecoded ~= nil
        and near(partialDecoded.players[1].x, 10.25)
        and near(partialDecoded.players[5].x, 50.25)
        and near(partialDecoded.players[6].x, 60.25)
        and partialDecoded.players[6].ack == 600
)
check(
    "absent slots keep their bootstrap values",
    partialDecoded.players[2].x == 999 and partialDecoded.players[2].y == 888
)
check("an empty roster still encodes the 56-byte header", buffer.len(Codec.encodeStateV2(makeState({}))) == 56)

-- Rejection paths.
local staleRound = makeState(allOwners)
staleRound.round = 4
local staleResult, staleReason = Codec.decodeState(fullBytes, staleRound)
check("a packet from another round is rejected as stale", staleResult == nil and staleReason == "epoch")
local truncated = buffer.create(buffer.len(fullBytes) - 1)
buffer.copy(truncated, 0, fullBytes, 0, buffer.len(fullBytes) - 1)
check("a truncated state packet is rejected", Codec.decodeState(truncated, bootstrap) == nil)
local maskLie = buffer.fromstring(buffer.tostring(partialBytes))
buffer.writeu8(maskLie, 2, 255)
check("a slot mask that disagrees with the length is rejected", Codec.decodeState(maskLie, partialBase) == nil)
local nan = buffer.fromstring(buffer.tostring(fullBytes))
buffer.writef32(nan, 40, 0 / 0)
check("non-finite body values are rejected", Codec.decodeState(nan, bootstrap) == nil)
check("a state packet without a bootstrap is rejected", Codec.decodeState(fullBytes, nil) == nil)

-- Both generations stay decodable by the shared entry point.
local legacyBytes = Codec.encodeState(fullState)
check("the legacy 400-byte state still decodes", buffer.len(legacyBytes) == 400 and Codec.decodeState(legacyBytes, bootstrap) ~= nil)
check("v2 is smaller than v1 for a full roster", buffer.len(fullBytes) < buffer.len(legacyBytes))

-- Presentation clock -----------------------------------------------------------------------------
local function snapshot(tick)
    local players = {}
    for slot = 1, 8 do
        players[slot] = body(0, 0, 0, 0)
    end
    return {
        matchId = 1,
        round = 1,
        tick = tick,
        matchPhase = "playing",
        coreMode = true,
        ball = body(0, 0, 0, 0),
        player = players[1],
        player2 = players[5],
        players = players,
    }
end
local clock = SnapshotBuffer.new()
check("there is no tick estimate before the first packet", clock:estimatedTick(0) == nil)
clock:push(snapshot(100), 10)
check("the first packet anchors the estimate", near(clock:estimatedTick(10), 100, 1e-6))
clock:push(snapshot(102), 10.1)
check("a late packet does not move the clock backwards", near(clock:estimatedTick(10.1), 106, 1e-6))
clock:push(snapshot(120), 10.3)
check("an early packet advances the clock anchor by at most one tick",
    near(clock:estimatedTick(10.3), 119, 1e-6))
clock:push(snapshot(140), 10.4)
check("each consecutive early packet advances the clock anchor by at most one tick",
    near(clock:estimatedTick(10.4), 126, 1e-6))

-- A clocked predictor catches up over multiple frames instead of simulating a large burst.
local function predictionSnapshot(tick)
    local players = {}
    for slot = 1, 8 do
        players[slot] = {
            x = slot * 40,
            y = 0,
            vx = 0,
            vy = 0,
            kickHeld = false,
            kickArmed = false,
            kickCooldown = 0,
            collisionMask = 3,
            ownerUserId = slot == 1 and 1001 or nil,
            inputMask = 0,
            needsKickRelease = false,
        }
    end
    return {
        matchId = 9,
        round = 1,
        tick = tick,
        matchPhase = "playing",
        ball = body(0, 0, 0, 0),
        players = players,
    }
end

local clockedPrediction = Prediction.new()
clockedPrediction:restore(predictionSnapshot(500), 1)
clockedPrediction:setTiming(500, 0)
clockedPrediction:advance(509, 0)
check("clocked prediction advances no more than three ticks in one frame",
    clockedPrediction.world.tick == 503)
clockedPrediction:advance(509, 0)
check("clocked prediction carries the remaining catch-up gap into the next frame",
    clockedPrediction.world.tick == 506)
clockedPrediction:advance(509, 0)
check("clocked prediction fully catches up across subsequent frames",
    clockedPrediction.world.tick == 509)

local tickIndexedPrediction = Prediction.new()
tickIndexedPrediction:restore(predictionSnapshot(500), 1)
tickIndexedPrediction:advance(509, 0)
check("tick-indexed waiting-room prediction retains its existing stepping behavior",
    tickIndexedPrediction.world.tick == 509)

local reuse = SnapshotBuffer.new()
reuse:push(snapshot(0), 0)
reuse:push(snapshot(2), 2 / 60)
local firstPoses = reuse:sample(3 / 60)
local firstBall = firstPoses.ball
local secondPoses = reuse:sample(4 / 60)
check("sampling reuses its pose tables instead of allocating each frame", secondPoses.ball == firstBall and secondPoses == firstPoses)

print(string.format("PASS %d network wire v2 checks", passed))
