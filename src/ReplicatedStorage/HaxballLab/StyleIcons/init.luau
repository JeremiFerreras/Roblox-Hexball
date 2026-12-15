-- Little pictograms for the play styles, drawn with plain Frames (no image assets) on a square that is
-- sized by the caller: every position and size below is a fraction of that square, so the same code draws
-- the 42 px shop tile and the 22 px match badge.
local Icons = {}

local function frame(parent, props)
	local object = Instance.new("Frame")
	object.BorderSizePixel = 0
	object.BackgroundColor3 = props.color
	object.BackgroundTransparency = props.transparency or 0
	object.AnchorPoint = Vector2.new(0.5, 0.5)
	object.Position = UDim2.fromScale(props.x, props.y)
	object.Size = UDim2.fromScale(props.w, props.h)
	object.Rotation = props.rotation or 0
	object.ZIndex = props.z or 1
	object.Parent = parent
	if props.round then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = props.round == true and UDim.new(0.5, 0) or UDim.new(props.round, 0)
		corner.Parent = object
	end
	return object
end

-- A rounded segment between two points of the square.
local function line(parent, x1, y1, x2, y2, thickness, color, z)
	local dx, dy = x2 - x1, y2 - y1
	return frame(parent, {
		x = (x1 + x2) / 2, y = (y1 + y2) / 2, w = math.sqrt(dx * dx + dy * dy), h = thickness, color = color,
		rotation = math.deg(math.atan2(dy, dx)), round = true, z = z,
	})
end

local function dot(parent, x, y, diameter, color, z)
	return frame(parent, { x = x, y = y, w = diameter, h = diameter, color = color, round = true, z = z })
end

local function ring(parent, x, y, diameter, thickness, color, z)
	local disc = frame(parent, { x = x, y = y, w = diameter, h = diameter, color = color, transparency = 1, round = true,
		z = z })
	local outline = Instance.new("UIStroke")
	outline.Color = color
	outline.Thickness = thickness
	outline.Parent = disc
	return disc
end

local function arrowHead(parent, x, y, angleDeg, length, thickness, color)
	for _, turn in ipairs({ 145, -145 }) do
		local a = math.rad(angleDeg + turn)
		line(parent, x, y, x + math.cos(a) * length, y + math.sin(a) * length, thickness, color)
	end
end

local T = 0.075 -- stroke thickness, as a fraction of the square

local DRAW = {}

-- Balance scale: nothing to gain, nothing to lose.
function DRAW.equilibrado(p, c, bg)
	line(p, 0.5, 0.24, 0.5, 0.78, T, c)
	line(p, 0.3, 0.8, 0.7, 0.8, T, c)
	line(p, 0.17, 0.3, 0.83, 0.3, T, c)
	for _, x in ipairs({ 0.2, 0.8 }) do
		line(p, x, 0.3, x - 0.09, 0.56, T * 0.6, c)
		line(p, x, 0.3, x + 0.09, 0.56, T * 0.6, c)
		line(p, x - 0.12, 0.58, x + 0.12, 0.58, T, c)
	end
	dot(p, 0.5, 0.2, 0.1, c)
end

-- Shield: holding your ground.
function DRAW.firme(p, c, bg)
	frame(p, { x = 0.5, y = 0.4, w = 0.5, h = 0.42, color = c, round = 0.12 })
	frame(p, { x = 0.5, y = 0.58, w = 0.355, h = 0.355, color = c, rotation = 45, round = 0.08 })
	line(p, 0.5, 0.26, 0.5, 0.74, T * 0.8, bg)
	line(p, 0.33, 0.43, 0.67, 0.43, T * 0.8, bg)
end

-- A wall of three players with the ball stopped in front of it.
function DRAW.defensor(p, c, bg)
	for _, x in ipairs({ 0.2, 0.5, 0.8 }) do
		ring(p, x, 0.3, 0.26, 2, c)
		dot(p, x, 0.3, 0.09, c)
	end
	line(p, 0.08, 0.5, 0.92, 0.5, T * 0.7, c)
	line(p, 0.5, 0.82, 0.5, 0.62, T * 0.8, c)
	arrowHead(p, 0.5, 0.6, -90, 0.12, T * 0.8, c)
	dot(p, 0.5, 0.86, 0.14, c)
end

-- A ball with chase lines and an arrow reaching for it.
function DRAW.recuperador(p, c, bg)
	dot(p, 0.76, 0.5, 0.26, c)
	dot(p, 0.76, 0.5, 0.09, bg)
	line(p, 0.14, 0.5, 0.52, 0.5, T, c)
	arrowHead(p, 0.56, 0.5, 0, 0.15, T, c)
	line(p, 0.24, 0.3, 0.44, 0.3, T * 0.8, c)
	line(p, 0.24, 0.7, 0.44, 0.7, T * 0.8, c)
end

-- Two players and a ball travelling between them.
function DRAW.distribuidor(p, c, bg)
	ring(p, 0.17, 0.62, 0.24, 2, c)
	ring(p, 0.83, 0.62, 0.24, 2, c)
	dot(p, 0.17, 0.62, 0.08, c)
	dot(p, 0.83, 0.62, 0.08, c)
	for _, x in ipairs({ 0.36, 0.5, 0.64 }) do
		line(p, x - 0.04, 0.3, x + 0.04, 0.3, T * 0.8, c)
	end
	arrowHead(p, 0.76, 0.3, 0, 0.12, T * 0.8, c)
	dot(p, 0.24, 0.3, 0.14, c)
end

-- A ball leaving a spark of impact: a hard strike.
function DRAW.rematador(p, c, bg)
	local cx, cy = 0.3, 0.5
	for _, angle in ipairs({ 0, 45, 90, 135 }) do
		local a = math.rad(angle)
		line(p, cx - math.cos(a) * 0.17, cy - math.sin(a) * 0.17, cx + math.cos(a) * 0.17, cy + math.sin(a) * 0.17,
			T * 0.85, c)
	end
	dot(p, 0.68, 0.5, 0.3, c)
	dot(p, 0.68, 0.5, 0.1, bg)
	line(p, 0.5, 0.32, 0.6, 0.32, T * 0.7, c)
	line(p, 0.5, 0.68, 0.6, 0.68, T * 0.7, c)
	line(p, 0.86, 0.5, 0.96, 0.5, T * 0.7, c)
end

-- A dribble weaving through cones.
function DRAW.conductor(p, c, bg)
	local path = { { 0.14, 0.84 }, { 0.52, 0.72 }, { 0.3, 0.52 }, { 0.6, 0.4 } }
	for i = 1, #path - 1 do
		line(p, path[i][1], path[i][2], path[i + 1][1], path[i + 1][2], T * 0.75, c)
	end
	for _, point in ipairs(path) do
		dot(p, point[1], point[2], 0.1, c)
	end
	line(p, 0.6, 0.4, 0.74, 0.3, T * 0.75, c)
	dot(p, 0.8, 0.24, 0.24, c)
	dot(p, 0.8, 0.24, 0.08, bg)
end

-- Draws the glyph of `style` (a PlayStyles entry) into `parent`, a square Frame. Returns the glyph holder.
function Icons.draw(parent, style)
	local color = style.color
	local bg = Color3.fromRGB(color[1], color[2], color[3])
	local luminance = (0.299 * color[1] + 0.587 * color[2] + 0.114 * color[3]) / 255
	local ink = luminance > 0.62 and Color3.fromRGB(58, 40, 8) or Color3.fromRGB(255, 255, 255)
	local holder = Instance.new("Frame")
	holder.Name = "Glyph"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = parent.ZIndex + 1
	holder.Parent = parent
	local draw = DRAW[style.id] or DRAW.equilibrado
	draw(holder, ink, bg)
	-- Children inherit nothing, so lift every piece above the tile.
	for _, piece in ipairs(holder:GetChildren()) do
		if piece:IsA("GuiObject") then
			piece.ZIndex = holder.ZIndex
		end
	end
	return holder
end

return Icons
