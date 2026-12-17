-- Goal celebrations. Presentation only: the server decides the goal, keeps the players moving during the pause
-- and resets the kickoff; an effect only draws on top and may fade the ball out.
--
-- To add an effect, call GoalEffects.register("id", definition) below:
--   duration : seconds the effect draws (the goal pause lasts 1.5 s).
--   ballFade : { delay, seconds } to fade the ball out after it goes in, or nil to keep it visible.
--   build(kit, context)     : creates the visuals once, when the effect starts, and returns them.
--   draw(parts, t, kit, at) : places them; t is seconds since the effect started (delay already applied).
--   delay    : seconds after the goal before build/draw start (0 by default).
-- context = { team = "red"|"blue", color = <team colour>, ball = <ball colour> }
-- at      = { x, y = goal effect origin on screen, scale = pixels per world unit, dirX = 1 right goal / -1 left }
-- kit     = { dot(name, color), ring(name, color, thickness), square(name, color), bar(name, color),
--             place(part, x, y, size, transparency, rotation), line(part, x1, y1, x2, y2, thickness, transparency) }
-- Everything a kit creates is destroyed by the player when the effect ends.
local GoalEffects = {}

GoalEffects.DEFAULT = "classic"

local registry = {}

function GoalEffects.register(id, definition)
	assert(type(id) == "string" and id ~= "", "goal effect id is required")
	assert(registry[id] == nil, "goal effect already registered: " .. tostring(id))
	assert(type(definition.duration) == "number" and definition.duration > 0, "goal effect needs a duration")
	assert(type(definition.build) == "function" and type(definition.draw) == "function", "goal effect needs build and draw")
	registry[id] = definition
end

-- Unknown ids (an older client, a removed effect) fall back to the default.
function GoalEffects.get(id)
	return registry[id] or registry[GoalEffects.DEFAULT]
end

-- 1 = fully visible ball, 0 = gone.
function GoalEffects.ids()
	local ids = {}
	for id in pairs(registry) do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

function GoalEffects.ballAlpha(definition, elapsed)
	local fade = definition.ballFade
	if not fade then
		return 1
	end
	return 1 - math.clamp((elapsed - fade.delay) / fade.seconds, 0, 1)
end

-- Draws one effect at a time inside `parent`. The renderer owns one of these.
local Player = {}
Player.__index = Player

function GoalEffects.newPlayer(ui, parent)
	return setmetatable({ ui = ui, parent = parent }, Player)
end

local function makeKit(player, made)
	local ui = player.ui
	local function shape(name, round)
		local frame = ui.new("Frame")
		frame.Name = name
		frame.AnchorPoint = ui.vector(0.5, 0.5)
		frame.BorderSizePixel = 0
		frame.ZIndex = 23
		frame.Visible = false
		if round then
			local corner = ui.new("UICorner")
			corner.CornerRadius = ui.udim(1, 0)
			corner.Parent = frame
		end
		frame.Parent = player.parent
		table.insert(made, frame)
		return frame
	end
	return {
		dot = function(name, color)
			local frame = shape(name, true)
			frame.BackgroundColor3 = color
			return { frame = frame }
		end,
		square = function(name, color)
			local frame = shape(name, false)
			frame.BackgroundColor3 = color
			return { frame = frame }
		end,
		bar = function(name, color)
			local frame = shape(name, false)
			frame.BackgroundColor3 = color
			return { frame = frame }
		end,
		-- A straight stroke between two screen points (a `bar` part).
		line = function(part, x1, y1, x2, y2, thickness, transparency)
			local frame = part.frame
			local dx, dy = x2 - x1, y2 - y1
			frame.Position = ui.offset((x1 + x2) / 2, (y1 + y2) / 2)
			frame.Size = ui.offset(math.sqrt(dx * dx + dy * dy), thickness)
			frame.Rotation = math.deg(math.atan2(dy, dx))
			frame.BackgroundTransparency = transparency
			frame.Visible = transparency < 1
		end,
		ring = function(name, color, thickness)
			local frame = shape(name, true)
			frame.BackgroundTransparency = 1
			local stroke = ui.new("UIStroke")
			stroke.Color = color
			stroke.Thickness = thickness
			stroke.Parent = frame
			return { frame = frame, stroke = stroke }
		end,
		place = function(part, x, y, diameter, transparency, rotation)
			local frame = part.frame
			frame.Rotation = rotation or 0
			frame.Position = ui.offset(x, y)
			frame.Size = ui.offset(diameter, diameter)
			if part.stroke then
				part.stroke.Transparency = transparency
			else
				frame.BackgroundTransparency = transparency
			end
			frame.Visible = transparency < 1
		end,
	}
end

function Player:stop()
	for _, frame in ipairs(self.made or {}) do
		frame:Destroy()
	end
	self.made, self.parts, self.kit, self.key, self.origin = nil, nil, nil, nil, nil
end

-- request = { key, id, elapsed, team, dirX } or nil. `ball` is the ball in world units; `toScreen(x, y)` maps
-- world to screen. The effect stays where the ball was when it started, even if the camera moves.
-- Returns the ball alpha.
function Player:update(request, ball, toScreen, scale, colors)
	if not request then
		if self.key then
			self:stop()
		end
		return 1
	end
	local definition = GoalEffects.get(request.id)
	if self.key ~= request.key then
		self:stop()
		self.key = request.key
	end
	local t = request.elapsed - (definition.delay or 0)
	if t >= 0 and t < definition.duration then
		if not self.parts then
			self.made = {}
			self.kit = makeKit(self, self.made)
			self.origin = { x = ball.x, y = ball.y }
			self.parts = definition.build(self.kit,
				{ team = request.team, color = colors.team, ball = colors.ball })
		end
		local x, y = toScreen(self.origin.x, self.origin.y)
		definition.draw(self.parts, t, self.kit, { x = x, y = y, scale = scale, dirX = request.dirX or 1 })
	elseif t >= definition.duration and self.parts then
		for _, frame in ipairs(self.made) do
			frame:Destroy()
		end
		self.made, self.parts = nil, nil
	end
	return GoalEffects.ballAlpha(definition, request.elapsed)
end

-- Turns the replicated match state into the render request. The clock starts the first time a goal pause is
-- seen, so after a replay film the effect is already over and the faded ball stays hidden until the kickoff.
local Tracker = {}
Tracker.__index = Tracker

function GoalEffects.newTracker()
	return setmetatable({ request = {} }, Tracker)
end

-- `hidden` is true while the replay film is on screen. `id` picks the effect (nil = default).
function Tracker:frame(state, now, hidden, id)
	local goal = state and state.lastGoal
	if not state or state.matchPhase ~= "goalPause" or not goal then
		self.key = nil
		return nil
	end
	local key = string.format("%s:%s:%s", tostring(state.matchId), tostring(state.round), tostring(goal.tick))
	if self.key ~= key then
		self.key, self.startedAt = key, now
	end
	if hidden then
		return nil
	end
	local request = self.request
	request.key, request.id, request.team = key, id, goal.team
	request.elapsed = now - self.startedAt
	request.dirX = goal.side == "left" and -1 or 1
	return request
end

-- Default: the ball carries on into the net, fades, and bursts into a flash, two rings and sparks of the
-- scoring team's colour.
local SPARKS = 12

GoalEffects.register("classic", {
	duration = 0.9,
	delay = 0.22,
	ballFade = { delay = 0.18, seconds = 0.22 },
	build = function(kit, context)
		local parts = { flash = kit.dot("GoalFlash", context.ball), sparks = {} }
		parts.ring = kit.ring("GoalRing", context.color, 4)
		parts.echo = kit.ring("GoalEcho", context.ball, 2)
		for index = 1, SPARKS do
			parts.sparks[index] = kit.dot("GoalSpark", index % 3 == 0 and context.ball or context.color)
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local progress = math.clamp(t / 0.9, 0, 1)
		local out = 1 - (1 - progress) ^ 3
		local flash = math.clamp(t / 0.25, 0, 1)
		kit.place(parts.flash, at.x, at.y, (20 + 50 * flash) * at.scale, 0.2 + 0.8 * flash)
		kit.place(parts.ring, at.x, at.y, (20 + 130 * out) * at.scale, progress)
		local late = math.clamp((t - 0.15) / 0.6, 0, 1)
		kit.place(parts.echo, at.x, at.y, (10 + 90 * late) * at.scale, t < 0.15 and 1 or late)
		for index, spark in ipairs(parts.sparks) do
			local angle = (index - 1) / SPARKS * math.pi * 2
			local distance = (index % 2 == 0 and 78 or 52) * out * at.scale
			kit.place(spark, at.x + math.cos(angle) * distance, at.y + math.sin(angle) * distance,
				(index % 2 == 0 and 7 or 10) * (1 - progress * 0.7) * at.scale, progress ^ 2)
		end
	end,
})

-- The effects below are not obtainable in game yet: they are only reachable through `request.id`.
local TAU = math.pi * 2

local function clamp01(value)
	return math.clamp(value, 0, 1)
end

local function easeOut(value)
	return 1 - (1 - value) ^ 3
end

-- Black hole: spiral arms are swallowed by a growing core, which then snaps shut with a shockwave.
local ARMS, PER_ARM = 3, 9

GoalEffects.register("vortex", {
	duration = 0.95,
	delay = 0.15,
	ballFade = { delay = 0.25, seconds = 0.3 },
	build = function(kit, context)
		local parts = { arms = {} }
		parts.halo = kit.ring("GoalHalo", context.color, 5)
		for index = 1, ARMS * PER_ARM do
			parts.arms[index] = kit.dot("GoalSwirl", index % 2 == 0 and context.ball or context.color)
		end
		parts.core = kit.dot("GoalCore", context.color)
		parts.wave = kit.ring("GoalWave", context.ball, 3)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local pull = clamp01(t / 0.65)
		local core = t < 0.65 and 46 * easeOut(clamp01(t / 0.4)) or 46 * (1 - clamp01((t - 0.65) / 0.12))
		kit.place(parts.core, at.x, at.y, core * at.scale, core > 0 and 0.05 or 1)
		kit.place(parts.halo, at.x, at.y, (core + 14) * at.scale, core > 0 and 0.35 or 1)
		for index, dot in ipairs(parts.arms) do
			local arm, step = (index - 1) % ARMS, math.floor((index - 1) / ARMS)
			local reach = (18 + step * 9) * (1 - pull ^ 2)
			local angle = arm / ARMS * TAU + step * 0.42 + t * 9 * at.dirX
			kit.place(dot, at.x + math.cos(angle) * reach * at.scale, at.y + math.sin(angle) * reach * at.scale,
				(9 - step * 0.6) * at.scale, pull >= 1 and 1 or step / (PER_ARM * 1.4))
		end
		local wave = clamp01((t - 0.72) / 0.23)
		kit.place(parts.wave, at.x, at.y, (10 + 140 * easeOut(wave)) * at.scale, t < 0.72 and 1 or wave)
	end,
})

-- Fireworks: three rockets burst one after another and their sparks fall.
local BURSTS = {
	{ x = 0, y = 0, at = 0 },
	{ x = -48, y = -42, at = 0.2 },
	{ x = -30, y = 46, at = 0.4 },
}
local RAYS = 14

GoalEffects.register("fireworks", {
	duration = 0.95,
	delay = 0.18,
	ballFade = { delay = 0.15, seconds = 0.1 },
	build = function(kit, context)
		local parts = {}
		for number = 1, #BURSTS do
			local burst = { flash = kit.dot("GoalPop", context.ball), trails = {}, heads = {} }
			local main = number == 2 and context.ball or context.color
			for ray = 1, RAYS do
				burst.trails[ray] = kit.bar("GoalTrail", main)
				burst.heads[ray] = kit.dot("GoalEmber", ray % 2 == 0 and context.ball or main)
			end
			parts[number] = burst
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		for number, burst in ipairs(parts) do
			local spec = BURSTS[number]
			local age = t - spec.at
			local life = clamp01(age / 0.52)
			local alive = age >= 0 and life < 1
			local cx, cy = at.x + spec.x * at.scale * at.dirX, at.y + spec.y * at.scale
			kit.place(burst.flash, cx, cy, (8 + 30 * clamp01(age / 0.12)) * at.scale,
				(alive and age < 0.14) and clamp01(age / 0.14) or 1)
			local function point(ray, progress)
				local angle = (ray - 1) / RAYS * TAU + number * 0.3
				local reach = (ray % 2 == 0 and 52 or 38) * easeOut(progress)
				return cx + math.cos(angle) * reach * at.scale,
					cy + (math.sin(angle) * reach + 30 * progress ^ 2) * at.scale
			end
			for ray = 1, RAYS do
				local hx, hy = point(ray, life)
				local tx, ty = point(ray, math.max(0, life - 0.16))
				local fade = alive and life ^ 2 or 1
				kit.line(burst.trails[ray], tx, ty, hx, hy, 2.5 * at.scale, fade)
				kit.place(burst.heads[ray], hx, hy, 5 * at.scale, fade)
			end
		end
	end,
})

-- Shatter: the ball breaks into spinning shards that fly back onto the pitch and fall.
local SHARDS = 22

GoalEffects.register("shatter", {
	duration = 0.9,
	delay = 0.22,
	ballFade = { delay = 0.2, seconds = 0.03 },
	build = function(kit, context)
		local parts = { shards = {} }
		parts.frame = kit.square("GoalCrack", context.ball)
		for index = 1, SHARDS do
			parts.shards[index] = kit.square("GoalShard", index % 3 == 0 and context.color or context.ball)
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		kit.place(parts.frame, at.x, at.y, (24 + 70 * clamp01(t / 0.15)) * at.scale,
			0.25 + 0.75 * clamp01(t / 0.15), 45)
		local life = clamp01(t / 0.9)
		for index, shard in ipairs(parts.shards) do
			-- A fan opening away from the net, with a fixed spread of speeds.
			local angle = math.pi + (((index * 7) % SHARDS) / (SHARDS - 1) - 0.5) * 3.6
			local speed = 40 + (index * 37) % 75
			local x = math.cos(angle) * speed * easeOut(life) * at.dirX
			local y = math.sin(angle) * speed * easeOut(life) + 55 * life ^ 2
			kit.place(shard, at.x + x * at.scale, at.y + y * at.scale, (6 + index % 4 * 3) * (1 - life * 0.5) * at.scale,
				life ^ 3, index * 41 + t * (index % 2 == 0 and 520 or -420))
		end
	end,
})

-- Lightning: a bolt strikes the ball, forks crackle around it and a diamond shockwave opens.
local SEGMENTS, FORKS = 7, 6

GoalEffects.register("lightning", {
	duration = 0.85,
	delay = 0.2,
	ballFade = { delay = 0.24, seconds = 0.06 },
	build = function(kit, context)
		local parts = { glow = {}, bolt = {}, forks = {}, waves = {} }
		for index = 1, SEGMENTS do
			parts.glow[index] = kit.bar("GoalBoltGlow", context.color)
		end
		for index = 1, SEGMENTS do
			parts.bolt[index] = kit.bar("GoalBolt", context.ball)
		end
		for index = 1, FORKS * 2 do
			parts.forks[index] = kit.bar("GoalFork", index % 2 == 0 and context.color or context.ball)
		end
		for wave = 1, 2 do
			local edges = {}
			for side = 1, 4 do
				edges[side] = kit.bar("GoalDiamond", wave == 1 and context.color or context.ball)
			end
			parts.waves[wave] = edges
		end
		parts.core = kit.square("GoalImpact", context.ball)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local reveal = clamp01(t / 0.08) * SEGMENTS
		local flicker = math.floor(t * 24) % 2
		local fade = t < 0.4 and flicker * 0.3 or clamp01((t - 0.4) / 0.15)
		local function joint(index)
			local side = index == SEGMENTS and 0 or (index % 2 == 0 and 1 or -1) * (14 + flicker * 6)
			return at.x + side * s, at.y - (SEGMENTS - index) * 27 * s
		end
		for index = 1, SEGMENTS do
			local x1, y1 = joint(index - 1)
			local x2, y2 = joint(index)
			local hidden = index > reveal and 1 or fade
			kit.line(parts.glow[index], x1, y1, x2, y2, 11 * s, math.min(1, hidden + 0.3))
			kit.line(parts.bolt[index], x1, y1, x2, y2, 4 * s, hidden)
		end
		local spread = easeOut(clamp01((t - 0.08) / 0.35))
		local gone = t < 0.08 and 1 or clamp01((t - 0.3) / 0.3)
		for fork = 1, FORKS do
			local angle = fork / FORKS * TAU + flicker * 0.25
			local mx = at.x + math.cos(angle + 0.45) * 34 * spread * s
			local my = at.y + math.sin(angle + 0.45) * 34 * spread * s
			local ex, ey = at.x + math.cos(angle) * 72 * spread * s, at.y + math.sin(angle) * 72 * spread * s
			kit.line(parts.forks[fork * 2 - 1], at.x, at.y, mx, my, 3.5 * s, gone)
			kit.line(parts.forks[fork * 2], mx, my, ex, ey, 2.5 * s, gone)
		end
		for wave, edges in ipairs(parts.waves) do
			local life = clamp01((t - 0.08 - wave * 0.14) / 0.45)
			local radius = (12 + 85 * easeOut(life)) * s
			local corners = { { radius, 0 }, { 0, radius }, { -radius, 0 }, { 0, -radius } }
			for side = 1, 4 do
				local a, b = corners[side], corners[side % 4 + 1]
				kit.line(edges[side], at.x + a[1], at.y + a[2], at.x + b[1], at.y + b[2], 4 * s,
					life <= 0 and 1 or life)
			end
		end
		local hit = clamp01((t - 0.08) / 0.2)
		kit.place(parts.core, at.x, at.y, (16 + 34 * hit) * s, t < 0.08 and 1 or hit, 45 + hit * 90)
	end,
})

return GoalEffects
