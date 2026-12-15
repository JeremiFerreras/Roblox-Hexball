-- Private rooms page (Phase 6): make one (friends only, password or both) or enter one with its code.
-- Presentation only: it reports what was typed and the server checks everything.
--
-- options: parent, palette, onCreate(friendsOnly, password), onJoin(code, password), onBack()
-- The page starts hidden.
local view = require(script.Parent:WaitForChild("RoomBrowserView"))
local UiFeedback = require(script.Parent:WaitForChild("UiFeedback"))
local Kit = view.Kit
local create, round, outline, text, button = Kit.create, Kit.round, Kit.outline, Kit.text, Kit.button

local PrivateRoomView = {}
PrivateRoomView.__index = PrivateRoomView

local HINT = "Al entrar, verás el código para invitar a tus amigos."

local function field(parent, name, placeholder, palette)
	local box = create("TextBox", parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = palette.backdropBottom,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		Text = "",
		PlaceholderText = placeholder,
		PlaceholderColor3 = palette.muted,
		TextColor3 = palette.text,
		Font = Enum.Font.GothamMedium,
		TextScaled = true,
		ZIndex = 4,
	})
	round(box, 10)
	outline(box, palette.line, 0.55, 1.2)
	create("UITextSizeConstraint", box, { MinTextSize = 10, MaxTextSize = 17 })
	return box
end

function PrivateRoomView.new(options)
	assert(options and options.parent and options.palette, "parent and palette required")
	local palette = options.palette
	local self = setmetatable({ options = options, friendsOnly = false }, PrivateRoomView)

	local page = create("Frame", options.parent, {
		Name = "PrivateRoomPage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
	})
	self.page = page
	local panel = create("Frame", page, {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = palette.panel,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	round(panel, 16)
	outline(panel, palette.line, 0.55, 1.5)
	create("UISizeConstraint", panel, { MaxSize = Vector2.new(980, 640), MinSize = Vector2.new(320, 220) })
	self.panel = panel
	text(panel, "Title", "Sala privada", 0.5, 0.075, 0.8, 0.09, palette.text, 30)

	self.createTitle = text(panel, "CreateTitle", "Crear", 0.5, 0.5, 0.4, 0.05, palette.muted, 16)
	self.friends = button(panel, "FriendsToggle", "Solo amigos: no", 0.5, 0.5, 0.4, 0.1, palette, "quiet", 16)
	self.newPassword = field(panel, "NewPassword", "Contraseña (opcional)", palette)
	self.createButton, self.setCreate = button(panel, "PrivateCreate", "Crear y entrar", 0.5, 0.5, 0.4, 0.1, palette,
		"primary", 18)
	self.joinTitle = text(panel, "JoinTitle", "Entrar con código", 0.5, 0.5, 0.4, 0.05, palette.muted, 16)
	self.code = field(panel, "JoinCode", "Código de 6 letras", palette)
	self.joinPassword = field(panel, "JoinPassword", "Contraseña (si tiene)", palette)
	self.joinButton, self.setJoin = button(panel, "PrivateJoin", "Entrar", 0.5, 0.5, 0.4, 0.1, palette, "primary", 18)
	self.message = text(panel, "PrivateMessage", HINT, 0.5, 0.835, 0.92, 0.055, palette.muted, 14,
		Enum.Font.GothamMedium)
	local back = button(panel, "PrivateBack", "Volver", 0.5, 0.93, 0.3, 0.095, palette, "quiet", 16)

	self.friends.Activated:Connect(function()
		self.friendsOnly = not self.friendsOnly
		self.friends.Text = "Solo amigos: " .. (self.friendsOnly and "sí" or "no")
	end)
	self.createButton.Activated:Connect(function()
		if self.createButton:GetAttribute("Enabled") and options.onCreate then
			options.onCreate(self.friendsOnly, self.newPassword.Text)
		end
	end)
	self.joinButton.Activated:Connect(function()
		if self.joinButton:GetAttribute("Enabled") and options.onJoin then
			options.onJoin(self.code.Text, self.joinPassword.Text)
		end
	end)
	back.Activated:Connect(function()
		if options.onBack then
			options.onBack()
		end
	end)
	return self
end

local function place(item, x, y, width, height)
	item.Position = UDim2.fromScale(x, y)
	item.Size = UDim2.fromScale(width, height)
end

-- Two columns when there is width for them, one under the other on a phone held upright.
function PrivateRoomView:_layout()
	view.fit(self.panel, self.page, 0.86)
	local size = self.page.AbsoluteSize
	local narrow = size ~= nil and size.X > 0 and size.X < 520
	if narrow then
		place(self.createTitle, 0.5, 0.165, 0.9, 0.04)
		place(self.friends, 0.5, 0.235, 0.84, 0.072)
		place(self.newPassword, 0.5, 0.32, 0.84, 0.072)
		place(self.createButton, 0.5, 0.405, 0.84, 0.072)
		place(self.joinTitle, 0.5, 0.495, 0.9, 0.04)
		place(self.code, 0.5, 0.565, 0.84, 0.072)
		place(self.joinPassword, 0.5, 0.65, 0.84, 0.072)
		place(self.joinButton, 0.5, 0.735, 0.84, 0.072)
	else
		place(self.createTitle, 0.265, 0.2, 0.43, 0.06)
		place(self.friends, 0.265, 0.34, 0.43, 0.11)
		place(self.newPassword, 0.265, 0.485, 0.43, 0.11)
		place(self.createButton, 0.265, 0.66, 0.43, 0.12)
		place(self.joinTitle, 0.735, 0.2, 0.43, 0.06)
		place(self.code, 0.735, 0.34, 0.43, 0.11)
		place(self.joinPassword, 0.735, 0.485, 0.43, 0.11)
		place(self.joinButton, 0.735, 0.66, 0.43, 0.12)
	end
end

-- Opens the "enter with a code" fields already filled with a listed room's code.
function PrivateRoomView:prefill(code)
	self.code.Text = type(code) == "string" and code or ""
	self.joinPassword.Text = ""
end

function PrivateRoomView:setVisible(visible)
	local shouldShow = visible == true
	if self.page.Visible ~= shouldShow then
		self.page.Visible = shouldShow
		UiFeedback.play(shouldShow and "panelOpen" or "panelClose")
	end
end

function PrivateRoomView:render(model)
	self:_layout()
	local idle = model.pending == nil
	self.setCreate(idle)
	self.setJoin(idle)
	self.message.Text = model.message or HINT
end

function PrivateRoomView:destroy()
	self.page:Destroy()
end

return PrivateRoomView
