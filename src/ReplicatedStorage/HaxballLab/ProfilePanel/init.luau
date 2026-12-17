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
local CARD_GAP, ROW_HEIGHTS = 8, { 168, 112 }
local STATS_HEIGHT = ROW_HEIGHTS[1] + ROW_HEIGHTS[2] + CARD_GAP * 3 + 36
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
	pitch = Color3.fromRGB(30, 78, 44),
	stripe = Color3.fromRGB(35, 88, 50),
	line = Color3.fromRGB(214, 232, 212),
}
-- Heat ramp, from the faint rim of a zone to its core.
local HEAT = {
	{ 0, Color3.fromRGB(150, 220, 80) },
	{ 0.35, Color3.fromRGB(248, 218, 50) },
	{ 0.65, Color3.fromRGB(255, 134, 36) },
	{ 1, Color3.fromRGB(226, 40, 48) },
}
local HEAT_STEP = 4 -- size of one painted square of the heat map, in pixels
local HEAT_LEVELS = 14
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

local function label(parent, name, content, x, y, width, height, size, color, z, align)
	return create("TextLabel", parent, {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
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
		Font = Enum.Font.GothamBold,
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
	local self = setmetatable({ options = options, isOpen = false, targetId = nil, data = nil, map = "heat", page = "stats",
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
	label(window, "Title", "PERFIL", 24, barTop, 120, BAR - 8, 24, COLORS.gold, 4)
	local tabsX = math.floor(width / 2 - 140)
	local tabs = box(window, "PageTabs", tabsX, barTop + 6, 280, BAR - 16, COLORS.card, 4, 6)
	self.pageIndicator = box(tabs, "PageIndicator", 2, BAR - 19, 136, 3, COLORS.gold, 5)
	self.statsTab = button(tabs, "StatsTab", "ATRIBUTOS", 0, 0, 140, BAR - 16, 6)
	self.mapsTab = button(tabs, "MapsTab", "MAPAS", 140, 0, 140, BAR - 16, 6)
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
	local right = math.clamp(math.floor(width * 0.57), 500, 660)
	local left = width - right - 24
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
	self.displayName = label(info, "DisplayName", "", 0, 0, right - 170, 32, 28, COLORS.text, 4)
	self.userName = label(info, "UserName", "", 0, 32, right - 170, 16, 12, COLORS.gold, 4)
	self.flag = box(info, "Flag", 0, 53, 22, 14, COLORS.pill, 4)
	self.flag.ClipsDescendants = true
	self.country = label(info, "Country", "", 28, 51, 180, 18, 12, COLORS.soft, 4)
	self.clubLine = label(info, "Club", "", 212, 51, right - 212, 18, 12, COLORS.soft, 4)
	self.like = button(info, "LikeButton", "ME GUSTA", right - 156, 6, 156, 36, 4)
	self.like.Activated:Connect(function()
		local data = self.data
		if data and not data.own and not data.liked then
			self.options.remote:FireServer("like", data.userId)
		end
	end)
	-- Career totals.
	local totals = box(info, "Totals", 0, 76, right, 48, COLORS.card, 4, 6)
	self.totals = totals
	self.totalLabels = {}
	local third = math.floor(right / 3)
	for index, entry in ipairs({ { "TotalMatches", "PARTIDOS" }, { "TotalGoals", "GOLES" }, { "TotalAssists", "ASISTENCIAS" } }) do
		local x = (index - 1) * third
		self.totalLabels[entry[1]] = label(totals, entry[1], "", x, 2, third, 28, 23, COLORS.text, 5, Enum.TextXAlignment.Center)
		label(totals, "Caption", entry[2], x, 30, third, 14, 10, COLORS.gold, 5, Enum.TextXAlignment.Center)
		if index > 1 then
			box(totals, "Divider", x, 8, 1, 32, COLORS.tileEdge, 5)
		end
	end
	-- Scrolls when the screen is too short for both rows (phones).
	self.stats = create("ScrollingFrame", info, {
		Name = "Stats",
		Position = UDim2.fromOffset(0, 128),
		Size = UDim2.fromOffset(right, height - 140),
		CanvasSize = UDim2.fromOffset(0, STATS_HEIGHT),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = COLORS.gold,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	self.cardWidth = math.floor((right - CARD_GAP * 2 - 6) / 3)
end

function ProfilePanel:_buildMapsPage(body, width, height)
	local page = create("Frame", body, { Name = "MapsPage", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Visible = false, ZIndex = 3 })
	self.mapsPage = page
	local zoom = math.clamp(math.min((width - 72) / 2 / MAP_WIDTH, (height - 90) / (MAP_HEIGHT + 56)), 0.8, 1.9)
	local mapWidth, mapHeight = math.floor(MAP_WIDTH * zoom), math.floor(MAP_HEIGHT * zoom)
	local gap = math.floor((width - mapWidth * 2) / 3)
	local y = math.max(8, math.floor((height - mapHeight - 90) / 2))
	-- A block laid out at the map's own size and enlarged as one.
	local function column(name, x, contentHeight)
		local frame = box(page, name, x, y, MAP_WIDTH, contentHeight, COLORS.card, 4, 8)
		frame.BackgroundTransparency = 1
		create("UIScale", frame, { Scale = zoom })
		return frame
	end
	local maps = column("MapColumn", gap, MAP_HEIGHT + 56)
	local tabs = box(maps, "Tabs", 0, 0, 300, 30, COLORS.card, 4, 6)
	self.tabIndicator = box(tabs, "TabIndicator", 2, 27, 146, 3, COLORS.gold, 5)
	self.heatTab = button(tabs, "HeatTab", "ACTIVIDAD", 0, 0, 150, 30, 6)
	self.goalTab = button(tabs, "GoalTab", "GOLES", 150, 0, 150, 30, 6)
	for _, item in ipairs({ self.heatTab, self.goalTab }) do
		item.BackgroundTransparency = 1
		item.AutoButtonColor = false
	end
	self.heatTab.Activated:Connect(function()
		self:setMap("heat")
	end)
	self.goalTab.Activated:Connect(function()
		self:setMap("goals")
	end)
	self.mapHost = box(maps, "Map", 0, 36, MAP_WIDTH, MAP_HEIGHT, COLORS.pitch, 4)
	self.mapHost.ClipsDescendants = true
	create("UICorner", self.mapHost, { CornerRadius = UDim.new(0, 6) })
	self.mapNote = label(maps, "MapNote", "", 0, MAP_HEIGHT + 40, 300, 16, 11, COLORS.soft, 4, Enum.TextXAlignment.Center)
	local shape = column("HexColumn", gap * 2 + mapWidth, MAP_HEIGHT + 56)
	self.radar = box(shape, "Radar", 0, 0, 300, 180, COLORS.card, 4, 8)
end

function ProfilePanel:setPage(page)
	self.page = page
	local maps = page == "maps"
	self.mapsPage.Visible = maps
	self.statsPage.Visible = not maps
	self.statsTab.TextColor3 = maps and COLORS.soft or COLORS.text
	self.mapsTab.TextColor3 = maps and COLORS.text or COLORS.soft
	tween(self.pageIndicator, 0.25, { Position = UDim2.fromOffset(maps and 142 or 2, BAR - 19) }, 0, Enum.EasingStyle.Back)
end

function ProfilePanel:open(userId)
	if type(userId) ~= "number" then
		return
	end
	self:_dropStage()
	self:_stopCounting()
	self:_build()
	self.targetId = userId
	self.data = nil
	self.map = "heat"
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
			self.like.Text = "REINTENTAR"
		end
	end
end

-- Counters: a text that climbs from 0 to its target, driven by one Heartbeat connection while any is running.
function ProfilePanel:_count(textLabel, target, delay, seconds, pattern)
	pattern = pattern or "%d"
	textLabel.Text = string.format(pattern, 0)
	table.insert(self.counters, { label = textLabel, target = target, delay = delay, seconds = seconds, age = 0, pattern = pattern })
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
			item.label.Text = string.format(item.pattern, math.floor(item.target * (1 - (1 - t) ^ 3)))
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
			self:_count(like, data.likes, 0.5, 0.8, "%d ME GUSTA")
		else
			like.Text = data.likes and (tostring(data.likes) .. " ME GUSTA") or "ME GUSTA: --"
		end
	else
		like.Text = data.liked and "TE GUSTA" or "ME GUSTA"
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

-- The hexagon: one vertex per stat, centre = 0, rim = 100. The shape grows from the centre; the labels fade in.
function ProfilePanel:_hexagon(parent, stats)
	local cx, cy, radius = 150, 90, 60
	local function point(index, value)
		local angle = math.rad(-90 + (index - 1) * 60)
		local r = radius * math.clamp(value, 0, 100) / 100
		return cx + math.cos(angle) * r, cy + math.sin(angle) * r
	end
	local host = box(parent, "Hexagon", 0, 0, 300, 180, COLORS.card, 5)
	host.BackgroundTransparency = 1
	local shape = box(host, "Shape", cx, cy, 300, 180, COLORS.card, 5)
	shape.AnchorPoint = Vector2.new(0.5, 0.5)
	shape.BackgroundTransparency = 1
	-- UIScale grows about the anchor point, so the drawing opens out from the centre.
	local grow = create("UIScale", shape, { Scale = 0.05 })
	-- Shape coordinates start at the frame's corner: the frame is centred on (cx, cy), so they match `point`.
	local points = {}
	for index, stat in ipairs(stats) do
		points[index] = { point(index, stat.value) }
	end
	local top, bottom = math.huge, -math.huge
	for _, p in ipairs(points) do
		top, bottom = math.min(top, p[2]), math.max(bottom, p[2])
	end
	for y = math.floor(top), math.ceil(bottom), 3 do
		local crossings = {}
		for index, a in ipairs(points) do
			local b = points[index % #points + 1]
			local middle = y + 1.5
			if (a[2] <= middle) ~= (b[2] <= middle) then
				table.insert(crossings, a[1] + (middle - a[2]) / (b[2] - a[2]) * (b[1] - a[1]))
			end
		end
		table.sort(crossings)
		for i = 1, #crossings - 1, 2 do
			local strip = box(shape, "Fill", crossings[i], y, crossings[i + 1] - crossings[i], 3, COLORS.gold, 6)
			strip.BackgroundTransparency = 0.45
		end
	end
	for _, ring in ipairs({ 40, 70, 100 }) do
		for index = 1, 6 do
			local x1, y1 = point(index, ring)
			local x2, y2 = point(index % 6 + 1, ring)
			line(shape, x1, y1, x2, y2, Color3.fromRGB(78, 92, 108), 1, 7)
		end
	end
	self.dots, self.axes = {}, {}
	for index, stat in ipairs(stats) do
		local nextPoint = points[index % 6 + 1]
		line(shape, points[index][1], points[index][2], nextPoint[1], nextPoint[2], COLORS.gold, 2, 8)
		local dot = box(shape, "Dot", points[index][1] - 4, points[index][2] - 4, 8, 8, COLORS.gold, 9, 4)
		dot.AnchorPoint = Vector2.new(0, 0)
		self.dots[index] = dot
		local angle = math.rad(-90 + (index - 1) * 60)
		local x, y = cx + math.cos(angle) * (radius + 12), cy + math.sin(angle) * (radius + 12)
		local side = math.cos(angle)
		local align = Enum.TextXAlignment.Center
		local left = x - 60
		if side > 0.3 then
			align, left = Enum.TextXAlignment.Left, x
		elseif side < -0.3 then
			align, left = Enum.TextXAlignment.Right, x - 120
		end
		local axis = label(host, "Axis", string.format("%s %d", stat.label, math.floor(stat.value)), left, y - 9, 120, 18, 12,
			COLORS.text, 9, align)
		axis.TextTransparency = 1
		tween(axis, 0.3, { TextTransparency = 0 }, 0.75)
		self.axes[index] = axis
	end
	tween(grow, 0.6, { Scale = 1 }, 0.35, Enum.EasingStyle.Back)
end

-- Lights one stat: its card border, its hexagon vertex and its label. `index` nil puts everything back.
function ProfilePanel:_highlight(index)
	if self.lit == index then
		return
	end
	self.lit = index
	for position, card in ipairs(self.cards) do
		local on = position == index
		card.stroke.Color = on and COLORS.gold or COLORS.tileEdge
		card.stroke.Thickness = on and 2 or 1
	end
	for position, dot in ipairs(self.dots) do
		local on = position == index
		dot.BackgroundColor3 = on and Color3.new(1, 1, 1) or COLORS.gold
		tween(dot, 0.12, { Size = on and UDim2.fromOffset(14, 14) or UDim2.fromOffset(8, 8),
			Position = on and UDim2.fromOffset(dot.Position.X.Offset - (14 - dot.Size.X.Offset) / 2,
				dot.Position.Y.Offset - (14 - dot.Size.Y.Offset) / 2)
				or UDim2.fromOffset(dot.Position.X.Offset + (dot.Size.X.Offset - 8) / 2,
					dot.Position.Y.Offset + (dot.Size.Y.Offset - 8) / 2) })
	end
	for position, axis in ipairs(self.axes) do
		axis.TextColor3 = position == index and COLORS.gold or COLORS.text
	end
end

-- Six cards (name, value, main bar and its sub-stats) and, under them, the best stat. Everything enters one
-- after the other: the card rises and fades in, its bars fill and its numbers climb.
function ProfilePanel:_renderStats()
	for _, holder in ipairs({ self.stats, self.radar }) do
		for _, child in ipairs(holder:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
	end
	self:_stopCounting()
	self.cards, self.lit = {}, nil
	local data = self.data
	self:_hexagon(self.radar, data.stats)
	local cardWidth = self.cardWidth
	local inner = cardWidth - 20
	local rowHeights = ROW_HEIGHTS
	local function bar(parent, y, height, value, delay, seconds)
		local track = box(parent, "Track", 10, y, inner, height, COLORS.track, 6, 1)
		local fill = box(track, "Bar", 0, 0, 0, height, ProfilePanel.colorOf(value), 7, 1)
		tween(fill, seconds, { Size = UDim2.fromOffset(inner * math.clamp(value, 0, 100) / 100, height) }, delay)
	end
	local best
	for index, stat in ipairs(data.stats) do
		if not best or stat.value > best.value then
			best = stat
		end
		local column, row = (index - 1) % 3, (index - 1) // 3
		local x, y = column * (cardWidth + CARD_GAP), row == 0 and 0 or rowHeights[1] + CARD_GAP
		local delay = 0.05 + (index - 1) * 0.07
		local card = create("CanvasGroup", self.stats, {
			Name = "Stat",
			Position = UDim2.fromOffset(x, y + 14),
			Size = UDim2.fromOffset(cardWidth, rowHeights[row + 1]),
			BackgroundColor3 = COLORS.tile,
			BorderSizePixel = 0,
			GroupTransparency = 1,
			ZIndex = 5,
		})
		create("UICorner", card, { CornerRadius = UDim.new(0, 6) })
		local stroke = create("UIStroke", card, { Color = COLORS.tileEdge, Thickness = 1 })
		self.cards[index] = { stroke = stroke }
		tween(card, 0.35, { GroupTransparency = 0, Position = UDim2.fromOffset(x, y) }, delay)
		local color = ProfilePanel.colorOf(stat.value)
		-- The big number with what the last match changed beside it, then the name.
		local value = label(card, "Value", "0", 10, 4, 52, 34, 30, color, 7)
		self:_count(value, math.floor(stat.value), delay + 0.1, 0.8)
		changeLabel(card, "Change", stat.change, 56, 12, 40, 16, 6)
		label(card, "Name", stat.label, 96, 8, cardWidth - 104, 22, 13, COLORS.text, 6, Enum.TextXAlignment.Right)
		bar(card, 40, 4, stat.value, delay + 0.15, 0.7)
		for order, sub in ipairs(stat.subs) do
			local top = 52 + (order - 1) * 28
			label(card, "SubName", SHORT[sub.label] or sub.label, 10, top, cardWidth - 92, 16, 12, COLORS.soft, 6)
			changeLabel(card, "SubChange", sub.change, cardWidth - 82, top, 40, 16, 6)
			local number = label(card, "SubValue", "0", cardWidth - 40, top, 30, 16, 12, ProfilePanel.colorOf(sub.value), 6,
				Enum.TextXAlignment.Right)
			self:_count(number, math.floor(sub.value), delay + 0.2 + order * 0.05, 0.7)
			bar(card, top + 19, 2, sub.value, delay + 0.2 + order * 0.05, 0.6)
		end
		-- Hover (or a tap on a phone) lights the same stat in the hexagon.
		local hit = create("TextButton", card, {
			Name = "StatHit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 20,
		})
		hit.MouseEnter:Connect(function()
			self:_highlight(index)
		end)
		hit.MouseLeave:Connect(function()
			self:_highlight(nil)
		end)
		hit.SelectionGained:Connect(function()
			self:_highlight(index)
		end)
		hit.SelectionLost:Connect(function()
			self:_highlight(nil)
		end)
		hit.Activated:Connect(function()
			self:_highlight(self.lit == index and nil or index)
		end)
	end
	-- Best stat, in the strip under the cards.
	local stripY = rowHeights[1] + rowHeights[2] + CARD_GAP * 2
	local strip = create("CanvasGroup", self.stats, {
		Name = "Highlight",
		Position = UDim2.fromOffset(0, stripY + 10),
		Size = UDim2.fromOffset(cardWidth * 3 + CARD_GAP * 2, 36),
		BackgroundColor3 = COLORS.tile,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		ZIndex = 5,
	})
	create("UICorner", strip, { CornerRadius = UDim.new(0, 6) })
	create("UIStroke", strip, { Color = COLORS.tileEdge, Thickness = 1 })
	box(strip, "Accent", 0, 0, 5, 36, COLORS.gold, 6)
	label(strip, "Caption", "DESTACADO", 18, 0, 110, 36, 12, COLORS.gold, 6)
	label(strip, "BestName", best.label, 132, 0, 200, 36, 16, COLORS.text, 6)
	local bestValue = label(strip, "BestValue", "0", cardWidth * 3 + CARD_GAP * 2 - 74, 0, 62, 36, 22, ProfilePanel.colorOf(best.value), 6,
		Enum.TextXAlignment.Right)
	self:_count(bestValue, math.floor(best.value), 0.65, 0.8)
	tween(strip, 0.35, { GroupTransparency = 0, Position = UDim2.fromOffset(0, stripY) }, 0.55)

	-- Career totals in the banner.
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
				if level < 2 then
					level = 0
				end
			end
			if level ~= current then
				if current > 0 then
					local t = current / HEAT_LEVELS
					local zone = box(layer, "Zone", start * HEAT_STEP, gy * HEAT_STEP,
						math.min(gx * HEAT_STEP, MAP_WIDTH) - start * HEAT_STEP, HEAT_STEP, heatColor(t), 5)
					zone.BackgroundTransparency = math.max(0.12, 0.92 - t * 1.05)
				end
				start, current = gx, level
			end
		end
	end
end

function ProfilePanel:setMap(kind)
	self.map = kind
	local data = self.data
	if not data then
		return
	end
	for tab, item in pairs({ heat = self.heatTab, goals = self.goalTab }) do
		item.TextColor3 = tab == kind and COLORS.text or COLORS.soft
	end
	tween(self.tabIndicator, 0.25, { Position = UDim2.fromOffset(kind == "heat" and 2 or 152, 27) }, 0, Enum.EasingStyle.Back)
	-- Cross-fade: the old map fades out while the new one fades in over it.
	local previous = self.mapLayer
	if previous then
		local fade = tween(previous, 0.25, { GroupTransparency = 1 })
		fade.Completed:Connect(function()
			previous:Destroy()
		end)
	end
	local layer = create("CanvasGroup", self.mapHost, {
		Name = "MapLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		ZIndex = 4,
	})
	self.mapLayer = layer
	tween(layer, 0.3, { GroupTransparency = 0 })
	local width, height = MAP_WIDTH, MAP_HEIGHT
	local bounds, play = Profile.Bounds, Profile.PlayArea
	for stripe = 1, 9, 2 do
		box(layer, "Stripe", stripe * width / 10, 0, width / 10, height, COLORS.stripe, 4)
	end
	local values = data[kind]
	local total = 0
	for _, value in ipairs(values) do
		total += value
	end
	if kind == "heat" then
		self:_heat(layer, values, data.columns, data.rows, 17, 0, 0.7)
	else
		-- A repeated spot burns hotter than a single goal.
		self:_heat(layer, values, data.columns, data.rows, 13, 1.6, 1)
	end
	-- Pitch lines on top of the cells.
	local function px(x)
		return (x + bounds.halfWidth) / bounds.spanWidth * width
	end
	local function py(y)
		return (bounds.halfHeight - y) / bounds.spanHeight * height
	end
	local function segment(x1, y1, x2, y2)
		line(layer, px(x1), py(y1), px(x2), py(y2), COLORS.line, 1.5, 8)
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
	local circle = box(layer, "Circle", width / 2 - diameter / 2, height / 2 - diameter / 2, diameter, diameter, COLORS.line, 8, diameter / 2)
	circle.BackgroundTransparency = 1
	create("UIStroke", circle, { Color = COLORS.line, Thickness = 1.5 })

	if total == 0 then
		self.mapNote.Text = kind == "heat" and "Todavía sin partidos terminados." or "Todavía sin goles."
	else
		self.mapNote.Text = kind == "heat" and "Zonas de actividad · ataca hacia la derecha →"
			or "Desde dónde marcó · ataca hacia la derecha →"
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
	-- A fresh profile starts from nothing: no map from the previous one, tab back on the first.
	for _, child in ipairs(self.mapHost:GetChildren()) do
		if not child:IsA("UICorner") then
			child:Destroy()
		end
	end
	self.mapLayer = nil
	self:_renderStats()
	self:_renderLike(true)
	self:setMap(self.map)
	self.tabIndicator.Position = UDim2.fromOffset(self.map == "heat" and 2 or 152, 27)
	self:_showStage(data.userId)
end

return ProfilePanel
