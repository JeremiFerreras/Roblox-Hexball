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

	function self:_layout()
		local size = root.AbsoluteSize
		local insets = { right = 0, bottom = 0, left = 0 }
		pcall(function()
			local gui = game:GetService("GuiService")
			local tl, br = gui:GetGuiInset()
			insets.right, insets.bottom = br.X, br.Y
		end)
		local cx, cy, d = TouchInput.kickButtonLayout(size.X, size.Y, insets.right, insets.bottom)
		kickButton.Position = UDim2.fromOffset(cx, cy)
		kickButton.Size = UDim2.fromOffset(d, d)
		self.radius = TouchInput.stickRadius(size.X, size.Y)
		base.Size = UDim2.fromOffset(self.radius * 2, self.radius * 2)
		knob.Size = UDim2.fromOffset(self.radius * 0.85, self.radius * 0.85)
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
		kickButton.BackgroundTransparency = down and 0 or 0.25
		if self.onKick then
			self.onKick(down)
		end
	end
	function self:_resetStick()
		self._stickTouch, self._origin, self._index = nil, nil, nil
		self.moveX, self.moveY = 0, 0
		base.Visible = false
	end
	function self:release()
		self:_resetStick()
		self._kickTouch = nil
		setKick(false)
	end

	-- Raw touch events (not gui-processed) so the joystick works anywhere on the left side.
	table.insert(self._connections, uis.TouchStarted:Connect(function(touch)
		if not self.enabled or self.paused then
			return
		end
		local pos = touch.Position
		if self._kickTouch == nil and inKickButton(pos) then
			self._kickTouch = touch
			setKick(true)
		elseif self._stickTouch == nil and pos.X - root.AbsolutePosition.X < root.AbsoluteSize.X * 0.55 then
			self._stickTouch = touch
			self._origin = Vector2.new(pos.X, pos.Y)
			self._index = nil
			base.Position = UDim2.fromOffset(pos.X - root.AbsolutePosition.X, pos.Y - root.AbsolutePosition.Y)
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

	function self:setEnabled(on)
		self.enabled = on
		root.Visible = on
		if on then
			self:_layout()
		else
			self:release()
		end
	end
	function self:destroy()
		self:release()
		for _, c in ipairs(self._connections) do
			c:Disconnect()
		end
		root:Destroy()
	end
	return self
end

return TouchInput
