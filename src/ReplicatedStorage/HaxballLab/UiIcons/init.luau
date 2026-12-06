-- Small icons drawn with plain frames (a few rounded rectangles each): no images to download, no emoji or
-- symbol glyphs that some Roblox fonts show as empty boxes. Every icon fits a square of `size` pixels.
--
--   UiIcons.make(parent, kind, size, color, accent) -> Frame (Anchor 0.5, 0.5; the caller sets Position)
--   UiIcons.beside(label, kind, size, color, accent) -> Frame, drawn at the left edge of a TextLabel
--
-- kinds: coin, store, ball, ballx, chevron, chevron2, diamond, diamondfill, alert, dot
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

function builders.ball(root, size, color)
	local disc = box(root, "Disc", 0.5, 0.5, 1, 1, WHITE, 0.5)
	outline(disc, color, math.max(1, size / 10))
	box(root, "Patch", 0.5, 0.5, 0.36, 0.36, color, 0.5, 0, 2)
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
