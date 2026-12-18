-- Cartas de gol en el lobby: barra de progreso discreta, compra, colección y apertura.
-- El cliente solo pide y dibuja; saldo, sorteo y propiedad los decide el servidor.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Cards = require(script.Parent:WaitForChild("GoalCards"))
local GoalEffects = require(script.Parent:WaitForChild("GoalEffects"))

local Panel = {}
Panel.__index = Panel

local INK = Color3.fromRGB(16, 20, 28)
local TILE = Color3.fromRGB(30, 37, 49)
local TEXT = Color3.fromRGB(240, 244, 248)
local SOFT = Color3.fromRGB(150, 164, 182)
local GOLD = Color3.fromRGB(247, 196, 72)

local function create(className, parent, properties)
	local item = Instance.new(className)
	for key, value in pairs(properties) do
		item[key] = value
	end
	item.Parent = parent
	return item
end

local function round(item, radius)
	create("UICorner", item, { CornerRadius = UDim.new(0, radius) })
	return item
end

local function box(parent, name, x, y, width, height, color, z)
	return create("Frame", parent, { Name = name, Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height), BackgroundColor3 = color, BorderSizePixel = 0, ZIndex = z })
end

local function label(parent, name, text, x, y, width, height, size, color, z, align)
	return create("TextLabel", parent, { Name = name, Text = text, Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = size,
		TextColor3 = color, TextXAlignment = align or Enum.TextXAlignment.Left, ZIndex = z })
end

local function button(parent, name, text, x, y, width, height, z)
	return round(create("TextButton", parent, { Name = name, Text = text, Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height), BackgroundColor3 = TILE, BorderSizePixel = 0, Font = Enum.Font.GothamMedium,
		TextSize = 13, TextColor3 = TEXT, AutoButtonColor = true, ZIndex = z }), 8)
end

local function tween(item, seconds, goal, style, direction, delay)
	local motion = TweenService:Create(item, TweenInfo.new(seconds, style or Enum.EasingStyle.Quint,
		direction or Enum.EasingDirection.Out, 0, false, delay or 0), goal)
	motion:Play()
	return motion
end

local function rgb(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Lo mínimo que GoalEffects necesita para dibujar la vista previa dentro de la carta.
local EFFECT_UI = {
	new = function(className)
		return Instance.new(className)
	end,
	color = function(r, g, b)
		return Color3.fromRGB(r, g, b)
	end,
	offset = function(x, y)
		return UDim2.fromOffset(x, y)
	end,
	vector = function(x, y)
		return Vector2.new(x, y)
	end,
	udim = function(scale, offset)
		return UDim.new(scale, offset)
	end,
	boldFont = Enum.Font.GothamBold,
}

function Panel.new(options)
	local self = setmetatable({ remote = options.remote, data = nil, isOpen = false, revealing = false, dismissed = {},
		listeners = {} }, Panel)
	local gui = create("ScreenGui", options.playerGui, { Name = "GoalCards", ResetOnSpawn = false, DisplayOrder = 60, IgnoreGuiInset = true,
		Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
	self.gui = gui
	self.remote.OnClientEvent:Connect(function(kind, data)
		if kind == "state" and type(data) == "table" then
			-- Una respuesta en camino puede traer como pendiente una carta que ya se cerró.
			if data.unseen and self.dismissed[data.unseen] then
				data.unseen = ""
			end
			self.data = data
			self:_refresh()
		elseif kind == "reveal" and type(data) == "string" and not self.revealing then
			-- /goalfx: opens right away, wherever the player is.
			self:_reveal(data)
		end
	end)
	self.remote:FireServer("state")
	return self
end

-- La barra del lobby: pequeña y sin resaltar. Se crea de nuevo cada vez que se monta el menú.
function Panel:widget(parent)
	local widget = create("TextButton", parent, { Name = "CardProgress", Text = "", AutoButtonColor = false,
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 22, 0.52, 0), Size = UDim2.fromOffset(250, 58),
		BackgroundColor3 = INK, BackgroundTransparency = 0.35, BorderSizePixel = 0, ZIndex = 6 })
	round(widget, 10)
	label(widget, "Caption", "Cartas de gol", 12, 8, 226, 16, 12, SOFT, 7)
	label(widget, "Count", "", 12, 8, 226, 16, 12, SOFT, 7, Enum.TextXAlignment.Right)
	label(widget, "Hint", "", 12, 26, 226, 16, 12, TEXT, 7)
	local track = box(widget, "Track", 12, 46, 226, 4, TILE, 7)
	round(track, 2)
	round(box(track, "Fill", 0, 0, 0, 4, GOLD, 8), 2)
	widget.Activated:Connect(function()
		self:open()
	end)
	self.widgetButton = widget
	self.parent = parent
	self:_refresh()
	return widget
end

function Panel:_refresh()
	local data, widget = self.data, self.widgetButton
	if not data then
		return
	end
	local owned = Cards.parse(data.owned)
	if widget and widget.Parent then
		local complete = Cards.roll(owned, function()
			return 0
		end) == nil
		local left = Cards.MatchesPerCard - data.progress
		widget.Hint.Text = complete and "Colección completa"
			or string.format("Juega %d partida%s y consigue una carta", left, left == 1 and "" or "s")
		widget.Count.Text = complete and "" or string.format("%d/%d", data.progress, Cards.MatchesPerCard)
		tween(widget.Track.Fill, 0.6, { Size = UDim2.fromOffset(226 * (complete and 1 or data.progress / Cards.MatchesPerCard), 4) })
	end
	if self.isOpen and not self.revealing then
		self:_build()
	end
	-- Una carta pendiente (ganada o comprada) se abre sola en cuanto el lobby está a la vista.
	if data.unseen and data.unseen ~= "" and not self.revealing then
		self:_waitAndReveal()
	end
	for _, listener in ipairs(self.listeners) do
		task.spawn(listener)
	end
end

-- What the inventory and the shop read: { balance, owned (set), equipped ("" = classic), progress, unseen }.
function Panel:state()
	local data = self.data
	if not data then
		return nil
	end
	return { balance = data.balance, owned = Cards.parse(data.owned), equipped = data.equipped or "",
		progress = data.progress, unseen = data.unseen or "" }
end

function Panel:onChanged(listener)
	table.insert(self.listeners, listener)
end

function Panel:equip(id)
	self.remote:FireServer("equip", id)
end

function Panel:buy()
	self.remote:FireServer("buy")
end

-- Plays effect `id` in a loop inside `stage` (a clipping frame of width x height pixels): a ball rolls into the net
-- and the effect draws as it does on the pitch. Returns a handle; call :stop() to end it.
-- Vista previa de un efecto: un trozo de campo de noche con la portería, la pelota llega rodando con su estela,
-- entra, la red se sacude y se dispara el efecto en la línea de gol. Se repite con una pausa.
local APPROACH = 0.85 -- segundos que tarda la pelota en llegar a la portería (el efecto empieza en 0)
local GRASS_A, GRASS_B = Color3.fromRGB(36, 74, 52), Color3.fromRGB(41, 82, 58)
local BOARD = Color3.fromRGB(14, 18, 24)
local CHALK = Color3.fromRGB(214, 226, 216)

function Panel.preview(stage, id, width, height, scale)
	local definition = GoalEffects.get(id)
	local player = GoalEffects.newPlayer(EFFECT_UI, stage)
	local baseScale = scale * 0.8
	local gx, gy = math.floor(width * 0.64), math.floor(height * 0.5)
	local mouth = math.floor(height * 0.4) -- altura de la boca de la portería
	local depth = math.max(20, width - gx - 8)

	stage.BackgroundColor3 = BOARD
	stage.ClipsDescendants = true
	local scene = create("Frame", stage, { Name = "PreviewScene", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		BorderSizePixel = 0, ZIndex = 1 })
	-- Césped a franjas, hasta la línea de fondo.
	local stripes = 7
	local stripeW = (gx + 8) / stripes
	for index = 1, stripes do
		box(scene, "Stripe", math.floor((index - 1) * stripeW), 0, math.ceil(stripeW), height,
			index % 2 == 0 and GRASS_B or GRASS_A, 1)
	end
	-- Detrás de la línea de fondo: publicidad oscura.
	local backdrop = box(scene, "Backdrop", gx + 8, 0, width - gx - 8, height, BOARD, 1)
	box(backdrop, "Trim", 0, 0, 2, height, Color3.fromRGB(70, 82, 96), 2)
	-- Líneas: fondo, área y arco.
	box(scene, "GoalLine", gx + 6, 0, 2, height, CHALK, 2).BackgroundTransparency = 0.25
	local area = box(scene, "Area", gx - 62, gy - mouth / 2 - 22, 70, mouth + 44, CHALK, 2)
	area.BackgroundTransparency = 1
	create("UIStroke", area, { Color = CHALK, Thickness = 1.5, Transparency = 0.45 })
	local arc = box(scene, "Arc", gx - 128, gy - 40, 80, 80, CHALK, 2)
	arc.BackgroundTransparency = 1
	round(arc, 40)
	create("UIStroke", arc, { Color = CHALK, Thickness = 1.5, Transparency = 0.6 })
	-- Portería: red con cuadrícula, travesaños y postes.
	local netBack = box(scene, "Net", gx + 8, gy - mouth / 2, depth, mouth, Color3.fromRGB(235, 240, 236), 3)
	netBack.BackgroundTransparency = 0.82
	local meshes = {}
	for index = 1, 5 do
		local line = box(scene, "NetV", gx + 8 + index * depth / 6, gy - mouth / 2, 1, mouth, CHALK, 3)
		line.BackgroundTransparency = 0.65
		table.insert(meshes, line)
	end
	for index = 1, 6 do
		local line = box(scene, "NetH", gx + 8, gy - mouth / 2 + index * mouth / 7, depth, 1, CHALK, 3)
		line.BackgroundTransparency = 0.65
		table.insert(meshes, line)
	end
	box(scene, "BarTop", gx + 2, gy - mouth / 2 - 2, depth + 8, 3, CHALK, 4)
	box(scene, "BarBottom", gx + 2, gy + mouth / 2 - 1, depth + 8, 3, CHALK, 4)
	for _, side in ipairs({ -1, 1 }) do
		local post = box(scene, "Post", gx + 1, gy + side * mouth / 2 - 5, 10, 10, Color3.fromRGB(246, 248, 244), 5)
		round(post, 5)
		create("UIStroke", post, { Color = Color3.fromRGB(20, 26, 32), Thickness = 1.5 })
	end
	-- Viñeta: arriba y abajo se oscurece, como un foco sobre la portería.
	local overlay = create("Frame", stage, { Name = "PreviewVignette", Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 20 })
	for edge = 1, 4 do
		local top = box(overlay, "VignetteTop", 0, (edge - 1) * 10, width, 10, Color3.new(0, 0, 0), 20)
		top.BackgroundTransparency = 0.45 + edge * 0.12
		local bottom = box(overlay, "VignetteBottom", 0, height - edge * 10, width, 10, Color3.new(0, 0, 0), 20)
		bottom.BackgroundTransparency = 0.45 + edge * 0.12
	end

	-- Pelota con sombra y estela.
	local size = 18 * scale
	local trail = {}
	for index = 1, 7 do
		local ghost = create("Frame", stage, { Name = "PreviewTrail", AnchorPoint = Vector2.new(0.5, 0.5), Size =
			UDim2.fromOffset(size * (1 - index * 0.09), size * (1 - index * 0.09)), BackgroundColor3 = TEXT,
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 21 })
		round(ghost, 100)
		trail[index] = ghost
	end
	local shadow = create("Frame", stage, { Name = "PreviewShadow", AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(size * 0.9, size * 0.35), BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 20 })
	round(shadow, 100)
	local ball = create("Frame", stage, { Name = "PreviewBall", AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(size, size), BackgroundColor3 = TEXT, BorderSizePixel = 0, ZIndex = 22 })
	round(ball, 100)
	create("UIStroke", ball, { Color = Color3.fromRGB(30, 38, 48), Thickness = 1.6 })
	local colors = { team = Color3.fromRGB(214, 76, 60), ball = TEXT }

	local startX, startY = 22, gy + mouth * 0.62
	local function ballAt(age)
		-- Antes de 0 la pelota viaja en arco bajo hacia la portería; desde 0 está dentro, en la línea de gol.
		local u = math.clamp((age + APPROACH) / APPROACH, 0, 1)
		local eased = u * u * (3 - 2 * u) * 0.35 + u ^ 2.2 * 0.65
		local x = startX + (gx + 22 - startX) * eased
		local y = startY + (gy - startY) * eased - math.sin(u * math.pi) * 14
		return x, y, u
	end

	local age, loop = -APPROACH - 0.25, 1
	local handle = {}
	local total = (definition.delay or 0) + definition.duration + 0.55
	local connection = RunService.Heartbeat:Connect(function(dt)
		age += dt
		if age > total then
			age, loop = -APPROACH - 0.25, loop + 1
		end
		local x, y, u = ballAt(age)
		local alpha = 1
		if age >= 0 then
			alpha = player:update({ key = "preview" .. loop, id = id, elapsed = age, team = "red", dirX = 1 },
				{ x = 0, y = 0 }, function()
					return gx + 22, gy
				end, baseScale, colors)
		else
			player:stop()
		end
		-- Pelota: visible antes del gol; después la decide el efecto (se desvanece o se queda).
		ball.Position = UDim2.fromOffset(x, y)
		shadow.Position = UDim2.fromOffset(x - 1, y + size * 0.45)
		ball.BackgroundTransparency = age < 0 and (age < -APPROACH and 1 or 0) or 1 - alpha
		for _, line in ipairs(ball:GetChildren()) do
			if line:IsA("UIStroke") then
				line.Transparency = ball.BackgroundTransparency
			end
		end
		shadow.BackgroundTransparency = age < 0 and (age < -APPROACH and 1 or 0.55) or 0.55 + 0.45 * (1 - alpha)
		-- Estela: puntos que van por detrás de la pelota mientras llega.
		for index, ghost in ipairs(trail) do
			local gxp, gyp = ballAt(age - index * 0.028)
			ghost.Position = UDim2.fromOffset(gxp, gyp)
			local live = age < 0 and age > -APPROACH and u > 0.08
			ghost.BackgroundTransparency = live and 0.45 + index * 0.07 or 1
		end
		-- Impacto: la red se encoge un momento y la escena tiembla un poco.
		local hit = math.clamp(age / 0.35, 0, 1)
		local punch = age >= 0 and age < 0.35 and math.sin(hit * math.pi) or 0
		netBack.BackgroundTransparency = 0.82 - 0.35 * punch
		for _, line in ipairs(meshes) do
			line.BackgroundTransparency = 0.65 - 0.4 * punch
		end
		local shake = age >= 0 and age < 0.28 and (1 - age / 0.28) * 3 or 0
		scene.Position = UDim2.fromOffset(math.sin(age * 90) * shake, math.cos(age * 77) * shake)
	end)
	function handle:stop()
		connection:Disconnect()
		player:stop()
		for _, item in ipairs(trail) do
			item:Destroy()
		end
		shadow:Destroy()
		ball:Destroy()
		scene:Destroy()
		overlay:Destroy()
	end
	return handle
end

function Panel:_lobbyVisible()
	local item = self.widgetButton
	if not item or not item:IsDescendantOf(game) then
		return false
	end
	while item and not item:IsA("ScreenGui") do
		if item:IsA("GuiObject") and not item.Visible then
			return false
		end
		item = item.Parent
	end
	return item ~= nil and item.Enabled
end

function Panel:_waitAndReveal()
	if self.waiting then
		return
	end
	self.waiting = true
	task.spawn(function()
		while self.data.unseen and self.data.unseen ~= "" and not self:_lobbyVisible() do
			task.wait(0.5)
		end
		self.waiting = false
		local id = self.data.unseen
		if id and id ~= "" and not self.revealing then
			self:_reveal(id)
		end
	end)
end

function Panel:_window(width, height)
	local old = self.gui:FindFirstChild("Root")
	if old then
		old:Destroy()
	end
	local root = create("TextButton", self.gui, { Name = "Root", Text = "", AutoButtonColor = false, Modal = true,
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.4, ZIndex = 1 })
	local window = box(root, "Window", 0, 0, width, height, INK, 2)
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	round(window, 14)
	local screen = self.gui.AbsoluteSize
	local fit = screen.X > 0 and math.min(1, (screen.X - 16) / width, (screen.Y - 16) / height) or 1
	create("UIScale", window, { Scale = fit })
	self.gui.Enabled = true
	return window
end

function Panel:close()
	self.isOpen, self.revealing = false, false
	self:_stopPreview()
	local root = self.gui:FindFirstChild("Root")
	if root then
		root:Destroy()
	end
	self.gui.Enabled = false
end

function Panel:open()
	if not self.data then
		self.remote:FireServer("state")
		return
	end
	self.isOpen = true
	self:_build()
end

function Panel:_build()
	local data = self.data
	local owned = Cards.parse(data.owned)
	local odds = Cards.odds(owned)
	local window = self:_window(440, 540)
	label(window, "Title", "Cartas de gol", 20, 14, 200, 24, 18, TEXT, 3)
	label(window, "Balance", "$" .. tostring(data.balance), 200, 16, 180, 20, 14, SOFT, 3, Enum.TextXAlignment.Right)
	button(window, "Close", "X", 394, 12, 30, 28, 3).Activated:Connect(function()
		self:close()
	end)
	local function row(index, id, name, detail, color)
		local y = 48 + (index - 1) * 29
		box(window, "Dot", 20, y + 10, 8, 8, color, 3)
		label(window, "EffectName", name, 38, y, 170, 28, 13, TEXT, 3)
		label(window, "Detail", detail, 210, y, 110, 28, 12, SOFT, 3)
		if id == "" or owned[id] then
			local wearing = data.equipped == id
			local equip = button(window, "Equip_" .. (id == "" and "classic" or id), wearing and "En uso" or "Equipar",
				328, y + 1, 92, 26, 3)
			equip.TextColor3 = wearing and GOLD or TEXT
			equip.Activated:Connect(function()
				self.remote:FireServer("equip", id)
			end)
		end
	end
	row(1, "", "Clásico", "Siempre tuyo", SOFT)
	for index, effect in ipairs(Cards.Effects) do
		local rarity = Cards.Rarities[effect.rarity]
		local chance = odds[effect.id]
		row(index + 1, effect.id, effect.name,
			chance and string.format("%s  %.1f%%", rarity.name, chance * 100) or rarity.name, rgb(rarity.color))
	end
	local missing = Cards.Price - data.balance
	local text = next(odds) == nil and "Colección completa"
		or (missing > 0 and string.format("Te faltan $%d", missing) or string.format("Abrir carta  $%d", Cards.Price))
	local buy = button(window, "Buy", text, 20, 492, 400, 36, 3)
	if next(odds) ~= nil and missing <= 0 then
		buy.BackgroundColor3 = GOLD
		buy.TextColor3 = INK
		buy.Activated:Connect(function()
			self.remote:FireServer("buy")
		end)
	end
end

function Panel:_stopPreview()
	if self.previewConn then
		self.previewConn:Disconnect()
		self.previewConn = nil
	end
	if self.effectPlayer then
		self.effectPlayer:stop()
		self.effectPlayer = nil
	end
end

-- Apertura: la carta sube, se carga con una tensión creciente (el "?" va tomando el color de su rareza), gira y
-- estalla. Cuanto más rara, más larga la espera y más grande el estallido. Un toque la salta.
function Panel:_reveal(id)
	local effect = Cards.get(id)
	if not effect then
		self.remote:FireServer("seen")
		return
	end
	self.revealing, self.isOpen = true, false
	self:_stopPreview()
	local rarity = Cards.Rarities[effect.rarity]
	local color = rgb(rarity.color)
	local tier = effect.rarity == "mythic" and 4 or effect.rarity == "epic" and 3 or effect.rarity == "rare" and 2 or 1
	local window = self:_window(300, 420)
	window.BackgroundTransparency = 1
	local root = self.gui.Root
	local token = {}
	self.revealToken = token
	local function alive()
		return self.revealToken == token and window.Parent ~= nil
	end
	local CX, CY, WIDTH, HEIGHT = 150, 180, 220, 310
	local random = Random.new()

	local function circle(parent, size, fill, z)
		local item = box(parent, "Disc", CX - size / 2, CY - size / 2, size, size, fill, z)
		item.BackgroundTransparency = 1
		round(item, size / 2)
		return item
	end
	-- Luz suave: varios discos concéntricos, cada vez más tenues.
	local glow = {}
	for layer = 1, 5 do
		glow[layer] = circle(window, 150 + layer * 58, color, 3)
	end
	local rays = {}
	if tier >= 3 then
		for index = 1, tier == 4 and 16 or 10 do
			local ray = box(window, "Ray", CX - 150, CY - 1.5, 300, 3, color, 3)
			ray.BackgroundTransparency = 1
			ray.Rotation = (index - 1) * (tier == 4 and 11.25 or 18)
			rays[index] = ray
		end
	end
	local shadow = circle(window, 190, Color3.new(0, 0, 0), 3)
	shadow.Position = UDim2.fromOffset(CX - 95, CY + HEIGHT / 2 - 6)
	shadow.Size = UDim2.fromOffset(190, 26)

	local card = box(window, "Card", CX, CY + 150, WIDTH * 0.8, HEIGHT * 0.8, TILE, 5)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.BackgroundTransparency = 1
	card.ClipsDescendants = true -- al girar de lado, el "?" no se sale de la carta
	round(card, 16)
	local stroke = create("UIStroke", card, { Color = SOFT, Thickness = 2, Transparency = 1 })
	local back = label(card, "Back", "?", 0, 0, WIDTH, HEIGHT, 72, SOFT, 6, Enum.TextXAlignment.Center)
	back.Font = Enum.Font.GothamMedium
	back.TextTransparency = 1

	local function setWidth(width, height)
		card.Size = UDim2.fromOffset(width, height or HEIGHT)
	end
	local function spark(distance, size, seconds, from)
		local angle = random:NextNumber(0, math.pi * 2)
		local dot = box(window, "Spark", CX, CY, size, size, color, 7)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		round(dot, size / 2)
		local near = from or 0
		dot.Position = UDim2.fromOffset(CX + math.cos(angle) * near, CY + math.sin(angle) * near)
		return dot, angle, distance, seconds
	end
	local function burst(count, minDistance, maxDistance)
		for _ = 1, count do
			local distance = random:NextNumber(minDistance, maxDistance)
			local dot, angle, _, seconds = spark(distance, random:NextNumber(3, 7), random:NextNumber(0.5, 0.9))
			tween(dot, seconds, { Position = UDim2.fromOffset(CX + math.cos(angle) * distance, CY + math.sin(angle) * distance),
				BackgroundTransparency = 1 })
			task.delay(seconds + 0.05, function()
				dot:Destroy()
			end)
		end
	end
	local function ring(size, seconds, thickness)
		local item = circle(window, 40, color, 7)
		item.BackgroundTransparency = 1
		local line = create("UIStroke", item, { Color = color, Thickness = thickness, Transparency = 0.1 })
		tween(item, seconds, { Size = UDim2.fromOffset(size, size), Position = UDim2.fromOffset(CX - size / 2, CY - size / 2) })
		tween(line, seconds, { Transparency = 1, Thickness = 1 })
		task.delay(seconds + 0.05, function()
			item:Destroy()
		end)
	end
	local flash = box(root, "Flash", 0, 0, 0, 0, Color3.new(1, 1, 1), 9)
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundTransparency = 1

	-- Cara delantera, buenos botones y vista previa. `fast` lo coloca todo de golpe (al saltar).
	local shown = false
	local function showFront(fast)
		if shown or not alive() then
			return
		end
		shown = true
		back.Visible = false
		stroke.Color = color
		stroke.Transparency = 0
		card.Position = UDim2.fromOffset(CX, CY)
		card.Rotation = 0
		setWidth(WIDTH)
		card.BackgroundTransparency = 0
		local function fade(item, delay)
			item.TextTransparency = fast and 0 or 1
			if not fast then
				tween(item, 0.4, { TextTransparency = 0 }, nil, nil, delay)
			end
		end
		local tag = label(card, "Rarity", rarity.name, 10, 232, 200, 18, 13, color, 6, Enum.TextXAlignment.Center)
		local title = label(card, "EffectTitle", effect.name, 10, 254, 200, 26, 19, TEXT, 6, Enum.TextXAlignment.Center)
		title.Font = Enum.Font.GothamMedium
		fade(tag, 0.1)
		fade(title, 0.2)
		local stage = box(card, "Stage", 10, 12, 200, 210, INK, 6)
		stage.ClipsDescendants = true
		round(stage, 10)
		local definition = GoalEffects.get(effect.id)
		local player = GoalEffects.newPlayer(EFFECT_UI, stage)
		self.effectPlayer = player
		local age, loop = fast and 0 or -0.35, 1
		local colors = { team = color, ball = TEXT }
		local function toStage()
			return 100, 105
		end
		local clock = 0
		self.previewConn = RunService.Heartbeat:Connect(function(dt)
			age += dt
			clock += dt
			if age > (definition.delay or 0) + definition.duration + 0.4 then
				age, loop = 0, loop + 1
			end
			if age >= 0 then
				player:update({ key = "preview" .. loop, id = effect.id, elapsed = age, team = "red", dirX = 1 },
					{ x = 0, y = 0 }, toStage, 0.8, colors)
			end
			-- La carta flota despacio y la luz respira.
			if card.Parent then
				card.Position = UDim2.fromOffset(CX, CY + math.sin(clock * 1.8) * 4)
				shadow.BackgroundTransparency = 0.78 + math.sin(clock * 1.8) * 0.05
				for layer, disc in ipairs(glow) do
					disc.BackgroundTransparency = 0.78 + layer * 0.04 + math.sin(clock * 1.5) * 0.03
				end
				for index, ray in ipairs(rays) do
					ray.Rotation = (index - 1) * (tier == 4 and 11.25 or 18) + clock * 6
					ray.BackgroundTransparency = 0.9 + math.sin(clock * 2 + index) * 0.05
				end
			end
		end)
		local function action(name, text, x, primary)
			local item = button(window, name, text, x, 350, 105, 36, 6)
			if primary then
				item.BackgroundColor3 = GOLD
				item.TextColor3 = INK
			end
			if not fast then
				local textColor = item.TextColor3
				item.BackgroundTransparency, item.TextTransparency = 1, 1
				item.Position = UDim2.fromOffset(x, 366)
				tween(item, 0.4, { BackgroundTransparency = 0, TextTransparency = 0, Position = UDim2.fromOffset(x, 350) },
					nil, nil, 0.45)
				item.TextColor3 = textColor
			end
			return item
		end
		local wear = action("Wear", "Equipar", 40, true)
		local keep = action("Keep", "Guardar", 155, false)
		local function done(equip)
			if equip then
				self.remote:FireServer("equip", effect.id)
			end
			self.remote:FireServer("seen")
			self.dismissed[effect.id] = true
			self.data.unseen = ""
			self:close()
		end
		wear.Activated:Connect(function()
			done(true)
		end)
		keep.Activated:Connect(function()
			done(false)
		end)
	end

	-- Un toque durante la animación la salta.
	root.Activated:Connect(function()
		if not shown and alive() then
			self.revealToken = nil
			token = {}
			self.revealToken = token
			flash.BackgroundTransparency = 1
			for _, disc in ipairs(glow) do
				disc.BackgroundTransparency = 0.85
			end
			showFront(true)
		end
	end)

	task.spawn(function()
		local function wait(seconds)
			task.wait(seconds)
			return alive() and not shown
		end
		-- 1. Sube desde abajo y la luz aparece.
		tween(root, 0.4, { BackgroundTransparency = 0.25 })
		tween(card, 0.55, { Position = UDim2.fromOffset(CX, CY), Size = UDim2.fromOffset(WIDTH, HEIGHT),
			BackgroundTransparency = 0 }, Enum.EasingStyle.Quint)
		tween(stroke, 0.5, { Transparency = 0 })
		tween(back, 0.5, { TextTransparency = 0 })
		tween(shadow, 0.5, { BackgroundTransparency = 0.78 })
		for layer, disc in ipairs(glow) do
			tween(disc, 0.9, { BackgroundTransparency = 0.9 + layer * 0.02 })
		end
		if not wait(0.6) then return end
		-- 2. Tensión: sacudidas cada vez más rápidas y fuertes, con chispas que se van hacia la carta.
		local shakes = { { 3, 0.16 }, { -5, 0.14 }, { 7, 0.12 }, { -9, 0.1 }, { 11, 0.08 }, { -12, 0.06 } }
		for index = 1, math.min(#shakes, tier + 3) do
			local shake = shakes[index]
			tween(card, shake[2], { Rotation = shake[1] }, Enum.EasingStyle.Sine)
			if index == 2 then
				tween(back, 0.9, { TextColor3 = color })
				tween(stroke, 0.9, { Color = color, Thickness = 3 })
			end
			for _ = 1, tier do
				local dot, angle = spark(0, random:NextNumber(3, 5), 0, random:NextNumber(150, 190))
				tween(dot, 0.45, { Position = UDim2.fromOffset(CX, CY), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad,
					Enum.EasingDirection.In)
				task.delay(0.5, function()
					dot:Destroy()
				end)
			end
			if not wait(shake[2]) then return end
		end
		tween(card, 0.1, { Rotation = 0 })
		if not wait(0.12) then return end
		-- 3. Gira: se cierra de lado, cambia de cara y se abre.
		tween(card, 0.18, { Size = UDim2.fromOffset(0, HEIGHT * 0.97) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		if not wait(0.18) then return end
		shown = false
		flash.BackgroundTransparency = 0.55 - tier * 0.1
		tween(flash, 0.5, { BackgroundTransparency = 1 })
		ring(380 + tier * 60, 0.7, 4)
		if tier >= 2 then
			task.delay(0.12, function()
				if alive() then ring(300 + tier * 60, 0.6, 2) end
			end)
		end
		burst(8 + tier * 10, 110, 150 + tier * 30)
		if tier >= 3 then
			for _, ray in ipairs(rays) do
				tween(ray, 0.6, { BackgroundTransparency = 0.9 })
			end
		end
		for layer, disc in ipairs(glow) do
			disc.BackgroundTransparency = 0.55 + layer * 0.07
			tween(disc, 0.8, { BackgroundTransparency = 0.78 + layer * 0.04 })
		end
		showFront(false)
		card.Size = UDim2.fromOffset(0, HEIGHT * 0.97)
		tween(card, 0.4, { Size = UDim2.fromOffset(WIDTH, HEIGHT) }, Enum.EasingStyle.Back)
	end)
end

return Panel
