-- The film look of a goal replay: two black bars, soft dark edges, a "REC" mark with what the replay is, who
-- scored, a slow-motion badge and a thin progress line. The match HUD is switched off by whoever starts the
-- replay; this only draws the framing on top of the pitch.
local TweenService = game:GetService("TweenService")

local View = {}
View.__index = View

local BAR_HEIGHT = 0.12 -- of the screen height, top and bottom
local SLIDE_SECONDS = 0.45
local GOLD = Color3.fromRGB(236, 190, 70)
local TEAM_COLORS = { red = Color3.fromRGB(230, 72, 82), blue = Color3.fromRGB(74, 132, 230) }

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

local function label(parent, name, position, size, font, color, maxSize, minSize, align)
	local item = create("TextLabel", parent, {
		Name = name, BackgroundTransparency = 1, Position = position, Size = size, Font = font, TextScaled = true,
		TextXAlignment = align or Enum.TextXAlignment.Left, TextColor3 = color, Text = "", ZIndex = 3,
	})
	create("UITextSizeConstraint", item, { MaxTextSize = maxSize, MinTextSize = minSize })
	return item
end

-- A strip along one edge that fades from dark (outside) to clear (inside).
local function edge(gui, name, anchor, position, size, rotation)
	local item = create("Frame", gui, {
		Name = name, AnchorPoint = anchor, Position = position, Size = size, BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0, ZIndex = 1,
	})
	create("UIGradient", item, {
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) }),
		Rotation = rotation,
	})
	return item
end

function View.new(playerGui)
	local gui = create("ScreenGui", playerGui, {
		Name = "SimpleSoccerReplay",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 25,
		Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local vignette = { -- the bars cover top and bottom: only the sides need it
		edge(gui, "VignetteLeft", Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(0.2, 1), 0),
		edge(gui, "VignetteRight", Vector2.new(1, 0), UDim2.fromScale(1, 0), UDim2.fromScale(0.2, 1), 180),
	}
	local flash = create("Frame", gui, {
		Name = "Flash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 1,
	})
	local top = create("Frame", gui, {
		Name = "TopBar", BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
		Size = UDim2.fromScale(1, BAR_HEIGHT), Position = UDim2.fromScale(0, -BAR_HEIGHT), ZIndex = 2,
	})
	local accent = create("Frame", top, {
		Name = "TeamAccent", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = 3,
	})
	local scorer = label(top, "Scorer", UDim2.fromScale(0.1, 0.1), UDim2.fromScale(0.8, 0.5), Enum.Font.GothamBold,
		Color3.fromRGB(248, 248, 240), 30, 10, Enum.TextXAlignment.Center)
	local assist = label(top, "Assist", UDim2.fromScale(0.1, 0.6), UDim2.fromScale(0.8, 0.28), Enum.Font.GothamMedium,
		Color3.fromRGB(190, 198, 186), 16, 7, Enum.TextXAlignment.Center)

	local bottom = create("Frame", gui, {
		Name = "BottomBar", BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
		Size = UDim2.fromScale(1, BAR_HEIGHT), Position = UDim2.fromScale(0, 1), ZIndex = 2,
	})
	local track = create("Frame", bottom, {
		Name = "ProgressTrack", Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = Color3.fromRGB(60, 60, 58),
		BorderSizePixel = 0, ZIndex = 3,
	})
	local progress = create("Frame", track, {
		Name = "Progress", Size = UDim2.fromScale(0, 1), BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = 4,
	})
	-- Red recording dot, drawn: the game uses no emoji or symbol glyphs in its text.
	local dot = create("Frame", bottom, {
		Name = "RecDot", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0.04, 0.3),
		Size = UDim2.fromOffset(11, 11), BackgroundColor3 = Color3.fromRGB(230, 60, 60), BorderSizePixel = 0, ZIndex = 3,
	})
	create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
	local tag = label(bottom, "ReplayTag", UDim2.new(0.04, 18, 0.12, 0), UDim2.fromScale(0.5, 0.36), Enum.Font.GothamBold,
		GOLD, 22, 8)
	tag.Text = "Repetición"
	local detail = label(bottom, "ReplayDetail", UDim2.fromScale(0.04, 0.5), UDim2.fromScale(0.6, 0.34),
		Enum.Font.GothamMedium, Color3.fromRGB(214, 220, 206), 16, 7)
	local slow = create("Frame", bottom, {
		Name = "SlowBadge", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.74, 0.5),
		Size = UDim2.fromScale(0.13, 0.5), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 3,
	})
	create("UICorner", slow, { CornerRadius = UDim.new(0, 6) })
	create("UIStroke", slow, { Color = GOLD, Thickness = 1.5 })
	local slowText = label(slow, "SlowText", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Enum.Font.GothamBold, GOLD,
		14, 6, Enum.TextXAlignment.Center)
	slowText.Text = "Cámara lenta"
	local skip = create("TextButton", bottom, {
		Name = "SkipButton", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(0.97, 0.5),
		Size = UDim2.fromScale(0.16, 0.62), BackgroundColor3 = Color3.fromRGB(30, 30, 30), BackgroundTransparency = 0.25,
		BorderSizePixel = 0, AutoButtonColor = true, Font = Enum.Font.GothamBold, TextScaled = true,
		TextColor3 = Color3.fromRGB(236, 236, 230), Text = "Saltar ›", ZIndex = 4,
	})
	create("UICorner", skip, { CornerRadius = UDim.new(0, 6) })
	create("UIStroke", skip, { Color = Color3.fromRGB(90, 90, 86), Thickness = 1 })
	create("UITextSizeConstraint", skip, { MaxTextSize = 18, MinTextSize = 8 })
	local self = setmetatable({ gui = gui, top = top, bottom = bottom, tag = tag, detail = detail, skip = skip,
		scorer = scorer, assist = assist, accent = accent, progress = progress, slow = slow, dot = dot, flash = flash,
		vignette = vignette, shown = false, token = 0 }, View)
	skip.Activated:Connect(function()
		if self.skipCallback and skip.Active then
			skip.Active = false
			skip.Text = "Esperando…"
			self.skipCallback()
		end
	end)
	return self
end

-- info: { title = "Gol destacado", detail = "Jugada colectiva · Regate", scorer = "Ana", assist = "Beto", team = "red" }
function View:show(info)
	self.token += 1
	self.shown = true
	info = info or {}
	self.tag.Text = "Repetición" .. (info.title and (" · " .. info.title) or "")
	self.detail.Text = info.detail or ""
	self.scorer.Text = info.scorer and ("Gol de " .. info.scorer) or "Gol"
	self.assist.Text = info.assist and ("Asistencia de " .. info.assist) or ""
	self.accent.BackgroundColor3 = TEAM_COLORS[info.team] or GOLD
	self.progress.Size = UDim2.fromScale(0, 1)
	self.slow.Visible = false
	self.skip.Active = true
	self.skip.Text = "Saltar ›"
	self.gui.Enabled = true
	local slide = TweenInfo.new(SLIDE_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(self.top, slide, { Position = UDim2.fromScale(0, 0) }):Play()
	TweenService:Create(self.bottom, slide, { Position = UDim2.fromScale(0, 1 - BAR_HEIGHT) }):Play()
	-- A quick flash marks the cut to the film; the names settle in once the bars are in place.
	self.flash.BackgroundTransparency = 0.6
	TweenService:Create(self.flash, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }):Play()
	for _, text in ipairs({ self.scorer, self.assist }) do
		text.TextTransparency = 1
		TweenService:Create(text, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.3),
			{ TextTransparency = 0 }):Play()
	end
	for _, strip in ipairs(self.vignette) do
		strip.BackgroundTransparency = 1
		TweenService:Create(strip, TweenInfo.new(0.6), { BackgroundTransparency = 0 }):Play()
	end
	-- The recording dot blinks for as long as the film is on.
	self.blink = TweenService:Create(self.dot, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ BackgroundTransparency = 0.75 })
	self.dot.BackgroundTransparency = 0
	self.blink:Play()
end

-- Called every frame while the film plays: how far along it is, and whether it is in slow motion.
function View:setProgress(fraction, slow)
	if not self.shown then
		return
	end
	self.progress.Size = UDim2.fromScale(math.clamp(fraction or 0, 0, 1), 1)
	if self.slow.Visible ~= (slow == true) then
		self.slow.Visible = slow == true
	end
end

-- callback(): the player asked to skip the film (the server decides when most players did).
function View:onSkip(callback)
	self.skipCallback = callback
end

function View:hide()
	if not self.shown then
		return
	end
	self.shown = false
	self.token += 1
	local token = self.token
	if self.blink then
		self.blink:Cancel()
		self.blink = nil
	end
	local slide = TweenInfo.new(SLIDE_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	TweenService:Create(self.top, slide, { Position = UDim2.fromScale(0, -BAR_HEIGHT) }):Play()
	for _, strip in ipairs(self.vignette) do
		TweenService:Create(strip, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
	end
	local tween = TweenService:Create(self.bottom, slide, { Position = UDim2.fromScale(0, 1) })
	tween.Completed:Connect(function()
		if self.token == token then
			self.gui.Enabled = false
		end
	end)
	tween:Play()
end

function View:destroy()
	self.token += 1
	self.gui:Destroy()
end

return View
