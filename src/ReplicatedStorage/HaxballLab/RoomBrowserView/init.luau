-- Room browser page (Phase 4 foundation). It reuses the menu's look on purpose: the soft pitch greens of
-- MainMenu.Palette, rounded panels with a light border, Gotham bold scaled text with a size cap, and the
-- same button states (normal / hover). Presentation only: it draws RoomBrowserModel rows and reports
-- presses through callbacks; the server still decides everything.
--
-- options:
--   parent     Frame/ScreenGui to put the page in (the menu's page area)
--   palette    MainMenu.Palette (passed in so both screens always share one palette)
--   onPlay(roomId), onWatch(roomId), onCreate(), onBack()
-- The page starts hidden (Visible = false); the menu shows it behind "Jugar".
local TweenService = game:GetService("TweenService")

local RoomBrowserView = {}
RoomBrowserView.__index = RoomBrowserView

local ROW_HEIGHT = 0.19 -- of the list height; the list scrolls past four rooms

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

local function round(object, radius)
	create("UICorner", object, { CornerRadius = UDim.new(0, radius) })
end

local function outline(object, color, transparency, thickness)
	return create("UIStroke", object, {
		Color = color,
		Transparency = transparency,
		Thickness = thickness,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function text(parent, name, content, x, y, width, height, color, maxSize, font, align)
	local item = create("TextLabel", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundTransparency = 1,
		Text = content,
		TextColor3 = color,
		Font = font or Enum.Font.GothamBold,
		TextScaled = true,
		TextWrapped = true,
		TextXAlignment = align or Enum.TextXAlignment.Center,
		ZIndex = 3,
	})
	create("UITextSizeConstraint", item, { MinTextSize = 10, MaxTextSize = maxSize })
	return item
end

-- A button in the menu's style. Disabled buttons keep their place but turn flat and ignore presses.
local function button(parent, name, content, x, y, width, height, palette, kind, maxSize)
	local idle = kind == "quiet" and palette.quiet or palette.button
	local hover = kind == "quiet" and palette.quietHover or palette.buttonHover
	local ink = kind == "quiet" and palette.text or palette.buttonText
	local item = create("TextButton", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundColor3 = idle,
		AutoButtonColor = false,
		Text = content,
		TextColor3 = ink,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	round(item, 10)
	create("UITextSizeConstraint", item, { MinTextSize = 10, MaxTextSize = maxSize or 16 })
	item:SetAttribute("Enabled", true)
	local scale = create("UIScale", item, { Scale = 1 })
	local function animate(size, color)
		local enabled = item:GetAttribute("Enabled")
		local goal = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(scale, goal, { Scale = enabled and size or 1 }):Play()
		if enabled then
			item.BackgroundColor3 = color
		end
	end
	item.MouseEnter:Connect(function()
		animate(1.05, hover)
	end)
	item.MouseLeave:Connect(function()
		animate(1, idle)
	end)
	item.SelectionGained:Connect(function()
		animate(1.05, hover)
	end)
	item.SelectionLost:Connect(function()
		animate(1, idle)
	end)
	return item, function(enabled)
		item:SetAttribute("Enabled", enabled)
		item.BackgroundColor3 = enabled and idle or palette.disabled
		item.TextTransparency = enabled and 0 or 0.35
	end
end

-- Shared building blocks, so every room screen keeps one look.
RoomBrowserView.Kit = { create = create, round = round, outline = outline, text = text, button = button }

function RoomBrowserView.new(options)
	assert(options and options.parent and options.palette, "parent and palette required")
	local palette = options.palette
	local self = setmetatable({
		options = options,
		palette = palette,
		rowObjects = {},
		connections = {},
	}, RoomBrowserView)

	local page = create("Frame", options.parent, {
		Name = "RoomBrowserPage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
	})
	self.page = page

	local panel = create("Frame", page, {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.84),
		BackgroundColor3 = palette.panel,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	round(panel, 16)
	outline(panel, palette.line, 0.55, 1.5)
	-- Keeps the page readable on a phone held sideways and on a wide monitor alike.
	create("UISizeConstraint", panel, { MaxSize = Vector2.new(980, 640), MinSize = Vector2.new(320, 220) })
	self.panel = panel

	text(panel, "Title", "SALAS PÚBLICAS", 0.5, 0.075, 0.6, 0.1, palette.text, 30)
	self.counter = text(panel, "Counter", "0/4 SALAS", 0.84, 0.075, 0.24, 0.06, palette.muted, 15, Enum.Font.GothamMedium)

	local list = create("ScrollingFrame", panel, {
		Name = "List",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromScale(0.94, 0.62),
		BackgroundColor3 = palette.backdropBottom,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.fromScale(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ZIndex = 3,
	})
	round(list, 12)
	create("UIListLayout", list, { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder })
	create("UIPadding", list, {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	})
	self.list = list

	self.empty = text(list, "Empty", "NO HAY SALAS ABIERTAS · CREA LA PRIMERA", 0.5, 0.5, 0.9, 0.2, palette.muted, 18,
		Enum.Font.GothamMedium)

	self.message = text(panel, "Message", "", 0.5, 0.82, 0.9, 0.05, palette.muted, 14, Enum.Font.GothamMedium)

	local create_, setCreateEnabled = button(panel, "CreateButton", "CREAR SALA", 0.7, 0.92, 0.26, 0.09, palette, "primary", 18)
	local back, _ = button(panel, "BackButton", "VOLVER", 0.2, 0.92, 0.2, 0.09, palette, "quiet", 16)
	self.createButton, self.setCreateEnabled = create_, setCreateEnabled
	create_.Activated:Connect(function()
		if create_:GetAttribute("Enabled") and options.onCreate then
			options.onCreate()
		end
	end)
	back.Activated:Connect(function()
		if options.onBack then
			options.onBack()
		end
	end)
	return self
end

function RoomBrowserView:setVisible(visible)
	self.page.Visible = visible == true
end

local function clearRows(self)
	for _, object in ipairs(self.rowObjects) do
		object:Destroy()
	end
	table.clear(self.rowObjects)
end

local function buildRow(self, row, order)
	local palette = self.palette
	local item = create("Frame", self.list, {
		Name = "Room_" .. row.id,
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = row.isMine and palette.lobby or palette.panel,
		BorderSizePixel = 0,
		LayoutOrder = order,
		ZIndex = 4,
	})
	round(item, 10)
	outline(item, palette.line, row.isMine and 0.2 or 0.7, 1)
	text(item, "Name", row.name, 0.27, 0.36, 0.42, 0.42, palette.text, 20, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
	local detail = row.ownerName and ("ANFITRIÓN · " .. row.ownerName) or " "
	if row.rosterText then
		detail = row.rosterText .. "  ·  " .. detail
	end
	text(item, "Detail", detail, 0.27, 0.76, 0.42, 0.28, palette.muted, 13, Enum.Font.GothamMedium, Enum.TextXAlignment.Left)

	local active = row.statusKey == "active"
	local pill = create("Frame", item, {
		Name = "Status",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.56, 0.5),
		Size = UDim2.fromScale(0.13, 0.42),
		BackgroundColor3 = active and palette.red or palette.lobby,
		BorderSizePixel = 0,
		ZIndex = 5,
	})
	round(pill, 12)
	text(pill, "Text", row.statusText, 0.5, 0.5, 0.9, 0.7, active and palette.text or palette.buttonText, 12)
	text(item, "Occupancy", row.occupancy, 0.69, 0.5, 0.07, 0.4, palette.text, 20)

	local play, setPlay = button(item, "PlayButton", "JUGAR", 0.8, 0.5, 0.15, 0.62, palette, "primary", 15)
	local watch, setWatch = button(item, "WatchButton", "VER", 0.93, 0.5, 0.1, 0.62, palette, "quiet", 15)
	setPlay(row.canPlay)
	setWatch(row.canWatch)
	play.Activated:Connect(function()
		if play:GetAttribute("Enabled") and self.options.onPlay then
			self.options.onPlay(row.id)
		end
	end)
	watch.Activated:Connect(function()
		if watch:GetAttribute("Enabled") and self.options.onWatch then
			self.options.onWatch(row.id)
		end
	end)
	table.insert(self.rowObjects, item)
end

-- Redraws everything from the model (the list is at most four rooms, so no diffing is needed).
function RoomBrowserView:render(model)
	clearRows(self)
	local rows = model:rows()
	for index, row in ipairs(rows) do
		buildRow(self, row, index)
	end
	self.empty.Visible = #rows == 0
	self.counter.Text = string.format("%d/%d SALAS", #rows, model.MAX_ROOMS)
	local allowed, why = model:canCreate()
	self.setCreateEnabled(allowed)
	self.message.Text = model.message or (not allowed and why) or ""
end

function RoomBrowserView:destroy()
	clearRows(self)
	self.page:Destroy()
end

return RoomBrowserView
