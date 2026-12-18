-- Animated settings window: "Sonidos" accordion (master + per-category sliders) and a fixed
-- "Códigos" footer. Opened from the main menu and from the in-game gear. Presentation only;
-- state lives in SettingsModel and StadiumAudio applies it through SoundGroups.
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Model = require(script.Parent:WaitForChild("SettingsModel"))
local Palette = require(script.Parent:WaitForChild("MainMenu")).Palette
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))

local SettingsPanel = {}
SettingsPanel.__index = SettingsPanel

local THEME = {
	window = Color3.fromRGB(58, 84, 58),
	header = Color3.fromRGB(70, 98, 68),
	section = Color3.fromRGB(80, 110, 76),
	sectionHover = Color3.fromRGB(92, 124, 86),
	track = Color3.fromRGB(41, 60, 43),
	input = Color3.fromRGB(44, 64, 46),
	ok = Color3.fromRGB(190, 240, 150),
	bad = Color3.fromRGB(240, 175, 155),
}
local ROW_HEIGHT = 46
local SECTION_HEADER = 48
local FOOTER_HEIGHT = 116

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



local function round(object, radius)
	create("UICorner", object, { CornerRadius = radius and UDim.new(0, radius) or UDim.new(1, 0) })
end
local function text(parent, name, content, size, color, font, alignment)
	return create("TextLabel", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Text = content,
		TextSize = size,
		TextColor3 = color or Palette.text,
		Font = font or Enum.Font.GothamMedium,
		TextXAlignment = alignment or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
end

local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- A gear drawn with plain frames (no image asset needed): 4 bars = 8 teeth, a body and a hole.
local function makeGear(parent, color, holeColor)
	local gear = create("Frame", parent, {
		Name = "Gear",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
	})
	create("UIAspectRatioConstraint", gear, { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height })
	for index = 0, 3 do
		create("Frame", gear, {
			Name = "Teeth" .. index,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.2, 0.98),
			Rotation = index * 45,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		})
	end
	local body = create("Frame", gear, {
		Name = "Body",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.72, 0.72),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	})
	round(body)
	local hole = create("Frame", gear, {
		Name = "Hole",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.3, 0.3),
		BackgroundColor3 = holeColor,
		BorderSizePixel = 0,
	})
	round(hole)
	return gear
end

-- Grows while hovered/touched/selected and spins the gear; shrinks back when it leaves.
local function hoverable(button, grow, gear)
	local scale = create("UIScale", button, { Scale = 1 })
	local function set(on)
		tween(scale, 0.16, { Scale = on and grow or 1 }, Enum.EasingStyle.Quint)
		if gear then
			tween(gear, 0.28, { Rotation = on and 90 or 0 }, Enum.EasingStyle.Quint)
		end
	end
	button.MouseEnter:Connect(function()
		set(true)
	end)
	button.MouseLeave:Connect(function()
		set(false)
	end)
	button.SelectionGained:Connect(function()
		set(true)
	end)
	button.SelectionLost:Connect(function()
		set(false)
	end)
	button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			set(true)
		end
	end)
	button.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			set(false)
		end
	end)
end

-- Button under "JUGAR": quiet green (same family as the panel, no contrast) with a gear beside the label.
function SettingsPanel:menuButton(parent, x, y, width, height)
	local button = create("TextButton", parent, {
		Name = "SettingsButton",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(width, height),
		BackgroundColor3 = Palette.quiet,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 3,
	})
	round(button, 12)
	create("UIStroke", button, {
		Color = Palette.line,
		Transparency = 0.7,
		Thickness = 1.2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	-- Hole colour = the translucent button blended over the panel behind it.
	local gear = makeGear(button, Palette.muted, Color3.fromRGB(89, 119, 85))
	gear.Position = UDim2.fromScale(0.87, 0.5)
	gear.Size = UDim2.fromScale(1, 0.56)
	gear.ZIndex = 4
	local label = text(button, "Label", "Configuración", 16, Palette.text, Enum.Font.GothamBold,
		Enum.TextXAlignment.Left)
	label.Position = UDim2.fromScale(0.12, 0)
	label.Size = UDim2.fromScale(0.68, 1)
	label.TextScaled = true
	label.ZIndex = 4
	create("UITextSizeConstraint", label, { MinTextSize = 11, MaxTextSize = 18 })
	hoverable(button, 1.1, gear)
	button.Activated:Connect(function()
		self:toggle()
	end)
	return button
end

-- Round topbar-style button for the match HUD (sits beside Roblox's own chat icon).
function SettingsPanel:gameButton(parent, position)
	local button = create("TextButton", parent, {
		Name = "SettingsGear",
		Position = position,
		Size = UDim2.fromOffset(44, 44),
		-- Same fill and outline as the leave and style buttons beside it, so the row reads as one set.
		BackgroundColor3 = Color3.fromRGB(35, 55, 41),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 5,
	})
	round(button)
	create("UIStroke", button, { Color = Color3.fromRGB(157, 181, 139), Transparency = 0.62, Thickness = 1 })
	local gear = makeGear(button, Color3.fromRGB(240, 242, 236), Color3.fromRGB(35, 55, 41))
	gear.Position = UDim2.fromScale(0.5, 0.5)
	gear.Size = UDim2.fromScale(1, 0.52)
	gear.ZIndex = 6
	hoverable(button, 1.15, gear)
	button.Activated:Connect(function()
		self:toggle()
	end)
	return button
end

-- `custom` (optional) drives the slider from something other than a sound volume:
-- { get() -> 0..1, set(0..1), subscribe(listener(current 0..1)), format(0..1) -> text }.
local function makeSlider(self, parent, id, label, order, custom)
	local row = create("Frame", parent, {
		Name = "Slider_" .. id,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
		LayoutOrder = order,
	})
	local name = text(row, "Name", label, 15, Palette.text, id == "master" and Enum.Font.GothamBold or nil)
	name.Position = UDim2.new(0, 16, 0, 0)
	name.Size = UDim2.new(0.34, -16, 1, 0)
	local track = create("Frame", row, {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.38, 0, 0.5, 0),
		Size = UDim2.new(0.62, -74, 0, 8),
		BackgroundColor3 = THEME.track,
		BorderSizePixel = 0,
	})
	round(track)
	local fill = create("Frame", track, {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Palette.button,
		BorderSizePixel = 0,
	})
	round(fill)
	local knob = create("Frame", track, {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Palette.text,
		BorderSizePixel = 0,
		ZIndex = 3,
	})
	round(knob)
	local knobScale = create("UIScale", knob, { Scale = 1 })
	local value = text(row, "Value", "100%", 14, Palette.muted, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
	value.AnchorPoint = Vector2.new(1, 0.5)
	value.Position = UDim2.new(1, -14, 0.5, 0)
	value.Size = UDim2.fromOffset(50, 20)
	-- Generous invisible hit area so thumbs can grab the slider.
	local hit = create("TextButton", track, {
		Name = "Hit",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 24, 0, 40),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	})

	local dragging = false
	local function apply(x)
		local value01 = Model.sliderValue(x, track.AbsolutePosition.X, track.AbsoluteSize.X)
		if custom then
			custom.set(value01)
		else
			self.model:set(id, value01)
		end
	end
	hit.InputBegan:Connect(function(input)
		if isPointer(input) then
			dragging = true
			self.scroll.ScrollingEnabled = false
			tween(knobScale, 0.12, { Scale = 1.25 })
			apply(input.Position.X)
		end
	end)
	table.insert(self.connections, UserInputService.InputChanged:Connect(function(input)
		if
			dragging
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			apply(input.Position.X)
		end
	end))
	table.insert(self.connections, UserInputService.InputEnded:Connect(function(input)
		if dragging and isPointer(input) then
			dragging = false
			self.scroll.ScrollingEnabled = true
			tween(knobScale, 0.12, { Scale = 1 })
			UiFeedback.play("release")
		end
	end))
	-- A selected slider can be adjusted in small steps from a controller without dragging.
	table.insert(self.connections, UserInputService.InputBegan:Connect(function(input)
		if GuiService.SelectedObject ~= hit or UserInputService:GetFocusedTextBox() then
			return
		end
		if string.sub(input.UserInputType.Name, 1, 7) ~= "Gamepad" then
			return
		end
		local step = 0
		if input.KeyCode == Enum.KeyCode.DPadLeft or input.KeyCode == Enum.KeyCode.ButtonL1 then
			step = -0.05
		elseif input.KeyCode == Enum.KeyCode.DPadRight or input.KeyCode == Enum.KeyCode.ButtonR1 then
			step = 0.05
		end
		if step ~= 0 then
			local current = custom and custom.get() or self.model:get(id)
			current = math.clamp(current + step, 0, 1)
			if custom then
				custom.set(current)
			else
				self.model:set(id, current)
			end
		end
	end))
	local function show(current)
		fill.Size = UDim2.fromScale(current, 1)
		knob.Position = UDim2.fromScale(current, 0.5)
		value.Text = custom and custom.format(current) or Model.percentText(current)
	end
	if custom then
		custom.subscribe(show)
	else
		self.model:subscribe(function(changed, current)
			if changed == id then
				show(current)
			end
		end)
	end
	return row
end

-- Expandable section: the header toggles an animated height change.
local function makeSection(self, title, order, bodyHeight, build, headerWidth)
	local container = create("Frame", self.scroll, {
		Name = "Section_" .. title,
		BackgroundColor3 = THEME.section,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		-- Let the header grow outside the section while BodyClip hides collapsed content.
		ClipsDescendants = false,
		Size = UDim2.new(1, 0, 0, SECTION_HEADER),
		LayoutOrder = order,
	})
	round(container, 12)
	local width = headerWidth or 1
	local header = create("TextButton", container, {
		Name = "Header",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(width / 2, 0, 0, SECTION_HEADER / 2),
		Size = UDim2.new(width, 0, 0, SECTION_HEADER - 4),
		BackgroundColor3 = THEME.section,
		BackgroundTransparency = 0.12,
		Text = "",
		AutoButtonColor = false,
	})
	round(header, 12)
	hoverable(header, 1.045)
	local label = text(header, "Title", title, 17, Palette.text, Enum.Font.GothamBold)
	label.Position = UDim2.new(0, 16, 0, 0)
	label.Size = UDim2.new(1, -60, 1, 0)
	local chevron = text(header, "Chevron", ">", 20, Palette.muted, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
	chevron.AnchorPoint = Vector2.new(0.5, 0.5)
	chevron.Position = UDim2.new(1, -26, 0.5, 0)
	chevron.Size = UDim2.fromOffset(24, 24)
	local bodyClip = create("Frame", container, {
		Name = "BodyClip",
		Position = UDim2.fromOffset(0, SECTION_HEADER),
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	})
	local body = create("Frame", bodyClip, {
		Name = "Body",
		Size = UDim2.new(1, 0, 0, bodyHeight),
		BackgroundTransparency = 1,
	})
	create("UIListLayout", body, { SortOrder = Enum.SortOrder.LayoutOrder })
	build(body)
	local open = false
	header.MouseEnter:Connect(function()
		tween(header, 0.15, { BackgroundTransparency = 0.02 })
	end)
	header.MouseLeave:Connect(function()
		tween(header, 0.15, { BackgroundTransparency = 0.12 })
	end)
	header.Activated:Connect(function()
		open = not open
		local expandedHeight = open and bodyHeight or 0
		tween(container, 0.3, {
			Size = UDim2.new(1, 0, 0, SECTION_HEADER + expandedHeight),
		}, Enum.EasingStyle.Quint)
		tween(bodyClip, 0.3, {
			Size = UDim2.new(1, 0, 0, expandedHeight),
		}, Enum.EasingStyle.Quint)
		tween(chevron, 0.3, { Rotation = open and 90 or 0 }, Enum.EasingStyle.Quint)
	end)
	return container
end

function SettingsPanel:_buildTeamPreference(parent)
	local row = create("Frame", parent, {
		Name = "TeamColorPreference",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 78),
		LayoutOrder = 1,
	})
	local prompt = text(row, "Prompt", "¿Qué colores prefieres para el partido?", 14, Palette.text, Enum.Font.GothamBold)
	prompt.Position = UDim2.fromOffset(2, 0)
	prompt.Size = UDim2.new(1, -4, 0, 24)

	local choices = create("Frame", row, {
		Name = "Choices",
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
	})
	create("UIListLayout", choices, {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	})
	for index, option in ipairs(Model.TeamPreferences) do
		local selected = self.model:getTeamPreference() == option.id
		local choice = create("TextButton", choices, {
			Name = "Preference_" .. option.id,
			Size = UDim2.new(1 / 3, -4, 1, 0),
			BackgroundColor3 = THEME.section,
			BackgroundTransparency = 0.08,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = option.label,
			TextColor3 = Palette.text,
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextWrapped = true,
			TextStrokeColor3 = Color3.fromRGB(15, 19, 17),
			TextStrokeTransparency = 0.42,
			LayoutOrder = index,
		})
		round(choice, 10)
		local gradient = create("UIGradient", choice, {
			Rotation = 0,
			Color = option.id == "redBlue"
				and ColorSequence.new(Color3.fromRGB(180, 83, 77), Color3.fromRGB(76, 109, 163))
				or option.id == "blackWhite"
				and ColorSequence.new(Color3.fromRGB(34, 38, 37), Color3.fromRGB(220, 226, 215))
				or ColorSequence.new(THEME.sectionHover, THEME.section),
		})
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.12),
			NumberSequenceKeypoint.new(1, 0.12),
		})
		local stroke = create("UIStroke", choice, {
			Color = selected and Palette.line or Palette.muted,
			Transparency = selected and 0.08 or 0.72,
			Thickness = selected and 2 or 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		})
		local scale = create("UIScale", choice, { Scale = selected and 1.035 or 1 })
		local entry = {
			id = option.id,
			stroke = stroke,
			scale = scale,
			gradient = gradient,
			hovered = false,
		}
		local function refreshScale()
			local active = self.model:getTeamPreference() == option.id
			local target = active and (entry.hovered and 1.07 or 1.035)
				or (entry.hovered and 1.05 or 1)
			tween(scale, 0.16, { Scale = target }, Enum.EasingStyle.Quint)
		end
		local function setHovered(value)
			entry.hovered = value
			refreshScale()
		end
		choice.MouseEnter:Connect(function() setHovered(true) end)
		choice.MouseLeave:Connect(function() setHovered(false) end)
		choice.SelectionGained:Connect(function() setHovered(true) end)
		choice.SelectionLost:Connect(function() setHovered(false) end)
		choice.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch then
				setHovered(true)
			end
		end)
		choice.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch then
				setHovered(false)
			end
		end)
		choice.Activated:Connect(function()
			self.model:setTeamPreference(option.id)
			for _, preference in ipairs(self.preferenceButtons) do
				local active = preference.id == option.id
				tween(preference.stroke, 0.18, {
					Transparency = active and 0.08 or 0.72,
					Thickness = active and 2 or 1,
				}, Enum.EasingStyle.Quint)
				preference.refreshScale()
				tween(preference.gradient, 0.28, {
					Offset = active and Vector2.new(0.1, 0) or Vector2.zero,
				}, Enum.EasingStyle.Quad)
			end
		end)
		entry.refreshScale = refreshScale
		self.preferenceButtons[index] = entry
	end
end

-- "Mostrar ping": an on/off button; when on, the game shows the ping in ms in the top-right corner.
function SettingsPanel:_buildPingToggle(parent)
	local row = create("Frame", parent, {
		Name = "PingToggle",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = 2,
	})
	local prompt = text(row, "Prompt", "Mostrar ping (ms) arriba a la derecha", 14, Palette.text, Enum.Font.GothamBold)
	prompt.Position = UDim2.fromOffset(2, 0)
	prompt.Size = UDim2.new(1, -110, 1, 0)
	prompt.TextWrapped = true
	local button = create("TextButton", row, {
		Name = "PingButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(96, 36),
		BackgroundColor3 = THEME.section,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Palette.text,
		Text = "",
	})
	round(button, 10)
	hoverable(button, 1.06)
	local stroke = create("UIStroke", button, {
		Color = Palette.line,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	local function paint(on)
		button.Text = on and "Ping: SÍ" or "Ping: NO"
		button.BackgroundColor3 = on and THEME.sectionHover or THEME.section
		stroke.Transparency = on and 0.08 or 0.72
		stroke.Thickness = on and 2 or 1
	end
	paint(self.model:getShowPing())
	button.Activated:Connect(function()
		self.model:setShowPing(not self.model:getShowPing())
	end)
	self.model:subscribeShowPing(paint)
	self.pingButton = button
end

-- "Mostrar versión": an independent on/off button for the discreet match version label.
function SettingsPanel:_buildVersionToggle(parent)
	local row = create("Frame", parent, {
		Name = "VersionToggle",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = 3,
	})
	local prompt = text(row, "Prompt", "Mostrar versión del juego abajo a la izquierda", 14, Palette.text, Enum.Font.GothamBold)
	prompt.Position = UDim2.fromOffset(2, 0)
	prompt.Size = UDim2.new(1, -110, 1, 0)
	prompt.TextWrapped = true
	local button = create("TextButton", row, {
		Name = "VersionButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(96, 36),
		BackgroundColor3 = THEME.section,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Palette.text,
		Text = "",
	})
	round(button, 10)
	hoverable(button, 1.06)
	local stroke = create("UIStroke", button, {
		Color = Palette.line,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	local function paint(on)
		button.Text = on and "Versión: SÍ" or "Versión: NO"
		button.BackgroundColor3 = on and THEME.sectionHover or THEME.section
		stroke.Transparency = on and 0.08 or 0.72
		stroke.Thickness = on and 2 or 1
	end
	paint(self.model:getShowVersion())
	button.Activated:Connect(function()
		self.model:setShowVersion(not self.model:getShowVersion())
	end)
	self.model:subscribeShowVersion(paint)
	self.versionButton = button
end

-- Generic on/off row bound to a SettingsModel flag. `label` is the question, `onText`/`offText` the button.
function SettingsPanel:_buildFlagToggle(parent, id, name, label, onText, offText, order)
	local row = create("Frame", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = order,
	})
	local prompt = text(row, "Prompt", label, 14, Palette.text, Enum.Font.GothamBold)
	prompt.Position = UDim2.fromOffset(2, 0)
	prompt.Size = UDim2.new(1, -110, 1, 0)
	prompt.TextWrapped = true
	local button = create("TextButton", row, {
		Name = name .. "Button",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(96, 36),
		BackgroundColor3 = THEME.section,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Palette.text,
		Text = "",
	})
	round(button, 10)
	hoverable(button, 1.06)
	local stroke = create("UIStroke", button, {
		Color = Palette.line,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	local function paint(on)
		button.Text = on and onText or offText
		button.BackgroundColor3 = on and THEME.sectionHover or THEME.section
		stroke.Transparency = on and 0.08 or 0.72
		stroke.Thickness = on and 2 or 1
	end
	button.Activated:Connect(function()
		self.model:setFlag(id, not self.model:getFlag(id))
	end)
	self.model:subscribeFlag(id, paint)
	return button
end

function SettingsPanel:_buildSounds(body)
	makeSlider(self, body, Model.Master.id, Model.Master.label, 1)
	-- A 1px line centred in a 14px spacer separates the master slider from the categories.
	local spacer = create("Frame", body, {
		Name = "Spacer",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 14),
		LayoutOrder = 2,
	})
	create("Frame", spacer, {
		Name = "Divider",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Palette.line,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -32, 0, 1),
	})
	for index, category in ipairs(Model.Categories) do
		makeSlider(self, body, category.id, category.label, 2 + index)
	end
end
SettingsPanel.SoundsBodyHeight = ROW_HEIGHT + 14 + #Model.Categories * ROW_HEIGHT + 10

-- Controles: one button per action; click it, then press the new key (Escape cancels). A key already used by
-- another action of the same device swaps with it, so nothing is ever left without a key.
local CONTROL_ROW = 36
local ACTION_LABELS = {
	moveUp = "Mover arriba", moveDown = "Mover abajo", moveLeft = "Mover izquierda", moveRight = "Mover derecha",
	kick = "Patear", scoreboard = "Marcador (mantener)", leave = "Salir de la partida", shop = "Tienda",
	kickAlt = "Patear (alternativa)", kickTrigger = "Patear (gatillo)", settings = "Ajustes",
}
local CONSOLE_HELP_HEIGHT = 74
local DEVICE_TITLES = { keyboard = "TECLADO", gamepad = "MANDO" }

function SettingsPanel:_stopCapture()
	local capture = self.capture
	if not capture then
		return
	end
	self.capture = nil
	-- One step later, so the very key press that was just assigned cannot also trigger its new action.
	task.defer(function()
		if not self.capture then
			self.model.capturing = false
		end
	end)
	if capture.connection then
		capture.connection:Disconnect()
	end
	self:_paintControls()
end

function SettingsPanel:_paintControls()
	for _, entry in ipairs(self.controlButtons or {}) do
		local capturing = self.capture and self.capture.device == entry.device and self.capture.id == entry.id
		entry.button.Text = capturing and "Pulsa una tecla..." or Model.keyLabel(self.model:getBinding(entry.device, entry.id))
		entry.button.BackgroundColor3 = capturing and THEME.sectionHover or THEME.section
		entry.stroke.Transparency = capturing and 0.05 or 0.72
	end
	if self.consoleHelp then
		local function pad(id)
			return Model.keyLabel(self.model:getBinding("gamepad", id))
		end
		self.consoleHelp.Text = string.format(
			"Ayuda de mando (Xbox: A, X, LT, RT · PlayStation: Cruz, Cuadrado, L2, R2)\nStick izquierdo o cruceta: mover · %s, %s y %s: patear · %s (mantener): marcador · %s: ajustes · B: atrás.",
			pad("kick"), pad("kickAlt"), pad("kickTrigger"), pad("scoreboard"), pad("settings"))
	end
	if self.controlNote then
		self.controlNote.Text = self.controlMessage or "Toca un botón y pulsa la nueva tecla. Escape cancela."
	end
end

function SettingsPanel:_startCapture(device, id)
	self:_stopCapture()
	self.controlMessage = nil
	self.model.capturing = true
	local connection = UserInputService.InputBegan:Connect(function(input)
		local isGamepad = string.sub(input.UserInputType.Name, 1, 7) == "Gamepad"
		if device == "keyboard" and input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if device == "gamepad" and not isGamepad then
			return
		end
		local name = input.KeyCode.Name
		if name == "Escape" or name == "ButtonB" then
			self:_stopCapture()
			return
		end
		local ok, swapped = self.model:setBinding(device, id, name)
		if ok then
			self.controlMessage = swapped and string.format("«%s» tomó la tecla anterior.", ACTION_LABELS[swapped] or swapped) or nil
			self:_stopCapture()
		else
			self.controlMessage = "Esa tecla está reservada. Prueba otra."
			self:_paintControls()
		end
	end)
	self.capture = { device = device, id = id, connection = connection }
	self:_paintControls()
end

function SettingsPanel:_buildControls(body)
	self.controlButtons = {}
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	local note = text(body, "Note", "", 12, Palette.muted, Enum.Font.GothamMedium)
	note.Size = UDim2.new(1, 0, 0, 30)
	note.LayoutOrder = nextOrder()
	note.TextWrapped = true
	self.controlNote = note
	for _, device in ipairs(Model.ControlDevices) do
		local title = text(body, "Title_" .. device, DEVICE_TITLES[device], 12, Palette.muted, Enum.Font.GothamBlack)
		title.Size = UDim2.new(1, 0, 0, 24)
		title.LayoutOrder = nextOrder()
		if device == "gamepad" then
			-- Short console guide with the current buttons (Xbox / PlayStation names in brackets).
			local help = text(body, "ConsoleHelp", "", 12, Palette.muted, Enum.Font.GothamMedium)
			help.Size = UDim2.new(1, 0, 0, CONSOLE_HELP_HEIGHT)
			help.LayoutOrder = nextOrder()
			help.TextWrapped = true
			help.TextYAlignment = Enum.TextYAlignment.Top
			self.consoleHelp = help
		end
		for _, action in ipairs(Model.ControlActions[device]) do
			local row = create("Frame", body, {
				Name = "Control_" .. device .. "_" .. action.id,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, CONTROL_ROW),
				LayoutOrder = nextOrder(),
			})
			local prompt = text(row, "Prompt", ACTION_LABELS[action.id] or action.id, 14, Palette.text, Enum.Font.GothamBold)
			prompt.Position = UDim2.fromOffset(2, 0)
			prompt.Size = UDim2.new(1, -150, 1, 0)
			local button = create("TextButton", row, {
				Name = "KeyButton",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				Size = UDim2.fromOffset(140, 30),
				BackgroundColor3 = THEME.section,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Font = Enum.Font.GothamBold,
				TextSize = 14,
				TextColor3 = Palette.text,
				Text = "",
			})
			round(button, 8)
			hoverable(button, 1.05)
			local stroke = create("UIStroke", button, { Color = Palette.line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
			button.Activated:Connect(function()
				if self.capture and self.capture.device == device and self.capture.id == action.id then
					self:_stopCapture()
				else
					self:_startCapture(device, action.id)
				end
			end)
			table.insert(self.controlButtons, { device = device, id = action.id, button = button, stroke = stroke })
		end
		local reset = create("TextButton", body, {
			Name = "Reset_" .. device,
			Size = UDim2.new(1, 0, 0, CONTROL_ROW),
			LayoutOrder = nextOrder(),
			BackgroundColor3 = THEME.track,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextColor3 = Palette.text,
			Text = "Restablecer " .. string.lower(DEVICE_TITLES[device]),
		})
		round(reset, 8)
		hoverable(reset, 1.045)
		reset.Activated:Connect(function()
			self:_stopCapture()
			self.controlMessage = "Controles restablecidos."
			self.model:resetBindings(device)
			self:_paintControls()
		end)
	end
	self.model:subscribeBindings(function()
		self:_paintControls()
	end)
end
SettingsPanel.ControlsBodyHeight = 30 + CONSOLE_HELP_HEIGHT + 2 * (24 + CONTROL_ROW) + (#Model.ControlActions.keyboard + #Model.ControlActions.gamepad) * CONTROL_ROW + 10

-- Controles táctiles (phones and tablets only): size and opacity sliders, a drag editor for the positions.
local TOUCH_SLIDERS = {
	{ key = "stickScale", label = "Joystick" },
	{ key = "kickScale", label = "Botón de tiro" },
	{ key = "opacity", label = "Opacidad" },
}

function SettingsPanel:_buildTouch(body)
	local model = self.model
	for index, slider in ipairs(TOUCH_SLIDERS) do
		local range = Model.TouchRanges[slider.key]
		local function to01(value)
			return (value - range[1]) / (range[2] - range[1])
		end
		makeSlider(self, body, "touch_" .. slider.key, slider.label, index, {
			get = function()
				return to01(model:getTouch(slider.key))
			end,
			set = function(value01)
				model:setTouch(slider.key, range[1] + value01 * (range[2] - range[1]))
			end,
			subscribe = function(listener)
				model:subscribeTouch(function()
					listener(to01(model:getTouch(slider.key)))
				end)
			end,
			format = function(value01)
				return string.format("%d%%", math.floor((range[1] + value01 * (range[2] - range[1])) * 100 + 0.5))
			end,
		})
	end
	local function actionButton(name, label, order, callback)
		local button = create("TextButton", body, {
			Name = name,
			Size = UDim2.new(1, 0, 0, CONTROL_ROW),
			LayoutOrder = order,
			BackgroundColor3 = THEME.track,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = Enum.Font.GothamBold,
			TextSize = 14,
			TextColor3 = Palette.text,
			Text = label,
		})
		round(button, 8)
		hoverable(button, 1.045)
		button.Activated:Connect(callback)
	end
	actionButton("MoveTouchControls", "Mover joystick y botón de tiro", 10, function()
		model:requestTouchEdit()
	end)
	actionButton("ResetTouchControls", "Restablecer controles táctiles", 11, function()
		model:resetTouch()
	end)
end
SettingsPanel.TouchBodyHeight = 3 * ROW_HEIGHT + 2 * CONTROL_ROW + 10

function SettingsPanel:_buildCodes(footer)
	create("Frame", footer, {
		Name = "TopLine",
		BackgroundColor3 = Palette.line,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
	})
	local title = text(footer, "Title", "Códigos", 14, Palette.muted, Enum.Font.GothamBold)
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -32, 0, 20)
	local box = create("TextBox", footer, {
		Name = "CodeBox",
		Position = UDim2.fromOffset(16, 36),
		Size = UDim2.new(1, -140, 0, 40),
		BackgroundColor3 = THEME.input,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		PlaceholderText = "Escribe un código",
		PlaceholderColor3 = Palette.muted,
		Text = "",
		TextColor3 = Palette.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	round(box, 10)
	create("UIPadding", box, { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) })
	local redeem = create("TextButton", footer, {
		Name = "RedeemButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 36),
		Size = UDim2.fromOffset(104, 40),
		BackgroundColor3 = Palette.button,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "Canjear",
		TextColor3 = Palette.buttonText,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	})
	round(redeem, 10)
	hoverable(redeem, 1.06)
	local message = text(footer, "Message", "", 15, THEME.ok, Enum.Font.GothamBold)
	message.Position = UDim2.fromOffset(16, 82)
	message.Size = UDim2.new(1, -32, 0, 24)
	message.TextTransparency = 1
	local token = 0
	local function submit()
		local ok, result = Model.redeem(box.Text)
		token += 1
		local mine = token
		message.Text = result
		message.TextColor3 = ok and THEME.ok or THEME.bad
		message.TextTransparency = 1
		tween(message, 0.25, { TextTransparency = 0 })
		task.delay(3.2, function()
			if token == mine then
				tween(message, 0.5, { TextTransparency = 1 })
			end
		end)
	end
	redeem.Activated:Connect(submit)
	box.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			submit()
		end
	end)
end

function SettingsPanel:_layout()
	local viewport = self.gui.AbsoluteSize
	if viewport.X <= 0 or viewport.Y <= 0 then
		return
	end
	local width = viewport.X < 720 and viewport.X * 0.92 or math.clamp(viewport.X * 0.44, 380, 560)
	local height = math.clamp(viewport.Y * 0.86, 250, 640)
	self.window.Size = UDim2.fromOffset(width, math.min(height, viewport.Y - 8))
end

function SettingsPanel.new(options)
	-- Keep the model and small opening buttons available, but defer the 129-instance dialog
	-- until the player actually asks to open Settings.
	return setmetatable({
		model = options.model or Model.new(),
		playerGui = options.playerGui,
		preferenceButtons = {},
		isOpen = false,
		built = false,
		listeners = {},
		connections = {},
		token = 0,
	}, SettingsPanel)
end

function SettingsPanel:_build()
	self.gui = create("ScreenGui", self.playerGui, {
		Name = "SimpleSoccerSettings",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 40,
		Enabled = false,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	-- Clicking outside the window closes it; the scrim also keeps clicks off the menu behind.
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
		Size = UDim2.fromOffset(480, 480),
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
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = THEME.header,
		BorderSizePixel = 0,
	})
	local headerGear = makeGear(header, Palette.muted, THEME.header)
	headerGear.Position = UDim2.new(0, 34, 0.5, 0)
	headerGear.Size = UDim2.fromScale(1, 0.5)
	local title = text(header, "Title", "Configuración", 20, Palette.text, Enum.Font.GothamBlack)
	title.Position = UDim2.fromOffset(64, 0)
	title.Size = UDim2.new(1, -180, 1, 0)
	-- Novedades: a notepad in the header strip itself (not inside a section), left of the close button.
	local notes = create("TextButton", header, {
		Name = "ChangelogButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -58, 0.5, 0),
		Size = UDim2.fromOffset(38, 38),
		BackgroundColor3 = Palette.quiet,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	})
	round(notes)
	hoverable(notes, 1.12)
	local notesIcon = UiIcons.make(notes, "notepad", 22, Palette.text, Palette.quiet)
	notesIcon.Position = UDim2.fromScale(0.5, 0.5)
	notes.Activated:Connect(function()
		self:openChangelog()
	end)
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
	hoverable(close, 1.12)
	close.Activated:Connect(function()
		self:close()
	end)

	self.scroll = create("ScrollingFrame", self.window, {
		Name = "Sections",
		Position = UDim2.fromOffset(0, 56),
		Size = UDim2.new(1, 0, 1, -(56 + FOOTER_HEIGHT)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Palette.line,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	create("UIListLayout", self.scroll, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) })
	create("UIPadding", self.scroll, {
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 18),
	})
	self:_buildTeamPreference(self.scroll)
	self:_buildPingToggle(self.scroll)
	self:_buildVersionToggle(self.scroll)
	self.aimArcButton = self:_buildFlagToggle(self.scroll, "aimArc", "AimArcToggle",
		"Arco blanco hacia donde saldría tu tiro (cerca del balón)", "Arco: SÍ", "Arco: NO", 4)
	self.rumbleButton = self:_buildFlagToggle(self.scroll, "rumble", "RumbleToggle",
		"Vibración del mando al patear", "Vibrar: SÍ", "Vibrar: NO", 5)
	self.ballTrailButton = self:_buildFlagToggle(self.scroll, "ballTrail", "BallTrailToggle",
		"Estela blanca detrás del balón mientras se mueve", "Estela: SÍ", "Estela: NO", 6)
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		makeSection(self, "Controles táctiles", 7, SettingsPanel.TouchBodyHeight, function(body)
			self:_buildTouch(body)
		end)
	end
	makeSection(self, "Controles", 8, SettingsPanel.ControlsBodyHeight, function(body)
		self:_buildControls(body)
	end)
	makeSection(self, "Sonidos", 9, SettingsPanel.SoundsBodyHeight, function(body)
		self:_buildSounds(body)
	end, 0.68)

	-- Always last: codes stay pinned at the bottom whatever sections are added above.
	local footer = create("Frame", self.window, {
		Name = "Codes",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, FOOTER_HEIGHT),
		BackgroundColor3 = THEME.header,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	})
	self:_buildCodes(footer)

	table.insert(self.connections, self.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self:_layout()
	end))
	self:_layout()
	self.built = true
	return true
end

-- listener(isOpen) is called on every open/close (menu shrinks, touch controls pause...).
function SettingsPanel:onToggle(listener)
	table.insert(self.listeners, listener)
end

function SettingsPanel:open()
	if self.isOpen then
		return
	end
	if not self.built then
		local ok, failure = pcall(self._build, self)
		if not ok then
			if self.gui then
				self.gui:Destroy()
				self.gui = nil
			end
			warn("Simple Soccer settings UI failed to build: " .. tostring(failure))
			return false
		end
	end
	self.isOpen = true
	UiFeedback.play("panelOpen")
	self.token += 1
	self.gui.Enabled = true
	self:_layout()
	self.windowScale.Scale = 0.94
	tween(self.scrim, 0.24, { BackgroundTransparency = 0.4 }, Enum.EasingStyle.Quint)
	tween(self.window, 0.28, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	tween(self.windowScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Quint)
	for _, listener in ipairs(self.listeners) do
		listener(true)
	end
end

-- Novedades window, built the first time the notepad is pressed.
function SettingsPanel:openChangelog()
	if not self.changelog then
		local ok, Changelog = pcall(function()
			return require(script.Parent:WaitForChild("ChangelogPanel"))
		end)
		if not ok then
			warn("Simple Soccer changelog could not load: " .. tostring(Changelog))
			return false
		end
		self.changelog = Changelog.new({ playerGui = self.playerGui })
	end
	return self.changelog:open()
end

-- Closes the Novedades window if it is the top layer. Returns true when it did (used by the back button).
function SettingsPanel:closeChangelog()
	if self.changelog and self.changelog.isOpen then
		self.changelog:close()
		return true
	end
	return false
end

function SettingsPanel:close()
	if not self.isOpen then
		return
	end
	self:closeChangelog()
	self:_stopCapture()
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
		if self.token == mine then
			self.gui.Enabled = false
		end
	end)
end

function SettingsPanel:toggle()
	if self.isOpen then
		self:close()
	else
		self:open()
	end
end

return SettingsPanel
