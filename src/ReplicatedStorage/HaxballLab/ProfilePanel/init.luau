-- The player profile window (#12): identity, stat ratings (#13: hexagon and bars), the activity and goal
-- maps and "Me gusta". It only draws what the server sends over the Profile remote.
local Players = game:GetService("Players")

local lab = script.Parent
local UiFeedback = require(lab:WaitForChild("UiFeedback"))
local CountryFlags = require(lab:WaitForChild("CountryFlags"))
local Profile = require(lab:WaitForChild("StadiumReference2D"))

local ProfilePanel = {}
ProfilePanel.__index = ProfilePanel

local WIDTH, HEIGHT = 800, 456
local HEADER = 92
local MAP_WIDTH, MAP_HEIGHT = 300, 144
-- Dark slate (the home screen's ink and card colours) with the game's gold as the one accent: gold banner,
-- ring, tabs and hexagon. The green/yellow/red of the rating bars and the pitch stay: they carry meaning.
local COLORS = {
	window = Color3.fromRGB(18, 26, 36),
	card = Color3.fromRGB(28, 38, 50),
	pill = Color3.fromRGB(38, 50, 64),
	track = Color3.fromRGB(50, 64, 80),
	gold = Color3.fromRGB(247, 196, 72),
	bannerFrom = Color3.fromRGB(247, 196, 72),
	bannerMiddle = Color3.fromRGB(238, 176, 58),
	bannerTo = Color3.fromRGB(214, 143, 42),
	ink = Color3.fromRGB(18, 26, 36),
	inkSoft = Color3.fromRGB(88, 62, 14),
	text = Color3.fromRGB(248, 250, 244),
	soft = Color3.fromRGB(170, 182, 194),
	dark = Color3.fromRGB(14, 20, 30),
	low = Color3.fromRGB(230, 72, 82),
	mid = Color3.fromRGB(244, 196, 48),
	high = Color3.fromRGB(62, 200, 96),
	pitch = Color3.fromRGB(44, 104, 56),
	stripe = Color3.fromRGB(50, 114, 62),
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
local SHORT = { ["Potencia de disparo"] = "Potencia", ["Duelos ganados"] = "Duelos" }

-- Rating colour: red low, yellow middle, green high.
function ProfilePanel.colorOf(value)
	if value >= 80 then
		return COLORS.high
	elseif value >= 60 then
		return COLORS.mid
	end
	return COLORS.low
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
	create("UICorner", item, { CornerRadius = UDim.new(0, 8) })
	return item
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
	local self = setmetatable({ options = options, isOpen = false, targetId = nil, data = nil, map = "heat" }, ProfilePanel)
	options.remote.OnClientEvent:Connect(function(kind, value, extra)
		self:_receive(kind, value, extra)
	end)
	return self
end

function ProfilePanel:_build()
	self.gui = create("ScreenGui", self.options.playerGui, {
		Name = "SimpleSoccerProfile",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		-- Above the menu (15) and the touch controls (30), below the settings window (40).
		DisplayOrder = 35,
		Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	-- A light dim: the lobby stays visible around the window.
	local scrim = create("TextButton", self.gui, {
		Name = "Scrim",
		Selectable = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(6, 10, 14),
		BackgroundTransparency = 0.55,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 1,
	})
	scrim.Activated:Connect(function()
		self:close()
	end)
	local window = create("TextButton", self.gui, {
		Name = "Window",
		Selectable = false,
		AutoButtonColor = false,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		BackgroundColor3 = COLORS.window,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	create("UICorner", window, { CornerRadius = UDim.new(0, 18) })
	self.window = window
	self.scale = create("UIScale", window, { Scale = 1 })

	-- White under the gradient, which gives it its colours.
	local header = box(window, "Header", 10, 10, WIDTH - 20, HEADER - 14, Color3.new(1, 1, 1), 3, 12)
	create("UIGradient", header, {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, COLORS.bannerFrom),
			ColorSequenceKeypoint.new(0.55, COLORS.bannerMiddle),
			ColorSequenceKeypoint.new(1, COLORS.bannerTo),
		}),
		Rotation = 12,
	})
	local ring = box(header, "AvatarRing", 12, 9, 60, 60, COLORS.ink, 4, 30)
	self.avatar = create("ImageLabel", ring, {
		Name = "Avatar",
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.fromOffset(54, 54),
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
		ZIndex = 5,
	})
	create("UICorner", self.avatar, { CornerRadius = UDim.new(1, 0) })
	self.displayName = label(header, "DisplayName", "", 86, 9, 250, 28, 23, COLORS.ink, 4)
	self.userName = label(header, "UserName", "", 86, 36, 250, 16, 12, COLORS.inkSoft, 4)
	self.flag = box(header, "Flag", 86, 56, 22, 14, COLORS.pill, 4)
	self.flag.ClipsDescendants = true
	self.country = label(header, "Country", "", 114, 54, 220, 18, 12, COLORS.ink, 4)
	self.matches = label(header, "Matches", "", 350, 29, 200, 20, 13, COLORS.ink, 4, Enum.TextXAlignment.Center)
	self.clubLine = label(header, "Club", "", 350, 52, 200, 18, 12, COLORS.inkSoft, 4, Enum.TextXAlignment.Center)
	self.like = button(header, "LikeButton", "ME GUSTA", 576, 21, 140, 36, 4)
	self.like.Activated:Connect(function()
		local data = self.data
		if data and not data.own and not data.liked then
			self.options.remote:FireServer("like", data.userId)
		end
	end)
	local close = button(header, "CloseButton", "X", 728, 21, 40, 36, 4)
	close.Activated:Connect(function()
		self:close()
	end)

	self.status = label(window, "Status", "", 0, 240, WIDTH, 30, 18, COLORS.soft, 4, Enum.TextXAlignment.Center)

	self.body = create("Frame", window, {
		Name = "Body",
		Position = UDim2.fromOffset(0, HEADER),
		Size = UDim2.fromOffset(WIDTH, HEIGHT - HEADER),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	self.stats = box(self.body, "Stats", 10, 4, 470, HEIGHT - HEADER - 14, COLORS.card, 4, 12)
	self.heatTab = button(self.body, "HeatTab", "ACTIVIDAD", 490, 4, 148, 30, 4)
	self.goalTab = button(self.body, "GoalTab", "GOLES", 642, 4, 148, 30, 4)
	self.heatTab.Activated:Connect(function()
		self:setMap("heat")
	end)
	self.goalTab.Activated:Connect(function()
		self:setMap("goals")
	end)
	self.mapHost = box(self.body, "Map", 490, 40, MAP_WIDTH, MAP_HEIGHT, COLORS.pitch, 4)
	self.mapHost.ClipsDescendants = true
	self.mapNote = label(self.body, "MapNote", "", 490, 188, 300, 16, 11, COLORS.soft, 4, Enum.TextXAlignment.Center)
	self.radar = box(self.body, "Radar", 490, 208, 300, 146, COLORS.card, 4, 12)
end

function ProfilePanel:_fit()
	local size = self.gui.AbsoluteSize
	if size and size.X > 0 and size.Y > 0 then
		self.scale.Scale = math.min(1, (size.X - 24) / WIDTH, (size.Y - 20) / HEIGHT)
	end
end

function ProfilePanel:open(userId)
	if type(userId) ~= "number" then
		return
	end
	if not self.gui then
		self:_build()
	end
	self.targetId = userId
	self.data = nil
	self.map = "heat"
	self.isOpen = true
	self.gui.Enabled = true
	self:_fit()
	self.body.Visible = false
	self.like.Visible = false
	self.flag.Visible = false
	self.country.Text = ""
	self.matches.Text = ""
	self.clubLine.Text = ""
	self.status.Text = "Cargando perfil..."
	local other = Players:GetPlayerByUserId(userId)
	self.displayName.Text = other and other.DisplayName or ""
	self.userName.Text = other and ("@" .. other.Name) or ""
	self.avatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(math.floor(userId)) .. "&w=100&h=100"
	UiFeedback.play("panelOpen")
	self.options.remote:FireServer("get", userId)
	task.delay(8, function()
		if self.isOpen and self.targetId == userId and not self.data then
			self.status.Text = "No se pudo cargar el perfil. Ciérralo y prueba otra vez."
		end
	end)
end

function ProfilePanel:close()
	if not self.isOpen then
		return
	end
	self.isOpen = false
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
		else
			self.like.Text = "REINTENTAR"
		end
	end
end

function ProfilePanel:_renderLike()
	local data = self.data
	self.like.Visible = true
	if data.own then
		self.like.Text = data.likes and (tostring(data.likes) .. " ME GUSTA") or "ME GUSTA: --"
		self.like.BackgroundColor3 = COLORS.ink
		self.like.TextColor3 = COLORS.gold
	else
		self.like.Text = data.liked and "TE GUSTA" or "ME GUSTA"
		self.like.BackgroundColor3 = data.liked and COLORS.ink or COLORS.text
		self.like.TextColor3 = data.liked and COLORS.gold or COLORS.ink
	end
end

-- The hexagon: one vertex per stat, centre = 0, rim = 100.
function ProfilePanel:_hexagon(parent, stats)
	local cx, cy, radius = 150, 72, 48
	local function point(index, value)
		local angle = math.rad(-90 + (index - 1) * 60)
		local r = radius * math.clamp(value, 0, 100) / 100
		return cx + math.cos(angle) * r, cy + math.sin(angle) * r
	end
	local host = box(parent, "Hexagon", 0, 0, 300, 146, COLORS.card, 5)
	host.BackgroundTransparency = 1
	local shape = {}
	for index, stat in ipairs(stats) do
		shape[index] = { point(index, stat.value) }
	end
	-- Fill, as horizontal strips (there is no polygon primitive).
	local top, bottom = math.huge, -math.huge
	for _, p in ipairs(shape) do
		top, bottom = math.min(top, p[2]), math.max(bottom, p[2])
	end
	for y = math.floor(top), math.ceil(bottom), 3 do
		local crossings = {}
		for index, a in ipairs(shape) do
			local b = shape[index % #shape + 1]
			local middle = y + 1.5
			if (a[2] <= middle) ~= (b[2] <= middle) then
				table.insert(crossings, a[1] + (middle - a[2]) / (b[2] - a[2]) * (b[1] - a[1]))
			end
		end
		table.sort(crossings)
		for i = 1, #crossings - 1, 2 do
			local strip = box(host, "Fill", crossings[i], y, crossings[i + 1] - crossings[i], 3, COLORS.gold, 6)
			strip.BackgroundTransparency = 0.45
		end
	end
	for _, ring in ipairs({ 40, 70, 100 }) do
		for index = 1, 6 do
			local x1, y1 = point(index, ring)
			local x2, y2 = point(index % 6 + 1, ring)
			line(host, x1, y1, x2, y2, Color3.fromRGB(78, 92, 108), 1, 7)
		end
	end
	for index, stat in ipairs(stats) do
		local next = shape[index % 6 + 1]
		line(host, shape[index][1], shape[index][2], next[1], next[2], COLORS.gold, 2, 8)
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
		label(host, "Axis", string.format("%s %d", stat.label, math.floor(stat.value)), left, y - 9, 120, 18, 12, COLORS.text, 9, align)
	end
end

-- Three columns by two rows: each stat with its value chip and, under it, its sub-stats with thin bars.
function ProfilePanel:_renderStats()
	for _, holder in ipairs({ self.stats, self.radar }) do
		for _, child in ipairs(holder:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
	end
	local data = self.data
	self:_hexagon(self.radar, data.stats)
	local columnWidth = 136
	local function bar(parent, y, width, height, value)
		local track = box(parent, "Track", 0, y, width, height, COLORS.track, 6, 2)
		box(track, "Bar", 0, 0, width * math.clamp(value, 0, 100) / 100, height, ProfilePanel.colorOf(value), 7, 2)
	end
	for index, stat in ipairs(data.stats) do
		local column, row = (index - 1) % 3, (index - 1) // 3
		local host = box(self.stats, "Stat", 14 + column * (columnWidth + 17), 14 + row * 182, columnWidth,
			row == 0 and 168 or 112, COLORS.card, 5)
		host.BackgroundTransparency = 1
		local color = ProfilePanel.colorOf(stat.value)
		label(host, "Name", stat.label, 0, 0, columnWidth - 36, 22, 15, COLORS.text, 6)
		local chip = box(host, "Chip", columnWidth - 32, 0, 32, 24, color, 6, 6)
		chip.BackgroundTransparency = 0.82
		label(host, "Value", tostring(math.floor(stat.value)), columnWidth - 32, 0, 32, 24, 14, color, 7, Enum.TextXAlignment.Center)
		bar(host, 27, columnWidth - 44, 4, stat.value)
		for order, sub in ipairs(stat.subs) do
			local item = box(host, "Sub", 0, 40 + (order - 1) * 31, columnWidth, 29, COLORS.card, 5)
			item.BackgroundTransparency = 1
			label(item, "Name", SHORT[sub.label] or sub.label, 0, 0, columnWidth - 28, 18, 12, COLORS.soft, 6)
			label(item, "Value", tostring(math.floor(sub.value)), columnWidth - 28, 0, 28, 18, 12, ProfilePanel.colorOf(sub.value), 6,
				Enum.TextXAlignment.Right)
			bar(item, 21, columnWidth, 3, sub.value)
		end
	end
	self.matches.Text = string.format("Partidos valorados: %d", data.matches or 0)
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
function ProfilePanel:_heat(values, columns, rows, sigma, floor, gamma)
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
					local zone = box(self.mapHost, "Zone", start * HEAT_STEP, gy * HEAT_STEP,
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
		item.BackgroundColor3 = tab == kind and COLORS.gold or COLORS.pill
		item.TextColor3 = tab == kind and COLORS.dark or COLORS.text
	end
	for _, child in ipairs(self.mapHost:GetChildren()) do
		if not child:IsA("UICorner") then
			child:Destroy()
		end
	end
	local width, height = MAP_WIDTH, MAP_HEIGHT
	local bounds, play = Profile.Bounds, Profile.PlayArea
	for stripe = 1, 9, 2 do
		box(self.mapHost, "Stripe", stripe * width / 10, 0, width / 10, height, COLORS.stripe, 4)
	end
	local values = data[kind]
	local total = 0
	for _, value in ipairs(values) do
		total += value
	end
	if kind == "heat" then
		self:_heat(values, data.columns, data.rows, 17, 0, 0.7)
	else
		-- A repeated spot burns hotter than a single goal.
		self:_heat(values, data.columns, data.rows, 13, 1.6, 1)
	end
	-- Pitch lines on top of the cells.
	local function px(x)
		return (x + bounds.halfWidth) / bounds.spanWidth * width
	end
	local function py(y)
		return (bounds.halfHeight - y) / bounds.spanHeight * height
	end
	local function segment(x1, y1, x2, y2)
		line(self.mapHost, px(x1), py(y1), px(x2), py(y2), COLORS.line, 1.5, 8)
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
	local circle = box(self.mapHost, "Circle", width / 2 - diameter / 2, height / 2 - diameter / 2, diameter, diameter, COLORS.line, 8, diameter / 2)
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
	self:_renderLike()
	self:_renderStats()
	self:setMap(self.map)
end

return ProfilePanel
