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
--             place(part, x, y, size, transparency, rotation), line(part, x1, y1, x2, y2, thickness, transparency),
--             pill(name, color), box(part, x, y, width, height, transparency, rotation),
--             text(name, string, color, outline), write(part, x, y, height, transparency, rotation), color(r, g, b) }
-- Parts are layered in the order build creates them.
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

-- Every property write on a GUI object dirties the UI layout, and effects redraw dozens of parts per frame with
-- values that often do not change (a faded part, a fixed size). Writes go through `put`/`move`/`size`, which keep
-- the last value per object and skip the unchanged ones. Cache is dropped with the part (weak keys).
local function makeKit(player, made)
	local ui = player.ui
	local last = setmetatable({}, { __mode = "k" })
	local function memo(frame)
		local entry = last[frame]
		if not entry then
			entry = {}
			last[frame] = entry
		end
		return entry
	end
	local function put(frame, key, value)
		local entry = memo(frame)
		if entry[key] ~= value then
			entry[key] = value
			frame[key] = value
		end
	end
	local function move(frame, x, y)
		local entry = memo(frame)
		if entry.px ~= x or entry.py ~= y then
			entry.px, entry.py = x, y
			frame.Position = ui.offset(x, y)
		end
	end
	local function resize(frame, width, height)
		local entry = memo(frame)
		if entry.sw ~= width or entry.sh ~= height then
			entry.sw, entry.sh = width, height
			frame.Size = ui.offset(width, height)
		end
	end
	local function shape(name, round, class)
		local frame = ui.new(class or "Frame")
		frame.Name = name
		frame.AnchorPoint = ui.vector(0.5, 0.5)
		frame.BorderSizePixel = 0
		frame.ZIndex = 23 + #made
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
		color = function(r, g, b)
			return ui.color(r, g, b)
		end,
		pill = function(name, color)
			local frame = shape(name, true)
			frame.BackgroundColor3 = color
			return { frame = frame }
		end,
		box = function(part, x, y, width, height, transparency, rotation)
			local frame = part.frame
			move(frame, x, y)
			resize(frame, width, height)
			put(frame, "Rotation", rotation or 0)
			put(frame, "BackgroundTransparency", transparency)
			put(frame, "Visible", transparency < 1)
		end,
		text = function(name, text, color, outline)
			local label = shape(name, false, "TextLabel")
			label.BackgroundTransparency = 1
			label.Font = ui.boldFont
			label.Text = text
			label.TextColor3 = color
			label.TextStrokeColor3 = outline
			return { frame = label }
		end,
		write = function(part, x, y, height, transparency, rotation)
			local label = part.frame
			move(label, x, y)
			resize(label, height * 6, height)
			put(label, "TextSize", math.max(1, math.floor(height)))
			put(label, "Rotation", rotation or 0)
			put(label, "TextTransparency", transparency)
			put(label, "TextStrokeTransparency", transparency)
			put(label, "Visible", transparency < 1)
		end,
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
			move(frame, (x1 + x2) / 2, (y1 + y2) / 2)
			resize(frame, math.sqrt(dx * dx + dy * dy), thickness)
			put(frame, "Rotation", math.deg(math.atan2(dy, dx)))
			put(frame, "BackgroundTransparency", transparency)
			put(frame, "Visible", transparency < 1)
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
			put(frame, "Rotation", rotation or 0)
			move(frame, x, y)
			resize(frame, diameter, diameter)
			if part.stroke then
				put(part.stroke, "Transparency", transparency)
			else
				put(frame, "BackgroundTransparency", transparency)
			end
			put(frame, "Visible", transparency < 1)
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
	-- El efecto del goleador puede llegar un instante después: se reconstruye si cambia.
	local key = request.key .. ":" .. tostring(request.id)
	if self.key ~= key then
		self:stop()
		self.key = key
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

-- The story effects below swap the real ball for a stand-in (`standIn`) so they can move and squash it.
local function standIn(kit, context)
	return kit.pill("GoalStandIn", context.ball)
end

local function swapBall(delay)
	return { delay = delay, seconds = 0.01 }
end

-- Black hole: space darkens, a tilted accretion disc spins up, the ball spirals in stretching like spaghetti,
-- and the hole snaps shut with a flash.
local DISC = 30

GoalEffects.register("blackhole", {
	duration = 1,
	delay = 0.12,
	ballFade = swapBall(0.12),
	build = function(kit, context)
		local parts = { back = {}, front = {} }
		parts.shade = kit.dot("GoalShade", kit.color(20, 8, 40))
		for index = 1, DISC do
			parts.back[index] = kit.pill("GoalAccretion", kit.color(255, 120 + index % 3 * 55, 40))
		end
		parts.lens = kit.ring("GoalLens", kit.color(255, 214, 140), 3)
		parts.hole = kit.dot("GoalHole", kit.color(0, 0, 0))
		for index = 1, DISC do
			parts.front[index] = kit.pill("GoalAccretion", kit.color(255, 150 + index % 3 * 45, 60))
		end
		parts.ball = standIn(kit, context)
		parts.flash = kit.dot("GoalSnap", kit.color(255, 255, 255))
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local size = easeOut(clamp01(t / 0.3)) * (1 - clamp01((t - 0.8) / 0.08))
		kit.place(parts.shade, at.x, at.y, 170 * size * s, size > 0 and 0.55 or 1)
		kit.place(parts.hole, at.x, at.y, 44 * size * s, size > 0 and 0 or 1)
		kit.place(parts.lens, at.x, at.y, 52 * size * s, size > 0 and 0.1 or 1)
		for index = 1, DISC do
			local angle = index / DISC * TAU + t * 7
			local reach = (48 + index % 4 * 7) * size
			local x = at.x + math.cos(angle) * reach * s
			local y = at.y + math.sin(angle) * reach * 0.32 * s
			local heading = math.deg(math.atan2(math.cos(angle) * 0.32, -math.sin(angle)))
			local near = math.sin(angle) > 0
			kit.box(parts.front[index], x, y, 15 * size * s, 5 * size * s, (near and size > 0) and 0.05 or 1, heading)
			kit.box(parts.back[index], x, y, 13 * size * s, 4 * size * s, (not near and size > 0) and 0.3 or 1, heading)
		end
		local pull = clamp01(t / 0.7)
		local angle = math.pi + pull ^ 2 * 9
		local reach = 66 * (1 - pull ^ 2)
		local x = at.x + math.cos(angle) * reach * s
		local y = at.y + math.sin(angle) * reach * 0.6 * s
		local stretch = 1 + 3 * pull ^ 3
		kit.box(parts.ball, x, y, 20 * stretch * (1 - pull * 0.7) * s, 20 / stretch * (1 - pull * 0.5) * s,
			pull < 1 and 0 or 1, math.deg(angle) + 90)
		local flash = clamp01((t - 0.85) / 0.15)
		kit.place(parts.flash, at.x, at.y, (8 + 90 * easeOut(flash)) * s, t < 0.85 and 1 or flash)
	end,
})

-- Cartoon: a comic "¡POW!" splash, smoke puffs and dizzy stars going round.
local SPIKES, PUFFS, STARS = 14, 8, 5

GoalEffects.register("cartoon", {
	duration = 0.95,
	delay = 0.15,
	ballFade = swapBall(0.15),
	build = function(kit, context)
		local ink, yellow, red = kit.color(25, 20, 20), kit.color(255, 222, 40), kit.color(235, 55, 45)
		local parts = { puffs = {}, shadows = {}, spikes = {}, stars = {} }
		for index = 1, PUFFS do
			parts.shadows[index] = kit.dot("GoalPuffInk", ink)
		end
		for index = 1, PUFFS do
			parts.puffs[index] = kit.dot("GoalPuff", kit.color(245, 245, 245))
		end
		for index = 1, SPIKES do
			parts.spikes[index] = kit.bar("GoalSpike", index % 2 == 0 and red or yellow)
		end
		parts.splashInk = kit.dot("GoalSplashInk", ink)
		parts.splash = kit.dot("GoalSplash", yellow)
		parts.word = kit.text("GoalWord", "¡POW!", red, ink)
		for index = 1, STARS do
			parts.stars[index] = kit.text("GoalStar", "★", yellow, ink)
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		-- A little toward the pitch so the word is not cut off at the screen edge.
		at.x -= 36 * at.dirX * s
		-- Pops with an overshoot, like a comic panel.
		local pop = clamp01(t / 0.18)
		local size = pop < 1 and pop * 1.35 or 1 + 0.35 * math.max(0, 1 - (t - 0.18) / 0.12)
		local out = clamp01((t - 0.72) / 0.23)
		for index = 1, PUFFS do
			local angle = index / PUFFS * TAU
			local reach = 30 + 45 * easeOut(clamp01(t / 0.7))
			local x, y = at.x + math.cos(angle) * reach * s, at.y + math.sin(angle) * reach * s
			local diameter = (22 + index % 3 * 8) * (1 - out) * s
			kit.place(parts.shadows[index], x, y, diameter + 5 * s, out < 1 and 0 or 1)
			kit.place(parts.puffs[index], x, y, diameter, out < 1 and 0 or 1)
		end
		for index = 1, SPIKES do
			local angle = index / SPIKES * TAU + 0.1
			local reach = (index % 2 == 0 and 68 or 52) * size * (1 - out)
			kit.line(parts.spikes[index], at.x, at.y, at.x + math.cos(angle) * reach * s,
				at.y + math.sin(angle) * reach * s, 9 * s, out < 1 and 0 or 1)
		end
		kit.place(parts.splashInk, at.x, at.y, 68 * size * (1 - out) * s, out < 1 and 0 or 1)
		kit.place(parts.splash, at.x, at.y, 60 * size * (1 - out) * s, out < 1 and 0 or 1)
		kit.write(parts.word, at.x, at.y, 30 * size * s, out, -12 + math.sin(t * 30) * 3)
		for index = 1, STARS do
			local angle = index / STARS * TAU + t * 6
			kit.write(parts.stars[index], at.x + math.cos(angle) * 55 * s, at.y - (42 - math.sin(angle) * 16) * s,
				22 * s, t < 0.25 and 1 or out)
		end
	end,
})

-- UFO: a saucer swoops in, beams the ball up and zooms away.
local LIGHTS = 5

GoalEffects.register("ufo", {
	duration = 1,
	delay = 0.1,
	ballFade = swapBall(0.1),
	build = function(kit, context)
		local parts = { beam = {}, lights = {} }
		for index = 1, 6 do
			parts.beam[index] = kit.pill("GoalBeam", kit.color(150, 255, 190))
		end
		parts.ball = standIn(kit, context)
		parts.dome = kit.dot("GoalDome", kit.color(140, 225, 255))
		parts.alien = kit.dot("GoalAlien", kit.color(90, 210, 90))
		parts.eyes = { kit.dot("GoalEye", kit.color(10, 10, 10)), kit.dot("GoalEye", kit.color(10, 10, 10)) }
		parts.rim = kit.pill("GoalSaucer", kit.color(90, 98, 120))
		parts.hull = kit.pill("GoalSaucerTop", kit.color(176, 184, 204))
		for index = 1, LIGHTS do
			parts.lights[index] = kit.dot("GoalLight", context.color)
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local arrive = easeOut(clamp01(t / 0.25))
		local leave = clamp01((t - 0.75) / 0.25) ^ 2
		local x = at.x - (110 * (1 - arrive) + 300 * leave) * at.dirX * s
		local y = at.y - (78 + 60 * (1 - arrive) + 120 * leave - math.sin(t * 14) * 3) * s
		local tilt = (1 - arrive) * 18 - leave * 25
		local lift = clamp01((t - 0.35) / 0.38)
		local beaming = t > 0.25 and t < 0.75
		for index = 1, 6 do
			local depth = index / 6
			kit.box(parts.beam[index], x, y + 78 * depth * s, (20 + 46 * depth) * s, 15 * s,
				beaming and 0.5 + 0.1 * ((index + math.floor(t * 18)) % 3) or 1)
		end
		kit.box(parts.ball, at.x + math.sin(t * 25) * 4 * lift * s, at.y - 74 * lift ^ 2 * s,
			20 * (1 - lift * 0.5) * s, 20 * (1 - lift * 0.5) * s, lift < 1 and 0 or 1)
		kit.place(parts.dome, x, y - 14 * s, 38 * s, 0.25)
		kit.place(parts.alien, x, y - 16 * s, 22 * s, 0)
		for side, eye in ipairs(parts.eyes) do
			kit.box(eye, x + (side == 1 and -5 or 5) * s, y - 18 * s, 6 * s, 9 * s, 0, side == 1 and -30 or 30)
		end
		kit.box(parts.rim, x, y, 92 * s, 24 * s, 0, tilt)
		kit.box(parts.hull, x, y - 5 * s, 62 * s, 16 * s, 0, tilt)
		for index = 1, LIGHTS do
			local offset = (index - (LIGHTS + 1) / 2) * 17
			kit.place(parts.lights[index], x + offset * s, y + (3 + offset * math.sin(math.rad(tilt))) * s,
				7 * s, (index + math.floor(t * 12)) % 2 == 0 and 0 or 0.65)
		end
	end,
})

-- Ghost: the ball "dies" and its little soul floats up, halo and all.
GoalEffects.register("ghost", {
	duration = 1,
	delay = 0.12,
	ballFade = swapBall(0.12),
	build = function(kit, context)
		local white, ink = kit.color(236, 244, 255), kit.color(20, 24, 40)
		local parts = { tail = {} }
		parts.body = standIn(kit, context)
		parts.marks = { kit.text("GoalDead", "✕", ink, ink), kit.text("GoalDead", "✕", ink, ink) }
		for index = 1, 3 do
			parts.tail[index] = kit.dot("GoalGhostTail", white)
		end
		parts.robe = kit.pill("GoalGhostRobe", white)
		parts.head = kit.dot("GoalGhost", white)
		parts.eyes = { kit.dot("GoalGhostEye", ink), kit.dot("GoalGhostEye", ink) }
		parts.mouth = kit.dot("GoalGhostMouth", ink)
		parts.halo = kit.pill("GoalHaloRing", kit.color(255, 220, 60))
		parts.hole = kit.pill("GoalHaloHole", white)
		parts.word = kit.text("GoalRip", "R.I.P.", white, ink)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		-- The empty shell stays on the floor, flattened, with crossed eyes.
		local flat = clamp01(t / 0.15)
		local shell = clamp01((t - 0.75) / 0.25)
		kit.box(parts.body, at.x, at.y + 4 * flat * s, (22 + 10 * flat) * s, (22 - 8 * flat) * s, shell)
		for side, mark in ipairs(parts.marks) do
			kit.write(mark, at.x + (side == 1 and -7 or 7) * s, at.y + 3 * s, 12 * s, shell)
		end
		local rise = clamp01((t - 0.12) / 0.88)
		local x = at.x + math.sin(rise * 10) * 13 * s
		local y = at.y - 112 * rise * s
		local fade = t < 0.12 and 1 or 0.08 + 0.92 * clamp01((rise - 0.65) / 0.35)
		for index, puff in ipairs(parts.tail) do
			kit.place(puff, x + ((index - 2) * 11 + math.sin(t * 18 + index * 2) * 3) * s, y + 30 * s, 13 * s, fade)
		end
		kit.box(parts.robe, x, y + 17 * s, 36 * s, 30 * s, fade)
		kit.place(parts.head, x, y, 38 * s, fade)
		for side, eye in ipairs(parts.eyes) do
			kit.box(eye, x + (side == 1 and -7 or 7) * s, y - 2 * s, 7 * s, 11 * s, fade)
		end
		kit.place(parts.mouth, x, y + 11 * s, 8 * s, fade)
		kit.box(parts.halo, x, y - 30 * s, 30 * s, 10 * s, fade)
		kit.box(parts.hole, x, y - 30 * s, 18 * s, 4 * s, fade)
		kit.write(parts.word, at.x, at.y + 34 * s, 18 * s, t < 0.3 and 1 or shell)
	end,
})

-- Bomb: the ball turns into a cartoon bomb, the fuse burns down and it goes "¡BOOM!".
local SMOKE, DEBRIS = 14, 16

GoalEffects.register("bomb", {
	duration = 1,
	delay = 0.1,
	ballFade = swapBall(0.1),
	build = function(kit)
		local ink, white = kit.color(28, 28, 34), kit.color(255, 255, 255)
		local parts = { fuse = {}, smoke = {}, fire = {}, debris = {} }
		parts.bomb = kit.dot("GoalBomb", ink)
		parts.shine = kit.dot("GoalBombShine", white)
		parts.cap = kit.pill("GoalBombCap", kit.color(120, 124, 140))
		for index = 1, 3 do
			parts.fuse[index] = kit.bar("GoalFuse", kit.color(190, 150, 90))
		end
		parts.spark = kit.text("GoalFuseSpark", "✸", kit.color(255, 200, 40), kit.color(235, 70, 30))
		for index = 1, SMOKE do
			parts.smoke[index] = kit.dot("GoalSmoke", index % 2 == 0 and kit.color(95, 92, 100) or kit.color(150, 146, 152))
		end
		for index = 1, 7 do
			parts.fire[index] = kit.dot("GoalFire",
				index <= 4 and kit.color(255, 110 + index * 15, 30) or kit.color(255, 225, 90))
		end
		for index = 1, DEBRIS do
			parts.debris[index] = kit.bar("GoalDebris", index % 2 == 0 and ink or kit.color(255, 170, 40))
		end
		parts.word = kit.text("GoalBoom", "¡BOOM!", kit.color(255, 232, 60), ink)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		-- A little toward the pitch so the word is not cut off at the screen edge.
		at.x -= 36 * at.dirX * s
		local fuse = clamp01(t / 0.45)
		local armed = t < 0.45
		local swell = 1 + 0.12 * fuse * math.sin(t * 55)
		kit.place(parts.bomb, at.x, at.y, 40 * swell * s, armed and 0 or 1)
		kit.place(parts.shine, at.x - 9 * s, at.y - 9 * s, 9 * s, armed and 0.2 or 1)
		kit.box(parts.cap, at.x + 11 * s, at.y - 19 * s, 15 * s, 10 * s, armed and 0 or 1, 35)
		local rope = { { 14, -23 }, { 24, -34 }, { 37, -32 }, { 43, -44 } }
		local burning = 3 * (1 - fuse)
		for index = 1, 3 do
			local a, b = rope[index], rope[index + 1]
			local left = clamp01(burning - (index - 1))
			kit.line(parts.fuse[index], at.x + a[1] * s, at.y + a[2] * s,
				at.x + (a[1] + (b[1] - a[1]) * left) * s, at.y + (a[2] + (b[2] - a[2]) * left) * s,
				3.5 * s, (armed and left > 0) and 0 or 1)
		end
		local tip = math.clamp(math.floor(burning) + 1, 1, 3)
		local part = clamp01(burning - (tip - 1))
		local a, b = rope[tip], rope[tip + 1]
		kit.write(parts.spark, at.x + (a[1] + (b[1] - a[1]) * part) * s, at.y + (a[2] + (b[2] - a[2]) * part) * s,
			(20 + 8 * (math.floor(t * 20) % 2)) * s, armed and 0 or 1, t * 400)
		local boom = clamp01((t - 0.45) / 0.55)
		local out = easeOut(boom)
		for index, puff in ipairs(parts.smoke) do
			local angle = index / SMOKE * TAU
			local reach = (index % 2 == 0 and 58 or 36) * out
			kit.place(puff, at.x + math.cos(angle) * reach * s, at.y + (math.sin(angle) * reach - 26 * boom) * s,
				(24 + 20 * out) * s, armed and 1 or 0.1 + 0.9 * boom ^ 2)
		end
		for index, flame in ipairs(parts.fire) do
			local angle = index * 2.4
			local reach = 22 * out
			local heat = clamp01(boom / 0.6)
			kit.place(flame, at.x + math.cos(angle) * reach * s, at.y + math.sin(angle) * reach * s,
				(index <= 4 and 62 or 34) * (0.4 + out * 0.6) * (1 - heat ^ 2) * s, (armed or heat >= 1) and 1 or 0)
		end
		for index, chunk in ipairs(parts.debris) do
			local angle = index / DEBRIS * TAU + 0.2
			local near, far = 100 * out, 100 * out + 16 * (1 - boom)
			local drop = 40 * boom ^ 2
			kit.line(parts.debris[index], at.x + math.cos(angle) * near * s, at.y + (math.sin(angle) * near + drop) * s,
				at.x + math.cos(angle) * far * s, at.y + (math.sin(angle) * far + drop) * s,
				4 * s, armed and 1 or boom ^ 2)
		end
		local pop = clamp01((t - 0.47) / 0.12)
		kit.write(parts.word, at.x, at.y - 8 * s, (10 + 26 * pop) * s,
			t < 0.47 and 1 or clamp01((t - 0.85) / 0.15), 8)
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

-- More celebrations. Same rules as above: presentation only, `at.dirX` is the goal's side, so the pitch lies
-- towards `-at.dirX`. Every particle derives from its index (`noise`), so all clients draw the same thing.
local function noise(index, salt)
	local value = math.sin(index * 12.9898 + salt * 78.233) * 43758.5453
	return value - math.floor(value)
end

-- Confetti: a cannon pops at the goal and paper in six colours tumbles out towards the pitch and falls.
local CONFETTI = 42

GoalEffects.register("confetti", {
	duration = 1.05,
	delay = 0.1,
	ballFade = { delay = 0.1, seconds = 0.2 },
	build = function(kit, context)
		local palette = {
			context.color, context.ball, kit.color(255, 205, 60), kit.color(90, 225, 170),
			kit.color(255, 110, 190), kit.color(110, 170, 255),
		}
		local parts = { bits = {} }
		parts.glow = kit.dot("GoalGlow", context.color)
		parts.pop = kit.ring("GoalPop", context.ball, 5)
		for index = 1, CONFETTI do
			parts.bits[index] = kit.square("GoalConfetti", palette[(index - 1) % #palette + 1])
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local aim = -at.dirX
		local pop = clamp01(t / 0.2)
		kit.place(parts.glow, at.x, at.y, (40 + 90 * easeOut(pop)) * s, 0.35 + 0.65 * pop)
		kit.place(parts.pop, at.x, at.y, (20 + 150 * easeOut(pop)) * s, pop)
		local fade = clamp01((t - 0.7) / 0.35)
		for index, bit in ipairs(parts.bits) do
			local up = 0.25 + noise(index, 1) * 1.2
			local speed = 170 + noise(index, 2) * 240
			local x = at.x + aim * math.cos(up) * speed * t * s
			local y = at.y + (-math.sin(up) * speed * t + 0.5 * 560 * t * t) * s
			-- The paper flips as it falls: its width follows a cosine.
			local flip = math.abs(math.cos(t * (9 + noise(index, 3) * 9) + index))
			local size = (7 + noise(index, 4) * 6) * s
			local strip = index % 3 == 0 and 0.5 or 1
			local spin = t * (200 + noise(index, 5) * 400) * (index % 2 == 0 and 1 or -1)
			kit.box(bit, x, y, size, math.max(1, size * (0.35 + 0.65 * flip) * strip), fade, spin)
		end
	end,
})

-- Inferno: the ball ignites. Layers of flame (red, orange, yellow) lick upwards, embers fly, and it dies down
-- into smoke.
local FLAMES = 14
local EMBERS = 10
local SMOKE = 6

GoalEffects.register("inferno", {
	duration = 1.05,
	delay = 0.08,
	ballFade = swapBall(0.08),
	build = function(kit, context)
		local parts = { smoke = {}, red = {}, orange = {}, yellow = {}, embers = {} }
		parts.halo = kit.dot("GoalHeat", kit.color(255, 70, 20))
		parts.ring = kit.ring("GoalHeatRing", kit.color(255, 150, 40), 4)
		for index = 1, SMOKE do
			parts.smoke[index] = kit.dot("GoalSmoke", kit.color(60, 54, 58))
		end
		for index = 1, FLAMES do
			parts.red[index] = kit.pill("GoalFlame", kit.color(215, 45, 25))
		end
		for index = 1, FLAMES do
			parts.orange[index] = kit.pill("GoalFlame", kit.color(255, 125, 25))
		end
		for index = 1, FLAMES do
			parts.yellow[index] = kit.pill("GoalFlame", kit.color(255, 215, 70))
		end
		parts.core = kit.dot("GoalCore", kit.color(255, 245, 200))
		for index = 1, EMBERS do
			parts.embers[index] = kit.dot("GoalEmber", kit.color(255, 190, 80))
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local grow = easeOut(clamp01(t / 0.2))
		local env = grow * (1 - clamp01((t - 0.62) / 0.4))
		local alive = env > 0.02
		kit.place(parts.halo, at.x, at.y, 130 * env * s, alive and 1 - 0.25 * env or 1)
		local wave = clamp01(t / 0.5)
		kit.place(parts.ring, at.x, at.y, (30 + 130 * easeOut(wave)) * s, wave)
		local function layer(list, height, width, speed, salt)
			for index, flame in ipairs(list) do
				local phase = (t * speed + noise(index, salt)) % 1
				local spread = (noise(index, salt + 1) - 0.5) * 2
				local x = at.x + (spread * 24 * (1 - phase * 0.5) + math.sin(phase * 6 + index) * 7 * phase) * s * env
				local y = at.y - (phase * height - 10) * s * env
				local w = width * (1 - phase * 0.8) * env * s
				kit.box(flame, x, y, w, w * 1.9, alive and 0.1 + 0.9 * phase * phase or 1, spread * 12 * phase)
			end
		end
		layer(parts.red, 100, 28, 1.5, 3)
		layer(parts.orange, 78, 21, 1.9, 7)
		layer(parts.yellow, 54, 14, 2.4, 11)
		local flicker = 0.9 + 0.1 * math.sin(t * 42)
		kit.place(parts.core, at.x, at.y - 4 * s, 30 * env * flicker * s, alive and 0.05 or 1)
		for index, ember in ipairs(parts.embers) do
			local phase = (t * 1.3 + noise(index, 2)) % 1
			kit.place(ember, at.x + (noise(index, 5) - 0.5) * 90 * phase * s + math.sin(phase * 9 + index) * 5 * s,
				at.y - phase * 125 * s, 5 * (1 - phase) * s * env, alive and phase ^ 1.5 or 1)
		end
		for index, puff in ipairs(parts.smoke) do
			local life = clamp01((t - 0.4 - index * 0.04) / 0.6)
			local x = at.x + (noise(index, 8) - 0.5) * 36 * s + life * 12 * s
			kit.place(puff, x, at.y - (20 + 80 * life) * s, (18 + 22 * life) * s, life <= 0 and 1 or 0.55 + 0.45 * life)
		end
	end,
})

-- Comet: a streak of fire falls from the pitch side onto the ball in the net and bursts on impact: flash,
-- shockwave, dust, scorch mark and flying debris.
local TRAIL = 18
local DEBRIS = 12
local DUST = 8

GoalEffects.register("comet", {
	duration = 1.05,
	delay = 0,
	ballFade = { delay = 0.28, seconds = 0.08 },
	build = function(kit, context)
		local parts = { trail = {}, dust = {}, debris = {} }
		local flames = { kit.color(255, 220, 90), kit.color(255, 140, 40), kit.color(225, 60, 30) }
		parts.scorch = kit.pill("GoalScorch", kit.color(255, 120, 30))
		for index = 1, DUST do
			parts.dust[index] = kit.dot("GoalDust", kit.color(125, 108, 98))
		end
		for index = TRAIL, 1, -1 do
			parts.trail[index] = kit.dot("GoalTrail", flames[index % 3 + 1])
		end
		parts.headGlow = kit.dot("GoalCometGlow", kit.color(255, 150, 50))
		parts.head = kit.dot("GoalCometHead", context.ball)
		parts.shock = kit.ring("GoalShock", kit.color(255, 170, 60), 6)
		parts.flash = kit.dot("GoalFlash", kit.color(255, 250, 235))
		for index = 1, DEBRIS do
			parts.debris[index] = kit.square("GoalDebris", index % 2 == 0 and kit.color(60, 48, 44) or kit.color(255, 140, 40))
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local aim = -at.dirX
		local startX, startY = at.x + aim * 170 * s, at.y - 140 * s
		local function path(k)
			return startX + (at.x - startX) * k, startY + (at.y - startY) * k
		end
		local head = clamp01(t / 0.3) ^ 2
		local landed = t >= 0.3
		local trailFade = clamp01((t - 0.3) / 0.15)
		for index = 1, TRAIL do
			local x, y = path(math.max(0, head - index * 0.03 * (0.4 + head)))
			local weight = 1 - index / TRAIL
			kit.place(parts.trail[index], x, y, (4 + 14 * weight) * s, (landed or t <= 0) and 1 or math.min(1, 0.1 + 0.9 * (1 - weight) + trailFade))
		end
		local hx, hy = path(head)
		kit.place(parts.headGlow, hx, hy, 40 * s, landed and 1 or 0.45)
		kit.place(parts.head, hx, hy, 17 * s, landed and 1 or 0)

		local u = math.max(0, t - 0.3)
		local hit = landed and 1 or 0
		kit.place(parts.flash, at.x, at.y, (30 + 150 * easeOut(clamp01(u / 0.12))) * s, hit == 0 and 1 or clamp01(u / 0.2))
		kit.place(parts.shock, at.x, at.y, (20 + 190 * easeOut(clamp01(u / 0.5))) * s, hit == 0 and 1 or clamp01(u / 0.5))
		local glow = clamp01((u - 0.1) / 0.65)
		kit.box(parts.scorch, at.x, at.y + 6 * s, 70 * s, 22 * s, hit == 0 and 1 or 0.6 + 0.4 * glow * glow)
		for index, puff in ipairs(parts.dust) do
			local life = clamp01((u - index * 0.015) / 0.6)
			local side = (noise(index, 4) - 0.5) * 2
			kit.place(puff, at.x + side * (20 + 70 * easeOut(life)) * s, at.y - (6 + 45 * life) * s * (0.5 + noise(index, 6)),
				(20 + 22 * noise(index, 9) + 18 * life) * s, (hit == 0 or life <= 0) and 1 or 0.35 + 0.65 * life)
		end
		for index, chunk in ipairs(parts.debris) do
			local up = 0.3 + noise(index, 1) * 1.2
			local speed = 140 + noise(index, 2) * 200
			local direction = (noise(index, 3) - 0.35) * 2 * aim
			local x = at.x + direction * speed * 0.7 * u * s
			local y = at.y + (-math.sin(up) * speed * u + 0.5 * 520 * u * u) * s
			local size = (6 + noise(index, 4) * 6) * s
			kit.box(chunk, x, y, size, size, hit == 0 and 1 or clamp01((u - 0.35) / 0.35), u * (300 + noise(index, 5) * 500))
		end
	end,
})

-- Frost: the net flash-freezes. Ice spikes grow in a star, a frozen ball sits in the middle, frost rings
-- spread and sparkles twinkle before the whole thing breaks into glints.
local SPIKES_ICE = 12
local TWINKLES = 10

GoalEffects.register("frost", {
	duration = 1,
	delay = 0.05,
	ballFade = swapBall(0.05),
	build = function(kit, context)
		local ice, snow, deep = kit.color(170, 225, 255), kit.color(238, 250, 255), kit.color(80, 160, 245)
		local parts = { long = {}, short = {}, twinkles = {} }
		parts.flash = kit.dot("GoalFlash", snow)
		parts.ringOuter = kit.ring("GoalFrostRing", deep, 5)
		parts.ringTeam = kit.ring("GoalFrostTeam", context.color, 3)
		for index = 1, SPIKES_ICE do
			parts.long[index] = kit.square("GoalIceSpike", index % 2 == 0 and ice or snow)
		end
		for index = 1, SPIKES_ICE do
			parts.short[index] = kit.square("GoalIceShard", deep)
		end
		parts.ball = kit.pill("GoalFrozenBall", ice)
		parts.shell = kit.ring("GoalFrozenShell", snow, 3)
		for index = 1, TWINKLES do
			parts.twinkles[index] = kit.square("GoalGlint", snow)
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local grow = easeOut(clamp01(t / 0.22))
		local breakUp = clamp01((t - 0.72) / 0.28)
		local flash = clamp01(t / 0.2)
		kit.place(parts.flash, at.x, at.y, (50 + 110 * flash) * s, flash >= 1 and 1 or 0.2 + 0.8 * flash)
		local wave = clamp01(t / 0.55)
		kit.place(parts.ringOuter, at.x, at.y, (24 + 150 * easeOut(wave)) * s, wave)
		local second = clamp01((t - 0.12) / 0.55)
		kit.place(parts.ringTeam, at.x, at.y, (18 + 105 * easeOut(second)) * s, t < 0.12 and 1 or second)
		for index = 1, SPIKES_ICE do
			local angle = (index - 1) / SPIKES_ICE * TAU + 0.26
			local long = (index % 2 == 0 and 86 or 58) * grow
			local short = 30 * grow
			local fade = math.min(1, breakUp * 1.4)
			local cx, cy = math.cos(angle), math.sin(angle)
			kit.box(parts.long[index], at.x + cx * (long / 2 + 12) * s, at.y + cy * (long / 2 + 12) * s, long * s, 6 * s,
				grow <= 0 and 1 or fade, math.deg(angle))
			local side = angle + (index % 2 == 0 and 0.34 or -0.34)
			kit.box(parts.short[index], at.x + math.cos(side) * (short / 2 + 26) * s, at.y + math.sin(side) * (short / 2 + 26) * s,
				short * s, 4 * s, grow <= 0 and 1 or fade, math.deg(side))
		end
		local shake = math.sin(t * 80) * (1 - clamp01(t / 0.5)) * 2 * s
		local frozen = 1 - clamp01((t - 0.6) / 0.12)
		kit.box(parts.ball, at.x + shake, at.y, 22 * s, 22 * s, frozen > 0 and 0.05 or 1)
		kit.place(parts.shell, at.x + shake, at.y, 32 * s * (1 + breakUp * 0.5), frozen > 0 and clamp01(t / 0.15) * 0.4 or 1)
		for index, glint in ipairs(parts.twinkles) do
			local angle = noise(index, 1) * TAU
			local reach = (28 + noise(index, 2) * 70) * grow * s
			local pulse = math.abs(math.sin(t * (7 + noise(index, 3) * 6) + index))
			local size = (3 + 5 * pulse) * s
			kit.box(glint, at.x + math.cos(angle) * reach, at.y + math.sin(angle) * reach - breakUp * 30 * s, size, size,
				(grow <= 0 or breakUp >= 1) and 1 or 0.1 + 0.6 * (1 - pulse) + breakUp * 0.3, 45)
		end
	end,
})

-- Jackpot: a shower of gold coins. Each one spins (its width follows a cosine), has a darker rim, and they
-- rain down towards the pitch while a gold glow pulses.
local COINS = 22
local GLINTS = 8

GoalEffects.register("jackpot", {
	duration = 1.05,
	delay = 0.08,
	ballFade = { delay = 0.08, seconds = 0.2 },
	build = function(kit, context)
		local parts = { rims = {}, faces = {}, glints = {} }
		parts.glow = kit.dot("GoalGoldGlow", kit.color(255, 200, 60))
		parts.ring = kit.ring("GoalGoldRing", kit.color(255, 230, 130), 4)
		for index = 1, COINS do
			parts.rims[index] = kit.pill("GoalCoinRim", kit.color(190, 125, 20))
			parts.faces[index] = kit.pill("GoalCoinFace", kit.color(255, 215, 70))
		end
		for index = 1, GLINTS do
			parts.glints[index] = kit.square("GoalCoinGlint", kit.color(255, 255, 235))
		end
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local aim = -at.dirX
		local pulse = clamp01(t / 0.3)
		local beat = 0.85 + 0.15 * math.sin(t * 24)
		kit.place(parts.glow, at.x, at.y, (50 + 110 * easeOut(pulse)) * beat * s, 0.55 + 0.45 * clamp01(t / 0.6))
		kit.place(parts.ring, at.x, at.y, (20 + 160 * easeOut(pulse)) * s, pulse)
		local fade = clamp01((t - 0.75) / 0.3)
		for index = 1, COINS do
			local launch = noise(index, 6) * 0.2
			local u = t - launch
			local up = 0.45 + noise(index, 1) * 1.05
			local speed = 210 + noise(index, 2) * 190
			local x = at.x + aim * math.cos(up) * speed * 0.85 * math.max(0, u) * s + (noise(index, 7) - 0.5) * 20 * s
			local y = at.y + (-math.sin(up) * speed * math.max(0, u) + 0.5 * 640 * math.max(0, u) ^ 2) * s
			local width = math.abs(math.cos(u * (11 + noise(index, 3) * 7) + index))
			local size = (13 + noise(index, 4) * 5) * s
			local hidden = u <= 0 and 1 or fade
			kit.box(parts.rims[index], x, y, math.max(2, size * (0.25 + 0.75 * width)), size, hidden)
			kit.box(parts.faces[index], x, y, math.max(1, size * 0.7 * (0.25 + 0.75 * width)), size * 0.7, hidden)
		end
		for index, glint in ipairs(parts.glints) do
			local angle = noise(index, 3) * TAU
			local reach = (22 + noise(index, 8) * 60) * easeOut(clamp01(t / 0.4)) * s
			local twinkle = math.abs(math.sin(t * (9 + noise(index, 9) * 8) + index))
			local size = (4 + 8 * twinkle) * s
			kit.box(glint, at.x + math.cos(angle) * reach, at.y + math.sin(angle) * reach, size, size,
				(t <= 0 or fade >= 1) and 1 or 0.2 + 0.8 * (1 - twinkle) + fade * 0.5, 45)
		end
	end,
})

-- Neon: the pitch goes dark and the goal lights up like a synthwave sign: diamond outlines in pink and cyan
-- pulse outwards, light beams spin, and a scan line sweeps down.
local WAVES = 4
local BEAMS = 10

GoalEffects.register("neon", {
	duration = 1,
	delay = 0.1,
	ballFade = { delay = 0.1, seconds = 0.15 },
	build = function(kit, context)
		local pink, cyan = kit.color(255, 40, 160), kit.color(40, 230, 255)
		local parts = { glow = {}, edge = {}, beams = {} }
		-- Three discs of different sizes stack into a soft vignette instead of one hard-edged circle.
		parts.shades = {}
		for index = 1, 3 do
			parts.shades[index] = kit.dot("GoalNightShade", kit.color(12, 6, 42))
		end
		for wave = 1, WAVES do
			parts.glow[wave], parts.edge[wave] = {}, {}
			local color = wave % 2 == 1 and pink or cyan
			for side = 1, 4 do
				parts.glow[wave][side] = kit.bar("GoalNeonGlow", color)
			end
			for side = 1, 4 do
				parts.edge[wave][side] = kit.bar("GoalNeonEdge", kit.color(255, 245, 255))
			end
		end
		for index = 1, BEAMS do
			parts.beams[index] = kit.bar("GoalNeonBeam", index % 2 == 0 and pink or cyan)
		end
		parts.scanGlow = kit.bar("GoalScanGlow", cyan)
		parts.scan = kit.bar("GoalScan", kit.color(235, 255, 255))
		parts.core = kit.pill("GoalNeonCore", context.color)
		parts.spark = kit.pill("GoalNeonSpark", kit.color(255, 255, 255))
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local night = clamp01(t / 0.15) * (1 - clamp01((t - 0.8) / 0.2))
		for index, shade in ipairs(parts.shades) do
			kit.place(shade, at.x, at.y, (410 - index * 85) * s, night > 0 and 1 - 0.22 * night or 1)
		end
		local flick = (math.floor(t * 30) % 5 == 0) and 0.25 or 0
		for wave = 1, WAVES do
			local life = clamp01((t - (wave - 1) * 0.1) / 0.55)
			local radius = (10 + 125 * easeOut(life)) * s
			local alpha = life <= 0 and 1 or math.min(1, life ^ 1.6 + flick)
			local corners = { { radius, 0 }, { 0, radius }, { -radius, 0 }, { 0, -radius } }
			for side = 1, 4 do
				local a, b = corners[side], corners[side % 4 + 1]
				kit.line(parts.glow[wave][side], at.x + a[1], at.y + a[2], at.x + b[1], at.y + b[2], 11 * s, math.min(1, alpha + 0.45))
				kit.line(parts.edge[wave][side], at.x + a[1], at.y + a[2], at.x + b[1], at.y + b[2], 3 * s, alpha)
			end
		end
		local beamLife = clamp01(t / 0.25) * (1 - clamp01((t - 0.55) / 0.4))
		for index, beam in ipairs(parts.beams) do
			local angle = index / BEAMS * TAU + t * 2.4
			local near, far = 16 * s, (30 + 120 * easeOut(clamp01(t / 0.3))) * s
			kit.line(beam, at.x + math.cos(angle) * near, at.y + math.sin(angle) * near,
				at.x + math.cos(angle) * far, at.y + math.sin(angle) * far, 3 * s, beamLife > 0 and 1 - 0.8 * beamLife or 1)
		end
		local sweep = clamp01((t - 0.1) / 0.5)
		local sweepY = at.y - 90 * s + 180 * s * sweep
		local sweepAlpha = (sweep <= 0 or sweep >= 1) and 1 or 0.15
		kit.line(parts.scanGlow, at.x - 110 * s, sweepY, at.x + 110 * s, sweepY, 9 * s, math.min(1, sweepAlpha + 0.5))
		kit.line(parts.scan, at.x - 110 * s, sweepY, at.x + 110 * s, sweepY, 2.5 * s, sweepAlpha)
		local beat = 1 + 0.12 * math.sin(t * 34)
		local core = clamp01(t / 0.12) * (1 - clamp01((t - 0.6) / 0.3))
		kit.box(parts.core, at.x, at.y, 34 * core * beat * s, 34 * core * beat * s, core > 0 and 0.05 or 1)
		kit.box(parts.spark, at.x, at.y, 16 * core * s, 16 * core * s, core > 0 and 0 or 1)
	end,
})

-- The two effects below are the high-end ones: several phases, many layered parts, tuned frame by frame.
local function smooth(value)
	return value * value * (3 - 2 * value)
end

local function quart(value)
	return 1 - (1 - value) ^ 4
end

-- Stellar collapse, in celestial tones (silver, white, ice blue over a night sky). The ball is pulled into a point
-- of light while the sky darkens, streaks of starlight and contracting rings fall into it and a silver aura builds
-- up. A held instant, and then it goes supernova: flash, two shockwaves, rays, a lens streak, dotted orbits with
-- planets, star dust and twinkling glints, before the sky settles back.
local STAR_STREAKS = 16
local STAR_FLAMES = 5 -- per layer
local STAR_ORBIT_DOTS = 16
local STAR_RAYS = 16
local STAR_DUST = 28
local STAR_GLINTS = 6

GoalEffects.register("stellar", {
	duration = 1.1,
	delay = 0.06,
	ballFade = swapBall(0.06),
	build = function(kit, context)
		local white, silver = kit.color(248, 251, 255), kit.color(205, 214, 230)
		local ice, steel = kit.color(160, 195, 255), kit.color(96, 128, 215)
		local parts = {
			shades = {}, streaks = {}, collapse = {}, back = {}, mid = {}, front = {}, orbitA = {}, orbitB = {},
			glow = {}, rayWide = {}, rayThin = {}, dust = {}, glints = {},
		}
		-- Seven stacked discs make a soft night vignette instead of one hard circle.
		for index = 1, 7 do
			parts.shades[index] = kit.dot("GoalNightSky", kit.color(8, 10, 32))
		end
		for index = 1, STAR_STREAKS do
			parts.streaks[index] = kit.bar("GoalStarStreak", index % 2 == 0 and white or ice)
		end
		for index = 1, 3 do
			parts.collapse[index] = kit.ring("GoalCollapse", index == 2 and ice or silver, 2.5)
		end
		for index = 1, STAR_FLAMES do
			parts.back[index] = kit.pill("GoalAura", steel)
		end
		for index = 1, STAR_FLAMES do
			parts.mid[index] = kit.pill("GoalAura", ice)
		end
		for index = 1, STAR_FLAMES do
			parts.front[index] = kit.pill("GoalAura", white)
		end
		for index = 1, STAR_ORBIT_DOTS do
			parts.orbitA[index] = kit.dot("GoalOrbit", silver)
			parts.orbitB[index] = kit.dot("GoalOrbit", ice)
		end
		parts.planetA = kit.dot("GoalPlanet", white)
		parts.planetB = kit.dot("GoalPlanet", ice)
		for index = 1, 4 do
			parts.glow[index] = kit.dot("GoalStarGlow", ice)
		end
		for index = 1, STAR_RAYS do
			if index % 2 == 1 then
				parts.rayWide[index] = kit.bar("GoalRayWide", ice)
			end
			parts.rayThin[index] = kit.bar("GoalRay", white)
		end
		parts.lensWide = kit.bar("GoalLensWide", ice)
		parts.lens = kit.bar("GoalLens", white)
		parts.lensUpWide = kit.bar("GoalLensWide", ice)
		parts.lensUp = kit.bar("GoalLens", white)
		parts.shockWide = kit.ring("GoalShockWide", silver, 10)
		parts.shock = kit.ring("GoalShock", white, 2.5)
		parts.shockIceWide = kit.ring("GoalShockWide", steel, 7)
		parts.shockIce = kit.ring("GoalShock", ice, 2)
		parts.shockTeam = kit.ring("GoalShockTeam", context.color, 3)
		for index = 1, STAR_DUST do
			parts.dust[index] = kit.dot("GoalStarDust", index % 3 == 0 and ice or (index % 3 == 1 and white or silver))
		end
		for index = 1, STAR_GLINTS do
			parts.glints[index] = { kit.bar("GoalGlint", white), kit.bar("GoalGlint", white) }
		end
		parts.flash = kit.dot("GoalFlash", ice)
		parts.flashMid = kit.dot("GoalFlash", silver)
		parts.flashCore = kit.dot("GoalFlash", white)
		parts.ball = kit.pill("GoalStandIn", white)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local X, Y = at.x, at.y
		local implode = clamp01(t / 0.3)
		local b = t - 0.36 -- seconds since the blast; negative until then
		local blast = b >= 0
		local out = clamp01((t - 0.95) / 0.15)
		local function alpha(value)
			return math.min(1, math.max(0, value) + out)
		end

		-- The sky darkens and, after the blast, lets go.
		local dark = smooth(clamp01(t / 0.22)) * (1 - smooth(clamp01((t - 0.7) / 0.38)))
		for index, shade in ipairs(parts.shades) do
			kit.place(shade, X, Y, (600 - index * 68) * s, dark > 0.01 and alpha(1 - 0.1 * dark) or 1)
		end

		-- Implosion: starlight falls into the point, faster as it gets closer.
		for index, streak in ipairs(parts.streaks) do
			local angle = index / STAR_STREAKS * TAU + noise(index, 1) * 0.4
			local start = 0.015 * (index % 5)
			local q = clamp01((t - start) / (0.3 - start))
			if q <= 0 or q >= 1 then
				kit.line(streak, 0, 0, 0, 0, 1, 1)
			else
				local head = (150 + 130 * noise(index, 2)) * s * (1 - q ^ 2.2) + 4 * s
				local tail = head + (14 + 52 * q) * s
				local c, si = math.cos(angle), math.sin(angle)
				kit.line(streak, X + c * tail, Y + si * tail, X + c * head, Y + si * head, 2.2 * s, alpha(0.9 - 0.9 * q ^ 3))
			end
		end
		for index, ring in ipairs(parts.collapse) do
			local start = (index - 1) * 0.04
			local q = clamp01((t - start) / (0.3 - start))
			local live = t >= start and t < 0.31
			kit.place(ring, X, Y, 2 * (6 + (110 + index * 20) * (1 - q ^ 1.6)) * s, live and alpha(0.75 - 0.5 * q) or 1)
		end

		-- The silver aura builds while the ball compresses and erupts with the blast.
		local aura = t < 0.36 and 0.3 * smooth(clamp01(t / 0.3))
			or (0.3 + 0.7 * smooth(clamp01(b / 0.1))) * (1 - smooth(clamp01((t - 0.6) / 0.45)))
		local function flames(list, height, width, speed, salt)
			for index, flame in ipairs(list) do
				local phase = (t * speed + noise(index, salt)) % 1
				local spread = (noise(index, salt + 1) - 0.5) * 2
				local x = X + (spread * (16 + 30 * math.min(1, aura)) + math.sin(phase * 5 + index * 2) * 6 * phase) * s
				local y = Y - (phase * height * (0.5 + aura) - 6) * s
				local w = width * (1 - phase * 0.75) * s * aura
				kit.box(flame, x, y, w * 0.8, w * 2.8, aura > 0.02 and alpha(0.5 + 0.5 * phase * phase) or 1, spread * 10 * phase)
			end
		end
		flames(parts.back, 130, 22, 1.1, 3)
		flames(parts.mid, 108, 15, 1.4, 7)
		flames(parts.front, 84, 9, 1.8, 11)

		-- Dotted orbits with a planet each, opening after the blast.
		local orbitGrow = quart(clamp01(b / 0.4))
		local orbitLife = clamp01((b - 0.05) / 0.75)
		local function orbit(dots, planet, reach, tilt, spin)
			local ct, st = math.cos(tilt), math.sin(tilt)
			local a = reach * s * orbitGrow
			local live = blast and orbitLife < 1
			local function at_(theta)
				local ox, oy = math.cos(theta) * a, math.sin(theta) * a * 0.3
				return X + ox * ct - oy * st, Y + ox * st + oy * ct
			end
			for index, dot in ipairs(dots) do
				local twinkle = 0.5 + 0.5 * math.sin(b * 16 + index * 1.7)
				local x, y = at_(index / STAR_ORBIT_DOTS * TAU + math.max(0, b) * spin)
				kit.place(dot, x, y, 2.6 * s * (0.7 + 0.6 * twinkle), live and alpha(0.2 + 0.7 * orbitLife + 0.1 * (1 - twinkle)) or 1)
			end
			local x, y = at_(math.max(0, b) * spin * 1.7 + 1)
			kit.place(planet, x, y, 8 * s, live and alpha(0.1 + 0.8 * orbitLife) or 1)
		end
		orbit(parts.orbitA, parts.planetA, 150, -0.42, 2.6)
		orbit(parts.orbitB, parts.planetB, 108, 0.66, -3.4)

		-- The point of light: it grows while collapsing and its glow becomes the blast's glow.
		local radius, strength
		if not blast then
			radius, strength = (14 + 26 * implode) * s, 0.35 + 0.5 * implode
		else
			radius, strength = (46 + 130 * easeOut(clamp01(b / 0.3))) * s, 0.9 * (1 - clamp01(b / 0.75))
		end
		for index, layer in ipairs(parts.glow) do
			kit.place(layer, X, Y, radius * 2 * (index / 4), strength > 0.02 and alpha(1 - 0.3 * strength) or 1)
		end

		-- Rays: the long ones carry a faint wide stroke under a thin bright one.
		for index = 1, STAR_RAYS do
			local angle = index / STAR_RAYS * TAU + 0.13 + math.max(0, b) * 0.25
			local long = index % 2 == 1
			local length = (long and 250 or 150) * s * quart(clamp01(b / 0.25))
			local inner = 16 * s
			local c, si = math.cos(angle), math.sin(angle)
			local ray = clamp01((b - 0.1) / (long and 0.6 or 0.45))
			local live = blast and ray < 1
			local x1, y1, x2, y2 = X + c * inner, Y + si * inner, X + c * (inner + length), Y + si * (inner + length)
			if long then
				kit.line(parts.rayWide[index], x1, y1, x2, y2, 7 * s, live and alpha(0.55 + 0.45 * ray ^ 1.1) or 1)
			end
			kit.line(parts.rayThin[index], x1, y1, x2, y2, 2 * s, live and alpha(ray ^ 1.1) or 1)
		end

		-- Lens streak: a long horizontal flare and a shorter vertical one.
		local lens = quart(clamp01(b / 0.2))
		local lensFade = clamp01((b - 0.1) / 0.5)
		local lensLive = blast and lensFade < 1
		local lensAlpha = lensLive and alpha(lensFade ^ 1.2) or 1
		local lensSoft = lensLive and alpha(0.5 + 0.5 * lensFade) or 1
		kit.line(parts.lensWide, X - 200 * lens * s, Y, X + 200 * lens * s, Y, 9 * s, lensSoft)
		kit.line(parts.lens, X - 200 * lens * s, Y, X + 200 * lens * s, Y, 2.5 * s, lensAlpha)
		kit.line(parts.lensUpWide, X, Y - 85 * lens * s, X, Y + 85 * lens * s, 7 * s, lensSoft)
		kit.line(parts.lensUp, X, Y - 85 * lens * s, X, Y + 85 * lens * s, 2 * s, lensAlpha)

		-- Shockwaves: a luminous band (wide faint + thin bright) for silver and for ice, and a thin team-coloured one.
		local function shock(ring, delay, reach, fade)
			local q = clamp01((b - delay) / fade)
			kit.place(ring, X, Y, (16 + reach * quart(q)) * s, (not blast or b < delay or q >= 1) and 1 or alpha(0.05 + 0.95 * q ^ 1.4))
		end
		shock(parts.shockWide, 0, 440, 0.55)
		shock(parts.shock, 0, 440, 0.55)
		shock(parts.shockIceWide, 0.07, 330, 0.55)
		shock(parts.shockIce, 0.07, 330, 0.55)
		shock(parts.shockTeam, 0.12, 250, 0.5)

		-- Star dust drifting out and twinkling, and four-point glints.
		for index, mote in ipairs(parts.dust) do
			local angle = noise(index, 1) * TAU
			local travel = (90 + 230 * noise(index, 2)) * 0.8 * quart(clamp01(b / 0.8)) * s
			local life = clamp01((b - 0.05 - noise(index, 3) * 0.1) / 0.85)
			local twinkle = 0.5 + 0.5 * math.sin(b * 26 + index * 5.3)
			kit.place(mote, X + math.cos(angle) * travel, Y + math.sin(angle) * travel * 0.9 - life * 18 * s,
				(1.8 + 3.2 * noise(index, 4)) * s * (0.6 + 0.6 * twinkle),
				(blast and life < 1) and alpha(0.1 + 0.8 * life ^ 1.2 + 0.1 * (1 - twinkle)) or 1)
		end
		for index, glint in ipairs(parts.glints) do
			local angle = index / STAR_GLINTS * TAU + 0.5
			local radiusG = (55 + 85 * noise(index, 6)) * s * quart(clamp01(b / 0.4))
			local gx, gy = X + math.cos(angle) * radiusG, Y + math.sin(angle) * radiusG * 0.85
			local life = clamp01((b - 0.12 - index * 0.03) / 0.6)
			local pulse = math.sin(life * math.pi)
			local length = (8 + 20 * noise(index, 7)) * s * pulse
			local shown = blast and life > 0 and life < 1
			local visible = shown and alpha(0.1 + 0.4 * (1 - pulse)) or 1
			kit.line(glint[1], gx - length, gy, gx + length, gy, 1.6 * s, visible)
			kit.line(glint[2], gx, gy - length, gx, gy + length, 1.6 * s, visible)
		end

		-- Flash at the blast and the bright point before it.
		local grow = easeOut(clamp01(b / 0.12))
		local fade = clamp01((b - 0.02) / 0.16)
		kit.place(parts.flash, X, Y, (30 + 170 * grow) * s, blast and alpha(0.5 + 0.5 * fade) or 1)
		kit.place(parts.flashMid, X, Y, (20 + 110 * grow) * s, blast and alpha(0.2 + 0.8 * fade ^ 1.4) or 1)
		kit.place(parts.flashCore, X, Y, (10 + 60 * grow) * s, blast and alpha(fade ^ 2) or 1)
		local point = blast and (30 * (1 - clamp01(b / 0.5)) + 4) * s or (22 * (1 - implode ^ 3) + 5) * s
		kit.place(parts.ball, X, Y, point, alpha(0))
	end,
})

-- Ink: a realistic splash of ink. The ball turns into a drop that lands and bursts: a dense core with a thinner
-- diluted rim, fingers that stretch out with a bulb at the tip, beads that pinch off beyond them, a fine spray
-- fanned towards the pitch, a pressure ripple and a faint wash in the team colour bleeding into the grass.
-- The ink keeps its wet highlights and finally dries and fades.
local INK_LOBES = 11
local INK_FINGERS = 12
local INK_BEADS = 12
local INK_FINE = 8
local INK_SPRAY = 26
local INK_GLINTS = 4

GoalEffects.register("ink", {
	duration = 1.1,
	delay = 0.04,
	ballFade = swapBall(0.04),
	build = function(kit, context)
		local ink, thin, white = kit.color(10, 12, 26), kit.color(38, 42, 72), kit.color(255, 255, 255)
		local parts = { wash = {}, edge = {}, core = {}, fingers = {}, beads = {}, fine = {}, spray = {}, glints = {} }
		for index = 1, 3 do
			parts.wash[index] = kit.dot("GoalInkWash", context.color)
		end
		parts.ripple = kit.ring("GoalInkRipple", thin, 3)
		parts.rippleTeam = kit.ring("GoalInkRippleTeam", context.color, 3)
		for index = 1, INK_LOBES do
			parts.edge[index] = kit.dot("GoalInkRim", thin)
		end
		for index = 1, INK_LOBES do
			parts.core[index] = kit.dot("GoalInk", ink)
		end
		for index = 1, INK_FINGERS do
			parts.fingers[index] = { kit.pill("GoalInkFinger", ink), kit.pill("GoalInkFinger", ink), kit.dot("GoalInkBulb", ink) }
		end
		for index = 1, INK_BEADS do
			parts.beads[index] = kit.dot("GoalInkBead", ink)
		end
		for index = 1, INK_FINE do
			parts.fine[index] = kit.dot("GoalInkBead", ink)
		end
		for index = 1, INK_SPRAY do
			parts.spray[index] = kit.dot("GoalInkSpray", ink)
		end
		for index = 1, INK_GLINTS do
			parts.glints[index] = kit.pill("GoalInkSheen", white)
		end
		parts.drop = kit.pill("GoalInkDrop", ink)
		parts.spec = kit.dot("GoalInkSpec", white)
		return parts
	end,
	draw = function(parts, t, kit, at)
		local s = at.scale
		local X, Y = at.x, at.y
		-- The splash fans towards the pitch: -dirX is the pitch side, as an angle on the screen.
		local aimAngle = at.dirX > 0 and math.pi or 0
		local dry = clamp01((t - 0.8) / 0.3)
		local function alpha(value)
			return math.min(1, value + dry ^ 1.2)
		end
		local spread = quart(clamp01((t - 0.05) / 0.45))

		-- The drop, before it lands.
		local falling = t < 0.07
		kit.box(parts.drop, X, Y, 17 * s, 25 * s, falling and 0 or 1)
		kit.place(parts.spec, X - 3 * s, Y - 6 * s, 5 * s, falling and 0.35 or 1)

		-- Diluted ink bleeding into the grass, in the team colour.
		local washLife = 1 - clamp01((t - 0.35) / 0.7)
		for index, wash in ipairs(parts.wash) do
			kit.place(wash, X, Y, (120 + 55 * index) * spread * s, t < 0.05 and 1 or 1 - 0.14 * washLife * (1 - 0.15 * index))
		end

		-- Pressure ripples.
		local ripple = clamp01((t - 0.04) / 0.4)
		kit.place(parts.ripple, X, Y, (30 + 250 * quart(ripple)) * s, (t < 0.04 or ripple >= 1) and 1 or 0.25 + 0.75 * ripple)
		local rippleTeam = clamp01((t - 0.07) / 0.4)
		kit.place(parts.rippleTeam, X, Y, (24 + 190 * quart(rippleTeam)) * s, (t < 0.07 or rippleTeam >= 1) and 1 or 0.3 + 0.7 * rippleTeam)

		-- The stain: overlapping lobes. A diluted rim underneath, the dense core on top.
		local lobes = {}
		for index = 1, INK_LOBES do
			local angle = index / INK_LOBES * TAU + noise(index, 1) * 0.9
			local reachOut = 12 + 22 * noise(index, 2)
			local offset = index == 1 and 0 or reachOut * (1 + 0.45 * math.cos(angle - aimAngle)) * s * spread
			local size = index == 1 and 78 * s or (34 + 20 * noise(index, 3)) * s
			local wobble = 1 + 0.06 * math.sin(t * 9 + index * 2.3)
			local diameter = size * (0.35 + 0.65 * spread) * wobble * (1 - 0.06 * dry)
			local x, y = X + math.cos(angle) * offset, Y + math.sin(angle) * offset
			lobes[index] = { x, y, diameter }
			local live = t >= 0.04
			kit.place(parts.edge[index], x, y, diameter * 1.14, live and alpha(0.5) or 1)
			kit.place(parts.core[index], x, y, diameter, live and alpha(0.03) or 1)
		end

		-- Fingers: a thick root, a thinner bending second part and a bulb at the tip. Uneven on purpose: many short
		-- ones, a few long ones, longer towards the pitch.
		local reachOf = {}
		for index = 1, INK_FINGERS do
			local angle = (index - 1) / INK_FINGERS * TAU + (noise(index, 1) - 0.5) * 0.9
			local reach = (26 + 92 * noise(index, 2) ^ 1.7) * (1 + 0.35 * math.cos(angle - aimAngle))
			local width = (7 + 8 * noise(index, 3)) * s
			local start = 0.045 + 0.04 * noise(index, 4)
			local length = 0.28 + 0.26 * noise(index, 5)
			local q = clamp01((t - start) / length)
			local grown = reach * quart(q) * s
			local bend = (noise(index, 11) - 0.5) * 0.9 * q
			local angle2 = angle + bend
			local c1, s1, c2, s2 = math.cos(angle), math.sin(angle), math.cos(angle2), math.sin(angle2)
			local sx, sy = X + c1 * 18 * s, Y + s1 * 18 * s
			local parts3 = parts.fingers[index]
			local l1, l2 = 0.5 * grown, 0.42 * grown
			local ex, ey = sx + c1 * l1, sy + s1 * l1
			local tx, ty = ex + c2 * l2, ey + s2 * l2
			if t < start then
				kit.box(parts3[1], 0, 0, 0, 0, 1)
				kit.box(parts3[2], 0, 0, 0, 0, 1)
				kit.place(parts3[3], 0, 0, 0, 1)
			else
				local w1 = width * 1.5 * (1 - 0.3 * q)
				local w2 = width * 0.85 * (1 - 0.25 * q)
				kit.box(parts3[1], sx + c1 * l1 / 2, sy + s1 * l1 / 2, l1 + w1, w1, alpha(0.03), math.deg(angle))
				kit.box(parts3[2], ex + c2 * l2 / 2, ey + s2 * l2 / 2, l2 + w2, w2, alpha(0.03), math.deg(angle2))
				kit.place(parts3[3], tx + c2 * 0.06 * grown, ty + s2 * 0.06 * grown, w2 * 1.5, alpha(0.03))
			end
			reachOf[index] = { x = tx, y = ty, angle = angle2, ready = start + length * 0.82, size = w2 }
		end

		-- Beads that pinch off beyond the fingers, and finer ones beyond those.
		for index, bead in ipairs(parts.beads) do
			local finger = reachOf[index]
			local q = clamp01((t - finger.ready) / 0.28)
			if t < finger.ready then
				kit.place(bead, 0, 0, 0, 1)
			else
				local distance = (9 + 24 * noise(index, 6)) * s * quart(q)
				kit.place(bead, finger.x + math.cos(finger.angle) * distance, finger.y + math.sin(finger.angle) * distance,
					(5.5 + 4 * noise(index, 7)) * s * (1 - 0.15 * q), alpha(0.03))
			end
		end
		for index, fine in ipairs(parts.fine) do
			local finger = reachOf[index]
			local q = clamp01((t - finger.ready - 0.06) / 0.3)
			if t < finger.ready + 0.06 then
				kit.place(fine, 0, 0, 0, 1)
			else
				local distance = (26 + 32 * noise(index, 8)) * s * quart(q)
				local sway = (noise(index, 9) - 0.5) * 0.3
				kit.place(fine, finger.x + math.cos(finger.angle + sway) * distance, finger.y + math.sin(finger.angle + sway) * distance,
					(2 + 2 * noise(index, 10)) * s, alpha(0.05))
			end
		end

		-- Fine spray, mostly towards the pitch.
		for index, speck in ipairs(parts.spray) do
			local angle = index % 10 < 7 and aimAngle + (noise(index, 1) - 0.5) * TAU * 0.8 or noise(index, 1) * TAU
			local q = quart(clamp01((t - 0.04 - noise(index, 3) * 0.08) / 0.4))
			if t < 0.04 then
				kit.place(speck, 0, 0, 0, 1)
			else
				local distance = (44 + 110 * noise(index, 2)) * s * q
				kit.place(speck, X + math.cos(angle) * distance, Y + math.sin(angle) * distance,
					(1.5 + 2.6 * noise(index, 4)) * s, alpha(0.05))
			end
		end

		-- Wet highlights on the biggest lobes, light from the upper left; they fade as the ink dries.
		for index, sheen in ipairs(parts.glints) do
			local lobe = lobes[index]
			local live = t >= 0.12
			kit.box(sheen, lobe[1] - 0.2 * lobe[3], lobe[2] - 0.24 * lobe[3], 0.26 * lobe[3], 0.07 * lobe[3],
				live and alpha(0.74 + 0.05 * index) or 1, -38)
		end
	end,
})

return GoalEffects
