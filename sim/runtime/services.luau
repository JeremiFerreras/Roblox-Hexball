-- Engine services over virtual time: tweens, sounds, geometry signals and the singletons the
-- game talks to. Behaviour follows the documented Roblox behaviour the game depends on.
local Services = {}

local SOUND_LOAD_SECONDS = 0.35 -- first download of an asset on a client

local function easing(style, t)
	if style == "Linear" then
		return t
	elseif style == "Quad" then
		return t * t
	elseif style == "Cubic" then
		return t * t * t
	elseif style == "Quart" then
		return t ^ 4
	elseif style == "Quint" then
		return t ^ 5
	elseif style == "Sine" then
		return 1 - math.cos(t * math.pi / 2)
	elseif style == "Back" then
		return t * t * (2.70158 * t - 1.70158)
	elseif style == "Exponential" then
		return t == 0 and 0 or 2 ^ (10 * (t - 1))
	end
	error("tween easing style " .. style .. " is not modelled (sim/runtime/services.luau)")
end

local function ease(style, direction, t)
	if direction == "In" then
		return easing(style, t)
	elseif direction == "Out" then
		return 1 - easing(style, 1 - t)
	elseif t < 0.5 then
		return easing(style, 2 * t) / 2
	end
	return 1 - easing(style, 2 - 2 * t) / 2
end

function Services.install(system, types, enum, scheduler, layout)
	local api = {}
	local record = system.record
	local methods, getters = system.methods, system.getters

	-- Tweens --------------------------------------------------------------------
	local function lerpValue(a, b, t)
		local kind = types.kindOf(a)
		if kind then
			if kind == "UDim" then
				return types.UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t)
			end
			return a:Lerp(b, t)
		elseif type(a) == "number" then
			return a + (b - a) * t
		end
		return t >= 1 and b or a
	end

	local function finishTween(tween, state)
		local rec = record(tween)
		local data = rec.tween
		if not data.playing then
			return
		end
		data.playing = false
		local active = rec.world.tweens
		for i, other in ipairs(active) do
			if other == tween then
				table.remove(active, i)
				break
			end
		end
		system.fire(tween, "Completed", state)
	end

	methods.TweenService = {
		Create = function(_, object, info, goal)
			assert(system.typeOf(object) == "Instance", "TweenService:Create needs an Instance")
			assert(system.typeOf(info) == "TweenInfo", "TweenService:Create needs a TweenInfo")
			local target = record(object)
			local count = 0
			for key, value in pairs(goal) do
				local default = target.def.props[key]
				if default == nil then
					error(string.format("TweenService:Create no property named '%s' for object '%s'", tostring(key),
						target.name), 2)
				end
				local expected, got = system.typeOf(default), system.typeOf(value)
				if expected ~= got or (got ~= "number" and got ~= "boolean" and got ~= "Color3" and got ~= "UDim"
					and got ~= "UDim2" and got ~= "Vector2") then
					error(string.format("TweenService:Create property '%s' cannot be tweened (%s)", key, got), 2)
				end
				count = count + 1
			end
			assert(count > 0, "TweenService:Create needs at least one property")
			local tween = system.create(target.world, "Tween")
			record(tween).tween = { object = object, info = info, goal = goal, playing = false }
			return tween
		end,
	}
	methods.Tween = {
		Play = function(self)
			local rec = record(self)
			local data = rec.tween
			if record(data.object).destroyed then
				return
			end
			-- A newer tween on the same property cancels the older one.
			for _, other in ipairs({ table.unpack(rec.world.tweens) }) do
				local theirs = record(other).tween
				if other ~= self and theirs.object == data.object then
					for key in pairs(data.goal) do
						if theirs.goal[key] ~= nil then
							finishTween(other, enum.PlaybackState.Cancelled)
							break
						end
					end
				end
			end
			if data.playing then
				return
			end
			data.playing, data.elapsed, data.from = true, 0, nil
			rec.world.tweens[#rec.world.tweens + 1] = self
		end,
		Cancel = function(self)
			finishTween(self, enum.PlaybackState.Cancelled)
		end,
	}

	local function stepTweens(world, dt)
		for _, tween in ipairs({ table.unpack(world.tweens) }) do
			local data = record(tween).tween
			if data.playing then
				if record(data.object).destroyed then
					finishTween(tween, enum.PlaybackState.Cancelled)
				else
					data.elapsed = data.elapsed + dt
					local info = data.info
					if data.elapsed >= info.DelayTime then
						if not data.from then
							data.from = {}
							for key in pairs(data.goal) do
								data.from[key] = data.object[key]
							end
						end
						local t = info.Time <= 0 and 1 or math.min(1, (data.elapsed - info.DelayTime) / info.Time)
						local alpha = ease(info.EasingStyle.Name, info.EasingDirection.Name, t)
						for key, goal in pairs(data.goal) do
							if t >= 1 then
								system.setProperty(data.object, key, goal)
							else
								system.setProperty(data.object, key, lerpValue(data.from[key], goal, alpha))
							end
						end
						if t >= 1 then
							finishTween(tween, enum.PlaybackState.Completed)
						end
					end
				end
			end
		end
	end

	-- Sounds ----------------------------------------------------------------------
	local function sync(inst)
		local rec = record(inst)
		local id = rec.props.SoundId or ""
		local data = rec.sound
		if not data then
			data = { id = "", playing = false, position = 0 }
			rec.sound = data
			rec.world.sounds[#rec.world.sounds + 1] = inst
		end
		if data.id ~= id then
			data.id, data.playing, data.position = id, false, 0
			if id ~= "" then
				local cached = rec.world.soundCache[id]
				data.loadedAt = cached or scheduler.now + SOUND_LOAD_SECONDS
				rec.world.soundCache[id] = data.loadedAt
			else
				data.loadedAt = nil
			end
		end
		return data, rec
	end

	local function isLoaded(data)
		return data.loadedAt ~= nil and scheduler.now >= data.loadedAt - 1e-9
	end

	local function timeLength(rec, data)
		if not isLoaded(data) then
			return 0
		end
		local duration = rec.world.assetDurations[data.id]
		if not duration then
			rec.world.unknownAssets[data.id] = true
			return 30
		end
		return duration
	end

	local function bounds(inst, rec, data)
		local first, last = 0, timeLength(rec, data)
		if inst.PlaybackRegionsEnabled then
			local region = inst.PlaybackRegion
			first, last = region.Min, math.min(region.Max, last)
		end
		return first, last
	end

	getters.Sound = {
		IsLoaded = function(inst)
			return isLoaded((sync(inst)))
		end,
		IsPlaying = function(inst)
			return (sync(inst)).playing
		end,
		TimeLength = function(inst)
			local data, rec = sync(inst)
			return timeLength(rec, data)
		end,
	}
	local function start(inst, restart)
		local data, rec = sync(inst)
		if restart then
			data.position = nil
		end
		data.playing = true
		local group = inst.SoundGroup
		local log = rec.world.audio
		log[#log + 1] = {
			time = scheduler.now, name = rec.name, id = data.id,
			from = inst.PlaybackRegionsEnabled and inst.PlaybackRegion.Min or 0,
			to = inst.PlaybackRegionsEnabled and inst.PlaybackRegion.Max or 0,
			group = group and group.Name or "", groupVolume = group and group.Volume or 1,
			attached = rec.parent ~= nil, loaded = isLoaded(data),
		}
		system.fire(inst, "Played", data.id)
	end
	methods.Sound = {
		Play = function(self)
			start(self, true)
		end,
		Resume = function(self)
			start(self, false)
		end,
		Pause = function(self)
			(sync(self)).playing = false
		end,
		Stop = function(self)
			local data = sync(self)
			local was = data.playing
			data.playing, data.position = false, 0
			if was then
				system.fire(self, "Stopped", data.id)
			end
		end,
	}

	local function stepSounds(world, dt)
		for index = #world.sounds, 1, -1 do
			local inst = world.sounds[index]
			local rec = record(inst)
			if rec.destroyed then
				table.remove(world.sounds, index)
			else
				local data = sync(inst)
				if data.playing and isLoaded(data) then
					local first, last = bounds(inst, rec, data)
					data.position = math.max(first, (data.position or first) + dt * inst.PlaybackSpeed)
					if data.position >= last - 1e-9 then
						if inst.Looped then
							data.position = first
						else
							data.playing, data.position = false, 0
							system.fire(inst, "Ended", data.id)
						end
					end
				end
			end
		end
	end

	-- Singletons -------------------------------------------------------------------
	methods.ContentProvider = {
		PreloadAsync = function(self, list)
			local world = record(self).world
			world.preloads = world.preloads + 1
			local latest = scheduler.now
			for _, item in ipairs(list) do
				if system.typeOf(item) == "Instance" and record(item).class == "Sound" then
					local data = sync(item)
					latest = math.max(latest, data.loadedAt or 0)
				end
			end
			scheduler:library(world).wait(latest - scheduler.now)
		end,
	}
	methods.RunService = {
		IsClient = function(self) return record(self).world.kind == "client" end,
		IsServer = function(self) return record(self).world.kind == "server" end,
		IsStudio = function() return false end,
		Set3dRenderingEnabled = function(self, enabled)
			assert(record(self).world.kind == "client", "Set3dRenderingEnabled is client only")
			record(self).world.render3d = enabled
		end,
	}
	methods.ReplicatedFirst = {
		RemoveDefaultLoadingScreen = function() end,
	}
	methods.UserInputService = methods.UserInputService or {}
	-- No gamepads are attached in the simulator.
	methods.UserInputService.GetConnectedGamepads = function() return {} end
	-- No text box has focus in the simulator.
	methods.UserInputService.GetFocusedTextBox = function() return nil end
	methods.GuiService = {
		GetGuiInset = function(self)
			return types.Vector2.new(0, record(self).world.inset), types.Vector2.new(0, 0)
		end,
		SetEmotesMenuOpen = function(self, isOpen)
			record(self).world.emotesMenuOpen = isOpen == true
		end,
		GetEmotesMenuOpen = function(self)
			return record(self).world.emotesMenuOpen == true
		end,
	}
	methods.TextService = {
		GetTextSize = function(_, value, textSize, font, maxBounds)
			-- A stable width estimate for headless layout. Roblox uses its real font rasterizer;
			-- the simulator only needs a close bound so clipping and positioning can be tested.
			local text = tostring(value or "")
			local size = math.max(1, tonumber(textSize) or 14)
			local units = 0
			for _, codepoint in utf8.codes(text) do
				local factor = 0.56
				if codepoint == 32 then
					factor = 0.32
				elseif codepoint < 128 then
					local character = string.char(codepoint)
					if string.find("ilI.,'!:;|", character, 1, true) then
						factor = 0.28
					elseif string.find("MW@#%&", character, 1, true) then
						factor = 0.82
					elseif codepoint >= 65 and codepoint <= 90 then
						factor = 0.64
					end
				else
					factor = 0.58
				end
				units = units + factor
			end
			local rawWidth = units * size
			local maxWidth = maxBounds and maxBounds.X or rawWidth
			local maxHeight = maxBounds and maxBounds.Y or math.huge
			maxWidth = math.max(0, maxWidth)
			local lines = maxWidth > 0 and math.max(1, math.ceil(rawWidth / maxWidth)) or 1
			return types.Vector2.new(
				math.min(rawWidth, maxWidth),
				math.min(size * 1.2 * lines, maxHeight)
			)
		end,
	}
	methods.Model = {
		MoveTo = function(self, position)
			local root = self:FindFirstChild("HumanoidRootPart", true)
			if root then
				root.Position = position
				return
			end
			for _, item in ipairs(self:GetDescendants()) do
				if item:IsA("BasePart") then
					item.Position = position
					return
				end
			end
		end,
	}
	local function loadPlayerCharacter(self)
		local world = record(self).world
		local character = system.create(world, "Model", self.Name .. "Character")
		local root = system.create(world, "Part", "HumanoidRootPart")
		root.Size = types.Vector3.new(2, 2, 1)
		root.Anchored = false
		root.Parent = character
		local humanoid = system.create(world, "Humanoid", "Humanoid")
		humanoid.Parent = character
		character:SetAttribute("SimulationAvatarRig", "R15")
		character.Parent = world.service("Workspace")
		system.setProperty(self, "Character", character)
		system.fire(self, "CharacterAdded", character)
		return character
	end
	methods.Player = {
		-- Friendships are set by a scenario: world.friends["<userId>:<otherUserId>"] = true.
		IsFriendsWith = function(self, userId)
			local friends = record(self).world.friends
			return friends ~= nil and friends[self.UserId .. ":" .. userId] == true
		end,
		Kick = function(self, message)
			local world = record(self).world
			world.kicks = world.kicks or {}
			table.insert(world.kicks, { userId = self.UserId, message = message })
		end,
		LoadCharacterAsync = loadPlayerCharacter,
		-- Kept for older scenarios; the game server now uses the standard API.
		LoadCharacterWithAvatarRulesAsync = function(self, rules)
			assert(type(rules) == "table" and type(rules.AvatarRules) == "table"
				and type(rules.AvatarRules.AvatarAnimationRules) == "table",
				"LoadCharacterWithAvatarRulesAsync expects an AvatarRules tree")
			return loadPlayerCharacter(self)
		end,
	}
	local guidSequence = 0
	methods.HttpService = {
		GenerateGUID = function(_, wrapInBraces)
			guidSequence += 1
			local value = string.format("a11ce000-0000-4000-8000-%012d", guidSequence)
			return wrapInBraces == false and value or ("{" .. value .. "}")
		end,
	}
	methods.LocalizationService = {
		GetCountryRegionForPlayerAsync = function(_, player)
			assert(player ~= nil and player.ClassName == "Player", "GetCountryRegionForPlayerAsync needs a Player")
			return "DO"
		end,
	}
	methods.DataStoreService = {
		GetDataStore = function(self, name)
			assert(type(name) == "string" and name ~= "", "DataStore name must be a non-empty string")
			local world = record(self).world
			world.dataStores = world.dataStores or {}
			local store = world.dataStores[name]
			if store then return store end
			store = { _name = name, _values = {} }
			-- Roblox hands out copies: a caller changing a table it read must not change the stored value.
			local function copyValue(value)
				if type(value) ~= "table" then
					return value
				end
				local out = {}
				for k, v in pairs(value) do
					out[k] = copyValue(v)
				end
				return out
			end
			function store:GetAsync(key)
				assert(type(key) == "string", "DataStore key must be a string")
				return copyValue(self._values[key])
			end
			function store:UpdateAsync(key, transform)
				assert(type(key) == "string", "DataStore key must be a string")
				assert(type(transform) == "function", "UpdateAsync needs a transform callback")
				local nextValue = transform(copyValue(self._values[key]))
				if nextValue ~= nil then
					self._values[key] = copyValue(nextValue)
				end
				return copyValue(nextValue)
			end
			world.dataStores[name] = store
			return store
		end,
	}
	-- Shared memory between servers: one world here, with the same expiry by virtual time.
	local function copied(value)
		if type(value) ~= "table" then
			return value
		end
		local out = {}
		for k, v in pairs(value) do
			out[k] = copied(v)
		end
		return out
	end
	methods.MemoryStoreService = {
		GetHashMap = function(self, name)
			assert(type(name) == "string" and name ~= "", "MemoryStore map name must be a non-empty string")
			local world = record(self).world
			world.memoryMaps = world.memoryMaps or {}
			local map = world.memoryMaps[name]
			if map then return map end
			map = { _values = {} }
			function map:SetAsync(key, value, expiration)
				assert(type(key) == "string" and value ~= nil, "SetAsync needs a key and a value")
				assert(type(expiration) == "number" and expiration > 0, "SetAsync needs an expiration")
				self._values[key] = { value = copied(value), expires = scheduler.now + expiration }
				return true
			end
			function map:GetAsync(key)
				local entry = self._values[key]
				if not entry or scheduler.now >= entry.expires then return nil end
				return copied(entry.value)
			end
			function map:RemoveAsync(key)
				self._values[key] = nil
			end
			world.memoryMaps[name] = map
			return map
		end,
	}
	-- Sorted maps (the shared list of private rooms): same expiry, plus an ordered range read.
	methods.MemoryStoreService.GetSortedMap = function(self, name)
		assert(type(name) == "string" and name ~= "", "MemoryStore map name must be a non-empty string")
		local world = record(self).world
		world.memorySorted = world.memorySorted or {}
		local map = world.memorySorted[name]
		if map then return map end
		map = { _values = {} }
		function map:SetAsync(key, value, expiration)
			assert(type(key) == "string" and value ~= nil, "SetAsync needs a key and a value")
			assert(type(expiration) == "number" and expiration > 0, "SetAsync needs an expiration")
			self._values[key] = { value = copied(value), expires = scheduler.now + expiration }
			return true
		end
		function map:GetAsync(key)
			local entry = self._values[key]
			if not entry or scheduler.now >= entry.expires then return nil end
			return copied(entry.value)
		end
		function map:RemoveAsync(key)
			self._values[key] = nil
		end
		function map:GetRangeAsync(direction, count)
			local keys = {}
			for key, entry in pairs(self._values) do
				if scheduler.now < entry.expires then table.insert(keys, key) end
			end
			table.sort(keys)
			local items = {}
			for _, key in ipairs(keys) do
				if #items >= count then break end
				table.insert(items, { key = key, value = copied(self._values[key].value) })
			end
			return items
		end
		world.memorySorted[name] = map
		return map
	end
	-- Teleports are recorded instead of performed: `world.teleports`. `world.teleportFails` counts
	-- how many of the next calls throw.
	methods.TeleportService = {
		ReserveServer = function(self, placeId)
			assert(type(placeId) == "number", "ReserveServer needs a place id")
			local world = record(self).world
			world.reserved = (world.reserved or 0) + 1
			return "access-" .. world.reserved, "private-" .. world.reserved
		end,
		TeleportAsync = function(self, placeId, players, options)
			assert(type(placeId) == "number" and type(players) == "table" and #players > 0, "TeleportAsync needs players")
			local world = record(self).world
			if (world.teleportFails or 0) > 0 then
				world.teleportFails -= 1
				error("teleport failed (simulated)")
			end
			world.teleports = world.teleports or {}
			for _, player in ipairs(players) do
				table.insert(world.teleports, {
					userId = player.UserId, placeId = placeId,
					accessCode = options and options.ReservedServerAccessCode or "",
					jobId = options and options.ServerInstanceId or "",
				})
			end
		end,
	}
	-- Passes: a scenario sets world.passes["<userId>:<passId>"] to "owned" or "trial"; world.passFails
	-- counts how many of the next questions throw. Purchase windows asked for go to world.prompts.
	methods.MarketplaceService = {
		GetPassOwnershipAsync = function(self, player, passId)
			assert(type(player) ~= "number" and type(passId) == "number", "GetPassOwnershipAsync needs a player and a pass id")
			local world = record(self).world
			if (world.passFails or 0) > 0 then
				world.passFails -= 1
				error("marketplace unavailable (simulated)")
			end
			local state = world.passes and world.passes[player.UserId .. ":" .. passId]
			return { Owned = state == "owned", Active = state == "owned" or state == "trial" }
		end,
		PromptGamePassPurchase = function(self, player, passId)
			assert(type(passId) == "number", "PromptGamePassPurchase needs a pass id")
			local world = record(self).world
			world.prompts = world.prompts or {}
			table.insert(world.prompts, { userId = player.UserId, passId = passId })
		end,
	}
	methods.Players = {
		GetPlayers = function(self)
			local out = {}
			for _, child in ipairs(record(self).children) do
				if record(child).class == "Player" then
					out[#out + 1] = child
				end
			end
			return out
		end,
		-- A plain R15 rig (with one hat), enough for code that poses an avatar; it looks like nobody.
		CreateHumanoidModelFromUserIdAsync = function(self, userId)
			local world = record(self).world
			assert(world.kind == "server", "CreateHumanoidModelFromUserIdAsync is server only")
			return Services.buildAvatar(system, types, world)
		end,
		GetPlayerByUserId = function(self, userId)
			for _, child in ipairs(record(self).children) do
				if record(child).class == "Player" and child.UserId == userId then
					return child
				end
			end
			return nil
		end,
	}
	methods.StarterGui = {
		SetCore = function(self, key, value)
			assert(key == "ResetButtonCallback", "StarterGui:SetCore key is not modelled")
			assert(value == false, "simulator only models disabling the reset button")
			local world = record(self).world
			world.coreSettings = world.coreSettings or {}
			world.coreSettings[key] = value
		end,
	}
	methods.BindableFunction = {
		Invoke = function(self, ...)
			local callback = record(self).props.OnInvoke
			assert(callback, "BindableFunction has no OnInvoke")
			return callback(...)
		end,
	}
	methods.InputAction = {
		GetState = function(self)
			local rec = record(self)
			if rec.state ~= nil then
				return rec.state
			end
			if rec.valueType == 2 then
				return types.Vector2.zero
			end
			return false
		end,
	}

	-- Geometry ---------------------------------------------------------------------
	getters.GuiBase2d = {
		AbsoluteSize = function(inst) return layout.absoluteSize(inst) end,
		AbsolutePosition = function(inst) return layout.absolutePosition(inst) end,
	}
	system.watchGeometry = function(inst, rec)
		if not rec.geometry then
			rec.geometry = { size = layout.absoluteSize(inst), position = layout.absolutePosition(inst) }
			rec.world.geometry[#rec.world.geometry + 1] = inst
		end
	end
	local function stepGeometry(world)
		for index = #world.geometry, 1, -1 do
			local inst = world.geometry[index]
			local rec = record(inst)
			if rec.destroyed then
				table.remove(world.geometry, index)
			else
				local size, position = layout.absoluteSize(inst), layout.absolutePosition(inst)
				local last = rec.geometry
				if size ~= last.size then
					last.size = size
					local signal = rec.propertySignals.AbsoluteSize
					if signal then
						signal:Fire()
					end
				end
				if position ~= last.position then
					last.position = position
					local signal = rec.propertySignals.AbsolutePosition
					if signal then
						signal:Fire()
					end
				end
			end
		end
	end

	api.stepTweens, api.stepSounds, api.stepGeometry = stepTweens, stepSounds, stepGeometry
	return api
end

-- Part name, size, parent part and where the joint sits on the parent and on the child.
local R15 = {
	{ "LowerTorso", { 2, 0.4, 1 }, "HumanoidRootPart", "Root", { 0, -1, 0 }, { 0, -0.2, 0 } },
	{ "UpperTorso", { 2, 1.6, 1 }, "LowerTorso", "Waist", { 0, 0.2, 0 }, { 0, -0.8, 0 } },
	{ "Head", { 1.2, 1.2, 1.2 }, "UpperTorso", "Neck", { 0, 0.8, 0 }, { 0, -0.6, 0 } },
}
for _, side in ipairs({ { "Right", 1 }, { "Left", -1 } }) do
	local name, x = side[1], side[2]
	table.insert(R15, { name .. "UpperArm", { 1, 1.17, 1 }, "UpperTorso", name .. "Shoulder", { x, 0.56, 0 }, { -x * 0.5, 0.39, 0 } })
	table.insert(R15, { name .. "LowerArm", { 1, 1.05, 1 }, name .. "UpperArm", name .. "Elbow", { 0, -0.33, 0 }, { 0, 0.26, 0 } })
	table.insert(R15, { name .. "Hand", { 1, 0.3, 1 }, name .. "LowerArm", name .. "Wrist", { 0, -0.5, 0 }, { 0, 0.12, 0 } })
	table.insert(R15, { name .. "UpperLeg", { 1, 1.22, 1 }, "LowerTorso", name .. "Hip", { x * 0.5, -0.2, 0 }, { 0, 0.42, 0 } })
	table.insert(R15, { name .. "LowerLeg", { 1, 1.19, 1 }, name .. "UpperLeg", name .. "Knee", { 0, -0.4, 0 }, { 0, 0.38, 0 } })
	table.insert(R15, { name .. "Foot", { 1, 0.3, 1 }, name .. "LowerLeg", name .. "Ankle", { 0, -0.55, 0 }, { 0, 0.1, 0 } })
end

function Services.buildAvatar(system, types, world)
	local model = system.create(world, "Model", "Avatar")
	local parts = {}
	local function part(name, size)
		local item = system.create(world, name == "HumanoidRootPart" and "Part" or "MeshPart", name)
		item.Size = types.Vector3.new(size[1], size[2], size[3])
		item.Parent = model
		parts[name] = item
		return item
	end
	part("HumanoidRootPart", { 2, 2, 1 })
	for _, entry in ipairs(R15) do
		local child = part(entry[1], entry[2])
		local joint = system.create(world, "Motor6D", entry[4])
		joint.Part0, joint.Part1 = parts[entry[3]], child
		joint.C0 = types.CFrame.new(table.unpack(entry[5]))
		joint.C1 = types.CFrame.new(table.unpack(entry[6]))
		joint.Parent = child
	end
	-- An accessory held by a shared attachment, as on a model that was never in the world.
	local hat = system.create(world, "Part", "Handle")
	hat.Size = types.Vector3.new(1.3, 0.35, 1.3)
	local own = system.create(world, "Attachment", "HatAttachment")
	own.CFrame = types.CFrame.new(0, -0.15, 0)
	own.Parent = hat
	local seat = system.create(world, "Attachment", "HatAttachment")
	seat.CFrame = types.CFrame.new(0, 0.6, 0)
	seat.Parent = parts.Head
	hat.Parent = model
	return model
end

return Services
