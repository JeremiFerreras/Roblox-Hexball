-- Remote events and attribute replication over a link with latency, jitter and loss.
-- Reliable traffic arrives in order (loss costs a resend); unreliable traffic can be dropped,
-- reordered, and is refused above Roblox's payload limit. Arguments are copied the way Roblox
-- serializes them, and shapes Roblox would corrupt are reported.
local Network = {}
Network.__index = Network

Network.UNRELIABLE_LIMIT = 1000 -- bytes, UnreliableRemoteEvent payload limit

function Network.new(sim, seed)
	return setmetatable({
		sim = sim, queue = {}, sequence = 0, links = {}, order = {}, problems = {}, problemCount = {},
		random = sim.types.Random.new(seed or 99),
	}, Network)
end

function Network:problem(kind, detail)
	local key = kind .. ": " .. detail
	if not self.problemCount[key] then
		self.problems[#self.problems + 1] = key
		self.problemCount[key] = 0
	end
	self.problemCount[key] = self.problemCount[key] + 1
end

function Network:link(client, config)
	local link = {
		client = client,
		delay = (config.delay or 40) / 1000,
		jitter = (config.jitter or 0) / 1000,
		loss = config.loss or 0,
		lastReliable = { up = 0, down = 0 },
		meter = { up = {}, down = {} },
		window = { up = {}, down = {} },
	}
	if not self.links[client] then
		self.order[#self.order + 1] = client
	end
	self.links[client] = link
	return link
end

function Network:drop(client)
	self.links[client] = nil
	local index = table.find(self.order, client)
	if index then
		table.remove(self.order, index)
	end
end

local function size(system, value)
	local kind = type(value)
	if kind == "number" then
		return 9
	elseif kind == "string" then
		return #value + 2
	elseif kind == "boolean" then
		return 2
	elseif value == nil then
		return 1
	elseif kind == "buffer" then
		return buffer.len(value) + 2
	end
	local named = system.typeOf(value)
	if named == "buffer" then
		return buffer.len(value) + 2
	elseif named ~= "table" then
		return named == "Instance" and 5 or 13
	end
	local total = 2
	local count = 0
	for _ in pairs(value) do
		count = count + 1
	end
	local array = count == #value
	for key, item in pairs(value) do
		total = total + size(system, item) + (array and 0 or size(system, key))
	end
	return total
end

-- Copies one argument into the receiving world.
function Network:copy(value, receiver, label, seen)
	local system = self.sim.system
	local named = system.typeOf(value)
	if named == "Instance" then
		local path = system.fullName(value)
		local found = receiver.paths[path]
		if not found then
			self:problem("instance not replicated", label .. " sent " .. path)
		end
		return found
	elseif named == "buffer" then
		local copy = buffer.create(buffer.len(value))
		for offset = 0, buffer.len(value) - 1 do
			buffer.writeu8(copy, offset, buffer.readu8(value, offset))
		end
		return copy
	elseif named == "function" or named == "thread" then
		self:problem("unserializable value", label .. " sent a " .. named)
		return nil
	elseif named ~= "table" then
		if named == "number" and value ~= value then
			self:problem("NaN on the wire", label)
		end
		return value
	end
	seen = seen or {}
	if seen[value] then
		self:problem("cyclic table", label)
		return nil
	end
	seen[value] = true
	local numbers, strings, others, highest = 0, 0, 0, 0
	for key in pairs(value) do
		if type(key) == "number" then
			numbers = numbers + 1
			highest = math.max(highest, key)
		elseif type(key) == "string" then
			strings = strings + 1
		else
			others = others + 1
		end
	end
	if others > 0 then
		self:problem("non-string key", label)
	end
	if numbers > 0 and strings > 0 then
		self:problem("mixed table (Roblox drops keys)", label)
	elseif numbers > 0 and highest ~= numbers then
		self:problem("sparse array (Roblox truncates it)", label)
	end
	local out = {}
	for key, item in pairs(value) do
		out[key] = self:copy(item, receiver, label, seen)
	end
	seen[value] = nil
	return out
end

function Network:arrival(link, direction, reliable)
	local now = self.sim.scheduler.now
	-- Jitter is symmetric around the configured one-way latency.
	-- Clamp only the final delay so it can never arrive before the send time.
	local offset = (self.random:NextNumber() * 2 - 1) * link.jitter
	local at = now + math.max(0, link.delay + offset)
	if reliable then
		if self.random:NextNumber() < link.loss then
			at = at + 2 * link.delay + 0.05 -- retransmission
		end
		at = math.max(at, link.lastReliable[direction])
		link.lastReliable[direction] = at
	end
	return at
end

function Network:push(at, deliver)
	self.sequence = self.sequence + 1
	self.queue[#self.queue + 1] = { at = at, seq = self.sequence, deliver = deliver }
end

-- direction "up": client to server; "down": server to client.
function Network:send(client, direction, remote, args)
	local link = self.links[client]
	if not link or client.closed then
		return
	end
	local sim, system = self.sim, self.sim.system
	local name = system.record(remote).name
	local reliable = system.record(remote).class == "RemoteEvent"
	local bytes = 0
	for i = 1, args.n do
		bytes = bytes + size(system, args[i])
	end
	local meter = link.meter[direction][name]
	if not meter then
		meter = { messages = 0, bytes = 0, largest = 0, dropped = 0, reliable = reliable }
		link.meter[direction][name] = meter
	end
	meter.messages = meter.messages + 1
	meter.bytes = meter.bytes + bytes
	meter.largest = math.max(meter.largest, bytes)
	local window = link.window[direction][name]
	local second = math.floor(sim.scheduler.now)
	if not window or window.second ~= second then
		window = { second = second, count = 0 }
		link.window[direction][name] = window
	end
	window.count = window.count + 1
	if window.count == 500 then
		self:problem("remote flood", name .. " passed 500 messages in one second")
	end
	if not reliable then
		if bytes > Network.UNRELIABLE_LIMIT then
			meter.dropped = meter.dropped + 1
			self:problem("unreliable payload too large", string.format("%s is %d bytes (limit %d)", name, bytes,
				Network.UNRELIABLE_LIMIT))
			return
		end
		if self.random:NextNumber() < link.loss then
			meter.dropped = meter.dropped + 1
			return
		end
	end
	local receiver = direction == "up" and sim.server or client
	local path = system.fullName(remote)
	local copied = { n = args.n }
	for i = 1, args.n do
		copied[i] = self:copy(args[i], receiver, name)
	end
	self:push(self:arrival(link, direction, reliable), function()
		if client.closed then
			return
		end
		local target = receiver.paths[path]
		if not target then
			self:problem("remote missing on receiver", path)
			return
		end
		local event = direction == "up" and "OnServerEvent" or "OnClientEvent"
		local signal = system.signalFor(target, event)
		local function fire()
			if direction == "up" then
				signal:Fire(client.serverPlayer, table.unpack(copied, 1, copied.n))
			else
				signal:Fire(table.unpack(copied, 1, copied.n))
			end
		end
		local rec = system.record(target)
		if #signal.list == 0 then
			-- Roblox queues events until the first listener connects.
			rec.backlog = rec.backlog or {}
			local backlog = rec.backlog
			backlog[#backlog + 1] = fire
			signal.onFirstConnection = function()
				rec.backlog = nil
				for _, queued in ipairs(backlog) do
					queued()
				end
			end
		else
			fire()
		end
		sim.scheduler:flush(receiver)
	end)
end

function Network:replicateAttribute(path, name, value)
	local sim = self.sim
	-- Join order, never pairs(self.links): that table is keyed by client tables, so its order follows memory
	-- addresses and would hand out the seeded jitter differently on every run of the same commit.
	for _, client in ipairs(self.order) do
		local link = self.links[client]
		local at = self:arrival(link, "down", true)
		self:push(at, function()
			local target = not client.closed and client.paths[path]
			if target then
				target:SetAttribute(name, value)
				sim.scheduler:flush(client)
			end
		end)
	end
end

function Network:deliver()
	local now = self.sim.scheduler.now
	local due, keep = {}, {}
	for _, message in ipairs(self.queue) do
		if message.at <= now + 1e-9 then
			due[#due + 1] = message
		else
			keep[#keep + 1] = message
		end
	end
	self.queue = keep
	table.sort(due, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.seq < b.seq
	end)
	for _, message in ipairs(due) do
		message.deliver()
	end
end

-- Remote methods, installed once for every world.
function Network.install(sim)
	local system = sim.system
	local record = system.record
	local function server(self, method)
		assert(record(self).world.kind == "server", method .. " can only be called from the server")
	end
	local function client(self, method)
		assert(record(self).world.kind == "client", method .. " can only be called from the client")
	end
	local function fireClient(self, player, args)
		local target = sim.clientOf[player]
		if target then
			sim.network:send(target, "down", self, args)
		end
	end
	local methods = {
		FireServer = function(self, ...)
			client(self, "FireServer")
			sim.network:send(record(self).world, "up", self, table.pack(...))
		end,
		FireClient = function(self, player, ...)
			server(self, "FireClient")
			assert(system.typeOf(player) == "Instance" and record(player).class == "Player",
				"FireClient: player argument must be a Player object")
			fireClient(self, player, table.pack(...))
		end,
		FireAllClients = function(self, ...)
			server(self, "FireAllClients")
			local args = table.pack(...)
			for _, player in ipairs(sim.playerList) do
				fireClient(self, player, args)
			end
		end,
	}
	system.methods.BaseRemoteEvent = methods
end

return Network
