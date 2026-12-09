-- Shared, low-cost motion for interactive GUI buttons.
-- Uses one small UIScale per button and cancels the previous tween before retargeting it.
local TweenService = game:GetService("TweenService")

local ButtonMotion = {}
local bindings = setmetatable({}, { __mode = "k" })

local function isPressInput(input)
	local inputType = input.UserInputType
	return inputType == Enum.UserInputType.MouseButton1
		or inputType == Enum.UserInputType.Touch
		or (inputType == Enum.UserInputType.Gamepad1 and input.KeyCode == Enum.KeyCode.ButtonA)
end

function ButtonMotion.bind(button, options)
	assert(button and button:IsA("GuiButton"), "ButtonMotion expects a GuiButton")
	local existing = bindings[button]
	if existing then
		return existing.scale
	end

	options = options or {}
	local scale = options.scale or button:FindFirstChild("ButtonMotionScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Name = "ButtonMotionScale"
		scale.Scale = 1
		scale.Parent = button
	end

	local hoverScale = math.clamp(tonumber(options.hoverScale) or 1.055, 1, 1.14)
	local pressScale = math.clamp(tonumber(options.pressScale) or 0.965, 0.88, 1)
	local duration = math.max(0.06, tonumber(options.duration) or 0.14)
	local pressDuration = math.max(0.04, tonumber(options.pressDuration) or 0.075)
	local hovered, selected, pressed = false, false, false
	local activeTween

	local binding = { scale = scale }
	local function enabled()
		return button.Parent ~= nil
			and scale.Parent ~= nil
			and button.Active
			and button:GetAttribute("Enabled") ~= false
			and button:GetAttribute("MotionEnabled") ~= false
	end

	local function update()
		if activeTween then
			activeTween:Cancel()
			activeTween = nil
		end
		local target = 1
		local tweenTime = duration
		if enabled() then
			if pressed then
				target = pressScale
				tweenTime = pressDuration
			elseif hovered or selected then
				target = hoverScale
			end
		end
		activeTween = TweenService:Create(
			scale,
			TweenInfo.new(tweenTime, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{ Scale = target }
		)
		activeTween:Play()
	end
	binding.update = update
	bindings[button] = binding

	button.MouseEnter:Connect(function()
		hovered = true
		update()
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		update()
	end)
	button.SelectionGained:Connect(function()
		selected = true
		update()
	end)
	button.SelectionLost:Connect(function()
		selected = false
		update()
	end)
	button.InputBegan:Connect(function(input)
		if isPressInput(input) then
			pressed = true
			update()
		end
	end)
	button.InputEnded:Connect(function(input)
		if isPressInput(input) then
			pressed = false
			update()
		end
	end)

	return scale
end

function ButtonMotion.refresh(button)
	local binding = bindings[button]
	if binding then
		binding.update()
	end
end

return ButtonMotion
