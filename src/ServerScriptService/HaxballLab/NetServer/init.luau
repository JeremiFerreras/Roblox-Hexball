local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Codec = require(ReplicatedStorage.SimpleSoccerGame:WaitForChild("NetCodec"))
local Queue = require(ReplicatedStorage.SimpleSoccerGame:WaitForChild("NetInputQueue"))
local Profile = require(ReplicatedStorage.SimpleSoccerGame:WaitForChild("StadiumReference2D"))
local Server = {}
Server.__index = Server
function Server.new()
	return setmetatable({
		matchId = 0,
		round = 0,
		queues = {},
		inputs = {},
		lastStateTick = -100,
		-- Fields of the last reliable bootstrap; compared field by field (no per-publish string).
		control = { owners = {} },
		-- Set to nil by callers (LobbyServer) to force the next publish to resend the bootstrap.
		lastControlKey = nil,
		lastControlTick = -100,
		stats = { statePackets = 0, stateBytes = 0, controlPackets = 0, rejected = 0 },
	}, Server)
end
function Server:epoch(matchId, round, tick)
	if self.matchId == matchId and self.round == round then
		return false
	end
	local preserve = self.matchId == matchId
	self.matchId, self.round = matchId, round
	for slot = 1, Profile.PlayerCount do
		local old = self.queues[slot]
		local q = Queue.new(matchId, round)
		if preserve and old then
			q.mask = old.mask
			q.lastSeen = tick or old.lastSeen
		end
		self.queues[slot] = q
	end
	self.lastStateTick = -100
	return true
end
function Server:receive(slot, b, tick)
	local queue = self.queues[slot]
	if not queue or not queue:receive(b, tick) then
		self.stats.rejected += 1
		return false
	end
	return true
end
function Server:consume(tick)
	-- Inputs are read and copied by LocalMatch2D:step() before the next consume().
	-- Reuse this per-session map; each queue also reuses its own distinct input record.
	local inputs = self.inputs
	table.clear(inputs)
	for slot, q in ipairs(self.queues) do
		inputs[slot] = q:step(tick)
	end
	return inputs
end
function Server:release(slot)
	if self.queues[slot] then
		self.queues[slot] = Queue.new(self.matchId, self.round)
	end
end
-- True when anything the clients keep from the reliable bootstrap changed (match, round, phase,
-- kickoff team or who owns which slot). Records the new values as a side effect.
function Server:controlChanged(s)
	local control = self.control
	local changed = self.lastControlKey == nil
	self.lastControlKey = true
	if
		control.matchId ~= s.matchId
		or control.round ~= s.round
		or control.phase ~= s.matchPhase
		or control.kickoffTeam ~= s.kickoffTeam
	then
		changed = true
		control.matchId, control.round, control.phase, control.kickoffTeam =
			s.matchId, s.round, s.matchPhase, s.kickoffTeam
	end
	local owners = control.owners
	for slot, p in ipairs(s.players) do
		local owner = p.ownerUserId or 0
		if owners[slot] ~= owner then
			changed = true
			owners[slot] = owner
		end
	end
	return changed
end
function Server:publish(s, reliable, stream)
	if not s.coreMode then
		reliable(s)
		self.stats.controlPackets += 1
		return
	end
	if self:controlChanged(s) or s.debugEnabled and s.tick - self.lastControlTick >= 60 then
		self.lastControlTick = s.tick
		reliable(s)
		self.stats.controlPackets += 1
	end
	if s.tick - self.lastStateTick >= 1 then
		self.lastStateTick = s.tick
		local b = Codec.encodeStateV2(s)
		stream(b)
		self.stats.statePackets += 1
		self.stats.stateBytes += buffer.len(b)
	end
end
return Server
