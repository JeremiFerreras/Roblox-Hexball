-- The strip shown over the pitch while watching a match without a seat: what is being watched, whether
-- the picture is up to date, and the way out. It sends nothing to the match.
--
-- options: playerGui, palette, onStop()
local Kit = require(script.Parent:WaitForChild("RoomBrowserView")).Kit
local create, round, outline, text, button = Kit.create, Kit.round, Kit.outline, Kit.text, Kit.button

local SpectatorBar = {}
SpectatorBar.__index = SpectatorBar

function SpectatorBar.new(options)
	assert(options and options.playerGui and options.palette, "playerGui and palette required")
	local palette = options.palette
	local gui = create("ScreenGui", options.playerGui, {
		Name = "SimpleSoccerSpectator",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 25,
		Enabled = false,
	})
	local bar = create("Frame", gui, {
		Name = "SpectatorBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(0.94, 0, 0, 54),
		BackgroundColor3 = palette.panel,
		BorderSizePixel = 0,
	})
	round(bar, 12)
	outline(bar, palette.line, 0.55, 1.5)
	create("UISizeConstraint", bar, { MaxSize = Vector2.new(560, 54) })
	local title = text(bar, "WatchingTitle", "OBSERVANDO", 0.31, 0.33, 0.56, 0.4, palette.text, 17,
		Enum.Font.GothamBold, Enum.TextXAlignment.Left)
	local status = text(bar, "WatchingStatus", "", 0.31, 0.72, 0.56, 0.3, palette.muted, 13,
		Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
	local stop = button(bar, "StopWatching", "DEJAR DE MIRAR", 0.795, 0.5, 0.37, 0.78, palette, "primary", 15)
	stop.Activated:Connect(function()
		if gui.Enabled and options.onStop then
			options.onStop()
		end
	end)
	return setmetatable({ gui = gui, title = title, status = status }, SpectatorBar)
end

function SpectatorBar:show(name)
	self.title.Text = "OBSERVANDO · " .. string.upper(name or "SALA")
	self.stale = nil
	self:setStale(true)
	self.gui.Enabled = true
end

function SpectatorBar:setStale(stale)
	if stale ~= self.stale then
		self.stale = stale
		self.status.Text = stale and "SINCRONIZANDO..." or "EN VIVO · SIN CONTROLES"
	end
end

function SpectatorBar:hide()
	self.gui.Enabled = false
end

return SpectatorBar
