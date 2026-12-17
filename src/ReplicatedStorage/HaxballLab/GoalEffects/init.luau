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

local function makeKit(player, made)
	local ui = player.ui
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
			frame.Position = ui.offset(x, y)
			frame.Size = ui.offset(width, height)
			frame.Rotation = rotation or 0
			frame.BackgroundTransparency = transparency
			frame.Visible = transparency < 1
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
			label.Position = ui.offset(x, y)
			label.Size = ui.offset(height * 6, height)
			label.TextSize = math.max(1, math.floor(height))
			label.Rotation = rotation or 0
			label.TextTransparency = transparency
			label.TextStrokeTransparency = transparency
			label.Visible = transparency < 1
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

return GoalEffects
