local Codec = require(script.Parent:WaitForChild("NetCodec"))
local Client = {}
Client.__index = Client
-- Ack latency = round trip + waiting for the next server tick (~8 ms) and the next 30 Hz state
-- packet (~16 ms on average). Subtracted to estimate the pure round trip.
local ACK_OVERHEAD = 0.024
function Client.new()
	return setmetatable({
		matchId = nil,
		round = nil,
		seq = 0,
		ack = 0,
		pending = {},
		mask = nil,
		lastSend = -math.huge,
		lastReliable = -math.huge,
		ackEwma = nil,
	}, Client)
end
function Client:reset(matchId, round, ack)
	self.matchId, self.round, self.seq, self.ack = matchId, round, ack or 0, ack or 0
	self.pending = {}
	self.mask = nil
	self.lastSend = -math.huge
	self.lastReliable = -math.huge
	self.lastPacketSeq = nil
	self.lastPacketFirst = nil
	-- ackEwma survives resets: latency belongs to the connection, not to the round.
end
-- Smoothed send-to-ack time. Falls quickly (fast samples are the real path) and rises slowly
-- (a lost packet inflates a single sample).
function Client:observeAck(seconds)
	seconds = math.clamp(seconds, 0, 1)
	local current = self.ackEwma
	if not current then
		self.ackEwma = seconds
	else
		local weight = seconds < current and 0.3 or 0.1
		self.ackEwma = current + (seconds - current) * weight
	end
end
-- Estimated round-trip time in seconds, measured from acknowledgements (no ping traffic).
function Client:rttSeconds()
	if not self.ackEwma then
		return nil
	end
	return math.clamp(self.ackEwma - ACK_OVERHEAD, 0, 0.5)
end
-- Seconds before an unacknowledged command is also sent on the reliable channel.
function Client:reliableAfter()
	return math.clamp((self.ackEwma or 0.1) * 1.5 + 0.05, 0.15, 0.6)
end
function Client:confirm(ack, now)
	if type(ack) ~= "number" or ack ~= ack or ack % 1 ~= 0 or ack > 4294967295 or ack < self.ack then
		return false
	end
	local confirmed = {}
	self.ack = ack
	while self.pending[1] and self.pending[1].seq <= ack do
		local command = table.remove(self.pending, 1)
		if type(now) == "number" and now == now and now < math.huge and now >= command.created then
			table.insert(confirmed, { seq = command.seq, ms = (now - command.created) * 1000 })
			self:observeAck(now - command.created)
		end
	end
	if ack > self.seq then
		self.seq = ack
		self.mask = nil
	end
	return true, confirmed
end
function Client:sample(mask, tick, now)
	if not self.matchId then
		return
	end
	self.lastTick = tick
	if mask ~= self.mask then
		if #self.pending >= 32 then
			return
		end -- bounded backlog, retry current state after acknowledgements
		self.seq += 1
		self.mask = mask
		local command = { seq = self.seq, tick = tick, mask = mask, created = now }
		table.insert(self.pending, command)
		return command
	end
end
function Client:packet(now)
	if not self.matchId or self.seq == 0 or now - self.lastSend < 1 / 60 - 1e-6 then
		return nil
	end
	local hasPending = #self.pending > 0
	if not hasPending and now - self.lastSend < 0.1 then
		return nil
	end
	local commands = {}
	local count = #self.pending
	local limit = Codec.MAX_COMMANDS
	local oldestWindowAdvances = count > limit
		and self.pending[limit].seq > (self.lastPacketSeq or 0)
	if count <= limit or oldestWindowAdvances then
		for i = 1, math.min(count, limit) do
			commands[i] = self.pending[i]
		end
	else
		-- Keep repairing the oldest gap, and repeat a recent block so a lost
		-- first transmission need not wait for a full round trip to be repaired.
		local recentCount = math.floor(limit / 2)
		local prefixCount = limit - recentCount
		local sentCount = math.max(0, (self.lastPacketSeq or self.ack) - self.ack)
		local last = math.clamp(sentCount + recentCount, limit, count)
		for i = 1, prefixCount do
			table.insert(commands, self.pending[i])
		end
		for i = last - recentCount + 1, last do
			table.insert(commands, self.pending[i])
		end
	end
	if #commands == 0 then
		commands[1] = { seq = self.seq, tick = self.lastTick or 0, mask = self.mask or 0 }
	end
	-- The reliable fallback follows the measured latency: a fixed 150 ms would duplicate every
	-- transition on the reliable channel for players whose normal ack time is already above it.
	local reliableAfter = self:reliableAfter()
	local reliable = hasPending
		and now - self.pending[1].created >= reliableAfter
		and now - self.lastReliable >= reliableAfter
	local newest = commands[#commands].seq
	-- Retry identical unacknowledged data at 30 Hz. New transitions/window progress
	-- retain the 60 Hz cap above; reliable recovery keeps its independent deadline.
	local sameWindow = newest == self.lastPacketSeq and commands[1].seq == self.lastPacketFirst
	if hasPending and sameWindow and not reliable and now - self.lastSend < 1 / 30 - 1e-6 then
		return nil
	end
	local b = Codec.encodeInputV2(self.matchId, self.round, commands)
	self.lastSend = now
	self.lastPacketSeq = newest
	self.lastPacketFirst = commands[1].seq
	if reliable then
		self.lastReliable = now
	end
	return b, reliable
end
return Client
