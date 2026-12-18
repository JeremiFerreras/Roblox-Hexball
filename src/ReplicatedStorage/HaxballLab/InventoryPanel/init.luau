-- Inventario: lo que tienes, en dos categorías (efectos de gol y cosméticos). Cuero marrón de mochila.
-- Solo pide y dibuja: ni el equipar ni la propiedad se deciden aquí, los valida el servidor.
local TweenService = game:GetService("TweenService")
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))
local GoalCards = require(script.Parent:WaitForChild("GoalCards"))

local Panel = {}
Panel.__index = Panel

-- Paleta de mochila: cuero marrón, costuras beige y herrajes de latón.
local WHITE = Color3.fromRGB(255, 255, 255)
local LEATHER_DARK = Color3.fromRGB(50, 33, 22)
local SADDLE = Color3.fromRGB(150, 104, 62)
local STITCH = Color3.fromRGB(226, 196, 150)
local TILE = Color3.fromRGB(96, 66, 45)
local TILE_SELECTED = Color3.fromRGB(122, 86, 57)
local LINE = Color3.fromRGB(128, 90, 60)
local TEXT = Color3.fromRGB(248, 236, 214)
local MUTED = Color3.fromRGB(204, 176, 142)
local BRASS = Color3.fromRGB(226, 170, 78)
local BRASS_TEXT = Color3.fromRGB(52, 33, 20)
local GREEN = Color3.fromRGB(150, 216, 140)
local BLUE = Color3.fromRGB(58, 110, 200)
local STAGE = Color3.fromRGB(46, 84, 58)

local WINDOW_W, WINDOW_H = 780, 500
local ROW_H, ROW_GAP = 56, 6
local SIDE_W = 282

local TABS = {
	{ id = "goalfx", label = "Efectos de gol" },
	{ id = "cosmetics", label = "Cosméticos" },
}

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

local function create(className, parent, properties)
	local item = Instance.new(className)
	for key, value in pairs(properties) do
		item[key] = value
	end
	if (item:IsA("GuiButton") or item:IsA("TextBox")) and properties.Selectable == nil then
		item.Selectable = true
	end
	item.Parent = parent
	return item
end

local function round(item, radius)
	create("UICorner", item, { CornerRadius = UDim.new(0, radius) })
	return item
end

local function stroke(item, color, thickness)
	return create("UIStroke", item, { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function label(parent, name, text, size, color, font, align)
	return create("TextLabel", parent, { Name = name, Text = text, BackgroundTransparency = 1, TextSize = size,
		TextColor3 = color, Font = font or Enum.Font.GothamBold, TextXAlignment = align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center })
end

local function tween(item, seconds, goal, style)
	TweenService:Create(item, TweenInfo.new(seconds, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out), goal):Play()
end

local function rgb(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- A round disc with a cosmetic drawn on top, like the one worn on the pitch.
local function disc(parent, size, id, Art)
	local item = create("Frame", parent, { Name = "Disc", AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(size, size), BackgroundColor3 = BLUE, BorderSizePixel = 0 })
	round(item, size / 2)
	stroke(item, WHITE, math.max(1.5, size / 28))
	if Art and id then
		local holder = Art.newHolder(realUI, item, 3)
		Art.apply(realUI, holder, id, 4)
	end
	return item
end

-- options: player, playerGui, cards (GoalCardPanel or nil), Catalog (ShopCatalog), Art (CosmeticArt),
-- remote (function that returns the Shop RemoteEvent, which the server creates a little late).
function Panel.new(options)
	local self = setmetatable({
		options = options,
		player = options.player,
		cards = options.cards,
		tab = "goalfx",
		selected = {},
		connections = {},
		opened = false,
		built = false,
	}, Panel)
	if self.cards then
		self.cards:onChanged(function()
			self:_render()
		end)
	end
	for _, attribute in ipairs({ "SimpleSoccerOwned", "SimpleSoccerCosmetic" }) do
		table.insert(self.connections, self.player:GetAttributeChangedSignal(attribute):Connect(function()
			self:_render()
		end))
	end
	return self
end

function Panel:isOpen()
	return self.opened
end

function Panel:_build()
	local gui = create("ScreenGui", self.options.playerGui, { Name = "SimpleSoccerInventory", ResetOnSpawn = false,
		IgnoreGuiInset = true, DisplayOrder = 42, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
	self.gui = gui
	self.scrim = create("TextButton", gui, { Name = "Scrim", Selectable = false, Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 12, 16), BackgroundTransparency = 1, BorderSizePixel = 0,
		AutoButtonColor = false, Text = "", ZIndex = 1 })
	self.scrim.Activated:Connect(function()
		self:close()
	end)
	local fit = create("Frame", gui, { Name = "Fit", AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2 })
	self.fitScale = create("UIScale", fit, { Scale = 1 })
	local window = create("Frame", fit, { Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundColor3 = WHITE, -- el degradado multiplica este color: blanco deja los marrones tal cual
		BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 2 })
	round(window, 18)
	stroke(window, SADDLE, 3)
	-- Cuero con un poco más de luz arriba, y una costura que lo rodea.
	create("UIGradient", window, { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(96, 66, 44), Color3.fromRGB(64, 43, 29)) })
	local stitching = create("Frame", window, { Name = "Stitching", Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 1, -16), BackgroundTransparency = 1, BorderSizePixel = 0 })
	round(stitching, 12)
	create("UIStroke", stitching, { Color = STITCH, Thickness = 1, Transparency = 0.55, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
	self.window = window
	self.animScale = create("UIScale", window, { Scale = 1 })

	local icon = UiIcons.make(window, "backpack", 40, STITCH, BRASS)
	icon.Position = UDim2.fromOffset(44, 40)
	local title = label(window, "Title", "Inventario", 26, TEXT, Enum.Font.GothamBold)
	title.Position = UDim2.fromOffset(74, 18)
	title.Size = UDim2.fromOffset(300, 44)
	local close = create("TextButton", window, { Name = "Close", AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -20, 0, 20), Size = UDim2.fromOffset(38, 38), BackgroundColor3 = LEATHER_DARK, BorderSizePixel = 0,
		Text = "X", TextColor3 = TEXT, TextSize = 16, Font = Enum.Font.GothamBold, AutoButtonColor = true })
	round(close, 10)
	close.Activated:Connect(function()
		self:close()
	end)

	self.tabButtons = {}
	for index, tab in ipairs(TABS) do
		local button = create("TextButton", window, { Name = "Tab_" .. tab.id,
			Position = UDim2.fromOffset(24 + (index - 1) * 196, 76), Size = UDim2.fromOffset(188, 38),
			BackgroundColor3 = TILE, BorderSizePixel = 0, Text = tab.label, TextColor3 = MUTED, TextSize = 15,
			Font = Enum.Font.GothamBold, AutoButtonColor = false })
		round(button, 19)
		button.Activated:Connect(function()
			self:setTab(tab.id)
		end)
		self.tabButtons[tab.id] = button
	end

	self.list = create("ScrollingFrame", window, { Name = "List", Position = UDim2.fromOffset(24, 128),
		Size = UDim2.fromOffset(WINDOW_W - SIDE_W - 72, WINDOW_H - 152), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 4, CanvasSize = UDim2.fromOffset(0, 0) })
	local side = create("Frame", window, { Name = "Side", Position = UDim2.new(1, -(SIDE_W + 24), 0, 128),
		Size = UDim2.fromOffset(SIDE_W, WINDOW_H - 152), BackgroundTransparency = 1 })
	self.stage = create("Frame", side, { Name = "Stage", Size = UDim2.fromOffset(SIDE_W, 210), BackgroundColor3 = STAGE,
		BorderSizePixel = 0, ClipsDescendants = true })
	round(self.stage, 14)
	stroke(self.stage, SADDLE, 2)
	self.sideTitle = label(side, "ItemName", "", 20, TEXT, Enum.Font.GothamBold)
	self.sideTitle.Position = UDim2.fromOffset(2, 220)
	self.sideTitle.Size = UDim2.fromOffset(SIDE_W, 26)
	self.sideInfo = label(side, "ItemInfo", "", 13, MUTED, Enum.Font.GothamMedium)
	self.sideInfo.Position = UDim2.fromOffset(2, 248)
	self.sideInfo.Size = UDim2.fromOffset(SIDE_W, 38)
	self.sideInfo.TextWrapped = true
	self.sideInfo.TextYAlignment = Enum.TextYAlignment.Top
	self.sideAction = create("TextButton", side, { Name = "Equip", Position = UDim2.fromOffset(0, 292),
		Size = UDim2.fromOffset(SIDE_W, 44), BackgroundColor3 = BRASS, BorderSizePixel = 0, Text = "", TextColor3 = BRASS_TEXT,
		TextSize = 16, Font = Enum.Font.GothamBold, AutoButtonColor = false })
	round(self.sideAction, 12)
	self.sideAction.Activated:Connect(function()
		self:_equipSelected()
	end)
	self.empty = label(self.list, "Empty", "", 15, MUTED, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
	self.empty.Size = UDim2.new(1, -10, 0, 120)
	self.empty.TextWrapped = true

	local function refit()
		local size = gui.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			self.fitScale.Scale = math.clamp(math.min(size.X / (WINDOW_W + 40), size.Y / (WINDOW_H + 40)), 0.4, 1.25)
		end
	end
	table.insert(self.connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit))
	refit()
	self.built = true
end

-- Items of the current category: { id, name, sub, color, worn, owned count } in catalogue order.
function Panel:_items()
	local items = {}
	if self.tab == "goalfx" then
		local state = self.cards and self.cards:state()
		if not state then
			return items, 0, 0
		end
		table.insert(items, { id = "", name = "Clásico", sub = "El de siempre", color = MUTED, worn = state.equipped == "" })
		for _, effect in ipairs(GoalCards.Effects) do
			if state.owned[effect.id] then
				local rarity = GoalCards.Rarities[effect.rarity]
				table.insert(items, { id = effect.id, name = effect.name, sub = rarity.name, color = rgb(rarity.color),
					worn = state.equipped == effect.id })
			end
		end
		return items, #items, #GoalCards.Effects + 1
	end
	local Catalog = self.options.Catalog
	local owned = Catalog.parseOwned(self.player:GetAttribute("SimpleSoccerOwned"))
	local worn = self.player:GetAttribute("SimpleSoccerCosmetic")
	for _, item in ipairs(Catalog.Cosmetics) do
		if owned[item.id] then
			table.insert(items, { id = item.id, name = item.name, sub = item.blurb, color = BLUE, worn = worn == item.id })
		end
	end
	return items, #items, #Catalog.Cosmetics
end

function Panel:_stopPreview()
	if self.preview then
		self.preview:stop()
		self.preview = nil
	end
end

function Panel:_render()
	if not self.opened or not self.built then
		return
	end
	local items, count, total = self:_items()
	for _, tab in ipairs(TABS) do
		local button, selected = self.tabButtons[tab.id], tab.id == self.tab
		button.BackgroundColor3 = selected and BRASS or TILE
		button.TextColor3 = selected and BRASS_TEXT or MUTED
		button.Text = tab.label
	end
	local active = self.tabButtons[self.tab]
	active.Text = string.format("%s  ·  %d/%d", active.Text, count, total)

	for _, child in ipairs(self.list:GetChildren()) do
		if child:IsA("GuiObject") and child ~= self.empty then
			child:Destroy()
		end
	end
	local pick = self.selected[self.tab]
	local found
	for _, item in ipairs(items) do
		if item.id == pick then
			found = item
		end
	end
	if not found then
		for _, item in ipairs(items) do
			if item.worn then
				found = item
			end
		end
		found = found or items[1]
		self.selected[self.tab] = found and found.id or nil
	end
	self.empty.Visible = #items == 0
	self.empty.Text = self.tab == "goalfx" and "Cargando tus efectos..."
		or "Todavía no tienes cosméticos.\nCómpralos en la tienda."
	local Art = self.options.Art
	for index, item in ipairs(items) do
		local row = create("TextButton", self.list, { Name = "Item_" .. (item.id == "" and "classic" or item.id),
			Position = UDim2.fromOffset(0, (index - 1) * (ROW_H + ROW_GAP)), Size = UDim2.new(1, -10, 0, ROW_H),
			BackgroundColor3 = item == found and TILE_SELECTED or TILE, BorderSizePixel = 0, AutoButtonColor = false, Text = "" })
		round(row, 12)
		stroke(row, item == found and BRASS or LINE, item == found and 2 or 1)
		if self.tab == "cosmetics" then
			local thumb = disc(row, 40, item.id, Art)
			thumb.Position = UDim2.fromOffset(32, ROW_H / 2)
		else
			local dot = create("Frame", row, { Name = "Dot", AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(28, ROW_H / 2), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = item.color,
				BorderSizePixel = 0 })
			round(dot, 8)
		end
		local name = label(row, "Name", item.name, 17, TEXT, Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(62, 8)
		name.Size = UDim2.new(1, -190, 0, 20)
		local sub = label(row, "Detail", item.sub, 12, MUTED, Enum.Font.GothamMedium)
		sub.Position = UDim2.fromOffset(62, 29)
		sub.Size = UDim2.new(1, -190, 0, 18)
		local action = create("TextButton", row, { Name = "Action", AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(98, 32), BorderSizePixel = 0, Text = "",
			TextSize = 14, Font = Enum.Font.GothamBold, AutoButtonColor = false })
		round(action, 9)
		action.Text = item.worn and "En uso" or (self.tab == "cosmetics" and "Equipar" or "Equipar")
		action.BackgroundColor3 = item.worn and LEATHER_DARK or BRASS
		action.TextColor3 = item.worn and GREEN or BRASS_TEXT
		row.Activated:Connect(function()
			self:_select(item.id)
		end)
		action.Activated:Connect(function()
			self.selected[self.tab] = item.id
			self:_equip(item)
		end)
	end
	self.list.CanvasSize = UDim2.fromOffset(0, math.max(0, #items * (ROW_H + ROW_GAP)))
	self:_renderSide(found)
end

function Panel:_renderSide(item)
	local key = self.tab .. ":" .. tostring(item and item.id)
	self.sideAction.Visible = item ~= nil
	self.stage.Visible = item ~= nil -- sin objeto, no hay un recuadro verde vacío
	if not item then
		self:_stopPreview()
		self.sideTitle.Text, self.sideInfo.Text = "", ""
		self.previewKey = nil
		return
	end
	self.sideTitle.Text = item.name
	self.sideAction.Text = item.worn and (self.tab == "cosmetics" and "Quitar" or "En uso") or "Equipar"
	self.sideAction.BackgroundColor3 = item.worn and LEATHER_DARK or BRASS
	self.sideAction.TextColor3 = item.worn and (self.tab == "cosmetics" and TEXT or GREEN) or BRASS_TEXT
	if self.tab == "goalfx" then
		self.sideInfo.Text = item.sub .. ". Todos lo ven cuando marcas."
	else
		self.sideInfo.Text = item.sub
	end
	if self.previewKey == key then
		return
	end
	self.previewKey = key
	self:_stopPreview()
	for _, child in ipairs(self.stage:GetChildren()) do
		child:Destroy()
	end
	if self.tab == "goalfx" then
		if self.cards then
			self.preview = self.cards.preview(self.stage, item.id, SIDE_W, 210, 0.9)
		end
	else
		local big = disc(self.stage, 130, item.id, self.options.Art)
		big.Position = UDim2.fromOffset(SIDE_W / 2, 105)
	end
end

function Panel:_select(id)
	self.selected[self.tab] = id
	self:_render()
end

function Panel:_equip(item)
	if self.equipAt and os.clock() - self.equipAt < 0.4 then
		return
	end
	self.equipAt = os.clock()
	if self.tab == "goalfx" then
		if not item.worn and self.cards then
			self.cards:equip(item.id)
		end
		return
	end
	local remote = self.options.remote and self.options.remote()
	if remote then
		-- The shop's own rule: wearing the worn one takes it off.
		remote:FireServer("equip", item.worn and "" or item.id)
	end
end

function Panel:_equipSelected()
	local items = self:_items()
	for _, item in ipairs(items) do
		if item.id == self.selected[self.tab] then
			self:_equip(item)
		end
	end
end

function Panel:setTab(id)
	if self.tab == id then
		return
	end
	self.tab = id
	self.previewKey = nil
	self:_render()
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
			warn("Simple Soccer inventory failed to build: " .. tostring(failure))
			return
		end
	end
	self.opened = true
	self.gui.Enabled = true
	self.previewKey = nil
	self:_render()
	self.scrim.BackgroundTransparency = 1
	self.animScale.Scale = 0.94
	self.window.Position = UDim2.new(0.5, 0, 0.5, 18)
	tween(self.scrim, 0.24, { BackgroundTransparency = 0.45 })
	tween(self.animScale, 0.3, { Scale = 1 })
	tween(self.window, 0.3, { Position = UDim2.fromScale(0.5, 0.5) })
	if self.cards then
		self.cards.remote:FireServer("state")
	end
end

function Panel:close()
	if not self.opened then
		return
	end
	self.opened = false
	self:_stopPreview()
	self.previewKey = nil
	tween(self.scrim, 0.2, { BackgroundTransparency = 1 })
	tween(self.animScale, 0.18, { Scale = 0.96 })
	task.delay(0.22, function()
		if not self.opened and self.gui then
			self.gui.Enabled = false
		end
	end)
end

function Panel:toggle()
	if self.opened then
		self:close()
	else
		self:open()
	end
end

return Panel
