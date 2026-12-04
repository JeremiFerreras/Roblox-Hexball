-- Small live view of a running room, opened with the eye button. It draws the pictures the server sends
-- (ten a second) and moves every disc and the ball continuously between the last two of them.
--
-- options: parent, palette, onClose(), onFull()
local Kit = require(script.Parent:WaitForChild("RoomBrowserView")).Kit
local create, round, outline, text, button = Kit.create, Kit.round, Kit.outline, Kit.text, Kit.button

local RoomPreviewView = {}
RoomPreviewView.__index = RoomPreviewView

local SAMPLE_SECONDS = 0.1
-- Stadium proportions: bounds 840 x 400, play area 740 x 340, goal opening 128.
local ASPECT = 840 / 400
local AREA_X, AREA_Y, GOAL = 370 / 420, 170 / 200, 64 / 200
local PHASES = { kickoff = "SAQUE", playing = "EN JUEGO", goal = "¡GOL!", finished = "FINAL" }

local function box(parent, name, x, y, width, height, color, transparency, zindex)
	return create("Frame", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
		ZIndex = zindex or 4,
	})
end

-- Normalised stadium coordinates (-1..1, y up) to a position on the mini pitch.
local function place(x, y)
	return UDim2.fromScale(0.5 + x * 0.5, 0.5 - y * 0.5)
end

local function disc(parent, name, diameter, color, zindex)
	local item = box(parent, name, 0.5, 0.5, 0, 0, color, 0, zindex)
	item.Size = UDim2.fromScale(diameter / ASPECT, diameter)
	round(item, 200)
	return item
end

function RoomPreviewView.new(options)
	assert(options and options.parent and options.palette, "parent and palette required")
	local palette = options.palette
	local self = setmetatable({ palette = palette, discs = {}, elapsed = 0 }, RoomPreviewView)

	local panel = box(options.parent, "PreviewPanel", 0.5, 0.5, 0.9, 0.84, palette.panel, 0, 2)
	panel.Visible = false
	round(panel, 16)
	outline(panel, palette.line, 0.55, 1.5)
	create("UISizeConstraint", panel, { MaxSize = Vector2.new(980, 640), MinSize = Vector2.new(320, 220) })
	self.panel = panel
	self.title = text(panel, "PreviewTitle", "VISTA EN VIVO", 0.5, 0.075, 0.9, 0.08, palette.text, 26)
	self.score = text(panel, "PreviewScore", "", 0.5, 0.165, 0.9, 0.075, palette.text, 24)
	self.status = text(panel, "PreviewStatus", "CONECTANDO...", 0.5, 0.235, 0.9, 0.045, palette.muted, 14,
		Enum.Font.GothamMedium)

	local holder = box(panel, "PitchHolder", 0.5, 0.56, 0.94, 0.56, palette.panel, 1, 3)
	local pitch = box(holder, "Pitch", 0.5, 0.5, 1, 1, palette.backdropTop, 0, 3)
	create("UIAspectRatioConstraint", pitch, { AspectRatio = ASPECT })
	round(pitch, 10)
	self.pitch = pitch
	for stripe = 1, 8, 2 do
		box(pitch, "Stripe", 0.5 - AREA_X / 2 + (stripe - 0.5) * AREA_X / 8, 0.5, AREA_X / 8, AREA_Y,
			palette.backdropBottom, 0, 3)
	end
	local area = box(pitch, "PlayArea", 0.5, 0.5, AREA_X, AREA_Y, palette.panel, 1, 4)
	outline(area, palette.line, 0.2, 1.5)
	box(pitch, "HalfLine", 0.5, 0.5, 0.003, AREA_Y, palette.line, 0.3, 4)
	local circle = disc(pitch, "CenterCircle", 0.375, palette.line, 4)
	circle.BackgroundTransparency = 1
	outline(circle, palette.line, 0.3, 1.5)
	for _, side in ipairs({ -1, 1 }) do
		local goal = box(pitch, "Goal", 0.5 + side * (AREA_X / 2 + 0.018), 0.5, 0.034, GOAL, palette.panel, 1, 4)
		outline(goal, palette.line, 0.15, 1.5)
	end
	self.ball = disc(pitch, "PreviewBall", 0.052, palette.text, 7)
	outline(self.ball, palette.buttonText, 0, 1.5)
	self.ball.Visible = false

	local full = button(panel, "PreviewFull", "VER PARTIDO COMPLETO", 0.7, 0.915, 0.48, 0.11, palette, "primary", 16)
	full.Activated:Connect(function()
		if options.onFull then
			options.onFull()
		end
	end)
	local close = button(panel, "PreviewClose", "VOLVER", 0.24, 0.915, 0.36, 0.11, palette, "quiet", 16)
	close.Activated:Connect(function()
		if options.onClose then
			options.onClose()
		end
	end)
	return self
end

function RoomPreviewView:setVisible(visible)
	Kit.fit(self.panel, self.panel.Parent, 0.9)
	self.panel.Visible = visible == true
end

function RoomPreviewView:reset(name)
	for _, entry in pairs(self.discs) do
		entry.frame:Destroy()
	end
	table.clear(self.discs)
	self.picture, self.ballTrack = nil, nil
	self.ball.Visible = false
	self.title.Text = "VISTA EN VIVO · " .. string.upper(name or "SALA")
	self.score.Text = ""
	self.status.Text = "CONECTANDO..."
end

local function retarget(entry, x, y)
	if entry.x == nil then
		entry.x, entry.y = x, y
	end
	entry.fromX, entry.fromY, entry.toX, entry.toY = entry.x, entry.y, x, y
end

local function move(entry, alpha)
	entry.x = entry.fromX + (entry.toX - entry.fromX) * alpha
	entry.y = entry.fromY + (entry.toY - entry.fromY) * alpha
	entry.frame.Position = place(entry.x, entry.y)
end

function RoomPreviewView:_accept(picture)
	local palette = self.palette
	self.picture, self.elapsed = picture, 0
	local mono = picture.theme == "blackWhite"
	local colors = {
		red = mono and Color3.fromRGB(35, 39, 38) or palette.red,
		blue = mono and Color3.fromRGB(232, 237, 225) or palette.blue,
	}
	local seen = {}
	for _, data in ipairs(picture.discs or {}) do
		local entry = self.discs[data.slot]
		if not entry then
			local frame = disc(self.pitch, "Disc" .. data.slot, 0.085, colors[data.team] or palette.muted, 6)
			outline(frame, palette.text, 0.35, 1.5)
			entry = { frame = frame }
			self.discs[data.slot] = entry
		end
		entry.frame.BackgroundColor3 = colors[data.team] or palette.muted
		retarget(entry, data.x, data.y)
		seen[data.slot] = true
	end
	for slot, entry in pairs(self.discs) do
		if not seen[slot] then
			entry.frame:Destroy()
			self.discs[slot] = nil
		end
	end
	self.ballTrack = self.ballTrack or { frame = self.ball }
	retarget(self.ballTrack, picture.ball.x, picture.ball.y)
	self.ball.Visible = true
	self.score.Text = string.format("%s  %d - %d  %s", mono and "NEGRO" or "ROJO", picture.red or 0,
		picture.blue or 0, mono and "BLANCO" or "AZUL")
	local seconds = picture.seconds or 0
	self.status.Text = string.format("%02d:%02d  ·  %s", seconds // 60, seconds % 60,
		PHASES[picture.phase] or "EN VIVO")
end

-- Call every frame with the latest picture (or nil while none has arrived).
function RoomPreviewView:update(dt, picture)
	if picture and picture ~= self.picture then
		self:_accept(picture)
	end
	if not self.picture then
		return
	end
	self.elapsed += dt
	local alpha = math.min(1, self.elapsed / SAMPLE_SECONDS)
	for _, entry in pairs(self.discs) do
		move(entry, alpha)
	end
	move(self.ballTrack, alpha)
end

return RoomPreviewView
