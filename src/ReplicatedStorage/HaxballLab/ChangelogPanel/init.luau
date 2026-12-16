-- Ventana de novedades: el historial del juego, de la versión más nueva a la más vieja. Se abre con el botón
-- de bloc de notas de la franja de Configuración. Solo presentación: el texto vive en ChangelogData.
-- Cada versión es una tarjeta que se despliega; la más nueva arranca abierta y el contenido de las demás se
-- construye la primera vez que se abren (así la ventana no crea cientos de elementos de golpe).
-- Todo mide y se coloca con alturas explícitas (TextService), sin tamaño automático en los elementos: el
-- juego no lo usa y así el simulador puede comprobar la disposición igual que se verá.
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")

local Data = require(script.Parent:WaitForChild("ChangelogData"))
local Palette = require(script.Parent:WaitForChild("MainMenu")).Palette
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))

local ChangelogPanel = {}
ChangelogPanel.__index = ChangelogPanel

local THEME = {
	window = Color3.fromRGB(58, 84, 58),
	header = Color3.fromRGB(70, 98, 68),
	card = Color3.fromRGB(80, 110, 76),
	cardHover = Color3.fromRGB(92, 124, 86),
	pill = Color3.fromRGB(58, 84, 58),
	gold = Color3.fromRGB(242, 190, 62),
	goldText = Color3.fromRGB(43, 56, 32),
}
local HEADER_HEIGHT = 56
local CARD_HEADER = 60
local LIST_PADDING = { left = 14, right = 18 }
local CARD_PADDING = 16
local BULLET_INDENT = 18
local TEXT_SIZE = 14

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

-- One running animation per object: a new one replaces the previous (opening while closing, hover in and out).
local running = setmetatable({}, { __mode = "k" })

local function tween(object, seconds, goal, style, direction)
	local previous = running[object]
	if previous then
		previous:Cancel()
	end
	local animation = TweenService:Create(object,
		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), goal)
	running[object] = animation
	animation.Completed:Connect(function()
		if running[object] == animation then
			running[object] = nil
		end
	end)
	animation:Play()
	return animation
end

local function round(object, radius)
	create("UICorner", object, { CornerRadius = radius and UDim.new(0, radius) or UDim.new(1, 0) })
end

local function label(parent, name, content, size, color, font)
	return create("TextLabel", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Text = content,
		TextSize = size,
		TextColor3 = color or Palette.text,
		Font = font or Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
end

-- Height of `content` wrapped to `width`. A few pixels of slack: Roblox breaks lines at words, so it can
-- need a little more room than a plain character count suggests.
local function measure(content, size, font, width)
	local ok, bounds = pcall(function()
		return TextService:GetTextSize(content, size, font, Vector2.new(math.max(40, width - 6), 10000))
	end)
	local height = ok and bounds and bounds.Y or (math.ceil(#content * size * 0.56 / width) * size * 1.2)
	return math.ceil(height) + 4
end

-- A wrapped paragraph at (x, y) with an explicit height. Returns the label and its height.
local function paragraph(parent, name, content, size, color, font, x, y, width)
	local height = measure(content, size, font, width)
	local item = label(parent, name, content, size, color, font)
	item.Position = UDim2.fromOffset(x, y)
	item.Size = UDim2.fromOffset(width, height)
	item.TextWrapped = true
	item.TextYAlignment = Enum.TextYAlignment.Top
	return item, height
end

function ChangelogPanel.new(options)
	return setmetatable({
		playerGui = options.playerGui,
		data = options.data or Data,
		isOpen = false,
		built = false,
		listeners = {},
		connections = {},
		cards = {},
		token = 0,
	}, ChangelogPanel)
end

-- Width of a card's content: the window minus the list padding and the card's own side padding.
function ChangelogPanel:_contentWidth()
	return (self.windowWidth or 520) - LIST_PADDING.left - LIST_PADDING.right - CARD_PADDING * 2
end

-- Fills `body` with the summary and the bullets, each placed at an explicit height. Returns the total height.
function ChangelogPanel:_fillBody(release, body)
	for _, child in ipairs(body:GetChildren()) do
		child:Destroy()
	end
	local width = self:_contentWidth()
	local y = 0
	local _, summaryHeight = paragraph(body, "Summary", release.summary, TEXT_SIZE, Palette.muted,
		Enum.Font.GothamMedium, CARD_PADDING, y, width)
	y += summaryHeight + 8
	for _, section in ipairs(release.sections) do
		local title = label(body, "SectionTitle", section.name, 13, Palette.line, Enum.Font.GothamBold)
		title.Position = UDim2.fromOffset(CARD_PADDING, y)
		title.Size = UDim2.fromOffset(width, 22)
		y += 24
		for _, text in ipairs(section.items) do
			local row = create("Frame", body, {
				Name = "Item",
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(0, y),
			})
			local _, lineHeight = paragraph(row, "Text", text, TEXT_SIZE, Palette.text, Enum.Font.GothamMedium,
				CARD_PADDING + BULLET_INDENT, 0, width - BULLET_INDENT)
			row.Size = UDim2.new(1, 0, 0, lineHeight)
			local dot = create("Frame", row, {
				Name = "Dot",
				Position = UDim2.fromOffset(CARD_PADDING + 2, 8),
				Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = THEME.gold,
				BorderSizePixel = 0,
			})
			round(dot)
			y += lineHeight + 6
		end
		y += 4
	end
	y += 10
	body.Size = UDim2.new(1, 0, 0, y)
	return y
end

function ChangelogPanel:_buildRelease(release, index)
	local isLatest = index == 1
	local card = create("Frame", self.list, {
		Name = "Release_" .. release.version,
		Size = UDim2.new(1, 0, 0, CARD_HEADER),
		BackgroundColor3 = THEME.card,
		BorderSizePixel = 0,
		LayoutOrder = index,
	})
	round(card, 12)

	local header = create("TextButton", card, {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, CARD_HEADER),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
	})
	local pill = create("Frame", header, {
		Name = "VersionPill",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0.5, 0),
		Size = UDim2.fromOffset(62, 26),
		BackgroundColor3 = isLatest and THEME.gold or THEME.pill,
		BorderSizePixel = 0,
	})
	round(pill)
	local version = label(pill, "Version", release.version, 14, isLatest and THEME.goldText or Palette.text,
		Enum.Font.GothamBold)
	version.Size = UDim2.fromScale(1, 1)
	version.TextXAlignment = Enum.TextXAlignment.Center

	local title = label(header, "Title", release.title, 15, Palette.text, Enum.Font.GothamBold)
	title.Position = UDim2.fromOffset(90, 9)
	title.Size = UDim2.new(1, -150, 0, 24)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local dateText = release.date .. (isLatest and " (versión actual)" or "")
	local date = label(header, "Date", dateText, 12, Palette.muted)
	date.Position = UDim2.fromOffset(90, 33)
	date.Size = UDim2.new(1, -150, 0, 18)

	local chevron = label(header, "Chevron", ">", 20, Palette.muted, Enum.Font.GothamBold)
	chevron.AnchorPoint = Vector2.new(0.5, 0.5)
	chevron.Position = UDim2.new(1, -24, 0.5, 0)
	chevron.Size = UDim2.fromOffset(24, 24)
	chevron.TextXAlignment = Enum.TextXAlignment.Center

	local body = create("Frame", card, {
		Name = "Body",
		Position = UDim2.fromOffset(0, CARD_HEADER),
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		Visible = false,
	})
	local state = { open = false, built = false, height = 0 }
	local function resize()
		card.Size = UDim2.new(1, 0, 0, CARD_HEADER + (state.open and state.height or 0))
	end
	local function setOpen(open)
		state.open = open
		if open and not state.built then
			state.built = true
			state.height = self:_fillBody(release, body)
		end
		body.Visible = open
		resize()
		tween(chevron, 0.22, { Rotation = open and 90 or 0 }, Enum.EasingStyle.Quint)
	end
	header.Activated:Connect(function()
		setOpen(not state.open)
	end)
	header.MouseEnter:Connect(function()
		tween(card, 0.14, { BackgroundColor3 = THEME.cardHover })
	end)
	header.MouseLeave:Connect(function()
		tween(card, 0.14, { BackgroundColor3 = THEME.card })
	end)
	header.SelectionGained:Connect(function()
		tween(card, 0.14, { BackgroundColor3 = THEME.cardHover })
	end)
	header.SelectionLost:Connect(function()
		tween(card, 0.14, { BackgroundColor3 = THEME.card })
	end)
	-- On a new window width the wrapped text needs new heights: rebuild the cards that were opened.
	state.relayout = function()
		if state.built then
			state.height = self:_fillBody(release, body)
			resize()
		end
	end
	self.cards[index] = { card = card, setOpen = setOpen, state = state }
	if isLatest then
		setOpen(true)
	end
end

function ChangelogPanel:_layout()
	local viewport = self.gui.AbsoluteSize
	if viewport.X <= 0 or viewport.Y <= 0 then
		return
	end
	local width = viewport.X < 720 and viewport.X * 0.94 or math.clamp(viewport.X * 0.5, 420, 620)
	local height = math.clamp(viewport.Y * 0.88, 260, 680)
	self.window.Size = UDim2.fromOffset(width, math.min(height, viewport.Y - 8))
	if self.windowWidth ~= width then
		self.windowWidth = width
		for _, entry in pairs(self.cards) do
			entry.state.relayout()
		end
	end
end

function ChangelogPanel:_build()
	self.gui = create("ScreenGui", self.playerGui, {
		Name = "SimpleSoccerChangelog",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		-- Above the settings window (40): it opens on top of it and closes back to it.
		DisplayOrder = 45,
		Enabled = false,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	self.scrim = create("TextButton", self.gui, {
		Name = "Scrim",
		Selectable = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(14, 24, 16),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 1,
	})
	self.scrim.Activated:Connect(function()
		self:close()
	end)

	self.window = create("CanvasGroup", self.gui, {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(520, 520),
		BackgroundColor3 = THEME.window,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		ZIndex = 2,
	})
	round(self.window, 18)
	create("UIStroke", self.window, {
		Color = Palette.line,
		Transparency = 0.7,
		Thickness = 1.4,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	self.windowScale = create("UIScale", self.window, { Scale = 0.9 })

	local header = create("Frame", self.window, {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
		BackgroundColor3 = THEME.header,
		BorderSizePixel = 0,
	})
	local icon = UiIcons.make(header, "notepad", 30, Palette.text, THEME.header)
	icon.Position = UDim2.new(0, 34, 0.5, 0)
	local title = label(header, "Title", "Novedades", 20, Palette.text, Enum.Font.GothamBlack)
	title.Position = UDim2.fromOffset(64, 7)
	title.Size = UDim2.new(1, -120, 0, 26)
	local subtitle = label(header, "Subtitle", "Versión actual " .. self.data.current, 12, Palette.muted)
	subtitle.Position = UDim2.fromOffset(64, 32)
	subtitle.Size = UDim2.new(1, -120, 0, 18)

	local close = create("TextButton", header, {
		Name = "CloseButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(38, 38),
		BackgroundColor3 = Palette.quiet,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "X",
		TextColor3 = Palette.text,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
	})
	round(close)
	local closeScale = create("UIScale", close, { Scale = 1 })
	close.MouseEnter:Connect(function()
		tween(closeScale, 0.16, { Scale = 1.12 }, Enum.EasingStyle.Quint)
	end)
	close.MouseLeave:Connect(function()
		tween(closeScale, 0.16, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)
	close.Activated:Connect(function()
		self:close()
	end)

	self.list = create("ScrollingFrame", self.window, {
		Name = "Releases",
		Position = UDim2.fromOffset(0, HEADER_HEIGHT),
		Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Palette.line,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	create("UIListLayout", self.list, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) })
	create("UIPadding", self.list, {
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 18),
	})
	self:_layout()
	for index, release in ipairs(self.data.releases) do
		self:_buildRelease(release, index)
	end

	table.insert(self.connections, self.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self:_layout()
	end))
	self.built = true
	return true
end

-- listener(isOpen) is called on every open/close.
function ChangelogPanel:onToggle(listener)
	table.insert(self.listeners, listener)
end

function ChangelogPanel:open()
	if self.isOpen then
		return true
	end
	if not self.built then
		local ok, failure = pcall(self._build, self)
		if not ok then
			if self.gui then
				self.gui:Destroy()
				self.gui = nil
			end
			warn("Simple Soccer changelog UI failed to build: " .. tostring(failure))
			return false
		end
	end
	self.isOpen = true
	UiFeedback.play("panelOpen")
	self.token += 1
	self.gui.Enabled = true
	self:_layout()
	self.list.CanvasPosition = Vector2.new(0, 0)
	self.windowScale.Scale = 0.94
	tween(self.scrim, 0.24, { BackgroundTransparency = 0.4 }, Enum.EasingStyle.Quint)
	tween(self.window, 0.28, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	tween(self.windowScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Quint)
	for _, listener in ipairs(self.listeners) do
		listener(true)
	end
	return true
end

function ChangelogPanel:close()
	if not self.isOpen then
		return
	end
	self.isOpen = false
	UiFeedback.play("panelClose")
	self.token += 1
	local mine = self.token
	tween(self.scrim, 0.2, { BackgroundTransparency = 1 })
	tween(self.window, 0.18, { GroupTransparency = 1 })
	tween(self.windowScale, 0.18, { Scale = 0.96 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	for _, listener in ipairs(self.listeners) do
		listener(false)
	end
	task.delay(0.24, function()
		if self.token == mine and self.gui then
			self.gui.Enabled = false
		end
	end)
end

function ChangelogPanel:toggle()
	if self.isOpen then
		self:close()
	else
		self:open()
	end
end

return ChangelogPanel
