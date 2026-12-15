-- Instances with the engine rules the game relies on: member checks, typed properties,
-- parenting, attributes, property signals and WaitForChild.
local Classes = require("./classes")
local NONE = Classes.NONE

local Instances = {}

function Instances.newSystem(types, enum, scheduler)
	local classes = Classes.build(types, enum)
	local System = { classes = classes, writes = {}, methods = {}, getters = {} }
	local state = setmetatable({}, { __mode = "k" }) -- instance -> internal record
	local meta = {}

	local function record(inst)
		return state[inst]
	end
	System.record = record

	local function typeOf(value)
		return types.kindOf(value) or (state[value] and "Instance") or type(value)
	end
	System.typeOf = typeOf

	local function fullName(inst)
		local parts = {}
		local node = inst
		while node and state[node].class ~= "DataModel" do
			table.insert(parts, 1, state[node].name)
			node = state[node].parent
		end
		return table.concat(parts, ".")
	end
	System.fullName = fullName

	local function findChild(rec, name)
		for _, child in ipairs(rec.children) do
			if state[child].name == name then
				return child
			end
		end
		return nil
	end

	local function signalFor(rec, key)
		local signal = rec.signals[key]
		if not signal then
			signal = scheduler:signal(rec.world)
			rec.signals[key] = signal
		end
		return signal
	end
	System.signalFor = function(inst, key)
		return signalFor(state[inst], key)
	end

	local function fire(rec, key, ...)
		local signal = rec.signals[key]
		if signal then
			signal:Fire(...)
		end
	end
	System.fire = function(inst, key, ...)
		fire(state[inst], key, ...)
	end

	function System.create(world, className, name)
		local class = classes[className]
		if not class then
			error(string.format("Unable to create an Instance of type \"%s\" (not modelled in sim/runtime/classes.luau)",
				tostring(className)), 3)
		end
		local inst = setmetatable({}, meta)
		state[inst] = {
			class = className, def = class, name = name or className, parent = nil, children = {}, props = {},
			signals = {}, attributes = {}, attributeSignals = {}, propertySignals = {}, waiters = {}, world = world,
		}
		return inst
	end

	local function isDescendantOf(inst, ancestor)
		local node = state[inst].parent
		while node do
			if node == ancestor then
				return true
			end
			node = state[node].parent
		end
		return false
	end

	local function collectSubtree(inst)
		local out = { inst }
		local function walk(node)
			for _, child in ipairs(state[node].children) do
				out[#out + 1] = child
				walk(child)
			end
		end
		walk(inst)
		return out
	end

	local function inDataModel(inst)
		local node = inst
		while node do
			if state[node].class == "DataModel" then
				return true
			end
			node = state[node].parent
		end
		return false
	end

	local function reindexSubtree(nodes, oldPaths)
		local world = state[nodes[1]].world
		for index, node in ipairs(nodes) do
			local oldPath = oldPaths[index]
			if oldPath and world.paths[oldPath] == node then
				world.paths[oldPath] = nil
			end
		end
		for _, node in ipairs(nodes) do
			if inDataModel(node) then
				world.paths[fullName(node)] = node
			end
		end
	end

	local function setParent(inst, parent)
		local rec = state[inst]
		if rec.parent == parent then
			return
		end
		if rec.destroyed and parent ~= nil then
			error(string.format("The Parent property of %s is locked (it was destroyed)", rec.name), 3)
		end
		if parent ~= nil then
			assert(state[parent], "Parent must be an Instance")
			assert(state[parent].world == rec.world, "Parent must belong to the same world")
			assert(parent ~= inst and not isDescendantOf(parent, inst), "Attempt to set parent would create a cycle")
		end

		local moved = collectSubtree(inst)
		local oldPaths = {}
		for index, node in ipairs(moved) do
			if inDataModel(node) then
				oldPaths[index] = fullName(node)
			end
		end

		local old = rec.parent
		if old then
			-- Every node in a moved subtree stops being a descendant of the old ancestors.
			for _, descendant in ipairs(moved) do
				local ancestor = old
				while ancestor do
					fire(state[ancestor], "DescendantRemoving", descendant)
					ancestor = state[ancestor].parent
				end
			end
			local siblings = state[old].children
			for i, child in ipairs(siblings) do
				if child == inst then
					table.remove(siblings, i)
					break
				end
			end
			fire(state[old], "ChildRemoved", inst)
		end

		rec.parent = parent
		if parent then
			local p = state[parent]
			p.children[#p.children + 1] = inst
		end
		reindexSubtree(moved, oldPaths)

		if parent then
			local p = state[parent]
			fire(p, "ChildAdded", inst)
			-- All nodes in the moved subtree become descendants of the new ancestors.
			for _, descendant in ipairs(moved) do
				local ancestor = parent
				while ancestor do
					fire(state[ancestor], "DescendantAdded", descendant)
					ancestor = state[ancestor].parent
				end
			end
			local waiting = p.waiters[rec.name]
			if waiting then
				p.waiters[rec.name] = nil
				for _, waiter in ipairs(waiting) do
					waiter.done = true
					scheduler:defer(p.world, function()
						scheduler:resume(p.world, waiter.thread, inst)
					end, table.pack())
				end
			end
		end
		-- Ancestry changes propagate to descendants even though their direct Parent is unchanged.
		for _, descendant in ipairs(moved) do
			local descendantRec = state[descendant]
			fire(descendantRec, "AncestryChanged", descendant, descendantRec.parent)
		end
	end

	-- Property writes ------------------------------------------------------------
	-- Nil-default properties need an explicit contract: their default does not carry a
	-- runtime type, so accepting arbitrary values here would silently weaken validation.
	local NIL_PROPERTY_TYPES = {
		["Workspace.CurrentCamera"] = "Camera",
		["Camera.CameraSubject"] = "Instance",
		["Camera.CFrame"] = "CFrame",
		["BindableFunction.OnInvoke"] = "function",
		["InputAction.Type"] = "Enum.InputActionType",
		["InputBinding.KeyCode"] = "Enum.KeyCode",
		["InputBinding.Up"] = "Enum.KeyCode",
		["InputBinding.Down"] = "Enum.KeyCode",
		["InputBinding.Left"] = "Enum.KeyCode",
		["InputBinding.Right"] = "Enum.KeyCode",
		["Players.LocalPlayer"] = "Player",
		["Player.Character"] = "Model",
		["PlayerGui.ScreenOrientation"] = "Enum.ScreenOrientation",
		["PlayerGui.CurrentScreenOrientation"] = "Enum.ScreenOrientation",
		["GuiService.SelectedObject"] = "GuiObject",
		["Sound.SoundGroup"] = "SoundGroup",
	}

	local function checkNilDefault(rec, key, value)
		if value == nil then
			return
		end
		local expected = NIL_PROPERTY_TYPES[rec.class .. "." .. key]
		assert(expected, string.format("simulator has no type contract for %s.%s", rec.class, key))
		local got = typeOf(value)
		if string.sub(expected, 1, 5) == "Enum." then
			local enumName = string.sub(expected, 6)
			if got ~= "EnumItem" or value.EnumType ~= enumName then
				error(string.format("%s.%s expects %s, got %s", rec.class, key, expected, tostring(value)), 3)
			end
		elseif expected == "CFrame" or expected == "function" then
			if got ~= expected then
				error(string.format("invalid argument for %s.%s (%s expected, got %s)",
					rec.class, key, expected, got), 3)
			end
		else
			if got ~= "Instance" then
				error(string.format("invalid argument for %s.%s (Instance expected, got %s)",
					rec.class, key, got), 3)
			end
			local reference = state[value]
			if expected ~= "Instance" and not reference.def.isa[expected] then
				error(string.format("%s.%s expects %s, got %s", rec.class, key, expected, reference.class), 3)
			end
		end
	end

	local function check(rec, key, value)
		local default = rec.def.props[key]
		if default == NONE then
			checkNilDefault(rec, key, value)
			return
		end
		local expected, got = typeOf(default), typeOf(value)
		if expected ~= got then
			error(string.format("invalid argument for %s.%s (%s expected, got %s)", rec.class, key, expected, got), 3)
		end
		if got == "EnumItem" and value.EnumType ~= default.EnumType then
			error(string.format("%s.%s expects Enum.%s, got %s", rec.class, key, default.EnumType, tostring(value)), 3)
		end
		if got == "number" and value ~= value then
			error(string.format("%s.%s was set to NaN", rec.class, key), 3)
		end
	end

	local function setProperty(inst, key, value)
		local rec = state[inst]
		check(rec, key, value)
		local old = rec.props[key]
		if old == nil then
			old = rec.def.props[key]
		end
		rec.props[key] = value
		System.writes[rec.class .. "." .. key] = true
		rec.world.propertyWrites = rec.world.propertyWrites + 1
		if old ~= value then
			local signal = rec.propertySignals[key]
			if signal then
				signal:Fire()
			end
			fire(rec, "Changed", key)
		end
	end
	System.setProperty = setProperty

	-- Methods every Instance has -------------------------------------------------
	local base = {}
	function base:IsA(name)
		return state[self].def.isa[name] == true
	end
	function base:FindFirstChild(name, recursive)
		local found = findChild(state[self], name)
		if found or not recursive then
			return found
		end
		for _, child in ipairs(state[self].children) do
			local deep = base.FindFirstChild(child, name, true)
			if deep then
				return deep
			end
		end
		return nil
	end
	function base:FindFirstChildOfClass(name)
		for _, child in ipairs(state[self].children) do
			if state[child].class == name then
				return child
			end
		end
		return nil
	end
	function base:FindFirstChildWhichIsA(name)
		for _, child in ipairs(state[self].children) do
			if state[child].def.isa[name] then
				return child
			end
		end
		return nil
	end
	function base:WaitForChild(name, timeout)
		local rec = state[self]
		local found = findChild(rec, name)
		if found then
			return found
		end
		local thread = coroutine.running()
		local waiter = { thread = thread, done = false, name = name, parent = self, timeout = timeout,
			since = scheduler.now }
		rec.waiters[name] = rec.waiters[name] or {}
		table.insert(rec.waiters[name], waiter)
		table.insert(rec.world.waiting, waiter)
		if timeout then
			local expire = coroutine.create(function()
				if not waiter.done then
					waiter.done = true
					local list = rec.waiters[name]
					if list then
						for i, other in ipairs(list) do
							if other == waiter then
								table.remove(list, i)
								break
							end
						end
					end
					scheduler:resume(rec.world, thread, nil)
				end
			end)
			scheduler:at(scheduler.now + timeout, rec.world, expire, table.pack())
		end
		return coroutine.yield()
	end
	function base:GetChildren()
		return { table.unpack(state[self].children) }
	end
	function base:GetDescendants()
		local out = {}
		local function walk(node)
			for _, child in ipairs(state[node].children) do
				out[#out + 1] = child
				walk(child)
			end
		end
		walk(self)
		return out
	end
	function base:IsDescendantOf(ancestor)
		return isDescendantOf(self, ancestor)
	end
	function base:GetFullName()
		return fullName(self)
	end
	function base:Destroy()
		local rec = state[self]
		if rec.destroyed then
			return
		end
		fire(rec, "Destroying")
		setParent(self, nil)
		rec.destroyed = true
		for _, child in ipairs({ table.unpack(rec.children) }) do
			base.Destroy(child)
		end
		for key, signal in pairs(rec.signals) do
			if key ~= "Destroying" then
				signal.list = {}
			end
		end
		rec.propertySignals = {}
		rec.attributeSignals = {}
		if System.onDestroy then
			System.onDestroy(self, rec)
		end
	end
	function base:ClearAllChildren()
		for _, child in ipairs({ table.unpack(state[self].children) }) do
			base.Destroy(child)
		end
	end
	function base:Clone()
		local rec = state[self]
		local copy = System.create(rec.world, rec.class, rec.name)
		local target = state[copy]
		for key, value in pairs(rec.props) do
			target.props[key] = value
		end
		for key, value in pairs(rec.attributes) do
			target.attributes[key] = value
		end
		target.source = rec.source
		for _, child in ipairs(rec.children) do
			setParent(base.Clone(child), copy)
		end
		return copy
	end
	function base:SetAttribute(name, value)
		local rec = state[self]
		local kind = typeOf(value)
		if value ~= nil and kind ~= "number" and kind ~= "string" and kind ~= "boolean" and kind ~= "Color3"
			and kind ~= "Vector2" and kind ~= "UDim2" and kind ~= "UDim" and kind ~= "NumberRange" then
			error(kind .. " is not a supported attribute type", 2)
		end
		if rec.attributes[name] == value then
			return
		end
		rec.attributes[name] = value
		local signal = rec.attributeSignals[name]
		if signal then
			signal:Fire()
		end
		fire(rec, "AttributeChanged", name)
		if System.onAttribute then
			System.onAttribute(self, rec, name, value)
		end
	end
	function base:GetAttribute(name)
		return state[self].attributes[name]
	end
	function base:GetAttributes()
		local copy = {}
		for key, value in pairs(state[self].attributes) do
			copy[key] = value
		end
		return copy
	end
	function base:GetAttributeChangedSignal(name)
		local rec = state[self]
		rec.attributeSignals[name] = rec.attributeSignals[name] or scheduler:signal(rec.world)
		return rec.attributeSignals[name]
	end
	function base:GetPropertyChangedSignal(name)
		local rec = state[self]
		if rec.def.props[name] == nil and name ~= "AbsoluteSize" and name ~= "AbsolutePosition" and name ~= "Name"
			and name ~= "Parent" then
			error(string.format("%s is not a valid property name of %s", tostring(name), rec.class), 2)
		end
		rec.propertySignals[name] = rec.propertySignals[name] or scheduler:signal(rec.world)
		if (name == "AbsoluteSize" or name == "AbsolutePosition") and System.watchGeometry then
			System.watchGeometry(self, rec)
		end
		return rec.propertySignals[name]
	end

	meta.__index = function(self, key)
		local rec = state[self]
		local method = base[key]
		if method then
			return method
		end
		if key == "Name" then
			return rec.name
		elseif key == "ClassName" then
			return rec.class
		elseif key == "Parent" then
			return rec.parent
		end
		local default = rec.def.props[key]
		if default ~= nil then
			local value = rec.props[key]
			if value ~= nil then
				return value
			end
			if default == NONE then
				return nil
			end
			return default
		end
		if rec.def.events[key] then
			return signalFor(rec, key)
		end
		for className in pairs(rec.def.isa) do
			local methods = System.methods[className]
			if methods and methods[key] then
				return methods[key]
			end
			local getters = System.getters[className]
			if getters and getters[key] then
				return getters[key](self, rec)
			end
		end
		local child = findChild(rec, key)
		if child then
			return child
		end
		error(string.format("%s is not a valid member of %s \"%s\"", tostring(key), rec.class, fullName(self)), 2)
	end
	meta.__newindex = function(self, key, value)
		local rec = state[self]
		if key == "Parent" then
			setParent(self, value)
		elseif key == "Name" then
			assert(type(value) == "string", "Name must be a string")
			if rec.name ~= value then
				local moved = collectSubtree(self)
				local oldPaths = {}
				for index, node in ipairs(moved) do
					if inDataModel(node) then
						oldPaths[index] = fullName(node)
					end
				end
				rec.name = value
				reindexSubtree(moved, oldPaths)
				if rec.propertySignals.Name then
					rec.propertySignals.Name:Fire()
				end
				fire(rec, "Changed", "Name")
			end
		elseif rec.def.props[key] ~= nil then
			setProperty(self, key, value)
		elseif key == "OnInvoke" then
			rec.props[key] = value
		else
			error(string.format("%s is not a valid member of %s \"%s\"", tostring(key), rec.class, fullName(self)), 2)
		end
	end
	meta.__tostring = function(self)
		return state[self].name
	end

	System.setParent = setParent
	return System
end

return Instances
