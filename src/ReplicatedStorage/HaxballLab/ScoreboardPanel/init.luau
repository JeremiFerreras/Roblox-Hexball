-- The panel that opens while a key is held (Tab by default, changeable in Configuración): connection quality
-- and ping, plus goals, assists and passes of every player in the current match. It closes on release so it
-- never covers the pitch for longer than it is wanted. It also takes over Roblox's own player list, which Tab
-- used to open on its own.
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local ConnectionQuality = require(script.Parent:WaitForChild("ConnectionQuality"))
local MatchStatsTable = require(script.Parent:WaitForChild("MatchStatsTable"))
local UiIcons = require(script.Parent:WaitForChild("UiIcons"))

local ScoreboardPanel = {}
ScoreboardPanel.__index = ScoreboardPanel

local REFRESH_SECONDS = 0.5
local WIDTH = 440
local COLUMNS = { MatchStatsTable.Columns.goals, MatchStatsTable.Columns.assists, MatchStatsTable.Columns.passes }

-- Which key opens the panel. Pure: `input` only needs KeyCode and UserInputType names.
-- bindings: { keyboard = "Tab", gamepad = "ButtonSelect" }
function ScoreboardPanel.matches(bindings, keyCodeName, userInputTypeName)
	if type(bindings) ~= "table" or type(keyCodeName) ~= "string" then
		return false
	end
	if type(userInputTypeName) == "string" and string.sub(userInputTypeName, 1, 7) == "Gamepad" then
		return keyCodeName == bindings.gamepad
	end
	return keyCodeName == bindings.keyboard
end

-- options:
--   playerGui    where the ScreenGui goes
--   bindings()   -> { keyboard = KeyCode name, gamepad = KeyCode name }
--   canShow()    -> true while the player is in a match
--   players()    -> sorted snapshot records of the current match
--   network()    -> pingMs, rtt summary ({ count, p50, p95 })
--   theme()      -> "redBlue" | "blackWhite"
--   userId       the local player's id (their row is highlighted)
function ScoreboardPanel.new(options)
	local self = setmetatable({ options = options, visible = false, sinceRefresh = 0, held = {} }, ScoreboardPanel)

	local gui = Instance.new("ScreenGui")
	gui.Name = "SimpleSoccerScoreboard"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 40
	gui.Enabled = false
	gui.Parent = options.playerGui
	self.gui = gui

	local rows = #COLUMNS > 0 and 8 or 0
	local tableHeight = 16 + 4 + rows * 30 - 4
	local height = 22 + 28 + 64 + tableHeight + 16
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(WIDTH, height)
	panel.BackgroundColor3 = Color3.fromRGB(27, 43, 33)
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 0
	panel.Parent = gui
	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(157, 181, 139)
	stroke.Transparency = 0.42
	stroke.Parent = panel
	-- Fits small screens: never larger than the screen, never bigger than its natural size.
	local scale = Instance.new("UIScale")
	scale.Parent = panel
	self.scale = scale
	self.panel = panel
	self.naturalHeight = height

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -32, 0, 22)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = "PARTIDO ACTUAL"
	title.TextSize = 15
	title.TextColor3 = Color3.fromRGB(244, 247, 232)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = panel

	-- Connection row: signal icon, level, ping.
	local connection = Instance.new("Frame")
	connection.Name = "Connection"
	connection.Position = UDim2.fromOffset(12, 40)
	connection.Size = UDim2.new(1, -24, 0, 56)
	connection.BackgroundColor3 = Color3.fromRGB(34, 52, 40)
	connection.BackgroundTransparency = 0.2
	connection.BorderSizePixel = 0
	connection.Parent = panel
	Instance.new("UICorner", connection).CornerRadius = UDim.new(0, 8)
	self.signalHost = Instance.new("Frame")
	self.signalHost.Name = "SignalHost"
	self.signalHost.Position = UDim2.fromOffset(12, 10)
	self.signalHost.Size = UDim2.fromOffset(36, 36)
	self.signalHost.BackgroundTransparency = 1
	self.signalHost.Parent = connection
	self.signal = nil
	self.signalLevel = nil
	self.level = Instance.new("TextLabel")
	self.level.Name = "Level"
	self.level.Position = UDim2.fromOffset(60, 8)
	self.level.Size = UDim2.new(1, -170, 0, 22)
	self.level.BackgroundTransparency = 1
	self.level.Font = Enum.Font.GothamBlack
	self.level.TextSize = 16
	self.level.TextXAlignment = Enum.TextXAlignment.Left
	self.level.Text = ""
	self.level.Parent = connection
	self.detail = Instance.new("TextLabel")
	self.detail.Name = "ConnectionDetail"
	self.detail.Position = UDim2.fromOffset(60, 30)
	self.detail.Size = UDim2.new(1, -170, 0, 18)
	self.detail.BackgroundTransparency = 1
	self.detail.Font = Enum.Font.GothamMedium
	self.detail.TextSize = 10
	self.detail.TextColor3 = Color3.fromRGB(172, 190, 166)
	self.detail.TextXAlignment = Enum.TextXAlignment.Left
	self.detail.TextWrapped = true
	self.detail.Text = ""
	self.detail.Parent = connection
	self.ping = Instance.new("TextLabel")
	self.ping.Name = "Ping"
	self.ping.AnchorPoint = Vector2.new(1, 0.5)
	self.ping.Position = UDim2.new(1, -14, 0.5, 0)
	self.ping.Size = UDim2.fromOffset(96, 30)
	self.ping.BackgroundTransparency = 1
	self.ping.Font = Enum.Font.GothamBlack
	self.ping.TextSize = 20
	self.ping.TextColor3 = Color3.fromRGB(244, 247, 232)
	self.ping.TextXAlignment = Enum.TextXAlignment.Right
	self.ping.Text = "-- ms"
	self.ping.Parent = connection

	self.stats = MatchStatsTable.new({
		parent = panel,
		width = WIDTH - 24,
		columns = COLUMNS,
		maxRows = rows,
		rowHeight = 26,
		position = UDim2.fromOffset(12, 108),
	})

	self.connections = {}
	table.insert(self.connections, UserInputService.InputBegan:Connect(function(input, processed)
		self:_input(input, processed, true)
	end))
	table.insert(self.connections, UserInputService.InputEnded:Connect(function(input)
		self:_input(input, false, false)
	end))
	table.insert(self.connections, UserInputService.WindowFocusReleased:Connect(function()
		table.clear(self.held)
		self:hide()
	end))
	self:_takeOverPlayerList()
	return self
end

-- Tab used to open Roblox's player list. This panel replaces it; the core GUI may not be ready yet, so retry.
function ScoreboardPanel:_takeOverPlayerList()
	task.spawn(function()
		for _ = 1, 10 do
			local ok = pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
			end)
			if ok then
				return
			end
			task.wait(1)
		end
	end)
end

function ScoreboardPanel:_input(input, processed, down)
	if input.KeyCode == nil or input.UserInputType == nil then
		return
	end
	-- A release always forgets its key, even if the binding changed while it was held (rebinding in Ajustes),
	-- so the panel can never be left open by a key that no longer belongs to it.
	if not down and self.held[input.KeyCode.Name] then
		self.held[input.KeyCode.Name] = nil
		if next(self.held) == nil then
			self:hide()
		end
		return
	end
	local bindings = self.options.bindings()
	if not ScoreboardPanel.matches(bindings, input.KeyCode.Name, input.UserInputType.Name) then
		return
	end
	if down then
		if processed or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		self.held[input.KeyCode.Name] = true
		self:show()
	else
		self.held[input.KeyCode.Name] = nil
		if next(self.held) == nil then
			self:hide()
		end
	end
end

function ScoreboardPanel:show()
	if self.visible or not self.options.canShow() then
		return
	end
	self.visible = true
	self.gui.Enabled = true
	self.sinceRefresh = REFRESH_SECONDS
	self:update(0)
end

function ScoreboardPanel:hide()
	if not self.visible then
		return
	end
	self.visible = false
	self.gui.Enabled = false
end

function ScoreboardPanel:_fit()
	local screen = self.gui.AbsoluteSize
	if screen.X > 0 and screen.Y > 0 then
		self.scale.Scale = math.min(1, (screen.X - 24) / WIDTH, (screen.Y - 24) / self.naturalHeight)
	end
end

function ScoreboardPanel:_drawConnection()
	local pingMs, summary = self.options.network()
	local info = ConnectionQuality.describe(pingMs, summary)
	local color = Color3.fromRGB(info.color[1], info.color[2], info.color[3])
	self.level.Text = info.label
	self.level.TextColor3 = color
	self.detail.Text = info.detail
	self.ping.Text = info.pingMs and (tostring(info.pingMs) .. " ms") or "-- ms"
	if self.signalLevel ~= info.level then
		self.signalLevel = info.level
		if self.signal then
			self.signal:Destroy()
		end
		local lit = ({ good = 3, unstable = 2, bad = 1 })[info.level] or 0
		self.signal = UiIcons.make(self.signalHost, "wifi", 34, color, lit)
		self.signal.Position = UDim2.fromScale(0.5, 0.5)
	end
	return info
end

-- Call every frame; it only redraws a couple of times a second while the panel is open. Returns whether it is open.
function ScoreboardPanel:update(dt)
	if not self.visible then
		return false
	end
	if not self.options.canShow() then
		self:hide()
		return false
	end
	self.sinceRefresh += dt
	if self.sinceRefresh < REFRESH_SECONDS then
		return true
	end
	self.sinceRefresh = 0
	self:_fit()
	self:_drawConnection()
	self.stats:render(self.options.players(), { theme = self.options.theme(), youUserId = self.options.userId })
	return true
end

function ScoreboardPanel:destroy()
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self.gui:Destroy()
end

return ScoreboardPanel
