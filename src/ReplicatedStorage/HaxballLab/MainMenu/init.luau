-- Main menu: Hub home page, the public room browser behind "Jugar" (with its waiting room) and the team page.
-- Presentation only. The server still decides whether a slot is available.
local Players = game:GetService("Players")
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))
local TweenService = game:GetService("TweenService")

local MainMenu = {}
MainMenu.__index = MainMenu

local JOIN_TIMEOUT = 10
-- A room order without an answer is given up so the buttons never stay locked.
local ROOM_TIMEOUT = 6
-- The server ignores control requests closer than 15 ticks apart.
local RETRY_COOLDOWN = 0.35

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
	lobby = rgb(157, 182, 139),
	lobbyHover = rgb(173, 195, 157),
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

-- The home screen over the 3D plaza, in the colours of its scoreboard and its pitch.
local HomeColors = {
	ink = rgb(18, 26, 36),
	card = rgb(28, 38, 50),
	cardHover = rgb(44, 58, 74),
	gold = rgb(247, 196, 72),
	text = rgb(248, 250, 244),
	red = rgb(214, 76, 66),
	blue = rgb(62, 118, 212),
	play = rgb(46, 184, 84),
	playHover = rgb(60, 204, 98),
	playPressed = rgb(36, 156, 70),
	playEdge = rgb(22, 108, 52),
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

local function tween(object, seconds, goal, style, direction, delaySeconds)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out, 0,
		false, delaySeconds or 0)
	local animation = TweenService:Create(object, info, goal)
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

-- Kept dormant while the new room browser is being implemented; it documents the retired flow.
function MainMenu:_legacyLobbyEntry()
	if self:_mountLobby() and self.options.lobby then
		self.options.lobby:enter()
	end
end

function MainMenu:_buildHubHome()
	local home = frame(self.backdrop, "HomePage", 0.5, 0.5, 1, 1, Palette.panel, 1)
	self.home = home
	self.homeScale = create("UIScale", home, { Scale = 1 })

	-- The title floats over the sky; no box around it, so the plaza stays the picture.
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

	-- JUGAR: one big raised button at the bottom centre, breathing gently.
	local dock = frame(home, "PlayDock", 0.5, 1, 0.3, 0.16, HomeColors.ink, 1)
	dock.AnchorPoint = Vector2.new(0.5, 1)
	create("UISizeConstraint", dock, { MinSize = Vector2.new(230, 62), MaxSize = Vector2.new(360, 96) })
	self.playDock = dock
	self.playPulse = create("UIScale", dock, { Scale = 1 })
	local edge = frame(dock, "PlayEdge", 0.5, 0.56, 1, 0.88, HomeColors.playEdge, 0)
	round(edge, 22)
	outline(edge, HomeColors.ink, 0.35, 3)
	self.playButton = button(dock, "PlayButton", "JUGAR", 0.5, 0.44, 1, 0.88, {
		idle = HomeColors.play,
		hover = HomeColors.playHover,
		pressed = HomeColors.playPressed,
	}, HomeColors.text, 46)
	self.playButton.Font = Enum.Font.GothamBlack
	self.playButton.TextStrokeColor3 = HomeColors.playEdge
	self.playButton.TextStrokeTransparency = 0.2
	self.playButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 22)
	create("UIPadding", self.playButton, {
		PaddingTop = UDim.new(0.14, 0), PaddingBottom = UDim.new(0.14, 0),
	})
	local gloss = frame(self.playButton, "Gloss", 0.5, 0.02, 0.9, 0.2, HomeColors.text, 0.72)
	gloss.ZIndex = 4
	round(gloss, 10)
	self.playButton.Activated:Connect(function()
		if self.rooms then
			self:showBrowser()
		else
			self:showTeams()
		end
	end)

	-- Who is around, under the button.
	local online = label(home, "PlayersOnline", "", 0.5, 1, 0.6, 0.04, HomeColors.text, 15, Enum.Font.GothamBold)
	online.AnchorPoint = Vector2.new(0.5, 1)
	online.TextStrokeTransparency = 0.3
	self.playersOnline = online
	UiIcons.beside(online, "dot", 8, Color3.fromRGB(98, 200, 112))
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

	self.lobbyMoney = label(home, "HubWallet", "$0", 0.65, 0.08, 0.12, 0.05,
		Palette.text, 18, Enum.Font.GothamBlack)
	UiIcons.beside(self.lobbyMoney, "cash", 24)
	if self.options.shop then
		self.shopButton = self.options.shop:button(home, {
			Name = "ShopButton",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -174, 0, 22),
			Size = UDim2.fromOffset(126, 42),
			ZIndex = 6,
		})
	end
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
	local top = portrait and 66 or 22
	pin(self.settingsButton, 24, top, 170, 42)
	pin(self.shopButton, 206, top, 126, 42)
	if portrait then
		pin(self.lobbyMoney, 24, top + 48, 110, 28)
	else
		pin(self.lobbyMoney, 344, top + 6, 100, 30)
	end
end

function MainMenu:_buildHome()
	local home = frame(self.backdrop, "HomePage", 0.5, 0.5, 1, 1, Palette.panel, 1)
	self.home = home
	-- While the settings window is open the whole home page recedes (scale + the window's scrim).
	self.homeScale = create("UIScale", home, { Scale = 1 })
	if self.options.settings then
		self.options.settings:onToggle(function(isOpen)
			if not self.closed then
				tween(self.homeScale, isOpen and 0.35 or 0.25, { Scale = isOpen and 0.92 or 1 },
					Enum.EasingStyle.Quint)
			end
		end)
	end

	local panel = frame(home, "MenuPanel", 0.17, 0.5, 0.3, 0.88, Palette.panel)
	round(panel, 18)
	outline(panel, Palette.line, 0.72, 1.2)
	self.panel = panel

	label(panel, "Eyebrow", "FÚTBOL 2D  ·  4 CONTRA 4", 0.5, 0.16, 0.84, 0.045, Palette.muted, 15)
	label(panel, "GameTitle", "SIMPLE\nSOCCER GAME", 0.5, 0.3, 0.86, 0.2, Palette.text, 54, Enum.Font.GothamBlack)
	local divider = frame(panel, "Divider", 0.5, 0.435, 0.2, 0, Palette.line, 0.2)
	divider.Size = UDim2.new(0.2, 0, 0, 3)

	self.playButton = button(panel, "PlayButton", "JUGAR", 0.5, 0.56, 0.74, 0.12, {
		idle = Palette.button,
		hover = Palette.buttonHover,
		pressed = Palette.buttonPressed,
	}, Palette.buttonText, 28)
	self.playButton.Activated:Connect(function()
		self:showTeams()
	end)

	self.lobbyButton = button(panel, "LobbyButton", "LOBBY", 0.5, 0.70, 0.74, 0.082, {
		idle = Palette.lobby,
		hover = Palette.lobbyHover,
		pressed = Palette.quiet,
	}, Palette.buttonText, 21)
	self.lobbyButton.Activated:Connect(function()
		self:showLobby()
	end)

	-- Shop sits between the lobby entry and the settings button (Z opens it too).
	if self.options.shop then
		self.options.shop:button(panel, {
			Name = "ShopButton",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.775),
			Size = UDim2.fromScale(0.74, 0.072),
			ZIndex = 4,
		})
	end
	-- Settings remains the quietest option and sits below the shop entry.
	if self.options.settings then
		self.options.settings:menuButton(panel, 0.5, 0.865, 0.74, 0.062)
	end
	label(panel, "Footer", "SIMPLE SOCCER GAME  ·  4V4", 0.5, 0.94, 0.82, 0.03, Palette.muted, 11,
		Enum.Font.GothamMedium)

	local stage = frame(home, "ShowcaseStage", 0.66, 0.5, 0.63, 0.9, Palette.panel, 1)
	create("UIAspectRatioConstraint", stage, { AspectRatio = 840 / 540 })
	self.stage = stage

	self.playTitle = label(stage, "PlayTitle", "JUGADAS DE DEMOSTRACIÓN", 0.5, 0.045, 0.96, 0.075, Palette.text,
		30, Enum.Font.GothamBlack)
	self.playCaption = label(stage, "PlayCaption", "", 0.5, 0.113, 0.96, 0.048, Palette.muted, 16,
		Enum.Font.GothamMedium)

	-- 840x400 logical pitch inside an 840x540 stage.
	local pitch = frame(stage, "PhysicsPreviewPitch", 0.5, 0.15 + 400 / 540 / 2, 1, 400 / 540, rgb(116, 146, 92))
	pitch.ClipsDescendants = true
	round(pitch, 14)
	outline(pitch, Palette.line, 0.5, 1.4)
	self.pitch = pitch

	self.goalBanner = label(pitch, "GoalBanner", "¡GOL!", 0.5, 0.2, 0.26, 0.17, Palette.text, 52,
		Enum.Font.GothamBlack)
	self.goalBanner.BackgroundColor3 = Palette.red
	self.goalBanner.BackgroundTransparency = 0.08
	self.goalBanner.Visible = false
	self.goalBanner.ZIndex = 40
	round(self.goalBanner, 14)
	self.goalScale = create("UIScale", self.goalBanner, { Scale = 1 })

	self.cover = frame(pitch, "PlayFade", 0.5, 0.5, 1, 1, Palette.backdropBottom, 1)
	self.cover.ZIndex = 50

	self.playCounter = label(stage, "PlayCounter", "", 0.2, 0.945, 0.38, 0.048, Palette.muted, 14)
	self.dots = {}
	for index = 1, #self.plays do
		local dot = create("TextButton", stage, {
			Name = "PlayDot" .. index,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.97 - (#self.plays - index) * 0.05, 0.945),
			Size = UDim2.fromScale(0.032, 0.05),
			BackgroundColor3 = Palette.line,
			BackgroundTransparency = 0.7,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Selectable = true,
			Text = "",
			ZIndex = 3,
		})
		create("UIAspectRatioConstraint", dot, { AspectRatio = 1 })
		create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
		dot.Activated:Connect(function()
			if self.show then
				self.show:select(index)
				self.shownPlay = nil
			end
		end)
		self.dots[index] = dot
	end
end

-- The waiting room itself is mounted (LobbyView) only while this page is open; this builds the page frame
-- that will hold it, plus the controls that live outside the room.
function MainMenu:_buildLobby()
	local page = frame(self.backdrop, "LobbyPage", 1.5, 0.5, 1, 1, rgb(38, 42, 48), 0)
	page.Visible = false
	self.lobbyPage = page
	self.lobbyCards = {}
	self.lobbyHost = frame(page, "LobbyRoomHost", 0.5, 0.56, 0.97, 0.86, rgb(0, 0, 0), 1)
	self.lobbyStatus = label(page, "LobbyStatus", "", 0.5, 0.07, 0.4, 0.05, rgb(226, 230, 224), 17)
	self.lobbyMoney = label(page, "LobbyMoney", "$0", 0.15, 0.07, 0.26, 0.055,
		Palette.text, 20, Enum.Font.GothamBlack)
	self.lobbyMoney.TextXAlignment = Enum.TextXAlignment.Center
	UiIcons.beside(self.lobbyMoney, "cash", 26)
	local inset = game:GetService("GuiService"):GetGuiInset()
	if self.options.shop then
		self.options.shop:button(page, {
			Name = "ShopButton",
			Position = UDim2.new(1, -334, 0, inset.Y + 8),
			Size = UDim2.fromOffset(150, 44),
			ZIndex = 5,
		})
	end
	local back = create("TextButton", page, {
		Name = "LobbyBackButton",
		Position = UDim2.new(1, -176, 0, inset.Y + 8),
		Size = UDim2.fromOffset(112, 44),
		BackgroundColor3 = rgb(226, 238, 199),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "VOLVER",
		TextColor3 = Palette.buttonText,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		ZIndex = 5,
	})
	round(back, 12)
	back.Activated:Connect(function()
		self:leaveLobby()
	end)
	self.lobbyBack = back
	if self.options.settings then
		self.options.settings:gameButton(page, UDim2.new(1, -56, 0, inset.Y + 8))
	end
	local lobby = self.options.lobby
	if lobby then
		lobby.onFull = function()
			self:_lobbyNotice("SALA LLENA (8/8) · aun puedes unirte a la partida")
		end
		lobby.onBusy = function()
			self:_lobbyNotice("")
		end
		lobby.onFailed = function()
			self:_lobbyNotice("No se pudo entrar a la sala. Vuelve e inténtalo otra vez.")
		end
	end
end

function MainMenu:_refreshMoney()
	if not self.lobbyMoney or not self.options.player then
		return
	end
	local player = self.options.player
	-- Display the known starting balance immediately; the saved balance replaces
	-- it when the server finishes loading the profile.
	local balance = player:GetAttribute("SimpleSoccerMoney")
	if type(balance) ~= "number" then
		balance = 0
	end
	self.lobbyMoney.Text = "$" .. formatMoney(balance)
end

function MainMenu:_lobbyNotice(message)
	if self.lobbyStatus and not self.pendingTeam then
		self.lobbyStatus.Text = message
	end
end

-- The two team plates are drawn by LobbyView on the floor; this keeps their counts and repaints them.
function MainMenu:_initPlates()
	local roster = self.roster or {}
	self.lobbyCards = {
		red = { players = roster.red or 0, bots = roster.redBots or 0 },
		blue = { players = roster.blue or 0, bots = roster.blueBots or 0 },
	}
	self:_refreshPlates()
end

function MainMenu:_refreshPlates()
	if not (self.lobbyView and self.lobbyView.setPlates) then
		return
	end
	local info = {}
	for team, entry in pairs(self.lobbyCards or {}) do
		local style = TEAMS[team]
		local full = entry.players >= 4 and (entry.bots or 0) == 0
		local replaceBot = entry.players >= 4 and (entry.bots or 0) > 0
		info[team] = {
			name = style.name,
			color = style.color,
			ink = style.ink,
			text = tostring(entry.players) .. " / 4",
			hint = self.pendingTeam == team and "ENTRANDO..." or (full and "LLENO" or (replaceBot and "PISA: CAMBIAR BOT" or "PISA PARA UNIRTE")),
			enabled = not full,
		}
	end
	self.lobbyView:setPlates(info)
end

function MainMenu:_mountLobby()
	local lobby = self.options.lobby
	local ok, failure = pcall(function()
		local view = self.options.LobbyView.new(self.lobbyHost, {
			nameOf = self.options.nameOf,
			cosmeticOf = self.options.cosmeticOf,
			playerRadius = lobby and lobby.playerRadius,
			ballRadius = lobby and lobby.ballRadius,
		})
		self.lobbyView = view
		self:_initPlates()
		if lobby then
			lobby:attachView(view)
		end
	end)
	if not ok then
		warn("Simple Soccer lobby view failed: " .. tostring(failure))
		self:_lobbyNotice("No se pudo preparar la sala")
	end
	return ok
end

function MainMenu:_unmountLobby()
	if self.options.lobby then
		self.options.lobby:detachView()
	end
	if self.lobbyView then
		self.lobbyView:destroy()
		self.lobbyView = nil
	end
	self.lobbyCards = {}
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
	local page = frame(self.backdrop, "RoomsPage", 1.5, 0.5, 1, 1, Palette.panel, 0.34)
	page.Visible = false
	self.roomsPage = page
	local net, model = self.rooms.net, self.rooms.model
	self.browser = self.options.RoomBrowserView.new({
		parent = page,
		palette = Palette,
		onCreate = function()
			net:create()
		end,
		onPlay = function(roomId)
			local room = model:room(roomId)
			if room and room.isPrivate then
				-- A private room is another server: with a password the page asks for it, otherwise
				-- (friends only) the server checks the friendship and takes me there.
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
	self.private = self.options.PrivateRoomView.new({
		parent = page,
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
	self.preview = self.options.RoomPreviewView.new({
		parent = page,
		palette = Palette,
		onClose = function()
			self:_stopWatching()
		end,
		onFull = function()
			-- Watching the whole match is a membership of the room, without a seat.
			if model.watching and net:join(model.watching, "spectator") then
				self:_stopWatching()
			end
		end,
	})
	self.waiting = self.options.RoomWaitingView.new({
		parent = page,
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
	self.unsubscribeRooms = model:subscribe(function()
		self.roomsDirty = true
	end)
	self.roomsDirty = true
	self.wantReservation = true
end

-- Closes the preview at once; the order to the server is retried if it could not be sent yet.
function MainMenu:_stopWatching()
	local rooms = self.rooms
	if rooms and rooms.model.watching then
		self.wantUnwatch = not rooms.net:watch(nil)
		if self.wantUnwatch then
			rooms.model:setWatching(nil)
		end
		self:_renderRooms()
	end
end

function MainMenu:_renderRooms()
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
	if self.wantUnwatch and not model.watching and net:watch(nil) then
		self.wantUnwatch = false
	end
	if self.page == "browser" and model.watching then
		self.preview:update(dt, model.preview)
	end
	-- A rotation or window resize redraws the room screens.
	local screen = self.backdrop.AbsoluteSize
	if screen.X ~= self.roomsWidth or screen.Y ~= self.roomsHeight then
		self.roomsWidth, self.roomsHeight = screen.X, screen.Y
		self.roomsDirty = true
	end
	if self.roomsDirty or (self.page == "browser" and self.browser.page.Visible and self.browser:needsLayout()) then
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
	self.page = "browser"
	self.pageChangedAt = os.clock()
	if self.roomTarget then
		self.roomTarget = nil
		self.refreshDefaultRoster()
	end
	self.wantRoomList = true
	self.roomsPage.Visible = true
	self.roomsPage.Position = UDim2.fromScale(fromTeams and -0.5 or 1.5, 0.5)
	local style, direction = Enum.EasingStyle.Quint, Enum.EasingDirection.InOut
	tween(self.home, 0.45, { Position = UDim2.fromScale(-0.5, 0.5) }, style, direction)
	tween(self.teams, 0.45, { Position = UDim2.fromScale(1.5, 0.5) }, style, direction)
	tween(self.roomsPage, 0.45, { Position = UDim2.fromScale(0.5, 0.5) }, style, direction)
	self:_renderRooms()
end

-- Slides the rooms page out to the given side and hides it once another page is showing.
function MainMenu:_hideRooms(x)
	self.privateOpen = false
	local page = self.roomsPage
	if not page or not page.Visible then
		return
	end
	local hiding = tween(page, 0.45, { Position = UDim2.fromScale(x, 0.5) }, Enum.EasingStyle.Quint,
		Enum.EasingDirection.InOut)
	hiding.Completed:Once(function()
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
	local lift = short and 30 or 46
	local dockHeight = short and 66 or 100
	if portrait then
		self.panel.Position = UDim2.new(0.05, 0, 0, 152)
		self.panel.Size = UDim2.fromScale(0.9, 0.13)
		self.playDock.Size = UDim2.fromScale(0.72, 0.1)
	else
		self.panel.Position = UDim2.new(0, 24, 0, short and 70 or 78)
		self.panel.Size = UDim2.fromScale(short and 0.34 or 0.32, short and 0.25 or 0.22)
		self.playDock.Size = UDim2.fromScale(0.3, short and 0.17 or 0.16)
	end
	self.playersOnline.Position = UDim2.new(0.5, 0, 1, -gap)
	self.playDock.Position = UDim2.new(0.5, 0, 1, -lift)
	if self.resumeButton then
		self.resumeButton.Position = UDim2.new(0.5, 0, 1, -(lift + dockHeight + 8))
	end
	self.hubStatus.Position = UDim2.new(0.5, 0, 1, -(lift + dockHeight + (short and 52 or 68)))
	if self.shopButton or self.settingsButton then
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

-- The home page's own life: the button breathes and the number of players stays current.
function MainMenu:_animateHome(now)
	if self.page ~= "home" or not self.playPulse then
		return
	end
	self.playPulse.Scale = 1 + math.sin(now * 2.6) * 0.025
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
	options: playerGui, lab, scene, sceneApi, Renderer, Preview, Plays, physics, ballSoundGate, lobby (LobbyClient),
	LobbyView, nameOf(userId),
	onJoin(team) is called when the player picks a side; onBallImpact(event) plays preview physics kicks.
]]
function MainMenu.new(options)
	local self = setmetatable({
		options = options,
		plays = options.Plays,
		onBallImpact = options.onBallImpact,
		page = "home",
		pageChangedAt = 0,
		pendingTeam = nil,
		pendingSince = 0,
		retryAt = 0,
		shownPlay = nil,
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
	self:_buildHubHome()
	self:_buildTeams()
	if self.rooms then
		self:_buildRooms()
	end
	self:_applyOrientation()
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

-- The home page's live demo. Released while other pages are open and rebuilt when coming back.
function MainMenu:_startShowcase()
	local options = self.options
	local built, failure = pcall(function()
		-- The demos run on their sealed physics and are drawn on the pitch that physics collides with.
		local sealed = options.physics
		self.show =
			options.Preview.newShow(sealed.Core, sealed.Profile, sealed.Reference, options.Plays, options.ballSoundGate)
		local drawn, sealedScene = pcall(options.sceneApi.build, sealed.Profile, sealed.Reference)
		-- options.scene (the live pitch) is only a fallback for a scene builder that has moved on.
		local previewScene = drawn and sealedScene or options.scene
		self.renderer = options.Renderer.new(options.playerGui, previewScene, nil, options.sceneApi, self.pitch)
		self.renderer.fitWholePitch = true
	end)
	if not built then
		self.show = nil
		self.playCaption.Text = "No se pudo preparar la demostración"
		warn("Simple Soccer menu showcase failed: " .. tostring(failure))
	else
		self.shownPlay = nil
		task.defer(function()
			self:_prepareNext()
		end)
	end
end

function MainMenu:_prepareNext()
	if self.show then
		local ok, failure = pcall(function()
			self.show:prepareNext()
		end)
		if not ok then
			warn("Simple Soccer menu showcase failed: " .. tostring(failure))
		end
	end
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
	self:_refreshPlates()
	if self.lobbyStatus and self.pendingTeam then
		self.lobbyStatus.Text = "RESERVANDO TU PLAZA..."
	end
end

-- The banner wears the colour of the side that scores in the demo on screen.
function MainMenu:_paintGoalBanner()
	if self.goalBanner then
		local style = TEAMS[self.bannerTeam or "red"]
		self.goalBanner.BackgroundColor3 = style.color
		self.goalBanner.TextColor3 = style.ink
	end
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
	self:_refreshPlates()
	self:_paintGoalBanner()
	if self.renderer and self.renderer.refreshTeamTheme then
		-- Repaint the palette here too: the menu must not depend on which listener runs first.
		self.options.sceneApi.applyTeamTheme(self.renderer.scene, chosen)
		self.renderer:refreshTeamTheme()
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
	for _, team in ipairs({ "red", "blue" }) do
		if self.lobbyCards and self.lobbyCards[team] then
			self.lobbyCards[team].players = team == "red" and red or blue
			self.lobbyCards[team].bots = team == "red" and redBots or blueBots
		end
	end
	self:_refreshCards()
end

-- `notice` is shown over the room until something replaces it (e.g. the result of the match just played).
-- Post-match return goes to the 3D Hub, not the retired 2D waiting room.
function MainMenu:showLobby(notice)
	if self.closed or self.pendingTeam then return end
	if self.hubStatus then
		self.hubStatus.Text = type(notice) == "string" and notice ~= ""
			and notice or ""
	end
	self:showHome()
end

-- VOLVER: leave the waiting room and bring the home page (and its demo) back.
function MainMenu:leaveLobby()
	if self.closed or self.page ~= "lobby" or self.pendingTeam then return end
	self.page = "home"
	self.pageChangedAt = os.clock()
	if self.options.lobby then
		self.options.lobby:leave()
	end
	self:_unmountLobby()
	self.lobbyStatus.Text = ""
	if not self.show then
		self:_startShowcase()
	end
	tween(self.home, 0.45, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	local hiding = tween(self.lobbyPage, 0.45, { Position = UDim2.fromScale(1.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	hiding.Completed:Once(function()
		if self.page ~= "lobby" and self.lobbyPage then
			self.lobbyPage.Visible = false
		end
	end)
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
	self:_hideRooms(-0.5)
	self.page = "teams"
	self.pageChangedAt = os.clock()
	-- The showcase is a home-menu preview. Release its simulation and GUI before opening the lobby.
	if self.renderer then
		self.renderer:destroy()
		self.renderer = nil
	end
	self.show = nil
	self.status.Text = ""
	self.teams.Visible = true
	if self.lobbyPage then
		self.lobbyPage.Visible = false
	end
	self.teams.Position = UDim2.fromScale(1.5, 0.5)
	tween(self.home, 0.5, { Position = UDim2.fromScale(-0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	tween(self.teams, 0.5, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	local delaySeconds = 0.22
	for _, team in ipairs({ "red", "blue" }) do
		local scale = self.cards[team].scale
		scale.Scale = 0.78
		tween(scale, 0.42, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, delaySeconds)
		delaySeconds = delaySeconds + 0.09
	end
	self:_refreshCards()
end

function MainMenu:showHome()
	if self.page == "home" or self.pendingTeam or self.closed or self.page == "lobby" then
		return
	end
	self:_stopWatching()
	self:_hideRooms(1.5)
	self.page = "home"
	self.pageChangedAt = os.clock()
	if self.roomTarget then
		self.roomTarget = nil
		self.refreshDefaultRoster()
	end
	tween(self.home, 0.45, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	tween(self.teams, 0.45, { Position = UDim2.fromScale(1.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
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
	local entry = self.page == "lobby" and self.lobbyCards[team] or self.cards[team]
	local now = os.clock()
	if self.closed or (self.page ~= "teams" and self.page ~= "lobby") or self.pendingTeam
		or (entry.players >= 4 and (entry.bots or 0) == 0) or now < self.retryAt then
		return false
	end
	self.pendingTeam = team
	self.pendingSince = now
	local status = self.page == "lobby" and self.lobbyStatus or self.status
	status.Text = "Pidiendo plaza en el equipo " .. TEAMS[team].name .. "..."
	self:_refreshCards()
	self.options.onJoin(team, self.options.getTeamPreference and self.options.getTeamPreference() or "both")
	return true
end

function MainMenu:_cancelJoin(message)
	self.pendingTeam = nil
	self.retryAt = os.clock() + RETRY_COOLDOWN
	self.status.Text = message
	self:_refreshCards()
	if self.page == "lobby" and self.lobbyStatus then self.lobbyStatus.Text = message end
end

function MainMenu:onJoined()
	local status = self.page == "lobby" and self.lobbyStatus or self.status
	status.Text = "Entrando a la cancha..."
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
	if self.pendingTeam and now - self.pendingSince > JOIN_TIMEOUT then
		self:_cancelJoin("La conexión tardó demasiado. Inténtalo de nuevo.")
	end
	self:_updateRooms(dt)
	-- The showcase rests while the team page fully covers it.
	if not self.show or (self.page == "teams" and now - self.pageChangedAt > 0.6) then
		return
	end
	local pose, info = self.show:advance(dt)
	if self.onBallImpact and info.ballImpacts then
		for _, impact in ipairs(info.ballImpacts) do
			local ok, failure = pcall(self.onBallImpact, impact)
			if not ok then
				warn("Simple Soccer showcase ball audio failed: " .. tostring(failure))
			end
		end
	end
	self.renderer:render(pose, { x = 0, y = 0 })
	self.cover.BackgroundTransparency = 1 - info.cover
	if self.shownPlay ~= info.index then
		self.shownPlay = info.index
		self.playTitle.Text = info.title
		self.playCaption.Text = info.caption
		self.bannerTeam = info.team
		self:_paintGoalBanner()
		for index, dot in ipairs(self.dots) do
			dot.BackgroundTransparency = index == info.index and 0 or 0.7
		end
		self.shownPasses = nil
	end
	if info.changed then
		task.defer(function()
			self:_prepareNext()
		end)
	end
	if self.shownPasses ~= info.passes then
		self.shownPasses = info.passes
		self.playCounter.Text = "JUGADA " .. info.index .. " DE " .. info.count .. "  ·  PASES " .. info.passes
	end
	if self.goalBanner.Visible ~= info.goal then
		self.goalBanner.Visible = info.goal
		if info.goal then
			self.goalScale.Scale = 0.4
			tween(self.goalScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
		end
	end
end

-- Fades through the chosen team colour into the match, then removes the menu.
function MainMenu:close(onCovered)
	if self.closed then
		return
	end
	self.closed = true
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
		if self.renderer then
			self.renderer:destroy()
			self.renderer = nil
		end
		self.backdrop:Destroy()
		onCovered()
		tween(curtain, 0.4, { BackgroundTransparency = 1 })
		task.delay(0.45, function()
			self.gui:Destroy()
		end)
	end)
end

return MainMenu
