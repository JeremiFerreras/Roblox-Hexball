-- A "world" is one view of the game: the server's, or one player's client. Each has its own
-- instance tree, module cache, globals and event queue, exactly like separate Luau VMs.
local Compat = require("./compat")

local World = {}

local CLIENT_SERVICES = { ReplicatedFirst = true, ReplicatedStorage = true }

function World.new(sim, kind, options)
	local system, types, scheduler = sim.system, sim.types, sim.scheduler
	local world = {
		kind = kind,
		name = options.name or kind,
		viewport = options.viewport or types.Vector2.new(1280, 720),
		inset = options.inset or 58,
		touch = options.touch == true,
		queue = {}, flushing = false, cancelled = {}, closed = false,
		waiting = {}, geometry = {}, tweens = {}, sounds = {}, soundCache = {}, audio = {},
		assetDurations = sim.assetDurations, unknownAssets = {},
		errors = {}, warnings = {}, prints = {}, paths = {}, modules = {},
		propertyWrites = 0, preloads = 0, render3d = true, started = scheduler.now,
	}
	local record = system.record

	local game = system.create(world, "DataModel", "game")
	world.game = game
	local services = {}
	local function service(name)
		local found = services[name]
		if not found then
			found = system.create(world, name, name)
			services[name] = found
			found.Parent = game
			world.paths[name] = found
		end
		return found
	end
	world.service = service
	system.methods.DataModel = {
		GetService = function(self, name)
			local owner = record(self).world
			return owner.service(name)
		end,
		BindToClose = function() end,
	}

	local function buildNode(entry, parent)
		local inst = system.create(world, entry.class, entry.name)
		local rec = record(inst)
		if entry.source then
			rec.source = entry.source
		end
		local props = entry.props
		if props.RunContext then
			rec.props.RunContext = sim.runContexts[props.RunContext] or sim.enum.RunContext.Legacy
		end
		if props.Disabled ~= nil then
			rec.props.Disabled = props.Disabled
		end
		if props.Enabled ~= nil and rec.def.props.Enabled ~= nil then
			rec.props.Enabled = props.Enabled
		end
		if entry.class == "InputAction" then
			rec.valueType = props.Type or 0
		end
		for name, value in pairs(sim.initialAttributes[entry.path] or {}) do
			rec.attributes[name] = value
		end
		system.setParent(inst, parent)
		world.paths[system.fullName(inst)] = inst
		for _, childEntry in ipairs(entry.children) do
			buildNode(childEntry, inst)
		end
		return inst
	end
	for _, entry in ipairs(sim.bundle.tree) do
		if kind == "server" or CLIENT_SERVICES[entry.name] then
			local root = service(entry.name)
			for name, value in pairs(sim.initialAttributes[entry.path] or {}) do
				record(root).attributes[name] = value
			end
			for _, childEntry in ipairs(entry.children) do
				buildNode(childEntry, root)
			end
		end
	end
	service("Players")
	service("RunService")
	service("Workspace")
	if kind == "client" then
		local camera = system.create(world, "Camera", "Camera")
		camera.Parent = service("Workspace")
		system.setProperty(service("Workspace"), "CurrentCamera", camera)
	end

	-- Replicate the server-created Hub model into simulated client Workspaces.
	if kind == "client" and sim.server then
		local sourceHub = sim.server.service("Workspace"):FindFirstChild("SimpleSoccerHub")
		if sourceHub then
			local function copyTree(source, parent)
				local original = record(source)
				local clone = system.create(world, original.class, original.name)
				local target = record(clone)
				for key, value in pairs(original.props) do target.props[key] = value end
				for key, value in pairs(original.attributes) do target.attributes[key] = value end
				clone.Parent = parent
				world.paths[system.fullName(clone)] = clone
				for _, child in ipairs(original.children) do copyTree(child, clone) end
				return clone
			end
			copyTree(sourceHub, service("Workspace"))
		end
	end

	-- Globals the game's scripts see. Nothing from the simulator leaks in.
	local task = scheduler:library(world)
	local function robloxType(value)
		local named = system.typeOf(value)
		if named == "Instance" or types.kindOf(value) then
			return "userdata"
		end
		return type(value)
	end
	local function text(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[#parts + 1] = tostring((select(i, ...)))
		end
		return table.concat(parts, " ")
	end
	local function clock()
		return 1000 + scheduler.now
	end
	local env = {
		game = game, workspace = service("Workspace"), task = task, Enum = sim.enum,
		Instance = {
			new = function(className, parent)
				local inst = system.create(world, className)
				if className == "Sound" or className == "SoundGroup" or system.record(inst).def.isa.GuiBase2d
					or system.record(inst).def.isa.UIBase or system.record(inst).def.isa.BasePart
					or system.record(inst).def.isa.BaseRemoteEvent or className == "Model"
					or className == "BindableFunction" or className == "Folder"
					or className == "Configuration" or className == "TeleportOptions"
					or className == "ColorCorrectionEffect" or className == "BloomEffect"
					or className == "SunRaysEffect" or className == "Atmosphere"
					or className == "ProximityPrompt" then
					world.created = (world.created or 0) + 1
				else
					error("Unable to create an Instance of type \"" .. className .. "\"", 2)
				end
				if parent then
					inst.Parent = parent
				end
				return inst
			end,
		},
		typeof = system.typeOf, type = robloxType,
		print = function(...)
			world.prints[#world.prints + 1] = text(...)
		end,
		warn = function(...)
			world.warnings[#world.warnings + 1] = { time = scheduler.now, message = text(...) }
		end,
		os = { clock = clock, time = function() return 1767225600 + math.floor(scheduler.now) end,
			difftime = function(a, b) return a - b end },
		tick = clock, time = function() return scheduler.now end,
	}
	for _, name in ipairs({ "Vector2", "Vector3", "Color3", "UDim", "UDim2", "NumberRange", "ColorSequence",
		"ColorSequenceKeypoint", "NumberSequence", "NumberSequenceKeypoint", "Random", "CFrame" }) do
		env[name] = types[name]
	end
	env.TweenInfo = sim.tweenInfo
	-- Listed one by one: in Luau _G is not the table of builtins.
	env.assert, env.error, env.ipairs, env.next, env.pairs = assert, error, ipairs, next, pairs
	env.pcall, env.xpcall, env.select, env.tonumber, env.tostring = pcall, xpcall, select, tonumber, tostring
	env.rawequal, env.rawget, env.rawset = rawequal, rawget, rawset
	env.setmetatable, env.getmetatable = setmetatable, getmetatable
	env.math, env.table, env.string, env.coroutine = math, table, string, coroutine
	env.bit32, env.buffer, env.utf8, env.unpack = bit32, buffer, utf8, table.unpack
	env.debug = { traceback = debug.traceback, profilebegin = function() end, profileend = function() end }
	env._G = {}
	env.shared = {}

	local function load(inst)
		local rec = record(inst)
		local source = rec.source and sim.bundle.sources[rec.source]
		assert(source, "no source for " .. system.fullName(inst))
		local scriptEnv = {}
		for key, value in pairs(env) do
			scriptEnv[key] = value
		end
		scriptEnv.script = inst
		scriptEnv.require = world.require
		local chunk, failure = Compat.compile(source, "@" .. rec.source, scriptEnv)
		if not chunk then
			error("syntax error: " .. tostring(failure), 0)
		end
		return chunk
	end

	local loading = {}
	function world.require(inst)
		assert(system.typeOf(inst) == "Instance", "Attempted to call require with invalid argument(s).")
		local rec = record(inst)
		if rec.native then
			return rec.native
		end
		assert(rec.class == "ModuleScript", "require: " .. rec.name .. " is not a ModuleScript")
		local cached = world.modules[inst]
		if cached == nil then
			if loading[inst] and loading[inst] == coroutine.running() then
				error("Requested module was required recursively", 2)
			end
			while loading[inst] do
				task.wait()
				if world.modules[inst] ~= nil then
					return world.modules[inst]
				end
			end
			loading[inst] = coroutine.running()
			local results = table.pack(load(inst)())
			loading[inst] = nil
			assert(results.n == 1, "Module code did not return exactly one value: " .. system.fullName(inst))
			cached = results[1]
			if sim.onModule then
				sim.onModule(world, rec.name, cached)
			end
			world.modules[inst] = cached
		end
		return cached
	end

	function world.run(inst)
		scheduler:spawn(world, function()
			load(inst)()
		end)
		scheduler:flush(world)
	end

	-- Scripts that would start on their own in this world, in start order.
	function world.scripts()
		local first, rest = {}, {}
		local function walk(inst, inFirst)
			local rec = record(inst)
			if rec.def.isa.BaseScript and rec.props.Disabled ~= true and rec.props.Enabled ~= false then
				local context = inst.RunContext
				if kind == "server" then
					if rec.class == "Script" and context ~= sim.enum.RunContext.Client then
						rest[#rest + 1] = inst
					end
				elseif inFirst and rec.class == "LocalScript" then
					first[#first + 1] = inst
				elseif context == sim.enum.RunContext.Client then
					rest[#rest + 1] = inst
				end
			end
			for _, other in ipairs(rec.children) do
				walk(other, inFirst)
			end
		end
		if kind == "server" then
			walk(service("ServerScriptService"), false)
		else
			walk(service("ReplicatedFirst"), true)
			walk(service("ReplicatedStorage"), false)
		end
		return first, rest
	end

	world.env = env
	return world
end

return World
