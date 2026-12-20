-- Main menu: the 2D lobby home page (a plaza to walk around with JUGAR at the bottom), the public room browser
-- behind "Jugar" (with its waiting room) and the team page.
-- Presentation only. The server still decides whether a slot is available.
local Players = game:GetService("Players")
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local MainMenu = {}
MainMenu.__index = MainMenu

local JOIN_TIMEOUT = 10
-- A room order without an answer is given up so the buttons never stay locked.
local ROOM_TIMEOUT = 6
-- The server ignores control requests closer than 15 ticks apart.
local RETRY_COOLDOWN = 0.35

local function isWhole(value)
	return type(value) == "number" and value == math.floor(value)
end

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

-- Soft greens taken from the pitch, so the panels and the field read as one scene.
local Palette = {
	backdropTop = rgb(104, 139, 94),
	backdropBottom = rgb(82, 112, 79),
	panel = rgb(76, 105, 74),
	line = rgb(199, 235, 187),
	text = rgb(244, 247, 232),
	muted = rgb(219, 232, 205),
	button = rgb(226, 238, 199),
	buttonHover = rgb(241, 248, 223),
	buttonPressed = rgb(205, 221, 176),
	buttonText = rgb(43, 68, 45),
	quiet = rgb(93, 124, 88),
	quietHover = rgb(108, 141, 100),
	red = rgb(170, 88, 77),
	redHover = rgb(187, 100, 88),
	blue = rgb(76, 109, 163),
	blueHover = rgb(89, 124, 180),
	disabled = rgb(105, 122, 100),
}
MainMenu.Palette = Palette

-- The home screen over the 2D lobby, in the colours of its scoreboard and its pitch.
local HomeColors = {
	ink = rgb(18, 26, 36),
	card = rgb(28, 38, 50),
	cardHover = rgb(44, 58, 74),
	gold = rgb(247, 196, 72),
	text = rgb(248, 250, 244),
	red = rgb(214, 76, 66),
	blue = rgb(62, 118, 212),
	play = rgb(38, 104, 70),
	playHover = rgb(48, 122, 82),
	playPressed = rgb(30, 86, 58),
	playLine = rgb(110, 186, 140),
}

-- ink: text and details drawn on top of the team colour (dark on the white side).
local TEAM_THEMES = {
	redBlue = {
		red = { name = "ROJO", color = Palette.red, hover = Palette.redHover, ink = Palette.text },
		blue = { name = "AZUL", color = Palette.blue, hover = Palette.blueHover, ink = Palette.text },
	},
	blackWhite = {
		red = { name = "NEGRO", color = rgb(35, 39, 38), hover = rgb(57, 62, 61), ink = Palette.text },
		blue = { name = "BLANCO", color = rgb(232, 237, 225), hover = rgb(250, 252, 246), ink = rgb(35, 39, 38) },
	},
}
local function formatMoney(amount)
	local digits = tostring(math.max(0, math.floor(tonumber(amount) or 0)))
	local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if grouped:sub(1, 1) == "," then
		grouped = grouped:sub(2)
	end
	return grouped
end

local THEME_HINT = "LOS COLORES MÁS VOTADOS SERÁN LOS DE LA PARTIDA"
local TEAMS = TEAM_THEMES.redBlue

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	if object:IsA("GuiButton") and properties.Selectable == nil then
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

local function frame(parent, name, x, y, width, height, color, transparency)
	return create("Frame", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundColor3 = color or Palette.panel,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
	})
end

-- Scaled text with an upper limit, so the same layout works on phones and wide monitors.
local function label(parent, name, text, x, y, width, height, color, maxSize, font)
	local item = create("TextLabel", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color,
		Font = font or Enum.Font.GothamBold,
		TextScaled = true,
		TextWrapped = true,
		ZIndex = 3,
	})
	create("UITextSizeConstraint", item, { MinTextSize = 11, MaxTextSize = maxSize })
	return item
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



local function button(parent, name, text, x, y, width, height, colors, textColor, maxSize)
	local item = create("TextButton", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundColor3 = colors.idle,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Selectable = true,
		Text = text,
		TextColor3 = textColor,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		ZIndex = 3,
	})
	create("UITextSizeConstraint", item, { MinTextSize = 12, MaxTextSize = maxSize })
	round(item, 12)
	local scale = create("UIScale", item, { Scale = 1 })
	local function animate(size, color)
		tween(scale, 0.16, { Scale = size })
		if item.Active then
			tween(item, 0.16, { BackgroundColor3 = color })
		end
	end
	item.MouseEnter:Connect(function()
		animate(1.05, colors.hover)
	end)
	item.MouseLeave:Connect(function()
		animate(1, colors.idle)
	end)
	item.SelectionGained:Connect(function()
		animate(1.05, colors.hover)
	end)
	item.SelectionLost:Connect(function()
		animate(1, colors.idle)
	end)
	item.MouseButton1Down:Connect(function()
		animate(0.97, colors.pressed or colors.idle)
	end)
	item.MouseButton1Up:Connect(function()
		animate(1.05, colors.hover)
	end)
	return item, colors
end

-- Short label under a dock tile's icon.
local function dockCaption(parent, text)
	local item = label(parent, "Caption", text, 0.5, 1, 1, 0, HomeColors.text, 11, Enum.Font.GothamBold)
	item.AnchorPoint = Vector2.new(0.5, 1)
	item.Position = UDim2.new(0.5, 0, 1, -5)
	item.Size = UDim2.new(1, -6, 0, 14)
	item.TextScaled = false
	item.TextSize = 11
	return item
end

function MainMenu:_buildHubHome()
	local home = frame(self.backdrop, "HomePage", 0.5, 0.5, 1, 1, Palette.panel, 1)
	self.home = home
	self.homeScale = create("UIScale", home, { Scale = 1 })

	-- The lobby itself fills the page; everything else on the home page is drawn over it.
	self.lobbyHost = frame(home, "LobbyRoomHost", 0.5, 0.5, 1, 1, rgb(70, 112, 77), 0)

	-- The title floats over the lobby; no box around it, so the plaza stays the picture.
	local panel = frame(home, "HubBrandPanel", 0, 0, 0.34, 0.25, HomeColors.ink, 1)
	panel.AnchorPoint = Vector2.new(0, 0)
	create("UISizeConstraint", panel, { MaxSize = Vector2.new(420, 140) })
	self.panel = panel
	local function title(name, text, y, height, color, maxSize)
		local item = label(panel, name, text, 0.5, y, 1, height, color, maxSize, Enum.Font.GothamBlack)
		item.TextXAlignment = Enum.TextXAlignment.Left
		create("UIStroke", item, { Color = HomeColors.ink, Thickness = 3, Transparency = 0.1 })
		return item
	end
	title("GameTitle", "SIMPLE SOCCER", 0.25, 0.46, HomeColors.text, 48)
	title("GameSubtitle", "GAME", 0.62, 0.28, HomeColors.gold, 30)
	frame(panel, "RedStripe", 0.07, 0.86, 0.14, 0.05, HomeColors.red, 0)
	frame(panel, "BlueStripe", 0.215, 0.86, 0.14, 0.05, HomeColors.blue, 0)

	-- JUEGO RÁPIDO (16:9, deep green; E on a keyboard) and SELECCIONAR SALA (square, list icon) at the bottom centre.
	-- Quick play joins the best public room straight away; the square button opens the room list. Both hide while
	-- you run on the treadmill. Sizes are set in pixels by the layout (they keep their shapes on every screen).
	local dock = frame(home, "PlayDock", 0.5, 1, 0.3, 0.1, HomeColors.ink, 1)
	dock.AnchorPoint = Vector2.new(0.5, 1)
	self.playDock = dock
	-- The dock rides on a soft dark bar, so it reads as one control strip on any floor or edge of the plaza.
	dock.BackgroundTransparency = 0.38
	dock.BackgroundColor3 = HomeColors.ink
	round(dock, 14)
	outline(dock, HomeColors.text, 0.86, 1)
	self.playButton = button(dock, "PlayButton", "JUEGO\nRÁPIDO", 0, 0.5, 0, 1, {
		idle = HomeColors.play,
		hover = HomeColors.playHover,
		pressed = HomeColors.playPressed,
	}, HomeColors.text, 20)
	self.playButton.AnchorPoint = Vector2.new(0, 0.5)
	-- Keep quick play a true landscape button on every screen and UI scale.
	self.playButtonAspect = create("UIAspectRatioConstraint", self.playButton, {
		AspectRatio = 16 / 9,
		DominantAxis = Enum.DominantAxis.Height,
	})
	self.playButton.Font = Enum.Font.GothamBold
	self.playButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 8)
	outline(self.playButton, HomeColors.playLine, 0.55, 1.5)
	self.playButton.Activated:Connect(function()
		self:_quickPlay()
	end)
	self.listButton = button(dock, "RoomListButton", "", 1, 0.5, 0, 1, {
		idle = HomeColors.card,
		hover = HomeColors.cardHover,
		pressed = HomeColors.ink,
	}, HomeColors.text, 20)
	self.listButton.AnchorPoint = Vector2.new(1, 0.5)
	self.listButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 8)
	outline(self.listButton, HomeColors.text, 0.7, 1.5)
	local listIcon = UiIcons.make(self.listButton, "list", 28, HomeColors.text)
	listIcon.Position = UDim2.fromScale(0.5, 0.4)
	dockCaption(self.listButton, "SALAS")
	self.listButton.Activated:Connect(function()
		self:_play()
	end)
	-- INVENTARIO: a square button right after the room list, with a backpack.
	if type(self.options.inventory) == "table" then
		self.inventoryButton = button(dock, "InventoryButton", "", 1, 0.5, 0, 1, {
			idle = HomeColors.card,
			hover = HomeColors.cardHover,
			pressed = HomeColors.ink,
		}, HomeColors.text, 20)
		self.inventoryButton.AnchorPoint = Vector2.new(1, 0.5)
		self.inventoryButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 8)
		outline(self.inventoryButton, HomeColors.text, 0.7, 1.5)
		local backpack = UiIcons.make(self.inventoryButton, "backpack", 28, Color3.fromRGB(226, 196, 150), Color3.fromRGB(226, 170, 78))
		backpack.Position = UDim2.fromScale(0.5, 0.4)
		dockCaption(self.inventoryButton, "MOCHILA")
		self.inventoryButton.Activated:Connect(function()
			self.options.inventory:toggle()
		end)
	end

	-- TIENDA: the same kind of tile, on the other side of quick play so the dock is balanced around it.
	if self.options.shop then
		self.shopButton = self.options.shop:button(dock, {
			Name = "ShopButton",
			Dock = true,
			AnchorPoint = Vector2.new(0, 0.5),
			Colors = {
				idle = HomeColors.card,
				hover = HomeColors.cardHover,
				text = HomeColors.text,
				accent = HomeColors.gold,
			},
		})
	end

	-- Who is around, under the button.
	local online = label(home, "PlayersOnline", "", 0.5, 1, 0.6, 0.04, HomeColors.text, 15, Enum.Font.GothamBold)
	online.AnchorPoint = Vector2.new(0.5, 1)
	online.TextStrokeTransparency = 0.3
	self.playersOnline = online
	UiIcons.beside(online, "dot", 8, Color3.fromRGB(98, 200, 112))

	-- GESTOS: a small panel on the left (it leaves the lobby free to move around) with the emoji list. The one you
	-- pick shows above your disc, for everybody in the lobby.
	local gestures = button(dock, "GesturesButton", "", 1, 0.5, 0, 1, {
		idle = HomeColors.card,
		hover = HomeColors.cardHover,
		pressed = HomeColors.ink,
	}, HomeColors.text, 20)
	gestures.AnchorPoint = Vector2.new(0, 0.5)
	gestures:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 8)
	outline(gestures, HomeColors.text, 0.7, 1.5)
	local smile = UiIcons.make(gestures, "smile", 28, Color3.fromRGB(255, 214, 90))
	smile.Position = UDim2.fromScale(0.5, 0.4)
	dockCaption(gestures, "GESTOS")
	self.gesturesButton = gestures
	self:_buildEmotePanel(home)
	gestures.Activated:Connect(function()
		self.emotePanel.Visible = not self.emotePanel.Visible
	end)

	-- Only speaks when there is something to say (a result, an error).
	self.hubStatus = label(home, "HubStatus", "", 0.5, 1, 0.7, 0.045, HomeColors.text, 17, Enum.Font.GothamBold)
	self.hubStatus.AnchorPoint = Vector2.new(0.5, 1)
	self.hubStatus.TextStrokeTransparency = 0.25

	if self.rooms then
		-- Shown only while the server keeps a seat for us after a lost connection.
		self.resumeButton = button(home, "ResumeButton", "VOLVER A TU PARTIDO", 0.5, 1, 0.34, 0.075, {
			idle = HomeColors.card,
			hover = HomeColors.cardHover,
		}, HomeColors.text, 19)
		self.resumeButton.AnchorPoint = Vector2.new(0.5, 1)
		create("UISizeConstraint", self.resumeButton, { MinSize = Vector2.new(260, 40), MaxSize = Vector2.new(440, 52) })
		outline(self.resumeButton, HomeColors.gold, 0.2, 2)
		self.resumeButton.Visible = false
		self.resumeButton.Activated:Connect(function()
			self.rooms.net:resume()
		end)
	end

	-- Barra de cartas de gol, a un lado y sin destacar. Si el panel falló al cargar, no se dibuja.
	if type(self.options.cards) == "table" then
		self.options.cards:widget(home)
	end

	-- PERFIL: under the header row, out of the way of the play button and the touch controls.
	if self.options.profile then
		self.profileButton = button(home, "ProfileButton", "", 1, 0, 0.1, 0.05, {
			idle = HomeColors.card,
			hover = HomeColors.cardHover,
			pressed = HomeColors.ink,
		}, HomeColors.text, 16)
		round(self.profileButton, 10)
		outline(self.profileButton, HomeColors.text, 0.7, 1.2)
		local person = UiIcons.make(self.profileButton, "person", 26, HomeColors.text)
		person.Position = UDim2.fromScale(0.5, 0.5)
		self.profileButton.Activated:Connect(function()
			self.options.profile:open(self.options.player.UserId)
		end)
	end

	self.lobbyMoney = label(home, "HubWallet", "$0", 0.65, 0.08, 0.12, 0.05,
		Palette.text, 18, Enum.Font.GothamBlack)
	UiIcons.beside(self.lobbyMoney, "cash", 24)
	-- The wallet sits on a dark chip so it reads against the sky.
	self.lobbyMoney.BackgroundTransparency = 0.2
	self.lobbyMoney.BackgroundColor3 = HomeColors.card
	round(self.lobbyMoney, 14)
	if self.options.settings then
		self.settingsButton = self.options.settings:menuButton(home, 0.94, 0.08, 0.06, 0.07)
	end
	self:_layoutHubHeader(false)
end

-- Wallet, shop and settings sit together at the top right with fixed sizes, so their words fit and never
-- spill over each other. An upright phone moves them below Roblox's top bar, the wallet on its own line.
function MainMenu:_layoutHubHeader(portrait)
	local function pin(item, right, top, width, height)
		if item then
			item.AnchorPoint = Vector2.new(1, 0)
			item.Position = UDim2.new(1, -right, 0, top)
			item.Size = UDim2.fromOffset(width, height)
		end
	end
	-- One row of the same height: wallet, profile and settings (the last two are icons).
	local top = portrait and 66 or 22
	local icon, gap = 44, 10
	pin(self.settingsButton, 24, top, icon, icon)
	pin(self.profileButton, 24 + icon + gap, top, icon, icon)
	local walletRight = 24 + (self.profileButton and 2 or 1) * (icon + gap)
	pin(self.lobbyMoney, walletRight, top + 7, 108, 30)
end

-- Emoji used so far this session, most recent first (kept across menu rebuilds).
local EmoteRecents = {}
local EMOTE_COLUMNS, EMOTE_CELL, EMOTE_GAP, EMOTE_PAD = 6, 36, 4, 8
local EMOTE_RECENT_SLOTS = 6

function MainMenu:_buildEmotePanel(home)
	local LobbyWorld = self.options.LobbyWorld
	local panel = create("Frame", home, {
		Name = "EmotePanel",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 22, 1, -68),
		Size = UDim2.new(0, EMOTE_COLUMNS * EMOTE_CELL + (EMOTE_COLUMNS - 1) * EMOTE_GAP + EMOTE_PAD * 2, 0.5, 0),
		BackgroundColor3 = HomeColors.ink,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	})
	create("UISizeConstraint", panel, { MinSize = Vector2.new(0, 170), MaxSize = Vector2.new(400, 340) })
	round(panel, 12)
	outline(panel, HomeColors.text, 0.82, 1)
	self.emotePanel = panel

	local title = create("TextLabel", panel, {
		Name = "EmoteTitle",
		Position = UDim2.new(0, EMOTE_PAD, 0, 6),
		Size = UDim2.new(1, -EMOTE_PAD * 2 - 28, 0, 18),
		BackgroundTransparency = 1,
		Text = "GESTOS",
		TextColor3 = HomeColors.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		ZIndex = 7,
	})
	title.TextTransparency = 0.1
	local close = create("TextButton", panel, {
		Name = "EmoteClose",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -EMOTE_PAD, 0, 4),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		Text = "X",
		TextColor3 = HomeColors.text,
		TextSize = 14,
		Font = Enum.Font.GothamBold,
		ZIndex = 7,
	})
	close.Activated:Connect(function()
		panel.Visible = false
	end)

	local scroll = create("ScrollingFrame", panel, {
		Name = "EmoteList",
		Position = UDim2.new(0, 0, 0, 28),
		Size = UDim2.new(1, 0, 1, -32),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ZIndex = 7,
	})
	local y = 0
	local function header(name, text)
		create("TextLabel", scroll, {
			Name = name,
			Position = UDim2.new(0, EMOTE_PAD, 0, y),
			Size = UDim2.new(1, -EMOTE_PAD * 2, 0, 16),
			BackgroundTransparency = 1,
			Text = text,
			TextColor3 = HomeColors.gold,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 12,
			Font = Enum.Font.GothamBold,
			ZIndex = 8,
		})
		y += 18
	end
	local function cell(name, column, row, top)
		local item = create("TextButton", scroll, {
			Name = name,
			Position = UDim2.fromOffset(EMOTE_PAD + column * (EMOTE_CELL + EMOTE_GAP), top + row * (EMOTE_CELL + EMOTE_GAP)),
			Size = UDim2.fromOffset(EMOTE_CELL, EMOTE_CELL),
			BackgroundColor3 = HomeColors.card,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			TextColor3 = HomeColors.text,
			TextSize = 22,
			Font = Enum.Font.GothamBold,
			ZIndex = 8,
		})
		round(item, 8)
		item.MouseEnter:Connect(function()
			item.BackgroundColor3 = HomeColors.cardHover
		end)
		item.MouseLeave:Connect(function()
			item.BackgroundColor3 = HomeColors.card
		end)
		return item
	end

	header("RecentHeader", "RECIENTES")
	self.emoteRecentCells = {}
	for slot = 1, EMOTE_RECENT_SLOTS do
		local item = cell("Recent" .. slot, slot - 1, 0, y)
		item.Visible = false
		item.Activated:Connect(function()
			self:_pickEmote(item:GetAttribute("EmoteIndex"))
		end)
		self.emoteRecentCells[slot] = item
	end
	y += EMOTE_CELL + 8
	self.emoteHint = create("TextLabel", scroll, {
		Name = "RecentHint",
		Position = UDim2.new(0, EMOTE_PAD, 0, y - EMOTE_CELL - 8),
		Size = UDim2.new(1, -EMOTE_PAD * 2, 0, EMOTE_CELL),
		BackgroundTransparency = 1,
		Text = "Tus ultimos gestos apareceran aqui",
		TextColor3 = HomeColors.text,
		TextTransparency = 0.55,
		TextSize = 12,
		Font = Enum.Font.Gotham,
		ZIndex = 8,
	})

	for _, group in ipairs(LobbyWorld.EmoteGroups) do
		header("Header" .. group.name, group.name)
		local count = group.last - group.first + 1
		for offset = 0, count - 1 do
			local index = group.first + offset
			local item = cell("Emote" .. index, offset % EMOTE_COLUMNS, offset // EMOTE_COLUMNS, y)
			item.Text = LobbyWorld.Emotes[index]
			item.Activated:Connect(function()
				self:_pickEmote(index)
			end)
		end
		y += math.ceil(count / EMOTE_COLUMNS) * (EMOTE_CELL + EMOTE_GAP) + 6
	end
	scroll.CanvasSize = UDim2.fromOffset(0, y)
	self:_refreshEmoteRecents()
end

function MainMenu:_refreshEmoteRecents()
	local LobbyWorld = self.options.LobbyWorld
	for slot, item in ipairs(self.emoteRecentCells) do
		local index = EmoteRecents[slot]
		item.Visible = index ~= nil
		if index then
			item.Text = LobbyWorld.Emotes[index]
			item:SetAttribute("EmoteIndex", index)
		end
	end
	self.emoteHint.Visible = EmoteRecents[1] == nil
end

-- Saved recents arrive from the server after entering: what was just picked this session stays first.
function MainMenu:_mergeEmoteRecents(saved)
	local merged = table.clone(EmoteRecents)
	for _, index in ipairs(saved) do
		if not table.find(merged, index) and #merged < EMOTE_RECENT_SLOTS then
			table.insert(merged, index)
		end
	end
	table.clear(EmoteRecents)
	for slot, index in ipairs(merged) do
		EmoteRecents[slot] = index
	end
	if self.emotePanel then
		self:_refreshEmoteRecents()
	end
end

-- Picks emoji number `index`: it goes to the server, which shows it above your disc for everybody in the lobby.
function MainMenu:_pickEmote(index)
	local lobby = self.options.lobby
	if self.closed or not lobby or not isWhole(index) or not lobby:requestEmote(index) then
		return
	end
	local at = table.find(EmoteRecents, index)
	if at then
		table.remove(EmoteRecents, at)
	end
	table.insert(EmoteRecents, 1, index)
	while #EmoteRecents > EMOTE_RECENT_SLOTS do
		table.remove(EmoteRecents)
	end
	self:_refreshEmoteRecents()
end

-- JUGAR (button or E): the room list when the rooms service is up, otherwise straight to the team page.
function MainMenu:_play()
	if self.closed or self.pendingTeam or self.page ~= "home" or self:_onTreadmill() then
		return
	end
	if self.rooms then
		self:showBrowser()
	else
		self:showTeams()
	end
end

-- JUEGO RÁPIDO (button or E): joins the best public room without showing the list. The list is refreshed first
-- (the join must use the rooms as they are now); the choice is RoomBrowserModel:quickPlayChoice. Without the
-- rooms service, or on a private server, it behaves like the room-list button.
function MainMenu:_quickPlay()
	if self.closed or self.pendingTeam or self.page ~= "home" or self:_onTreadmill() or self.quick then
		return
	end
	local rooms = self.rooms
	if not rooms or rooms.model.private then
		self:_play()
		return
	end
	self.quick = { revision = rooms.model.listRevision or 0, startedAt = os.clock() }
	self.wantRoomList = true
	self:_lobbyNotice("Buscando sala…")
	self:_ensureRooms()
end

-- Finishes a quick play: with no room to join (or when something fails) the list opens so the player can choose.
function MainMenu:_quickPlayFallback(message)
	self.quick = nil
	if message then
		self:_lobbyNotice(message)
	end
	self:showBrowser()
end

function MainMenu:_updateQuickPlay()
	local quick = self.quick
	if not quick then
		return
	end
	local model, net = self.rooms.model, self.rooms.net
	if self.closed or self.pendingTeam or self.page ~= "home" then
		self.quick = nil
		return
	end
	local now = os.clock()
	if now - quick.startedAt > 12 then
		self:_quickPlayFallback("No se pudo entrar a una sala. Elige una de la lista.")
		return
	end
	if quick.joining then
		if model.pending ~= nil then
			return -- the answer has not arrived
		end
		if model.myRoomId == quick.joining then
			self.quick = nil
			self:_lobbyNotice("")
			-- A running match sends me on to the pitch by itself (model.entry), on the side with fewer people;
			-- a waiting room is shown here.
			if model.entry == nil then
				self:showBrowser()
			elseif model.entry.team == nil then
				model.entry.team = quick.side
			end
		else
			self:_quickPlayFallback(model.message)
		end
		return
	end
	if not self.roomsReady then
		return
	end
	local fresh = (model.listRevision or 0) > quick.revision or now - quick.startedAt > 3
	if not fresh then
		return
	end
	local roomId, sideOrReason = model:quickPlayChoice()
	if not roomId then
		self:_quickPlayFallback(model.messageFor(sideOrReason))
		return
	end
	if net:join(roomId, "player") then
		quick.joining, quick.side = roomId, sideOrReason
	end
end

function MainMenu:_onTreadmill()
	local lobby = self.options.lobby
	return lobby ~= nil and lobby.active == true and lobby.onBelt == true
end

-- E / Q on a keyboard: on the treadmill they change its speed, elsewhere E presses JUEGO RÁPIDO.
function MainMenu:_onKey(input, processed)
	if processed or self.closed or self.page ~= "home" or self.pendingTeam or UserInputService:GetFocusedTextBox()
		or (self.options.profile and self.options.profile.isOpen) then
		return
	end
	local lobby = self.options.lobby
	-- On a gamepad X does what E does and the left bumper what Q does.
	if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonX then
		if self:_onTreadmill() then
			lobby:requestBelt(1)
		else
			self:_quickPlay()
		end
	elseif (input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.ButtonL1) and self:_onTreadmill() then
		lobby:requestBelt(-1)
	end
end

function MainMenu:_refreshMoney()
	if not self.options.player then
		return
	end
	local player = self.options.player
	-- Display the known starting balance immediately; the saved balance replaces
	-- it when the server finishes loading the profile.
	local balance = player:GetAttribute("SimpleSoccerMoney")
	if type(balance) ~= "number" then
		balance = 0
	end
	local text = "$" .. formatMoney(balance)
	for _, item in ipairs({ self.lobbyMoney }) do
		if item then
			item.Text = text
		end
	end
end

-- Short message over the lobby ("" clears it): a full lobby, a failed entry, the result of the last match.
function MainMenu:_lobbyNotice(message)
	if self.hubStatus and not self.pendingTeam then
		self.hubStatus.Text = message
	end
end

-- Puts the lobby on the home page and walks into it. If the room cannot be drawn the plain turf stays.
function MainMenu:_mountLobby()
	local lobby = self.options.lobby
	if not (lobby and self.options.LobbyView) then
		return false
	end
	local ok, failure = pcall(function()
		local view = self.options.LobbyView.new(self.lobbyHost, {
			nameOf = self.options.nameOf,
			onSelect = self.options.profile and function(userId)
				if self.page == "home" then
					self.options.profile:open(userId)
				end
			end or nil,
			cosmeticOf = self.options.cosmeticOf,
			playerRadius = lobby.playerRadius,
			ballRadius = lobby.ballRadius,
		})
		self.lobbyView = view
		lobby:attachView(view)
		lobby.onBeltLevel = function(level)
			view:setBeltLevel(level)
		end
		lobby.onRecents = function(saved)
			self:_mergeEmoteRecents(saved)
		end
		lobby.onFull = function()
			self:_lobbyNotice("LOBBY LLENO (8/8) · aun puedes darle a JUGAR")
		end
		lobby.onBusy = function()
			self:_lobbyNotice("")
		end
		lobby.onFailed = function()
			self:_lobbyNotice("No se pudo entrar al lobby. Puedes jugar igualmente.")
		end
	end)
	if not ok then
		warn("Simple Soccer lobby view failed: " .. tostring(failure))
		return false
	end
	lobby:enter()
	return true
end

function MainMenu:_unmountLobby()
	local lobby = self.options.lobby
	if lobby then
		lobby.onBeltLevel = nil
		lobby.onRecents = nil
		if lobby:isInside() then
			lobby:leave()
		end
		lobby:detachView()
	end
	if self.lobbyView then
		self.lobbyView:destroy()
		self.lobbyView = nil
	end
end

function MainMenu:_buildTeamCard(page, team, x)
	local style = TEAMS[team]
	local card, colorState = button(page, team == "red" and "RedTeam" or "BlueTeam", "", x, 0.52, 0.29, 0.52, {
		idle = style.color,
		hover = style.hover,
	}, Palette.text, 10)
	local cardOutline = outline(card, Palette.text, 0.6, 2)

	local disc = frame(card, "TeamDisc", 0.5, 0.23, 0.4, 0.3, style.hover)
	create("UIAspectRatioConstraint", disc, { AspectRatio = 1 })
	create("UICorner", disc, { CornerRadius = UDim.new(1, 0) })
	local discOutline = outline(disc, Palette.text, 0.1, 4)
	disc.ZIndex = 4

	label(card, "TeamName", style.name, 0.5, 0.49, 0.86, 0.17, Palette.text, 52, Enum.Font.GothamBlack).ZIndex = 4
	local count = label(card, "TeamCount", "0 / 4 JUGADORES", 0.5, 0.63, 0.86, 0.07, Palette.text, 18)
	count.ZIndex = 4

	local pips = {}
	for index = 1, 4 do
		local pip = frame(card, "Slot" .. index, 0.5 + (index - 2.5) * 0.13, 0.73, 0.075, 0.07, Palette.text, 0.75)
		create("UIAspectRatioConstraint", pip, { AspectRatio = 1 })
		create("UICorner", pip, { CornerRadius = UDim.new(1, 0) })
		pip.ZIndex = 4
		pips[index] = pip
	end

	local teamName = card:FindFirstChild("TeamName")
	local action = label(card, "TeamAction", "UNIRME", 0.5, 0.875, 0.82, 0.12, Palette.buttonText, 22)
	create("UIPadding", action, {
		PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
	})
	action.BackgroundTransparency = 0
	action.BackgroundColor3 = Palette.button
	action.ZIndex = 4
	round(action, 10)

	local pop = card:FindFirstChildOfClass("UIScale")
	card.Activated:Connect(function()
		self:chooseTeam(team)
	end)
	self.cards[team] = { card = card, count = count, pips = pips, action = action, scale = pop, players = 0, bots = 0, teamName = teamName, disc = disc, colorState = colorState,
		outlines = { cardOutline, discOutline } }
end

function MainMenu:_buildTeams()
	local page = frame(self.backdrop, "TeamPage", 1.5, 0.5, 1, 1, Palette.panel, 0.34)
	page.Visible = false
	self.teams = page

	label(page, "TeamTitle", "ELIGE TU EQUIPO", 0.5, 0.12, 0.7, 0.1, Palette.text, 48, Enum.Font.GothamBlack)
	label(page, "TeamSubtitle", "Partido 4 contra 4", 0.5, 0.2, 0.6, 0.045, Palette.muted, 18, Enum.Font.GothamMedium)
	self.cards = {}
	self:_buildTeamCard(page, "red", 0.34)
	self:_buildTeamCard(page, "blue", 0.66)
	self.themeHint = label(page, "TeamThemeHint", THEME_HINT, 0.5, 0.81, 0.84, 0.04, Palette.muted, 13, Enum.Font.GothamMedium)

	self.status = label(page, "TeamStatus", "", 0.5, 0.86, 0.8, 0.045, Palette.muted, 16, Enum.Font.GothamMedium)
	self.backButton = button(page, "BackButton", "VOLVER", 0.5, 0.93, 0.18, 0.075, {
		idle = Palette.quiet,
		hover = Palette.quietHover,
	}, Palette.text, 18)
	outline(self.backButton, Palette.line, 0.6, 1.2)
	self.backButton.Activated:Connect(function()
		if self.roomTarget then
			self:showBrowser()
		else
			self:showHome()
		end
	end)
end

-- "Jugar" leads here: the list of public rooms or, once in one, its waiting room.
function MainMenu:_buildRooms()
	if self.roomsReady or self.roomsBuilding or self.closed or not self.rooms then return end
	self.roomsBuilding = true
	task.spawn(function()
		local net, model = self.rooms.net, self.rooms.model
		local ok, failure = pcall(function()
			local page = frame(self.backdrop, "RoomsPage", 1.5, 0.5, 1, 1, Palette.panel, 0.34)
			page.Visible = false
			self.roomsPage = page
			self.browser = self.options.RoomBrowserView.new({
				parent = page,
				palette = Palette,
				onCreate = function()
					net:create()
				end,
				onPlay = function(roomId)
					local room = model:room(roomId)
					if room and room.isPrivate then
						if room.lock == "password" or room.lock == "both" then
							model.message = nil
							self.private:prefill(room.code)
							self.privateOpen = true
							self:_renderRooms()
						else
							net:privateJoin(room.code)
						end
						return
					end
					net:join(roomId, "player")
				end,
				onWatch = function(roomId)
					if net:watch(roomId) then
						local room = model:room(roomId)
						self.preview:reset(room and room.name)
						self.wantUnwatch = false
						self:_renderRooms()
					end
				end,
				onBack = function()
					self:showHome()
				end,
				onPrivate = function()
					if model.private then
						net:privateExit()
					else
						model.message = nil
						self.privateOpen = true
						self:_renderRooms()
					end
				end,
			})
		end)
		if ok and not self.closed then
			task.wait()
			ok, failure = pcall(function()
				self.private = self.options.PrivateRoomView.new({
					parent = self.roomsPage,
					palette = Palette,
					onCreate = function(friendsOnly, password)
						net:privateCreate(friendsOnly, password)
					end,
					onJoin = function(code, password)
						net:privateJoin(code, password)
					end,
					onBack = function()
						model.message = nil
						self.privateOpen = false
						self:_renderRooms()
					end,
				})
			end)
		end
		if ok and not self.closed then
			task.wait()
			ok, failure = pcall(function()
				self.preview = self.options.RoomPreviewView.new({
					parent = self.roomsPage,
					palette = Palette,
					onClose = function()
						self:_stopWatching()
					end,
					onFull = function()
						if model.watching and net:join(model.watching, "spectator") then
							self:_stopWatching()
						end
					end,
				})
			end)
		end
		if ok and not self.closed then
			task.wait()
			ok, failure = pcall(function()
				self.waiting = self.options.RoomWaitingView.new({
					parent = self.roomsPage,
					palette = Palette,
					onTeam = function(team)
						net:setTeam(team)
					end,
					onStart = function()
						net:start()
					end,
					onLeave = function()
						net:leave()
					end,
					onEnter = function()
						self:_enterRoom({ roomId = model.myRoomId })
					end,
				})
			end)
		end

		if not ok or self.closed then
			if self.unsubscribeRooms then
				self.unsubscribeRooms()
				self.unsubscribeRooms = nil
			end
			if self.roomsPage then
				self.roomsPage:Destroy()
			end
			self.roomsPage = nil
			self.browser, self.private, self.preview, self.waiting = nil, nil, nil, nil
			self.roomsBuilding = false
			self.pendingBrowser = false
			if not self.closed then
				self.roomsBuildFailed = true
				warn("Simple Soccer room UI failed to build: " .. tostring(failure))
			end
			return
		end

		self.unsubscribeRooms = model:subscribe(function()
			self.roomsDirty = true
		end)
		self.roomsReady = true
		self.roomsBuilding = false
		self.roomsDirty = true
		local rendered, renderFailure = pcall(function()
			self:_renderRooms()
		end)
		if not rendered then
			warn("Simple Soccer room UI initial render failed: " .. tostring(renderFailure))
		end
		if self.pendingBrowser then
			self.pendingBrowser = false
			self:showBrowser()
		end
	end)
end

function MainMenu:_ensureRooms()
	if self.roomsReady then return true end
	if not self.roomsBuildFailed then
		self:_buildRooms()
	end
	return false
end

-- Closes the preview at once; the order to the server is retried if it could not be sent yet.
function MainMenu:_stopWatching()
	local rooms = self.rooms
	if rooms and rooms.model.watching then
		self.wantUnwatch = not rooms.net:watch(nil)
		if self.wantUnwatch then
			rooms.model:setWatching(nil)
		end
		if self.roomsReady then
			self:_renderRooms()
		end
	end
end

function MainMenu:_renderRooms()
	if not self.roomsReady or not self.roomsPage then return end
	local model = self.rooms.model
	self.roomsDirty = false
	local mine = model:myRoom()
	local watching = mine == nil and model.watching ~= nil
	if mine or watching or model.private then
		self.privateOpen = false
	end
	local private = self.privateOpen == true
	self.preview:setVisible(watching)
	self.private:setVisible(private)
	self.browser:setVisible(mine == nil and not watching and not private)
	if private then
		self.private:render(model)
	elseif mine == nil and not watching then
		self.browser:render(model)
	end
	self.waiting:render(mine, model.message)
	if self.roomTarget then
		if model.myRoomId == self.roomTarget then
			self:_refreshRoomRoster()
		elseif not self.pendingTeam and self.page == "teams" then
			-- The room ended while the side was being chosen.
			self:showBrowser()
		end
	end
end

-- On the team page of a room, the cards count that room's match, not the default one.
function MainMenu:_refreshRoomRoster()
	local room = self.rooms.model:room(self.roomTarget)
	local roster = room and room.roster or {}
	self:setRoster(roster.red, roster.blue, roster.redBots, roster.blueBots)
	self.roomTheme = room and room.theme or nil
	self.refreshTheme()
end

-- Goes from the room to its pitch: with a side the seat is requested at once, otherwise it is chosen first.
function MainMenu:_enterRoom(entry)
	if self.closed or self.pendingTeam or not entry.roomId then
		return
	end
	self:showTeams(entry.roomId)
	if entry.team then
		self.retryAt = 0
		self:chooseTeam(entry.team)
	end
end

function MainMenu:_updateRooms(dt)
	if not self.rooms then
		return
	end
	local net, model = self.rooms.net, self.rooms.model
	local now = os.clock()
	if not model.pending then
		self.roomPendingSince = nil
	elseif not self.roomPendingSince then
		self.roomPendingSince = now
	elseif now - self.roomPendingSince > ROOM_TIMEOUT then
		self.roomPendingSince = nil
		model:applyResult({ ok = false })
	end
	if self.wantReservation and net:requestReservation() then
		self.wantReservation = false
	end
	-- What kind of server this is; asked until answered (a private server checks the arrival first).
	if model.private == nil and now >= (self.nextPrivateAsk or 0) and net:requestPrivateStatus() then
		self.nextPrivateAsk = now + 2
	end
	-- Arriving at a private server opens its room straight away, once.
	if model.private and not model.privateShown and (self.page == "home" or self.page == "browser") then
		model.privateShown = true
		self:showBrowser()
	end
	if self.resumeButton then
		local offer = model:resumeOffer(now)
		self.resumeButton.Visible = offer ~= nil
		if offer then
			local caption = offer.travelling and "VOLVIENDO A TU PARTIDO..."
				or string.format("VOLVER A TU PARTIDO · %d s", offer.seconds)
			if self.resumeButton.Text ~= caption then
				self.resumeButton.Text = caption
			end
		end
	end
	if model.resumeError and self.hubStatus then
		self.hubStatus.Text = model.resumeError
		model.resumeError = nil
	end
	if self.wantRoomList and net:requestList() then
		self.wantRoomList = false
	end
	self:_updateQuickPlay()
	if self.wantUnwatch and not model.watching and net:watch(nil) then
		self.wantUnwatch = false
	end
	if self.roomsPage and self.page == "browser" and model.watching then
		self.preview:update(dt, model.preview)
	end
	-- A rotation or window resize redraws the room screens.
	local screen = self.backdrop.AbsoluteSize
	if screen.X ~= self.roomsWidth or screen.Y ~= self.roomsHeight then
		self.roomsWidth, self.roomsHeight = screen.X, screen.Y
		self.roomsDirty = true
	end
	if self.roomsReady and self.roomsPage and (self.roomsDirty or (self.page == "browser" and self.browser.page.Visible and self.browser:needsLayout())) then
		self:_renderRooms()
	end
	local watched = model:takeSpectate()
	if watched and self.options.onSpectate then
		local room = model:room(watched)
		self.options.onSpectate(watched, room and room.name)
		return
	end
	local entry = model:takeEntry()
	if entry then
		self:_enterRoom(entry)
	end
end

function MainMenu:showBrowser()
	if self.closed or self.pendingTeam or self.page == "browser" or not self.rooms then
		return
	end
	local fromTeams = self.page == "teams"
	if not self:_ensureRooms() then
		self.pendingBrowser = true
		return
	end
	self.pendingBrowser = false
	self.page = "browser"
	UiFeedback.play("slide")
	self.pageChangedAt = os.clock()
	if self.roomTarget then
		self.roomTarget = nil
		self.refreshDefaultRoster()
	end
	self.wantRoomList = true
	-- Build the room rows while the page is hidden, before the first animated frame.
	self:_renderRooms()
	local token = self:_beginPageTransition()
	self.roomsPage.Position = UDim2.fromScale(fromTeams and -0.5 or 1.5, 0.5)
	self.roomsPage.Visible = true
	self:_tweenPage(self.home, UDim2.fromScale(-0.5, 0.5), token)
	if self.teams then
		self:_tweenPage(self.teams, UDim2.fromScale(1.5, 0.5), token)
	end
	self:_tweenPage(self.roomsPage, UDim2.fromScale(0.5, 0.5), token)
end

function MainMenu:_beginPageTransition()
	self.transitionToken = (self.transitionToken or 0) + 1
	self.pageTweens = self.pageTweens or {}
	for _, animation in pairs(self.pageTweens) do
		animation:Cancel()
	end
	table.clear(self.pageTweens)
	return self.transitionToken
end

function MainMenu:_tweenPage(page, goalPosition, token, onComplete)
	if not page or not page.Parent then
		return nil
	end
	local previous = self.pageTweens[page]
	if previous then
		previous:Cancel()
	end
	local animation = TweenService:Create(page,
		TweenInfo.new(0.56, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ Position = goalPosition })
	self.pageTweens[page] = animation
	animation.Completed:Connect(function(state)
		if self.pageTweens[page] == animation then
			self.pageTweens[page] = nil
		end
		if state == Enum.PlaybackState.Completed and token == self.transitionToken and onComplete then
			onComplete()
		end
	end)
	animation:Play()
	return animation
end

function MainMenu:_hideRooms(x, token)
	self.privateOpen = false
	local page = self.roomsPage
	if not page or not page.Visible then
		return
	end
	token = token or self:_beginPageTransition()
	self:_tweenPage(page, UDim2.fromScale(x, 0.5), token, function()
		if self.page ~= "browser" then
			page.Visible = false
		end
	end)
end

-- Landscape puts the panel beside the showcase; portrait stacks the showcase above it.
function MainMenu:_applyOrientation()
	local size = self.gui.AbsoluteSize
	local portrait = size ~= nil and size.Y > size.X
	local short = size ~= nil and size.Y > 0 and size.Y < 480
	if portrait == self.portrait and short == self.short then return end
	self.portrait = portrait
	self.short = short
	-- Distances from the bottom edge, in pixels: online line, button, resume order, notices.
	local gap = short and 6 or 14
	local lift = short and 12 or 38
	-- A portrait phone has the kick button at the bottom right: the dock sits above it instead of behind it.
	if portrait and UserInputService.TouchEnabled then
		lift += 96
	end
	local dockHeight = short and 54 or 66
	local pad = short and 6 or 8
	if portrait then
		self.panel.Position = UDim2.new(0.05, 0, 0, 152)
		self.panel.Size = UDim2.fromScale(0.9, 0.13)
	else
		self.panel.Position = UDim2.new(0, 24, 0, short and 70 or 78)
		self.panel.Size = UDim2.fromScale(short and 0.34 or 0.32, short and 0.25 or 0.22)
	end
	-- Quick play is constrained to 16:9 and sits in the exact centre; the square tiles hang around it:
	-- TIENDA and MOCHILA to its left, SALAS to its right. The dock is as wide as the longer side doubled, so
	-- quick play stays centred under the title whichever tiles exist.
	local tile = dockHeight
	local quickWidth = dockHeight * 16 / 9
	local gapPx = 10
	local left = {}
	if self.shopButton then table.insert(left, self.shopButton) end
	if self.inventoryButton then table.insert(left, self.inventoryButton) end
	local right = { self.listButton }
	if self.gesturesButton then table.insert(right, self.gesturesButton) end
	local perSide = math.max(#left, #right)
	-- A narrow screen (an upright phone) shrinks the tiles, never quick play, so the dock always fits.
	local room = (size ~= nil and size.X > 0) and (size.X - 24 - 2 * pad) or math.huge
	if quickWidth + 2 * perSide * (tile + gapPx) > room then
		gapPx = 8
		tile = math.clamp(math.floor((room - quickWidth) / (2 * perSide) - gapPx), 40, dockHeight)
	end
	local reach = perSide * (tile + gapPx)
	local barHeight = dockHeight + 2 * pad
	self.playDock.Size = UDim2.fromOffset(quickWidth + 2 * reach + 2 * pad, barHeight)
	local centre = pad + reach + quickWidth / 2
	self.playButton.AnchorPoint = Vector2.new(0.5, 0.5)
	self.playButton.Position = UDim2.new(0, centre, 0.5, 0)
	self.playButton.Size = UDim2.fromOffset(quickWidth, dockHeight)
	for index, item in ipairs(left) do
		item.AnchorPoint = Vector2.new(1, 0.5)
		item.Size = UDim2.fromOffset(tile, tile)
		item.Position = UDim2.new(0, centre - quickWidth / 2 - gapPx - (index - 1) * (tile + gapPx), 0.5, 0)
	end
	for index, item in ipairs(right) do
		item.AnchorPoint = Vector2.new(0, 0.5)
		item.Size = UDim2.fromOffset(tile, tile)
		item.Position = UDim2.new(0, centre + quickWidth / 2 + gapPx + (index - 1) * (tile + gapPx), 0.5, 0)
	end
	if short and not portrait then
		-- A low landscape screen has no room for a line under the dock: it goes to the bottom left corner.
		self.playersOnline.AnchorPoint = Vector2.new(0, 1)
		self.playersOnline.Size = UDim2.new(0, 200, 0.04, 0)
		self.playersOnline.Position = UDim2.new(0, 24, 1, -gap - 4)
	else
		self.playersOnline.AnchorPoint = Vector2.new(0.5, 1)
		self.playersOnline.Size = UDim2.new(0.6, 0, 0.04, 0)
		self.playersOnline.Position = UDim2.new(0.5, 0, 1, -gap)
	end
	-- The gesture list stays at the lower left, out of the way of the lobby floor.
	if self.emotePanel then
		self.emotePanel.Position = UDim2.new(0, 22, 1, -(lift + 8))
	end
	self.playDock.Position = UDim2.new(0.5, 0, 1, -lift)
	if self.resumeButton then
		self.resumeButton.Position = UDim2.new(0.5, 0, 1, -(lift + barHeight + 8))
	end
	self.hubStatus.Position = UDim2.new(0.5, 0, 1, -(lift + barHeight + (short and 26 or 36)))
	if self.settingsButton then
		self:_layoutHubHeader(portrait)
	end
end

-- The brand panel slides in toward wherever the current orientation put it.
function MainMenu:_enterHubPanel()
	local goal = self.panel.Position
	-- A short slide that never leaves the screen, so the title is never cut at the edge.
	self.panel.Position = goal - UDim2.fromOffset(14, 0)
	tween(self.panel, 0.42, { Position = goal }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
end

-- The intro texts (title, stripes, players online) are there while the lobby loads; once the player first moves
-- they fade out over INTRO_FADE seconds, as if the game had finished loading.
local INTRO_FADE = 2.5
local INTRO_MOVE = 4 -- world units the disc must travel before the fade starts

function MainMenu:_collectIntro()
	local list = {}
	local function add(object, property)
		table.insert(list, { object = object, property = property, base = object[property] })
	end
	local function walk(root)
		for _, object in ipairs({ root, table.unpack(root:GetDescendants()) }) do
			if object:IsA("TextLabel") or object:IsA("TextButton") then
				add(object, "TextTransparency")
				add(object, "TextStrokeTransparency")
			elseif object:IsA("UIStroke") then
				add(object, "Transparency")
			elseif object:IsA("ImageLabel") then
				add(object, "ImageTransparency")
			elseif object:IsA("Frame") then
				add(object, "BackgroundTransparency")
			end
		end
	end
	walk(self.panel)
	walk(self.playersOnline)
	return list
end

function MainMenu:_fadeIntro(now)
	if self.introDone then
		return
	end
	local lobby = self.options.lobby
	local x, y = lobby and lobby.localX, lobby and lobby.localY
	if not self.introStart then
		if type(x) ~= "number" or type(y) ~= "number" then
			return
		end
		self.introOrigin = self.introOrigin or { x = x, y = y }
		if math.abs(x - self.introOrigin.x) + math.abs(y - self.introOrigin.y) < INTRO_MOVE then
			return
		end
		self.introStart = now
		self.introItems = self:_collectIntro()
	end
	local progress = math.clamp((now - self.introStart) / INTRO_FADE, 0, 1)
	for _, item in ipairs(self.introItems) do
		item.object[item.property] = item.base + (1 - item.base) * progress
	end
	if progress >= 1 then
		self.introDone = true
		self.panel.Visible = false
		self.playersOnline.Visible = false
	end
end

-- The number of players stays current.
function MainMenu:_animateHome(now)
	if self.page ~= "home" then
		return
	end
	self:_fadeIntro(now)
	if now >= (self.nextOnlineAt or 0) then
		self.nextOnlineAt = now + 1
		local count = #Players:GetPlayers()
		local text = count == 1 and "1 jugador en línea" or string.format("%d jugadores en línea", count)
		if self.playersOnline.Text ~= text then
			self.playersOnline.Text = text
		end
	end
end

--[[
	options: playerGui, lab, lobby (LobbyClient), LobbyView, nameOf(userId), cosmeticOf, shop, settings, rooms,
	onJoin(team) is called when the player picks a side.
]]
function MainMenu.new(options)
	local self = setmetatable({
		options = options,
		page = "home",
		pageChangedAt = 0,
		transitionToken = 0,
		pageTweens = {},
		roomsBuilding = false,
		roomsReady = false,
		pendingBrowser = false,
		pendingTeam = nil,
		pendingSince = 0,
		retryAt = 0,
		connections = {},
	}, MainMenu)

	self.gui = create("ScreenGui", options.playerGui, {
		Name = "SimpleSoccerMainMenu",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 15,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	self.backdrop = create("Frame", self.gui, {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = rgb(255, 255, 255),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	create("UIGradient", self.backdrop, {
		Color = ColorSequence.new(Palette.backdropTop, Palette.backdropBottom),
		Rotation = 90,
	})

	-- options.rooms = { model = RoomBrowserModel, net = RoomBrowserNet }; it outlives each menu instance.
	self.rooms = options.rooms
	self.wantReservation = self.rooms ~= nil
	self:_buildHubHome()
	self:_buildTeams()
	self:_applyOrientation()
	self:_mountLobby()
	table.insert(self.connections, UserInputService.InputBegan:Connect(function(input, processed)
		self:_onKey(input, processed)
	end))
	self:_enterHubPanel()

	local function refreshRoster()
		if self.roomTarget then
			return
		end
		self:setRoster(
			options.lab:GetAttribute("RosterRed"),
			options.lab:GetAttribute("RosterBlue"),
			options.lab:GetAttribute("RosterRedBots"),
			options.lab:GetAttribute("RosterBlueBots")
		)
	end
	local function refreshTheme()
		-- On a room's team page the cards wear that room's colours.
		self:setTheme(self.roomTheme or options.lab:GetAttribute("TeamColorTheme"))
	end
	table.insert(self.connections, options.lab:GetAttributeChangedSignal("TeamColorTheme"):Connect(refreshTheme))
	refreshTheme()
	for _, attribute in ipairs({ "RosterRed", "RosterBlue", "RosterRedBots", "RosterBlueBots" }) do
		table.insert(self.connections, options.lab:GetAttributeChangedSignal(attribute):Connect(refreshRoster))
	end
	self.refreshTheme = refreshTheme
	self.refreshDefaultRoster = function()
		self.roomTheme = nil
		refreshRoster()
		refreshTheme()
	end
	refreshRoster()
	if options.player then
		local function refreshMoney()
			self:_refreshMoney()
		end
		table.insert(self.connections,
			options.player:GetAttributeChangedSignal("SimpleSoccerMoney"):Connect(refreshMoney))
		table.insert(self.connections,
			options.player:GetAttributeChangedSignal("SimpleSoccerMoneyReady"):Connect(refreshMoney))
		self:_refreshMoney()
	end
	return self
end

function MainMenu:_refreshCards()
	for team, entry in pairs(self.cards) do
		local full = entry.players >= 4 and (entry.bots or 0) == 0
		local replaceBot = entry.players >= 4 and (entry.bots or 0) > 0
		entry.count.Text = tostring(entry.players) .. " / 4 JUGADORES"
		for index, pip in ipairs(entry.pips) do
			pip.BackgroundTransparency = index <= entry.players and 0 or 0.75
		end
		local available = not full and self.pendingTeam == nil
		entry.card.Active = available
		entry.card.BackgroundColor3 = (full and Palette.disabled) or TEAMS[team].color
		local ink = (full and Palette.text) or TEAMS[team].ink
		entry.teamName.TextColor3 = ink
		entry.count.TextColor3 = ink
		for _, pip in ipairs(entry.pips) do
			pip.BackgroundColor3 = ink
		end
		for _, stroke in ipairs(entry.outlines) do
			stroke.Color = ink
		end
		entry.action.BackgroundColor3 = (full and Palette.muted) or Palette.button
		entry.action.BackgroundTransparency = full and 0.45 or 0
		if self.pendingTeam == team then
			entry.action.Text = "ENTRANDO..."
		elseif replaceBot then
			entry.action.Text = "CAMBIAR BOT"
		elseif full then
			entry.action.Text = "LLENO"
		else
			entry.action.Text = "UNIRME"
		end
	end
	self.backButton.Visible = self.pendingTeam == nil
end

function MainMenu:setTheme(theme)
	local chosen = TEAM_THEMES[theme] and theme or "redBlue"
	TEAMS = TEAM_THEMES[chosen]
	for team, entry in pairs(self.cards or {}) do
		local style = TEAMS[team]
		entry.teamName.Text = style.name
		entry.card.BackgroundColor3 = style.color
		entry.disc.BackgroundColor3 = style.hover
		entry.colorState.idle = style.color
		entry.colorState.hover = style.hover
		entry.colorState.pressed = style.color
	end
	if self.cards then
		self:_refreshCards()
	end
	if self.themeHint then
		if not TEAM_THEMES[theme] then
			self.themeHint.Text = THEME_HINT -- nobody has voted yet
		elseif chosen == "blackWhite" then
			self.themeHint.Text = "LOS JUGADORES ELIGIERON NEGRO Y BLANCO"
		else
			self.themeHint.Text = "LOS JUGADORES ELIGIERON ROJO Y AZUL"
		end
	end
end

function MainMenu:setRoster(red, blue, redBots, blueBots)
	red = type(red) == "number" and red or 0
	blue = type(blue) == "number" and blue or 0
	redBots = type(redBots) == "number" and redBots or 0
	blueBots = type(blueBots) == "number" and blueBots or 0
	self.cards.red.players, self.cards.blue.players = red, blue
	self.cards.red.bots, self.cards.blue.bots = redBots, blueBots
	self.roster = { red = red, blue = blue, redBots = redBots, blueBots = blueBots }
	self:_refreshCards()
end

-- `notice` is shown over the room until something replaces it (e.g. the result of the match just played).
-- Post-match return goes to the lobby on the home page.
function MainMenu:showLobby(notice)
	if self.closed or self.pendingTeam then return end
	if self.hubStatus then
		self.hubStatus.Text = type(notice) == "string" and notice ~= ""
			and notice or ""
	end
	self:showHome()
end

-- roomId: the public room whose match is being entered; nil means the default match.
function MainMenu:showTeams(roomId)
	if self.closed then
		return
	end
	if roomId then
		self.roomTarget = roomId
		self:_refreshRoomRoster()
	end
	if self.page == "teams" then
		return
	end
	self:_stopWatching()
	local token = self:_beginPageTransition()
	self:_hideRooms(-0.5, token)
	self.page = "teams"
	UiFeedback.play("slide")
	self.pageChangedAt = os.clock()
	self.status.Text = ""
	self.teams.Visible = true
	if self.lobbyPage then
		self.lobbyPage.Visible = false
	end
	self.teams.Position = UDim2.fromScale(1.5, 0.5)
	self:_tweenPage(self.home, UDim2.fromScale(-0.5, 0.5), token)
	self:_tweenPage(self.teams, UDim2.fromScale(0.5, 0.5), token)
	local delaySeconds = 0.08
	for _, team in ipairs({ "red", "blue" }) do
		local scale = self.cards[team].scale
		scale.Scale = 0.96
		tween(scale, 0.32, { Scale = 1 }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, delaySeconds)
		delaySeconds = delaySeconds + 0.06
	end
	self:_refreshCards()
end

function MainMenu:showHome()
	if self.page == "home" or self.pendingTeam or self.closed or self.page == "lobby" then
		return
	end
	self:_stopWatching()
	local token = self:_beginPageTransition()
	self:_hideRooms(1.5, token)
	self.page = "home"
	UiFeedback.play("back")
	self.pageChangedAt = os.clock()
	if self.roomTarget then
		self.roomTarget = nil
		self.refreshDefaultRoster()
	end
	self:_tweenPage(self.home, UDim2.fromScale(0.5, 0.5), token)
	self:_tweenPage(self.teams, UDim2.fromScale(1.5, 0.5), token)
end

-- B / Back navigation for controller users. It only changes the current menu layer;
-- joining/leaving a room remains an explicit action on that room's own controls.
function MainMenu:back()
	if self.closed or self.pendingTeam then
		return false
	end
	if self.privateOpen then
		self.privateOpen = false
		if self.rooms and self.rooms.model then
			self.rooms.model.message = nil
		end
		self:_renderRooms()
		return true
	end
	if self.page == "teams" then
		if self.roomTarget then
			self:showBrowser()
		else
			self:showHome()
		end
		return true
	elseif self.page == "browser" then
		self:showHome()
		return true
	elseif self.page == "lobby" then
		self:leaveLobby()
		return true
	end
	return false
end

function MainMenu:chooseTeam(team)
	local entry = self.cards[team]
	local now = os.clock()
	if self.closed or self.page ~= "teams" or self.pendingTeam
		or (entry.players >= 4 and (entry.bots or 0) == 0) or now < self.retryAt then
		return false
	end
	self.pendingTeam = team
	self.pendingSince = now
	self.status.Text = "Pidiendo plaza en el equipo " .. TEAMS[team].name .. "..."
	self:_refreshCards()
	self.options.onJoin(team, self.options.getTeamPreference and self.options.getTeamPreference() or "both")
	return true
end

function MainMenu:_cancelJoin(message)
	self.pendingTeam = nil
	self.retryAt = os.clock() + RETRY_COOLDOWN
	self.status.Text = message
	self:_refreshCards()
end

function MainMenu:onJoined()
	self.status.Text = "Entrando a la cancha..."
end

function MainMenu:onFull()
	local name = self.pendingTeam and TEAMS[self.pendingTeam].name
	if name then
		self:_cancelJoin("El equipo " .. name .. " ya está completo. Elige otro o espera una plaza.")
	end
end

function MainMenu:onBusy()
	if self.pendingTeam then
		self:_cancelJoin("El servidor está preparando tu plaza. Inténtalo de nuevo.")
	end
end

function MainMenu:onRejected()
	if self.pendingTeam then
		self:_cancelJoin("No se pudo validar el equipo. Vuelve a seleccionarlo.")
	end
end

-- Called every rendered frame while the menu is open.
function MainMenu:update(dt)
	if self.closed then
		return
	end
	local now = os.clock()
	self:_applyOrientation()
	self:_animateHome(now)
	-- Running on the treadmill: no JUGAR button, and E belongs to the belt speed.
	local running = self:_onTreadmill()
	if self.playDock.Visible == running then
		self.playDock.Visible = not running
	end
	if self.pendingTeam and now - self.pendingSince > JOIN_TIMEOUT then
		self:_cancelJoin("La conexión tardó demasiado. Inténtalo de nuevo.")
	end
	self:_updateRooms(dt)
end

-- Fades through the chosen team colour into the match, then removes the menu.
function MainMenu:close(onCovered)
	if self.closed then
		return
	end
	self.closed = true
	if self.options.profile then
		self.options.profile:close()
	end
	self:_beginPageTransition()
	if self.unsubscribeRooms then
		self.unsubscribeRooms()
	end
	self:_unmountLobby()
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	local style = TEAMS[self.pendingTeam or "red"]
	local curtain = frame(self.gui, "MatchCurtain", 0.5, 0.5, 1, 1, style.color, 1)
	curtain.ZIndex = 100
	tween(curtain, 0.25, { BackgroundTransparency = 0 })
	task.delay(0.27, function()
		self.backdrop:Destroy()
		onCovered()
		tween(curtain, 0.4, { BackgroundTransparency = 1 })
		task.delay(0.45, function()
			self.gui:Destroy()
		end)
	end)
end

return MainMenu
