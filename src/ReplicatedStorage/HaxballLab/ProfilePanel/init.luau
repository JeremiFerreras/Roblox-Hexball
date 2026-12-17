-- The player profile page (#12), full screen: the 3D player, identity and "Me gusta", the stat ratings (#13)
-- with what the last match changed, and on a second tab the activity and goal maps and the hexagon. It only
-- draws what the server sends over the Profile remote.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local lab = script.Parent
local UiFeedback = require(lab:WaitForChild("UiFeedback"))
local CountryFlags = require(lab:WaitForChild("CountryFlags"))
local UiIcons = require(lab:WaitForChild("UiIcons"))
local AvatarStage = require(lab:WaitForChild("AvatarStage"))
local Profile = require(lab:WaitForChild("StadiumReference2D"))

local ProfilePanel = {}
ProfilePanel.__index = ProfilePanel

-- The page is laid out on a canvas as tall as this and as wide as the screen's shape, then scaled to fill it.
local HEIGHT, COMPACT_HEIGHT = 600, 480
local BAR = 56
-- Six stat cards: three across, two rows.
local CARD_GAP, ROW_HEIGHTS = 8, { 146, 106 }
local STATS_PAD = 8 -- aire para que una categoría ampliada no se corte
local STATS_HEIGHT = ROW_HEIGHTS[1] + ROW_HEIGHTS[2] + CARD_GAP + STATS_PAD * 2
local MAP_WIDTH, MAP_HEIGHT = 300, 144
-- Dark slate (the home screen's ink and card colours) with the game's gold as the one accent: gold banner,
-- ring, tabs and hexagon. The rating bars climb from slate through gold to green; the pitch stays green.
local COLORS = {
	window = Color3.fromRGB(12, 16, 23),
	card = Color3.fromRGB(18, 24, 33),
	tile = Color3.fromRGB(22, 29, 40),
	tileEdge = Color3.fromRGB(37, 47, 61),
	pill = Color3.fromRGB(30, 39, 52),
	track = Color3.fromRGB(38, 48, 62),
	gold = Color3.fromRGB(247, 196, 72),
	bannerFrom = Color3.fromRGB(247, 196, 72),
	bannerMiddle = Color3.fromRGB(238, 176, 58),
	bannerTo = Color3.fromRGB(214, 143, 42),
	ink = Color3.fromRGB(18, 26, 36),
	inkSoft = Color3.fromRGB(88, 62, 14),
	text = Color3.fromRGB(248, 250, 244),
	soft = Color3.fromRGB(150, 163, 178),
	dark = Color3.fromRGB(14, 20, 30),
	low = Color3.fromRGB(230, 72, 82),
	mid = Color3.fromRGB(244, 196, 48),
	high = Color3.fromRGB(62, 200, 96),
	line = Color3.fromRGB(92, 108, 126),
}
-- Rojo que se difumina: borde oscuro y casi transparente, centro rojo vivo.
local HEAT = {
	{ 0, Color3.fromRGB(150, 16, 30) },
	{ 0.55, Color3.fromRGB(232, 36, 44) },
	{ 1, Color3.fromRGB(255, 86, 64) },
}
local HEAT_STEP = 3 -- size of one painted square of the heat map, in pixels
local HEAT_LEVELS = 32 -- muchos niveles: el degradado no se ve por escalones
-- Shorter names for the long sub-stats.
local SHORT = { ["Potencia de disparo"] = "Potencia", ["Duelos ganados"] = "Duelos", ["Tiros lejanos"] = "Tiros lejos",
	["Posicionamiento"] = "Posición" }
-- Rating colour scale: slate when low, gold in the middle, green when high, a brighter green near the top.
local SCALE = {
	{ 40, Color3.fromRGB(104, 124, 146) },
	{ 62, Color3.fromRGB(247, 196, 72) },
	{ 82, Color3.fromRGB(62, 200, 96) },
	{ 99, Color3.fromRGB(120, 236, 140) },
}

function ProfilePanel.colorOf(value)
	if value <= SCALE[1][1] then
		return SCALE[1][2]
	end
	for index = 2, #SCALE do
		local a, b = SCALE[index - 1], SCALE[index]
		if value <= b[1] then
			return a[2]:Lerp(b[2], (value - a[1]) / (b[1] - a[1]))
		end
	end
	return SCALE[#SCALE][2]
end

local function tween(object, seconds, goal, delay, style, direction)
	local item = TweenService:Create(object, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad,
		direction or Enum.EasingDirection.Out, 0, false, delay or 0), goal)
	item:Play()
	return item
end

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	object.Parent = parent
	if object:IsA("GuiButton") then
		object.Selectable = properties.Selectable ~= false
		UiFeedback.bindButton(object)
	end
	return object
end

local function box(parent, name, x, y, width, height, color, z, radius)
	local item = create("Frame", parent, {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	if radius then
		create("UICorner", item, { CornerRadius = UDim.new(0, radius) })
	end
	return item
end

local function label(parent, name, content, x, y, width, height, size, color, z, align, bold)
	return create("TextLabel", parent, {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextSize = size,
		TextColor3 = color or COLORS.text,
		TextXAlignment = align or Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = content,
		ZIndex = z,
	})
end

local function button(parent, name, content, x, y, width, height, z)
	local item = create("TextButton", parent, {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = COLORS.pill,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = COLORS.text,
		Text = content,
		ZIndex = z,
	})
	create("UICorner", item, { CornerRadius = UDim.new(0, 5) })
	return item
end

-- "+2", "-0.4" or nothing, green or red.
local function changeLabel(parent, name, change, x, y, width, height, z)
	change = change or 0
	local text = ""
	if change ~= 0 then
		text = (string.gsub(string.format("%+.1f", change), "%.0$", ""))
	end
	return label(parent, name, text, x, y, width, height, 11, change < 0 and COLORS.low or COLORS.high, z,
		Enum.TextXAlignment.Right)
end

-- A straight line between two points (pixels inside `parent`).
local function line(parent, x1, y1, x2, y2, color, thickness, z)
	local dx, dy = x2 - x1, y2 - y1
	create("Frame", parent, {
		Name = "Line",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
		Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), thickness),
		Rotation = math.deg(math.atan2(dy, dx)),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
	})
end

-- options: playerGui, remote (RemoteEvent "Profile"), userId (the local player's)
function ProfilePanel.new(options)
	local self = setmetatable({ options = options, isOpen = false, targetId = nil, data = nil, page = "stats",
		counters = {}, cards = {}, dots = {}, axes = {} }, ProfilePanel)
	options.remote.OnClientEvent:Connect(function(kind, value, extra)
		self:_receive(kind, value, extra)
	end)
	return self
end

-- Canvas size in its own pixels, the scale that makes it fill the screen and the room taken by Roblox's top bar.
function ProfilePanel:_measure()
	local size = self.gui.AbsoluteSize
	if not (size and size.X > 0 and size.Y > 0) then
		size = Vector2.new(1280, 720)
	end
	local height = size.Y < 560 and COMPACT_HEIGHT or HEIGHT
	local scale = math.min(size.Y / height, size.X / 860)
	local inset = GuiService:GetGuiInset()
	return math.floor(size.X / scale), math.floor(size.Y / scale), scale, math.floor(inset.Y / scale)
end

-- Built again on every opening, so it always fits the screen as it is now.
function ProfilePanel:_build()
	if not self.gui then
		self.gui = create("ScreenGui", self.options.playerGui, {
			Name = "SimpleSoccerProfile",
			ResetOnSpawn = false,
			IgnoreGuiInset = true,
			-- Above the menu (15) and the touch controls (30), below the settings window (40).
			DisplayOrder = 35,
			Enabled = false,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		})
	end
	if self.window then
		self.window:Destroy()
	end
	local width, height, scale, inset = self:_measure()
	self.fitScale, self.width, self.height = scale, width, height
	-- A button, so that nothing under the page can be pressed through it.
	local window = create("TextButton", self.gui, {
		Name = "Window",
		Selectable = false,
		AutoButtonColor = false,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	create("UIGradient", window, {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(34, 34, 34)),
			ColorSequenceKeypoint.new(0.4, COLORS.card),
			ColorSequenceKeypoint.new(1, COLORS.window),
		}),
		Rotation = 70,
	})
	self.window = window
	self.scale = create("UIScale", window, { Scale = scale })

	local barTop = inset + 4
	label(window, "Title", "Perfil", 24, barTop, 120, BAR - 8, 22, COLORS.text, 4)
	local tabsX = math.floor(width / 2 - 140)
	local tabs = box(window, "PageTabs", tabsX, barTop + 6, 280, BAR - 16, COLORS.card, 4, 6)
	self.pageIndicator = box(tabs, "PageIndicator", 2, BAR - 19, 136, 3, COLORS.gold, 5)
	self.statsTab = button(tabs, "StatsTab", "Atributos", 0, 0, 140, BAR - 16, 6)
	self.mapsTab = button(tabs, "MapsTab", "Mapas", 140, 0, 140, BAR - 16, 6)
	for _, item in ipairs({ self.statsTab, self.mapsTab }) do
		item.BackgroundTransparency = 1
		item.AutoButtonColor = false
	end
	self.statsTab.Activated:Connect(function()
		self:setPage("stats")
	end)
	self.mapsTab.Activated:Connect(function()
		self:setPage("maps")
	end)
	local close = button(window, "CloseButton", "X", width - 68, barTop + 4, 48, 40, 4)
	close.TextSize = 18
	close.Activated:Connect(function()
		self:close()
	end)
	local top = barTop + BAR
	box(window, "AccentLine", 24, top - 4, width - 48, 2, COLORS.gold, 4)

	local body = create("Frame", window, {
		Name = "Body",
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(width, height - top),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	self.body = body
	local bodyHeight = height - top
	self.status = label(window, "Status", "", 0, height - 34, width, 24, 16, COLORS.soft, 8, Enum.TextXAlignment.Center)
	self:_buildStatsPage(body, width, bodyHeight)
	self:_buildMapsPage(body, width, bodyHeight)
end

-- The player on the left; identity, "Me gusta", totals and the six stats on the right.
function ProfilePanel:_buildStatsPage(body, width, height)
	local page = create("Frame", body, { Name = "StatsPage", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3 })
	self.statsPage = page
	-- Avatar a la izquierda; a la derecha la identidad y, debajo, atributos y hexágono juntos.
	local left = math.clamp(math.floor(width * 0.23), 170, 320)
	local right = width - left - 16
	local hexWidth = math.clamp(math.floor(right * 0.36), 228, 300)
	local statsWidth = right - hexWidth - 8
	self.stageBox = { 12, 4, left - 20, height - 34 }
	-- The picture of the avatar stands in until the 3D one arrives (or if it never does).
	local side = math.min(left - 40, height - 80)
	self.portrait = create("ImageLabel", page, {
		Name = "Portrait",
		Position = UDim2.fromOffset(math.floor((left - side) / 2), math.floor((height - side) / 2)),
		Size = UDim2.fromOffset(side, side),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 4,
	})
	self.hint = label(page, "StageHint", "Arrastra para girar · toca para otro gesto", 12, height - 28, left - 20, 18, 11,
		COLORS.soft, 7, Enum.TextXAlignment.Center)
	self.hint.Visible = false

	local info = create("Frame", page, {
		Name = "Info",
		Position = UDim2.fromOffset(left, 6),
		Size = UDim2.fromOffset(right, height - 6),
		BackgroundTransparency = 1,
		ZIndex = 4,
	})
	self.info = info
	self.displayName = label(info, "DisplayName", "", 0, 0, right - 170, 32, 28, COLORS.text, 4, nil, true)
	self.userName = label(info, "UserName", "", 0, 32, right - 170, 16, 12, COLORS.gold, 4)
	self.flag = box(info, "Flag", 0, 53, 22, 14, COLORS.pill, 4)
	self.flag.ClipsDescendants = true
	self.country = label(info, "Country", "", 28, 51, 180, 18, 12, COLORS.soft, 4)
	self.clubLine = label(info, "Club", "", 212, 51, right - 212, 18, 12, COLORS.soft, 4)
	self.like = button(info, "LikeButton", "Me gusta", right - 156, 6, 156, 36, 4)
	self.like.Activated:Connect(function()
		local data = self.data
		if data and not data.own and not data.liked then
			self.options.remote:FireServer("like", data.userId)
		end
	end)
	-- OVR badge at the left; career totals start immediately to its right.
	local totals = box(info, "Totals", 0, 76, right, 54, COLORS.card, 4, 6)
	totals.BackgroundTransparency = 1
	self.totals = totals

	local ovrBadge = box(totals, "OVRBadge", 0, 0, 58, 54, COLORS.card, 5)
	ovrBadge.BackgroundTransparency = 1
	self.ovrBadge = ovrBadge
	self.ovrScale = create("UIScale", ovrBadge, { Scale = 1 })

	-- Compact FC-style plate: a fine metallic diamond, dark inset and no square glow/backplate.
	self.ovrOuter = box(ovrBadge, "OVROuterDiamond", 10.5, 8.5, 37, 37, COLORS.dark, 5)
	self.ovrOuter.Rotation = 45
	self.ovrOuter.BackgroundTransparency = 1
	self.ovrOuterStroke = create("UIStroke", self.ovrOuter, {
		Color = Color3.fromRGB(112, 124, 132),
		Thickness = 1.35,
		Transparency = 0.22,
	})
	self.ovrDiamond = box(ovrBadge, "OVRDiamond", 12.5, 10.5, 33, 33, Color3.fromRGB(27, 36, 43), 6)
	self.ovrDiamond.Rotation = 45
	create("UIGradient", self.ovrDiamond, {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(35, 45, 52)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(22, 29, 35)),
		}),
		Rotation = 90,
	})
	create("UIStroke", self.ovrDiamond, {
		Color = Color3.fromRGB(64, 76, 84),
		Thickness = 1,
		Transparency = 0.28,
	})

	-- The rating deliberately overlaps the diamond's horizontal axis, as in the FC reference.
	self.ovrNumber = label(ovrBadge, "OVRNumber", "40", 0, 14, 58, 34, 30, Color3.fromRGB(250, 252, 252), 7,
		Enum.TextXAlignment.Center, true)
	self.ovrNumber.Font = Enum.Font.GothamBlack
	self.ovrNumber.TextStrokeColor3 = Color3.fromRGB(5, 9, 13)
	self.ovrNumber.TextStrokeTransparency = 0.36

	-- Small green upward chevron at the top vertex (no arrow stem).
	self.ovrArrow = create("CanvasGroup", ovrBadge, {
		Name = "OVRArrow",
		Position = UDim2.fromOffset(21, 3),
		Size = UDim2.fromOffset(16, 10),
		BackgroundTransparency = 1,
		GroupTransparency = 0,
		ZIndex = 8,
	})
	line(self.ovrArrow, 2, 8, 8, 2, Color3.fromRGB(12, 24, 18), 3, 8)
	line(self.ovrArrow, 8, 2, 14, 8, Color3.fromRGB(12, 24, 18), 3, 8)
	line(self.ovrArrow, 2, 7, 8, 1, Color3.fromRGB(69, 244, 139), 2, 9)
	line(self.ovrArrow, 8, 1, 14, 7, Color3.fromRGB(69, 244, 139), 2, 9)

	local careerX = 66
	local careerWidth = right - careerX
	local careerTotals = box(totals, "CareerTotals", careerX, 3, careerWidth, 48, COLORS.card, 4, 6)
	careerTotals.BackgroundTransparency = 1
	self.careerTotals = careerTotals
	self.totalLabels = {}
	local third = math.floor(careerWidth / 3)
	for index, entry in ipairs({ { "TotalMatches", "Partidos" }, { "TotalGoals", "Goles" }, { "TotalAssists", "Asistencias" } }) do
		local x = (index - 1) * third
		self.totalLabels[entry[1]] = label(careerTotals, entry[1], "", x, 2, third, 28, 23, COLORS.text, 5,
			Enum.TextXAlignment.Center, true)
		label(careerTotals, "Caption", entry[2], x, 30, third, 14, 11, COLORS.soft, 5, Enum.TextXAlignment.Center)
		if index > 1 then
			box(careerTotals, "Divider", x, 8, 1, 32, COLORS.tileEdge, 5)
		end
	end
	-- Scrolls when the screen is too short for both rows (phones).
	self.stats = create("ScrollingFrame", info, {
		Name = "Stats",
		Position = UDim2.fromOffset(0, 132),
		Size = UDim2.fromOffset(statsWidth, height - 142),
		CanvasSize = UDim2.fromOffset(0, STATS_HEIGHT),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLORS.gold,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	self.cardWidth = math.floor((statsWidth - STATS_PAD * 2 - CARD_GAP * 2) / 3)
	self.radar = box(info, "Radar", statsWidth + 8, 132, hexWidth, STATS_HEIGHT, COLORS.card, 4)
	self.radar.BackgroundTransparency = 1
end

-- Las dos canchas a la vez (actividad y goles), cada una con su reparto por tercios debajo.
function ProfilePanel:_buildMapsPage(body, width, height)
	local page = create("Frame", body, { Name = "MapsPage", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Visible = false, ZIndex = 3 })
	self.mapsPage = page
	local blockHeight = MAP_HEIGHT + 100
	local zoom = math.clamp(math.min((width - 72) / 2 / MAP_WIDTH, (height - 40) / blockHeight), 0.8, 1.9)
	local gap = math.floor((width - MAP_WIDTH * zoom * 2) / 3)
	local y = math.max(8, math.floor((height - blockHeight * zoom) / 2) - 12)
	self.maps = {}
	for index, entry in ipairs({ { "heat", "Heat", "Actividad" }, { "goals", "Goal", "Goles" } }) do
		local kind, name = entry[1], entry[2]
		local x = math.floor(gap * index + MAP_WIDTH * zoom * (index - 1))
		-- Se diseña a tamaño de cancha y se amplía entero.
		local column = box(page, name .. "Column", x, y, MAP_WIDTH, blockHeight, COLORS.card, 4)
		column.BackgroundTransparency = 1
		create("UIScale", column, { Scale = zoom })
		label(column, name .. "Title", entry[3], 0, 0, 120, 18, 14, COLORS.text, 5)
		local note = label(column, name .. "Note", "", 100, 0, 200, 18, 10, COLORS.soft, 5, Enum.TextXAlignment.Right)
		local host = box(column, name .. "Map", 0, 24, MAP_WIDTH, MAP_HEIGHT, COLORS.tile, 4, 6)
		host.ClipsDescendants = true
		local thirds = {}
		for third, caption in ipairs({ "Defensa", "Medio", "Ataque" }) do
			local top = 24 + MAP_HEIGHT + 10 + (third - 1) * 18
			label(column, "ThirdName", caption, 0, top, 60, 14, 11, COLORS.soft, 5)
			local track = box(column, "ThirdTrack", 64, top + 5, 196, 4, COLORS.track, 5, 2)
			thirds[third] = {
				bar = box(track, "ThirdBar", 0, 0, 0, 4, COLORS.gold, 6, 2),
				value = label(column, name .. "Third" .. third, "", 264, top, 36, 14, 11, COLORS.text, 5,
					Enum.TextXAlignment.Right, true),
			}
		end
		self.maps[kind] = { host = host, note = note, thirds = thirds }
	end
end


function ProfilePanel:setPage(page)
	self.page = page
	local maps = page == "maps"
	self.mapsPage.Visible = maps
	self.statsPage.Visible = not maps
	self.statsTab.TextColor3 = maps and COLORS.soft or COLORS.text
	self.mapsTab.TextColor3 = maps and COLORS.text or COLORS.soft
	tween(self.pageIndicator, 0.25, { Position = UDim2.fromOffset(maps and 142 or 2, BAR - 19) }, 0, Enum.EasingStyle.Back)
	-- Los mapas se animan cada vez que se miran.
	if maps and self.data then
		self:_renderMaps()
	end
end

function ProfilePanel:open(userId)
	if type(userId) ~= "number" then
		return
	end
	self:_dropStage()
	self:_stopCounting()
	self:_stopOvrPulse()
	self:_stopHexagon()
	self:_build()
	self.targetId = userId
	self.data = nil
	self.isOpen = true
	self.gui.Enabled = true
	self.body.Visible = false
	self.like.Visible = false
	self.flag.Visible = false
	self.totals.Visible = false
	self:setPage("stats")
	-- Entrance: the page settles into place.
	self.scale.Scale = self.fitScale * 1.04
	tween(self.scale, 0.3, { Scale = self.fitScale }, 0, Enum.EasingStyle.Quad)
	self.status.Text = "Cargando perfil..."
	local other = Players:GetPlayerByUserId(userId)
	self.displayName.Text = other and other.DisplayName or ""
	self.userName.Text = other and ("@" .. other.Name) or ""
	self.portrait.Image = "rbxthumb://type=Avatar&id=" .. tostring(math.floor(userId)) .. "&w=420&h=420"
	UiFeedback.play("panelOpen")
	self.options.remote:FireServer("get", userId)
	task.delay(8, function()
		if self.isOpen and self.targetId == userId and not self.data then
			self.status.Text = "No se pudo cargar el perfil. Ciérralo y prueba otra vez."
		end
	end)
end

-- The 3D player: built when the profile arrives, filled when the server has the avatar.
function ProfilePanel:_dropStage()
	if self.stage then
		self.stage:destroy()
		self.stage = nil
	end
end

function ProfilePanel:_showStage(userId)
	self:_dropStage()
	local x, y, width, height = table.unpack(self.stageBox)
	local stage = AvatarStage.new(self.statsPage, x, y, width, height, 5)
	self.stage = stage
	stage:load(userId, function()
		self.portrait.Visible = false
		self.hint.Visible = true
	end)
end

function ProfilePanel:close()
	if not self.isOpen then
		return
	end
	self.isOpen = false
	self:_stopCounting()
	self:_stopOvrPulse()
	self:_stopHexagon()
	self:_dropStage()
	self.gui.Enabled = false
	UiFeedback.play("panelClose")
end

function ProfilePanel:_receive(kind, value, extra)
	if not self.isOpen then
		return
	end
	if kind == "profile" and type(value) == "table" and value.userId == self.targetId then
		self.data = value
		self:_render()
	elseif kind == "gone" and value == self.targetId then
		self.status.Text = "Ese jugador ya no está en el servidor."
	elseif kind == "like" and value == self.targetId and self.data then
		if extra == "liked" or extra == "already" then
			self.data.liked = true
			self:_renderLike()
			if extra == "liked" then
				self:_pulseHeart()
				UiFeedback.play("confirm")
			end
		else
			self.like.Text = "Reintentar"
		end
	end
end

-- Counters: a text that climbs from 0 to its target, driven by one Heartbeat connection while any is running.
function ProfilePanel:_count(textLabel, target, delay, seconds, pattern, from)
	pattern = pattern or "%d"
	from = from or 0
	textLabel.Text = string.format(pattern, from)
	table.insert(self.counters, { label = textLabel, target = target, delay = delay, seconds = seconds, age = 0, pattern = pattern, from = from })
	if not self.driver then
		self.driver = RunService.Heartbeat:Connect(function(dt)
			self:_stepCounters(dt)
		end)
	end
end

function ProfilePanel:_stepCounters(dt)
	local list = self.counters
	for index = #list, 1, -1 do
		local item = list[index]
		item.age += dt
		local t = (item.age - item.delay) / item.seconds
		if t >= 1 then
			item.label.Text = string.format(item.pattern, item.target)
			table.remove(list, index)
		elseif t > 0 then
			item.label.Text = string.format(item.pattern, math.floor(item.from + (item.target - item.from) * (1 - (1 - t) ^ 3)))
		end
	end
	if #list == 0 then
		self:_stopCounting()
	end
end

-- Stops the counters and leaves every text on its final value.
function ProfilePanel:_stopCounting()
	for _, item in ipairs(self.counters) do
		item.label.Text = string.format(item.pattern, item.target)
	end
	table.clear(self.counters)
	if self.driver then
		self.driver:Disconnect()
		self.driver = nil
	end
end

function ProfilePanel:_renderLike(animate)
	local data = self.data
	local like = self.like
	like.Visible = true
	local background, ink, heart
	if data.own then
		background, ink, heart = COLORS.pill, COLORS.gold, COLORS.gold
	elseif data.liked then
		background, ink, heart = COLORS.pill, COLORS.gold, COLORS.low
	else
		background, ink, heart = COLORS.gold, COLORS.ink, COLORS.ink
	end
	like.BackgroundColor3, like.TextColor3 = background, ink
	if data.own then
		if data.likes and animate then
			self:_count(like, data.likes, 0.5, 0.8, "%d Me gusta")
		else
			like.Text = data.likes and (tostring(data.likes) .. " Me gusta") or "Me gusta: --"
		end
	else
		like.Text = data.liked and "Te gusta" or "Me gusta"
	end
	if self.heart then
		self.heart:Destroy()
	end
	self.heart = UiIcons.make(like, "heart", 18, heart)
	self.heart.Position = UDim2.fromOffset(20, 18)
end

-- A short beat on the heart when the like goes through.
function ProfilePanel:_pulseHeart()
	local heart = self.heart
	if not heart then
		return
	end
	local grow = tween(heart, 0.12, { Size = UDim2.fromOffset(28, 28) }, 0, Enum.EasingStyle.Quad)
	grow.Completed:Connect(function()
		if heart.Parent then
			tween(heart, 0.22, { Size = UDim2.fromOffset(18, 18) }, 0, Enum.EasingStyle.Back)
		end
	end)
end

-- Hexágono: un vértice por atributo, centro = 0, borde = 100. Se abre desde el centro hasta la figura de antes
-- del último partido y de ahí se deforma a la actual. Las piezas se crean una vez y se recolocan cada cuadro.
local OPEN_SECONDS, MORPH_DELAY, MORPH_SECONDS = 0.8, 0.9, 0.7
local STRIP = 2 -- par: los offsets de Roblox son enteros

local function ease(t)
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) ^ 4
end

local function place(item, x1, y1, x2, y2)
	local dx, dy = x2 - x1, y2 - y1
	item.Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2)
	item.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), item.Size.Y.Offset)
	item.Rotation = math.deg(math.atan2(dy, dx))
end

function ProfilePanel:_hexagon(parent, stats)
	self:_stopHexagon()
	local width = parent.Size.X.Offset
	local radius = math.clamp(math.floor(width / 2) - 62, 52, 90)
	local cx, cy = math.floor(width / 2), radius + 30
	local function point(index, value)
		local angle = math.rad(-90 + (index - 1) * 60)
		local r = radius * math.clamp(value, 0, 100) / 100
		return cx + math.cos(angle) * r, cy + math.sin(angle) * r
	end
	local host = box(parent, "Hexagon", 0, 0, width, cy + radius + 30, COLORS.card, 5)
	host.BackgroundTransparency = 1
	local function segment(color, thickness, z, transparency)
		local item = box(host, "Line", 0, 0, 0, thickness, color, z)
		item.AnchorPoint = Vector2.new(0.5, 0.5)
		item.BackgroundTransparency = transparency or 0
		return item
	end
	local grid = Color3.fromRGB(92, 108, 126)
	for _, ring in ipairs({ 25, 50, 75, 100 }) do
		for index = 1, 6 do
			local x1, y1 = point(index, ring)
			local x2, y2 = point(index % 6 + 1, ring)
			place(segment(grid, 1, 6, ring == 100 and 0.3 or 0.7), x1, y1, x2, y2)
		end
	end
	for index = 1, 6 do
		local x, y = point(index, 100)
		place(segment(grid, 1, 6, 0.75), cx, cy, x, y)
	end
	local hex = { point = point, strips = {}, edges = {}, age = 0, values = {}, from = {}, to = {}, push = {} }
	self.dots, self.axes = {}, {}
	for index, stat in ipairs(stats) do
		hex.to[index] = stat.value
		hex.from[index] = stat.value - (stat.change or 0)
		hex.values[index], hex.push[index] = 0, 0
		hex.edges[index] = segment(COLORS.gold, 1.5, 8)
		local dot = box(host, "Dot", cx, cy, 5, 5, COLORS.text, 9, 3)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		self.dots[index] = dot
		local angle = math.rad(-90 + (index - 1) * 60)
		local x, y = cx + math.cos(angle) * (radius + 14), cy + math.sin(angle) * (radius + 14)
		local side = math.cos(angle)
		local align, left = Enum.TextXAlignment.Center, x - 50
		if side > 0.3 then
			align, left = Enum.TextXAlignment.Left, x - 4
		elseif side < -0.3 then
			align, left = Enum.TextXAlignment.Right, x - 96
		end
		local axis = label(host, "Axis", string.format("%s %d", stat.label, math.floor(stat.value)), left, y - 9, 100, 18, 11,
			COLORS.soft, 9, align)
		axis.TextTransparency = 1
		tween(axis, 0.4, { TextTransparency = 0 }, 0.3 + index * 0.06)
		self.axes[index] = axis
	end
	for row = 1, math.ceil(radius * 2 / STRIP) do
		local strip = box(host, "Fill", 0, cy - radius + (row - 1) * STRIP, 0, STRIP, COLORS.gold, 7)
		strip.BackgroundTransparency = 0.78
		hex.strips[row] = strip
	end
	self.hex = hex
	self:_drawHexagon()
	self.hexDriver = RunService.Heartbeat:Connect(function(dt)
		self:_stepHexagon(dt)
	end)
end

function ProfilePanel:_drawHexagon()
	local hex = self.hex
	local points = {}
	for index = 1, 6 do
		points[index] = { hex.point(index, hex.values[index] + hex.push[index]) }
	end
	for index = 1, 6 do
		local a, b = points[index], points[index % 6 + 1]
		place(hex.edges[index], a[1], a[2], b[1], b[2])
		self.dots[index].Position = UDim2.fromOffset(a[1], a[2])
	end
	for _, strip in ipairs(hex.strips) do
		local middle = strip.Position.Y.Offset + STRIP / 2
		local low, high = math.huge, -math.huge
		for index = 1, 6 do
			local a, b = points[index], points[index % 6 + 1]
			if (a[2] <= middle) ~= (b[2] <= middle) then
				local x = a[1] + (middle - a[2]) / (b[2] - a[2]) * (b[1] - a[1])
				low, high = math.min(low, x), math.max(high, x)
			end
		end
		strip.Visible = high > low
		if strip.Visible then
			strip.Position = UDim2.fromOffset(low, strip.Position.Y.Offset)
			strip.Size = UDim2.fromOffset(high - low, STRIP)
		end
	end
end

-- Apertura, deformación y el vértice del atributo resaltado, que sale un poco hacia fuera.
function ProfilePanel:_stepHexagon(dt)
	local hex = self.hex
	hex.age += dt
	local moving = hex.age < MORPH_DELAY + MORPH_SECONDS + 0.1
	local morph = ease((hex.age - MORPH_DELAY) / MORPH_SECONDS)
	for index = 1, 6 do
		local open = ease((hex.age - (index - 1) * 0.05) / OPEN_SECONDS)
		hex.values[index] = (hex.from[index] + (hex.to[index] - hex.from[index]) * morph) * open
		local goal = self.lit == index and 7 or 0
		local push = hex.push[index] + (goal - hex.push[index]) * math.min(1, dt * 12)
		if math.abs(goal - push) < 0.05 then
			push = goal
		end
		if push ~= hex.push[index] then
			moving = true
			hex.push[index] = push
		end
	end
	if moving then
		self:_drawHexagon()
	end
end

function ProfilePanel:_stopHexagon()
	if self.hexDriver then
		self.hexDriver:Disconnect()
		self.hexDriver = nil
	end
	self.hex = nil
end

-- Resalta un atributo: su bloque crece, los demás se apagan y su punta del hexágono sale. `nil` devuelve todo.
function ProfilePanel:_highlight(index)
	if self.lit == index then
		return
	end
	self.lit = index
	for position, card in ipairs(self.cards) do
		local on = position == index
		card.frame.ZIndex = on and 8 or 5
		tween(card.scale, 0.18, { Scale = on and 1.1 or 1 })
		tween(card.frame, 0.18, { BackgroundTransparency = on and 0 or 1,
			GroupTransparency = (index and not on) and 0.55 or 0 })
	end
	for position, dot in ipairs(self.dots) do
		local on = position == index
		dot.BackgroundColor3 = on and COLORS.gold or COLORS.text
		tween(dot, 0.18, { Size = on and UDim2.fromOffset(9, 9) or UDim2.fromOffset(5, 5) })
	end
	for position, axis in ipairs(self.axes) do
		local on = position == index
		axis.TextColor3 = on and COLORS.text or COLORS.soft
		tween(axis, 0.18, { TextSize = on and 14 or 11 })
	end
end

-- Seis bloques (nombre, valor y sub-atributos), sin cajas. Entran uno tras otro; cada número y barra va del
-- valor anterior al actual, con lo ganado en verde y lo perdido en rojo.
function ProfilePanel:_renderStats()
	for _, holder in ipairs({ self.stats, self.radar }) do
		for _, child in ipairs(holder:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
	end
	self:_stopCounting()
	self.cards, self.lit, self.tapped = {}, nil, nil
	local data = self.data
	self:_hexagon(self.radar, data.stats)
	local cardWidth = self.cardWidth
	local inner = cardWidth - 16
	local function bar(parent, y, height, value, change, delay)
		local old = math.clamp(value - (change or 0), 0, 100)
		local track = box(parent, "Track", 8, y, inner, height, COLORS.track, 6)
		local fill = box(track, "Bar", 0, 0, 0, height, ProfilePanel.colorOf(value), 7)
		tween(fill, 0.6, { Size = UDim2.fromOffset(inner * old / 100, height) }, delay)
		if not change or change == 0 then
			return
		end
		local gain = change > 0
		local low, span = math.min(old, value), math.abs(change)
		-- El tramo cambiado nunca se ve menor que 3 px: una subida pequeña también se nota.
		local size = math.max(3, inner * span / 100)
		local delta = box(track, "Delta", inner * low / 100, 0, gain and 0 or size, height,
			gain and COLORS.high or COLORS.low, 8)
		if gain then
			tween(delta, 0.7, { Size = UDim2.fromOffset(size, height) }, delay + MORPH_DELAY)
		else
			tween(fill, 0.7, { Size = UDim2.fromOffset(inner * value / 100, height) }, delay + MORPH_DELAY)
			tween(delta, 0.7, { BackgroundTransparency = 0.55 }, delay + MORPH_DELAY)
		end
	end
	for index, stat in ipairs(data.stats) do
		local column, row = (index - 1) % 3, (index - 1) // 3
		local x = STATS_PAD + column * (cardWidth + CARD_GAP) + cardWidth / 2
		local y = STATS_PAD + (row == 0 and 0 or ROW_HEIGHTS[1] + CARD_GAP) + ROW_HEIGHTS[row + 1] / 2
		local delay = 0.05 + (index - 1) * 0.07
		local card = create("CanvasGroup", self.stats, {
			Name = "Stat",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, y + 12),
			Size = UDim2.fromOffset(cardWidth, ROW_HEIGHTS[row + 1]),
			BackgroundColor3 = COLORS.tile,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			GroupTransparency = 1,
			ZIndex = 5,
		})
		create("UICorner", card, { CornerRadius = UDim.new(0, 8) })
		self.cards[index] = { frame = card, scale = create("UIScale", card, { Scale = 1 }) }
		tween(card, 0.4, { GroupTransparency = 0, Position = UDim2.fromOffset(x, y) }, delay)
		local function counted(textLabel, value, change, wait)
			self:_count(textLabel, math.floor(value), wait, 0.7, nil, math.floor(value - (change or 0)))
		end
		label(card, "Name", stat.label, 8, 4, inner, 16, 12, COLORS.soft, 6)
		local value = label(card, "Value", "", 8, 20, 48, 30, 28, ProfilePanel.colorOf(stat.value), 7, nil, true)
		counted(value, stat.value, stat.change, delay + MORPH_DELAY)
		changeLabel(card, "Change", stat.change, inner - 36, 28, 44, 16, 6)
		bar(card, 52, 3, stat.value, stat.change, delay + 0.1)
		for order, sub in ipairs(stat.subs) do
			local top = 60 + (order - 1) * 21
			label(card, "SubName", SHORT[sub.label] or sub.label, 8, top, inner - 46, 14, 11, COLORS.soft, 6)
			changeLabel(card, "SubChange", sub.change, inner - 56, top, 40, 14, 6)
			local number = label(card, "SubValue", "", inner - 12, top, 20, 14, 11, COLORS.text, 6,
				Enum.TextXAlignment.Right, true)
			counted(number, sub.value, sub.change, delay + MORPH_DELAY)
			bar(card, top + 16, 2, sub.value, sub.change, delay + 0.1 + order * 0.05)
		end
		-- El cursor o el dedo encima amplía el bloque; un toque lo deja fijado.
		local hit = create("TextButton", card, {
			Name = "StatHit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 20,
		})
		local function over()
			self:_highlight(index)
		end
		local function out()
			self:_highlight(self.tapped)
		end
		hit.MouseEnter:Connect(over)
		hit.MouseLeave:Connect(out)
		hit.SelectionGained:Connect(over)
		hit.SelectionLost:Connect(out)
		hit.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch then
				over()
			end
		end)
		hit.Activated:Connect(function()
			if self.tapped == index then
				self.tapped = nil
				self:_highlight(nil)
			else
				self.tapped = index
				self:_highlight(index)
			end
		end)
	end
	local totals = data.totals or { matches = data.matches or 0, goals = 0, assists = 0 }
	self.totals.Visible = true
	self:_count(self.totalLabels.TotalMatches, totals.matches or 0, 0.2, 0.8)
	self:_count(self.totalLabels.TotalGoals, totals.goals or 0, 0.3, 0.8)
	self:_count(self.totalLabels.TotalAssists, totals.assists or 0, 0.4, 0.8)
end

local function heatColor(t)
	for index = 2, #HEAT do
		local a, b = HEAT[index - 1], HEAT[index]
		if t <= b[1] then
			return a[2]:Lerp(b[2], (t - a[1]) / (b[1] - a[1]))
		end
	end
	return HEAT[#HEAT][2]
end

-- Paints the grid as soft zones: every non-empty cell spreads a Gaussian blob, blobs add up, and the sum is
-- painted in small squares that fade out at the rim. Neighbouring squares of one level share a Frame.
-- `floor` is the smallest value treated as the hottest (goals: one goal alone is not yet the maximum).
function ProfilePanel:_heat(layer, values, columns, rows, sigma, floor, gamma)
	local sources = {}
	for index, value in ipairs(values) do
		if value > 0 then
			table.insert(sources, {
				x = ((index - 1) % columns + 0.5) * MAP_WIDTH / columns,
				y = ((index - 1) // columns + 0.5) * MAP_HEIGHT / rows,
				value = value,
			})
		end
	end
	if #sources == 0 then
		return
	end
	local across, down = math.ceil(MAP_WIDTH / HEAT_STEP), math.ceil(MAP_HEIGHT / HEAT_STEP)
	local field, peak = {}, 0
	local spread = 2 * sigma * sigma
	for gy = 0, down - 1 do
		for gx = 0, across - 1 do
			local x, y, sum = (gx + 0.5) * HEAT_STEP, (gy + 0.5) * HEAT_STEP, 0
			for _, source in ipairs(sources) do
				local dx, dy = x - source.x, y - source.y
				sum += source.value * math.exp(-(dx * dx + dy * dy) / spread)
			end
			field[gy * across + gx + 1] = sum
			peak = math.max(peak, sum)
		end
	end
	local top = math.max(peak, floor)
	for gy = 0, down - 1 do
		local start, current = 0, 0
		for gx = 0, across do
			local level = 0
			if gx < across then
				level = math.floor((field[gy * across + gx + 1] / top) ^ gamma * HEAT_LEVELS + 0.5)
				if level < 1 then
					level = 0
				end
			end
			if level ~= current then
				if current > 0 then
					local t = current / HEAT_LEVELS
					local zone = box(layer, "Zone", start * HEAT_STEP, gy * HEAT_STEP,
						math.min(gx * HEAT_STEP, MAP_WIDTH) - start * HEAT_STEP, HEAT_STEP, heatColor(t), 5)
					-- La opacidad sube suave desde cero: sin borde marcado.
					zone.BackgroundTransparency = 1 - 0.85 * t ^ 0.9
				end
				start, current = gx, level
			end
		end
	end
end

-- Parte del total en cada tercio de la cancha (se ataca hacia la derecha).
local function thirdsOf(values, columns)
	local sums, total = { 0, 0, 0 }, 0
	for index, value in ipairs(values) do
		local third = math.min(3, math.floor(((index - 1) % columns + 0.5) / columns * 3) + 1)
		sums[third] += value
		total += value
	end
	return sums, total
end

local function pitchLines(layer)
	local width, height = MAP_WIDTH, MAP_HEIGHT
	local bounds, play = Profile.Bounds, Profile.PlayArea
	local function px(x)
		return (x + bounds.halfWidth) / bounds.spanWidth * width
	end
	local function py(y)
		return (bounds.halfHeight - y) / bounds.spanHeight * height
	end
	local function segment(x1, y1, x2, y2)
		line(layer, px(x1), py(y1), px(x2), py(y2), COLORS.line, 1, 8)
	end
	local goal = Profile.Goals
	segment(play.minX, play.maxY, play.maxX, play.maxY)
	segment(play.minX, play.minY, play.maxX, play.minY)
	segment(play.minX, play.maxY, play.minX, play.minY)
	segment(play.maxX, play.maxY, play.maxX, play.minY)
	segment(0, play.maxY, 0, play.minY)
	for _, side in ipairs({ -1, 1 }) do
		local x, back = goal.rightX * side, goal.netBackX * side
		segment(x, goal.halfHeight, back, goal.halfHeight)
		segment(x, -goal.halfHeight, back, -goal.halfHeight)
		segment(back, goal.halfHeight, back, -goal.halfHeight)
	end
	local diameter = 150 / bounds.spanWidth * width
	local circle = box(layer, "Circle", width / 2 - diameter / 2, height / 2 - diameter / 2, diameter, diameter,
		COLORS.line, 8, diameter / 2)
	circle.BackgroundTransparency = 1
	create("UIStroke", circle, { Color = COLORS.line, Thickness = 1 })
end

function ProfilePanel:_renderMaps()
	local data = self.data
	for kind, map in pairs(self.maps) do
		for _, child in ipairs(map.host:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
		local layer = create("CanvasGroup", map.host, {
			Name = "MapLayer",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			GroupTransparency = 1,
			ZIndex = 4,
		})
		tween(layer, 0.6, { GroupTransparency = 0 })
		local values = data[kind]
		local sums, total = thirdsOf(values, data.columns)
		if kind == "heat" then
			self:_heat(layer, values, data.columns, data.rows, 20, 0, 1)
		else
			-- Resplandor rojo difuminado y, encima, un punto por zona de gol (más grande cuantos más goles).
			self:_heat(layer, values, data.columns, data.rows, 15, 1.6, 1)
			local order = 0
			for index, value in ipairs(values) do
				if value > 0 then
					local x = ((index - 1) % data.columns + 0.5) * MAP_WIDTH / data.columns
					local y = ((index - 1) // data.columns + 0.5) * MAP_HEIGHT / data.rows
					local size = math.min(18, 7 + value * 2)
					local mark = box(layer, "GoalMark", x, y, 0, 0, COLORS.low, 9, 9)
					mark.AnchorPoint = Vector2.new(0.5, 0.5)
					mark.BackgroundTransparency = 0
					create("UIStroke", mark, { Color = COLORS.text, Thickness = 1 })
					tween(mark, 0.35, { Size = UDim2.fromOffset(size, size) }, 0.2 + math.min(order, 20) * 0.04,
						Enum.EasingStyle.Back)
					order += 1
				end
			end
		end
		pitchLines(layer)
		for third, row in ipairs(map.thirds) do
			local share = total > 0 and sums[third] / total or 0
			row.bar.Size = UDim2.fromOffset(0, 4)
			tween(row.bar, 0.7, { Size = UDim2.fromOffset(196 * share, 4) }, 0.15 + third * 0.08)
			row.value.Text = total > 0 and string.format("%d%%", math.floor(share * 100 + 0.5)) or "-"
		end
		if total == 0 then
			map.note.Text = kind == "heat" and "Todavía sin partidos terminados." or "Todavía sin goles."
		else
			map.note.Text = "Se ataca hacia la derecha →"
		end
	end
end


function ProfilePanel:_stopOvrPulse()
	if self.ovrPulse then
		self.ovrPulse:Cancel()
		self.ovrPulse = nil
	end
end

function ProfilePanel:_renderOvr(animate)
	local data = self.data
	if not data or not self.ovrBadge then
		return
	end
	local value = math.clamp(math.floor((tonumber(data.ovr) or 40) + 0.5), 40, 99)
	self.ovrBadge.Visible = true
	self:_stopOvrPulse()

	if animate then
		-- Keep the diamond still: only the compact badge settles into place.
		self.ovrScale.Scale = 0.88
		self.ovrArrow.GroupTransparency = 1
		local entrance = tween(self.ovrScale, 0.28, { Scale = 1.04 }, 0.12, Enum.EasingStyle.Back)
		entrance.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and self.ovrScale and self.ovrScale.Parent then
				tween(self.ovrScale, 0.12, { Scale = 1 }, 0, Enum.EasingStyle.Quad)
			end
		end)

		local arrowFade = tween(self.ovrArrow, 0.2, { GroupTransparency = 0 }, 0.28, Enum.EasingStyle.Quad)
		arrowFade.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and self.isOpen and self.ovrArrow and self.ovrArrow.Parent then
				-- Very restrained breathing on the green chevron; the silver frame stays still.
				self.ovrPulse = TweenService:Create(self.ovrArrow,
					TweenInfo.new(1.15, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ GroupTransparency = 0.18 })
				self.ovrPulse:Play()
			end
		end)
		self:_count(self.ovrNumber, value, 0.18, 0.72, "%d", 40)
	else
		self.ovrScale.Scale = 1
		self.ovrArrow.GroupTransparency = 0
		self.ovrNumber.Text = tostring(value)
	end
end

function ProfilePanel:_render()
	local data = self.data
	self.status.Text = ""
	self.body.Visible = true
	self.displayName.Text = data.displayName
	self.userName.Text = "@" .. data.name
	self.flag.Visible = true
	CountryFlags.draw(self.flag, data.country)
	self.country.Text = CountryFlags.name(data.country)
	self.clubLine.Text = data.club and ("Club: " .. data.club) or ""
	-- Stats, like button and both maps.
	self:_renderStats()
	self:_renderOvr(true)
	self:_renderLike(true)
	self:_renderMaps()
	self:_showStage(data.userId)
end

return ProfilePanel
