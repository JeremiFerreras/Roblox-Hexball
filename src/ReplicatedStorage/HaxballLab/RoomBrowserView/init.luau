-- Room browser page (Phase 4 foundation). It reuses the menu's look on purpose: the soft pitch greens of
-- MainMenu.Palette, rounded panels with a light border, Gotham bold scaled text with a size cap, and the
-- same button states (normal / hover). Presentation only: it draws RoomBrowserModel rows and reports
-- presses through callbacks; the server still decides everything.
--
-- options:
--   parent     Frame/ScreenGui to put the page in (the menu's page area)
--   palette    MainMenu.Palette (passed in so both screens always share one palette)
--   onPlay(roomId), onWatch(roomId), onCreate(), onBack(), onPrivate()
-- The page starts hidden (Visible = false); the menu shows it behind "Jugar".
local TweenService = game:GetService("TweenService")
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))

local RoomBrowserView = {}
RoomBrowserView.__index = RoomBrowserView


local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	if (object:IsA("GuiButton") or object:IsA("TextBox")) and properties.Selectable == nil then
		object.Selectable = true
	end
	object.Parent = parent
	if object:IsA("GuiButton") then
		UiFeedback.bindButton(object)
	end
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
	local scaleTween, colorTween
	local function animate(size, color)
		local enabled = item:GetAttribute("Enabled")
		if scaleTween then scaleTween:Cancel() end
		scaleTween = TweenService:Create(scale,
			TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{ Scale = enabled and size or 1 })
		scaleTween:Play()
		if enabled then
			if colorTween then colorTween:Cancel() end
			colorTween = TweenService:Create(item,
				TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = color })
			colorTween:Play()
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
		item.Active = enabled
		item.Selectable = enabled
		if not enabled then
			if scaleTween then scaleTween:Cancel() end
			scaleTween = TweenService:Create(scale, TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
				Scale = 1,
			})
			scaleTween:Play()
			if colorTween then colorTween:Cancel() end
			item.BackgroundColor3 = palette.disabled
		else
			item.BackgroundColor3 = idle
		end
		item.TextTransparency = enabled and 0 or 0.35
	end
end

-- Shared building blocks, so every room screen keeps one look.
RoomBrowserView.Kit = { create = create, round = round, outline = outline, text = text, button = button }

-- Room panels use more of a short screen (phone held sideways) and keep clear of Roblox's top bar, so
-- their buttons stay big enough to touch. Returns whether the screen is short.
function RoomBrowserView.fit(panel, parent, width)
	local size = parent.AbsoluteSize
	local short = size ~= nil and size.Y > 0 and size.Y < 500
	local narrow = size ~= nil and size.X > 0 and size.X < 520
	panel.Size = UDim2.fromScale((short or narrow) and 0.94 or width, short and 0.9 or 0.84)
	panel.Position = UDim2.fromScale(0.5, short and 0.54 or 0.5)
	return short
end
RoomBrowserView.Kit.fit = RoomBrowserView.fit

function RoomBrowserView.new(options)
	assert(options and options.parent and options.palette, "parent and palette required")
	local palette = options.palette
	local self = setmetatable({
		options = options,
		palette = palette,
		rowCache = {}, -- roomId -> { item, signature }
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

	self.title = text(panel, "Title", "Salas públicas", 0.5, 0.075, 0.6, 0.1, palette.text, 30)
	self.counter = text(panel, "Counter", "0/4 salas", 0.84, 0.075, 0.24, 0.06, palette.muted, 15, Enum.Font.GothamMedium)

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

	-- The list lays its children out in a column, so the empty-state message lives beside it, centred on it.
	self.empty = text(panel, "Empty", "No hay salas abiertas.", 0.5, 0.47, 0.8, 0.2, palette.muted, 18,
		Enum.Font.GothamMedium)
	self.empty.ZIndex = 4

	self.message = text(panel, "Message", "", 0.5, 0.82, 0.9, 0.05, palette.muted, 14, Enum.Font.GothamMedium)

	local create_, setCreateEnabled = button(panel, "CreateButton", "Crear sala", 0.78, 0.92, 0.36, 0.1, palette, "primary", 18)
	local back, _ = button(panel, "BrowserBack", "Volver", 0.15, 0.92, 0.22, 0.1, palette, "quiet", 16)
	local private, setPrivate = button(panel, "PrivateButton", "Privada", 0.43, 0.92, 0.28, 0.1, palette, "quiet", 16)
	self.privateButton, self.setPrivateEnabled = private, setPrivate
	private.Activated:Connect(function()
		if private:GetAttribute("Enabled") and options.onPrivate then
			options.onPrivate()
		end
	end)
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
	for _, cached in pairs(self.rowCache) do
		cached.item:Destroy()
	end
	table.clear(self.rowCache)
end

-- Everything a row shows. While it is unchanged the row is kept, so a live update of another room never
-- replaces a button under the player's finger.
local function signatureOf(row, narrow)
	return table.concat({
		row.name, row.ownerName or "", row.rosterText or "", row.statusKey, row.statusText, row.occupancy,
		tostring(row.isMine), tostring(row.canPlay), tostring(row.canWatch), tostring(narrow),
	}, "\1")
end

-- An eye drawn with two round frames (no image asset, no emoji font needed).
local function drawEye(parent, color)
	local lid = create("Frame", parent, {
		Name = "Eye",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(28, 17),
		BackgroundTransparency = 1,
		ZIndex = 5,
	})
	round(lid, 100)
	local rim = outline(lid, color, 0, 2)
	local pupil = create("Frame", lid, {
		Name = "Pupil",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 6,
	})
	round(pupil, 100)
	return function(enabled)
		rim.Transparency = enabled and 0 or 0.65
		pupil.BackgroundTransparency = enabled and 0 or 0.65
	end
end

local function buildRow(self, row, order, narrow)
	local palette = self.palette
	-- A narrow list (phone held upright) stacks the actions under the room's name.
	local function pick(wide, tall)
		return narrow and tall or wide
	end
	local item = create("Frame", self.list, {
		Name = "Room_" .. row.id,
		Size = UDim2.new(1, 0, 0, narrow and 108 or 60),
		BackgroundColor3 = row.isMine and palette.lobby or palette.panel,
		BorderSizePixel = 0,
		LayoutOrder = order,
		ZIndex = 4,
	})
	round(item, 10)
	outline(item, palette.line, row.isMine and 0.2 or 0.7, 1)
	local nameWidth = pick(0.42, 0.92)
	local nameX = 0.03 + nameWidth / 2
	text(item, "Name", row.name, nameX, pick(0.34, 0.17), nameWidth, pick(0.4, 0.23), palette.text, 19,
		Enum.Font.GothamBold, Enum.TextXAlignment.Left)
	local detail = row.ownerName and ("Anfitrión · " .. row.ownerName) or " "
	if row.isPrivate then
		-- A private room of another server: its lock says who can come in; sides are not known here.
		detail = "Acceso · " .. (row.lockText or "Solo amigos")
	elseif row.rosterText then
		detail = detail:match("%S") and (row.rosterText .. "  ·  " .. detail) or row.rosterText
	end
	text(item, "Detail", detail, nameX, pick(0.74, 0.4), nameWidth, pick(0.28, 0.17), palette.muted, 12,
		Enum.Font.GothamMedium, Enum.TextXAlignment.Left)

	local active = row.statusKey == "active"
	local pill = create("Frame", item, {
		Name = "Status",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(pick(0.545, 0.17), pick(0.5, 0.75)),
		Size = UDim2.fromScale(pick(0.14, 0.28), pick(0.42, 0.24)),
		BackgroundColor3 = active and palette.red or palette.lobby,
		BorderSizePixel = 0,
		ZIndex = 5,
	})
	round(pill, 12)
	text(pill, "Text", row.statusText, 0.5, 0.5, 0.9, 0.7, active and palette.text or palette.buttonText, 12)
	text(item, "Occupancy", row.occupancy, pick(0.665, 0.4), pick(0.5, 0.75), pick(0.08, 0.13), pick(0.4, 0.26),
		palette.text, 20)

	local play, setPlay = button(item, "JoinButton", "Jugar", pick(0.795, 0.64), pick(0.5, 0.75), pick(0.15, 0.28),
		pick(0.66, 0.38), palette, "primary", 15)
	local watch, setWatch = button(item, "WatchButton", "", pick(0.93, 0.9), pick(0.5, 0.75), pick(0.1, 0.16),
		pick(0.66, 0.38), palette, "quiet", 15)
	local setEye = drawEye(watch, palette.text)
	setPlay(row.canPlay)
	setWatch(row.canWatch)
	setEye(row.canWatch)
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
	return item
end

function RoomBrowserView:_isNarrow()
	local size = self.list.AbsoluteSize
	return size ~= nil and size.X > 0 and size.X < 520
end

-- Whether the layout no longer matches the screen (rotation, window resize) and needs a redraw.
function RoomBrowserView:needsLayout()
	return self.narrow ~= self:_isNarrow()
end

-- Redraws everything from the model (the list is at most four rooms, so no diffing is needed).
function RoomBrowserView:render(model)
	self.short = RoomBrowserView.fit(self.panel, self.page, 0.86)
	self.narrow = self:_isNarrow()
	local rows = model:rows()
	local seen = {}
	for index, row in ipairs(rows) do
		seen[row.id] = true
		local signature = signatureOf(row, self.narrow)
		local cached = self.rowCache[row.id]
		if cached and cached.signature == signature then
			cached.item.LayoutOrder = index
		else
			if cached then
				cached.item:Destroy()
			end
			self.rowCache[row.id] = { item = buildRow(self, row, index, self.narrow), signature = signature }
		end
	end
	for roomId, cached in pairs(self.rowCache) do
		if not seen[roomId] then
			cached.item:Destroy()
			self.rowCache[roomId] = nil
		end
	end
	self.empty.Visible = #rows == 0
	-- On a narrow screen the counter moves under the title instead of crowding it.
	self.counter.Position = UDim2.fromScale(self.narrow and 0.5 or 0.84, self.narrow and 0.138 or 0.075)
	self.counter.Size = UDim2.fromScale(0.24, self.narrow and 0.036 or 0.06)
	local privates = model:privateCount()
	self.counter.Text = string.format("%d/%d salas", model:liveCount(), model.MAX_ROOMS)
		.. (privates > 0 and string.format(" · %d priv.", privates) or "")
	local allowed, why = model:canCreate()
	self.setCreateEnabled(allowed)
	local private = model.private
	-- With server-kept rooms the public "create" button goes away and the private button takes its place.
	local managed = model:serverManaged() and not private
	self.createButton.Visible = not managed
	self.privateButton.Position = UDim2.fromScale(managed and 0.66 or 0.43, 0.92)
	self.privateButton.Size = UDim2.fromScale(managed and 0.62 or 0.28, 0.1)
	self.title.Text = private and "Sala privada" or "Salas públicas"
	self.privateButton.Text = private and "Salir al hub" or (managed and "Crear o unirse a una privada" or "Privada")
	self.setPrivateEnabled(model.pending == nil)
	local code = private and private.code and ("Código " .. private.code .. " · compártelo para invitar")
	self.message.Text = model.message or (not allowed and why) or code or ""
end

function RoomBrowserView:destroy()
	clearRows(self)
	self.page:Destroy()
end

return RoomBrowserView
