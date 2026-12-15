-- Runs the real game: one server world, any number of client worlds, a 60 Hz virtual clock.
local Types = require("./datatypes")
local Scheduler = require("./scheduler")
local Instances = require("./instance")
local Layout = require("./layout")
local Services = require("./services")
local Network = require("./network")
local World = require("./world")
local Snapshot = require("./snapshot")
local Bots = require("./bots")
local Json = require("./json")

local Harness = {}
Harness.__index = Harness

local DT = 1 / 60
Harness.DT = DT

local function emit(kind, value)
	print("@@" .. kind .. " " .. Json.encode(value))
end

function Harness.new(bundle, options)
	local self = setmetatable({}, Harness)
	self.bundle, self.options = bundle, options or {}
	self.types = Types
	self.enumsUsed = {}
	self.enum = Types.newEnum(function(enumName, itemName)
		self.enumsUsed[enumName .. "." .. itemName] = true
	end)
	self.tweenInfo = Types.newTweenInfo(self.enum)
	self.runContexts = { [0] = self.enum.RunContext.Legacy, [1] = self.enum.RunContext.Server,
		[2] = self.enum.RunContext.Client }
	self.scheduler = Scheduler.new(function(world, message)
		self:scriptError(world, message)
	end)
	self.system = Instances.newSystem(Types, self.enum, self.scheduler)
	self.layout = Layout.new(self.system, Types, self.enum)
	self.services = Services.install(self.system, Types, self.enum, self.scheduler, self.layout)
	math.randomseed(self.options.seed or 2024) -- the game's math.random repeats from run to run
	self.random = Types.Random.new(self.options.seed or 2024)
	self.network = Network.new(self, (self.options.seed or 2024) + 1)
	Network.install(self)
	self.initialAttributes = self.options.attributes or {}
	self.assetDurations = {}
	self.clients, self.playerList, self.clientOf = {}, {}, {}
	self.frame = 0
	self.checks, self.checkOrder = {}, {}
	self.history = {}
	self.truth = {}
	self.truthCollisions = 0
	self.stats = {
		goals = 0, kicks = 0, ownGoals = 0, finished = 0, overtimes = 0, serverSteps = 0, ballMaxSpeed = 0,
		playerMaxSpeed = 0, phases = {}, serverCpu = 0, clientCpu = 0, ruleEvents = {},
	}
	self.nextUserId = 1001
	self.system.onAttribute = function(inst, rec, name, value)
		if rec.world == self.server then
			self.network:replicateAttribute(self.system.fullName(inst), name, value)
		end
	end
	self.onModule = function(world, name, module)
		self:hook(world, name, module)
	end
	self.server = World.new(self, "server", { name = "server" })
	return self
end

function Harness:scriptError(world, message)
	local entry = { world = world.name, time = self.scheduler.now, message = message }
	world.errors[#world.errors + 1] = entry
	if #world.errors <= 5 then
		emit("ERROR", entry)
	end
end

-- Records a named check. A check fails for good the first time it is false.
function Harness:check(name, ok, detail)
	local entry = self.checks[name]
	if not entry then
		entry = { name = name, passed = 0, failed = 0, detail = "" }
		self.checks[name] = entry
		self.checkOrder[#self.checkOrder + 1] = entry
	end
	if ok then
		entry.passed = entry.passed + 1
		if entry.failed == 0 and detail then
			entry.detail = detail
		end
	else
		if entry.failed == 0 then
			entry.detail = string.format("t=%.2fs %s", self.scheduler.now, detail or "")
		end
		entry.failed = entry.failed + 1
	end
	return ok
end

-- Something worth a human's look that does not fail the run.
function Harness:finding(detail)
	emit("NOTE", { kind = "finding", detail = detail })
end

function Harness:metric(group, name, value, unit)
	emit("METRIC", { group = group, name = name, value = value, unit = unit or "" })
end

function Harness:series(name, labels, rows)
	emit("SERIES", { name = name, labels = labels, rows = rows })
end

-- Observation hooks. They wrap module functions and never change what the game computes.
function Harness:hook(world, name, module)
	if name == "StadiumAudioCatalog" and type(module) == "table" then
		local function collect(node, depth)
			if type(node) ~= "table" or depth > 4 then
				return
			end
			if type(node.soundId) == "number" and type(node.duration) == "number" then
				self.assetDurations["rbxassetid://" .. tostring(node.soundId)] = node.duration
			end
			for _, child in pairs(node) do
				collect(child, depth + 1)
			end
		end
		collect(module, 0)
	elseif world.kind == "server" and name == "LocalMatch2D" then
		local attach = module.attach
		module.attach = function(...)
			local match = attach(...)
			-- The default session's match is "the match" the scenarios inspect; matches of other
			-- sessions are observed too, but must not replace it or wipe its history.
			local attachOptions = select(2, ...)
			local sessionId = type(attachOptions) == "table" and attachOptions.sessionId or nil
			if sessionId ~= nil and sessionId ~= "main" then
				self.sessionMatches = self.sessionMatches or {}
				self.sessionMatches[sessionId] = match
			else
				self.match = match
				self.history = {}
			end
			local step = match.step
			match.step = function(instance, ...)
				local result = step(instance, ...)
				self:observeStep(instance, result)
				return result
			end
			return match
		end
	elseif world.kind == "client" and name == "NetCodec" then
		local decode = module.decodeState
		module.decodeState = function(...)
			local state, failure = decode(...)
			if state then
				world.state = state
				world.decoded = (world.decoded or 0) + 1
				self:compareState(world, state)
			else
				world.decodeFailures[failure or "?"] = (world.decodeFailures[failure or "?"] or 0) + 1
			end
			return state, failure
		end
	elseif world.kind == "client" and name == "SnapshotBuffer" then
		local sample = module.sample
		module.sample = function(buffer, now)
			local poses, status = sample(buffer, now)
			if poses then
				self:observeDrawing(world, buffer, now, poses, status)
			end
			return poses, status
		end
	elseif world.kind == "client" and name == "MainMenu" then
		local new = module.new
		module.new = function(...)
			world.menu = new(...)
			return world.menu
		end
	elseif world.kind == "client" and name == "PredictionGate" then
		-- Observes what is drawn for the player's own disc; never changes it.
		local resolve = module.resolve
		module.resolve = function(gate, px, py, sx, sy, radius, others, count, errorUnits, dt)
			local x, y, weight = resolve(gate, px, py, sx, sy, radius, others, count, errorUnits, dt)
			local pred = world.pred
			if pred then
				local frames = pred.frames
				local sharedGap, drawnGap = math.huge, math.huge
				for i = 1, count do
					local o = others[i]
					sharedGap = math.min(sharedGap, math.sqrt((o.x - sx) ^ 2 + (o.y - sy) ^ 2) - radius - o.radius)
					drawnGap = math.min(drawnGap, math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2) - radius - o.radius)
				end
				local last = pred.last
				local entry = {
					tick = last and last.tick, round = last and last.round, matchId = last and last.matchId, slot = last and last.slot,
					forecastX = last and last.x, forecastY = last and last.y,
					x = x, y = y, sx = sx, sy = sy, weight = weight,
					falseOverlap = drawnGap < -1e-6 and sharedGap >= 0,
					sharedOverlap = sharedGap < 0,
					dt = dt, errorUnits = errorUnits, px = px, py = py, drawnGap = drawnGap, sharedGap = sharedGap,
				}
				frames[#frames + 1] = entry
			end
			return x, y, weight
		end
	elseif world.kind == "client" and name == "NetPrediction" then
		world.pred = world.pred or { frames = {}, costs = {}, ticks = {} }
		local advance = module.advance
		module.advance = function(prediction, targetTick, mask)
			local before = prediction.world and prediction.world.tick or 0
			local started = os.clock()
			local actor, ball = advance(prediction, targetTick, mask)
			local pred = world.pred
			if prediction.tickOffset ~= nil then
				pred.costs[#pred.costs + 1] = (os.clock() - started) * 1e6
				pred.ticks[#pred.ticks + 1] = prediction.world and (prediction.world.tick - before) or 0
			end
			if actor and prediction.tickOffset ~= nil then
				local state = world.state
				pred.last = { tick = targetTick, round = state and state.round, matchId = state and state.matchId, slot = prediction.slot,
					x = actor.x, y = actor.y }
			else
				pred.last = nil
			end
			return actor, ball
		end
		local restore = module.restore
		module.restore = function(prediction, ...)
			local result = restore(prediction, ...)
			if prediction.correctionSample then
				local list = world.corrections
				list[#list + 1] = prediction.correction
				world.ballCorrections[#world.ballCorrections + 1] = prediction.ballCorrection
			end
			return result
		end
	end
end

-- Ground truth from the authoritative simulation, checked every physics tick.
function Harness:observeStep(match, result)
	local state, rules, stats = match.state, match.match, self.stats
	stats.serverSteps = stats.serverSteps + 1
	local ball = state.ball
	local function finite(n)
		return n == n and n > -1e6 and n < 1e6
	end
	local bodies = { ball }
	for _, p in ipairs(state.players) do
		bodies[#bodies + 1] = p
	end
	for index, body in ipairs(bodies) do
		local ok = finite(body.x) and finite(body.y) and finite(body.vx) and finite(body.vy)
		self:check("physics: positions and velocities are finite", ok, "disc " .. index)
		if ok and body.enabled ~= false then
			local speed = math.sqrt(body.vx * body.vx + body.vy * body.vy)
			local inside = math.abs(body.x) <= 420.5 and math.abs(body.y) <= 200.5
			self:check("physics: every active disc stays inside the stadium", inside,
				string.format("disc %d at (%.2f, %.2f)", index, body.x, body.y))
			if index == 1 then
				stats.ballMaxSpeed = math.max(stats.ballMaxSpeed, speed)
				self:check("physics: ball speed stays plausible (< 15 units/tick)", speed < 15,
					string.format("%.2f", speed))
			else
				stats.playerMaxSpeed = math.max(stats.playerMaxSpeed, speed)
				self:check("physics: player speed stays plausible (< 8 units/tick)", speed < 8,
					string.format("disc %d %.2f", index, speed))
			end
		end
	end
	-- Active players never end a tick deeply inside each other.
	for i = 1, #state.players do
		local a = state.players[i]
		if a.enabled ~= false then
			for j = i + 1, #state.players do
				local b = state.players[j]
				if b.enabled ~= false then
					local dx, dy = a.x - b.x, a.y - b.y
					local overlap = a.radius + b.radius - math.sqrt(dx * dx + dy * dy)
					self:check("physics: players do not sink into each other (< 6 units)", overlap < 6,
						string.format("%d and %d overlap %.2f", i, j, overlap))
				end
			end
		end
	end
	local scored = 0
	for _, event in ipairs(result.ruleEvents) do
		stats.ruleEvents[event.kind] = (stats.ruleEvents[event.kind] or 0) + 1
		if event.kind == "goalScored" then
			scored = scored + 1
			stats.goals = stats.goals + 1
			local line = 370
			self:check("rules: a goal means the ball crossed the goal line",
				math.abs(ball.x) >= line - 0.5 and math.abs(ball.y) <= 64.5,
				string.format("ball at (%.2f, %.2f)", ball.x, ball.y))
			if event.lastTouch and event.lastTouch.team ~= event.team then
				stats.ownGoals = stats.ownGoals + 1
			end
		elseif event.kind == "matchFinished" then
			stats.finished = stats.finished + 1
		elseif event.kind == "overtimeStarted" then
			stats.overtimes = stats.overtimes + 1
		end
	end
	for _, event in ipairs(result.physicsEvents) do
		if event.kind == "kick" and event.targetId == ball.id then
			stats.kicks = stats.kicks + 1
		end
	end
	local total = state.score.red + state.score.blue
	local previous = match.simScoreTotal
	if previous then
		self:check("rules: the score only changes by a goal or a new match",
			total == previous + scored or (total == 0 and scored == 0),
			string.format("score went from %d to %d with %d goals", previous, total, scored))
	end
	match.simScoreTotal = total
	stats.phases[rules.phase] = (stats.phases[rules.phase] or 0) + 1
	local frozen = rules.phase ~= "playing" and result.locked
	if frozen then
		self:check("rules: the ball is frozen during pauses", ball.vx == 0 and ball.vy == 0)
	end
	local historyKey = state.matchId .. ":" .. state.round .. ":" .. state.tick
	local entries = self.history[historyKey]
	if not entries then
		entries = {}
		self.history[historyKey] = entries
	end
	entries[#entries + 1] = { ball.x, ball.y, state.score.red, state.score.blue }
	if self.truth[historyKey] then
		-- A second match reached the same round:tick, so a client's forecast can no longer be matched to one run.
		self.truthCollisions += 1
	end
	local truth = { phase = rules.phase, score = state.score.red + state.score.blue }
	for index, p in ipairs(state.players) do
		truth[index] = { p.x, p.y }
	end
	self.truth[historyKey] = truth
	if self.onTick then
		self.onTick(match, result)
	end
end

-- What a client really draws, frame by frame. Only the live match once it has been playing for two
-- seconds in the same round: the buffer filling up after a kickoff is not stutter.
local SETTLE_FRAMES = 120
function Harness:observeDrawing(world, buffer, now, poses, status)
	if not world.joined or buffer.phase ~= "playing" or not buffer.coreMode then
		world.drawing = nil
		return
	end
	local key = buffer.matchId .. ":" .. buffer.round
	local drawing = world.drawing
	if not drawing or drawing.key ~= key or drawing.buffer ~= buffer or self.frame - drawing.frame > 1 then
		drawing = { key = key, buffer = buffer, age = 0 }
		world.drawing = drawing
	end
	drawing.frame = self.frame
	drawing.age = drawing.age + 1
	local cursor = status.tick
	if drawing.age > SETTLE_FRAMES and drawing.cursor then
		local smooth = world.smooth
		local advance = cursor - drawing.cursor
		smooth.frames = smooth.frames + 1
		if advance < 0.5 then
			smooth.frozen = smooth.frozen + 1
		elseif advance > 1.5 then
			smooth.jumps = smooth.jumps + 1
		end
		smooth.delay[#smooth.delay + 1] = (buffer:estimatedTick(now) - cursor) / 60 * 1000
		-- Distance between the drawn ball and the server's ball at that same instant.
		local low = math.floor(cursor)
		local before = self.history[buffer.matchId .. ":" .. buffer.round .. ":" .. low]
		local after = self.history[buffer.matchId .. ":" .. buffer.round .. ":" .. (low + 1)]
		if before and after then
			local alpha, best = cursor - low, math.huge
			for _, a in ipairs(before) do
				for _, b in ipairs(after) do
					local x, y = a[1] + (b[1] - a[1]) * alpha, a[2] + (b[2] - a[2]) * alpha
					local dx, dy = poses.ball.x - x, poses.ball.y - y
					best = math.min(best, math.sqrt(dx * dx + dy * dy))
				end
			end
			smooth.error[#smooth.error + 1] = best
		end
	end
	drawing.cursor = cursor
end

-- V2 deliberately encodes body coordinates as f32 while the server simulation remains f64.
-- Compare against the same tick/round with a tolerance below visible stadium precision.
local WIRE_POSITION_EPSILON = 1e-4
function Harness:compareState(world, state)
	-- Several sessions can reach the same round/tick: the decoded state must equal one of them.
	local entries = self.history[state.matchId .. ":" .. state.round .. ":" .. state.tick]
	if entries then
		world.compared = world.compared + 1
		local matched, detail = false, ""
		for _, truth in ipairs(entries) do
			local dx = math.abs(truth[1] - state.ball.x)
			local dy = math.abs(truth[2] - state.ball.y)
			local scoreMatches = truth[3] == state.score.red and truth[4] == state.score.blue
			local positionMatches = dx <= WIRE_POSITION_EPSILON and dy <= WIRE_POSITION_EPSILON
			if positionMatches and scoreMatches then
				matched = true
				break
			end
			detail = string.format(
				"%s tick %d position delta (%.8f, %.8f), score %d:%d vs %d:%d",
				world.name, state.tick, dx, dy, state.score.red, state.score.blue, truth[3], truth[4]
			)
		end
		self:check("network: decoded state matches the server within f32 wire precision", matched, detail)
	end
end

function Harness:start()
	local _, scripts = self.server.scripts()
	for _, inst in ipairs(scripts) do
		self.server.run(inst)
	end
	self:run(0.25)
end

-- Players -----------------------------------------------------------------------
function Harness:addPlayer(name, config)
	config = config or {}
	local system, record = self.system, self.system.record
	local server = self.server
	-- config.userId: the same person connecting again.
	local userId = config.userId or self.nextUserId
	if not config.userId then
		self.nextUserId = userId + 1
	end

	local viewport = config.viewport or { 1280, 720 }
	local client = World.new(self, "client", {
		name = name, viewport = Types.Vector2.new(viewport[1], viewport[2]), touch = config.touch,
		inset = config.inset,
	})
	client.userId = userId
	client.config = config
	client.phase = #self.clients % 3
	client.decodeFailures, client.corrections, client.ballCorrections = {}, {}, {}
	client.compared, client.renderWrites, client.renderFrames, client.maxRenderWrites = 0, 0, 0, 0
	client.held = { x = 0, y = 0, kick = false }
	client.smooth = { frames = 0, frozen = 0, jumps = 0, delay = {}, error = {} }

	local serverPlayer = system.create(server, "Player", name)
	system.setProperty(serverPlayer, "UserId", userId)
	system.setProperty(serverPlayer, "DisplayName", name)
	serverPlayer.Parent = server.service("Players")
	server.paths[system.fullName(serverPlayer)] = serverPlayer
	client.serverPlayer = serverPlayer
	self.clientOf[serverPlayer] = client
	self.playerList[#self.playerList + 1] = serverPlayer

	-- Replicated attributes as they are at the moment of joining.
	for path, inst in pairs(client.paths) do
		local source = server.paths[path]
		if source then
			for key, value in pairs(record(source).attributes) do
				record(inst).attributes[key] = value
			end
		end
	end

	local players = client.service("Players")
	local localPlayer = system.create(client, "Player", name)
	system.setProperty(localPlayer, "UserId", userId)
	system.setProperty(localPlayer, "DisplayName", name)
	localPlayer.Parent = players
	client.paths[system.fullName(localPlayer)] = localPlayer
	system.setProperty(players, "LocalPlayer", localPlayer)
	local playerGui = system.create(client, "PlayerGui", "PlayerGui")
	playerGui.Parent = localPlayer
	client.playerGui = playerGui
	local scripts = system.create(client, "PlayerScripts", "PlayerScripts")
	scripts.Parent = localPlayer
	local module = system.create(client, "ModuleScript", "PlayerModule")
	record(module).native = {
		GetControls = function()
			return { Disable = function() client.controlsDisabled = true end }
		end,
	}
	module.Parent = scripts
	local input = client.service("UserInputService")
	system.setProperty(input, "TouchEnabled", config.touch == true)
	system.setProperty(input, "KeyboardEnabled", config.touch ~= true)
	system.setProperty(input, "MouseEnabled", config.touch ~= true)

	self.network:link(client, config.network or self.options.network or { delay = 30, jitter = 5 })
	self.clients[#self.clients + 1] = client
	system.fire(server.service("Players"), "PlayerAdded", serverPlayer)
	self.scheduler:flush(server)

	local first, rest = client.scripts()
	for _, inst in ipairs(first) do
		client.run(inst)
	end
	self.scheduler:at(self.scheduler.now + 0.05, client, coroutine.create(function()
		for _, inst in ipairs(rest) do
			client.run(inst)
		end
	end), table.pack())
	return client
end

function Harness:removePlayer(client)
	local system = self.system
	for index, other in ipairs(self.clients) do
		if other == client then
			table.remove(self.clients, index)
			break
		end
	end
	for index, other in ipairs(self.playerList) do
		if other == client.serverPlayer then
			table.remove(self.playerList, index)
			break
		end
	end
	self.retired = self.retired or {}
	self.retired[#self.retired + 1] = client
	client.closed = true
	self.network:drop(client)
	self.clientOf[client.serverPlayer] = nil
	self.server.paths[system.fullName(client.serverPlayer)] = nil
	system.fire(self.server.service("Players"), "PlayerRemoving", client.serverPlayer)
	client.serverPlayer.Parent = nil
	self.scheduler:flush(self.server)
end

-- Input -------------------------------------------------------------------------
function Harness:fireOn(inst, event, ...)
	self.system.fire(inst, event, ...)
	self.scheduler:flush(self.system.record(inst).world)
end

function Harness:actions(client)
	if not client.inputActions then
		local folder = client.service("ReplicatedStorage"):FindFirstChild("Inputs")
		local context = folder and folder:FindFirstChild("SimpleSoccerControls")
		assert(context, "input context SimpleSoccerControls not found")
		client.inputActions = { move = context:FindFirstChild("Move"), kick = context:FindFirstChild("Kick") }
	end
	return client.inputActions
end

function Harness:keyboardDrive(client, x, y, kick)
	local actions = self:actions(client)
	local held = client.held
	if x ~= held.x or y ~= held.y then
		held.x, held.y = x, y
		local move = Types.Vector2.new(x, y)
		self.system.record(actions.move).state = move
		self:fireOn(actions.move, "StateChanged", move)
	end
	if kick ~= held.kick then
		held.kick = kick
		self.system.record(actions.kick).state = kick
		self:fireOn(actions.kick, kick and "Pressed" or "Released")
	end
end

local function touchObject(client, x, y)
	return { Position = { X = x, Y = y, Z = 0 }, UserInputType = nil, id = x .. ":" .. y }
end

function Harness:touchEvent(client, event, touch)
	self:fireOn(client.service("UserInputService"), event, touch, false)
end

-- Finger positions are reported below the top bar inset, like Roblox InputObjects.
function Harness:findGui(client, name)
	for _, inst in ipairs(client.playerGui:GetDescendants()) do
		if inst.Name == name then
			return inst
		end
	end
	return nil
end

-- True when nothing above the element hides it from the player (a disabled ScreenGui counts).
function Harness:isShown(inst)
	local node = inst
	while node ~= nil do
		if node:IsA("ScreenGui") and node.Enabled == false then
			return false
		end
		if node:IsA("GuiObject") and node.Visible == false then
			return false
		end
		node = node.Parent
	end
	return true
end

function Harness:touchDrive(client, x, y, kick)
	local held = client.held
	local inset = client.inset
	if x ~= held.x or y ~= held.y then
		if x == 0 and y == 0 then
			if client.stick then
				self:touchEvent(client, "TouchEnded", client.stick)
				client.stick = nil
			end
		else
			if not client.stick then
				client.stick = touchObject(client, client.viewport.X * 0.2, client.viewport.Y * 0.65 - inset)
				client.stickOrigin = { client.stick.Position.X, client.stick.Position.Y }
				self:touchEvent(client, "TouchStarted", client.stick)
			end
			local length = math.sqrt(x * x + y * y)
			client.stick.Position = { X = client.stickOrigin[1] + 90 * x / length,
				Y = client.stickOrigin[2] - 90 * y / length, Z = 0 }
			self:touchEvent(client, "TouchMoved", client.stick)
		end
		held.x, held.y = x, y
	end
	if kick ~= held.kick then
		held.kick = kick
		if kick then
			local button = self:findGui(client, "KickButton")
			if button then
				local position, size = button.AbsolutePosition, button.AbsoluteSize
				client.kickTouch = touchObject(client, position.X + size.X / 2, position.Y + size.Y / 2)
				self:touchEvent(client, "TouchStarted", client.kickTouch)
			end
		elseif client.kickTouch then
			self:touchEvent(client, "TouchEnded", client.kickTouch)
			client.kickTouch = nil
		end
	end
end

-- Whether a person could see and press this object: returns ok, reason, centre x, centre y.
function Harness:reachable(client, target)
	local record = self.system.record
	local node = target
	while node and node ~= client.playerGui do
		local rec = record(node)
		if rec.def.isa.GuiObject and not node.Visible then
			return false, rec.name .. " is hidden"
		end
		if rec.class == "ScreenGui" and not node.Enabled then
			return false, rec.name .. " is disabled"
		end
		node = rec.parent
	end
	if not node then
		return false, "not on screen"
	end
	local x, y, w, h = self.layout.rect(target)
	if w < 8 or h < 8 then
		return false, string.format("size is %.0fx%.0f", w, h)
	end
	local cx, cy = x + w / 2, y + h / 2
	if cx < 0 or cy < 0 or cx > client.viewport.X or cy > client.viewport.Y then
		return false, string.format("centre (%.0f, %.0f) is off screen", cx, cy)
	end
	local frame = Snapshot.capture(self, client)
	local top
	local function walk(item, clip)
		local r = item.r
		local inside = cx >= r[1] and cy >= r[2] and cx <= r[1] + r[3] and cy <= r[2] + r[4]
		if inside and clip and (item.c == "TextButton" or item.c == "TextBox") then
			top = item.n
		end
		for _, child in ipairs(item.children or {}) do
			walk(child, clip and (not item.clip or inside))
		end
	end
	for _, screen in ipairs(frame.screens) do
		for _, item in ipairs(screen.children) do
			walk(item, true)
		end
	end
	if top ~= target.Name then
		return false, "covered by " .. tostring(top)
	end
	return true, "", cx, cy
end

-- `name` is a GUI object's name, or the object itself when several share a name (one per list row).
function Harness:tap(client, name)
	local target
	if type(name) == "string" then
		target = self:findGui(client, name)
	else
		target = name
		name = target and target.Name or "?"
	end
	if not target then
		self:check("ui: buttons can be pressed", false, client.name .. ": " .. name .. " does not exist")
		return false
	end
	local ok, reason, x, y = self:reachable(client, target)
	self:check("ui: buttons can be pressed", ok, client.name .. ": " .. name .. " " .. reason)
	if not ok then
		return false
	end
	local inputType = client.touch and self.enum.UserInputType.Touch or self.enum.UserInputType.MouseButton1
	local object = { Position = { X = x, Y = y - client.inset, Z = 0 }, UserInputType = inputType }
	if client.touch then
		self:touchEvent(client, "TouchStarted", object)
	else
		self:fireOn(target, "MouseEnter", x, y)
	end
	self:fireOn(target, "InputBegan", object)
	self:fireOn(target, "MouseButton1Down", x, y)
	self:run(0.08)
	if self.system.record(target).destroyed then
		return true
	end
	self:fireOn(target, "MouseButton1Up", x, y)
	self:fireOn(target, "InputEnded", object)
	self:fireOn(client.service("UserInputService"), "InputEnded", object, false)
	if client.touch then
		self:touchEvent(client, "TouchEnded", object)
	end
	self:fireOn(target, "MouseButton1Click")
	self:fireOn(target, "Activated", object, 1)
	return true
end

-- Puts a client on the default match: wait for the menu, open its team page, pick a side.
-- `entry` is accepted for older scenarios; every entry uses the team cards.
function Harness:join(client, team, entry)
	local ready = self:waitUntil(15, function()
		return client.menu ~= nil and self:findGui(client, "SimpleSoccerBoot") == nil
	end)
	if not self:check("flow: the main menu appears", ready, client.name) then
		return false
	end
	self:run(0.3)
	-- JUGAR opens the room browser (see the room_browser scenario). The engine scenarios play the server's
	-- default match, which has no button any more, so its team page is opened directly.
	client.menu:showTeams()
	self:run(0.9)
	self:check("flow: the default match team page opens", client.menu.page == "teams", client.name)
	self:tap(client, team == "red" and "RedTeam" or "BlueTeam")
	local inside = self:waitUntil(8, function()
		return Bots.ownSlot(client) ~= nil and self:findGui(client, "SimpleSoccerMainMenu") == nil
	end)
	self:check("flow: choosing a team puts the player on the pitch", inside, client.name .. " " .. team)
	if inside then
		local slot = Bots.ownSlot(client)
		self:check("flow: the player lands in the chosen team", (slot <= 4) == (team == "red"),
			client.name .. " slot " .. slot)
		client.joined = true
	end
	return inside
end

-- Frame loop --------------------------------------------------------------------
function Harness:step()
	local scheduler, system = self.scheduler, self.system
	self.frame = self.frame + 1
	scheduler.now = self.frame * DT
	scheduler:runTimers()
	self.network:deliver()
	local worlds = { self.server }
	for _, client in ipairs(self.clients) do
		worlds[#worlds + 1] = client
	end
	for _, world in ipairs(worlds) do
		self.services.stepTweens(world, DT)
		self.services.stepSounds(world, DT)
		scheduler:flush(world)
	end
	local started = os.clock()
	local serverRun = self.server.service("RunService")
	-- A stalled server runs no frame; the next one receives the whole elapsed time, as Roblox does.
	self.owed = (self.owed or 0) + DT
	if (self.stallFrames or 0) > 0 then
		self.stallFrames = self.stallFrames - 1
	else
		system.fire(serverRun, "PreSimulation", self.owed)
		system.fire(serverRun, "Heartbeat", self.owed)
		self.owed = 0
	end
	scheduler:flush(self.server)
	self.stats.serverCpu = self.stats.serverCpu + (os.clock() - started)
	for _, client in ipairs({ table.unpack(self.clients) }) do
		if client.bot and client.joined then
			Bots.step(self, client)
		end
		if client.script then
			client.script(self, client)
		end
		local run = client.service("RunService")
		local writes = client.propertyWrites
		started = os.clock()
		system.fire(run, "PreRender", DT)
		system.fire(run, "RenderStepped", DT)
		scheduler:flush(client)
		system.fire(run, "Heartbeat", DT)
		scheduler:flush(client)
		self.services.stepGeometry(client)
		scheduler:flush(client)
		client.cpu = (client.cpu or 0) + (os.clock() - started)
		local made = client.propertyWrites - writes
		if client.joined then
			client.renderFrames = client.renderFrames + 1
			client.renderWrites = client.renderWrites + made
			client.maxRenderWrites = math.max(client.maxRenderWrites, made)
		end
	end
	if self.frame % 60 == 0 then
		self:audit()
	end
	if self.recording and self.frame >= self.recording.next then
		local rec = self.recording
		rec.next = rec.next + rec.every
		emit("FRAME", { kind = "video", video = rec.name, fps = rec.fps, client = rec.client.name,
			time = scheduler.now, frame = Snapshot.capture(self, rec.client) })
	end
end

function Harness:stallServer(seconds)
	self.stallFrames = math.floor(seconds / DT + 0.5)
end

-- Changes the connection of a client that is already playing (one-way milliseconds).
function Harness:setPing(client, delay)
	self.network.links[client].delay = delay / 1000
end

function Harness:run(seconds)
	local frames = math.floor(seconds / DT + 0.5)
	for _ = 1, frames do
		self:step()
	end
end

function Harness:waitUntil(timeout, condition)
	local deadline = self.frame + math.floor(timeout / DT)
	while self.frame < deadline do
		if condition() then
			return true
		end
		self:step()
	end
	return condition()
end

function Harness:record(name, client, seconds, fps)
	fps = fps or 20
	local every = math.max(1, math.floor(60 / fps + 0.5))
	self.recording = { name = name, client = client, fps = 60 / every, every = every, next = self.frame + 1 }
	self:run(seconds)
	self.recording = nil
end

function Harness:screenshot(client, label)
	emit("FRAME", { kind = "shot", name = (self.options.name or "run") .. "-" .. label, client = client.name,
		time = self.scheduler.now, frame = Snapshot.capture(self, client) })
end

-- Once a second: what the screen says must agree with the state, nothing visible may be empty.
function Harness:audit()
	for _, client in ipairs(self.clients) do
		local state = client.state
		local matchHud = self:findGui(client, "SimpleSoccerHUD")
		-- The match scoreboard is intentionally disabled while the shared intermission room is shown.
		-- Auditing its retained TextLabels there compares an invisible, frozen HUD with the next state.
		local hud = client.joined and matchHud and matchHud.Enabled == true and self:findGui(client, "RedScore")
		if state and hud and self:isShown(hud) and self:findGui(client, "SimpleSoccerMainMenu") == nil then
			local red = tonumber(string.match(hud.Text, "(%d+)%s*$"))
			local blue = tonumber(string.match(self:findGui(client, "BlueScore").Text, "^%s*(%d+)"))
			local ok = red == state.score.red and blue == state.score.blue
			-- A packet may have landed after the last rendered frame.
			client.hudMisses = ok and 0 or (client.hudMisses or 0) + 1
			self:check("visual: the scoreboard shows the match score", client.hudMisses < 2,
				string.format("%s shows %s-%s, state %d-%d", client.name, tostring(red), tostring(blue),
					state.score.red, state.score.blue))
		end
		self:inspect(client)
	end
	for _, world in ipairs({ self.server, table.unpack(self.clients) }) do
		for _, waiter in ipairs(world.waiting) do
			if not waiter.done and not waiter.timeout and not waiter.reported
				and self.scheduler.now - waiter.since > 8 then
				waiter.reported = true
				self:check("scripts: no WaitForChild stays waiting forever", false,
					world.name .. ": " .. self.system.fullName(waiter.parent) .. ":WaitForChild(\"" .. waiter.name .. "\")")
			end
		end
	end
end

-- Visible content that ends up with no size on screen is almost always a layout mistake.
function Harness:inspect(client)
	local record, layout = self.system.record, self.layout
	local cache = {}
	local function walk(inst, path)
		for _, child in ipairs(record(inst).children) do
			local rec = record(child)
			if rec.def.isa.GuiObject then
				if child.Visible then
					local _, _, w, h = layout.rect(child, cache)
					local shows = child.BackgroundTransparency < 1
						or rec.def.props.Text ~= nil and child.Text ~= "" and child.TextTransparency < 1
						or layout.child(child, "UIStroke") ~= nil
						or #rec.children > 0
					local declared = child.Size
					-- Only layout-driven sizes: a box sized purely in pixels got that size on purpose.
					local meant = (declared.X.Scale ~= 0 or declared.Y.Scale ~= 0)
						and (declared.X.Scale ~= 0 or declared.X.Offset ~= 0
							or layout.child(child, "UIAspectRatioConstraint") ~= nil)
						and (declared.Y.Scale ~= 0 or declared.Y.Offset ~= 0)
					local key = path .. "." .. rec.name
					if shows and meant and (w < 0.5 or h < 0.5) then
						self.invisible = self.invisible or {}
						if not self.invisible[key] then
							self.invisible[key] = true
							emit("NOTE", { kind = "zero-size", detail = string.format("%s: %s está visible pero mide %.0f×%.0f px",
								client.name, key, w, h) })
						end
					end
					-- Everything inside an empty box is empty too: report only the box.
					if not (shows and meant and (w < 0.5 or h < 0.5)) then
						walk(child, key)
					end
				end
			elseif rec.class == "ScreenGui" then
				if child.Enabled then
					walk(child, rec.name)
				end
			end
		end
	end
	walk(client.playerGui, "PlayerGui")
end

-- Summary -------------------------------------------------------------------------
local function percentile(list, p)
	if #list == 0 then
		return 0
	end
	local sorted = { table.unpack(list) }
	table.sort(sorted)
	return sorted[math.max(1, math.ceil(#sorted * p))]
end

-- Default limits are for a decent connection. A scenario with a worse one states its own in
-- options().smoothness; it never turns the checks off by accident.
local SMOOTH_LIMITS = { frozenPct = 0.5, jumpPct = 0.2, delayP95Ms = 70, ballErrorP95 = 0.5, packetBytes = 258 }
local MIN_JUDGED_FRAMES = 300

function Harness:judgeDrawing(client)
	local smooth = client.smooth
	if smooth.frames == 0 then
		return
	end
	local limits = self.options.smoothness or {}
	local function limit(key)
		return limits[key] or SMOOTH_LIMITS[key]
	end
	local name = client.name
	local values = {
		{ "frozenPct", smooth.frozen / smooth.frames * 100, "%", "frozen frames",
			"smoothness: frozen frames stay under the limit" },
		{ "jumpPct", smooth.jumps / smooth.frames * 100, "%", "jumping frames",
			"smoothness: the picture does not jump" },
		{ "delayP95Ms", percentile(smooth.delay, 0.95), "ms", "drawing delay p95",
			"smoothness: the drawing delay stays under the limit" },
		{ "ballErrorP95", percentile(smooth.error, 0.95), "units", "drawn ball error p95",
			"smoothness: the drawn ball follows the server ball" },
	}
	self:metric("smoothness", name .. " frames judged", smooth.frames)
	for _, item in ipairs(values) do
		local key, value, unit, label, check = table.unpack(item)
		self:metric("smoothness", name .. " " .. label, value, unit)
		if smooth.frames >= MIN_JUDGED_FRAMES then
			self:check(check, value <= limit(key), string.format("%s: %.2f %s (limit %.2f)", name, value, unit, limit(key)))
		end
	end
	self:metric("smoothness", name .. " drawn ball error max", percentile(smooth.error, 1), "units")
end

-- Prediction of the player's own disc: error against the authoritative run, what is drawn, and what it costs.
function Harness:reportPrediction(client, name)
	local pred = client.pred
	local truth = self.truth
	local function truthAt(matchId, round, tick, slot)
		local low = math.floor(tick)
		local a = truth[matchId .. ":" .. round .. ":" .. low]
		local b = truth[matchId .. ":" .. round .. ":" .. (low + 1)]
		local pa, pb = a and a[slot], b and b[slot]
		if not pa then
			return nil
		end
		if not pb then
			return pa[1], pa[2]
		end
		local t = tick - low
		return pa[1] + (pb[1] - pa[1]) * t, pa[2] + (pb[2] - pa[2]) * t
	end
	-- The forecast knows physics but not the rules: after a goal the server pauses and resets the pitch, which the
	-- forecast cannot foresee (and the drawn disc never follows: the phase change resets the gate). Frames whose
	-- target tick is within WINDOW ticks of a pause, a goal or a round change are not counted as forecast error.
	local WINDOW = 20
	local function quiet(matchId, round, tick)
		local last = math.floor(tick)
		local now = truth[matchId .. ":" .. round .. ":" .. last]
		if not now or now.phase ~= "playing" then
			return false
		end
		for k = last - WINDOW, last do
			local entry = truth[matchId .. ":" .. round .. ":" .. k]
			if entry and (entry.phase ~= "playing" or entry.score ~= now.score) then
				return false
			end
		end
		return truth[matchId .. ":" .. round .. ":" .. (last - WINDOW)] ~= nil
	end
	-- Match-aware history keeps concurrent sessions measurable even when their round/tick values coincide.
	local measurable = true
	local forecastError, drawnError, ahead, jumps = {}, {}, {}, {}
	local falseOverlaps, sharedOverlaps, trusted, ignored, pops = 0, 0, 0, 0, 0
	local previous
	for _, f in ipairs(pred.frames) do
		if f.falseOverlap then
			falseOverlaps += 1
		end
		if f.sharedOverlap then
			sharedOverlaps += 1
		end
		if f.weight >= 0.9 then
			trusted += 1
		elseif f.weight <= 0.1 then
			ignored += 1
		end
		if measurable and f.tick and f.slot and f.round and f.matchId then
			local tx, ty = truthAt(f.matchId, f.round, f.tick, f.slot)
			if tx and ty and quiet(f.matchId, f.round, f.tick) then
				forecastError[#forecastError + 1] = math.sqrt((f.forecastX - tx) ^ 2 + (f.forecastY - ty) ^ 2)
				drawnError[#drawnError + 1] = math.sqrt((f.x - tx) ^ 2 + (f.y - ty) ^ 2)
			end
		end
		if previous and previous.slot == f.slot and previous.round == f.round then
			local jump = math.sqrt(((f.x - f.sx) - (previous.x - previous.sx)) ^ 2
				+ ((f.y - f.sy) - (previous.y - previous.sy)) ^ 2)
			jumps[#jumps + 1] = jump
			if jump > 4 then
				pops += 1
				if pops <= 3 then
					local tag = name .. " pop" .. pops
					self:metric("prediction-debug", tag .. " jump", jump, "units")
					self:metric("prediction-debug", tag .. " error at restore", previous.errorUnits or -1, "units")
					self:metric("prediction-debug", tag .. " error now", f.errorUnits or -1, "units")
					self:metric("prediction-debug", tag .. " weight before", previous.weight, "")
					self:metric("prediction-debug", tag .. " weight after", f.weight, "")
					self:metric("prediction-debug", tag .. " forecast moved", math.sqrt((f.px - previous.px) ^ 2 + (f.py - previous.py) ^ 2), "units")
					self:metric("prediction-debug", tag .. " shared moved", math.sqrt((f.sx - previous.sx) ^ 2 + (f.sy - previous.sy) ^ 2), "units")
					self:metric("prediction-debug", tag .. " gap shared", f.sharedGap, "units")
				end
			end
			local vx, vy = (f.sx - previous.sx) / (f.dt * 60), (f.sy - previous.sy) / (f.dt * 60)
			local speed = math.sqrt(vx * vx + vy * vy)
			if speed > 1 and speed < 6 then
				ahead[#ahead + 1] = ((f.x - f.sx) * vx + (f.y - f.sy) * vy) / speed / speed * (1000 / 60)
			end
		end
		previous = f
	end
	local frames = #pred.frames
	local group = "prediction"
	self:metric(group, name .. " frames with a prediction", frames, "frames")
	self:metric(group, name .. " drawn: mostly predicted (weight >= 0.9)", 100 * trusted / frames, "%")
	self:metric(group, name .. " drawn: shared timeline only (weight <= 0.1)", 100 * ignored / frames, "%")
	self:metric(group, name .. " forecast vs server at the target tick p50", percentile(forecastError, 0.5), "units")
	self:metric(group, name .. " forecast vs server at the target tick p95", percentile(forecastError, 0.95), "units")
	self:metric(group, name .. " forecast vs server at the target tick max", percentile(forecastError, 1), "units")
	self:metric(group, name .. " drawn vs server at the target tick p95", percentile(drawnError, 0.95), "units")
	self:metric(group, name .. " drawn ahead of the shared timeline p50", percentile(ahead, 0.5), "ms")
	self:metric(group, name .. " drawn ahead of the shared timeline p95", percentile(ahead, 0.95), "ms")
	self:metric(group, name .. " frame-to-frame change of the offset p99", percentile(jumps, 0.99), "units")
	self:metric(group, name .. " frame-to-frame change of the offset max", percentile(jumps, 1), "units")
	self:metric(group, name .. " offset pops above 4 units", pops, "frames")
	self:metric(group, name .. " shared timeline already overlapping", sharedOverlaps, "frames")
	local total = 0
	for _, cost in ipairs(pred.costs) do
		total += cost
	end
	self:metric(group, name .. " advance cost p50", percentile(pred.costs, 0.5), "us")
	self:metric(group, name .. " advance cost p95", percentile(pred.costs, 0.95), "us")
	self:metric(group, name .. " advance cost max", percentile(pred.costs, 1), "us")
	self:metric(group, name .. " ticks re-simulated per call p95", percentile(pred.ticks, 0.95), "ticks")
	self:metric(group, name .. " ticks re-simulated per call max", percentile(pred.ticks, 1), "ticks")
	self:metric(group, name .. " prediction CPU per second of play", total / 1000 / math.max(1, self.scheduler.now), "ms/s")
	self:check("prediction: the drawn own disc never overlaps something the shared timeline does not",
		falseOverlaps == 0, name .. ": " .. falseOverlaps .. " frames")
	-- Regression limits with a wide margin over what the game measures today (p95 about 1 unit, pops under 1%).
	-- Pops are the offset coming back to the shared timeline as the disc closes on the ball: they cannot be zero.
	if frames >= 600 then
		if measurable then
			self:check("prediction: the forecast stays within 4 units of the server (p95)",
				percentile(forecastError, 0.95) <= 4, string.format("%s p95 %.2f", name, percentile(forecastError, 0.95)))
		end
		-- The game's own measure against the states it receives (it needs no truth table): p95 under 4 units.
		if #client.corrections >= 100 then
			self:check("prediction: the correction against received states stays small (p95 under 4 units)",
				percentile(client.corrections, 0.95) <= 4,
				string.format("%s p95 %.2f", name, percentile(client.corrections, 0.95)))
		end
		self:check("prediction: the drawn offset rarely jumps (pops above 4 units under 2% of frames)",
			pops <= frames * 0.02, string.format("%s %d of %d frames", name, pops, frames))
	end
end

function Harness:finish()
	local elapsed = self.scheduler.now
	local all = { self.server }
	for _, client in ipairs(self.clients) do
		all[#all + 1] = client
	end
	for _, client in ipairs(self.retired or {}) do
		all[#all + 1] = client
	end
	local errors = 0
	for _, world in ipairs(all) do
		errors = errors + #world.errors
		self:check("scripts: no script errors", #world.errors == 0,
			world.name .. (world.errors[1] and (": " .. world.errors[1].message) or ""))
		local seen = {}
		for _, warning in ipairs(world.warnings) do
			if not seen[warning.message] then
				seen[warning.message] = true
				emit("WARN", { world = world.name, time = warning.time, message = warning.message })
			end
		end
		self:check("scripts: no warnings from the game", #world.warnings == 0,
			world.name .. (world.warnings[1] and (": " .. world.warnings[1].message) or ""))
		for id in pairs(world.unknownAssets) do
			emit("NOTE", { kind = "sound", detail = world.name .. " played " .. id .. " which the audio catalog does not list" })
		end
	end
	self:check("network: nothing Roblox would drop or corrupt was sent", #self.network.problems == 0,
		self.network.problems[1] or "")
	for _, problem in ipairs(self.network.problems) do
		emit("NOTE", { kind = "network", detail = problem .. " (x" .. self.network.problemCount[problem] .. ")" })
	end

	local stats = self.stats
	self:metric("match", "simulated time", elapsed, "s")
	if stats.serverSteps > 0 then
		self:metric("match", "physics ticks", stats.serverSteps)
		self:metric("match", "goals", stats.goals)
		self:metric("match", "own goals", stats.ownGoals)
		self:metric("match", "kicks", stats.kicks)
		self:metric("match", "matches finished", stats.finished)
		self:metric("match", "overtimes", stats.overtimes)
		self:metric("physics", "ball top speed", stats.ballMaxSpeed, "units/tick")
		self:metric("physics", "player top speed", stats.playerMaxSpeed, "units/tick")
	end
	if self.frame > 0 then
		self:metric("cost (standalone Luau, not Roblox)", "server script time per frame",
			stats.serverCpu / self.frame * 1000, "ms")
	end
	for _, client in ipairs(self.clients) do
		local name = client.name
		local link = self.network.links[client]
		local alive = math.max(1e-6, elapsed - client.started)
		for _, direction in ipairs({ "down", "up" }) do
			for remote, meter in pairs(link.meter[direction]) do
				emit("TRAFFIC", { client = name, direction = direction, remote = remote, messages = meter.messages,
					bytes = meter.bytes, largest = meter.largest, dropped = meter.dropped, reliable = meter.reliable,
					seconds = alive })
			end
		end
		self:metric("cost (standalone Luau, not Roblox)", name .. " script time per frame",
			(client.cpu or 0) / math.max(1, alive / DT) * 1000, "ms")
		if client.renderFrames > 0 then
			self:metric("visual", name .. " GUI property writes per frame (mean)",
				client.renderWrites / client.renderFrames)
			self:metric("visual", name .. " GUI property writes per frame (max)", client.maxRenderWrites)
		end
		self:metric("visual", name .. " GUI instances", #client.playerGui:GetDescendants())
		-- Break the allocation total down by ScreenGui so optimization targets the largest
		-- retained interface trees instead of changing render or physics code speculatively.
		for _, screenGui in ipairs(client.playerGui:GetChildren()) do
			if screenGui:IsA("ScreenGui") then
				self:metric("visual", name .. " " .. screenGui.Name .. " GUI instances",
					#screenGui:GetDescendants() + 1, "instances")
			end
		end
		if client.decoded then
			self:metric("network", name .. " state packets decoded", client.decoded)
			self:metric("network", name .. " ticks compared with the server", client.compared)
		end
		for reason, count in pairs(client.decodeFailures) do
			self:metric("network", name .. " packets rejected (" .. reason .. ")", count)
		end
		self:judgeDrawing(client)
		if #client.corrections > 0 then
			self:metric("prediction", name .. " player correction p50", percentile(client.corrections, 0.5), "units")
			self:metric("prediction", name .. " player correction p95", percentile(client.corrections, 0.95), "units")
			self:metric("prediction", name .. " player correction max", percentile(client.corrections, 1), "units")
			self:metric("prediction", name .. " ball correction p95", percentile(client.ballCorrections, 0.95), "units")
		end
		if client.pred and #client.pred.frames > 0 then
			self:reportPrediction(client, name)
		end
		local plays = {}
		for _, sound in ipairs(client.audio) do
			plays[sound.name] = (plays[sound.name] or 0) + 1
			self:check("audio: sounds play attached to the game", sound.attached, name .. ": " .. sound.name)
		end
		for sound, count in pairs(plays) do
			emit("SOUND", { client = name, sound = sound, plays = count })
		end
	end
	local biggest = 0
	for _, link in pairs(self.network.links) do
		local meter = link.meter.down.StateStream
		if meter then
			biggest = math.max(biggest, meter.largest)
		end
	end
	if biggest > 0 then
		-- 56 B header plus 25 B for each of 8 slots (docs/NETWORK_V2.md), plus 2 B the meter adds per buffer.
		local cap = (self.options.smoothness or {}).packetBytes or SMOOTH_LIMITS.packetBytes
		self:check("network: a state packet stays within its size budget", biggest <= cap, biggest .. " bytes")
	end
	local writes, enums = {}, {}
	for key in pairs(self.system.writes) do
		writes[#writes + 1] = key
	end
	for key in pairs(self.enumsUsed) do
		enums[#enums + 1] = key
	end
	table.sort(writes)
	table.sort(enums)
	local model = {}
	for className, class in pairs(self.system.classes) do
		for property in pairs(class.props) do
			model[#model + 1] = className .. "." .. property
		end
		for event in pairs(class.events) do
			model[#model + 1] = className .. "." .. event
		end
	end
	table.sort(model)
	emit("API", { properties = writes, enums = enums, model = model })
	for _, entry in ipairs(self.checkOrder) do
		emit("CHECK", entry)
	end
	emit("DONE", { errors = errors, time = elapsed })
end

function Harness.main(bundle, scenario, name)
	local options = scenario.options and scenario.options(bundle) or {}
	options.name = name
	local sim = Harness.new(bundle, options)
	local ok, failure = pcall(function()
		sim:start()
		scenario.run(sim)
	end)
	if not ok then
		sim:check("simulator: the scenario ran to the end", false, tostring(failure))
	else
		sim:check("simulator: the scenario ran to the end", true)
	end
	sim:finish()
end

return Harness
