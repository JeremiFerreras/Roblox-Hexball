-- The "Ping" readout: a small, slightly see-through white number in the top-right corner, shown only
-- when the player turns it on in Configuración. `PingMeter.format` and `PingMeter.pick` are pure (CI-tested);
-- `PingMeter.new` builds the label.
local PingMeter = {}
PingMeter.__index = PingMeter

PingMeter.RefreshSeconds = 0.5
PingMeter.TextTransparency = 0.3

-- "42 ms"; "-- ms" while there is no measurement yet. Always a whole number of milliseconds.
function PingMeter.format(milliseconds)
	if type(milliseconds) ~= "number" or milliseconds ~= milliseconds or milliseconds < 0 or milliseconds == math.huge then
		return "-- ms"
	end
	return string.format("%d ms", math.floor(math.min(milliseconds, 9999) + 0.5))
end

-- First usable reading from the list of sources (each one returns milliseconds or nil), so one failing
-- source never blanks the readout.
function PingMeter.pick(sources)
	for _, source in ipairs(sources) do
		local ok, value = pcall(source)
		if ok and type(value) == "number" and value == value and value >= 0 and value < math.huge then
			return value
		end
	end
	return nil
end

-- parentGui: a ScreenGui. sources: functions returning milliseconds (or nil), best first.
function PingMeter.new(parentGui, sources)
	local label = Instance.new("TextLabel")
	label.Name = "PingMeter"
	label.AnchorPoint = Vector2.new(1, 0)
	label.Position = UDim2.new(1, -12, 0, 8)
	label.Size = UDim2.fromOffset(86, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 15
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTransparency = PingMeter.TextTransparency
	label.TextStrokeColor3 = Color3.new(0, 0, 0)
	label.TextStrokeTransparency = 0.8
	label.TextXAlignment = Enum.TextXAlignment.Right
	label.Active = false
	label.Visible = false
	label.Text = PingMeter.format(nil)
	label.Parent = parentGui

	local self = setmetatable({ label = label, sources = sources, visible = false, _running = false }, PingMeter)
	return self
end

function PingMeter:refresh()
	self.label.Text = PingMeter.format(PingMeter.pick(self.sources))
end

function PingMeter:setVisible(on)
	on = on == true
	if self.visible == on then
		return
	end
	self.visible = on
	self.label.Visible = on
	if on then
		self:refresh()
		if not self._running then
			self._running = true
			task.spawn(function()
				while self.visible and self.label.Parent do
					task.wait(PingMeter.RefreshSeconds)
					if self.visible then
						self:refresh()
					end
				end
				self._running = false
			end)
		end
	end
end

function PingMeter:destroy()
	self.visible = false
	self.label:Destroy()
end

return PingMeter
