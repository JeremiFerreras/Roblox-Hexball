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
check("the room is one frame placed inside the container (that is the camera)", view.room ~= nil and view.room.Parent == root)
check("floor, court and both goals exist",
	find(root, "LobbyFloor") and find(root, "PracticeCourt") and find(root, "GoalL") and find(root, "GoalR"))
check("the plaza is a wooden floor with a court, and nothing lying around on it",
	find(root, "LobbyFloor") and find(root, "Board1") and find(root, "PracticeCourt")
		and not find(root, "LooseBall1") and not find(root, "LadderRung1") and not find(root, "TargetRing1") and not find(root, "Cone1")
		and not find(root, "WelcomeCircle") and not find(root, "AdTop1") and not find(root, "BallCart") and not find(root, "TrophyCase"))
check("eight player tokens are prepared", #view.players == 8 and find(root, "Player8") ~= nil)
check("there is something to do and something to look at: treadmill, two statues and bench",
	find(root, "TreadmillBelt") and find(root, "RonaldoStatuePedestal") and find(root, "MessiStatuePedestal")
		and find(root, "BenchSeat"))
check("Ronaldo is a round Portugal-red player disc with a contained green shirt panel and number 7",
	find(root, "RonaldoStatueDisc") and find(root, "RonaldoStatueDisc").ClipsDescendants == true
		and find(root, "RonaldoStatueShirtPattern") and find(root, "RonaldoStatueShirtAccent")
		and find(root, "RonaldoStatueNumber").Text == "7"
		and find(root, "RonaldoStatueDisc").BackgroundColor3.R > find(root, "RonaldoStatueDisc").BackgroundColor3.B)
check("Ronaldo's green shirt panel stays inside the inset shirt pattern",
	find(root, "RonaldoStatueShirtAccent").Position.ScaleX >= 0.1
		and find(root, "RonaldoStatueShirtAccent").Position.ScaleY > 0
		and find(root, "RonaldoStatueShirtAccent").Position.ScaleY + find(root, "RonaldoStatueShirtAccent").Size.ScaleY <= 1)
check("Messi is a round Argentina-white player disc with centred sky-blue stripes and number 10",
	find(root, "MessiStatueDisc") and find(root, "MessiStatueDisc").ClipsDescendants == true
		and find(root, "MessiStatueShirtPattern") and find(root, "MessiStatueShirtStripe1") and find(root, "MessiStatueShirtStripe2")
		and find(root, "MessiStatueNumber").Text == "10"
		and find(root, "MessiStatueShirtStripe1").BackgroundColor3.B > find(root, "MessiStatueShirtStripe1").BackgroundColor3.R)
check("Messi's Argentina stripes are precisely mirrored around the disc centre",
	math.abs(
		find(root, "MessiStatueShirtStripe1").Position.ScaleX
			+ find(root, "MessiStatueShirtStripe1").Size.ScaleX * 0.5
			+ find(root, "MessiStatueShirtStripe2").Position.ScaleX
			+ find(root, "MessiStatueShirtStripe2").Size.ScaleX * 0.5 - 1
	) < 1e-9
		and find(root, "MessiStatueShirtStripe1").Position.ScaleY == find(root, "MessiStatueShirtStripe2").Position.ScaleY
		and find(root, "MessiStatueShirtStripe1").Size.ScaleY == find(root, "MessiStatueShirtStripe2").Size.ScaleY)
check("player statues have no faces, limbs, hair or displayed names",
	find(root, "RonaldoStatueHead") == nil and find(root, "MessiStatueHead") == nil
		and find(root, "RonaldoStatueHair") == nil and find(root, "MessiStatueHair") == nil
		and find(root, "RonaldoStatueName") == nil and find(root, "MessiStatueName") == nil
		and find(root, "RonaldoStatueLeftArm") == nil and find(root, "MessiStatueRightArm") == nil)
check("every obstacle of the physics world has a drawing at the same place", (function()
	for _, obstacle in ipairs(LobbyWorld.Obstacles) do
		local name = obstacle.player == "ronaldo" and "RonaldoStatuePedestal" or "MessiStatuePedestal"
		local node = find(root, name)
		if not node or math.abs(node.Position.ScaleX - (obstacle.x + LobbyWorld.Room.halfWidth) / ROOM_W) > 1e-9
			or math.abs(node.Position.ScaleY - (LobbyWorld.Room.halfHeight - obstacle.y) / ROOM_H) > 1e-9 then
			return false
		end
	end
	return true
end)())
check("the old header band and team plates are gone",
	find(root, "HeaderBand") == nil and find(root, "RedLobbyPlate") == nil and view.setPlates == nil)

-- Emoji above a disc ---------------------------------------------------------------------------------------------
do
	check("the list has 52 emoji, split into ordered sections that cover all of it", #LobbyWorld.Emotes == 52 and (function()
		local expected = 1
		for _, group in ipairs(LobbyWorld.EmoteGroups) do
			if group.first ~= expected then return false end
			expected = group.last + 1
		end
		return expected == 53
	end)())
	check("every emoji is a single plain symbol (no joiners, no variation selectors, no skin tones)", (function()
		for _, glyph in ipairs(LobbyWorld.Emotes) do
			for _, code in utf8.codes(glyph) do
				if code == 0x200D or code == 0xFE0F or (code >= 0x1F3FB and code <= 0x1F3FF) then return false end
			end
			if utf8.len(glyph) ~= 1 then return false end
		end
		return true
	end)())
	local seen, duplicate = {}, false
	for _, glyph in ipairs(LobbyWorld.Emotes) do
		if seen[glyph] then duplicate = true end
		seen[glyph] = true
	end
	check("there are no repeated emoji", not duplicate)
	local emoteView = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld, nameOf = function() return "x" end, avatarOf = function() return "" end })
	local frame = { players = { [1] = { x = 0, y = 0, ownerUserId = 1001 } }, ball = { x = 0, y = 0 } }
	emoteView:render(frame, 10)
	local bubble = find(emoteView.container, "EmoteBubble1")
	check("no emoji is shown until somebody uses one", bubble.Visible == false)
	check("an unknown position or a player who is not here shows nothing",
		emoteView:showEmote(1001, 99, 10) == false and emoteView:showEmote(555, 1, 10) == false)
	check("showEmote finds the disc and sets the symbol", emoteView:showEmote(1001, 3, 10) == true)
	emoteView:render(frame, 10.1)
	check("the bubble sits above the disc", bubble.Visible == true and find(bubble, "Emoji").Text == LobbyWorld.Emotes[3])
	emoteView:render(frame, 10 + LobbyWorld.EmoteSeconds - 0.2)
	check("it fades out at the end", bubble.Visible == true and bubble.BackgroundTransparency > 0.3)
	emoteView:render(frame, 10 + LobbyWorld.EmoteSeconds + 0.1)
	check("and is gone after EmoteSeconds", bubble.Visible == false)
end

-- Colours: turf floor, brighter match-green court ----------------------------------------------------------------
local floor, court = find(root, "LobbyFloor").BackgroundColor3, find(root, "PracticeCourt").BackgroundColor3
check("the plaza floor is warm wood", floor.R > floor.G and floor.G > floor.B)
check("the practice court is the green focal point on the wood", court.G > court.R + 20 and court.G > court.B + 20)
local courtSize = find(root, "PracticeCourt").Size
check("the court is a small part of the room", courtSize.ScaleX * courtSize.ScaleY < 0.1)

-- Proportions: the court is the match pitch, smaller -------------------------------------------------------------
local cs = find(root, "PracticeCourt").Size
local courtRatio = (cs.ScaleX * ROOM_W) / (cs.ScaleY * ROOM_H)
check("the drawn court keeps the match pitch proportions", math.abs(courtRatio - 740 / 340) < 0.08)
check("the court is smaller than half the room width", cs.ScaleX < 0.5)

-- Treadmill -----------------------------------------------------------------------------------------------------
local led = function(n) return find(root, "TreadmillLed" .. n) end
check("ten LEDs and a level label", led(1) ~= nil and led(10) ~= nil and led(11) == nil and find(root, "TreadmillLevel").Text == "NIVEL 1/10")
check("level 1 lights one LED", led(1).BackgroundColor3.G > 150 and led(2).BackgroundColor3.G < 100)
view:setBeltLevel(10)
check("level 10 lights all ten, ending in red", led(10).BackgroundColor3.R > 200 and led(10).BackgroundColor3.G < 130 and led(5).BackgroundColor3.R > 200
	and find(root, "TreadmillLevel").Text == "NIVEL 10/10")
view:setBeltLevel(5)
check("lowering the level turns LEDs off again", led(5).BackgroundColor3.G > 150 and led(6).BackgroundColor3.G < 100 and led(10).BackgroundColor3.R < 100)
view:setBeltLevel(99)
check("an out of range level is clamped", view.beltLevel == 10)
view:setBeltLevel(0)
check("and so is zero", view.beltLevel == 1)
check("the keys hint is there for whoever runs on the belt", find(root, "TreadmillKeys").Text == "E: MAS RAPIDO   Q: MAS LENTO")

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
check("scene instance count stays modest (" .. nodes .. ")", nodes < 450)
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
	return count(token.cosmetic, function(n)
		return n.Name == "CosmeticPart" and not n.Destroyed and n.Visible ~= false
	end)
end
check("a player wearing a cosmetic is drawn with it", partsOn(cosmeticView.players[2]) == Art.frameCount("crown"))
check("players without one stay plain", partsOn(cosmeticView.players[1]) == 0)
worn[1002] = nil
cosmeticView:render(frameWith({ [1] = true, [2] = true }), 0.016)
check("a removed cosmetic disappears", partsOn(cosmeticView.players[2]) == 0)

-- Camera: the room is a big frame that slides under a fixed window (1280x720 when headless).
local SCREEN_W, SCREEN_H = 1280, 720
local ppu = SCREEN_H / LobbyView.HEIGHT -- pixels per world unit
check("the lobby shows a window of the room (not all of it) and never more than the whole match pitch",
	LobbyView.HEIGHT < LobbyWorld.Room.halfHeight * 2 and LobbyView.HEIGHT <= 340)
local function edgeFrame(x, y)
	return { players = { [1] = { x = x, y = y, ownerUserId = 1001 } }, ball = { x = 0, y = 0 } }
end
local cam = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld })
cam:setLocalSlot(1)
local walk = LobbyWorld.Walk
cam:render(edgeFrame(0, 0), 0)
check("the room is drawn larger than the screen, so the camera has room to move", cam.room.Size.X > SCREEN_W * 1.25 and cam.room.Size.Y > SCREEN_H * 1.25)
check("one world unit is the same number of pixels in both axes",
	math.abs(cam.room.Size.X / ROOM_W - cam.room.Size.Y / ROOM_H) < 1e-9 and math.abs(cam.room.Size.Y / ROOM_H - ppu) < 1e-9)
check("a disc is drawn at least 60 pixels wide on a 720p screen", LobbyWorld.PlayerCount > 0 and 30 * ppu >= 60)
-- The local disc sits in the middle of the screen.
cam:render(edgeFrame(100, -100), 0.016)
for step = 1, 200 do
	cam:render(edgeFrame(100, 0), 0.016 + step / 30)
end
local discX = cam.room.Position.X + (100 + LobbyWorld.Room.halfWidth) * ppu
local discY = cam.room.Position.Y + (LobbyWorld.Room.halfHeight - 0) * ppu
check("the camera keeps the local disc in the middle of the screen", math.abs(discX - SCREEN_W / 2) < 1 and math.abs(discY - SCREEN_H / 2) < 1)
local before = { x = cam.room.Position.X, y = cam.room.Position.Y }
for step = 1, 200 do
	cam:render(edgeFrame(walk.minX, walk.maxY), 10 + step / 30)
end
check("the camera follows the player towards the top-left corner",
	cam.room.Position.X > before.x and cam.room.Position.Y > before.y)
check("the camera never shows past the room edge",
	cam.room.Position.X <= 1e-6 and cam.room.Position.X >= SCREEN_W - cam.room.Size.X - 1e-6
		and cam.room.Position.Y <= 1e-6 and cam.room.Position.Y >= SCREEN_H - cam.room.Size.Y - 1e-6)
for step = 1, 200 do
	cam:render(edgeFrame(walk.maxX, walk.minY), 20 + step / 30)
end
check("the camera moves again when the player crosses the room",
	cam.room.Position.X < before.x and cam.room.Position.Y < before.y
		and cam.room.Position.X >= SCREEN_W - cam.room.Size.X - 1e-6
		and cam.room.Position.Y >= SCREEN_H - cam.room.Size.Y - 1e-6)
-- The room is only ever placed on whole pixels, and the ease ends: once the disc stops, the camera lands on it
-- and the room stops moving (a fractional, never-ending ease kept the engine re-drawing the whole room).
check("the room is placed on whole pixels while the camera moves",
	cam.room.Position.X % 1 == 0 and cam.room.Position.Y % 1 == 0)
local settle = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld })
settle:setLocalSlot(1)
local clock = 0
local function settleFrame()
	clock += 1 / 60 -- render() takes the time, the camera ease uses the difference between frames
	settle:render(edgeFrame(50, 20), clock)
end
settle:render(edgeFrame(-60, -30), clock) -- the first frame puts the camera straight on the disc
for _ = 1, 3 do
	clock += 1 / 60
	settle:render(edgeFrame(-60, -30), clock)
end
local moved, wholePixels = 0, true
local lastX, lastY = settle.room.Position.X, settle.room.Position.Y
for _ = 1, 300 do
	settleFrame()
	local x, y = settle.room.Position.X, settle.room.Position.Y
	wholePixels = wholePixels and x % 1 == 0 and y % 1 == 0
	if x ~= lastX or y ~= lastY then
		moved += 1
	end
	lastX, lastY = x, y
end
check("every placement of the room during a camera move is on whole pixels", wholePixels and moved > 20)
local settledX, settledY, framesMoved = settle.camX, settle.camY, 0
for _ = 1, 120 do
	settleFrame()
	if settle.room.Position.X ~= lastX or settle.room.Position.Y ~= lastY then
		framesMoved += 1
	end
end
check("the camera ends exactly on the disc", settle.camX == 50 and settle.camY == 20, settle.camX .. "," .. settle.camY)
check("once settled the camera and the room do not move any more",
	framesMoved == 0 and settle.camX == settledX and settle.camY == settledY, framesMoved)
local wide = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld, viewHeight = ROOM_H })
wide:setLocalSlot(1)
wide:render(edgeFrame(-300, 100), 0)
wide:render(edgeFrame(-300, 100), 1)
check("showing the whole height keeps the room vertically fixed", math.abs(wide.room.Position.Y) < 1e-6)
local resize = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld, viewSize = { X = 800, Y = 400 } })
resize:setLocalSlot(1)
resize:render(edgeFrame(0, 0), 0)
check("a smaller window keeps the same world height on screen", math.abs(resize.room.Size.Y / ROOM_H - 400 / LobbyView.HEIGHT) < 1e-9)
-- Belt bars slide while time passes, faster at a higher level.
local function barPhase(level)
	local v = LobbyView.new(fakeNode("Frame"), { ui = fakeUI, LobbyWorld = LobbyWorld })
	v:setBeltLevel(level)
	v:render(edgeFrame(0, 0), 0)
	v:render(edgeFrame(0, 0), 0.1)
	return v.belt.phase
end
check("the belt bars move, and faster at level 10 than at level 1", barPhase(1) > 0 and barPhase(10) > barPhase(1) * 5)

	-- Camera culling: scenery away from the camera is hidden, comes back when the camera arrives, and the moving
-- discs and the console hint are never touched by it.
do
    local cullUI = setmetatable({
        scale = function(x, y)
            return { X = { Scale = x, Offset = 0 }, Y = { Scale = y, Offset = 0 } }
        end,
    }, { __index = fakeUI })
    local cullView = LobbyView.new(fakeNode("Frame"), { ui = cullUI, LobbyWorld = LobbyWorld, viewSize = { X = 640, Y = 360 } })
    cullView:setLocalSlot(1)
    local function standAt(x, y)
        for _ = 1, 40 do
            cullView:render({ players = { [1] = { x = x, y = y, ownerUserId = 7 } }, ball = { x = 0, y = 0 } }, (cullView.lastNow or 0) + 0.05)
        end
    end
    local function hiddenScenery()
        local hidden = 0
        for _, entry in ipairs(cullView.cullable) do
            hidden += entry.frame.Visible == false and 1 or 0
        end
        return hidden
    end
    check("the scenery list is built once from the static parts", #cullView.cullable > 80)
    standAt(-LobbyWorld.Room.halfWidth + 40, 0)
    local hiddenAtLeft = hiddenScenery()
    check("scenery far from the camera is hidden", hiddenAtLeft > 20, hiddenAtLeft)
    local statue = find(cullView.room, "RonaldoStatuePedestal")
    local leftStatue = statue and statue.Visible
    standAt(statue.Position.X.Scale * ROOM_W - LobbyWorld.Room.halfWidth, LobbyWorld.Room.halfHeight - statue.Position.Y.Scale * ROOM_H)
    check("the camera brings scenery back into view", find(cullView.room, "RonaldoStatuePedestal").Visible ~= false)
    check("moving discs are never culled", find(cullView.room, "Player1").Visible ~= false and find(cullView.room, "Ball").Visible ~= false)
    check("the console hint stays under its own control", find(cullView.room, "TreadmillKeys").Visible == false)
end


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
