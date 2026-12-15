-- Waiting room of a public room: eight seats split in two sides, the host marked, side switching, leaving
-- and (for the host) starting. It draws RoomBrowserModel:myRoom() and reports presses; the server decides.
--
-- options: parent, palette, onTeam(team), onStart(), onLeave(), onEnter()
local Kit = require(script.Parent:WaitForChild("RoomBrowserView")).Kit
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local create, round, outline, text, button = Kit.create, Kit.round, Kit.outline, Kit.text, Kit.button

local RoomWaitingView = {}
RoomWaitingView.__index = RoomWaitingView

local SIDES = {
	{ team = "red", title = "Rojo", x = 0.265, button = "SwitchRed" },
	{ team = "blue", title = "Azul", x = 0.735, button = "SwitchBlue" },
}
local SEATS = 4

local function buildSeat(column, index, color, palette)
	local seat = create("Frame", column, {
		Name = "Seat" .. index,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2 + (index - 1) * 0.215),
		Size = UDim2.fromScale(0.92, 0.19),
		BackgroundColor3 = palette.backdropBottom,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	round(seat, 10)
	local disc = create("Frame", seat, {
		Name = "Disc",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.035, 0.5),
		Size = UDim2.fromScale(0.14, 0.76),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 5,
	})
	create("UIAspectRatioConstraint", disc, { AspectRatio = 1 })
	round(disc, 100)
	local ring = outline(disc, palette.line, 0.7, 1.5)
	local mark = text(disc, "Mark", "", 0.5, 0.5, 0.7, 0.7, palette.text, 16)
	mark.ZIndex = 6
	local name = text(seat, "PlayerName", "Libre", 0.52, 0.5, 0.5, 0.56, palette.muted, 17,
		Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
	local tag = text(seat, "Tag", "", 0.88, 0.5, 0.2, 0.42, palette.text, 12)
	return { frame = seat, disc = disc, ring = ring, mark = mark, name = name, tag = tag }
end

function RoomWaitingView.new(options)
	assert(options and options.parent and options.palette, "parent and palette required")
	local palette = options.palette
	local self = setmetatable({ options = options, palette = palette, sides = {} }, RoomWaitingView)

	local panel = create("Frame", options.parent, {
		Name = "WaitingPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.9, 0.84),
		BackgroundColor3 = palette.panel,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	})
	round(panel, 16)
	outline(panel, palette.line, 0.55, 1.5)
	create("UISizeConstraint", panel, { MaxSize = Vector2.new(980, 640), MinSize = Vector2.new(320, 220) })
	self.panel = panel
	self.title = text(panel, "RoomTitle", "Sala", 0.5, 0.075, 0.9, 0.09, palette.text, 30)
	self.subtitle = text(panel, "RoomSubtitle", "", 0.5, 0.155, 0.9, 0.05, palette.muted, 15, Enum.Font.GothamMedium)

	for _, side in ipairs(SIDES) do
		local color = palette[side.team]
		local column = create("Frame", panel, {
			Name = side.team == "red" and "RedColumn" or "BlueColumn",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(side.x, 0.45),
			Size = UDim2.fromScale(0.44, 0.5),
			BackgroundTransparency = 1,
			ZIndex = 3,
		})
		local header = create("Frame", column, {
			Name = "Header",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.04),
			Size = UDim2.fromScale(0.92, 0.09),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			ZIndex = 4,
		})
		round(header, 8)
		local count = text(header, "Text", side.title, 0.5, 0.5, 0.9, 0.8, palette.text, 16)
		count.ZIndex = 5
		local seats = {}
		for index = 1, SEATS do
			seats[index] = buildSeat(column, index, color, palette)
		end
		local switch, setSwitch = button(panel, side.button, "Ir al " .. side.title, side.x, 0.755, 0.36, 0.085,
			palette, "quiet", 15)
		switch.Activated:Connect(function()
			if switch:GetAttribute("Enabled") and options.onTeam then
				options.onTeam(side.team)
			end
		end)
		self.sides[side.team] = { title = side.title, count = count, seats = seats, switch = switch, set = setSwitch }
	end

	self.message = text(panel, "Message", "", 0.5, 0.835, 0.9, 0.05, palette.muted, 14, Enum.Font.GothamMedium)
	local leave = button(panel, "LeaveButton", "Salir", 0.2, 0.93, 0.24, 0.095, palette, "quiet", 16)
	leave.Activated:Connect(function()
		if leave:GetAttribute("Enabled") and options.onLeave then
			options.onLeave()
		end
	end)
	local start, setStart = button(panel, "StartButton", "Empezar", 0.68, 0.93, 0.52, 0.095, palette, "primary", 18)
	start.Activated:Connect(function()
		if not start:GetAttribute("Enabled") then
			return
		end
		local callback = self.running and options.onEnter or options.onStart
		if callback then
			callback()
		end
	end)
	self.leave, self.start, self.setStart = leave, start, setStart
	return self
end

-- view: RoomBrowserModel:myRoom() or nil (hides the panel).
function RoomWaitingView:render(view, message)
	local shouldShow = view ~= nil
	if self.panel.Visible ~= shouldShow then
		self.panel.Visible = shouldShow
		UiFeedback.play(shouldShow and "panelOpen" or "panelClose")
	end
	if not view then
		return
	end
	Kit.fit(self.panel, self.panel.Parent, 0.9)
	local palette = self.palette
	self.running = not view.waiting
	self.title.Text = tostring(view.name or "Sala")
	local subtitle = { view.waiting and "En espera" or "Partida en curso" }
	if view.hostName then
		table.insert(subtitle, "Anfitrión: " .. view.hostName)
	end
	table.insert(subtitle, string.format("%d/%d jugadores", view.playerCount, view.maxPlayers))
	self.subtitle.Text = table.concat(subtitle, " · ")
	for team, side in pairs(self.sides) do
		local members = view.teams[team]
		side.count.Text = string.format("%s  %d/%d", side.title, #members, view.perTeam)
		for index, seat in ipairs(side.seats) do
			local member = members[index]
			seat.name.Text = member and member.name or "Libre"
			seat.name.TextColor3 = member and palette.text or palette.muted
			seat.disc.BackgroundTransparency = member and 0 or 0.8
			seat.mark.Text = member and member.isHost and "A" or ""
			seat.tag.Text = member and (member.isYou and "Tú" or member.isHost and "Anfitrión") or ""
			seat.ring.Transparency = member and member.isYou and 0 or 0.7
		end
		side.switch.Visible = view.waiting
		side.set(view.canSwitch[team])
	end
	if view.waiting then
		self.start.Text = view.isHost and "Empezar partida" or "Esperando al anfitrión"
		self.setStart(view.canStart)
	else
		self.start.Text = "Entrar a la cancha"
		self.setStart(view.canEnter)
	end
	self.leave:SetAttribute("Enabled", view.canLeave)
	-- The two sides are seats; the colours they wear on the pitch are voted when the match is played.
	local code = view.privateCode and ("Código " .. view.privateCode .. " · compártelo para invitar")
	self.message.Text = message or code or (view.waiting and "La mayoría decide los colores del partido." or "")
end

function RoomWaitingView:destroy()
	self.panel:Destroy()
end

return RoomWaitingView
