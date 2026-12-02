-- Virtual time, the task library and Roblox's deferred event queue.
local Scheduler = {}
Scheduler.__index = Scheduler

function Scheduler.new(onError)
	return setmetatable({ now = 0, timers = {}, sequence = 0, onError = onError }, Scheduler)
end

function Scheduler:resume(world, thread, ...)
	if coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, failure = coroutine.resume(thread, ...)
	if not ok then
		self.onError(world, tostring(failure) .. "\n" .. debug.traceback(thread))
	end
end

function Scheduler:spawn(world, f, ...)
	local thread = type(f) == "thread" and f or coroutine.create(f)
	self:resume(world, thread, ...)
	return thread
end

function Scheduler:at(time, world, thread, args)
	self.sequence = self.sequence + 1
	local timer = { at = time, seq = self.sequence, world = world, thread = thread, args = args }
	self.timers[#self.timers + 1] = timer
	return timer
end

-- Runs every timer that is due, in time order.
function Scheduler:runTimers()
	local due, keep = {}, {}
	for _, timer in ipairs(self.timers) do
		if timer.at <= self.now + 1e-9 then
			due[#due + 1] = timer
		else
			keep[#keep + 1] = timer
		end
	end
	self.timers = keep
	table.sort(due, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.seq < b.seq
	end)
	for _, timer in ipairs(due) do
		if not timer.world.closed and not timer.world.cancelled[timer.thread] then
			self:resume(timer.world, timer.thread, table.unpack(timer.args, 1, timer.args.n))
			self:flush(timer.world)
		end
	end
end

-- Deferred events (Workspace.SignalBehavior = Deferred): handlers run at the next resumption point.
function Scheduler:defer(world, callback, args, connection)
	world.queue[#world.queue + 1] = { callback = callback, args = args, connection = connection }
end

function Scheduler:flush(world)
	if world.flushing then
		return
	end
	world.flushing = true
	local index = 1
	while index <= #world.queue do
		local entry = world.queue[index]
		if not entry.connection or entry.connection.Connected then
			self:spawn(world, entry.callback, table.unpack(entry.args, 1, entry.args.n))
		end
		index = index + 1
		if index > 100000 then
			self.onError(world, "event queue did not settle (an event keeps re-firing itself)")
			break
		end
	end
	world.queue = {}
	world.flushing = false
end

-- Connections and signals ------------------------------------------------------
function Scheduler:signal(world)
	local scheduler = self
	local signal = { list = {} }
	function signal:Connect(callback)
		assert(type(callback) == "function", "Attempt to connect failed: passed value is not a function")
		local connection = { Connected = true, callback = callback }
		function connection:Disconnect()
			self.Connected = false
			for i, other in ipairs(signal.list) do
				if other == self then
					table.remove(signal.list, i)
					break
				end
			end
		end
		self.list[#self.list + 1] = connection
		if self.onFirstConnection then
			local hook = self.onFirstConnection
			self.onFirstConnection = nil
			hook()
		end
		return connection
	end
	function signal:Once(callback)
		local connection
		connection = self:Connect(function(...)
			connection:Disconnect()
			callback(...)
		end)
		return connection
	end
	function signal:Wait()
		local thread = coroutine.running()
		self:Once(function(...)
			scheduler:resume(world, thread, ...)
		end)
		return coroutine.yield()
	end
	function signal:Fire(...)
		local args = table.pack(...)
		for _, connection in ipairs(self.list) do
			scheduler:defer(world, connection.callback, args, connection)
		end
	end
	return signal
end

-- The `task` table a world's scripts see.
function Scheduler:library(world)
	local scheduler = self
	local task = {}
	function task.spawn(f, ...)
		return scheduler:spawn(world, f, ...)
	end
	function task.defer(f, ...)
		local thread = type(f) == "thread" and f or coroutine.create(f)
		scheduler:defer(world, function(...)
			scheduler:resume(world, thread, ...)
		end, table.pack(...))
		return thread
	end
	function task.delay(duration, f, ...)
		local thread = type(f) == "thread" and f or coroutine.create(f)
		scheduler:at(scheduler.now + math.max(0, duration or 0), world, thread, table.pack(...))
		return thread
	end
	function task.wait(duration)
		local thread = coroutine.running()
		local started = scheduler.now
		scheduler:at(started + math.max(1 / 60, duration or 0), world, thread, table.pack())
		coroutine.yield()
		return scheduler.now - started
	end
	function task.cancel(thread)
		world.cancelled[thread] = true
	end
	return task
end

return Scheduler
