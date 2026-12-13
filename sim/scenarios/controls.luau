-- Issues #8 and #9: the hold-to-open Tab panel, and rebinding keys from Configuración.
local Scenario = { title = "Controles configurables y panel de Tab" }

function Scenario.run(sim)
	local a = sim:addPlayer("Ana")
	local b = sim:addPlayer("Beto")
	sim:join(a, "red", "play")
	sim:join(b, "blue", "play")
	a.bot, b.bot = true, true
	sim:run(8)
	local uis = a.service("UserInputService")
	local function key(name, down)
		sim:fireOn(uis, down and "InputBegan" or "InputEnded",
			{ KeyCode = sim.enum.KeyCode[name], UserInputType = sim.enum.UserInputType.Keyboard }, false)
	end

	-- Tab (default): opens while held, closes on release.
	local board = sim:findGui(a, "SimpleSoccerScoreboard")
	sim:check("scoreboard: the panel exists and starts closed", board ~= nil and board.Enabled == false)
	key("Tab", true)
	sim:run(0.8)
	board = sim:findGui(a, "SimpleSoccerScoreboard")
	sim:check("scoreboard: holding Tab opens it", board ~= nil and board.Enabled == true)
	local level = board and board:FindFirstChild("Level", true)
	sim:check("scoreboard: it names the connection quality", level ~= nil and level.Text ~= "", level and level.Text or "missing")
	sim:screenshot(a, "01-tab")
	key("Tab", false)
	sim:run(0.2)
	sim:check("scoreboard: releasing Tab closes it", board.Enabled == false)

	-- Rebind the scoreboard key to G from the settings window.
	sim:tap(a, "SettingsGear")
	sim:run(1)
	local settings = sim:findGui(a, "SimpleSoccerSettings")
	sim:check("controls: the settings window opens in a match", settings ~= nil and settings.Enabled)
	local header = settings and settings:FindFirstChild("Section_Controles", true)
	local headerButton = header and header:FindFirstChild("Header")
	if headerButton then sim:tap(a, headerButton) end
	sim:run(0.6)
	-- The simulator does not scroll, so hide the sections above to bring the key rows into view.
	local scroll = settings and settings:FindFirstChild("Sections", true)
	local function reveal(rowName)
		if scroll then
			for _, child in ipairs(scroll:GetChildren()) do
				if child:IsA("GuiObject") and child ~= header then child.Visible = false end
			end
			sim:run(0.1)
		end
		return settings:FindFirstChild(rowName, true)
	end
	local row = reveal("Control_keyboard_scoreboard")
	local button = row and row:FindFirstChild("KeyButton")
	sim:check("controls: the keyboard list has a scoreboard key", button ~= nil and button.Text == "TAB",
		button and button.Text or "missing")
	sim:screenshot(a, "02-controles")
	if button then sim:tap(a, button) end
	sim:run(0.2)
	sim:check("controls: clicking waits for a key", button ~= nil and button.Text == "Pulsa una tecla...")
	key("G", true)
	key("G", false)
	sim:run(0.2)
	sim:check("scoreboard: the key that was just assigned does not open the panel by itself", board.Enabled == false)
	sim:check("controls: the next key is assigned", button ~= nil and button.Text == "G", button and button.Text or "")
	local shopRow = reveal("Control_keyboard_kick")
	local kickButton = shopRow and shopRow:FindFirstChild("KeyButton")
	if kickButton then sim:tap(a, kickButton) end
	key("G", true)
	key("G", false)
	sim:run(0.2)
	sim:check("controls: a key already in use swaps with its owner",
		kickButton ~= nil and kickButton.Text == "G" and button.Text == "X", kickButton and (kickButton.Text .. "/" .. button.Text) or "")
	sim:tap(a, "CloseButton")
	sim:run(0.5)
	key("Tab", true)
	sim:run(0.7)
	sim:check("controls: the old key no longer opens the panel", board.Enabled == false)
	key("Tab", false)
	key("X", true)
	sim:run(0.7)
	sim:check("controls: the new key opens the panel", board.Enabled == true)
	key("X", false)
	sim:run(0.2)

	-- Aim arc: absent while the ball is far, present once the bots bring the ball near the local disc.
	local function arcVisible()
		local line = sim:findGui(a, "AimArc1")
		return line ~= nil and line.Visible == true
	end
	sim:run(1)
	sim:check("scoreboard: it is closed again once the key is released", board.Enabled == false)
	local seen = false
	for _ = 1, 120 do
		sim:run(0.5)
		if arcVisible() then
			seen = true
			sim:screenshot(a, "03-arco")
			break
		end
	end
	sim:check("aim arc: it shows up when the ball gets within kick reach", seen)
end

return Scenario
