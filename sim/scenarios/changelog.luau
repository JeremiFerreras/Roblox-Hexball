-- Novedades: the notepad button in the settings header opens the changelog window.
local Types = require("../runtime/datatypes")
local Vector2 = Types.Vector2

local Scenario = { title = "Novedades: bloc de notas en Configuración" }

local function ready(sim, client)
	return sim:waitUntil(20, function()
		return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
	end)
end

local function check(sim, client, prefix)
	-- Settings, then the notepad that lives in its header strip (not inside a collapsible section).
	sim:check(prefix .. "settings dialog is not built at startup", sim:findGui(client, "SimpleSoccerSettings") == nil)
	sim:check(prefix .. "the changelog is not built until asked for", sim:findGui(client, "SimpleSoccerChangelog") == nil)
	sim:tap(client, "SettingsButton")
	sim:run(1)
	local settings = sim:findGui(client, "SimpleSoccerSettings")
	sim:check(prefix .. "settings opens", settings ~= nil and settings.Enabled)
	local button = settings and settings:FindFirstChild("ChangelogButton", true)
	sim:check(prefix .. "the notepad button exists", button ~= nil)
	sim:check(prefix .. "the notepad sits in the header strip, next to the close button",
		button ~= nil and button.Parent ~= nil and button.Parent.Name == "Header"
			and button.Parent:FindFirstChild("CloseButton") ~= nil)
	sim:check(prefix .. "the notepad is drawn (no image, no emoji)",
		button ~= nil and button:FindFirstChild("Icon_notepad") ~= nil)
	sim:check(prefix .. "the notepad has a touch-friendly size",
		button ~= nil and button.AbsoluteSize.X >= 30 and button.AbsoluteSize.Y >= 30,
		button and tostring(button.AbsoluteSize) or "missing")
	sim:screenshot(client, prefix .. "01-ajustes-con-bloc")

	sim:tap(client, "ChangelogButton")
	sim:run(1)
	local gui = sim:findGui(client, "SimpleSoccerChangelog")
	sim:check(prefix .. "tapping the notepad opens the changelog window", gui ~= nil and gui.Enabled)
	sim:check(prefix .. "it opens above the settings window", gui ~= nil and settings ~= nil and gui.DisplayOrder > settings.DisplayOrder)
	local list = gui and gui:FindFirstChild("Releases", true)
	local releases = 0
	if list then
		for _, child in ipairs(list:GetChildren()) do
			if string.sub(child.Name, 1, 8) == "Release_" then
				releases += 1
			end
		end
	end
	sim:check(prefix .. "every version has a card", releases >= 25, tostring(releases))
	local data = sim.server.require(sim.server.service("ReplicatedStorage"):WaitForChild("SimpleSoccerGame"):WaitForChild("ChangelogData"))
	sim:check(prefix .. "the newest card is the current version",
		list ~= nil and list:FindFirstChild("Release_" .. data.current) ~= nil, data.current)
	local newest = list and list:FindFirstChild("Release_" .. data.current)
	sim:check(prefix .. "the newest version starts open, with its bullet points",
		newest ~= nil and newest:FindFirstChild("Body") ~= nil and newest.Body.Visible and newest.Body:FindFirstChild("Item", true) ~= nil)
	local oldest = list and list:FindFirstChild("Release_0.1.0")
	sim:check(prefix .. "older versions start folded and are built only when opened",
		oldest ~= nil and oldest.Body.Visible == false and oldest.Body:FindFirstChild("Item", true) == nil)
	sim:check(prefix .. "no card is wider than the list",
		newest ~= nil and list ~= nil and newest.AbsoluteSize.X <= list.AbsoluteSize.X)
	sim:screenshot(client, prefix .. "02-novedades")

	if oldest then
		-- Scroll so the oldest card's header is at the top of the list.
		list.CanvasPosition = Vector2.new(0, oldest.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y - 8)
		sim:run(0.2)
		sim:tap(client, oldest:FindFirstChild("Header"))
		sim:run(0.5)
		sim:check(prefix .. "opening an old version shows its text",
			oldest.Body.Visible and oldest.Body:FindFirstChild("Item", true) ~= nil)
		sim:screenshot(client, prefix .. "03-version-vieja")
		list.CanvasPosition = Vector2.new(0, 0)
	end

	-- Closing: the X of the changelog leaves settings open.
	local closeButtons = {}
	for _, item in ipairs(gui:GetDescendants()) do
		if item.Name == "CloseButton" then
			table.insert(closeButtons, item)
		end
	end
	sim:tap(client, closeButtons[1])
	sim:run(0.8)
	sim:check(prefix .. "its X closes only the changelog", gui.Enabled == false and settings.Enabled == true)
	sim:tap(client, "ChangelogButton")
	sim:run(0.6)
	sim:check(prefix .. "the notepad opens it again", gui.Enabled == true)
	-- While the changelog is open it covers settings: its X is not reachable underneath.
	local covered = sim:reachable(client, settings:FindFirstChild("CloseButton", true))
	sim:check(prefix .. "settings cannot be pressed through the open changelog", covered == false)
	sim:tap(client, closeButtons[1])
	sim:run(0.8)
	sim:tap(client, settings:FindFirstChild("CloseButton", true))
	sim:run(0.8)
	sim:check(prefix .. "settings closes afterwards", settings.Enabled == false)
end

function Scenario.run(sim)
	local ana = sim:addPlayer("Ana")
	sim:check("flow: the menu appears", ready(sim, ana))
	sim:run(1)
	check(sim, ana, "desktop: ")

	-- A phone held sideways (the game is landscape-only there): short and wide, with a top inset.
	local phone = sim:addPlayer("Movil", { viewport = { 844, 390 }, touch = true, inset = 58 })
	sim:check("flow: the phone menu appears", ready(sim, phone))
	sim:run(1)
	check(sim, phone, "phone: ")
	local gui = sim:findGui(phone, "SimpleSoccerChangelog")
	local window = gui and gui:FindFirstChild("Window")
	sim:check("phone: the window fits the screen",
		window ~= nil and window.AbsoluteSize.X <= 844 and window.AbsoluteSize.Y <= 390,
		window and tostring(window.AbsoluteSize) or "missing")
end

return Scenario
