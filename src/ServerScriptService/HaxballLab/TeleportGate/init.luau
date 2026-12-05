-- The one place that touches TeleportService and MemoryStoreService, so everything above it can be
-- tested with plain tables. Every call is protected and retried a bounded number of times.
local MemoryStoreService = game:GetService("MemoryStoreService")
local TeleportService = game:GetService("TeleportService")

local ATTEMPTS = 3

local TeleportGate = {}

local function attempt(what, action)
	local lastError
	for try = 1, ATTEMPTS do
		local ok, a, b = pcall(action)
		if ok then
			return true, a, b
		end
		lastError = a
		if try < ATTEMPTS then
			task.wait(try)
		end
	end
	warn(string.format("[SimpleSoccer] %s failed after %d attempts: %s", what, ATTEMPTS, tostring(lastError)))
	return false
end

function TeleportGate.store(name)
	local map
	local function open()
		map = map or MemoryStoreService:GetHashMap(name)
		return map
	end
	return {
		set = function(key, value, ttl)
			open():SetAsync(key, value, ttl)
		end,
		get = function(key)
			return open():GetAsync(key)
		end,
		remove = function(key)
			open():RemoveAsync(key)
		end,
	}
end

-- The shared list of waiting private rooms: a sorted map so every server can read all of it at once.
function TeleportGate.index(name)
	local map
	local function open()
		map = map or MemoryStoreService:GetSortedMap(name)
		return map
	end
	return {
		set = function(key, value, ttl)
			open():SetAsync(key, value, ttl)
		end,
		remove = function(key)
			open():RemoveAsync(key)
		end,
		list = function()
			local values = {}
			for _, item in ipairs(open():GetRangeAsync(Enum.SortDirection.Ascending, 50)) do
				table.insert(values, item.value)
			end
			return values
		end,
	}
end

-- Returns accessCode, privateServerId, or nil.
function TeleportGate.reserve()
	local ok, accessCode, privateServerId = attempt("ReserveServer", function()
		return TeleportService:ReserveServer(game.PlaceId)
	end)
	if ok then
		return accessCode, privateServerId
	end
	return nil
end

-- destination: { accessCode } reserved server, { jobId } a given public server, {} any public server.
function TeleportGate.send(player, destination)
	return (attempt("Teleport", function()
		local options = Instance.new("TeleportOptions")
		if destination.accessCode then
			options.ReservedServerAccessCode = destination.accessCode
		elseif destination.jobId then
			options.ServerInstanceId = destination.jobId
		end
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end))
end

-- True on a server this experience reserved for a private room.
function TeleportGate.isReserved()
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

function TeleportGate.privateServerId()
	return game.PrivateServerId
end

function TeleportGate.jobId()
	return game.JobId
end

return TeleportGate
