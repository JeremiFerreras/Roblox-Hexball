-- Headless smoke test for LobbyView with a fake UI adapter (no Roblox Studio).
--   luau tests/luau/run-lobby-view-tests.luau            run the checks
--   luau tests/luau/run-lobby-view-tests.luau -a dump    also print the node tree as JSON (for a PNG preview)
local LobbyWorld = require("../../src/ReplicatedStorage/HaxballLab/LobbyWorld")
local LobbyView = require("../../src/ReplicatedStorage/HaxballLab/LobbyView")
local ROOM_W, ROOM_H = LobbyWorld.Room.halfWidth * 2, LobbyWorld.Room.halfHeight * 2

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local function fakeNode(className)
	local node = { ClassName = className, Children = {} }
	setmetatable(node, {
		__newindex = function(target, key, value)
			if (key == "BackgroundColor3" or key == "TextColor3" or key == "Color") and value == nil then
				error(key .. " cannot be nil")
			end
			rawset(target, key, value)
			if key == "Parent" and type(value) == "table" and value.Children then
				table.insert(value.Children, target)
			end
		end,
	})
	node.Destroy = function(self)
		self.Destroyed = true
	end
	return node
end
local fakeUI = {
	new = fakeNode,
	color = function(r, g, b)
		return { R = r, G = g, B = b }
	end,
	offset = function(x, y)
		return { X = x, Y = y }
	end,
	scale = function(x, y)
		return { ScaleX = x, ScaleY = y }
	end,
	vector = function(x, y)
		return { X = x, Y = y }
	end,
	udim = function(scale, offset)
		return { Scale = scale, Offset = offset }
	end,
	circleCorner = { Scale = 1, Offset = 0 },
	strokeBorder = "Border",
	boldFont = "GothamBold",
	siblingZIndex = "Sibling",
}

local function walk(node, visit)
	visit(node)
	for _, child in ipairs(node.Children) do
		walk(child, visit)
	end
end
local function find(node, name)
	local found
	walk(node, function(n)
		if n.Name == name then
			found = found or n
		end
	end)
	return found
end
local function count(node, predicate)
	local n = 0
	walk(node, function(item)
		if predicate(item) then
			n += 1
		end
	end)
	return n
end

local host = fakeNode("Frame")
local view = LobbyView.new(host, { ui = fakeUI, LobbyWorld = LobbyWorld, nameOf = function(id) return "Jug" .. id end,
	avatarOf = function(id) return "avatar:" .. id end })
local root = view.container

-- Structure -----------------------------------------------------------------------------------------------
check("the view mounts one container in the host", #host.Children == 1 and root.Name == "LobbyRoomView")
check("the container keeps the room aspect so circles stay round",
	count(root, function(n) return n.ClassName == "UIAspectRatioConstraint" and n.AspectRatio == ROOM_W / ROOM_H end) == 1)
check("floor, header band, court and both goals exist",
	find(root, "LobbyFloor") and find(root, "HeaderBand") and find(root, "PracticeCourt")
		and find(root, "GoalL") and find(root, "GoalR"))
check("the room is labelled", find(root, "RoomTitle").Text == "SALA DE ESPERA")
check("eight player tokens are prepared", #view.players == 8 and find(root, "Player8") ~= nil)
check("no party decoration is left",
	count(root, function(n) return string.find(n.Name or "", "Pennant", 1, true) or string.find(n.Name or "", "Confetti", 1, true)
		or string.find(n.Name or "", "Rug", 1, true) or string.find(n.Name or "", "Cone", 1, true) or string.find(n.Name or "", "Plant", 1, true) end) == 0)

-- Colours: wooden floor, green court --------------------------------------------------------------------------
local floor, court = find(root, "LobbyFloor").BackgroundColor3, find(root, "PracticeCourt").BackgroundColor3
check("the floor is wood, clearly not green", floor.R > floor.G and floor.G > floor.B and floor.R - floor.B > 60)
check("the practice court is green", court.G > court.R + 20 and court.G > court.B + 20)
-- Share of the room's area painted green, counting only the top-most layer of scenery (boards are
-- drawn over the floor, so stripes/lines are measured as what they are: part of the court).
local greenArea = 0
for _, node in ipairs(view.room.Children) do
	local c, size = node.BackgroundColor3, node.Size
	if c and size and size.ScaleX and (node.BackgroundTransparency or 0) < 0.5 and node.Name ~= "PracticeCourt"
		and string.find(node.Name, "Stripe", 1, true) == nil and node.Visible ~= false
		and c.G > c.R + 12 and c.G > c.B + 12 and node.ClassName == "Frame" and node.AnchorPoint.X == 0 then
		greenArea += size.ScaleX * size.ScaleY
	end
end
local courtSize = find(root, "PracticeCourt").Size
check("green is only the court, a small part of the room",
	courtSize.ScaleX * courtSize.ScaleY < 0.2 and greenArea < 0.02)

-- Proportions: the court is the match pitch, smaller -------------------------------------------------------------
local cs = find(root, "PracticeCourt").Size
local courtRatio = (cs.ScaleX * ROOM_W) / (cs.ScaleY * ROOM_H)
check("the drawn court keeps the match pitch proportions", math.abs(courtRatio - 740 / 340) < 0.08)
check("the court is smaller than half the room width", cs.ScaleX < 0.5)

-- Team plates ------------------------------------------------------------------------------------------------------
local redPlate, bluePlate = find(root, "RedLobbyPlate"), find(root, "BlueLobbyPlate")
check("both team plates exist on the floor", redPlate ~= nil and bluePlate ~= nil)
check("the plates sit at the top centre, one on each side of the middle",
	redPlate.Position.ScaleX < 0.5 and bluePlate.Position.ScaleX > 0.5 and redPlate.Position.ScaleY < 0.5
		and math.abs((redPlate.Position.ScaleX + redPlate.Size.ScaleX) - (1 - bluePlate.Position.ScaleX)) < 1e-6)
check("the plates have the same size", redPlate.Size.ScaleX == bluePlate.Size.ScaleX and redPlate.Size.ScaleY == bluePlate.Size.ScaleY)
check("the plates are not drawn over the practice court",
	redPlate.Position.ScaleY + redPlate.Size.ScaleY < find(root, "PracticeCourt").Position.ScaleY
		or redPlate.Position.ScaleX + redPlate.Size.ScaleX < find(root, "PracticeCourt").Position.ScaleX)
check("a plate says what to do", find(redPlate, "PlateHint").Text == "PISA PARA UNIRTE" and find(redPlate, "PlateCount").Text == "0 / 4")
view:setPlates({
	red = { name = "NEGRO", color = fakeUI.color(20, 20, 20), ink = fakeUI.color(240, 240, 240), text = "2 / 4", hint = "PISA PARA UNIRTE" },
	blue = { name = "BLANCO", color = fakeUI.color(240, 240, 240), ink = fakeUI.color(20, 20, 20), text = "4 / 4", hint = "LLENO", enabled = false },
})
check("plates take the team theme and counts",
	find(redPlate, "PlateName").Text == "NEGRO" and redPlate.BackgroundColor3.R == 20 and find(redPlate, "PlateCount").Text == "2 / 4"
		and find(bluePlate, "PlateName").Text == "BLANCO")
check("a full plate looks disabled", bluePlate.BackgroundTransparency > 0.2 and find(bluePlate, "PlateHint").Text == "LLENO")

-- Rendering -------------------------------------------------------------------------------------------------------
local function frameWith(ownerSlots, ball, goal)
	local players = {}
	for slot = 1, 8 do
		if ownerSlots[slot] then
			local spawn = LobbyWorld.Spawns[slot]
			players[slot] = { x = spawn.x, y = spawn.y, ownerUserId = 1000 + slot, kickHeld = slot == 2 }
		end
	end
	return { players = players, ball = ball or { x = LobbyWorld.Court.centerX, y = LobbyWorld.Court.centerY }, lastGoal = goal }
end

view:setLocalSlot(1)
view:render(frameWith({ [1] = true, [2] = true, [5] = true }), 0)
check("occupied slots are shown, empty ones hidden",
	view.players[1].body.Visible and view.players[2].body.Visible and view.players[5].body.Visible
		and not view.players[3].body.Visible and not view.players[8].tag.Visible)
check("each token shows its owner's avatar and name",
	view.players[2].avatar.Image == "avatar:1002" and view.players[5].name.Text == "Jug1005")
check("discs keep the match design: dark rim, avatar and slot number",
	view.players[2].stroke.Color.R == 5 and view.players[2].stroke.Thickness == 2.4
		and find(view.players[3].body, "Number").Text == "03" and view.players[2].avatar.Size.ScaleX == 0.66)
check("the local player is told apart by a light rim", view.players[1].stroke.Color.G > 200 and view.players[2].stroke.Color.G < 20)
check("a held kick shows the kick ring", view.players[2].kickRing.Visible and not view.players[1].kickRing.Visible)

local p1 = view.players[1].body
local spawn1 = LobbyWorld.Spawns[1]
check("world coordinates map into the container (centre = 0.5, y up)",
	math.abs(p1.Position.ScaleX - (spawn1.x + LobbyWorld.Room.halfWidth) / ROOM_W) < 1e-9 and math.abs(p1.Position.ScaleY - (LobbyWorld.Room.halfHeight - spawn1.y) / ROOM_H) < 1e-9)
check("tokens are round: the same size in both axes once the aspect is applied",
	math.abs(p1.Size.ScaleX * ROOM_W - p1.Size.ScaleY * ROOM_H) < 1e-9)
check("discs have the match's size", math.abs(p1.Size.ScaleX * ROOM_W - 30) < 1e-9)
local ballFrame = find(root, "Ball")
check("the ball is drawn on the court centre",
	math.abs(ballFrame.Position.ScaleX - (LobbyWorld.Court.centerX + LobbyWorld.Room.halfWidth) / ROOM_W) < 1e-9)
check("the ball keeps the match look: white with a dark rim",
	ballFrame.BackgroundColor3.R == 255 and find(ballFrame, "UIStroke") == nil and count(ballFrame, function(n) return n.ClassName == "UIStroke" and n.Color.R == 5 end) == 1)
view:render(frameWith({ [1] = true }), 0.032)
check("a player who leaves disappears", not view.players[2].body.Visible and view.players[1].body.Visible)

-- Goal feedback: only the scoring net tints ------------------------------------------------------------------------
local goalView = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld })
goalView:render(frameWith({ [1] = true }, nil, { team = "red", tick = 50 }), 0)
check("a goal that happened before joining is not replayed", goalView.nets.red.BackgroundTransparency == 0.72)
goalView:render(frameWith({ [1] = true }, nil, { team = "blue", tick = 900 }), 0.016)
check("a new goal tints the scoring net", goalView.nets.blue.BackgroundTransparency < 0.5 and goalView.nets.red.BackgroundTransparency == 0.72)
local clock = 0.016
for _ = 1, 30 do
	clock += 0.1
	goalView:render(frameWith({ [1] = true }, nil, { team = "blue", tick = 900 }), clock)
end
check("the tint ends by itself", goalView.nets.blue.BackgroundTransparency == 0.72)

-- Cost: the whole scene stays small enough for a menu panel ---------------------------------------------------------------
local nodes = count(root, function() return true end)
check("scene instance count stays modest (" .. nodes .. ")", nodes < 300)
view:destroy()
check("destroy removes the container", view.container == nil and root.Destroyed == true)


-- Shop cosmetics and the following camera -------------------------------------------------------------------------
local Art = require("../../src/ReplicatedStorage/HaxballLab/CosmeticArt")
local worn = { [1002] = "crown" }
local cosmeticView = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld, CosmeticArt = Art,
	cosmeticOf = function(id) return worn[id] end })
cosmeticView:setLocalSlot(1)
cosmeticView:render(frameWith({ [1] = true, [2] = true }), 0)
local function partsOn(token)
	return count(token.cosmetic, function(n) return n.Name == "CosmeticPart" and not n.Destroyed end)
end
check("a player wearing a cosmetic is drawn with it", partsOn(cosmeticView.players[2]) == Art.frameCount("crown"))
check("players without one stay plain", partsOn(cosmeticView.players[1]) == 0)
worn[1002] = nil
cosmeticView:render(frameWith({ [1] = true, [2] = true }), 0.016)
check("a removed cosmetic disappears", partsOn(cosmeticView.players[2]) == 0)

check("the room is drawn larger than the viewport so the view can move", cosmeticView.room.Size.ScaleX == LobbyView.ZOOM and LobbyView.ZOOM > 1)
local function edgeFrame(x, y)
	return { players = { [1] = { x = x, y = y, ownerUserId = 1001 } }, ball = { x = 0, y = 0 } }
end
local cam = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld })
cam:setLocalSlot(1)
cam:render(edgeFrame(0, 0), 0)
local centred = { x = cam.room.Position.ScaleX, y = cam.room.Position.ScaleY }
for step = 1, 120 do
	cam:render(edgeFrame(LobbyWorld.Walk.minX, LobbyWorld.Walk.maxY), step / 30)
end
check("the camera follows the player towards a corner", cam.room.Position.ScaleX > centred.x and cam.room.Position.ScaleY > centred.y)
local zoom = LobbyView.ZOOM
check("the camera never shows past the room edge",
	cam.room.Position.ScaleX <= 1e-9 and cam.room.Position.ScaleX >= 1 - zoom - 1e-9
		and cam.room.Position.ScaleY <= 1e-9 and cam.room.Position.ScaleY >= 1 - zoom - 1e-9)
for step = 1, 120 do
	cam:render(edgeFrame(LobbyWorld.Walk.maxX, LobbyWorld.Walk.minY), 5 + step / 30)
end
check("the camera moves again when the player crosses the room",
	cam.room.Position.ScaleX < centred.x and cam.room.Position.ScaleY < centred.y)
local plainView = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld, zoom = 1 })
plainView:setLocalSlot(1)
plainView:render(edgeFrame(-300, 100), 0)
plainView:render(edgeFrame(-300, 100), 1)
check("zoom 1 keeps the old fixed view", plainView.room.Position.ScaleX == 0 and plainView.room.Position.ScaleY == 0)

print(string.format("LOBBY_VIEW_TESTS_OK passed=%d", passed))

-- Optional JSON dump of the first view, consumed by tools/preview scripts.
local args = { ... }
if args[1] == "dump" then
	local function encode(value, depth)
		local kind = type(value)
		if kind == "number" then
			return tostring(value)
		elseif kind == "boolean" then
			return tostring(value)
		elseif kind == "string" then
			return '"' .. value:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", " ") .. '"'
		end
		return "null"
	end
	local function dump(node)
		local parts = { '"c":"' .. node.ClassName .. '"' }
		for _, key in ipairs({ "Name", "Text", "Image" }) do
			if node[key] ~= nil then
				parts[#parts + 1] = '"' .. key .. '":' .. encode(node[key])
			end
		end
		for _, key in ipairs({ "BackgroundTransparency", "Rotation", "ZIndex", "Thickness", "AspectRatio", "TextStrokeTransparency" }) do
			if node[key] ~= nil then
				parts[#parts + 1] = '"' .. key .. '":' .. encode(node[key])
			end
		end
		if node.Visible == false then
			parts[#parts + 1] = '"Visible":false'
		end
		for _, key in ipairs({ "Position", "Size" }) do
			local v = node[key]
			if v and v.ScaleX then
				parts[#parts + 1] = string.format('"%s":[%.6f,%.6f]', key, v.ScaleX, v.ScaleY)
			end
		end
		if node.AnchorPoint then
			parts[#parts + 1] = string.format('"Anchor":[%g,%g]', node.AnchorPoint.X, node.AnchorPoint.Y)
		end
		for _, key in ipairs({ "BackgroundColor3", "TextColor3", "Color" }) do
			local v = node[key]
			if v and v.R then
				parts[#parts + 1] = string.format('"%s":[%d,%d,%d]', key, v.R, v.G, v.B)
			end
		end
		if node.CornerRadius then
			parts[#parts + 1] = string.format('"Corner":[%g,%g]', node.CornerRadius.Scale, node.CornerRadius.Offset)
		end
		local kids = {}
		for _, child in ipairs(node.Children) do
			kids[#kids + 1] = dump(child)
		end
		parts[#parts + 1] = '"k":[' .. table.concat(kids, ",") .. "]"
		return "{" .. table.concat(parts, ",") .. "}"
	end
	-- A lively, full room for the preview.
	local previewHost = fakeNode("Frame")
	local preview = LobbyView.new(previewHost, { ui = fakeUI, LobbyWorld = LobbyWorld,
		nameOf = function(id) return ({ "Jeremi", "Ana", "Luis", "Mía", "Kai", "Sofi", "Rafa", "Noa" })[id - 1000] or "?" end })
	preview:setLocalSlot(1)
	local players = {
		{ x = -300, y = 40 }, { x = -150, y = -60 }, { x = -70, y = 70 }, { x = 60, y = -20 },
		{ x = 150, y = -45 }, { x = 215, y = 10 }, { x = 290, y = -100 }, { x = -250, y = -100 },
	}
	local frameData = { players = {}, ball = { x = 262, y = -38 }, lastGoal = nil }
	for slot, p in ipairs(players) do
		frameData.players[slot] = { x = p.x, y = p.y, ownerUserId = 1000 + slot, kickHeld = slot == 6 }
	end
	preview:render(frameData, 0)
	print("DUMP_BEGIN")
	print(dump(preview.container))
	print("DUMP_END")
end
