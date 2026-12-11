-- The film look of a goal replay: two black bars, a small caption and nothing else on top of the pitch.
-- The match HUD is switched off by whoever starts the replay; this only draws the bars and the caption.
local TweenService = game:GetService("TweenService")

local View = {}
View.__index = View

local BAR_HEIGHT = 0.12 -- of the screen height, top and bottom
local SLIDE_SECONDS = 0.45

local function create(className, parent, properties)
	local object = Instance.new(className)
	for key, value in pairs(properties) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

function View.new(playerGui)
	local gui = create("ScreenGui", playerGui, {
		Name = "SimpleSoccerReplay",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 25,
		Enabled = false,
	})
	local top = create("Frame", gui, {
		Name = "TopBar", BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
		Size = UDim2.fromScale(1, BAR_HEIGHT), Position = UDim2.fromScale(0, -BAR_HEIGHT), ZIndex = 2,
	})
	local bottom = create("Frame", gui, {
		Name = "BottomBar", BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
		Size = UDim2.fromScale(1, BAR_HEIGHT), Position = UDim2.fromScale(0, 1), ZIndex = 2,
	})
	local tag = create("TextLabel", bottom, {
		Name = "ReplayTag", BackgroundTransparency = 1, Position = UDim2.fromScale(0.04, 0.12),
		Size = UDim2.fromScale(0.5, 0.36), Font = Enum.Font.GothamBold, TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(236, 190, 70), Text = "Repetición",
		ZIndex = 3,
	})
	create("UITextSizeConstraint", tag, { MaxTextSize = 22, MinTextSize = 8 })
	local detail = create("TextLabel", bottom, {
		Name = "ReplayDetail", BackgroundTransparency = 1, Position = UDim2.fromScale(0.04, 0.5),
		Size = UDim2.fromScale(0.7, 0.34), Font = Enum.Font.GothamMedium, TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(214, 220, 206), Text = "",
		ZIndex = 3,
	})
	create("UITextSizeConstraint", detail, { MaxTextSize = 16, MinTextSize = 7 })
	local skip = create("TextButton", bottom, {
		Name = "SkipButton", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(0.97, 0.5),
		Size = UDim2.fromScale(0.16, 0.62), BackgroundColor3 = Color3.fromRGB(30, 30, 30), BackgroundTransparency = 0.25,
		BorderSizePixel = 0, AutoButtonColor = true, Font = Enum.Font.GothamBold, TextScaled = true,
		TextColor3 = Color3.fromRGB(236, 236, 230), Text = "SALTAR ›", ZIndex = 4,
	})
	create("UICorner", skip, { CornerRadius = UDim.new(0, 6) })
	create("UITextSizeConstraint", skip, { MaxTextSize = 18, MinTextSize = 8 })
	local self = setmetatable({ gui = gui, top = top, bottom = bottom, tag = tag, detail = detail, skip = skip,
		shown = false, token = 0 }, View)
	skip.Activated:Connect(function()
		if self.skipCallback and skip.Active then
			skip.Active = false
			skip.Text = "Esperando…"
			self.skipCallback()
		end
	end)
	return self
end

-- info: { title = "Gol destacado", detail = "Jugada colectiva · Regate" }
function View:show(info)
	self.token += 1
	self.shown = true
	self.tag.Text = "Repetición" .. (info and info.title and (" · " .. info.title) or "")
	self.detail.Text = info and info.detail or ""
	self.skip.Active = true
	self.skip.Text = "SALTAR ›"
	self.gui.Enabled = true
	local slide = TweenInfo.new(SLIDE_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(self.top, slide, { Position = UDim2.fromScale(0, 0) }):Play()
	TweenService:Create(self.bottom, slide, { Position = UDim2.fromScale(0, 1 - BAR_HEIGHT) }):Play()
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
	local slide = TweenInfo.new(SLIDE_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	TweenService:Create(self.top, slide, { Position = UDim2.fromScale(0, -BAR_HEIGHT) }):Play()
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
