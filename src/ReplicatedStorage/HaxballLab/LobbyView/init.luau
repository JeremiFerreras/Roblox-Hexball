-- Draws the shared waiting room with plain GUI frames (no Parts, no TweenService).
-- Everything lives in one 840:400 room and is placed with scale coordinates, so it adapts to any
-- host size without per-frame layout work. The room is drawn larger than the viewport (View.ZOOM) and the
-- camera follows the local player, so the view moves instead of showing the whole room at once. `ui` is injectable so the whole view runs headless in tests.
--
-- Plain waiting room: wooden floor, a slate header band, and a small green court with the match's
-- proportions and look. Discs and ball are drawn like the match renderer draws them.
local View = {}
View.__index = View

-- Layout constants come from LobbyWorld, injected by View.new (tests have no `script.Parent`).
local LobbyWorld, ROOM, WIDTH, HEIGHT, COURT, WALK
local function configure(world)
	LobbyWorld = world
	ROOM, COURT, WALK = world.Room, world.Court, world.Walk
	WIDTH, HEIGHT = ROOM.halfWidth * 2, ROOM.halfHeight * 2
end

-- Same look as the match: dark rim, pale pitch lines, the stadium's own greens.
local PITCH = {
	stripeA = { 123, 164, 108 },
	stripeB = { 112, 156, 93 },
	line = { 199, 235, 187 },
	rim = { 5, 8, 3 },
	post = { 249, 198, 205 },
	ball = { 255, 255, 255 },
	red = { 217, 99, 89 },
	blue = { 89, 130, 221 },
	ink = { 45, 57, 43 },
}
local DISC_FILL = { 200, 205, 196 } -- nobody is on a team yet
-- How many times larger than the viewport the room is drawn (1 = whole room always visible).
View.ZOOM = 1.75
local CAMERA_EASE = 7 -- higher follows the player more tightly
local GOAL_FLASH_SECONDS = 1.2

local function defaultUI()
	return {
		new = function(className)
			return Instance.new(className)
		end,
		color = function(r, g, b)
			return Color3.fromRGB(r, g, b)
		end,
		offset = function(x, y)
			return UDim2.fromOffset(x, y)
		end,
		scale = function(x, y)
			return UDim2.fromScale(x, y)
		end,
		vector = function(x, y)
			return Vector2.new(x, y)
		end,
		udim = function(scale, offset)
			return UDim.new(scale, offset)
		end,
		circleCorner = UDim.new(1, 0),
		strokeBorder = Enum.ApplyStrokeMode.Border,
		boldFont = Enum.Font.GothamBold,
		siblingZIndex = Enum.ZIndexBehavior.Sibling,
	}
end

-- World units (y up, origin at the room centre) to fractions of the container (y down).
local function fx(x)
	return (x + ROOM.halfWidth) / WIDTH
end
local function fy(y)
	return (ROOM.halfHeight - y) / HEIGHT
end

local function rgb(ui, c)
	return ui.color(c[1], c[2], c[3])
end

local function create(ui, className, parent, properties)
	local object = ui.new(className)
	for key, value in pairs(properties or {}) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

-- Axis-aligned rectangle given in world units.
local function rect(ui, parent, name, minX, minY, maxX, maxY, color, z, options)
	options = options or {}
	local frame = create(ui, "Frame", parent, {
		Name = name,
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(fx(minX), fy(maxY)),
		Size = ui.scale((maxX - minX) / WIDTH, (maxY - minY) / HEIGHT),
		BackgroundColor3 = rgb(ui, color),
		BackgroundTransparency = options.transparency or 0,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	if options.corner then
		create(ui, "UICorner", frame, { CornerRadius = ui.udim(options.corner, 0) })
	end
	if options.stroke then
		create(ui, "UIStroke", frame, {
			Color = rgb(ui, options.stroke),
			Thickness = options.strokeWidth or 2,
			ApplyStrokeMode = ui.strokeBorder,
		})
	end
	return frame
end

-- Circle centred on a world point with a world-unit radius.
local function disc(ui, parent, name, x, y, radius, color, z, options)
	options = options or {}
	local frame = create(ui, "Frame", parent, {
		Name = name,
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(fx(x), fy(y)),
		Size = ui.scale(radius * 2 / WIDTH, radius * 2 / HEIGHT),
		BackgroundColor3 = rgb(ui, color or { 0, 0, 0 }),
		BackgroundTransparency = color and (options.transparency or 0) or 1,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	create(ui, "UICorner", frame, { CornerRadius = ui.circleCorner })
	if options.stroke then
		create(ui, "UIStroke", frame, {
			Color = rgb(ui, options.stroke),
			Thickness = options.strokeWidth or 2,
			ApplyStrokeMode = ui.strokeBorder,
		})
	end
	return frame
end

local function text(ui, parent, name, content, minX, minY, maxX, maxY, color, z, strokeColor)
	return create(ui, "TextLabel", parent, {
		Name = name,
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(fx(minX), fy(maxY)),
		Size = ui.scale((maxX - minX) / WIDTH, (maxY - minY) / HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = content,
		TextColor3 = rgb(ui, color),
		TextStrokeColor3 = rgb(ui, strokeColor or { 20, 22, 40 }),
		TextStrokeTransparency = 0.25,
		TextScaled = true,
		Font = ui.boldFont,
		ZIndex = z,
	})
end

local function jitter(n)
	return ((n * 7919) % 97) / 97
end

-- Static scenery ----------------------------------------------------------------------------------------

local function buildFloor(ui, room)
	local top, bottom = WALK.maxY, -ROOM.halfHeight
	rect(ui, room, "LobbyFloor", -ROOM.halfWidth, bottom, ROOM.halfWidth, ROOM.halfHeight, { 181, 139, 91 }, 1)
	-- Long boards: alternating tones, thin seams and staggered butt joints.
	local rows = 10
	local rowHeight = (top - bottom) / rows
	for row = 0, rows - 1 do
		local rowTop = top - row * rowHeight
		if row % 2 == 1 then
			rect(ui, room, "Board" .. row, -ROOM.halfWidth, rowTop - rowHeight, ROOM.halfWidth, rowTop, { 172, 130, 84 }, 1)
		end
		rect(ui, room, "Seam" .. row, -ROOM.halfWidth, rowTop - 0.7, ROOM.halfWidth, rowTop, { 128, 92, 58 }, 1, { transparency = 0.45 })
		for joint = 1, 2 do
			local x = -ROOM.halfWidth + (joint - 1 + jitter(row * 3 + joint)) * (WIDTH / 2)
			rect(ui, room, "Joint" .. row .. "_" .. joint, x, rowTop - rowHeight, x + 0.7, rowTop, { 128, 92, 58 }, 1, { transparency = 0.5 })
		end
	end
end

local function buildHeader(ui, room)
	local bottom = WALK.maxY
	rect(ui, room, "HeaderBand", -ROOM.halfWidth, bottom, ROOM.halfWidth, ROOM.halfHeight, { 50, 56, 64 }, 3)
	rect(ui, room, "HeaderTrim", -ROOM.halfWidth, bottom, ROOM.halfWidth, bottom + 3, { 110, 76, 48 }, 4)
	rect(ui, room, "HeaderShadow", -ROOM.halfWidth, bottom - 6, ROOM.halfWidth, bottom, { 30, 20, 10 }, 2, { transparency = 0.8 })
	text(ui, room, "RoomTitle", "SALA DE ESPERA", 170, bottom + 12, 405, ROOM.halfHeight - 12, { 214, 220, 226 }, 5, { 20, 24, 28 })
	rect(ui, room, "FrontTrim", -ROOM.halfWidth, -ROOM.halfHeight, ROOM.halfWidth, WALK.minY - 4, { 110, 76, 48 }, 2)
end

local function buildCourt(ui, room)
	local c = COURT
	rect(ui, room, "PracticeCourt", c.minX, c.minY, c.maxX, c.maxY, PITCH.stripeB, 10)
	local stripes = 10
	local stripeWidth = (c.maxX - c.minX) / stripes
	for index = 0, stripes - 1, 2 do
		rect(ui, room, "Stripe" .. index, c.minX + index * stripeWidth, c.minY, c.minX + (index + 1) * stripeWidth, c.maxY, PITCH.stripeA, 10)
	end

	local mouthTop, mouthBottom = c.centerY + c.goalHalfHeight, c.centerY - c.goalHalfHeight
	local line = PITCH.line
	local function hline(name, x1, x2, y, thick)
		return rect(ui, room, name, x1, y - thick / 2, x2, y + thick / 2, line, 12)
	end
	local function vline(name, x, y1, y2, thick)
		return rect(ui, room, name, x - thick / 2, y1, x + thick / 2, y2, line, 12)
	end
	hline("LineTop", c.minX, c.maxX, c.maxY - 1, 2)
	hline("LineBottom", c.minX, c.maxX, c.minY + 1, 2)
	vline("LineLeftUpper", c.minX + 1, mouthTop, c.maxY, 2)
	vline("LineLeftLower", c.minX + 1, c.minY, mouthBottom, 2)
	vline("LineRightUpper", c.maxX - 1, mouthTop, c.maxY, 2)
	vline("LineRightLower", c.maxX - 1, c.minY, mouthBottom, 2)
	vline("LineHalf", c.centerX, c.minY, c.maxY, 1.6)
	disc(ui, room, "CenterCircle", c.centerX, c.centerY, 24, nil, 12, { stroke = line, strokeWidth = 1.6 })

	-- Goal pockets: faint team-coloured floor, a net outline and the two posts (as in the match).
	local nets = {}
	for _, side in ipairs({ -1, 1 }) do
		local tag = side < 0 and "L" or "R"
		local edge = side < 0 and c.minX or c.maxX
		local back = edge + side * c.goalDepth
		local minX, maxX = math.min(edge, back), math.max(edge, back)
		local team = side < 0 and PITCH.red or PITCH.blue
		nets[side < 0 and "red" or "blue"] = rect(ui, room, "Goal" .. tag, minX, mouthBottom, maxX, mouthTop, team, 11, { transparency = 0.72 })
		hline("GoalFrameTop" .. tag, minX, maxX, mouthTop, 1.6)
		hline("GoalFrameBottom" .. tag, minX, maxX, mouthBottom, 1.6)
		vline("GoalFrameBack" .. tag, back, mouthBottom, mouthTop, 1.6)
		disc(ui, room, "PostTop" .. tag, edge, mouthTop, 4, PITCH.post, 13, { stroke = PITCH.rim, strokeWidth = 1.6 })
		disc(ui, room, "PostBottom" .. tag, edge, mouthBottom, 4, PITCH.post, 13, { stroke = PITCH.rim, strokeWidth = 1.6 })
	end
	return nets
end

-- Team plates: stand on one to join that team's side of the match.
local function buildPlates(ui, room)
	local plates = {}
	local defaults = {
		red = { "ROJO", PITCH.red },
		blue = { "AZUL", PITCH.blue },
	}
	for team, plate in pairs(LobbyWorld.Plates) do
		local tag = team == "red" and "RedLobbyPlate" or "BlueLobbyPlate"
		local base = defaults[team][2]
		local frame = rect(ui, room, tag, plate.minX, plate.minY, plate.maxX, plate.maxY, base, 6, { corner = 0.12 })
		local stroke = create(ui, "UIStroke", frame, {
			Color = rgb(ui, PITCH.rim),
			Thickness = 3,
			ApplyStrokeMode = ui.strokeBorder,
		})
		local function labelAt(name, content, y1, y2, size)
			return create(ui, "TextLabel", frame, {
				Name = name,
				AnchorPoint = ui.vector(0.5, 0.5),
				Position = ui.scale(0.5, (y1 + y2) / 2),
				Size = ui.scale(0.88, y2 - y1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Text = content,
				TextColor3 = rgb(ui, PITCH.ink),
				TextScaled = true,
				Font = ui.boldFont,
				ZIndex = 7,
			})
		end
		plates[team] = {
			frame = frame,
			stroke = stroke,
			name = labelAt("PlateName", defaults[team][1], 0.1, 0.5),
			count = labelAt("PlateCount", "0 / 4", 0.5, 0.74),
			hint = labelAt("PlateHint", "PISA PARA UNIRTE", 0.76, 0.92),
			ink = rgb(ui, PITCH.ink),
			color = rgb(ui, base),
			standing = false,
		}
	end
	return plates
end

-- Moving parts ---------------------------------------------------------------------------------------------

-- Same construction as GuiStadiumRenderer's player token: team fill, dark rim, avatar and slot number.
local function buildPlayers(ui, room, Art)
	local tokens = {}
	for slot = 1, LobbyWorld.PlayerCount do
		local shadow = create(ui, "Frame", room, {
			Name = "PlayerShadow" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = ui.color(30, 18, 8),
			BackgroundTransparency = 0.78,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 20,
		})
		create(ui, "UICorner", shadow, { CornerRadius = ui.circleCorner })
		local kickRing = create(ui, "Frame", room, {
			Name = "KickRing" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 21,
		})
		create(ui, "UICorner", kickRing, { CornerRadius = ui.circleCorner })
		create(ui, "UIStroke", kickRing, { Color = rgb(ui, PITCH.line), Thickness = 2, ApplyStrokeMode = ui.strokeBorder })
		local body = create(ui, "Frame", room, {
			Name = "Player" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = rgb(ui, DISC_FILL),
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 24,
		})
		create(ui, "UICorner", body, { CornerRadius = ui.circleCorner })
		local stroke = create(ui, "UIStroke", body, { Color = rgb(ui, PITCH.rim), Thickness = 2.4, ApplyStrokeMode = ui.strokeBorder })
		local avatar = create(ui, "ImageLabel", body, {
			Name = "Avatar",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.66, 0.66),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Image = "",
			ZIndex = 25,
		})
		create(ui, "UICorner", avatar, { CornerRadius = ui.circleCorner })
		local cosmetic = Art and Art.newHolder(ui, body, 27) or nil
		create(ui, "TextLabel", body, {
			Name = "Number",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.88, 0.88),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = string.format("%02d", slot),
			TextColor3 = rgb(ui, PITCH.ball),
			TextStrokeColor3 = rgb(ui, PITCH.ink),
			TextStrokeTransparency = 0.32,
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 26,
		})
		local tag = create(ui, "Frame", room, {
			Name = "NameTag" .. slot,
			AnchorPoint = ui.vector(0.5, 0.5),
			BackgroundColor3 = ui.color(24, 28, 26),
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 30,
		})
		create(ui, "UICorner", tag, { CornerRadius = ui.udim(0.3, 0) })
		local name = create(ui, "TextLabel", tag, {
			Name = "Name",
			AnchorPoint = ui.vector(0.5, 0.5),
			Position = ui.scale(0.5, 0.5),
			Size = ui.scale(0.9, 0.8),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			TextColor3 = ui.color(236, 240, 232),
			TextScaled = true,
			Font = ui.boldFont,
			ZIndex = 31,
		})
		tokens[slot] = { shadow = shadow, kickRing = kickRing, body = body, stroke = stroke, avatar = avatar, tag = tag, name = name, owner = nil, cosmetic = cosmetic }
	end
	return tokens
end

local function buildBall(ui, room)
	local shadow = create(ui, "Frame", room, {
		Name = "BallShadow",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = ui.color(20, 30, 20),
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
		ZIndex = 22,
	})
	create(ui, "UICorner", shadow, { CornerRadius = ui.circleCorner })
	local body = create(ui, "Frame", room, {
		Name = "Ball",
		AnchorPoint = ui.vector(0.5, 0.5),
		BackgroundColor3 = rgb(ui, PITCH.ball),
		BorderSizePixel = 0,
		ZIndex = 27,
	})
	create(ui, "UICorner", body, { CornerRadius = ui.circleCorner })
	create(ui, "UIStroke", body, { Color = rgb(ui, PITCH.rim), Thickness = 2.2, ApplyStrokeMode = ui.strokeBorder })
	return { shadow = shadow, body = body }
end

-- Public API ---------------------------------------------------------------------------------------------------

-- host: any Frame (or table in tests). options.ui, options.nameOf(userId), options.avatarOf(userId),
-- options.playerRadius, options.ballRadius, options.LobbyWorld (defaults to the sibling module).
function View.new(host, options)
	options = options or {}
	configure(options.LobbyWorld or require(script.Parent:WaitForChild("LobbyWorld")))
	local ui = options.ui or defaultUI()
	-- Cosmetics are optional: headless tests inject CosmeticArt, the game finds the sibling module.
	local Art = options.CosmeticArt
	if Art == nil and options.ui == nil then
		local found, module = pcall(function()
			return require(script.Parent:WaitForChild("CosmeticArt", 10))
		end)
		Art = found and module or nil
	end
	local self = setmetatable({
		ui = ui,
		nameOf = options.nameOf or function(userId)
			return "Jugador " .. tostring(userId)
		end,
		avatarOf = options.avatarOf or function(userId)
			return "rbxthumb://type=AvatarHeadShot&id=" .. tostring(math.floor(userId)) .. "&w=48&h=48"
		end,
		Art = Art,
		cosmeticOf = options.cosmeticOf or function()
			return nil
		end,
		zoom = math.max(1, options.zoom or View.ZOOM),
		camX = 0.5,
		camY = 0.5,
		cameraReady = false,
		playerRadius = options.playerRadius or 15,
		ballRadius = options.ballRadius or 10,
		localSlot = nil,
		lastGoalTick = nil,
		goalAge = math.huge,
		lastNow = nil,
	}, View)

	self.container = create(ui, "Frame", host, {
		Name = "LobbyRoomView",
		AnchorPoint = ui.vector(0.5, 0.5),
		Position = ui.scale(0.5, 0.5),
		Size = ui.scale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 1,
	})
	-- Keep the room at 840:400 whatever the host shape is: circles stay circular.
	create(ui, "UIAspectRatioConstraint", self.container, { AspectRatio = WIDTH / HEIGHT })

	-- The room is a child larger than the viewport; moving it is the camera.
	self.room = create(ui, "Frame", self.container, {
		Name = "LobbyRoom",
		AnchorPoint = ui.vector(0, 0),
		Position = ui.scale(0, 0),
		Size = ui.scale(self.zoom, self.zoom),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	})

	buildFloor(ui, self.room)
	buildHeader(ui, self.room)
	self.nets = buildCourt(ui, self.room)
	self.plates = buildPlates(ui, self.room)
	self.players = buildPlayers(ui, self.room, Art)
	self.ball = buildBall(ui, self.room)
	return self
end

-- info[team] = { name, color, ink, text, hint, enabled } with colours as the UI layer's colour values.
function View:setPlates(info)
	for team, plate in pairs(self.plates) do
		local data = info and info[team]
		if data then
			if data.color then plate.color = data.color end
			if data.ink then plate.ink = data.ink end
			plate.name.Text = data.name or plate.name.Text
			plate.count.Text = data.text or plate.count.Text
			plate.hint.Text = data.hint or plate.hint.Text
			plate.enabled = data.enabled ~= false
		end
		plate.frame.BackgroundColor3 = plate.enabled == false and self.ui.color(105, 122, 100) or plate.color
		plate.frame.BackgroundTransparency = plate.enabled == false and 0.35 or 0
		for _, text in ipairs({ plate.name, plate.count, plate.hint }) do
			text.TextColor3 = plate.ink
		end
		plate.stroke.Color = plate.ink
	end
end

function View:setLocalSlot(slot)
	self.localSlot = slot
end

local function place(frame, ui, x, y, width, height)
	frame.Position = ui.scale(fx(x), fy(y))
	frame.Size = ui.scale(width / WIDTH, height / HEIGHT)
end

-- frame: { ball = {x,y}, players = { [slot] = { x, y, ownerUserId, kickHeld } }, lastGoal = { team, tick } or nil }
function View:render(frame, now)
	local ui = self.ui
	now = now or 0
	local dt = self.lastNow and math.clamp(now - self.lastNow, 0, 0.1) or 0
	self.lastNow = now

	local radius = self.playerRadius
	for slot, token in ipairs(self.players) do
		local data = frame.players and frame.players[slot]
		local owner = data and data.ownerUserId
		if not owner then
			token.body.Visible, token.shadow.Visible, token.tag.Visible, token.kickRing.Visible = false, false, false, false
			token.owner = nil
		else
			if token.owner ~= owner then
				token.owner = owner
				token.avatar.Image = self.avatarOf(owner)
				token.name.Text = tostring(self.nameOf(owner))
			end
			local isLocal = slot == self.localSlot
			place(token.body, ui, data.x, data.y, radius * 2, radius * 2)
			place(token.shadow, ui, data.x + 1.5, data.y - 3, radius * 2.05, radius * 1.6)
			place(token.kickRing, ui, data.x, data.y, radius * 2.6, radius * 2.6)
			place(token.tag, ui, data.x, data.y - radius - 9, math.min(90, 20 + #token.name.Text * 5.6), 12)
			-- You are the one with a light rim and a bright name; everyone else looks like the match discs.
			token.stroke.Color = isLocal and rgb(ui, PITCH.line) or rgb(ui, PITCH.rim)
			token.tag.BackgroundTransparency = isLocal and 0.15 or 0.4
			token.body.Visible, token.shadow.Visible, token.tag.Visible = true, true, true
			token.kickRing.Visible = data.kickHeld == true
			if token.cosmetic then
				local wearing = self.cosmeticOf(owner)
				if token.cosmeticId ~= wearing then
					token.cosmeticId = wearing
					self.Art.apply(ui, token.cosmetic, wearing, 27)
				end
			end
		end
	end
	self:_moveCamera(frame, dt)

	-- A plate lights up while someone stands on it.
	for team, plate in pairs(self.plates) do
		local standing = false
		for slot, data in pairs(frame.players or {}) do
			if data.ownerUserId and LobbyWorld.plateAt(data.x, data.y) == team then
				standing = true
				break
			end
		end
		if standing ~= plate.standing then
			plate.standing = standing
			plate.stroke.Thickness = standing and 6 or 3
			plate.stroke.Color = standing and rgb(ui, PITCH.line) or plate.ink
		end
	end

	local ball = frame.ball
	if ball then
		local r = self.ballRadius
		place(self.ball.body, ui, ball.x, ball.y, r * 2, r * 2)
		place(self.ball.shadow, ui, ball.x + 1.5, ball.y - r * 0.8, r * 2, r * 1.2)
	end

	-- A goal only tints the scoring net for a moment; the server publishes who scored on which side.
	local goal = frame.lastGoal
	if goal and goal.tick then
		if self.lastGoalTick == nil then
			self.lastGoalTick = goal.tick -- joined after it happened: no replay
		elseif goal.tick ~= self.lastGoalTick then
			self.lastGoalTick = goal.tick
			self.goalAge = 0
			self.goalTeam = goal.team
		end
	elseif self.lastGoalTick == nil then
		self.lastGoalTick = -1
	end
	self.goalAge += dt
	local flashing = self.goalAge < GOAL_FLASH_SECONDS and math.floor(self.goalAge * 6) % 2 == 0
	for team, net in pairs(self.nets) do
		local base = team == "red" and PITCH.red or PITCH.blue
		net.BackgroundTransparency = (flashing and team == self.goalTeam) and 0.2 or 0.72
		net.BackgroundColor3 = rgb(ui, base)
	end
end

-- Keeps the local player centred, clamped so the room's edges never leave empty space in view.
function View:_moveCamera(frame, dt)
	local zoom = self.zoom
	local ui = self.ui
	local data = self.localSlot and frame.players and frame.players[self.localSlot]
	local targetX, targetY = 0.5, 0.5
	if data and data.ownerUserId then
		targetX, targetY = fx(data.x), fy(data.y)
	end
	-- Camera centre (fraction of the room), limited so the visible window stays inside the room.
	local halfView = 0.5 / zoom
	targetX = math.clamp(targetX, halfView, 1 - halfView)
	targetY = math.clamp(targetY, halfView, 1 - halfView)
	if not self.cameraReady then
		self.cameraReady = true
		self.camX, self.camY = targetX, targetY
	else
		local alpha = 1 - math.exp(-CAMERA_EASE * dt)
		self.camX += (targetX - self.camX) * alpha
		self.camY += (targetY - self.camY) * alpha
	end
	local px = 0.5 - self.camX * zoom
	local py = 0.5 - self.camY * zoom
	if self.lastPx ~= px or self.lastPy ~= py then
		self.lastPx, self.lastPy = px, py
		self.room.Position = ui.scale(px, py)
	end
end

function View:destroy()
	if self.container and self.container.Destroy then
		self.container:Destroy()
	end
	self.container = nil
end

return View
