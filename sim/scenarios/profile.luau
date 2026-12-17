-- Player profiles: the PERFIL button, selecting another disc twice, the maps and "Me gusta".
local Scenario = { title = "Perfil de jugador: propio, de otro, mapas y Me gusta" }

-- A short match, so the scenario can also check what a finished one leaves in the profile.
function Scenario.options(bundle)
	local key = "ReplicatedStorage/HaxballLab/StadiumReference2D/init.luau"
	local source = assert(bundle.sources[key], "StadiumReference2D source not found")
	for name, value in pairs({ timeLimitSeconds = 90, overtimeSeconds = 5, mercyLead = 5, restartSeconds = 6 }) do
		local replaced
		source, replaced = string.gsub(source, name .. " = %d+", name .. " = " .. value)
		assert(replaced == 1, "profile: Profile.MatchRules." .. name .. " not found")
	end
	bundle.sources[key] = source
	return {}
end

local function count(root, name)
	local total = 0
	for _, item in ipairs(root:GetDescendants()) do
		if item.Name == name then
			total += 1
		end
	end
	return total
end

local function ready(sim, client)
	return sim:waitUntil(20, function()
		return client.menu ~= nil and sim:findGui(client, "SimpleSoccerBoot") == nil
	end)
end

local function texts(root, name)
	local found = root and root:FindFirstChild(name, true)
	return found and found.Text or ""
end

function Scenario.run(sim)
	local ana = sim:addPlayer("Ana")
	local beto = sim:addPlayer("Beto")
	sim:check("flow: both menus appear", ready(sim, ana) and ready(sim, beto))
	sim:run(2)
	sim:screenshot(ana, "01-lobby-con-boton")

	sim:check("ui: PERFIL is on the home page", sim:tap(ana, "ProfileButton"))
	sim:run(1.5)
	local gui = sim:findGui(ana, "SimpleSoccerProfile")
	sim:check("ui: the own profile opens", gui ~= nil and gui.Enabled)
	sim:check("ui: identity and country are shown",
		texts(gui, "DisplayName") == "Ana" and texts(gui, "UserName") == "@Ana" and texts(gui, "Country") == "República Dominicana",
		texts(gui, "DisplayName") .. " / " .. texts(gui, "Country"))
	sim:check("ui: the owner sees the like total", texts(gui, "LikeButton") == "0 Me gusta", texts(gui, "LikeButton"))
	local function visible(name)
		local item = gui:FindFirstChild(name, true)
		while item and item ~= gui do
			if not item.Visible then
				return false
			end
			item = item.Parent
		end
		return item ~= nil
	end
	sim:check("ui: the picture stands in while there is no 3D avatar", visible("Portrait"))
	sim:screenshot(ana, "02-perfil-propio")

	-- The avatar arrives: it goes on stage and makes a gesture.
	sim:publishAvatar(ana, ana.userId)
	sim:run(0.5)
	local stage = gui:FindFirstChild("AvatarStage", true)
	local avatar = stage and stage:FindFirstChild("Avatar", true)
	sim:check("3d: the avatar is on stage", avatar ~= nil and not visible("Portrait"))
	if not avatar then
		return
	end
	local first = stage:GetAttribute("Gesture")
	sim:check("3d: it opens with a gesture", first ~= nil, tostring(first))
	local foot, head, hat = avatar:FindFirstChild("LeftFoot"), avatar:FindFirstChild("Head"), avatar:FindFirstChild("Handle")
	sim:run(6)
	sim:check("3d: the gesture ends", stage:GetAttribute("Gesture") == nil)
	sim:check("3d: it stands on the grass", math.abs(foot.CFrame.Position.Y - foot.Size.Y / 2) < 0.1, tostring(foot.CFrame.Position))
	local apart = hat.CFrame.Position - head.CFrame.Position
	sim:check("3d: the hat stays on the head", apart.Magnitude > 0.6 and apart.Magnitude < 0.9, tostring(apart.Magnitude))
	sim:check("3d: a tap asks for another gesture", sim:tap(ana, "StageDrag"))
	sim:run(0.3)
	local second = stage:GetAttribute("Gesture")
	sim:check("3d: a different one", second ~= nil and second ~= first, tostring(second))
	sim:check("ui: the hexagon shares the attributes page", visible("Hexagon") and visible("StatsPage"))
	local block = gui:FindFirstChild("Stat", true)
	sim:check("ui: tapping a category", sim:tap(ana, "StatHit"))
	sim:run(0.5)
	sim:check("ui: the category grows", block:FindFirstChildOfClass("UIScale").Scale > 1.05)
	sim:screenshot(ana, "02a-categoria-ampliada")
	sim:check("ui: the maps tab opens", sim:tap(ana, "MapsTab"))
	sim:run(0.8)
	sim:screenshot(ana, "02b-mapas")
	sim:tap(ana, "CloseButton")
	sim:run(0.5)
	sim:check("ui: it closes", gui.Enabled == false)
	sim:check("3d: closing removes the stage", gui:FindFirstChild("AvatarStage", true) == nil)

	-- Beto's disc: one tap highlights, the second opens.
	local view = sim:findGui(ana, "LobbyRoomView")
	local function otherDisc()
		for slot = 1, 8 do
			local hit = view:FindFirstChild("DiscHit_" .. slot, true)
			if hit and hit.Visible then
				return hit
			end
		end
	end
	local hit = otherDisc()
	sim:check("ui: the other disc can be selected", hit ~= nil)
	if not hit then
		return
	end
	sim:check("ui: first tap", sim:tap(ana, hit))
	sim:run(0.5)
	local highlight = view:FindFirstChild("DiscSelection", true)
	sim:check("ui: first tap only highlights", highlight.Visible and gui.Enabled == false)
	sim:screenshot(ana, "03-disco-seleccionado")
	sim:tap(ana, hit)
	sim:run(1.5)
	sim:check("ui: second tap opens that profile", gui.Enabled and texts(gui, "DisplayName") == "Beto", texts(gui, "DisplayName"))
	sim:tap(ana, "LikeButton")
	sim:run(1)
	sim:check("ui: the like is taken", texts(gui, "LikeButton") == "Te gusta", texts(gui, "LikeButton"))
	sim:tap(ana, "MapsTab")
	sim:run(0.5)
	sim:tap(ana, "GoalTab")
	sim:run(0.3)
	sim:check("ui: the goal map can be chosen", texts(gui, "MapNote") == "Todavía sin goles.", texts(gui, "MapNote"))
	sim:screenshot(ana, "04-perfil-de-otro")

	-- A phone held sideways.
	local phone = sim:addPlayer("Movil", { viewport = { 844, 390 }, touch = true, inset = 58 })
	sim:check("flow: the phone menu appears", ready(sim, phone))
	sim:run(2)
	sim:screenshot(phone, "05-movil-lobby")
	sim:check("ui: PERFIL can be pressed on a phone", sim:tap(phone, "ProfileButton"))
	sim:run(1.5)
	local mobile = sim:findGui(phone, "SimpleSoccerProfile")
	sim:check("ui: the phone profile opens", mobile ~= nil and mobile.Enabled)
	sim:screenshot(phone, "06-movil-perfil")
	sim:tap(phone, "CloseButton")
	sim:tap(ana, "CloseButton")
	sim:run(0.5)

	-- A real match: Ana plays it to the end and then looks at her profile again.
	sim:join(ana, "red", "play")
	sim:join(beto, "blue", "play")
	-- One goal by Ana, set up in front of the empty net, so the goal map has something to show.
	sim:check("flow: the match is on", sim:waitUntil(30, function()
		return sim.match.match.phase == "playing"
	end))
	local state = sim.match.state
	local function place(disc, x, y)
		disc.x, disc.y, disc.vx, disc.vy = x, y, 0, 0
	end
	local shooter
	for _, disc in ipairs(state.players) do
		if disc.ownerUserId == ana.userId then
			shooter = disc
		end
	end
	place(shooter, -40, 0)
	place(state.ball, 0, 0)
	sim:keyboardDrive(ana, 1, 0, false)
	sim:run(1)
	sim:keyboardDrive(ana, 0, 0, false)
	sim:run(1)
	place(shooter, 250, 0)
	place(state.ball, 250 + shooter.radius + state.ball.radius + 1, 0)
	for _, disc in ipairs(state.players) do
		if disc ~= shooter and disc.enabled ~= false then
			place(disc, -200, 150)
		end
	end
	sim:run(0.3)
	sim:keyboardDrive(ana, 0, 0, true)
	sim:run(0.2)
	sim:keyboardDrive(ana, 0, 0, false)
	sim:check("flow: Ana scores", sim:waitUntil(4, function()
		return sim.stats.goals > 0
	end))
	ana.bot, beto.bot = true, true
	local finished = sim:waitUntil(200, function()
		return sim.stats.finished > 0
	end)
	sim:check("flow: the match finishes", finished)
	ana.bot, beto.bot = false, false
	local back = sim:waitUntil(30, function()
		return ana.menu ~= nil and sim.system.record(ana.menu.gui).destroyed ~= true
	end)
	sim:check("flow: back to the lobby", back)
	sim:run(3)
	sim:check("ui: PERFIL works in the new menu", sim:tap(ana, "ProfileButton"))
	sim:run(1.5)
	gui = sim:findGui(ana, "SimpleSoccerProfile")
	sim:run(1.5)
	sim:check("data: the match was rated", texts(gui, "TotalMatches") == "1", texts(gui, "TotalMatches"))
	sim:check("data: the totals show goals and assists", texts(gui, "TotalGoals") ~= "" and texts(gui, "TotalAssists") ~= "",
		texts(gui, "TotalGoals") .. "/" .. texts(gui, "TotalAssists"))
	local changes = 0
	for _, item in ipairs(gui:GetDescendants()) do
		if (item.Name == "Change" or item.Name == "SubChange") and item.Text ~= "" then
			changes += 1
		end
	end
	sim:check("data: the last match's changes are shown", changes > 0, tostring(changes))
	sim:screenshot(ana, "07a-atributos-tras-partido")
	sim:tap(ana, "MapsTab")
	sim:run(0.5)
	local cells = count(gui, "Zone")
	sim:check("data: the activity map has zones", cells > 0, tostring(cells))
	sim:screenshot(ana, "07-perfil-tras-partido")
	sim:tap(ana, "GoalTab")
	sim:run(0.3)
	sim:check("data: Ana's goal is on the goal map", count(gui, "Zone") > 5, tostring(count(gui, "Zone")))
	sim:screenshot(ana, "08-mapa-de-goles")
end

return Scenario
