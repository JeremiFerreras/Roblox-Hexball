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
-- kit     = { dot(name, color), ring(name, color, thickness), place(frame, x, y, diameter, transparency) }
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
	local function circle(name)
		local frame = ui.new("Frame")
		frame.Name = name
		frame.AnchorPoint = ui.vector(0.5, 0.5)
		frame.BorderSizePixel = 0
		frame.ZIndex = 23
		frame.Visible = false
		local corner = ui.new("UICorner")
		corner.CornerRadius = ui.udim(1, 0)
		corner.Parent = frame
		frame.Parent = player.parent
		table.insert(made, frame)
		return frame
	end
	return {
		dot = function(name, color)
			local frame = circle(name)
			frame.BackgroundColor3 = color
			return { frame = frame }
		end,
		ring = function(name, color, thickness)
			local frame = circle(name)
			frame.BackgroundTransparency = 1
			local stroke = ui.new("UIStroke")
			stroke.Color = color
			stroke.Thickness = thickness
			stroke.Parent = frame
			return { frame = frame, stroke = stroke }
		end,
		place = function(part, x, y, diameter, transparency)
			local frame = part.frame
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

return GoalEffects
