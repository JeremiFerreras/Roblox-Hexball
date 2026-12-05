local Scenario = { title = "Salas del servidor · Sala 1-2 fijas, 3-4 por demanda" }

function Scenario.run(sim)
	local folder = sim.server.service("ServerScriptService"):WaitForChild("SimpleSoccerServerCore")
	local Registry = sim.server.require(folder:WaitForChild("PublicRoomRegistry"))
	local Rooms = sim.server.require(folder:WaitForChild("RoomManager"))

	local clock = 100
	local closed = {}
	local hooks = {
		createSession = function() return true end,
		startSession = function() return true end,
		closeSession = function(id, reason) closed[id] = reason end,
	}
	local stub = {
		RegistryHooks = function() return hooks end,
		Get = function() return nil end,
		SessionOf = function() return nil end,
		MemberLeft = function() end,
	}
	local nextId = 0
	local manager = Rooms.new({
		registryModule = {
			new = function(options)
				options.newId = function()
					nextId += 1
					return "srv-" .. tostring(nextId)
				end
				return Registry.new(options)
			end,
		},
		sessions = stub,
		now = function() return clock end,
		emptyGrace = 20,
		managed = { permanent = 2, maxSlots = 4, crowdAt = 6, spawnCooldown = 30 },
	})
	local function step(seconds)
		clock += seconds
		manager:Step(seconds)
	end
	local function slots()
		local list = {}
		for _, room in ipairs(manager:List()) do
			list[#list + 1] = room.slot
		end
		table.sort(list)
		return table.concat(list, ",")
	end

	step(1)
	local one, two = manager:ManagedRoom(1), manager:ManagedRoom(2)
	sim:check("managed: the server opens Sala 1 and Sala 2 by itself", one ~= nil and two ~= nil and slots() == "1,2")
	sim:check("managed: server rooms are ownerless and already playing",
		one.status == "active" and one.ownerUserId == nil and one.managed == true and one.name == "Sala 1")

	step(60)
	sim:check("managed: empty permanent rooms never close", slots() == "1,2" and manager:ManagedRoom(1).id == one.id)
	sim:check("managed: no third room while the first two have space", manager:ManagedRoom(3) == nil)

	-- Fill both rooms to the crowd threshold (6 players each).
	for userId = 1, 6 do
		manager.registry:join(one.id, userId, "player", "A" .. tostring(userId))
	end
	for userId = 11, 16 do
		manager.registry:join(two.id, userId, "player", "B" .. tostring(userId))
	end
	step(1)
	sim:check("managed: Sala 3 opens when every open room is crowded", manager:ManagedRoom(3) ~= nil and manager:ManagedRoom(4) == nil)

	local three = manager:ManagedRoom(3)
	for userId = 21, 26 do
		manager.registry:join(three.id, userId, "player", "C" .. tostring(userId))
	end
	step(31)
	sim:check("managed: Sala 4 opens once Sala 3 is crowded too", manager:ManagedRoom(4) ~= nil and slots() == "1,2,3,4")

	local fourth = manager:ManagedRoom(4)
	local overflow = manager.registry:createManaged(5, "Sala 5")
	sim:check("managed: the server never goes past four rooms", overflow == nil and slots() == "1,2,3,4")
	sim:check("managed: a slot cannot be opened twice", select(2, manager.registry:createManaged(1, "Otra")) == "slot-taken"
		or select(2, manager.registry:createManaged(1, "Otra")) == "room-limit")

	-- Players leave the extra rooms: they close after the grace period, Sala 1-2 stay.
	for userId = 21, 26 do manager.registry:leave(three.id, userId) end
	step(1)
	step(21)
	sim:check("managed: an empty Sala 3 closes after the grace period", manager:ManagedRoom(3) == nil or manager:ManagedRoom(3).id ~= three.id)
	sim:check("managed: an empty Sala 4 closes too", manager:ManagedRoom(4) == nil or manager:ManagedRoom(4).id ~= fourth.id)
	sim:check("managed: Sala 1 and Sala 2 are still the same rooms",
		manager:ManagedRoom(1).id == one.id and manager:ManagedRoom(2).id == two.id)

	-- A finished match is replaced by a fresh Sala 1 right away.
	manager.registry:finish(one.id, { reason = "test" })
	step(1)
	local fresh = manager:ManagedRoom(1)
	sim:check("managed: a finished Sala 1 is replaced by a new one", fresh ~= nil and fresh.id ~= one.id and fresh.status == "active")
	sim:check("managed: the list holds every room, with no category split",
		#manager:List() >= 2 and manager:List()[1].isPublic == true)
	manager:Destroy()
end

return Scenario
