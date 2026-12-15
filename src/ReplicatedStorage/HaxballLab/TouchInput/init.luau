-- Touch controls: floating thumbstick (left half) + kick button (right side).
-- The wire format is a digital 8-direction mask, so the stick is quantized to
-- 8 directions with hysteresis. `TouchInput.direction` is pure math (CI-tested);
-- `TouchInput.new` builds the GUI and is only used on touch devices.
local TouchInput = {}
TouchInput.__index = TouchInput

local SECTOR = math.pi / 4 -- 45 degrees per direction
local DIRECTIONS = {
	[0] = { 1, 0 },
	[1] = { 1, 1 },
	[2] = { 0, 1 },
	[3] = { -1, 1 },
	[4] = { -1, 0 },
	[5] = { -1, -1 },
	[6] = { 0, -1 },
	[7] = { 1, -1 },
}
TouchInput.Config = {
	deadzone = 0.28, -- fraction of the stick radius needed to start moving
	releaseZone = 0.18, -- lower threshold once moving (hysteresis)
	stickyAngle = 0.46, -- radians (26 deg); the previous direction is kept inside this half-width (> 22.5 deg)
	-- The stick never lets the finger get further than this from its centre: past it the centre follows the
	-- finger, so turning back always costs the same short drag. (Radius of the stick on screen: see stickRadius.)
	followRadius = 1.0,
	minRadius = 48,
	maxRadius = 66, -- tablets used to get a ring twice as wide as a phone's, which made turning slow
}

-- dx, dy: finger offset from the stick origin in pixels, screen axes (y grows downward).
-- previous: direction index (0..7) from the last call or nil.
-- Returns moveX, moveY (each -1/0/1, "up" on screen = +Y like the W key) and the new index.
function TouchInput.direction(dx, dy, radius, previous)
	assert(radius > 0, "radius must be positive")
	local cfg = TouchInput.Config
	local distance = math.sqrt(dx * dx + dy * dy)
	local threshold = (previous ~= nil and cfg.releaseZone or cfg.deadzone) * radius
	if distance ~= distance or distance < threshold then
		return 0, 0, nil
	end
	local angle = math.atan2(-dy, dx) -- flip so up is positive
	if angle < 0 then
		angle += 2 * math.pi
	end
	local index = math.floor(angle / SECTOR + 0.5) % 8
	if previous ~= nil and previous ~= index then
		local centre = previous * SECTOR
		local delta = math.abs(angle - centre)
		delta = math.min(delta, 2 * math.pi - delta)
		if delta <= cfg.stickyAngle then
			index = previous
		end
	end
	local d = DIRECTIONS[index]
	return d[1], d[2], index
end

-- Stick radius in pixels for a viewport: proportional to the screen but capped, so a tablet's stick is not
-- much bigger (and slower to steer) than a phone's.
function TouchInput.stickRadius(width, height)
	local cfg = TouchInput.Config
	return math.clamp(math.min(width, height) * 0.13, cfg.minRadius, cfg.maxRadius)
end

-- How far the stick centre must move to keep the finger within followRadius * radius of it.
-- dx, dy: finger offset from the centre. Returns shiftX, shiftY (add to the centre), same axes.
function TouchInput.followShift(dx, dy, radius)
	local limit = TouchInput.Config.followRadius * radius
	local distance = math.sqrt(dx * dx + dy * dy)
	if distance ~= distance or distance <= limit then
		return 0, 0
	end
	local excess = 1 - limit / distance
	return dx * excess, dy * excess
end

-- Pure layout helper: where the kick button sits for a viewport (pixels).
-- Returns centerX, centerY, diameter. Keeps the button inside the safe area.
function TouchInput.kickButtonLayout(width, height, insetRight, insetBottom)
	local diameter = math.clamp(math.min(width, height) * 0.24, 72, 140)
	local margin = diameter * 0.35
	return width - (insetRight or 0) - margin - diameter / 2,
		height - (insetBottom or 0) - margin - diameter / 2,
		diameter
end

-- Transparency of a control whose design value is `base` when the player's opacity is `opacity` (0..1).
function TouchInput.fade(base, opacity)
	return 1 - (1 - base) * math.clamp(opacity or 1, 0, 1)
end

-- Centre in pixels of a control the player parked at (fx, fy) screen fractions, kept fully inside the
-- area (`half` = its radius) so a smaller screen or a rotation can never push it out of reach.
function TouchInput.placed(fx, fy, width, height, half)
	return math.clamp(fx * width, half, math.max(half, width - half)),
		math.clamp(fy * height, half, math.max(half, height - half))
end

-- Does a touch at (x, y) land on the parked stick (centre cx, cy, ring radius)? Generous: 1.6x the ring.
function TouchInput.hitsStickHome(x, y, cx, cy, radius)
	local dx, dy = x - cx, y - cy
	return dx * dx + dy * dy <= (radius * 1.6) ^ 2
end

function TouchInput.isTouchDevice(userInputService)
	return userInputService.TouchEnabled and not userInputService.KeyboardEnabled
end

function TouchInput.new(parentGui, userInputService)
	local self = setmetatable({
		moveX = 0,
		moveY = 0,
		kick = false,
		enabled = false,
		onKick = nil,
		_stickTouch = nil,
		_kickTouch = nil,
		_origin = nil,
		_index = nil,
		_connections = {},
	}, TouchInput)
	local uis = userInputService

	local root = Instance.new("Frame")
	root.Name = "TouchControls"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	root.Parent = parentGui
	self.root = root

	local base = Instance.new("Frame")
	base.Name = "StickBase"
	base.AnchorPoint = Vector2.new(0.5, 0.5)
	base.Size = UDim2.fromOffset(120, 120)
	base.BackgroundColor3 = Color3.fromRGB(20, 30, 24)
	base.BackgroundTransparency = 0.55
	base.BorderSizePixel = 0
	base.Visible = false
	base.Parent = root
	Instance.new("UICorner", base).CornerRadius = UDim.new(1, 0)
	local baseStroke = Instance.new("UIStroke")
	baseStroke.Color = Color3.fromRGB(220, 230, 205)
	baseStroke.Transparency = 0.5
	baseStroke.Thickness = 2
	baseStroke.Parent = base
	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.fromScale(0.5, 0.5)
	knob.Size = UDim2.fromOffset(52, 52)
	knob.BackgroundColor3 = Color3.fromRGB(235, 240, 225)
	knob.BackgroundTransparency = 0.25
	knob.BorderSizePixel = 0
	knob.Parent = base
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)
	self.base, self.knob = base, knob

	local kickButton = Instance.new("TextButton")
	kickButton.Name = "KickButton"
	kickButton.AnchorPoint = Vector2.new(0.5, 0.5)
	kickButton.AutoButtonColor = false
	kickButton.BackgroundColor3 = Color3.fromRGB(215, 160, 70)
	kickButton.BackgroundTransparency = 0.25
	kickButton.BorderSizePixel = 0
	kickButton.Font = Enum.Font.GothamBold
	kickButton.Text = "TIRO"
	kickButton.TextColor3 = Color3.fromRGB(30, 26, 18)
	kickButton.TextScaled = true
	kickButton.Parent = root
	Instance.new("UICorner", kickButton).CornerRadius = UDim.new(1, 0)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0.2, 0), UDim.new(0.2, 0)
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0.3, 0), UDim.new(0.3, 0)
	pad.Parent = kickButton
	self.kickButton = kickButton

	self.layoutSettings = { stickScale = 1, kickScale = 1, opacity = 1, stick = nil, kick = nil }
	-- Centre of the parked stick in root pixels, or nil while the stick floats (the default).
	self.stickHome = nil
	local function applyOpacity()
		local opacity = self.layoutSettings.opacity
		base.BackgroundTransparency = TouchInput.fade(0.55, opacity)
		baseStroke.Transparency = TouchInput.fade(0.5, opacity)
		knob.BackgroundTransparency = TouchInput.fade(0.25, opacity)
		kickButton.BackgroundTransparency = TouchInput.fade(self.kick and 0 or 0.25, opacity)
		kickButton.TextTransparency = TouchInput.fade(0, opacity)
	end
	self._applyOpacity = applyOpacity

	function self:_layout()
		local size = root.AbsoluteSize
		local insets = { right = 0, bottom = 0, left = 0 }
		pcall(function()
			local gui = game:GetService("GuiService")
			local tl, br = gui:GetGuiInset()
			insets.right, insets.bottom = br.X, br.Y
		end)
		local custom = self.layoutSettings
		local cx, cy, d = TouchInput.kickButtonLayout(size.X, size.Y, insets.right, insets.bottom)
		d = d * custom.kickScale
		if custom.kick then
			cx, cy = TouchInput.placed(custom.kick.x, custom.kick.y, size.X, size.Y, d / 2)
		end
		kickButton.Position = UDim2.fromOffset(cx, cy)
		kickButton.Size = UDim2.fromOffset(d, d)
		self.radius = TouchInput.stickRadius(size.X, size.Y) * custom.stickScale
		base.Size = UDim2.fromOffset(self.radius * 2, self.radius * 2)
		knob.Size = UDim2.fromOffset(self.radius * 0.85, self.radius * 0.85)
		if custom.stick then
			local hx, hy = TouchInput.placed(custom.stick.x, custom.stick.y, size.X, size.Y, self.radius)
			self.stickHome = Vector2.new(hx, hy)
		else
			self.stickHome = nil
		end
		self:_showHome()
		applyOpacity()
	end

	-- A parked stick shows its idle ring where the thumb should go; a floating one only appears on touch.
	function self:_showHome()
		if self._stickTouch ~= nil then
			return
		end
		if self.stickHome and (self.enabled or self.editing) then
			base.Position = UDim2.fromOffset(self.stickHome.X, self.stickHome.Y)
			knob.Position = UDim2.fromScale(0.5, 0.5)
			base.Visible = true
		else
			base.Visible = false
		end
	end

	-- touch: {stickScale, kickScale, opacity}; stick, kick: {x, y} screen fractions or nil.
	function self:setLayout(touch, stick, kick)
		local custom = self.layoutSettings
		custom.stickScale = touch.stickScale or 1
		custom.kickScale = touch.kickScale or 1
		custom.opacity = touch.opacity or 1
		custom.stick, custom.kick = stick, kick
		self:_layout()
	end

	self.radius = 60
	table.insert(self._connections, root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self:_layout()
	end))

	local function inKickButton(position)
		local p, s = kickButton.AbsolutePosition, kickButton.AbsoluteSize
		local c = p + s / 2
		local r = s.X / 2 * 1.25 -- generous hit area for thumbs
		return (position.X - c.X) ^ 2 + (position.Y - c.Y) ^ 2 <= r * r
	end
	local function setKick(down)
		if self.kick == down then
			return
		end
		self.kick = down
		kickButton.BackgroundTransparency = TouchInput.fade(down and 0 or 0.25, self.layoutSettings.opacity)
		if self.onKick then
			self.onKick(down)
		end
	end
	function self:_resetStick()
		self._stickTouch, self._origin, self._index = nil, nil, nil
		self.moveX, self.moveY = 0, 0
		self:_showHome()
	end
	function self:release()
		self:_resetStick()
		self._kickTouch = nil
		setKick(false)
	end

	-- Raw touch events (not gui-processed) so the joystick works anywhere on the left side.
	table.insert(self._connections, uis.TouchStarted:Connect(function(touch)
		if not self.enabled or self.paused or self.editing then
			return
		end
		local pos = touch.Position
		if self._kickTouch == nil and inKickButton(pos) then
			self._kickTouch = touch
			setKick(true)
		elseif self._stickTouch == nil and pos.X - root.AbsolutePosition.X < root.AbsoluteSize.X * 0.55 then
			self._stickTouch = touch
			local origin = Vector2.new(pos.X, pos.Y)
			local home = self.stickHome
			if home then
				local homeScreen = home + root.AbsolutePosition
				if TouchInput.hitsStickHome(pos.X, pos.Y, homeScreen.X, homeScreen.Y, self.radius) then
					origin = homeScreen -- grabbed the parked ring: steer from its centre
				end
			end
			self._origin = origin
			self._index = nil
			base.Position = UDim2.fromOffset(origin.X - root.AbsolutePosition.X, origin.Y - root.AbsolutePosition.Y)
			knob.Position = UDim2.fromScale(0.5, 0.5)
			base.Visible = true
		end
	end))
	table.insert(self._connections, uis.TouchMoved:Connect(function(touch)
		if not self.enabled or touch ~= self._stickTouch then
			return
		end
		local delta = Vector2.new(touch.Position.X, touch.Position.Y) - self._origin
		-- Dragged past the ring: the centre follows the finger (the base slides with it).
		local shiftX, shiftY = TouchInput.followShift(delta.X, delta.Y, self.radius)
		if shiftX ~= 0 or shiftY ~= 0 then
			self._origin = self._origin + Vector2.new(shiftX, shiftY)
			delta = delta - Vector2.new(shiftX, shiftY)
			base.Position = UDim2.fromOffset(self._origin.X - root.AbsolutePosition.X, self._origin.Y - root.AbsolutePosition.Y)
		end
		local x, y, index = TouchInput.direction(delta.X, delta.Y, self.radius, self._index)
		self._index = index
		self.moveX, self.moveY = x, y
		-- The knob follows the finger, clamped to the base ring.
		local limit = self.radius
		local mag = delta.Magnitude
		if mag > limit then
			delta = delta * (limit / mag)
		end
		knob.Position = UDim2.new(0.5, delta.X, 0.5, delta.Y)
	end))
	table.insert(self._connections, uis.TouchEnded:Connect(function(touch)
		if touch == self._stickTouch then
			self:_resetStick()
		elseif touch == self._kickTouch then
			self._kickTouch = nil
			setKick(false)
		end
	end))
	-- Alt-tab/menu overlays can swallow TouchEnded; never leave a stuck key.
	table.insert(self._connections, uis.WindowFocusReleased:Connect(function()
		self:release()
	end))

	-- Editor: drag the stick ring and the kick button to where they feel right, then Listo. `onMove(target, x, y)`
	-- reports screen fractions; `onDone()` closes. Works with a finger or the mouse (Studio).
	function self:beginEdit(onMove, onReset, onDone)
		if self.editing then
			return
		end
		self:release()
		self.editing = true
		self._savedDisplay = parentGui.DisplayOrder
		parentGui.DisplayOrder = 500
		root.Visible = true
		local overlay = Instance.new("Frame")
		overlay.Name = "EditOverlay"
		overlay.Size = UDim2.fromScale(1, 1)
		overlay.BackgroundColor3 = Color3.fromRGB(8, 14, 10)
		overlay.BackgroundTransparency = 0.45
		overlay.BorderSizePixel = 0
		overlay.ZIndex = 0
		overlay.Parent = root
		local hint = Instance.new("TextLabel")
		hint.Name = "Hint"
		hint.AnchorPoint = Vector2.new(0.5, 0.5)
		hint.Position = UDim2.new(0.5, 0, 0.5, -34)
		hint.Size = UDim2.fromOffset(360, 44)
		hint.BackgroundTransparency = 1
		hint.Font = Enum.Font.GothamBold
		hint.TextSize = 16
		hint.TextWrapped = true
		hint.TextColor3 = Color3.fromRGB(235, 240, 225)
		hint.Text = "Arrastra el joystick y el botón de tiro donde te resulten cómodos."
		hint.ZIndex = 3
		hint.Parent = overlay
		local function pill(name, text, offsetX)
			local button = Instance.new("TextButton")
			button.Name = name
			button.AnchorPoint = Vector2.new(0.5, 0.5)
			button.Position = UDim2.new(0.5, offsetX, 0.5, 12)
			button.Size = UDim2.fromOffset(120, 36)
			button.BackgroundColor3 = Color3.fromRGB(235, 240, 205)
			button.BorderSizePixel = 0
			button.AutoButtonColor = false
			button.Font = Enum.Font.GothamBold
			button.TextSize = 15
			button.TextColor3 = Color3.fromRGB(28, 40, 30)
			button.Text = text
			button.ZIndex = 3
			button.Parent = overlay
			Instance.new("UICorner", button).CornerRadius = UDim.new(0, 10)
			return button
		end
		local done = pill("Done", "Listo", 68)
		local reset = pill("Reset", "Restablecer", -68)
		self._editParts = {}
		kickButton.Active = true
		base.Active = true
		base.Visible = true
		self:_showHome()
		if not self.stickHome then
			-- Floating by default: show where it would start so it can be grabbed and parked.
			local size = root.AbsoluteSize
			base.Position = UDim2.fromOffset(size.X * 0.2, size.Y * 0.72)
		end
		base.Visible = true
		base.ZIndex, kickButton.ZIndex = 2, 2
		knob.ZIndex = 2

		local function drag(gui, target, halfOf)
			local dragging = false
			table.insert(self._editParts, gui.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = true
				end
			end))
			table.insert(self._editParts, uis.InputChanged:Connect(function(input)
				if not dragging then
					return
				end
				if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseMovement then
					return
				end
				local size = root.AbsoluteSize
				local x = (input.Position.X - root.AbsolutePosition.X) / size.X
				local y = (input.Position.Y - root.AbsolutePosition.Y) / size.Y
				onMove(target, x, y)
				if target == "stick" then
					base.Position = UDim2.fromOffset(x * size.X, y * size.Y)
				end
			end))
			table.insert(self._editParts, uis.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = false
				end
			end))
		end
		drag(base, "stick")
		drag(kickButton, "kick")
		table.insert(self._editParts, reset.Activated:Connect(function()
			onReset()
		end))
		table.insert(self._editParts, done.Activated:Connect(function()
			self:endEdit()
			if onDone then
				onDone()
			end
		end))
		self._editOverlay = overlay
	end

	function self:endEdit()
		if not self.editing then
			return
		end
		self.editing = false
		for _, connection in ipairs(self._editParts or {}) do
			connection:Disconnect()
		end
		self._editParts = nil
		if self._editOverlay then
			self._editOverlay:Destroy()
			self._editOverlay = nil
		end
		parentGui.DisplayOrder = self._savedDisplay or 30
		kickButton.Active = false
		base.Active = false
		base.ZIndex, kickButton.ZIndex, knob.ZIndex = 1, 1, 1
		root.Visible = self.enabled
		self:_layout()
	end

	function self:setEnabled(on)
		self.enabled = on
		root.Visible = on or self.editing == true
		if on then
			self:_layout()
		else
			self:release()
		end
	end
	function self:destroy()
		self:endEdit()
		self:release()
		for _, c in ipairs(self._connections) do
			c:Disconnect()
		end
		root:Destroy()
	end
	return self
end

return TouchInput
