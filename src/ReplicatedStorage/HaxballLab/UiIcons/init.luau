-- Small icons drawn with plain frames (a few rounded rectangles each): no images to download, no emoji or
-- symbol glyphs that some Roblox fonts show as empty boxes. Every icon fits a square of `size` pixels.
--
--   UiIcons.make(parent, kind, size, color, accent) -> Frame (Anchor 0.5, 0.5; the caller sets Position)
--   UiIcons.beside(label, kind, size, color, accent) -> Frame, drawn at the left edge of a TextLabel
--
-- kinds: cash, cart, coin, store, arrow, swap, ball, ballx, chevron, chevron2, diamond, diamondfill, alert, dot, list, wifi, notepad, heart, person, smile, backpack
local UiIcons = {}

local GOLD = Color3.fromRGB(242, 190, 62)
local GOLD_EDGE = Color3.fromRGB(190, 132, 28)
local GOLD_LIGHT = Color3.fromRGB(255, 226, 128)
local RED = Color3.fromRGB(214, 76, 60)
local GREEN = Color3.fromRGB(98, 200, 112)
local WHITE = Color3.fromRGB(246, 247, 240)

local function box(parent, name, x, y, w, h, color, round, rotation, zIndex)
	local item = Instance.new("Frame")
	item.Name = name
	item.AnchorPoint = Vector2.new(0.5, 0.5)
	item.Position = UDim2.fromScale(x, y)
	item.Size = UDim2.fromScale(w, h)
	if color then
		item.BackgroundColor3 = color
	end
	item.BackgroundTransparency = color and 0 or 1
	item.BorderSizePixel = 0
	item.Rotation = rotation or 0
	item.ZIndex = zIndex or 1
	if round then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(round, 0)
		corner.Parent = item
	end
	item.Parent = parent
	return item
end

local function outline(item, color, thickness)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = item
	return stroke
end

local function ring(parent, name, x, y, w, h, color, thickness, round)
	local item = box(parent, name, x, y, w, h, nil, round)
	item.BackgroundTransparency = 1
	outline(item, color, thickness)
	return item
end

local builders = {}

function builders.coin(root, size)
	local edge = math.max(1, size / 9)
	local disc = box(root, "Disc", 0.5, 0.5, 1, 1, GOLD, 0.5)
	outline(disc, GOLD_EDGE, edge)
	ring(root, "Inner", 0.5, 0.5, 0.58, 0.58, GOLD_LIGHT, math.max(1, size / 14), 0.5)
end

-- A little shop front (awning over a framed counter and a door): reads as "store", never as a padlock.
function builders.store(root, size, color)
	local line = math.max(1.5, size / 9)
	box(root, "Awning", 0.5, 0.22, 1, 0.34, color, 0.2)
	ring(root, "Front", 0.5, 0.68, 0.76, 0.5, color, line, 0.06)
	box(root, "Door", 0.5, 0.78, 0.22, 0.3, color, 0.1)
end

-- Banknote like the cash emoji: two green bills, the front one with a centre medallion and corner dots.
function builders.cash(root, size)
	local edge = math.max(1, size / 12)
	local back = box(root, "BackBill", 0.52, 0.42, 0.9, 0.52, Color3.fromRGB(70, 150, 78), 0.14, -9)
	outline(back, Color3.fromRGB(38, 96, 48), edge)
	local front = box(root, "Bill", 0.5, 0.56, 0.92, 0.56, Color3.fromRGB(104, 190, 108), 0.14, 0, 2)
	outline(front, Color3.fromRGB(38, 96, 48), edge)
	ring(root, "Medallion", 0.5, 0.56, 0.3, 0.3, Color3.fromRGB(214, 244, 208), math.max(1, size / 13), 0.5).ZIndex = 3
	box(root, "DotLeft", 0.16, 0.56, 0.08, 0.08, Color3.fromRGB(214, 244, 208), 0.5, 0, 3)
	box(root, "DotRight", 0.84, 0.56, 0.08, 0.08, Color3.fromRGB(214, 244, 208), 0.5, 0, 3)
end

-- Shopping cart like the cart emoji: handle, basket with two slats, base bar and two wheels.
function builders.cart(root, size, color)
	local thin = 0.1
	box(root, "Handle", 0.12, 0.2, 0.26, thin, color, 0.5)
	box(root, "Post", 0.22, 0.3, thin, 0.3, color, 0.5, -18)
	box(root, "Basket", 0.58, 0.44, 0.62, 0.3, color, 0.14)
	box(root, "SlatA", 0.5, 0.44, 0.06, 0.2, Color3.fromRGB(255, 255, 255), 0.5, 0, 2).BackgroundTransparency = 0.45
	box(root, "SlatB", 0.68, 0.44, 0.06, 0.2, Color3.fromRGB(255, 255, 255), 0.5, 0, 2).BackgroundTransparency = 0.45
	box(root, "Base", 0.52, 0.68, 0.5, thin, color, 0.5)
	box(root, "WheelA", 0.42, 0.84, 0.16, 0.16, color, 0.5)
	box(root, "WheelB", 0.7, 0.84, 0.16, 0.16, color, 0.5)
end

-- Soccer ball: white disc, dark centre pentagon and five edge patches.
function builders.ball(root, size, color)
	local disc = box(root, "Disc", 0.5, 0.5, 1, 1, WHITE, 0.5)
	outline(disc, color, math.max(1, size / 11))
	box(root, "Centre", 0.5, 0.5, 0.34, 0.34, color, 0.22, 18, 2)
	for index = 0, 4 do
		local angle = math.rad(-90 + index * 72)
		box(root, "Patch" .. index, 0.5 + math.cos(angle) * 0.4, 0.5 + math.sin(angle) * 0.4, 0.2, 0.2, color, 0.3,
			math.deg(angle) + 90, 2)
		box(root, "Seam" .. index, 0.5 + math.cos(angle) * 0.24, 0.5 + math.sin(angle) * 0.24, 0.07, 0.17, color,
			0.5, math.deg(angle) + 90, 2)
	end
end

-- Arrow towards the upper right (a forward pass).
function builders.arrow(root, size, color)
	box(root, "Shaft", 0.46, 0.54, 0.74, 0.15, color, 0.5, -45)
	box(root, "HeadH", 0.64, 0.22, 0.4, 0.15, color, 0.5)
	box(root, "HeadV", 0.8, 0.38, 0.15, 0.4, color, 0.5)
end

-- Double arrow (a change of play).
function builders.swap(root, size, color)
	box(root, "Shaft", 0.5, 0.5, 0.66, 0.14, color, 0.5)
	box(root, "LeftUp", 0.2, 0.4, 0.3, 0.14, color, 0.5, -45)
	box(root, "LeftDown", 0.2, 0.6, 0.3, 0.14, color, 0.5, 45)
	box(root, "RightUp", 0.8, 0.4, 0.3, 0.14, color, 0.5, 45)
	box(root, "RightDown", 0.8, 0.6, 0.3, 0.14, color, 0.5, -45)
end

function builders.ballx(root, size, color, accent)
	builders.ball(root, size, color)
	box(root, "Cross", 0.5, 0.5, 1.15, 0.16, accent or RED, 0.5, 45, 3)
end

local function chevron(root, x, color, tag)
	box(root, "Up" .. tag, x, 0.3, 0.58, 0.17, color, 0.5, 45)
	box(root, "Down" .. tag, x, 0.7, 0.58, 0.17, color, 0.5, -45)
end

function builders.chevron(root, _, color)
	chevron(root, 0.5, color, "")
end

function builders.chevron2(root, _, color)
	chevron(root, 0.36, color, "A")
	chevron(root, 0.64, color, "B")
end

function builders.diamond(root, size, color)
	ring(root, "Shape", 0.5, 0.5, 0.62, 0.62, color, math.max(1.5, size / 8), 0.12).Rotation = 45
end

function builders.diamondfill(root, _, color)
	box(root, "Shape", 0.5, 0.5, 0.62, 0.62, color, 0.12, 45)
end

function builders.alert(root, size, color, accent)
	box(root, "Disc", 0.5, 0.5, 1, 1, accent or RED, 0.5)
	local mark = Instance.new("TextLabel")
	mark.Name = "Mark"
	mark.AnchorPoint = Vector2.new(0.5, 0.5)
	mark.Position = UDim2.fromScale(0.5, 0.52)
	mark.Size = UDim2.fromScale(1, 1)
	mark.BackgroundTransparency = 1
	mark.Font = Enum.Font.GothamBlack
	mark.Text = "!"
	mark.TextColor3 = color or WHITE
	mark.TextSize = math.max(8, math.floor(size * 0.8))
	mark.ZIndex = 2
	mark.Parent = root
end

function builders.dot(root, _, color)
	box(root, "Dot", 0.5, 0.5, 1, 1, color or GREEN, 0.5)
end

-- Three rows of a bullet and a line: "pick from a list".
function builders.list(root, _, color)
	for index = 1, 3 do
		local y = 0.2 + (index - 1) * 0.3
		box(root, "Bullet" .. index, 0.1, y, 0.16, 0.16, color, 0.5)
		box(root, "Line" .. index, 0.6, y, 0.66, 0.14, color, 0.5)
	end
end

-- Signal strength: three bars of growing height. `color` lights `accent` (default 3) of them, the rest are dim.
function builders.wifi(root, _, color, accent)
	local lit = math.clamp(tonumber(accent) or 3, 0, 3)
	for index = 1, 3 do
		local height = 0.34 + (index - 1) * 0.3
		local bar = box(root, "Bar" .. index, 0.17 + (index - 1) * 0.33, 1 - height / 2, 0.24, height, color, 0.2)
		if index > lit then
			bar.BackgroundTransparency = 0.78
		end
	end
end

-- Notepad: a sheet (`color`) with a binding strip, two rings and three lines of text (`accent`, dark by default).
function builders.notepad(root, _, color, accent)
	local ink = accent or Color3.fromRGB(58, 84, 58)
	box(root, "Sheet", 0.5, 0.56, 0.74, 0.8, color, 0.12)
	box(root, "Binding", 0.5, 0.25, 0.74, 0.16, ink, 0.12)
	box(root, "RingLeft", 0.34, 0.14, 0.1, 0.24, color, 0.5)
	box(root, "RingRight", 0.66, 0.14, 0.1, 0.24, color, 0.5)
	box(root, "TextOne", 0.5, 0.5, 0.5, 0.075, ink, 0.5)
	box(root, "TextTwo", 0.5, 0.67, 0.5, 0.075, ink, 0.5)
	box(root, "TextThree", 0.4, 0.84, 0.3, 0.075, ink, 0.5)
end

-- Heart: two round lobes over a turned square, filled with `color`.
function builders.heart(root, _, color)
	box(root, "Point", 0.5, 0.54, 0.5, 0.5, color, 0.1, 45)
	box(root, "LobeLeft", 0.31, 0.36, 0.5, 0.5, color, 0.5)
	box(root, "LobeRight", 0.69, 0.36, 0.5, 0.5, color, 0.5)
end

-- Mochila: asa en arco, cuerpo alto, tapa con hebilla de latón (`accent`), bolsillo frontal con cierre y dos
-- bolsillos laterales. Las partes en sombra son el mismo `color` más oscuro, así sirve en cualquier paleta.
function builders.backpack(root, size, color, accent)
	local shade = color:Lerp(Color3.new(0, 0, 0), 0.3)
	local deep = color:Lerp(Color3.new(0, 0, 0), 0.45)
	local light = color:Lerp(Color3.new(1, 1, 1), 0.55)
	local thick = math.max(1.5, size / 11)
	local handle = ring(root, "Handle", 0.5, 0.15, 0.3, 0.26, color, thick, 0.5)
	handle.ZIndex = 1
	box(root, "SideLeft", 0.13, 0.7, 0.16, 0.3, deep, 0.35, 0, 1)
	box(root, "SideRight", 0.87, 0.7, 0.16, 0.3, deep, 0.35, 0, 1)
	box(root, "Body", 0.5, 0.56, 0.66, 0.8, color, 0.3, 0, 2)
	box(root, "Flap", 0.5, 0.33, 0.66, 0.36, shade, 0.4, 0, 3)
	box(root, "Buckle", 0.5, 0.47, 0.15, 0.12, accent or GOLD, 0.25, 0, 4)
	box(root, "Pocket", 0.5, 0.77, 0.46, 0.28, shade, 0.3, 0, 3)
	box(root, "Zip", 0.5, 0.68, 0.4, 0.035, light, 0.5, 0, 4)
	box(root, "ZipPull", 0.66, 0.7, 0.05, 0.07, light, 0.5, 0, 4)
end

-- Perfil: cabeza redonda sobre unos hombros (un semicirculo: circulo cortado por el borde inferior del icono).
function builders.person(root, _, color)
	box(root, "Head", 0.5, 0.3, 0.38, 0.38, color, 0.5)
	local shoulders = box(root, "Shoulders", 0.5, 0.86, 0.78, 0.7, color, 0.5)
	shoulders.ZIndex = 1
end

-- Gestos: cara sonriente (dos ojos y una sonrisa hecha con un arco).
function builders.smile(root, size, color)
	local thick = math.max(1.5, size / 12)
	ring(root, "Face", 0.5, 0.5, 0.92, 0.92, color, thick, 0.5)
	box(root, "EyeLeft", 0.34, 0.4, 0.11, 0.14, color, 0.5)
	box(root, "EyeRight", 0.66, 0.4, 0.11, 0.14, color, 0.5)
	-- La sonrisa: una barra baja y dos comisuras inclinadas hacia arriba.
	box(root, "MouthMiddle", 0.5, 0.7, 0.3, 0.08, color, 0.5)
	box(root, "MouthLeft", 0.33, 0.65, 0.16, 0.08, color, 0.5, -45)
	box(root, "MouthRight", 0.67, 0.65, 0.16, 0.08, color, 0.5, 45)
end

UiIcons.kinds = builders

function UiIcons.make(parent, kind, size, color, accent)
	local build = builders[kind] or builders.diamondfill
	size = size or 16
	local root = Instance.new("Frame")
	root.Name = "Icon_" .. tostring(kind)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(size, size)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ZIndex = parent and parent:IsA("GuiObject") and parent.ZIndex or 1
	build(root, size, color or Color3.fromRGB(38, 43, 35), accent)
	root.Parent = parent
	-- Children share the icon's layer so they sit on the same level as the label they belong to.
	for _, item in ipairs(root:GetDescendants()) do
		if item:IsA("GuiObject") then
			item.ZIndex = root.ZIndex + item.ZIndex - 1
		end
	end
	return root
end

local function textWidth(label)
	local ok, width = pcall(function()
		return label.TextBounds.X
	end)
	if ok and type(width) == "number" and width > 0 then
		return width
	end
	return #label.Text * label.TextSize * 0.6
end

-- Draws the icon right before a TextLabel's text. Centered text: the icon follows the text's left edge.
-- Left-aligned text: the text moves over to make room.
function UiIcons.beside(label, kind, size, color, accent)
	local icon = UiIcons.make(label, kind, size, color, accent)
	icon.Name = "LeadingIcon"
	if label.TextXAlignment == Enum.TextXAlignment.Center then
		icon.AnchorPoint = Vector2.new(1, 0.5)
		local function place()
			icon.Position = UDim2.new(0.5, -math.floor(textWidth(label) / 2) - 7, 0.5, 0)
		end
		place()
		label:GetPropertyChangedSignal("Text"):Connect(place)
		pcall(function()
			label:GetPropertyChangedSignal("TextBounds"):Connect(place)
		end)
		return icon
	end
	local pad = label:FindFirstChild("IconPadding")
	if not pad then
		pad = Instance.new("UIPadding")
		pad.Name = "IconPadding"
		pad.Parent = label
	end
	pad.PaddingLeft = UDim.new(0, size + 8)
	-- UIPadding also shifts children, so the icon steps back out of it by size + 4 pixels.
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, -(size + 4), 0.5, 0)
	return icon
end

return UiIcons
