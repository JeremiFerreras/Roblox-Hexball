-- Shop window: a cream rectangle with a SHOP header, a coloured strip and two sections
-- (Cosméticos / Game Pass). There are no powers in the game (owner decision, 5 Dec 2026); Game Pass checks Robux purchases.
--
-- Cosméticos: a compact list on the left (rows grow on hover and show a green price button on their
-- right) and a larger playback on the right that replays a team move on the sealed showcase physics
-- with the hovered cosmetic worn by the disc marked "TÚ".
--
-- The panel is pure presentation. Buying and equipping are requests to the server (`remote`), which
-- validates them; the panel only reads the replicated attributes SimpleSoccerMoney, SimpleSoccerOwned
-- and SimpleSoccerCosmetic from the local player.
local TweenService = game:GetService("TweenService")
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local Panel = {}
Panel.__index = Panel

local Color = {
	cream = Color3.fromRGB(250, 243, 223),
	creamDeep = Color3.fromRGB(240, 230, 203),
	creamLight = Color3.fromRGB(255, 251, 238),
	ink = Color3.fromRGB(62, 44, 28),
	muted = Color3.fromRGB(139, 118, 90),
	edge = Color3.fromRGB(205, 188, 152),
	green = Color3.fromRGB(62, 163, 84),
	greenDark = Color3.fromRGB(38, 112, 58),
	greenLight = Color3.fromRGB(122, 201, 112),
	gold = Color3.fromRGB(238, 190, 70),
	blue = Color3.fromRGB(70, 118, 196),
	redSoft = Color3.fromRGB(182, 96, 82),
	grass = Color3.fromRGB(116, 146, 92),
	white = Color3.fromRGB(255, 255, 255),
}
Panel.Colors = Color

local TABS = {
	{ id = "cosmetics", label = "Cosméticos" },
	{ id = "styles", label = "Estilos" },
	{ id = "goalfx", label = "Efectos de gol" },
	{ id = "passes", label = "Pases" },
}

local WINDOW_W, WINDOW_H = 900, 580
local ROW_H = 30
local LIST_W = 248

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties or {}) do
		object[key] = value
	end
	if (object:IsA("GuiButton") or object:IsA("TextBox")) and (not properties or properties.Selectable == nil) then
		object.Selectable = true
	end
	object.Parent = parent
	if object:IsA("GuiButton") then
		UiFeedback.bindButton(object)
	end
	return object
end

local function round(object, radius)
	return create("UICorner", object, { CornerRadius = UDim.new(0, radius) })
end

local function stroke(object, color, thickness, transparency)
	return create("UIStroke", object, {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local activeTweens = setmetatable({}, { __mode = "k" })

local function tween(object, seconds, goal, style, direction, delaySeconds)
	local propertyTweens = activeTweens[object]
	if not propertyTweens then
		propertyTweens = {}
		activeTweens[object] = propertyTweens
	end

	-- Cancel only animations that touch the same properties; unrelated effects can keep running.
	local previousTweens = {}
	for property in pairs(goal) do
		local previous = propertyTweens[property]
		if previous then
			previousTweens[previous] = true
		end
	end
	for previous in pairs(previousTweens) do
		previous:Cancel()
	end
	-- Cancel may synchronously fire Completed and clear an exhausted map; re-register it
	-- before storing the replacement tween.
	activeTweens[object] = propertyTweens

	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out,
		0, false, delaySeconds or 0)
	local animation = TweenService:Create(object, info, goal)
	for property in pairs(goal) do
		propertyTweens[property] = animation
	end
	animation.Completed:Connect(function()
		for property, current in pairs(propertyTweens) do
			if current == animation then
				propertyTweens[property] = nil
			end
		end
		if next(propertyTweens) == nil and activeTweens[object] == propertyTweens then
			activeTweens[object] = nil
		end
	end)
	animation:Play()
	return animation
end



local function label(parent, name, text, size, color, font, alignment)
	return create("TextLabel", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size,
		TextColor3 = color,
		Font = font or Enum.Font.GothamBold,
		TextXAlignment = alignment or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
end

-- The same adapter table the renderers use, backed by real Roblox instances.
local realUI = {
	new = function(className)
		return Instance.new(className)
	end,
	color = Color3.fromRGB,
	offset = UDim2.fromOffset,
	scale = UDim2.fromScale,
	vector = Vector2.new,
	udim = UDim.new,
	circleCorner = UDim.new(1, 0),
	strokeBorder = Enum.ApplyStrokeMode.Border,
	boldFont = Enum.Font.GothamBold,
	siblingZIndex = Enum.ZIndexBehavior.Sibling,
}

local function money(self, amount)
	return self.catalog.formatMoney(amount)
end

-- Public: the opening button -----------------------------------------------------------------------------------------

-- A normal GUI button for any ScreenGui of the player. options: Position, Size, AnchorPoint, ZIndex, Name.
-- It also tells the panel where a button lives, which decides when the Z shortcut is allowed.
function Panel:button(parent, options)
	options = options or {}
	if options.Dock then
		return self:dockButton(parent, options)
	end
	local button = create("TextButton", parent, {
		Name = options.Name or "ShopButton",
		AnchorPoint = options.AnchorPoint or Vector2.new(0, 0),
		Position = options.Position or UDim2.fromOffset(0, 0),
		Size = options.Size or UDim2.fromOffset(150, 44),
		BackgroundColor3 = Color.cream,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = options.ZIndex or 6,
	})
	round(button, 12)
	stroke(button, Color.green, 2.2)
	local scale = create("UIScale", button, { Scale = 1 })
	local text = label(button, "Label", "Tienda", 17, Color.ink, Enum.Font.GothamBlack, Enum.TextXAlignment.Left)
	-- A narrow button with the key hint gets a smaller icon, text and hint so nothing overlaps.
	local width = options.Size and options.Size.X.Offset or 150
	local compact = width < 150 and UserInputService.KeyboardEnabled
	local iconSize = compact and 16 or 18
	local hintSize = compact and 22 or 26
	local bag = UiIcons.make(button, "cart", iconSize + 2, Color.ink)
	bag.Position = UDim2.new(0, compact and 19 or 21, 0.5, 0)
	bag.ZIndex = (options.ZIndex or 6) + 1
	for _, item in ipairs(bag:GetDescendants()) do
		if item:IsA("GuiObject") then
			item.ZIndex = bag.ZIndex
		end
	end
	local textLeft = compact and 33 or 38
	text.TextSize = compact and 14 or 17
	text.Position = UDim2.new(0, textLeft, 0, 0)
	text.Size = UDim2.new(1, -(textLeft + hintSize + 12), 1, 0)
	text.ZIndex = (options.ZIndex or 6) + 1
	if UserInputService.KeyboardEnabled then
		local chip = create("Frame", button, {
			Name = "KeyHint",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, compact and -6 or -8, 0.5, 0),
			Size = UDim2.fromOffset(hintSize, hintSize),
			BackgroundColor3 = Color.green,
			BorderSizePixel = 0,
			ZIndex = (options.ZIndex or 6) + 1,
		})
		round(chip, 7)
		local key = label(chip, "Key", self.keyLabel and self.keyLabel() or "Z", 15, Color.white, Enum.Font.GothamBlack, Enum.TextXAlignment.Center)
		key.Size = UDim2.fromScale(1, 1)
		key.ZIndex = (options.ZIndex or 6) + 2
	end
	button.MouseEnter:Connect(function()
		tween(scale, 0.14, { Scale = 1.06 })
		tween(button, 0.14, { BackgroundColor3 = Color.creamLight })
	end)
	button.MouseLeave:Connect(function()
		tween(scale, 0.14, { Scale = 1 })
		tween(button, 0.14, { BackgroundColor3 = Color.cream })
	end)
	button.MouseButton1Down:Connect(function()
		tween(scale, 0.08, { Scale = 0.96 })
	end)
	button.MouseButton1Up:Connect(function()
		tween(scale, 0.1, { Scale = 1.06 })
	end)
	button.Activated:Connect(function()
		self:toggle()
	end)
	table.insert(self.buttons, button)
	return button
end

-- The same opening button dressed for the main menu's bottom dock: a square tile with the cart above a short caption
-- and the shortcut key as a small chip in the corner. options.Colors = { idle, hover, pressed, text, accent, line }.
function Panel:dockButton(parent, options)
	local colors = options.Colors or {}
	local idle = colors.idle or Color.ink
	local hover = colors.hover or idle
	local textColor = colors.text or Color.white
	local accent = colors.accent or Color.gold
	local z = options.ZIndex or 6
	local button = create("TextButton", parent, {
		Name = options.Name or "ShopButton",
		AnchorPoint = options.AnchorPoint or Vector2.new(0, 0),
		Position = options.Position or UDim2.fromOffset(0, 0),
		Size = options.Size or UDim2.fromOffset(66, 66),
		BackgroundColor3 = idle,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = z,
	})
	round(button, 8)
	stroke(button, accent, 1.5, 0.45)
	local scale = create("UIScale", button, { Scale = 1 })
	local cart = UiIcons.make(button, "cart", 28, accent)
	cart.Position = UDim2.fromScale(0.5, 0.4)
	cart.ZIndex = z + 1
	for _, item in ipairs(cart:GetDescendants()) do
		if item:IsA("GuiObject") then
			item.ZIndex = z + 1
		end
	end
	local caption = label(button, "Caption", "TIENDA", 11, textColor, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
	caption.AnchorPoint = Vector2.new(0.5, 1)
	caption.Position = UDim2.new(0.5, 0, 1, -5)
	caption.Size = UDim2.new(1, -6, 0, 14)
	caption.ZIndex = z + 1
	if UserInputService.KeyboardEnabled then
		local chip = create("Frame", button, {
			Name = "KeyHint",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(16, 16),
			BackgroundColor3 = accent,
			BorderSizePixel = 0,
			ZIndex = z + 1,
		})
		round(chip, 5)
		local key = label(chip, "Key", self.keyLabel and self.keyLabel() or "Z", 11, Color.ink, Enum.Font.GothamBlack, Enum.TextXAlignment.Center)
		key.Size = UDim2.fromScale(1, 1)
		key.ZIndex = z + 2
	end
	button.MouseEnter:Connect(function()
		tween(scale, 0.14, { Scale = 1.05 })
		tween(button, 0.14, { BackgroundColor3 = hover })
	end)
	button.MouseLeave:Connect(function()
		tween(scale, 0.14, { Scale = 1 })
		tween(button, 0.14, { BackgroundColor3 = idle })
	end)
	button.MouseButton1Down:Connect(function()
		tween(scale, 0.08, { Scale = 0.97 })
	end)
	button.MouseButton1Up:Connect(function()
		tween(scale, 0.1, { Scale = 1.05 })
	end)
	button.Activated:Connect(function()
		self:toggle()
	end)
	table.insert(self.buttons, button)
	return button
end

-- True while one of the registered buttons is actually on screen (menu, waiting room, intermission).
function Panel:isAvailable()
	for index = #self.buttons, 1, -1 do
		local button = self.buttons[index]
		if not button.Parent or not button:IsDescendantOf(self.options.playerGui) then
			table.remove(self.buttons, index)
		else
			local shown = true
			local node = button
			while node and node ~= self.options.playerGui do
				if node:IsA("GuiObject") and not node.Visible then
					shown = false
					break
				elseif node:IsA("ScreenGui") and not node.Enabled then
					shown = false
					break
				end
				node = node.Parent
			end
			if shown then
				return true
			end
		end
	end
	return false
end

-- Building ---------------------------------------------------------------------------------------------------------------

function Panel:_buildHeader(window)
	local title = label(window, "Title", "Tienda", 34, Color.ink, Enum.Font.GothamBlack)
	title.Position = UDim2.fromOffset(26, 0)
	title.Size = UDim2.fromOffset(280, 56)

	self.moneyPill = create("Frame", window, {
		Name = "Balance",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -66, 0, 28),
		Size = UDim2.fromOffset(176, 34),
		BackgroundColor3 = Color.greenDark,
		BorderSizePixel = 0,
	})
	round(self.moneyPill, 17)
	self.moneyLabel = label(self.moneyPill, "Amount", "$0", 18, Color.cream, Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center)
	self.moneyLabel.Size = UDim2.fromScale(1, 1)
	UiIcons.beside(self.moneyLabel, "cash", 24)

	local close = create("TextButton", window, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0, 28),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = Color.redSoft,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "X",
		TextColor3 = Color.cream,
		TextSize = 18,
		Font = Enum.Font.GothamBlack,
	})
	round(close, 18)
	local closeScale = create("UIScale", close, { Scale = 1 })
	close.MouseEnter:Connect(function()
		tween(closeScale, 0.12, { Scale = 1.12 })
	end)
	close.MouseLeave:Connect(function()
		tween(closeScale, 0.12, { Scale = 1 })
	end)
	close.Activated:Connect(function()
		self:close()
	end)

	-- The strip under the title.
	local strip = create("Frame", window, {
		Name = "Strip",
		Position = UDim2.fromOffset(0, 56),
		Size = UDim2.new(1, 0, 0, 9),
		BackgroundColor3 = Color.green,
		BorderSizePixel = 0,
	})
	create("UIGradient", strip, {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color.greenDark),
			ColorSequenceKeypoint.new(0.55, Color.green),
			ColorSequenceKeypoint.new(1, Color.greenLight),
		}),
	})
	create("Frame", window, {
		Name = "StripTrim",
		Position = UDim2.fromOffset(0, 65),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color.gold,
		BorderSizePixel = 0,
	})
end

function Panel:_buildTabs(window)
	self.tabButtons = {}
	local bar = create("Frame", window, {
		Name = "Tabs",
		Position = UDim2.fromOffset(16, 78),
		Size = UDim2.new(1, -32, 0, 38),
		BackgroundTransparency = 1,
	})
	for index, tab in ipairs(TABS) do
		local button = create("TextButton", bar, {
			Name = "Tab_" .. tab.id,
			Position = UDim2.fromOffset((index - 1) * 162, 0),
			Size = UDim2.fromOffset(154, 38),
			BackgroundColor3 = Color.creamDeep,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = tab.label,
			TextColor3 = Color.muted,
			TextSize = 15,
			Font = Enum.Font.GothamBlack,
		})
		round(button, 10)
		local scale = create("UIScale", button, { Scale = 1 })
		button.MouseEnter:Connect(function()
			if self.tab ~= tab.id then
				tween(scale, 0.12, { Scale = 1.05 })
			end
		end)
		button.MouseLeave:Connect(function()
			tween(scale, 0.12, { Scale = 1 })
		end)
		button.Activated:Connect(function()
			self:setTab(tab.id)
		end)
		self.tabButtons[tab.id] = { button = button, scale = scale }
	end
end

-- Robux purchases are never granted here: the server asks Roblox who owns each pass.
function Panel:_buildPassesPage(body)
	local page = create("Frame", body, {
		Name = "Page_passes",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color.creamDeep,
		BorderSizePixel = 0,
		Visible = false,
	})
	round(page, 14)
	stroke(page, Color.edge, 1.4)
	local function line(name, text, y, height, size, color, font)
		local item = label(page, name, text, size, color, font, Enum.TextXAlignment.Center)
		item.Position = UDim2.fromOffset(30, y)
		item.Size = UDim2.new(1, -60, 0, height)
		item.TextWrapped = true
		return item
	end
	line("PassTitle", "Pases de juego", 42, 40, 28, Color.ink, Enum.Font.GothamBlack)
	line("PassText", "Desbloquean el mismo cosmético que compras con monedas, sin ventajas en el partido.",
		96, 56, 16, Color.muted,
		Enum.Font.GothamBold)
	line("PassHelp", "¿No aparece tu compra?", 178, 24, 15, Color.ink, Enum.Font.GothamBold)
	local restore = create("TextButton", page, {
		Name = "RestoreButton",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 212),
		Size = UDim2.fromOffset(300, 48),
		BackgroundColor3 = Color.green,
		BorderSizePixel = 0,
		Text = "Revisar compras",
		TextColor3 = Color.white,
		TextSize = 17,
		Font = Enum.Font.GothamBlack,
	})
	round(restore, 12)
	stroke(restore, Color.greenDark, 1.4)
	restore.Activated:Connect(function()
		if not self.remote then
			self:_say("La tienda no está disponible.", false)
			return
		end
		self:_say("Comprobando compras…", true)
		self.remote:FireServer("restore")
	end)
	self.pages.passes = { frame = page }
end

-- Play styles ("Estilos"): permanent passive traits, one worn at a time, bought once and swapped for free.
-- The server decides everything; this page only shows the player's own state (StyleState).
local STYLE_ROW_H, STYLE_GAP = 58, 5

function Panel:_buildStylesPage(body)
	local Styles = self.options.Styles
	local page = create("Frame", body, {
		Name = "Page_styles",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color.creamDeep,
		BorderSizePixel = 0,
		Visible = false,
	})
	round(page, 14)
	stroke(page, Color.edge, 1.4)
	self.pages.styles = { frame = page }
	self.styleRows = {}
	if not Styles then
		return
	end
	local head = label(page, "StylesHint",
		"Compra única · cambios gratis.", 14, Color.muted,
		Enum.Font.GothamBold)
	head.Position = UDim2.fromOffset(20, 8)
	head.Size = UDim2.new(1, -40, 0, 26)
	local scroll = create("ScrollingFrame", page, {
		Name = "StyleList",
		Position = UDim2.fromOffset(12, 38),
		Size = UDim2.new(1, -24, 1, -46),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.fromOffset(0, #Styles.List * (STYLE_ROW_H + STYLE_GAP) + 14),
	})
	for index, style in ipairs(Styles.List) do
		local tint = Color3.fromRGB(style.color[1], style.color[2], style.color[3])
		local slot = create("Frame", scroll, {
			Name = "Style_" .. style.id,
			Position = UDim2.fromOffset(10, 8 + (index - 1) * (STYLE_ROW_H + STYLE_GAP)),
			Size = UDim2.new(1, -28, 0, STYLE_ROW_H),
			BackgroundTransparency = 1,
		})
		-- The hit area sits under the card so hovering anywhere on the row is noticed.
		local hit = create("TextButton", slot, {
			Name = "Hit", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
			ZIndex = 1,
		})
		local row = create("Frame", slot, {
			Name = "Card",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color.creamLight,
			BorderSizePixel = 0,
			ZIndex = 2,
		})
		round(row, 10)
		local rowStroke = stroke(row, Color.edge, 1.2)
		local rowScale = create("UIScale", row, { Scale = 1 })
		local tile = create("Frame", row, {
			Name = "Badge",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(32, STYLE_ROW_H / 2),
			Size = UDim2.fromOffset(42, 42),
			BackgroundColor3 = tint,
			BorderSizePixel = 0,
			ZIndex = 3,
		})
		round(tile, 10)
		local tileScale = create("UIScale", tile, { Scale = 1 })
		self.options.Icons.draw(tile, style)
		local name = label(row, "Name", style.name, 18, Color.ink, Enum.Font.GothamBlack)
		name.Position = UDim2.fromOffset(66, style.id == "equilibrado" and 5 or 18)
		name.Size = UDim2.fromOffset(250, 20)
		name.ZIndex = 3
		-- Other style blurbs repeat the advantage shown at the right; only the neutral default needs a note.
		if style.id == "equilibrado" then
			local blurb = label(row, "Blurb", "Sin cambios.", 12, Color.muted, Enum.Font.GothamMedium)
			blurb.Position = UDim2.fromOffset(66, 26)
			blurb.Size = UDim2.fromOffset(250, 26)
			blurb.TextWrapped = true
			blurb.TextYAlignment = Enum.TextYAlignment.Top
			blurb.ZIndex = 3
		end
		local pro = label(row, "Pro", style.pros[1] and ("+ " .. style.pros[1]) or "",
			13, Color.greenDark, Enum.Font.GothamBold)
		pro.Position = UDim2.fromOffset(330, 6)
		pro.Size = UDim2.fromOffset(330, 22)
		pro.TextWrapped = true
		pro.ZIndex = 3
		local con = label(row, "Con", style.cons[1] and ("− " .. style.cons[1]) or "", 13, Color.redSoft,
			Enum.Font.GothamBold)
		con.Position = UDim2.fromOffset(330, 29)
		con.Size = UDim2.fromOffset(330, 22)
		con.TextWrapped = true
		con.ZIndex = 3
		local action = create("TextButton", row, {
			Name = "Action",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(140, 36),
			BackgroundColor3 = Color.green,
			BorderSizePixel = 0,
			Text = "",
			TextColor3 = Color.white,
			TextSize = 16,
			Font = Enum.Font.GothamBlack,
			AutoButtonColor = false,
			ZIndex = 4,
		})
		round(action, 10)
		local actionStroke = stroke(action, Color.greenDark, 1.4)
		local actionScale = create("UIScale", action, { Scale = 1 })
		action.Activated:Connect(function()
			self:_activateStyle(style.id)
		end)
		local entry = { row = row, action = action, actionStroke = actionStroke, stroke = rowStroke, style = style,
			over = false, overAction = false }
		-- Hovering grows the card, pops the icon and nudges the button; the button itself grows further.
		local function refreshHover()
			local hovered = entry.over or entry.overAction
			tween(rowScale, 0.16, { Scale = hovered and 1.03 or 1 }, Enum.EasingStyle.Quint)
			tween(tileScale, hovered and 0.22 or 0.14, { Scale = hovered and 1.2 or 1 },
				hovered and Enum.EasingStyle.Back or Enum.EasingStyle.Quint)
			tween(actionScale, 0.16, { Scale = entry.overAction and 1.14 or (hovered and 1.06 or 1) },
				Enum.EasingStyle.Quint)
			tween(rowStroke, 0.16, { Thickness = hovered and 2.2 or 1.2 })
			if hovered then
				rowStroke.Color = tint
			else
				self:_refreshStyles()
			end
		end
		hit.MouseEnter:Connect(function()
			entry.over = true
			refreshHover()
		end)
		hit.MouseLeave:Connect(function()
			entry.over = false
			refreshHover()
		end)
		action.MouseEnter:Connect(function()
			entry.overAction = true
			refreshHover()
		end)
		action.MouseLeave:Connect(function()
			entry.overAction = false
			refreshHover()
		end)
		self.styleRows[style.id] = entry
	end
	if self.options.styleState then
		self.options.styleState:onChanged(function()
			self:_refreshStyles()
		end)
	end
	self:_refreshStyles()
end

function Panel:_refreshStyles()
	local state = self.options.styleState
	local Styles = self.options.Styles
	if not state or not Styles or not self.styleRows then
		return
	end
	local balance = self:_balance()
	for id, entry in pairs(self.styleRows) do
		local style = entry.style
		local isOwned = Styles.isOwned(id, state.owned)
		if state.equipped == id then
			entry.action.Text = "Equipado"
			entry.action.BackgroundColor3 = Color.creamDeep
			entry.action.TextColor3 = Color.greenDark
			entry.actionStroke.Color = Color.green
			entry.action.BackgroundTransparency = 0
			entry.stroke.Color = Color.green
		elseif isOwned then
			entry.action.Text = "Equipar"
			entry.action.BackgroundColor3 = Color.blue
			entry.action.TextColor3 = Color.white
			entry.actionStroke.Color = Color3.fromRGB(40, 70, 130)
			entry.action.BackgroundTransparency = 0
			entry.stroke.Color = Color.edge
		else
			entry.action.Text = "$" .. money(self, style.price)
			entry.action.BackgroundColor3 = Color.green
			entry.action.TextColor3 = Color.white
			entry.actionStroke.Color = Color.greenDark
			entry.action.BackgroundTransparency = balance >= style.price and 0 or 0.45
			entry.stroke.Color = Color.edge
		end
	end
end

-- Left list ----------------------------------------------------------------------------------------------------------------

function Panel:_buildRow(item)
	local slot = create("Frame", self.listScroll, {
		Name = "Row_" .. item.id,
		LayoutOrder = item.order,
		Size = UDim2.new(1, 0, 0, ROW_H),
		BackgroundTransparency = 1,
	})
	local hit = create("TextButton", slot, {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 1,
	})
	local card = create("Frame", slot, {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color.cream,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	round(card, 8)
	local cardStroke = stroke(card, Color.edge, 1)
	local scale = create("UIScale", card, { Scale = 1 })

	-- Mini disc wearing the cosmetic: a few pixels, drawn by the same code as the match.
	local disc = create("Frame", card, {
		Name = "Disc",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(19, 20),
		Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = Color3.fromRGB(217, 99, 89),
		BorderSizePixel = 0,
		ZIndex = 3,
	})
	round(disc, 7)
	stroke(disc, Color3.fromRGB(45, 57, 43), 1)
	local holder = self.art.newHolder(realUI, disc, 4)
	-- This 13 px disc is a list thumbnail; omit parts that would be sub-pixel.
	-- Use the smallest supported UIScale so only pieces that fall below 0.5 screen px are culled.
    -- Draw only when this row enters the visible scroll area.
	local name = label(card, "Name", item.name, 13, Color.ink, Enum.Font.GothamBold)
	name.Position = UDim2.fromOffset(38, 0)
	name.Size = UDim2.new(1, -100, 1, 0)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.ZIndex = 3

	local tag = label(card, "Tag", "", 12, Color.muted, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
	tag.AnchorPoint = Vector2.new(1, 0.5)
	tag.Position = UDim2.new(1, -8, 0.5, 0)
	tag.Size = UDim2.fromOffset(64, 20)
	tag.ZIndex = 3

	local action = create("TextButton", card, {
		Name = "Action",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.new(0, 0, 1, -6),
		BackgroundColor3 = Color.green,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		TextColor3 = Color.white,
		TextSize = 14,
		Font = Enum.Font.GothamBlack,
		TextTransparency = 1,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 5,
	})
	round(action, 6)
	local actionStroke = stroke(action, Color.greenDark, 1.4)
	local actionScale = create("UIScale", action, { Scale = 1 })

	local row = {
		item = item, slot = slot, hit = hit, card = card, cardStroke = cardStroke, scale = scale, name = name,
		tag = tag, action = action, actionStroke = actionStroke, actionScale = actionScale, expanded = false,
		cosmeticHolder = holder, thumbnailReady = false, thumbnailQueued = false, thumbnailFailed = false,
	}
	self.rows[item.id] = row

	hit.MouseEnter:Connect(function()
		self.hoveredId = item.id
		-- The last hovered cosmetic becomes the persistent showcase selection.
		-- MouseLeave only clears the transient hover; _focusId then falls back to
		-- this selected item instead of reverting the preview to the default headband.
		self.selectedId = item.id
		self:_refreshFocus()
	end)
	hit.MouseLeave:Connect(function()
		if self.hoveredId == item.id then
			self.hoveredId = nil
			self:_refreshFocus()
		end
	end)
	-- Touch screens have no hover: tapping a row selects it, which shows its button.
	hit.Activated:Connect(function()
		self.selectedId = item.id
		self:_refreshFocus()
		task.defer(function()
			if self.opened and action.Parent and action.Visible and action.Selectable then
				GuiService.SelectedObject = action
			end
		end)
	end)
	action.MouseEnter:Connect(function()
		tween(actionScale, 0.1, { Scale = 1.07 })
	end)
	action.MouseLeave:Connect(function()
		tween(actionScale, 0.1, { Scale = 1 })
	end)
	action.Activated:Connect(function()
		self:_activate(item.id)
	end)
	return row
end

function Panel:_queueVisibleThumbnails()
	local scroll = self.listScroll
	if not self.opened or self.tab ~= "cosmetics" or not scroll then
		return
	end
	local viewport = scroll.AbsoluteSize
	if viewport.Y <= 0 then
		return
	end
	local top = scroll.AbsolutePosition.Y
	local bottom = top + viewport.Y
	self.thumbnailQueue = self.thumbnailQueue or {}
	for _, row in pairs(self.rows) do
		if not row.thumbnailReady and not row.thumbnailQueued and not row.thumbnailFailed then
			local rowTop = row.slot.AbsolutePosition.Y
			if rowTop + ROW_H >= top - ROW_H and rowTop <= bottom + ROW_H then
				row.thumbnailQueued = true
				table.insert(self.thumbnailQueue, row)
			end
		end
	end
	if self.thumbnailQueueRunning or #self.thumbnailQueue == 0 then
		return
	end
	if not (task and task.spawn) then
		for _, row in ipairs(self.thumbnailQueue) do
			local ok = pcall(self.art.apply, realUI, row.cosmeticHolder, row.item.id, 4, 0.5, 13 * 0.4)
			row.thumbnailReady, row.thumbnailFailed, row.thumbnailQueued = ok, not ok, false
		end
		table.clear(self.thumbnailQueue)
		return
	end
	self.thumbnailQueueRunning = true
	task.spawn(function()
		while #self.thumbnailQueue > 0 do
			local row = table.remove(self.thumbnailQueue, 1)
			if row then
				row.thumbnailQueued = false
				if self.opened and self.tab == "cosmetics" and not row.thumbnailReady then
					local currentTop = scroll.AbsolutePosition.Y
					local currentBottom = currentTop + scroll.AbsoluteSize.Y
					local rowTop = row.slot.AbsolutePosition.Y
					local stillVisible = rowTop + ROW_H >= currentTop - ROW_H
						and rowTop <= currentBottom + ROW_H
					if stillVisible then
						local ok = pcall(self.art.apply, realUI, row.cosmeticHolder, row.item.id, 4, 0.5, 13 * 0.4)
						row.thumbnailReady = ok
						row.thumbnailFailed = not ok
					end
				end
			end
			RunService.Heartbeat:Wait()
		end
		self.thumbnailQueueRunning = false
		if self.opened and self.tab == "cosmetics" then
			self:_queueVisibleThumbnails()
		end
	end)
end

function Panel:_buildCosmeticsPage(body)
	local page = create("Frame", body, {
		Name = "Page_cosmetics",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	self.pages.cosmetics = { frame = page }

	-- Left: compact list.
	local list = create("Frame", page, {
		Name = "List",
		Size = UDim2.new(0, LIST_W, 1, 0),
		BackgroundColor3 = Color.creamDeep,
		BorderSizePixel = 0,
	})
	round(list, 12)
	stroke(list, Color.edge, 1.4)
	self.listScroll = create("ScrollingFrame", list, {
		Name = "Scroll",
		Position = UDim2.fromOffset(4, 6),
		Size = UDim2.new(1, -8, 1, -12),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Color.edge,
		CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ClipsDescendants = true,
	})
	create("UIListLayout", self.listScroll, {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 5),
	})
	create("UIPadding", self.listScroll, {
		PaddingLeft = UDim.new(0, 9),
		PaddingRight = UDim.new(0, 11),
		PaddingTop = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 5),
	})
	for _, item in ipairs(self.catalog.Cosmetics) do
		self:_buildRow(item)
	end
	local queueThumbnails = function()
		self:_queueVisibleThumbnails()
	end
	table.insert(self.connections, self.listScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(queueThumbnails))
	table.insert(self.connections, self.listScroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(queueThumbnails))
	table.insert(self.connections, self.listScroll:GetPropertyChangedSignal("AbsolutePosition"):Connect(queueThumbnails))
	task.defer(queueThumbnails)

	-- Right: the larger playback.
	local preview = create("Frame", page, {
		Name = "Preview",
		Position = UDim2.fromOffset(LIST_W + 12, 0),
		Size = UDim2.new(1, -(LIST_W + 12), 1, 0),
		BackgroundColor3 = Color.creamLight,
		BorderSizePixel = 0,
	})
	round(preview, 12)
	stroke(preview, Color.edge, 1.4)

	self.previewName = label(preview, "ItemName", "", 20, Color.ink, Enum.Font.GothamBlack)
	self.previewName.Position = UDim2.fromOffset(14, 8)
	self.previewName.Size = UDim2.new(1, -150, 0, 26)
	self.previewBlurb = label(preview, "ItemBlurb", "", 13, Color.muted, Enum.Font.GothamMedium)
	self.previewBlurb.Position = UDim2.fromOffset(14, 32)
	self.previewBlurb.Size = UDim2.new(1, -150, 0, 18)
	self.previewPrice = create("Frame", preview, {
		Name = "PriceChip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(112, 32),
		BackgroundColor3 = Color.green,
		BorderSizePixel = 0,
	})
	round(self.previewPrice, 16)
	self.previewPriceText = label(self.previewPrice, "Price", "", 16, Color.white, Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center)
	self.previewPriceText.Size = UDim2.fromScale(1, 1)

	-- The same cosmetic for Robux: Roblox shows its own purchase window with the real price.
	self.robuxButton = create("TextButton", preview, {
		Name = "RobuxButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 52),
		Size = UDim2.fromOffset(230, 48),
		BackgroundColor3 = Color.gold,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = Color.ink,
		TextSize = 15,
		Font = Enum.Font.GothamBlack,
		Visible = false,
	})
	round(self.robuxButton, 10)
	self.robuxButton.Activated:Connect(function()
		self:_buyWithRobux(self.previewId)
	end)

	-- Stage is the actual preview viewport. Mount the renderer here directly rather than
	-- through a second centred 1:1 child frame; that keeps AbsoluteSize, clipping and the
	-- coordinates used by the renderer tied to the same physical rectangle.
	local stage = create("Frame", preview, {
		Name = "Stage",
		Position = UDim2.fromOffset(10, 104),
		Size = UDim2.new(1, -20, 1, -148),
		BackgroundColor3 = Color.grass,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	round(stage, 12)
	stroke(stage, Color.edge, 1.4)
	self.pitch = stage
-- Do not constrain the host frame to the field ratio. The renderer fits the complete
	-- 840x400 stadium into the actual available stage rectangle on every screen aspect ratio.
	-- This prevents the UI aspect constraint from reducing the host below the size used by its renderer.
	self.cover = create("Frame", self.pitch, {
		Name = "PlayFade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(82, 112, 79),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 50,
	})
	self.previewNotice = label(self.pitch, "Notice", "", 15, Color.cream, Enum.Font.GothamBold,
		Enum.TextXAlignment.Center)
	self.previewNotice.Size = UDim2.fromScale(1, 1)
	self.previewNotice.ZIndex = 60

	self.playTitle = label(preview, "PlayTitle", "", 13, Color.ink, Enum.Font.GothamBold)
	self.playTitle.AnchorPoint = Vector2.new(0, 1)
	self.playTitle.Position = UDim2.new(0, 14, 1, -10)
	self.playTitle.Size = UDim2.new(1, -150, 0, 22)
	self.dots = {}
	local plays = self.options.Plays or {}
	for index = 1, #plays do
		local dot = create("TextButton", preview, {
			Name = "PlayDot" .. index,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -14 - (#plays - index) * 17, 1, -14),
			Size = UDim2.fromOffset(11, 11),
			BackgroundColor3 = Color.ink,
			BackgroundTransparency = 0.75,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
		})
		round(dot, 6)
		dot.Activated:Connect(function()
			if self.show then
				self.show:select(index)
				self.shownPlay = nil
			end
		end)
		self.dots[index] = dot
	end
end

function Panel:_build()
	local options = self.options
	self.gui = create("ScreenGui", options.playerGui, {
		Name = "SimpleSoccerShop",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 41,
		Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	self.scrim = create("TextButton", self.gui, {
		Name = "Scrim",
		Selectable = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(20, 16, 10),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 1,
	})
	self.scrim.Activated:Connect(function()
		self:close()
	end)

	-- root only fits the window to the screen; animScale does the opening animation.
	local root = create("Frame", self.gui, {
		Name = "Fit",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
	})
	self.fitScale = create("UIScale", root, { Scale = 1 })
	self.window = create("Frame", root, {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WINDOW_W, WINDOW_H),
		BackgroundColor3 = Color.cream,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 2,
	})
	round(self.window, 18)
	stroke(self.window, Color.ink, 3)
	self.animScale = create("UIScale", self.window, { Scale = 1 })

	self.pages = {}
	self:_buildHeader(self.window)
	self:_buildTabs(self.window)
	self.body = create("Frame", self.window, {
		Name = "Body",
		Position = UDim2.fromOffset(16, 126),
		Size = UDim2.new(1, -32, 1, -142),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	})
	self:_buildCosmeticsPage(self.body)
	self:_buildStylesPage(self.body)
	self:_buildGoalFxPage(self.body)
	self:_buildPassesPage(self.body)

	self.toast = create("TextLabel", self.window, {
		Name = "Toast",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 40),
		Size = UDim2.fromOffset(380, 36),
		BackgroundColor3 = Color.ink,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = Color.cream,
		TextTransparency = 1,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		ZIndex = 20,
	})
	round(self.toast, 18)

	local function fit()
		local size = self.gui.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			self.fitScale.Scale = math.clamp(math.min(size.X / (WINDOW_W + 60), size.Y / (WINDOW_H + 60)), 0.4, 1.25)
		end
	end
	table.insert(self.connections, self.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
	fit()
end

-- State -------------------------------------------------------------------------------------------------------------------

function Panel:_balance()
	local balance = self.player:GetAttribute("SimpleSoccerMoney")
	return type(balance) == "number" and balance or 0
end

function Panel:_owned()
	return self.catalog.parseOwned(self.player:GetAttribute("SimpleSoccerOwned"))
end

function Panel:_equipped()
	local id = self.player:GetAttribute("SimpleSoccerCosmetic")
	return type(id) == "string" and id ~= "" and id or nil
end

-- Rewrites every row's labels and button from the replicated state.
function Panel:_refreshRows()
	-- State can change before the player ever opens the store. Keep the data hot without
	-- constructing 1,300+ presentation instances for a window that may never be used.
	if not self.built then return end
	self:_refreshStyles()
	local balance, owned, equipped = self:_balance(), self:_owned(), self:_equipped()
	self.moneyLabel.Text = "$" .. money(self, balance)
	for id, row in pairs(self.rows) do
		local price = row.item.price
		local isOwned = owned[id] == true
		local isEquipped = equipped == id
		if isEquipped then
			row.tag.Text = "En uso"
			row.tag.TextColor3 = Color.green
		elseif isOwned then
			row.tag.Text = "Tuyo"
			row.tag.TextColor3 = Color.blue
		else
			row.tag.Text = "$" .. money(self, price)
			row.tag.TextColor3 = balance >= price and Color.greenDark or Color.muted
		end
		if isEquipped then
			row.action.Text = "Quitar"
			row.action.BackgroundColor3 = Color.redSoft
			row.actionStroke.Color = Color3.fromRGB(130, 60, 50)
			row.action.BackgroundTransparency = 0
		elseif isOwned then
			row.action.Text = "Equipar"
			row.action.BackgroundColor3 = Color.blue
			row.actionStroke.Color = Color3.fromRGB(40, 70, 130)
			row.action.BackgroundTransparency = 0
		else
			row.action.Text = "$" .. money(self, price)
			row.action.BackgroundColor3 = Color.green
			row.actionStroke.Color = Color.greenDark
			-- Still green, just dimmed, while the player cannot afford it yet.
			row.action.BackgroundTransparency = balance >= price and 0 or 0.45
		end
	end
	self:_refreshPreviewInfo()
end

function Panel:_focusId()
	return self.hoveredId or self.selectedId
end

function Panel:_refreshPreviewInfo()
	local id = self:_focusId() or self.previewId
	local item = id and self.catalog.get(id)
	if not item then
		self.robuxButton.Visible = false
		return
	end
	local pass = self.catalog.passFor(id)
	self.robuxButton.Visible = pass ~= nil and self:_owned()[id] ~= true
	if pass then
		self.robuxButton.Text = "Comprar con Robux · " .. pass.robux
	end
	self.previewName.Text = item.name
	self.previewBlurb.Text = item.blurb
	local owned, equipped = self:_owned(), self:_equipped()
	if equipped == id then
		self.previewPriceText.Text = "En uso"
		self.previewPrice.BackgroundColor3 = Color.greenDark
	elseif owned[id] then
		self.previewPriceText.Text = "Tuyo"
		self.previewPrice.BackgroundColor3 = Color.blue
	else
		self.previewPriceText.Text = "$" .. money(self, item.price)
		self.previewPrice.BackgroundColor3 = Color.green
	end
end

-- Only one row is expanded: the hovered one, or the selected one while nothing is hovered.
function Panel:_refreshFocus()
	local focus = self:_focusId()
	for id, row in pairs(self.rows) do
		local expand = id == focus
		if row.expanded ~= expand then
			row.expanded = expand
			row.slot.ZIndex = expand and 5 or 1
			tween(row.scale, 0.2, { Scale = expand and 1.07 or 1 }, Enum.EasingStyle.Back)
			tween(row.card, 0.16, { BackgroundColor3 = expand and Color.creamLight or Color.cream })
			tween(row.cardStroke, 0.16, { Color = expand and Color.green or Color.edge })
			if expand then
				row.action.Visible = true
				row.action.Size = UDim2.new(0, 0, 1, -6)
				tween(row.action, 0.22, { Size = UDim2.new(0, 78, 1, -6), TextTransparency = 0 }, Enum.EasingStyle.Quint)
				-- Make room so the name never runs under the price button.
				tween(row.name, 0.22, { Size = UDim2.new(1, -124, 1, 0) }, Enum.EasingStyle.Quint)
				tween(row.tag, 0.12, { TextTransparency = 1 })
			else
				tween(row.tag, 0.18, { TextTransparency = 0 })
				tween(row.name, 0.16, { Size = UDim2.new(1, -100, 1, 0) })
				local closing = tween(row.action, 0.16, { Size = UDim2.new(0, 0, 1, -6), TextTransparency = 1 })
				closing.Completed:Connect(function()
					if not row.expanded then
						row.action.Visible = false
					end
				end)
			end
		end
	end
	if focus ~= self.previewId then
		self.previewId = focus
		self.popPending = true
	end
	self:_refreshPreviewInfo()
end

-- Requests -----------------------------------------------------------------------------------------------------------

function Panel:_say(message, good)
	-- Startup purchase synchronization can reply before the lazily built shop exists.
	-- The replicated wallet/ownership state is independent of this optional visual notice.
	if not self.opened or not self.toast or not self.toast.Parent then
		return
	end
	self.toastToken += 1
	local token = self.toastToken
	self.toast.Text = message
	self.toast.BackgroundColor3 = good and Color.greenDark or Color.ink
	self.toast.Position = UDim2.new(0.5, 0, 1, 40)
	tween(self.toast, 0.28, {
		Position = UDim2.new(0.5, 0, 1, -16),
		BackgroundTransparency = 0.04,
		TextTransparency = 0,
	}, Enum.EasingStyle.Back)
	task.delay(2.3, function()
		if self.toastToken == token then
			tween(self.toast, 0.25, {
				Position = UDim2.new(0.5, 0, 1, 40),
				BackgroundTransparency = 1,
				TextTransparency = 1,
			})
		end
	end)
end

local function shake(object)
	local origin = object.Position
	task.spawn(function()
		for _, dx in ipairs({ 5, -5, 3, -3, 0 }) do
			local step = tween(object, 0.045, {
				Position = UDim2.new(origin.X.Scale, origin.X.Offset + dx, origin.Y.Scale, origin.Y.Offset),
			})
			step.Completed:Wait()
		end
	end)
end

-- What the button of a row does depends on ownership: buy, equip or unequip.
function Panel:_activate(id)
	local item = self.catalog.get(id)
	local row = self.rows[id]
	if not item or not row then
		return
	end
	local owned, equipped = self:_owned(), self:_equipped()
	if not self.remote then
		self:_say("La tienda no está disponible.", false)
		return
	end
	if self.pending and os.clock() - self.pending < 1.5 then
		return
	end
	if equipped == id then
		self.pending = os.clock()
		self.remote:FireServer("equip", "")
	elseif owned[id] then
		self.pending = os.clock()
		self.remote:FireServer("equip", id)
	else
		local balance = self:_balance()
		if balance < item.price then
			shake(row.action)
			self:_say("Te faltan $" .. money(self, item.price - balance), false)
			return
		end
		self.pending = os.clock()
		self.remote:FireServer("buy", id)
	end
end

function Panel:_buyWithRobux(id)
	local pass = id and self.catalog.passFor(id)
	if not pass or self:_owned()[id] then
		return
	end
	local ok = pcall(function()
		game:GetService("MarketplaceService"):PromptGamePassPurchase(self.player, pass.id)
	end)
	if not ok then
		self:_say("No se pudo abrir la compra.", false)
	end
end

function Panel:_activateStyle(id)
	local state = self.options.styleState
	local Styles = self.options.Styles
	local entry = self.styleRows and self.styleRows[id]
	if not state or not Styles or not entry then
		return
	end
	if not self.remote then
		self:_say("La tienda no está disponible.", false)
		return
	end
	if state.equipped == id or (self.pending and os.clock() - self.pending < 1.5) then
		return
	end
	if Styles.isOwned(id, state.owned) then
		self.pending = os.clock()
		self.remote:FireServer("equipstyle", id)
		return
	end
	local balance = self:_balance()
	if balance < entry.style.price then
		shake(entry.action)
		self:_say("Te faltan $" .. money(self, entry.style.price - balance), false)
		return
	end
	self.pending = os.clock()
	self.remote:FireServer("buystyle", id)
end

-- Goal effects -------------------------------------------------------------------------------------------------------------
-- Every effect with its rarity and odds, a loop of the selected one, and the button that opens a random card.
local FX_ROW_H, FX_GAP, FX_PANEL_W = 44, 6, 272

local function fxColor(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

function Panel:_cards()
	local getCards = self.options.getCards
	return getCards and getCards() or nil
end

function Panel:_buildGoalFxPage(body)
	local page = create("Frame", body, {
		Name = "Page_goalfx",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color.creamDeep,
		BorderSizePixel = 0,
		Visible = false,
	})
	round(page, 14)
	stroke(page, Color.edge, 1.4)
	self.pages.goalfx = { frame = page }
	local cards = self:_cards()
	local ok, GoalCards = pcall(function()
		return require(script.Parent:WaitForChild("GoalCards"))
	end)
	if not cards or not ok then
		local note = label(page, "Unavailable", "Los efectos de gol no están disponibles ahora.", 16, Color.muted,
			Enum.Font.GothamBold, Enum.TextXAlignment.Center)
		note.Size = UDim2.fromScale(1, 1)
		return
	end
	local fx = { rows = {}, selected = "", cards = cards, Cards = GoalCards }
	self.fx = fx
	local entries = { { id = "", name = "Clásico" } }
	for _, effect in ipairs(GoalCards.Effects) do
		table.insert(entries, effect)
	end
	local scroll = create("ScrollingFrame", page, {
		Name = "EffectList",
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.new(1, -(FX_PANEL_W + 36), 1, -24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.fromOffset(0, #entries * (FX_ROW_H + FX_GAP)),
	})
	for index, entry in ipairs(entries) do
		local row = create("TextButton", scroll, {
			Name = "Effect_" .. (entry.id == "" and "classic" or entry.id),
			Position = UDim2.fromOffset(0, (index - 1) * (FX_ROW_H + FX_GAP)),
			Size = UDim2.new(1, -10, 0, FX_ROW_H),
			BackgroundColor3 = Color.creamLight,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
		})
		round(row, 10)
		local rowStroke = stroke(row, Color.edge, 1.2)
		local rarity = entry.rarity and GoalCards.Rarities[entry.rarity]
		local dot = create("Frame", row, {
			Name = "Dot", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(22, FX_ROW_H / 2),
			Size = UDim2.fromOffset(14, 14), BackgroundColor3 = rarity and fxColor(rarity.color) or Color.muted,
			BorderSizePixel = 0,
		})
		round(dot, 7)
		local name = label(row, "Name", entry.name, 17, Color.ink, Enum.Font.GothamBlack)
		name.Position = UDim2.fromOffset(42, 0)
		name.Size = UDim2.fromOffset(190, FX_ROW_H)
		local sub = label(row, "Detail", "", 13, Color.muted, Enum.Font.GothamBold)
		sub.Position = UDim2.fromOffset(236, 0)
		sub.Size = UDim2.fromOffset(120, FX_ROW_H)
		local action = create("TextButton", row, {
			Name = "Action", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(104, 30), BackgroundColor3 = Color.blue, BorderSizePixel = 0, Text = "",
			TextColor3 = Color.white, TextSize = 14, Font = Enum.Font.GothamBlack, AutoButtonColor = false,
		})
		round(action, 9)
		row.Activated:Connect(function()
			self:_selectFx(entry.id)
		end)
		action.Activated:Connect(function()
			local state = cards:state()
			if state and (entry.id == "" or state.owned[entry.id]) and state.equipped ~= entry.id then
				cards:equip(entry.id)
			end
			self:_selectFx(entry.id)
		end)
		fx.rows[entry.id] = { entry = entry, row = row, stroke = rowStroke, sub = sub, action = action }
	end

	local side = create("Frame", page, {
		Name = "Side", Position = UDim2.new(1, -(FX_PANEL_W + 12), 0, 12), Size = UDim2.new(0, FX_PANEL_W, 1, -24),
		BackgroundTransparency = 1,
	})
	fx.stage = create("Frame", side, {
		Name = "Stage", Size = UDim2.fromOffset(FX_PANEL_W, 200), BackgroundColor3 = Color3.fromRGB(46, 84, 58),
		BorderSizePixel = 0, ClipsDescendants = true,
	})
	round(fx.stage, 12)
	stroke(fx.stage, Color.edge, 1.4)
	fx.title = label(side, "EffectTitle", "", 20, Color.ink, Enum.Font.GothamBlack)
	fx.title.Position = UDim2.fromOffset(2, 208)
	fx.title.Size = UDim2.fromOffset(FX_PANEL_W, 26)
	fx.info = label(side, "EffectInfo", "", 13, Color.muted, Enum.Font.GothamBold)
	fx.info.Position = UDim2.fromOffset(2, 234)
	fx.info.Size = UDim2.fromOffset(FX_PANEL_W, 20)
	fx.buy = create("TextButton", side, {
		Name = "BuyCard", Position = UDim2.fromOffset(0, 268), Size = UDim2.fromOffset(FX_PANEL_W, 46),
		BackgroundColor3 = Color.green, BorderSizePixel = 0, Text = "", TextColor3 = Color.white, TextSize = 17,
		Font = Enum.Font.GothamBlack, AutoButtonColor = false,
	})
	round(fx.buy, 12)
	fx.buyStroke = stroke(fx.buy, Color.greenDark, 1.6)
	fx.buy.Activated:Connect(function()
		self:_buyCard()
	end)
	fx.odds = label(side, "Odds", string.format("Sorteo en el servidor, sin repetidos: %d %% común, %d %% raro, %d %% épico, %d %% mítico (se reparte entre lo que te falta).",
		GoalCards.Rarities.common.weight, GoalCards.Rarities.rare.weight, GoalCards.Rarities.epic.weight,
		GoalCards.Rarities.mythic.weight), 12, Color.muted,
		Enum.Font.GothamMedium)
	fx.odds.Position = UDim2.fromOffset(2, 322)
	fx.odds.Size = UDim2.fromOffset(FX_PANEL_W, 44)
	fx.odds.TextWrapped = true
	fx.odds.TextYAlignment = Enum.TextYAlignment.Top
	fx.progress = label(side, "Progress", "", 13, Color.greenDark, Enum.Font.GothamBold)
	fx.progress.Position = UDim2.fromOffset(2, 372)
	fx.progress.Size = UDim2.fromOffset(FX_PANEL_W, 18)
	local track = create("Frame", side, { Name = "Track", Position = UDim2.fromOffset(2, 394),
		Size = UDim2.fromOffset(FX_PANEL_W - 4, 6), BackgroundColor3 = Color.edge, BorderSizePixel = 0 })
	round(track, 3)
	fx.fill = create("Frame", track, { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color.green,
		BorderSizePixel = 0 })
	round(fx.fill, 3)
	cards:onChanged(function()
		self:_refreshGoalFx()
	end)
	table.insert(self.connections, self.player:GetAttributeChangedSignal("SimpleSoccerMoney"):Connect(function()
		self:_refreshGoalFx()
	end))
	local state = cards:state()
	fx.selected = state and state.equipped or ""
	self:_refreshGoalFx()
end

function Panel:_selectFx(id)
	local fx = self.fx
	if not fx or fx.selected == id and fx.preview then
		return
	end
	fx.selected = id
	self:_refreshGoalFx()
	self:_startFxPreview()
end

function Panel:_buyCard()
	local fx = self.fx
	local state = fx and fx.cards:state()
	if not state then
		return
	end
	local price = fx.Cards.Price
	if next(fx.Cards.odds(state.owned)) == nil or state.unseen ~= "" then
		return
	end
	local balance = self:_balance()
	if balance < price then
		shake(fx.buy)
		self:_say("Te faltan $" .. money(self, price - balance), false)
		return
	end
	if self.pending and os.clock() - self.pending < 1.5 then
		return
	end
	self.pending = os.clock()
	fx.cards:buy()
end

function Panel:_refreshGoalFx()
	local fx = self.fx
	local state = fx and fx.cards:state()
	if not state then
		return
	end
	local Cards = fx.Cards
	local odds = Cards.odds(state.owned)
	for id, item in pairs(fx.rows) do
		local owned = id == "" or state.owned[id]
		local worn = state.equipped == id
		item.stroke.Color = fx.selected == id and Color.green or Color.edge
		item.stroke.Thickness = fx.selected == id and 2.2 or 1.2
		if id == "" then
			item.sub.Text = "Siempre tuyo"
		elseif owned then
			item.sub.Text = Cards.Rarities[item.entry.rarity].name .. " · tuyo"
		else
			item.sub.Text = string.format("%s · %s %%", Cards.Rarities[item.entry.rarity].name,
				tostring(math.floor((odds[id] or 0) * 1000 + 0.5) / 10))
		end
		if worn then
			item.action.Text, item.action.BackgroundColor3, item.action.TextColor3 = "En uso", Color.creamDeep, Color.greenDark
			item.action.BackgroundTransparency = 0
		elseif owned then
			item.action.Text, item.action.BackgroundColor3, item.action.TextColor3 = "Equipar", Color.blue, Color.white
			item.action.BackgroundTransparency = 0
		else
			item.action.Text, item.action.BackgroundColor3, item.action.TextColor3 = "Sin conseguir", Color.edge, Color.muted
			item.action.BackgroundTransparency = 0.3
		end
	end
	local selected = fx.rows[fx.selected]
	if selected then
		fx.title.Text = selected.entry.name
		local rarity = selected.entry.rarity and Cards.Rarities[selected.entry.rarity]
		fx.info.Text = rarity and rarity.name or "El de siempre"
		fx.info.TextColor3 = rarity and fxColor(rarity.color) or Color.muted
		if rarity then
			fx.info.TextColor3 = Color3.fromRGB(math.floor(rarity.color[1] * 0.7), math.floor(rarity.color[2] * 0.7),
				math.floor(rarity.color[3] * 0.7))
		end
	end
	local complete = next(odds) == nil
	local balance = self:_balance()
	if complete then
		fx.buy.Text, fx.buy.BackgroundTransparency = "Colección completa", 0.4
	elseif state.unseen ~= "" then
		fx.buy.Text, fx.buy.BackgroundTransparency = "Abre tu carta pendiente", 0.4
	elseif balance < Cards.Price then
		fx.buy.Text, fx.buy.BackgroundTransparency = "Abrir carta · te faltan $" .. money(self, Cards.Price - balance), 0.4
	else
		fx.buy.Text, fx.buy.BackgroundTransparency = "Abrir carta · $" .. money(self, Cards.Price), 0
	end
	fx.progress.Text = complete and "" or string.format("Carta gratis cada %d partidas completas: %d/%d",
		Cards.MatchesPerCard, state.progress, Cards.MatchesPerCard)
	tween(fx.fill, 0.4, { Size = UDim2.fromScale(complete and 0 or state.progress / Cards.MatchesPerCard, 1) })
end

function Panel:_stopFxPreview()
	local fx = self.fx
	if fx and fx.preview then
		fx.preview:stop()
		fx.preview = nil
	end
end

function Panel:_startFxPreview()
	local fx = self.fx
	if not fx then
		return
	end
	self:_stopFxPreview()
	if self.opened and self.tab == "goalfx" then
		fx.preview = fx.cards.preview(fx.stage, fx.selected, FX_PANEL_W, 200, 0.85)
	end
end

local REASONS = {
	unverified = "La compra todavía no se ha confirmado.",
	["too-fast"] = "Espera un momento.",
	funds = "No tienes suficiente dinero.",
	owned = "Ya lo tienes.",
	loading = "Tu perfil todavía se está cargando.",
	notowned = "Primero necesitas comprarlo.",
	unknown = "Ese artículo no existe.",
}

function Panel:_onReply(kind, id, ok, reason)
	self.pending = nil
	local item = type(id) == "string" and self.catalog.get(id) or nil
	if not ok then
		self:_say(REASONS[reason] or "Algo salió mal. Prueba otra vez.", false)
		return
	end
	if kind == "restore" then
		local count = tonumber(reason) or 0
		self:_say(count > 0 and ("Se recuperaron " .. count .. " compras") or "Tus compras están al día.", true)
	elseif kind == "pass" and item then
		self:_say("¡Comprado! " .. item.name .. " equipado", true)
		self.popPending = true
	elseif kind == "buy" and item then
		self:_say("¡Comprado! " .. item.name .. " equipado", true)
		local row = self.rows[id]
		if row then
			tween(row.scale, 0.12, { Scale = 1.14 })
			task.delay(0.12, function()
				tween(row.scale, 0.3, { Scale = row.expanded and 1.07 or 1 }, Enum.EasingStyle.Back)
			end)
		end
		self.popPending = true
	elseif kind == "buystyle" and self.options.Styles then
		local style = self.options.Styles.get(id)
		self:_say("¡Comprado! Estilo " .. (style and style.name or "") .. " equipado", true)
	elseif kind == "equipstyle" and self.options.Styles then
		local style = self.options.Styles.get(id)
		self:_say("Estilo: " .. (style and style.name or ""), true)
	elseif kind == "equip" then
		self:_say(item and ("Equipado: " .. item.name) or "Cosmético quitado", true)
	end
end

-- Playback -----------------------------------------------------------------------------------------------------------

function Panel:_ensurePreview()
	if self.show or self.previewFailed then
		return
	end
	local options = self.options
	local built, failure = pcall(function()
		-- The match never needs the showcase simulation. Load its sealed physics and playbook
		-- only when the player actually opens the Cosmetics tab.
		if not self.previewDependenciesLoaded then
			local loader = options.loadPreviewDependencies
			assert(type(loader) == "function", "shop preview dependency loader is missing")
			local dependencies = loader()
			assert(type(dependencies) == "table", "shop preview dependencies did not load")
			options.Preview = dependencies.Preview
			options.Plays = dependencies.Plays
			options.physics = dependencies.physics
			options.ballSoundGate = dependencies.ballSoundGate
			self.previewDependenciesLoaded = true
		end
		assert(options.Preview and options.Plays and options.physics and options.ballSoundGate,
			"shop preview dependencies are incomplete")
		local sealed = options.physics
		self.show = options.Preview.newShow(sealed.Core, sealed.Profile, sealed.Reference, options.Plays,
			options.ballSoundGate)
		local drawn, sealedScene = pcall(options.sceneApi.build, sealed.Profile, sealed.Reference)
		self.renderer = options.Renderer.new(options.playerGui, drawn and sealedScene or options.scene, nil,
			options.sceneApi, self.pitch)
		self.renderer.fitWholePitch = true
		self.renderer.fitPadding = 0.94 -- 3% inset on each edge; fit to the real stage viewport.
	end)
	if not built then
		self.show = nil
		self.previewFailed = true
		self.previewNotice.Text = "Vista previa no disponible"
		warn("Simple Soccer shop preview failed: " .. tostring(failure))
	end
end

function Panel:_stepPreview(dt)
	if not self.show or not self.renderer then
		return
	end
	local pose, info = self.show:advance(dt)
	-- You are the first disc of the attacking side, so the cosmetic is on the player who runs the move.
	local you = info.team == "blue" and 5 or 1
	local cosmetic = self.previewId
	for slot, actor in pairs(pose.players) do
		local mine = slot == you
		actor.isYou = mine
		actor.cosmetic = mine and cosmetic or nil
	end
	self.renderer:render(pose, { x = 0, y = 0 })
	self.cover.BackgroundTransparency = 1 - info.cover
	if self.popPending then
		self.popPending = false
		pcall(self.renderer.popCosmetic, self.renderer, you)
	end
	if self.shownPlay ~= info.index then
		self.shownPlay = info.index
		self.playTitle.Text = "Jugada " .. info.index .. "/" .. info.count .. " · " .. info.title
		for index, dot in ipairs(self.dots) do
			dot.BackgroundTransparency = index == info.index and 0.05 or 0.75
		end
	end
end

function Panel:_startLoop()
	if self.loop then
		return
	end
	self.loop = RunService.RenderStepped:Connect(function(dt)
		if self.running and self.tab == "cosmetics" then
			local ok, failure = pcall(self._stepPreview, self, dt)
			if not ok then
				self.previewFailed = true
				self.previewNotice.Text = "Vista previa no disponible"
				warn("Simple Soccer shop preview failed: " .. tostring(failure))
				self:_stopLoop()
			end
		end
	end)
end

function Panel:_stopLoop()
	if self.loop then
		self.loop:Disconnect()
		self.loop = nil
	end
end

function Panel:_stopTabPulses()
	for _, entry in pairs(self.pages or {}) do
		if entry.pulseTween then
			entry.pulseTween:Cancel()
			entry.pulseTween = nil
		end
		if entry.pulse then
			entry.pulse.Scale = 1
		end
	end
end

-- Tabs and window ------------------------------------------------------------------------------------------------

function Panel:setTab(id, instant)
	if self.tab == id and not instant then
		return
	end
	local previousIndex, nextIndex
	for index, tab in ipairs(TABS) do
		if tab.id == self.tab then
			previousIndex = index
		end
		if tab.id == id then
			nextIndex = index
		end
	end
	self.tab = id
	for tabId, entry in pairs(self.tabButtons) do
		local selected = tabId == id
		tween(entry.button, 0.2, {
			BackgroundColor3 = selected and Color.green or Color.creamDeep,
			TextColor3 = selected and Color.cream or Color.muted,
		})
		tween(entry.scale, 0.2, { Scale = 1 })
	end
	local direction = (nextIndex or 1) >= (previousIndex or 1) and 1 or -1
	for pageId, entry in pairs(self.pages) do
		if pageId == id then
			entry.frame.Visible = true
			if not instant then
				entry.frame.Position = UDim2.fromOffset(46 * direction, 0)
				tween(entry.frame, 0.34, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Quint)
			end
			if entry.pulseTween then
				entry.pulseTween:Cancel()
				entry.pulseTween = nil
			end
			if entry.pulse then
				entry.pulse.Scale = 1
				entry.pulseTween = TweenService:Create(entry.pulse,
					TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.05 })
				entry.pulseTween:Play()
			end
		else
			entry.frame.Visible = false
			if entry.pulseTween then
				entry.pulseTween:Cancel()
				entry.pulseTween = nil
				entry.pulse.Scale = 1
			end
		end
	end
	self:_startFxPreview()
	if self.opened and self.running then
		if id == "cosmetics" then
			self:_ensurePreview()
			if self.show and type(self.show.prepareAll) == "function" then
				self.show:prepareAll()
			end
			if not self.previewFailed then self:_startLoop() end
			self:_queueVisibleThumbnails()
		else
			self:_stopLoop()
			if self.show and type(self.show.cancelPreparation) == "function" then
				self.show:cancelPreparation()
			end
		end
	end
end

-- The server creates the Shop RemoteEvent while it boots, so the client may attach it a little later.
function Panel:setRemote(remote)
	if self.remote == remote then
		return
	end
	self.remote = remote
	table.insert(self.connections, remote.OnClientEvent:Connect(function(kind, id, ok, reason)
		self:_onReply(kind, id, ok, reason)
	end))
end

function Panel:onToggle(listener)
	table.insert(self.listeners, listener)
end

function Panel:isOpen()
	return self.opened == true
end

function Panel:open()
	if self.opened then
		return
	end
	if not self.built then
		local ok, failure = pcall(self._build, self)
		if not ok then
			if self.gui then
				self.gui:Destroy()
				self.gui = nil
			end
			warn("Simple Soccer shop UI failed to build: " .. tostring(failure))
			return false
		end
		self.built = true
	end
	self.opened = true
	UiFeedback.play("panelOpen")
	self.running = true
	self.gui.Enabled = true
	if not self.selectedId then
		self.selectedId = self:_equipped() or self.catalog.Cosmetics[1].id
	end
	self:_refreshRows()
	self:_refreshFocus()
	self:setTab(self.tab or "cosmetics", true)
	self.scrim.BackgroundTransparency = 1
	self.animScale.Scale = 0.94
	self.window.Position = UDim2.new(0.5, 0, 0.5, 18)
	tween(self.scrim, 0.24, { BackgroundTransparency = 0.45 }, Enum.EasingStyle.Quint)
	tween(self.animScale, 0.32, { Scale = 1 }, Enum.EasingStyle.Quint)
	tween(self.window, 0.32, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint)
	for _, listener in ipairs(self.listeners) do
		task.spawn(listener, true)
	end
end

function Panel:close()
	if not self.opened then
		return
	end
	self.opened = false
	UiFeedback.play("panelClose")
	self:_stopTabPulses()
	self:_stopFxPreview()
	self.hoveredId = nil
	if self.show and type(self.show.cancelPreparation) == "function" then
		self.show:cancelPreparation()
	end
	tween(self.scrim, 0.2, { BackgroundTransparency = 1 })
	tween(self.animScale, 0.18, { Scale = 0.96 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	tween(self.window, 0.2, { Position = UDim2.new(0.5, 0, 0.5, 18) }, Enum.EasingStyle.Quad,
		Enum.EasingDirection.In)
	task.delay(0.22, function()
		if not self.opened then
			self.running = false
			self.gui.Enabled = false
			self:_stopLoop()
		end
	end)
	for _, listener in ipairs(self.listeners) do
		task.spawn(listener, false)
	end
end

function Panel:toggle()
	if self.opened then
		self:close()
	else
		self:open()
	end
end

function Panel:destroy()
	self:_stopLoop()
	self:_stopTabPulses()
	if self.show and type(self.show.cancelPreparation) == "function" then
		self.show:cancelPreparation()
	end
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	table.clear(self.connections)
	if self.renderer then
		self.renderer:destroy()
		self.renderer = nil
	end
	if self.gui then
		self.gui:Destroy()
		self.gui = nil
	end
end

-- options: player, playerGui, remote (RemoteEvent "Shop"), Catalog, Art, and for the playback:
-- Preview, Plays, physics, Renderer, sceneApi, scene, ballSoundGate.
function Panel.new(options)
	local self = setmetatable({
		options = options,
		keyName = options.keyName,
		keyLabel = options.keyLabel,
		player = options.player,
		catalog = options.Catalog,
		art = options.Art,
		remote = options.remote,
		buttons = {},
		listeners = {},
		connections = {},
		rows = {},
		tab = "cosmetics",
		opened = false,
		running = false,
		built = false,
		toastToken = 0,
	}, Panel)

	local player = self.player
	for _, attribute in ipairs({ "SimpleSoccerMoney", "SimpleSoccerOwned", "SimpleSoccerCosmetic" }) do
		table.insert(self.connections, player:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshRows()
		end))
	end
	if options.remote then
		self:setRemote(options.remote)
	end
	-- Z toggles the shop on keyboards, only where a shop button is on screen (never mid-match).
	table.insert(self.connections, UserInputService.InputBegan:Connect(function(input, processed)
		local keyName = self.keyName and self.keyName() or "Z"
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode.Name ~= keyName
			or UserInputService:GetFocusedTextBox() then
			return
		end
		if self.opened or self:isAvailable() then
			self:toggle()
		end
	end))
	self:_refreshRows()
	return self
end

return Panel
