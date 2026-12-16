-- The player profile window (#12): identity, stat ratings (#13: hexagon and bars), the activity and goal
-- maps and "Me gusta". It only draws what the server sends over the Profile remote.
local Players = game:GetService("Players")

local lab = script.Parent
local UiFeedback = require(lab:WaitForChild("UiFeedback"))
local CountryFlags = require(lab:WaitForChild("CountryFlags"))
local Profile = require(lab:WaitForChild("StadiumReference2D"))

local ProfilePanel = {}
ProfilePanel.__index = ProfilePanel

local WIDTH, HEIGHT = 780, 450
local COLORS = {
	window = Color3.fromRGB(58, 84, 58),
	header = Color3.fromRGB(70, 98, 68),
	card = Color3.fromRGB(46, 68, 47),
	track = Color3.fromRGB(34, 50, 35),
	text = Color3.fromRGB(245, 248, 238),
	soft = Color3.fromRGB(196, 214, 184),
	gold = Color3.fromRGB(242, 190, 62),
	goldText = Color3.fromRGB(43, 56, 32),
	low = Color3.fromRGB(226, 82, 72),
	mid = Color3.fromRGB(242, 196, 62),
	high = Color3.fromRGB(96, 204, 108),
	pitch = Color3.fromRGB(78, 124, 74),
	line = Color3.fromRGB(230, 240, 225),
	heat = Color3.fromRGB(255, 170, 40),
	goal = Color3.fromRGB(235, 60, 50),
}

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
		BackgroundColor3 = COLORS.card,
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
		BackgroundColor3 = Color3.fromRGB(14, 24, 16),
		BackgroundTransparency = 0.6,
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
	create("UICorner", window, { CornerRadius = UDim.new(0, 14) })
	self.window = window
	self.scale = create("UIScale", window, { Scale = 1 })

	local header = box(window, "Header", 0, 0, WIDTH, 76, COLORS.header, 3, 14)
	self.avatar = create("ImageLabel", header, {
		Name = "Avatar",
		Position = UDim2.fromOffset(14, 12),
		Size = UDim2.fromOffset(52, 52),
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	create("UICorner", self.avatar, { CornerRadius = UDim.new(1, 0) })
	self.displayName = label(header, "DisplayName", "", 78, 12, 300, 26, 22, COLORS.text, 4)
	self.userName = label(header, "UserName", "", 78, 42, 300, 20, 14, COLORS.soft, 4)
	self.flag = box(header, "Flag", 392, 27, 34, 22, COLORS.card, 4)
	self.flag.ClipsDescendants = true
	self.country = label(header, "Country", "", 434, 27, 150, 22, 14, COLORS.text, 4)
	self.like = button(header, "LikeButton", "ME GUSTA", 590, 20, 128, 36, 4)
	self.like.Activated:Connect(function()
		local data = self.data
		if data and not data.own and not data.liked then
			self.options.remote:FireServer("like", data.userId)
		end
	end)
	local close = button(header, "CloseButton", "X", 728, 20, 40, 36, 4)
	close.Activated:Connect(function()
		self:close()
	end)

	self.status = label(window, "Status", "", 0, 230, WIDTH, 30, 18, COLORS.soft, 4, Enum.TextXAlignment.Center)

	self.body = create("Frame", window, {
		Name = "Body",
		Position = UDim2.fromOffset(0, 76),
		Size = UDim2.fromOffset(WIDTH, HEIGHT - 76),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	self.stats = create("ScrollingFrame", self.body, {
		Name = "Stats",
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.fromOffset(354, HEIGHT - 96),
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 4,
	})
	create("UICorner", self.stats, { CornerRadius = UDim.new(0, 10) })

	self.heatTab = button(self.body, "HeatTab", "ACTIVIDAD", 380, 10, 186, 34, 4)
	self.goalTab = button(self.body, "GoalTab", "GOLES", 576, 10, 192, 34, 4)
	self.heatTab.Activated:Connect(function()
		self:setMap("heat")
	end)
	self.goalTab.Activated:Connect(function()
		self:setMap("goals")
	end)
	self.mapHost = box(self.body, "Map", 380, 56, 388, 185, COLORS.pitch, 4)
	self.mapHost.ClipsDescendants = true
	self.mapNote = label(self.body, "MapNote", "", 380, 250, 388, 20, 13, COLORS.soft, 4, Enum.TextXAlignment.Center)
	self.clubLine = label(self.body, "Club", "", 380, 284, 388, 22, 15, COLORS.text, 4, Enum.TextXAlignment.Center)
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
		self.like.BackgroundColor3 = COLORS.card
		self.like.TextColor3 = COLORS.text
	else
		self.like.Text = data.liked and "TE GUSTA" or "ME GUSTA"
		self.like.BackgroundColor3 = data.liked and COLORS.card or COLORS.gold
		self.like.TextColor3 = data.liked and COLORS.gold or COLORS.goldText
	end
end

-- The hexagon: one vertex per stat, centre = 0, rim = 100.
function ProfilePanel:_hexagon(parent, stats)
	local cx, cy, radius = 177, 104, 72
	local function point(index, value)
		local angle = math.rad(-90 + (index - 1) * 60)
		local r = radius * math.clamp(value, 0, 100) / 100
		return cx + math.cos(angle) * r, cy + math.sin(angle) * r
	end
	local host = box(parent, "Hexagon", 0, 0, 354, 208, COLORS.card, 5)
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
			line(host, x1, y1, x2, y2, COLORS.soft, 1, 7)
		end
	end
	for index, stat in ipairs(stats) do
		local next = shape[index % 6 + 1]
		line(host, shape[index][1], shape[index][2], next[1], next[2], COLORS.gold, 2, 8)
		local angle = math.rad(-90 + (index - 1) * 60)
		local x, y = cx + math.cos(angle) * (radius + 14), cy + math.sin(angle) * (radius + 14)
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

function ProfilePanel:_renderStats()
	for _, child in ipairs(self.stats:GetChildren()) do
		if not child:IsA("UICorner") then
			child:Destroy()
		end
	end
	local data = self.data
	self:_hexagon(self.stats, data.stats)
	local y = 210
	label(self.stats, "Matches", string.format("Partidos valorados: %d", data.matches or 0), 14, y, 320, 18, 12, COLORS.soft, 5)
	y += 26
	local function bar(name, text, value, indent, height, size)
		local row = box(self.stats, name, 14 + indent, y, 326 - indent, height, COLORS.card, 5)
		row.BackgroundTransparency = 1
		label(row, "Name", text, 0, 0, 150 - indent, height, size, indent > 0 and COLORS.soft or COLORS.text, 6)
		local track = box(row, "Track", 154 - indent, height / 2 - 4, 132, 8, COLORS.track, 6, 4)
		box(track, "Bar", 0, 0, 132 * math.clamp(value, 0, 100) / 100, 8, ProfilePanel.colorOf(value), 7, 4)
		label(row, "Value", tostring(math.floor(value)), 290 - indent, 0, 34, height, size, ProfilePanel.colorOf(value), 6,
			Enum.TextXAlignment.Right)
		y += height + 3
	end
	for _, stat in ipairs(data.stats) do
		bar("Stat", stat.label, stat.value, 0, 22, 15)
		for _, sub in ipairs(stat.subs) do
			bar("Sub", sub.label, sub.value, 12, 18, 12)
		end
		y += 8
	end
	self.stats.CanvasSize = UDim2.fromOffset(0, y + 6)
	self.stats.CanvasPosition = Vector2.new(0, 0)
end

function ProfilePanel:setMap(kind)
	self.map = kind
	local data = self.data
	if not data then
		return
	end
	for tab, item in pairs({ heat = self.heatTab, goals = self.goalTab }) do
		item.BackgroundColor3 = tab == kind and COLORS.gold or COLORS.card
		item.TextColor3 = tab == kind and COLORS.goldText or COLORS.text
	end
	for _, child in ipairs(self.mapHost:GetChildren()) do
		child:Destroy()
	end
	local width, height = 388, 185
	local bounds, play = Profile.Bounds, Profile.PlayArea
	local values = data[kind]
	local peak, total = 0, 0
	for _, value in ipairs(values) do
		peak, total = math.max(peak, value), total + value
	end
	local cellWidth, cellHeight = width / data.columns, height / data.rows
	for index, value in ipairs(values) do
		if value > 0 then
			local column, row = (index - 1) % data.columns, (index - 1) // data.columns
			local intensity = math.sqrt(value / peak)
			local cell
			if kind == "heat" then
				cell = box(self.mapHost, "Cell", column * cellWidth, row * cellHeight, cellWidth, cellHeight,
					COLORS.heat:Lerp(COLORS.goal, intensity), 5, 6)
			else
				cell = box(self.mapHost, "Mark", column * cellWidth + cellWidth / 2 - 8, row * cellHeight + cellHeight / 2 - 8,
					16, 16, COLORS.goal, 7, 8)
			end
			cell.BackgroundTransparency = kind == "heat" and 0.85 - 0.7 * intensity or 0.65 - 0.65 * intensity
		end
	end
	-- Pitch lines on top of the cells.
	local function px(x)
		return (x + bounds.halfWidth) / bounds.spanWidth * width
	end
	local function py(y)
		return (bounds.halfHeight - y) / bounds.spanHeight * height
	end
	local function segment(x1, y1, x2, y2)
		line(self.mapHost, px(x1), py(y1), px(x2), py(y2), COLORS.line, 1.5, 6)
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
	local circle = box(self.mapHost, "Circle", width / 2 - diameter / 2, height / 2 - diameter / 2, diameter, diameter, COLORS.line, 6, diameter / 2)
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
