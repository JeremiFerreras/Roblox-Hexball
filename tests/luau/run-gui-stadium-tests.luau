local Scene = require("../../src/ReplicatedStorage/HaxballLab/GuiStadiumScene")
local Renderer = require("../../src/ReplicatedStorage/HaxballLab/GuiStadiumRenderer")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local Reference = require("../../src/ReplicatedStorage/HaxballLab/ClassicReference230")
local Codec = require("../../src/ReplicatedStorage/HaxballLab/NetCodec")
local SnapshotBuffer = require("../../src/ReplicatedStorage/HaxballLab/SnapshotBuffer")
local RosterAllocator = require("../../src/ReplicatedStorage/HaxballLab/RosterAllocator")
local MenuPreview = require("../../src/ReplicatedStorage/HaxballLab/MenuPreview")
local Plays = require("../../src/ReplicatedStorage/HaxballLab/ShowcasePlays")
local SealedCore = require("../../src/ReplicatedStorage/HaxballLab/ShowcasePhysics/Core")
local SealedProfile = require("../../src/ReplicatedStorage/HaxballLab/ShowcasePhysics/Profile")
local SealedReference = require("../../src/ReplicatedStorage/HaxballLab/ShowcasePhysics/Reference")
local TouchInput = require("../../src/ReplicatedStorage/HaxballLab/TouchInput")
local GamepadInput = require("../../src/ReplicatedStorage/HaxballLab/GamepadInput")
local SettingsModel = require("../../src/ReplicatedStorage/HaxballLab/SettingsModel")
local PingMeter = require("../../src/ReplicatedStorage/HaxballLab/PingMeter")
local MatchTiming = require("../../src/ReplicatedStorage/HaxballLab/MatchTiming")

local passed = 0
local function check(name, condition)
    if not condition then
        error("FAIL " .. name, 2)
    end
    passed += 1
    print("PASS " .. name)
end

local function near(a, b, epsilon)
    return math.abs(a - b) <= (epsilon or 1e-7)
end

local scene = Scene.build(Profile, Reference)
check("stadium bounds retain 840x400 logical units", scene.width == 840 and scene.height == 400)
do
    local function fakeScale(value)
        return {
            Scale = value,
            IsA = function(_, className) return className == "UIScale" end,
        }
    end
    local function fakeFrame(parent, children)
        return {
            Parent = parent,
            GetChildren = function(self) return self.Children end,
            Children = children or {},
        }
    end
    local fitScale = fakeScale(1.2)
    local animScale = fakeScale(0.9)
    local fit = fakeFrame(nil, { fitScale })
    local window = fakeFrame(fit, { animScale })
    local body = fakeFrame(window)
    local preview = fakeFrame(body)
    local stage = fakeFrame(preview)
    local ancestorScale = Renderer.getAncestorUIScale(stage)
    check("shop renderer detects nested fitScale and animScale ancestors",
        near(ancestorScale, 1.2 * 0.9))
    local localWidth, localHeight = Renderer.unscaleViewportSize(710, 351, ancestorScale)
    check("shop renderer converts AbsoluteSize back to local UDim offset units",
        near(localWidth, 710 / 1.08) and near(localHeight, 351 / 1.08))
    local stageFit = Renderer.fitBoundsScale(localWidth, localHeight, scene.bounds, 0.94)
    local renderedWidth = (scene.bounds.maxX - scene.bounds.minX) * stageFit * ancestorScale
    local renderedHeight = (scene.bounds.maxY - scene.bounds.minY) * stageFit * ancestorScale
    local renderedCentreX = localWidth * 0.5 * ancestorScale
    local renderedCentreY = localHeight * 0.5 * ancestorScale
    check("UIScale is applied exactly once to the fitted pitch",
        renderedWidth <= 710 and renderedHeight <= 351)
    check("UIScaled pitch origin remains centred in the visible stage",
        near(renderedCentreX, 355) and near(renderedCentreY, 175.5))
end

do
    local base = Renderer.fitBoundsScale(840, 400, scene.bounds)
    local shopFit = Renderer.fitBoundsScale(840, 400, scene.bounds, 0.94)
    local originX, originY = Renderer.worldToViewport(0, 0, { width = 840, height = 400, scale = shopFit })
    check("static stadium origin is exactly the viewport centre", near(originX, 420) and near(originY, 200))
    local leftGoalX = Renderer.worldToViewport(scene.bounds.minX, 0,
        { width = 840, height = 400, scale = shopFit })
    local rightGoalX = Renderer.worldToViewport(scene.bounds.maxX, 0,
        { width = 840, height = 400, scale = shopFit })
    check("both ends of the stadium are symmetrically placed around the viewport centre",
        near(leftGoalX + rightGoalX, 840))
    local horizontalInset = (840 - (scene.bounds.maxX - scene.bounds.minX) * shopFit) * 0.5 / 840
    local verticalInset = (400 - (scene.bounds.maxY - scene.bounds.minY) * shopFit) * 0.5 / 400
    check("shop showcase uses a 94% fit with a small 3% safety margin", near(shopFit, base * 0.94))
    check("shop showcase keeps the full stadium bounds inside the host frame",
        (scene.bounds.maxX - scene.bounds.minX) * shopFit <= 840
            and (scene.bounds.maxY - scene.bounds.minY) * shopFit <= 400)
    check("default stadium fit remains unchanged when no padding is requested", near(base, 1))

    -- The shop stage can be letterboxed by the surrounding window on different screen ratios.
    -- In every case both goals and both touchlines must remain inside the actual renderer viewport.
    local viewports = {
        { 900, 320 }, { 620, 360 }, { 420, 360 }, { 360, 620 }, { 1280, 420 }, { 480, 220 },
    }
    for _, viewport in ipairs(viewports) do
        local width, height = viewport[1], viewport[2]
        local scale = Renderer.fitBoundsScale(width, height, scene.bounds, 0.94)
        local layout = { width = width, height = height, scale = scale }
        local drawnLeftX = Renderer.worldToViewport(scene.bounds.minX, 0, layout)
        local drawnRightX = Renderer.worldToViewport(scene.bounds.maxX, 0, layout)
        local _, drawnTopY = Renderer.worldToViewport(0, scene.bounds.maxY, layout)
        local _, drawnBottomY = Renderer.worldToViewport(0, scene.bounds.minY, layout)
        check(string.format("showcase fits both goals at %dx%d", width, height),
            drawnLeftX >= 0 and drawnRightX <= width and drawnTopY >= 0 and drawnBottomY <= height)
        check(string.format("showcase remains centred at %dx%d", width, height),
            near((drawnLeftX + drawnRightX) * 0.5, width * 0.5))
    end

    local geometryInsideBounds = true
    for _, line in ipairs(scene.lines) do
        geometryInsideBounds = geometryInsideBounds
            and line.a.x >= scene.bounds.minX and line.a.x <= scene.bounds.maxX
            and line.b.x >= scene.bounds.minX and line.b.x <= scene.bounds.maxX
            and line.a.y >= scene.bounds.minY and line.a.y <= scene.bounds.maxY
            and line.b.y >= scene.bounds.minY and line.b.y <= scene.bounds.maxY
    end
    for _, post in ipairs(scene.posts) do
        geometryInsideBounds = geometryInsideBounds
            and post.x - post.radius >= scene.bounds.minX and post.x + post.radius <= scene.bounds.maxX
            and post.y - post.radius >= scene.bounds.minY and post.y + post.radius <= scene.bounds.maxY
    end
    check("all goal nets, posts and field lines lie inside the fitted stadium bounds", geometryInsideBounds)
end
check("playable grass rectangle matches Classic HBS", scene.grass.minX == -370 and scene.grass.maxX == 370
    and scene.grass.minY == -170 and scene.grass.maxY == 170)
check("all four physical posts are present", #scene.posts == 4)
check("scene roster is exactly four versus four", scene.playerCount == 8 and scene.playersPerTeam == 4)
check("spawn configuration contains exactly eight players", Profile.PlayerCount == 8 and #Profile.SpawnPoints == 8)
check("presentation scale is explicitly configured", Profile.Presentation ~= nil and near(Profile.Presentation.studsPerUnit, 0.5))
check("outer grass matches reference RGB", table.concat(scene.palette.outerGrass, ",") == "116,146,92")
check("main grass matches reference RGB", table.concat(scene.palette.grass, ",") == "112,156,93")
check("mowing stripe matches reference RGB", table.concat(scene.palette.stripeA, ",") == "123,164,108")
check("pitch lines match reference RGB", table.concat(scene.palette.line, ",") == "199,235,187")
check("team reds match reference RGB", table.concat(scene.palette.red, ",") == "217,99,89")
check("team blues match reference RGB", table.concat(scene.palette.blue, ",") == "89,130,221")
check("goal posts match reference RGB", table.concat(scene.palette.post, ",") == "249,198,205")
check("center circle uses the 75-unit reference radius", #scene.circles == 1 and scene.circles[1].radius == 75)
check("diagonal stripes are generated in a bounded count", #scene.stripes >= 18 and #scene.stripes <= 24)
check("pitch and goal markings are generated", #scene.lines >= 20)

-- Touch stick: 8-direction quantization with a deadzone and hysteresis (screen y grows downward).
do
	local R = 60
	local function dir(dx, dy, prev)
		local x, y, idx = TouchInput.direction(dx, dy, R, prev)
		return x, y, idx
	end
	local x, y = dir(40, 0)
	check("touch stick: right drag moves +X", x == 1 and y == 0)
	x, y = dir(-40, 0)
	check("touch stick: left drag moves -X", x == -1 and y == 0)
	x, y = dir(0, -40)
	check("touch stick: dragging up equals the W key (+Y)", x == 0 and y == 1)
	x, y = dir(0, 40)
	check("touch stick: dragging down is -Y", x == 0 and y == -1)
	x, y = dir(30, -30)
	check("touch stick: up-right diagonal", x == 1 and y == 1)
	x, y = dir(-30, 30)
	check("touch stick: down-left diagonal", x == -1 and y == -1)
	x, y = dir(5, 5)
	check("touch stick: deadzone ignores tiny drags", x == 0 and y == 0)
	local _, _, idx = dir(40, 0)
	x, y = dir(0.2 * R, 0, idx)
	check("touch stick: release zone is smaller than the start zone", x == 1)
	x, y = dir(0.1 * R, 0, idx)
	check("touch stick: finger back near the centre stops", x == 0 and y == 0)
	-- Hysteresis: just past the 22.5 degree boundary the previous direction is kept (no flicker).
	local _, _, right = dir(40, 0)
	x, y = dir(40, -19, right) -- about 25 degrees
	check("touch stick: hysteresis keeps the previous direction near a boundary", x == 1 and y == 0)
	x, y = dir(40, -40, right) -- 45 degrees: clearly the diagonal
	check("touch stick: a clear turn changes direction", x == 1 and y == 1)
	x, y = dir(40, -19)
	check("touch stick: without history the same angle picks the nearer diagonal", x == 1 and y == 1)
	local ok = true
	for deg = 0, 359, 3 do
		local a = math.rad(deg)
		local mx, my = dir(math.cos(a) * 50, -math.sin(a) * 50)
		local mask = Codec.mask(mx, my, false)
		ok = ok and (mx ~= 0 or my ~= 0) and bit32.band(mask, 3) ~= 3 and bit32.band(mask, 12) ~= 12
			and Codec.input(mask).x == mx and Codec.input(mask).y == my
	end
	check("touch stick: every angle yields a valid wire mask that decodes back", ok)

	-- Turning must not lag: the stick centre follows a finger that wanders past the ring, so reversing is a
	-- short drag instead of crossing the whole distance the finger had travelled.
	local sx, sy = TouchInput.followShift(40, 0, R)
	-- Player-customised layout (issue #3).
	check("touch layout: full opacity keeps the design transparency", TouchInput.fade(0.55, 1) == 0.55)
	check("touch layout: lower opacity fades towards invisible", math.abs(TouchInput.fade(0.25, 0.5) - 0.625) < 1e-9 and TouchInput.fade(0.25, 0) == 1)
	check("touch layout: opacity is clamped", TouchInput.fade(0.25, 5) == 0.25 and TouchInput.fade(0.25, -1) == 1)
	local px, py = TouchInput.placed(0.5, 0.5, 800, 400, 50)
	check("touch layout: a parked control keeps its screen fraction", px == 400 and py == 200)
	px, py = TouchInput.placed(0.99, 0.01, 800, 400, 50)
	check("touch layout: a parked control stays fully on screen", px == 750 and py == 50)
	px, py = TouchInput.placed(0.5, 0.5, 60, 60, 50)
	check("touch layout: a control bigger than the screen does not produce NaN", px == 50 and py == 50)
	check("touch layout: touches near the parked stick grab it", TouchInput.hitsStickHome(150, 300, 140, 300, 60) and not TouchInput.hitsStickHome(400, 300, 140, 300, 60))
	check("touch stick: a finger inside the ring does not move the centre", sx == 0 and sy == 0)
	sx, sy = TouchInput.followShift(200, 0, R)
	check("touch stick: past the ring the centre follows, leaving the finger on the ring", sx == 140 and sy == 0)
	sx, sy = TouchInput.followShift(-90, 120, R)
	local remaining = math.sqrt((-90 - sx) ^ 2 + (120 - sy) ^ 2)
	check("touch stick: following keeps the finger exactly one radius away on any heading", math.abs(remaining - R) < 1e-6)
	do
		local fx, fy = TouchInput.followShift(500, 0, R) -- finger has run 500 px to the right
		local nx, ny, ni = dir(500 - fx, 0 - fy)
		check("touch stick: far right still moves right", nx == 1 and ny == 0)
		-- Now the finger goes back 2*R to the left of where it was (relative to the moved centre).
		local bx, by = dir(500 - fx - 1.2 * R, 0, ni)
		check("touch stick: turning round needs about one radius of drag, not hundreds of pixels", bx == -1 or bx == 0)
		bx = dir(500 - fx - 2 * R, 0, ni)
		check("touch stick: a drag of two radii reverses the direction", bx == -1)
	end
	local sticky = TouchInput.Config.stickyAngle
	check("touch stick: hysteresis stays just above half a sector (no flicker, little lag)",
		sticky > math.pi / 8 and sticky < math.pi / 6)
	check("touch stick: a tablet's stick is not bigger than a phone's by more than a third",
		TouchInput.stickRadius(1280, 800) <= TouchInput.stickRadius(844, 390) * 1.4
		and TouchInput.stickRadius(2000, 1500) == TouchInput.Config.maxRadius
		and TouchInput.stickRadius(300, 200) == TouchInput.Config.minRadius)
	local fx, fy, fd = dir(0 / 0, 10)
	check("touch stick: NaN input is neutral", fx == 0 and fy == 0 and fd == nil)
	local cx, cy, d = TouchInput.kickButtonLayout(844, 390, 47, 21)
	check("kick button stays inside the safe area", cx + d / 2 <= 844 - 47 and cy + d / 2 <= 390 - 21 and d >= 72)
	cx, cy, d = TouchInput.kickButtonLayout(2000, 1500, 0, 0)
	check("kick button is capped on large screens", d <= 140)
end

-- Gamepad input: the analog stick is quantized into the same 8-way protocol as touch/keyboard.
do
	local x, y = GamepadInput.direction(1, 0)
	check("gamepad: right thumbstick direction", x == 1 and y == 0)
	x, y = GamepadInput.direction(0, 1)
	check("gamepad: up is positive Y", x == 0 and y == 1)
	x, y = GamepadInput.direction(1, 1)
	check("gamepad: diagonal input is retained", x == 1 and y == 1)
	x, y = GamepadInput.direction(0.1, 0.1)
	check("gamepad: radial deadzone prevents drift", x == 0 and y == 0)
	local mx, my = GamepadInput.dpadDirection("DPadLeft")
	check("gamepad: D-pad maps left", mx == -1 and my == 0)
	mx, my = GamepadInput.dpadDirection("DPadUp")
	check("gamepad: D-pad maps up", mx == 0 and my == 1)
	mx, my = GamepadInput.dpadDirection("ButtonA")
	check("gamepad: non-D-pad buttons never move", mx == 0 and my == 0)
	check("gamepad: all Roblox gamepad slots are recognised", GamepadInput.isGamepad("Gamepad1") and GamepadInput.isGamepad("Gamepad8"))
	check("gamepad: keyboard and touch are not misidentified", not GamepadInput.isGamepad("Keyboard") and not GamepadInput.isGamepad("Touch"))
	check("gamepad: A and X can kick", GamepadInput.isKickButton("ButtonA") and GamepadInput.isKickButton("ButtonX"))
	check("gamepad: B is reserved for back", GamepadInput.isBackButton("ButtonB") and not GamepadInput.isKickButton("ButtonB"))
	local nx, ny, index = GamepadInput.direction(0 / 0, 1)
	check("gamepad: invalid axis values are neutral", nx == 0 and ny == 0 and index == nil)
end

-- Settings model: volumes, slider mapping and the redeemable test code.
do
	local model = SettingsModel.new()
	local ids = { "master" }
	for _, category in ipairs(SettingsModel.Categories) do
		table.insert(ids, category.id)
	end
	local allFull = true
	for _, id in ipairs(ids) do
		allFull = allFull and model:get(id) == 1
	end
	check("settings: master and all sound categories start at 100%", allFull and #SettingsModel.Categories >= 4)
	local wanted = { ambient = false, goal = false, whistle = false, ball = false }
	for _, category in ipairs(SettingsModel.Categories) do
		wanted[category.id] = true
	end
	check("settings: ambient, goal, whistle and ball-touch categories exist",
		wanted.ambient and wanted.goal and wanted.whistle and wanted.ball)
	local seen = {}
	model:subscribe(function(id, value)
		seen[id] = value
	end)
	check("settings: late subscribers receive current values", seen.master == 1 and seen.goal == 1)
	check("settings: setting a volume reports a change", model:set("goal", 0.4) and model:get("goal") == 0.4)
	check("settings: listeners are notified", seen.goal == 0.4)
	check("settings: the same value is not a change", model:set("goal", 0.4) == false)
	check("settings: other categories are untouched", model:get("ambient") == 1 and model:get("master") == 1)
	model:set("master", 7)
	check("settings: values clamp to 0..1", model:get("master") == 1)
	model:set("master", -3)
	check("settings: negative values clamp to 0", model:get("master") == 0)
	model:set("master", 0 / 0)
	check("settings: NaN falls back to the default", model:get("master") == 1)
	check("settings: unknown ids are rejected", model:set("bogus", 0.5) == false and model:get("bogus") == nil)
	check("slider: left end is 0", SettingsModel.sliderValue(100, 100, 200) == 0)
	check("slider: right end is 1", SettingsModel.sliderValue(300, 100, 200) == 1)
	check("slider: middle is 50%", near(SettingsModel.sliderValue(200, 100, 200), 0.5, 1e-9))
	check("slider: outside the track clamps", SettingsModel.sliderValue(-50, 100, 200) == 0
		and SettingsModel.sliderValue(900, 100, 200) == 1)
	check("slider: values snap to 5% steps", near(SettingsModel.sliderValue(100 + 0.52 * 200, 100, 200), 0.5, 1e-9))
	check("slider: zero-width track is safe", SettingsModel.sliderValue(5, 0, 0) == 0)
	check("settings: percent text", SettingsModel.percentText(0.5) == "50%" and SettingsModel.percentText(1) == "100%")
	local ok, message = SettingsModel.redeem("test")
	check("code: 'test' works and says it worked", ok == true and message == "¡Ha funcionado!")
	ok = SettingsModel.redeem("  TeSt  ")
	check("code: trimmed and case-insensitive", ok == true)
	ok, message = SettingsModel.redeem("nope")
	check("code: unknown codes are rejected", ok == false and message == "Código no válido")
	ok = SettingsModel.redeem("")
	check("code: empty input is rejected", ok == false)
	ok = SettingsModel.redeem(nil)
	check("code: non-string input is rejected", ok == false)
	local count = 0
	for _ in pairs(SettingsModel.Codes) do
		count += 1
	end
	check("code: only the test code exists", count == 1)
end

-- Match timing: 4:00 limit, 40-second golden goal, 5-goal mercy rule, HUD clock.
do
	local cfg = MatchTiming.config(Profile.MatchRules)
	local LIMIT, OVERTIME = 240 * 60, 40 * 60
	check("timing: limit is 4:00 and overtime is 40 seconds", cfg.timeLimitTicks == LIMIT and cfg.overtimeTicks == OVERTIME)
	check("timing: the lobby intermission lasts 20 seconds", cfg.restartTicks == 20 * 60)
	check("timing: mercy lead is five goals", cfg.mercyLead == 5 and Profile.MatchRules.mercyLead == 5)
	local function verdict(red, blue, elapsed)
		return MatchTiming.evaluate({ red = red, blue = blue }, elapsed, cfg)
	end
	local v = verdict(0, 0, 100)
	check("timing: a fresh match keeps playing", v.finished == false and v.overtime == false)
	v = verdict(5, 0, 600)
	check("timing: 5-0 ends the match for red", v.finished and v.winner == "red" and v.reason == "mercy")
	v = verdict(0, 5, 600)
	check("timing: 0-5 ends the match for blue", v.finished and v.winner == "blue" and v.reason == "mercy")
	v = verdict(7, 2, 600)
	check("timing: a 5-goal lead counts at any score (7-2)", v.finished and v.winner == "red")
	v = verdict(4, 0, 600)
	check("timing: 4-0 is not enough", v.finished == false)
	v = verdict(6, 2, 600)
	check("timing: 6-2 (lead 4) keeps playing", v.finished == false)
	v = verdict(2, 1, LIMIT - 1)
	check("timing: one tick before the limit nothing ends", v.finished == false and v.overtime == false)
	v = verdict(2, 1, LIMIT)
	check("timing: leader wins at the limit", v.finished and v.winner == "red" and v.reason == "time")
	v = verdict(1, 3, LIMIT)
	check("timing: blue wins at the limit when ahead", v.finished and v.winner == "blue")
	v = verdict(1, 1, LIMIT)
	check("timing: tied at the limit starts golden goal", v.finished == false and v.overtime == true)
	v = verdict(1, 1, LIMIT + OVERTIME - 1)
	check("timing: golden goal lasts the full 40 seconds", v.finished == false and v.overtime == true)
	v = verdict(1, 1, LIMIT + OVERTIME)
	check("timing: no goal in the extra time is a draw", v.finished and v.winner == nil and v.reason == "draw")
	v = verdict(2, 1, LIMIT + 600)
	check("timing: a golden goal wins immediately", v.finished and v.winner == "red" and v.reason == "time")
	local off = MatchTiming.config({ timeLimitSeconds = 0, overtimeSeconds = 0, restartSeconds = 0 })
	v = MatchTiming.evaluate({ red = 9, blue = 0 }, 999999, off)
	check("timing: with no rules configured nothing ends", v.finished == false)
	check("timing: time format", MatchTiming.format(0) == "0:00" and MatchTiming.format(65) == "1:05"
		and MatchTiming.format(240) == "4:00")
	local c = MatchTiming.clock(120 * 60, "playing", { red = 0, blue = 0 }, cfg)
	check("clock: shows elapsed time with the 4:00 limit", c.main == "2:00" and c.suffix == "/ 4:00" and c.mode == "regular")
	c = MatchTiming.clock((240 - 20) * 60, "playing", { red = 0, blue = 0 }, cfg)
	check("clock: warns during the last 30 seconds", c.mode == "warning")
	c = MatchTiming.clock(LIMIT + 18 * 60, "playing", { red = 1, blue = 1 }, cfg)
	check("clock: golden goal shows the remaining extra time", c.mode == "overtime" and c.main == "GOL DE ORO"
		and c.suffix == "0:22")
	c = MatchTiming.clock(LIMIT + 60 * 60, "finished", { red = 1, blue = 1 }, cfg)
	check("clock: a finished match freezes at the limit", c.mode == "final" and c.main == "4:00")
	c = MatchTiming.clock(30 * 60, "finished", { red = 5, blue = 0 }, cfg)
	check("clock: mercy finish keeps the time reached", c.mode == "final" and c.main == "0:30")
	local ok = pcall(MatchTiming.config, nil)
	check("timing: config requires rules", ok == false)
end

-- Goals are tinted with the colour of the team that defends them.
do
	check("goal tint: one zone per goal", #scene.goalZones == 2)
	local left, right
	for _, zone in ipairs(scene.goalZones) do
		if zone.side == "left" then
			left = zone
		else
			right = zone
		end
	end
	check("goal tint: red defends the left goal, blue the right",
		left ~= nil and right ~= nil and left.team == "red" and right.team == "blue")
	check("goal tint: zones span the goal mouth and the net depth",
		left.minX == -Profile.Goals.netBackX and left.maxX == Profile.Goals.leftX
		and right.minX == Profile.Goals.rightX and right.maxX == Profile.Goals.netBackX
		and left.maxY == Profile.Goals.halfHeight and left.minY == -Profile.Goals.halfHeight)
	local postsOk = #scene.posts == 4
	for _, post in ipairs(scene.posts) do
		local expected = post.x < 0 and "red" or "blue"
		postsOk = postsOk and post.fill == expected
	end
	check("goal tint: posts wear their defending team's colour", postsOk)
	local mouth = 0
	for _, line in ipairs(scene.lines) do
		if line.id:sub(1, 10) == "goal-mouth" then
			mouth += 1
			check("goal tint: mouth line is a team colour", line.color == "red" or line.color == "blue")
		end
	end
	check("goal tint: both goal mouths are marked", mouth == 2)
end

for _, stripe in ipairs(scene.stripes) do
    check("stripe endpoints remain inside grass: " .. stripe.id,
        stripe.a.x >= scene.grass.minX - 1e-6 and stripe.a.x <= scene.grass.maxX + 1e-6
        and stripe.b.x >= scene.grass.minX - 1e-6 and stripe.b.x <= scene.grass.maxX + 1e-6
        and stripe.a.y >= scene.grass.minY - 1e-6 and stripe.a.y <= scene.grass.maxY + 1e-6
        and stripe.b.y >= scene.grass.minY - 1e-6 and stripe.b.y <= scene.grass.maxY + 1e-6)
end

local goalCurveCount = 0
for _, line in ipairs(scene.lines) do
    if line.layer == "goal" then
        goalCurveCount += 1
    end
    check("non-degenerate line: " .. line.id,
        (line.a.x - line.b.x)^2 + (line.a.y - line.b.y)^2 > 1e-8)
end
check("curved physical goal outlines are sampled", goalCurveCount >= 20)

local layout = Scene.fit(1280, 720)
check("16:9 reference view uses 1.6 px per logical unit", near(layout.scale, 1.6))
local reusableLayout = {}
local firstLayout = Scene.fit(1280, 720, reusableLayout)
local secondLayout = Scene.fit(390, 844, reusableLayout)
check("render layout can be reused without changing the public fit result",
    firstLayout == reusableLayout and secondLayout == firstLayout
        and near(secondLayout.width, 390) and near(secondLayout.height, 844)
        and near(secondLayout.scale, 390 / 700))
local lineX = Scene.toViewport(0, 0, layout, { x = -162.5, y = 0 })
check("camera follow places halfway line at reference x=900", near(lineX, 900))
local centerX, centerY = Scene.toViewport(0, 0, layout, { x = 0, y = 0 })
check("origin is centered for a neutral camera", near(centerX, 640) and near(centerY, 360))
local roundTrip = Scene.toLogical(777, 284, layout, { x = -35, y = 12 })
local roundTripX, roundTripY = Scene.toViewport(roundTrip.x, roundTrip.y, layout, { x = -35, y = 12 })
check("world/screen transform round-trips", near(roundTripX, 777) and near(roundTripY, 284))
local portrait = Scene.fit(390, 844)
check("portrait viewport scales by width without stretching", near(portrait.scale, 390 / 700))
local wide = Scene.fit(1920, 1080)
check("ultrawide layout remains finite", wide.scale > 0 and wide.scale < 3)
local reusableCamera = {}
local firstCamera = Scene.clampCamera(layout, scene.bounds, { x = 10, y = 0 }, reusableCamera)
local secondCamera = Scene.clampCamera(layout, scene.bounds, { x = 25, y = 5 }, reusableCamera)
check("camera clamp can update a caller-owned result without allocating",
    firstCamera == reusableCamera and secondCamera == firstCamera
        and near(secondCamera.x, 20) and near(secondCamera.y, 0))
local nearWall = Scene.clampCamera(layout, scene.bounds, { x = -162.5, y = 0 })
check("camera near a wall stops where the view edge meets the stadium edge",
    near(nearWall.x, -20) and near(nearWall.y, 0))
local insideRange = Scene.clampCamera(layout, scene.bounds, { x = 10, y = 150 })
check("camera follows X inside its range and centres a view taller than the stadium",
    near(insideRange.x, 10) and near(insideRange.y, 0))
local portraitCamera = Scene.clampCamera(portrait, scene.bounds, { x = 400, y = 0 })
check("narrow viewports pan horizontally but never past the stadium edge", near(portraitCamera.x, 70))
local missingCamera = Scene.clampCamera(layout, scene.bounds, nil)
check("missing camera focus defaults to the stadium centre", near(missingCamera.x, 0) and near(missingCamera.y, 0))

-- Exercise the GUI renderer with a fake UI adapter: no Roblox Studio or 3D engine.
local function fakeNode(className)
    local node = { ClassName = className, Children = {} }
    setmetatable(node, {
        __newindex = function(target, key, value)
            if key == "BackgroundColor3" and value == nil then
                error("BackgroundColor3 cannot be nil; use a valid transparent fill color")
            end
            rawset(target, key, value)
            if key == "Parent" and type(value) == "table" and value.Children then
                table.insert(value.Children, target)
            end
        end,
    })
    if className == "Frame" then
        node.AbsoluteSize = { X = 1280, Y = 720 }
    end
    node.Destroy = function(self) self.Destroyed = true end
    return node
end

local fakeUI = {
    new = fakeNode,
    color = function(r, g, b) return { R = r, G = g, B = b } end,
    offset = function(x, y) return { X = x, Y = y } end,
    scale = function(x, y) return { ScaleX = x, ScaleY = y } end,
    vector = function(x, y) return { X = x, Y = y } end,
    circleCorner = { Scale = 1, Offset = 0 },
    strokeBorder = "Border",
    boldFont = "GothamBold",
    siblingZIndex = "Sibling",
}

local fakePlayerGui = { Children = {} }
local renderer = Renderer.new(fakePlayerGui, scene, fakeUI, Scene)
check("GUI renderer creates ScreenGui in PlayerGui", renderer.gui.Parent == fakePlayerGui)
check("GUI renderer creates static grass and stripe layers", renderer.grass ~= nil and #renderer.stripeFrames == #scene.stripes)
check("GUI renderer creates eight reusable player tokens", #renderer.playerTokens == 8)
check("GUI renderer creates one reusable ball token", renderer.ballToken ~= nil)
check("each player token has two tiny reusable recovery-direction strokes",
    renderer.playerTokens[1].assistMarkA.Parent == renderer.playerTokens[1].frame
        and renderer.playerTokens[1].assistMarkB.Parent == renderer.playerTokens[1].frame
        and renderer.playerTokens[1].assistMarkA.BackgroundTransparency > 0.4
        and renderer.playerTokens[1].assistMarkA.BackgroundTransparency < 0.5)
check("recovery direction markers are hidden by default",
    not renderer.playerTokens[1].assistMarkA.Visible and not renderer.playerTokens[1].assistMarkB.Visible)

renderer:render({
    players = {
        [1] = { id = 1, userId = 12345, x = -162.5, y = 0, radius = 15, team = "red", label = "01" },
        [5] = { id = 5, x = -120, y = 20, radius = 15, team = "blue", label = "05" },
    },
    ball = { x = -150, y = 24, radius = 10, visible = true },
    debugLines = {
        { a = { x = -162.5, y = 0 }, b = { x = -150, y = 24 }, color = { 70, 255, 130 }, visible = true },
    },
}, { x = -162.5, y = 0 })

local tokenOne = renderer.playerTokens[1]
local tokenFive = renderer.playerTokens[5]
check("player number is a centered child of its moving disc",
    tokenOne.label.Parent == tokenOne.frame
    and near(tokenOne.label.Position.ScaleX, 0.5)
    and near(tokenOne.label.Position.ScaleY, 0.5)
    and near(tokenOne.label.Size.ScaleX, 0.88)
    and near(tokenOne.label.Size.ScaleY, 0.88))
-- At 1280x720 the view spans 800x450 units, so the camera may only travel x in [-20, 20]:
-- following the player at x=-162.5 is clamped to -20 and the player sits left of centre.
check("static pitch World container follows the clamped camera from the viewport centre",
    near(renderer.world.Position.X, 32) and near(renderer.world.Position.Y, 0))
check("red token is visible and offset from the clamped camera", tokenOne.frame.Visible
    and near(tokenOne.frame.Position.X, 412) and near(tokenOne.frame.Position.Y, 360))
check("blue slot five uses its remote position", tokenFive.frame.Visible
    and near(tokenFive.frame.Position.X, 480) and near(tokenFive.frame.Position.Y, 328))
check("owned player receives a Roblox headshot thumbnail", tokenOne.avatar.Visible
    and tokenOne.avatar.Image == "rbxthumb://type=AvatarHeadShot&id=12345&w=48&h=48")
check("unowned blue slot uses numeric badge without avatar request", not tokenFive.avatar.Visible
    and tokenFive.label.Text == "05")
check("player token diameter matches physical radius", near(tokenOne.frame.Size.X, 48))
check("ball diameter matches physical radius", near(renderer.ballToken.Size.X, 32))
check("absent players remain hidden", renderer.playerTokens[2].frame.Visible == false)
check("debug collision line is represented in GUI", renderer.debugLines[1].Visible)
renderer:render({
    players = {
        [1] = { id = 1, x = -100, y = 0, radius = 15, team = "red", isYou = true,
            breakawayAssist = true, assistTargetSlot = 5 },
        [5] = { id = 5, x = 80, y = 0, radius = 15, team = "blue" },
    },
    ball = { x = 0, y = 0, radius = 10, visible = true },
}, { x = 0, y = 0 })
check("the two-stroke recovery cue points only from the locally assisted player",
    tokenOne.assistMarkA.Visible and tokenOne.assistMarkB.Visible
        and not tokenFive.assistMarkA.Visible and not tokenFive.assistMarkB.Visible)
renderer:render({
    players = {
        [1] = { id = 1, x = -100, y = 0, radius = 15, team = "red", isYou = false,
            breakawayAssist = true, assistTargetSlot = 5 },
        [5] = { id = 5, x = 80, y = 0, radius = 15, team = "blue" },
    },
    ball = { x = 0, y = 0, radius = 10, visible = true },
}, { x = 0, y = 0 })
check("a spectator or another player never sees the recovery cue",
    not tokenOne.assistMarkA.Visible and not tokenOne.assistMarkB.Visible)
renderer:render({
    players = {
        [1] = { id = 1, x = -100, y = 0, radius = 15, team = "red", isYou = true,
            breakawayAssist = false, assistTargetSlot = 5 },
        [5] = { id = 5, x = 80, y = 0, radius = 15, team = "blue" },
    },
    ball = { x = 0, y = 0, radius = 10, visible = true },
}, { x = 0, y = 0 })
check("the recovery cue disappears as soon as no boost is applied",
    not tokenOne.assistMarkA.Visible and not tokenOne.assistMarkB.Visible)
renderer:render({
    players = { [1] = { id = 1, x = 0, y = 0, radius = 15, team = "red", label = "01" } },
    ball = { x = 0, y = 0, radius = 10, visible = true },
}, { x = 0, y = 0 })
check("avatar image is cleared when a slot becomes unowned", not tokenOne.avatar.Visible and tokenOne.avatar.Image == "")
check("center circle keeps 75-unit visual radius", near(renderer.centerCircle.Size.X, 240))
check("center circle stroke is as thick as the pitch lines at this zoom (1.8 units x 1.6)",
    near(renderer.centerCircleStroke.Thickness, 1.8 * 1.6))
renderer:destroy()
check("renderer cleanup destroys its ScreenGui", renderer.gui == nil)

local pitchHost = fakeNode("Frame")
local mountedRenderer = Renderer.new(fakePlayerGui, scene, fakeUI, Scene, pitchHost)
check("stadium renderer can mount inside a menu pitch panel", mountedRenderer.gui == nil
    and mountedRenderer.root.Parent == pitchHost)
mountedRenderer:render({
    players = { [1] = { id = 1, x = 0, y = 0, radius = 15, team = "red", label = "01" } },
    ball = { x = 10, y = 4, radius = 10, visible = true },
}, { x = 0, y = 0 })
Scene.applyTeamTheme(scene, "blackWhite")
mountedRenderer:refreshTeamTheme()
check("global black-white theme recolours the red side charcoal",
    mountedRenderer.playerTokens[1].frame.BackgroundColor3.R == 35
    and mountedRenderer.goalZoneFrames[1].frame.BackgroundColor3.R == 35)
check("global black-white theme recolours the blue side white",
    mountedRenderer.playerTokens[5].frame.BackgroundColor3.R == 232
    and mountedRenderer.goalZoneFrames[2].frame.BackgroundColor3.R == 232)
local blackPost, whitePost
for _, entry in ipairs(mountedRenderer.postFrames) do
    if entry.source.x < 0 then blackPost = entry.frame else whitePost = entry.frame end
end
check("goal posts use the shared black-white team palette",
    blackPost ~= nil and blackPost.BackgroundColor3.R == 35
    and whitePost ~= nil and whitePost.BackgroundColor3.R == 232)
local blackGoalLine, whiteGoalLine
for _, entry in ipairs(mountedRenderer.lineFrames) do
    if entry.source.id == "goal-mouth-left" then blackGoalLine = entry.frame end
    if entry.source.id == "goal-mouth-right" then whiteGoalLine = entry.frame end
end
check("goal mouth lines use the matching global team colours",
    blackGoalLine ~= nil and blackGoalLine.BackgroundColor3.R == 35
    and whiteGoalLine ~= nil and whiteGoalLine.BackgroundColor3.R == 232)
check("black-white theme keeps player numbers readable (white on charcoal, dark on white)",
    mountedRenderer.playerTokens[1].label.TextColor3.R == 255
    and mountedRenderer.playerTokens[5].label.TextColor3.R == 35)
Scene.applyTeamTheme(scene, "redBlue")
mountedRenderer:refreshTeamTheme()
check("red-blue theme returns every number to white",
    mountedRenderer.playerTokens[1].label.TextColor3.R == 255
    and mountedRenderer.playerTokens[5].label.TextColor3.R == 255)
check("mounted menu renderer uses the same stadium geometry", mountedRenderer.grass ~= nil
    and mountedRenderer.ballToken.Visible)
mountedRenderer:destroy()
check("mounted renderer cleanup destroys only its viewport", mountedRenderer.root == nil
    and pitchHost.Destroyed ~= true)


-- Network codec contract for the four-a-side roster.
local commands = {}
for index = 1, 8 do
    commands[index] = { seq = index, tick = index * 2, mask = index % 2 == 0 and 2 or 1 }
end
local encodedInputs = Codec.encodeInput(7, 3, commands)
local decodedInputs = Codec.decodeInput(encodedInputs)
check("4v4 input packet accepts eight command records", decodedInputs ~= nil and #decodedInputs.commands == 8)

local wirePlayers = {}
for slot = 1, Profile.PlayerCount do
    wirePlayers[slot] = {
        id = slot, team = slot <= Profile.PlayersPerTeam and "red" or "blue",
        x = slot * 10, y = -slot * 2, vx = 0.25, vy = -0.5,
        ack = slot, kickCooldown = 0, kickHeld = false, kickArmed = true,
        needsKickRelease = false, collisionMask = Profile.CollisionMasks.player,
        inputMask = 0, ownerUserId = 1000 + slot,
    }
end
local state = {
    coreMode = true, players = wirePlayers, matchPhase = "playing",
    matchId = 21, round = 4, tick = 120, elapsedMatchTicks = 120,
    pauseTicksRemaining = 0, kickoffTeam = nil, winner = nil,
    score = { red = 2, blue = 1 },
    lastTouch = { playerId = 8, team = "blue", kind = "kick", tick = 119 },
    lastGoal = nil, ball = { x = 1.25, y = -2.5, vx = 3, vy = 4 },
}
local encodedState = Codec.encodeState(state)
check("4v4 state packet is 400 bytes", buffer.len(encodedState) == 400)
local decodedState = Codec.decodeState(encodedState, state)
check("4v4 state packet restores all eight players", decodedState ~= nil and #decodedState.players == 8)
check("blue team starts at slot five", decodedState ~= nil and decodedState.player2.id == 5)
check("player eight touch survives network encoding", decodedState ~= nil and decodedState.lastTouch.playerId == 8)
check("player ownership metadata survives bootstrap", decodedState ~= nil and decodedState.players[8].ownerUserId == 1008)
local invalid = table.clone(state)
invalid.players = table.clone(wirePlayers)
invalid.players[9] = table.clone(wirePlayers[8])
invalid.players[10] = table.clone(wirePlayers[8])
local acceptedLegacyTen = pcall(function() Codec.encodeState(invalid) end)
check("legacy ten-player state is rejected", not acceptedLegacyTen)



-- Verify 60 Hz rendering remains interpolated when one unreliable state packet is lost.
local function presentationState(tick, phase, ballPosition, ballVelocity)
    local players = {}
    for slot = 1, Profile.PlayerCount do
        local velocity = slot * 60
        players[slot] = {
            x = tick * slot,
            y = 0,
            vx = slot,
            vy = 0,
        }
    end
    return {
        matchId = 88,
        round = 1,
        tick = tick,
        matchPhase = phase or "playing",
        coreMode = true,
        ball = { x = ballPosition or tick, y = 0, vx = ballVelocity or 1, vy = 0 },
        player = { x = tick, y = 0, vx = 1, vy = 0 },
        player2 = { x = tick * 2, y = 0, vx = 2, vy = 0 },
        players = players,
    }
end

local presentation = SnapshotBuffer.new()
presentation:push(presentationState(-2), 0)
presentation:sample(0)
presentation:sample(1 / 60)
presentation:push(presentationState(0), 2 / 60)
presentation:sample(2 / 60)
presentation:sample(3 / 60)
-- Tick 1 is absent: the client must still render the midpoint of ticks 0 and 2.
presentation:push(presentationState(2), 4 / 60)
presentation:sample(4 / 60)
local interpolated, interpolationStatus = presentation:sample(5 / 60)
check("60 Hz rendering interpolates the midpoint across a two-tick delivery gap",
    interpolated ~= nil and near(interpolated.ball.x, 1))
check("all eight player poses interpolate between server states",
    interpolated ~= nil and near(interpolated.players[5].x, 5)
    and near(interpolated.players[8].x, 8))
check("ball and player velocities are used as cubic Hermite tangents",
    interpolated ~= nil and near(interpolated.player2.x, 2))
check("presentation reports actual render cadence and source cadence",
    interpolationStatus ~= nil and interpolationStatus.renderFps > 55
    and interpolationStatus.renderFps < 65 and near(interpolationStatus.sourceRateHz, 30))
check("live presentation identifies the Hermite interpolation mode",
    interpolationStatus ~= nil and interpolationStatus.interpolation == "cubic-hermite")
check("presentation holds two ticks so the cursor does not pin to the newest packet",
    interpolationStatus ~= nil and near(interpolationStatus.delayMs, 2000 / 60, 1e-3))

local function sampleBufferedMidpoint(buffer, startState, endState)
    local seed = presentationState(startState.tick - 2, startState.matchPhase)
    seed.ball = {
        x = startState.ball.x,
        y = startState.ball.y,
        vx = startState.ball.vx,
        vy = startState.ball.vy,
    }
    buffer:push(seed, 0)
    buffer:sample(0)
    buffer:sample(1 / 60)
    buffer:push(startState, 2 / 60)
    buffer:sample(2 / 60)
    buffer:sample(3 / 60)
    buffer:push(endState, 4 / 60)
    buffer:sample(4 / 60)
    return buffer:sample(5 / 60)
end

local easingPresentation = SnapshotBuffer.new()
local easingStart = presentationState(0)
easingStart.ball.x, easingStart.ball.vx = 0, 0
local easingEnd = presentationState(2)
easingEnd.ball.x, easingEnd.ball.vx = 2, 2
local eased = sampleBufferedMidpoint(easingPresentation, easingStart, easingEnd)
check("Hermite interpolation preserves acceleration instead of forcing linear motion",
    eased ~= nil and near(eased.ball.x, 0.5))

local boundedPresentation = SnapshotBuffer.new()
local boundedStart = presentationState(0)
boundedStart.ball.x, boundedStart.ball.vx = 0, -3
local boundedEnd = presentationState(2)
boundedEnd.ball.x, boundedEnd.ball.vx = 2, 3
local bounded = sampleBufferedMidpoint(boundedPresentation, boundedStart, boundedEnd)
-- A reversal is drawn as the two straight legs it really was (out to the turn, back), which can pass the
-- endpoints by at most the excursion bound (a quarter of speed * duration = 1.5 here); never a spline loop.
check("collision-direction changes cannot create large spline overshoot",
    bounded ~= nil and bounded.ball.x >= -1.5 and bounded.ball.x <= 3.5)

local kickoffPresentation = SnapshotBuffer.new()
local kickoffStart = presentationState(0, "kickoff")
local kickoffEnd = presentationState(2, "kickoff")
local kickoffPose = sampleBufferedMidpoint(kickoffPresentation, kickoffStart, kickoffEnd)
check("kickoff and non-playing phases are interpolated instead of packet-stepped",
    kickoffPose ~= nil and near(kickoffPose.ball.x, 1))

local roster = {}
local joinOrder = {}
for player = 1, 8 do
    local slot = RosterAllocator.nextSlot(roster, 8, 4)
    joinOrder[player] = slot
    roster[slot] = 5000 + player
end
check("4v4 allocator alternates teams while counts are tied",
    joinOrder[1] == 1 and joinOrder[2] == 5 and joinOrder[3] == 2 and joinOrder[4] == 6)
check("4v4 allocator fills exactly four red and four blue slots",
    joinOrder[5] == 3 and joinOrder[6] == 7 and joinOrder[7] == 4 and joinOrder[8] == 8)
check("4v4 allocator rejects a ninth player without overwriting owners",
    RosterAllocator.nextSlot(roster, 8, 4) == nil and roster[1] == 5001 and roster[8] == 5008)
local unbalancedRoster = { [1] = 7001, [2] = 7002 }
check("4v4 allocator fills the smaller team first",
    RosterAllocator.nextSlot(unbalancedRoster, 8, 4) == 5)

local mockDisc = {
    x = 90, y = 40, vx = 4, vy = -3,
    ownerUserId = nil, enabled = false,
    kickHeld = true, kickArmed = true, kickCooldown = 2,
}
RosterAllocator.activate(mockDisc, 9876)
check("allocated player disc becomes active and owner-bound",
    mockDisc.enabled and mockDisc.ownerUserId == 9876)
local studioMockDisc = { ownerUserId = nil, enabled = false }
local studioActivationOk = pcall(RosterAllocator.activate, studioMockDisc, -1)
check("Roblox Studio local-server IDs can own active player discs",
    studioActivationOk and studioMockDisc.enabled and studioMockDisc.ownerUserId == -1)
RosterAllocator.deactivate(mockDisc, { x = -150, y = 0 })
check("released player disc is inactive, stopped and returned to spawn",
    not mockDisc.enabled and mockDisc.ownerUserId == nil
    and mockDisc.vx == 0 and mockDisc.vy == 0
    and mockDisc.x == -150 and mockDisc.y == 0
    and not mockDisc.kickHeld and not mockDisc.kickArmed and mockDisc.kickCooldown == 0)

local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")
local inactiveWorld = Core.newWorld({ useBounds = false })
local testBall = Core.addDisc(inactiveWorld, { id = "ball", kind = "ball", x = 0, y = 0, radius = 10, invMass = 1 })
local emptySlot = Core.addDisc(inactiveWorld, {
    id = 1, kind = "player", x = 0, y = 0, radius = 15, invMass = 1,
    enabled = false,
})
Core.stepWorld(inactiveWorld, {})
check("unoccupied disabled slot cannot push the ball", testBall.x == 0 and testBall.y == 0)
emptySlot.enabled = true
local _, playerBallEvents = Core.stepWorld(inactiveWorld, {})
local foundPlayerBallContact = false
for _, event in ipairs(playerBallEvents) do
    foundPlayerBallContact = foundPlayerBallContact
        or (event.kind == "discContact" and event.discA == "ball" and event.discB == emptySlot.id)
        or (event.kind == "discContact" and event.discB == "ball" and event.discA == emptySlot.id)
end
check("occupied enabled player disc participates in physical collision",
    testBall.x ~= 0 or testBall.y ~= 0)
check("PhysicsCore emits a real discContact event for a player touching the ball",
    foundPlayerBallContact)

-- Breakaway recovery assist: the carrier must be proven by a recent physical touch.
local Assist = Profile.BreakawayAssist
local function assistWorld(options)
    options = options or {}
    local config = { useBounds = false, solverMode = "classicDiscrete" }
    if not options.disabled then
        config.breakawayAssist = Assist
    end
    local w = Core.newWorld(config)
    local m = options.mirror and -1 or 1
    local carrierTeam, defenderTeam = options.mirror and "blue" or "red", options.mirror and "red" or "blue"
    local carrierX = options.carrierX or -60
    local carrierVx = options.carrierVx == nil and 2.4 or options.carrierVx
    local ball = Core.addDisc(w, { id = "ball", kind = "ball", x = m * (options.ballX or -35.2), y = 0,
        vx = m * (options.ballVx == nil and carrierVx or options.ballVx),
        radius = 10, invMass = 1, damping = 0.99, kickable = true })
    local function player(id, team, x, y, vx)
        return Core.addDisc(w, { id = id, kind = "player", team = team, x = m * x, y = y, vx = m * (vx or 0),
            radius = 15, invMass = 0.5, damping = 0.96, acceleration = 0.1, kickAcceleration = 0.07,
            kickStrength = 5 })
    end
    local carrier = player(1, carrierTeam, carrierX, 0, carrierVx)
    local defenders = {}
    local defenderVx = options.defenderVx == nil and 2.4 or options.defenderVx
    for index, spec in ipairs(options.defenders or { { -100, 0 }, { -180, 40 }, { -210, -60 }, { -230, 10 } }) do
        defenders[index] = player(4 + index, defenderTeam, spec[1], spec[2], defenderVx)
    end
    if options.confirmedContact ~= false then
        -- Let the real collision pipeline establish lastTouch; don't inject a synthetic owner.
        Core.stepWorld(w, {})
    end
    if options.touchKind then
        w.lastTouch = { playerId = carrier.id, team = carrier.team, tick = w.tick, kind = options.touchKind }
    end
    if options.touchAge and w.lastTouch then
        w.lastTouch.tick = w.tick - options.touchAge
    end
    if options.touchTeam and w.lastTouch then
        w.lastTouch.team = options.touchTeam
    end
    return w, carrier, defenders, ball
end
local function nearestBoost(options)
    local w, _, defenders = assistWorld(options)
    local found = Core.computeBreakawayAssist(w)
    return found and found[defenders[1]] and found[defenders[1]].boost or 0
end

local breakaway, carrier, breakawayDefenders = assistWorld()
check("the physics pipeline records the actual player-ball contact as lastTouch",
    breakaway.lastTouch ~= nil and breakaway.lastTouch.kind == "contact"
        and breakaway.lastTouch.playerId == carrier.id)
local help = Core.computeBreakawayAssist(breakaway)
check("a confirmed carrier through on goal gets the configured cap when recovery conditions are ideal",
    help ~= nil and help[breakawayDefenders[1]] ~= nil
        and near(help[breakawayDefenders[1]].boost, Assist.maxBoost, 1e-5))
check("only the nearest one or two beaten defenders are candidates",
    help[breakawayDefenders[3]] == nil and help[breakawayDefenders[4]] == nil)
check("the recovery vector points from chaser to confirmed carrier",
    near(help[breakawayDefenders[1]].x, 1, 1e-9)
        and near(help[breakawayDefenders[1]].y, 0, 1e-9)
        and help[breakawayDefenders[1]].carrierId == carrier.id)
check("re-evaluating unchanged possession data is deterministic",
    Core.computeBreakawayAssist(breakaway)[breakawayDefenders[1]].boost == help[breakawayDefenders[1]].boost)

local second = assistWorld({ defenders = { { -100, 0 }, { -95, -25 }, { -230, 70 }, { -250, -70 } } })
local secondHelp = Core.computeBreakawayAssist(second)
local firstChaser, secondChaser = second.discById["number:5"], second.discById["number:6"]
check("the second chaser receives only the configured fraction of the first chaser's boost",
    secondHelp ~= nil and secondHelp[firstChaser] ~= nil and secondHelp[secondChaser] ~= nil
        and near(secondHelp[secondChaser].boost, Assist.secondChaserFactor * secondHelp[firstChaser].boost, 1e-9))

local mirrored, _, mirroredDefenders = assistWorld({ mirror = true })
local mirroredHelp = Core.computeBreakawayAssist(mirrored)
check("the recovery logic mirrors correctly for blue attacking the left goal",
    mirroredHelp ~= nil and near(mirroredHelp[mirroredDefenders[1]].boost, help[breakawayDefenders[1]].boost, 1e-9)
        and near(mirroredHelp[mirroredDefenders[1]].x, -1, 1e-9))

local kickoffWorld = Core.newWorld({ useBounds = false, breakawayAssist = Assist })
Core.addDisc(kickoffWorld, { id = "ball", kind = "ball", radius = 10, invMass = 1 })
for slot = 1, Profile.PlayerCount do
    Core.addDisc(kickoffWorld, { id = slot, kind = "player", team = slot <= Profile.PlayersPerTeam and "red" or "blue",
        x = Profile.SpawnPoints[slot].x, y = Profile.SpawnPoints[slot].y, radius = 15, invMass = 0.5 })
end
check("kickoff formation without a confirmed touch never activates recovery",
    Core.computeBreakawayAssist(kickoffWorld) == nil)
check("a nearby player is not treated as carrier without a real touch",
    Core.computeBreakawayAssist((assistWorld({ confirmedContact = false }))) == nil)
check("a kick is a deliberate release and cannot establish a controlled carry",
    Core.computeBreakawayAssist((assistWorld({ touchKind = "kick" }))) == nil)
check("a touch from the opposite team cannot be assigned to this carrier",
    Core.computeBreakawayAssist((assistWorld({ touchTeam = "blue" }))) == nil)
check("an expired physical contact is not possession",
    Core.computeBreakawayAssist((assistWorld({ touchAge = Assist.contactFreshTicks + 1 }))) == nil)
check("a ball rapidly separating from the carrier is treated as released",
    Core.computeBreakawayAssist((assistWorld({ ballVx = 7 }))) == nil)
check("a loose ball remains ineligible even when the attackers have a clear lane",
    Core.computeBreakawayAssist((assistWorld({ ballX = 60 }))) == nil)
check("a defender still goal-side of the carrier means no breakaway",
    Core.computeBreakawayAssist((assistWorld({ defenders = { { -100, 0 }, { -10, 80 }, { -210, -60 }, { -230, 10 } } }))) == nil)
check("passing the last defender by only a few units is not enough",
    Core.computeBreakawayAssist((assistWorld({ defenders = { { -66, 90 }, { -100, 0 }, { -210, -60 }, { -230, 10 } } }))) == nil)
check("no recovery once the carrier is close to goal",
    Core.computeBreakawayAssist((assistWorld({ carrierX = 300, ballX = 325 }))) == nil)
check("a carrier not running toward goal is not eligible",
    Core.computeBreakawayAssist((assistWorld({ carrierVx = 0 }))) == nil)
check("a hopeless gap remains the attacker's reward",
    Core.computeBreakawayAssist((assistWorld({ defenders = { { -200, 0 }, { -230, 40 }, { -260, -60 }, { -280, 10 } } }))) == nil)
check("the assist remains opt-in",
    Core.computeBreakawayAssist((assistWorld({ disabled = true }))) == nil)
check("a malformed assist configuration is rejected",
    not pcall(Core.newWorld, { breakawayAssist = {} }))
check("the sealed showcase core does not contain the live assist",
    SealedCore.computeBreakawayAssist == nil)

-- A new real contact can activate recovery immediately; there is no artificial cooldown.
local renewed = assistWorld({ confirmedContact = false })
check("no recovery before the ball has actually touched a player",
    Core.computeBreakawayAssist(renewed) == nil)
Core.stepWorld(renewed, {})
check("the first newly-confirmed physical contact can activate recovery on the next physics tick",
    renewed.lastTouch ~= nil and renewed.lastTouch.kind == "contact"
        and Core.computeBreakawayAssist(renewed) ~= nil)

-- A great break is protected: the larger the distance from the last defender, the less help.
local previousBoost, monotonicallyLess = math.huge, true
-- Start beyond the full line-margin threshold. A defender at exactly 40 units is
-- fractionally under that boundary after the physical contact correction.
for gap = 55, 120, 5 do
    local boost = nearestBoost({ defenders = { { -60 - gap, 0 }, { -300, 60 }, { -320, -60 }, { -340, 10 } } })
    monotonicallyLess = monotonicallyLess and boost <= previousBoost + 1e-12
    previousBoost = boost
end
local narrow = nearestBoost({ defenders = { { -100, 0 }, { -300, 60 }, { -320, -60 }, { -340, 10 } } })
local wide = nearestBoost({ defenders = { { -150, 0 }, { -300, 60 }, { -320, -60 }, { -340, 10 } } })
local huge = nearestBoost({ defenders = { { -180, 0 }, { -300, 60 }, { -320, -60 }, { -340, 10 } } })
check("a larger clean break never earns the chaser more assistance", monotonicallyLess)
check("a narrow break gets more recovery than a wide or decisive break",
    near(narrow, Assist.maxBoost, 1e-5) and wide > 0 and wide < narrow * 0.5 and huge == 0)

-- The defender must already be moving toward the carrier and must also aim their actual input there.
check("a stationary defender gets no recovery",
    nearestBoost({ defenderVx = 0 }) == 0)
check("a defender still running away gets no recovery",
    nearestBoost({ defenderVx = -2.4 }) == 0)
check("a half-committed defender receives half the capped effect",
    near(nearestBoost({ defenderVx = 1.25 }), Assist.maxBoost * 0.5, 1e-9))

local appliedWorld, _, appliedDefenders = assistWorld()
local appliedChaser = appliedDefenders[1]
Core.stepWorld(appliedWorld, { [appliedChaser.id] = { x = 1, y = 0 } })
local actualCue = appliedWorld.lastBreakawayAssistApplied[appliedChaser.id]
check("the recovery cue records only a positive acceleration that survived the speed cap",
    actualCue ~= nil and actualCue.carrierId == 1 and actualCue.strength > 0)
local sidewaysWorld, _, sidewaysDefenders = assistWorld()
Core.stepWorld(sidewaysWorld, { [sidewaysDefenders[1].id] = { x = 0, y = 1 } })
check("a sideways input receives no acceleration and creates no recovery cue",
    sidewaysWorld.lastBreakawayAssistApplied[sidewaysDefenders[1].id] == nil)
local retreatWorld, _, retreatDefenders = assistWorld()
Core.stepWorld(retreatWorld, { [retreatDefenders[1].id] = { x = -1, y = 0 } })
check("a defender steering away receives no acceleration and no recovery cue",
    retreatWorld.lastBreakawayAssistApplied[retreatDefenders[1].id] == nil)
local cappedWorld, _, cappedDefenders = assistWorld()
cappedDefenders[1].maxSpeed = cappedDefenders[1].vx
Core.stepWorld(cappedWorld, { [cappedDefenders[1].id] = { x = 1, y = 0 } })
check("the visual cue stays off when the speed cap cancels the entire extra acceleration",
    cappedWorld.lastBreakawayAssistApplied[cappedDefenders[1].id] == nil)

-- Physical effect over time: a chaser gains only while still in control conditions and actively pursuing.
local function chaseSpeed(disabled, inputX, ticks, startVx)
    local w, carrier, defenders, ball = assistWorld({ disabled = disabled, defenders = { { -110, 0 }, { -180, 40 },
        { -210, -60 }, { -230, 10 } } })
    local chaser = defenders[1]
    chaser.vx = startVx or 2.4
    for _ = 1, ticks do
        ball.x, ball.y, ball.vx, ball.vy = carrier.x + 25, carrier.y, 2.4, 0
        Core.stepWorld(w, { [carrier.id] = { x = 1, y = 0 }, [chaser.id] = { x = inputX, y = 0 } })
    end
    return chaser.vx, carrier.vx
end
local baseSpeed, baseCarrier = chaseSpeed(true, 1, 30)
local assistedSpeed, assistedCarrier = chaseSpeed(false, 1, 30)
check("a committed chaser accelerates more only while the break remains recoverable",
    assistedSpeed > baseSpeed + 0.2 and assistedSpeed <= baseSpeed * (1 + Assist.maxBoost) + 1e-9)
check("running away from the carrier gets no extra acceleration",
    near(chaseSpeed(false, -1, 30), chaseSpeed(true, -1, 30), 1e-9))
check("the attacker's own movement is unchanged by the defender's recovery",
    near(assistedCarrier, baseCarrier, 1e-9))
check("the defender still has to build normal running speed before recovery applies",
    near(chaseSpeed(false, 1, 5, 0), chaseSpeed(true, 1, 5, 0), 1e-9))

-- Team selection: a requested side is honoured, and a full side is never overflowed.
local choice = {}
check("chosen blue side receives the first blue slot", RosterAllocator.nextSlot(choice, 8, 4, "blue") == 5)
check("chosen red side receives the first red slot", RosterAllocator.nextSlot(choice, 8, 4, "red") == 1)
choice[1], choice[2], choice[3], choice[4] = 1, 2, 3, 4
check("full chosen side is rejected even with free rival slots",
    RosterAllocator.nextSlot(choice, 8, 4, "red") == nil and RosterAllocator.nextSlot(choice, 8, 4, "blue") == 5)
check("unknown team names are refused", not pcall(RosterAllocator.nextSlot, choice, 8, 4, "green"))

-- The menu showcase is generated by fixed-tick 4v4 gameplay physics, not authored poses or video.
check("playbook offers at least six distinct moves", #Plays >= 6)
local first = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, 1)
check("showcase replays are cached per play and run at the 60 Hz physics tick",
    first == MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, 1 + #Plays)
    and first.tickRate == 60)

for index, play in ipairs(Plays) do
    local replay = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, index)
    local report = replay.report
    print(string.format("SHOWCASE %s goal=%s actions=%d/%d opponent=%d stray=%d seconds=%.2f", play.id,
        tostring(report.goal), report.completed, report.actions, report.opponentTouches, report.strayTouches,
        replay.duration))
    check(play.id .. ": the scripted move ends in a goal", report.goal)
    check(play.id .. ": every touch of the move happens in order", report.completed == report.actions)
    check(play.id .. ": no defender or unplanned teammate deflects it",
        report.opponentTouches == 0 and report.strayTouches == 0)
    check(play.id .. ": brisk enough for a menu highlight", replay.duration > 3 and replay.duration < 12)
    check(play.id .. ": defenders actually contest the ball", report.closestOpponent < 60)

    local continuous, inside = true, true
    local travelled = table.create(8, 0)
    for tick = 2, #replay.frames do
        local before, after = replay.frames[tick - 1], replay.frames[tick]
        for slot = 1, 8 do
            local dx = after[slot * 2 - 1] - before[slot * 2 - 1]
            local dy = after[slot * 2] - before[slot * 2]
            local step = math.sqrt(dx * dx + dy * dy)
            travelled[slot] += step
            -- Top running speed is 2.4 units per tick; contacts add a small correction.
            continuous = continuous and step < 4
            inside = inside and math.abs(after[slot * 2 - 1]) <= 420 and math.abs(after[slot * 2]) <= 200
        end
        local bx, by = after[17] - before[17], after[18] - before[18]
        continuous = continuous and math.sqrt(bx * bx + by * by) < 12
        inside = inside and math.abs(after[17]) <= 420 and math.abs(after[18]) <= 200
    end
    check(play.id .. ": nothing teleports between physics ticks", continuous)
    check(play.id .. ": players and ball stay inside the stadium", inside)
    local everyoneMoves = true
    for slot = 1, 8 do
        everyoneMoves = everyoneMoves and travelled[slot] > 25
    end
    check(play.id .. ": all eight bots move during the play", everyoneMoves)

    local clearStart = true
    local initial = replay.frames[1]
    for slot = 1, 8 do
        local dx, dy = initial[slot * 2 - 1] - initial[17], initial[slot * 2] - initial[18]
        clearStart = clearStart and math.sqrt(dx * dx + dy * dy) >= 25
    end
    check(play.id .. ": nobody starts on top of the ball", clearStart)

    -- A bank pass must really come off the wall before the next touch.
    for order, action in ipairs(play.actions) do
        if action.bank then
            local kicked, collected = nil, nil
            local count = 0
            for _, kick in ipairs(replay.kicks) do
                count += 1
                local passIndex = 0
                for earlier = 1, order do
                    if play.actions[earlier].kind ~= "dribble" then
                        passIndex += 1
                    end
                end
                if count == passIndex then
                    kicked = kick.tick
                elseif count == passIndex + 1 then
                    collected = kick.tick
                end
            end
            local banked = false
            for tick = kicked or 1, collected or 1 do
                banked = banked or replay.frames[tick + 1][18] * action.bank > 159
            end
            check(play.id .. ": the bank pass rebounds off the wall", banked)
        end
    end
end

local poseA = MenuPreview.sample(first, 1.25)
local poseB = MenuPreview.sample(first, 1.25 + 1 / 120)
check("menu preview samples smoothly between 60 Hz physics ticks",
    math.abs(poseA.ball.x - poseB.ball.x) + math.abs(poseA.ball.y - poseB.ball.y) < 6)
check("sampled pose holds a full 4v4 and a ball trail",
    #poseA.players == 8 and poseA.players[1].team == "red" and poseA.players[5].team == "blue" and #poseA.trail > 0)

local BallSoundGate = require("../../src/ReplicatedStorage/HaxballLab/BallSoundGate")
local impactShow = MenuPreview.newShow(SealedCore, SealedProfile, SealedReference, Plays, BallSoundGate)
local firstReplayKick = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, 1).kicks[1]
local showcaseKick = nil
for _ = 1, 60 * 12 do
    local _, info = impactShow:advance(1 / 60)
    for _, impact in ipairs(info.ballImpacts or {}) do
        if impact.impactType == "kick" then
            showcaseKick = impact
            break
        end
    end
    if showcaseKick then break end
end
check("menu showcase emits audio metadata for an actual physics kick",
    showcaseKick ~= nil and showcaseKick.tick == firstReplayKick.tick
    and showcaseKick.ballSpeed > 0)
local _, nextImpactFrame = impactShow:advance(1 / 60)
local sameKickRepeated = false
for _, impact in ipairs(nextImpactFrame.ballImpacts or {}) do
    sameKickRepeated = sameKickRepeated
        or (impact.tick == showcaseKick.tick and impact.playIndex == showcaseKick.playIndex)
end
check("the same showcase physics kick is not emitted twice",
    not sameKickRepeated)

local touchPlayIndex, expectedShowcaseTouch = nil, nil
for index in ipairs(Plays) do
    local replay = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, index)
    local gate = BallSoundGate.new()
    for _, impact in ipairs(replay.ballImpacts or {}) do
        if impact.impactType == "kick" then
            gate:Kick(impact.tick)
        elseif gate:Touch(impact.slot, impact.tick, impact.approach, impact.ballSpeed) then
            touchPlayIndex, expectedShowcaseTouch = index, impact
            break
        end
    end
    if touchPlayIndex then break end
end
check("showcase replay contains a touch the sound gate lets through",
    touchPlayIndex ~= nil and expectedShowcaseTouch ~= nil)

local touchShow = MenuPreview.newShow(SealedCore, SealedProfile, SealedReference, Plays, BallSoundGate)
if touchPlayIndex then touchShow:select(touchPlayIndex) end
local showcaseTouch = nil
for _ = 1, 60 * 12 do
    local _, info = touchShow:advance(1 / 60)
    for _, impact in ipairs(info.ballImpacts or {}) do
        if impact.impactType == "touch" then
            showcaseTouch = impact
            break
        end
    end
    if showcaseTouch then break end
end
check("menu showcase emits audio metadata for an actual dribble/contact touch",
    showcaseTouch ~= nil and expectedShowcaseTouch ~= nil
    and showcaseTouch.tick == expectedShowcaseTouch.tick)

local mirroredIndex = nil
for index, play in ipairs(Plays) do
    if play.mirror then
        mirroredIndex = index
        break
    end
end
check("some highlights belong to the blue side", mirroredIndex ~= nil)
local mirrored = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, mirroredIndex)
local mirroredPose = MenuPreview.sample(mirrored, 0)
check("a mirrored play flips the pitch and swaps shirt colours",
    near(mirroredPose.ball.x, -mirrored.frames[1][17])
    and mirroredPose.players[5].team == "blue" and near(mirroredPose.players[5].x, -mirrored.frames[1][1]))

-- Over every highlight: each kick is heard, and resting or pushing contacts do not rattle.
local kicksHeard, kicksPlayed, touchesHeard, contactsPlayed, showSeconds = 0, 0, 0, 0, 0
for index in ipairs(Plays) do
    local replay = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, index)
    local heard = MenuPreview.newShow(SealedCore, SealedProfile, SealedReference, Plays, BallSoundGate)
    heard:select(index)
    local lastKickTick = -math.huge
    for _, impact in ipairs(replay.ballImpacts) do
        if impact.impactType ~= "kick" then
            contactsPlayed += 1
        elseif impact.tick - lastKickTick >= BallSoundGate.CooldownTicks then
            kicksPlayed += 1
            lastKickTick = impact.tick
        end
    end
    showSeconds += replay.duration
    while heard.index == index do
        local _, info = heard:advance(1 / 60)
        for _, impact in ipairs(info.ballImpacts) do
            if impact.impactType == "kick" then kicksHeard += 1 else touchesHeard += 1 end
        end
    end
end
check("every showcase kick is audible", kicksPlayed > 0 and kicksHeard == kicksPlayed)
check("showcase touch sounds are a fraction of the raw contacts",
    touchesHeard > 0 and touchesHeard < contactsPlayed / 2 and touchesHeard / showSeconds < 3.5)

local show = MenuPreview.newShow(SealedCore, SealedProfile, SealedReference, Plays, BallSoundGate)
local visited, wrapped, goalsShown = {}, false, 0
local hadGoal = false
for _ = 1, 60 * 90 do
    local _, info = show:advance(1 / 60)
    if info.goal and not hadGoal then
        goalsShown += 1
    end
    hadGoal = info.goal
    if visited[#Plays] and info.index == 1 then
        wrapped = true
        break
    end
    visited[info.index] = true
end
check("the showcase plays every move, celebrates each goal and loops",
    wrapped and #visited == #Plays and goalsShown == #Plays)
show:select(3)
local _, selected = show:advance(0)
check("a play can be selected directly and starts covered by the fade", selected.index == 3 and selected.cover == 1)

local trailHost = fakeNode("Frame")
local trailRenderer = Renderer.new(fakePlayerGui, scene, fakeUI, Scene, trailHost)
trailRenderer.fitWholePitch = true
trailRenderer:render(MenuPreview.sample(first, 2), { x = 0, y = 0 })
check("spectator view fits the whole stadium", near(trailRenderer.lastScale, math.min(1280 / 840, 720 / 400)))
check("spectator view draws the ball trail", trailRenderer.trailTokens ~= nil and #trailRenderer.trailTokens > 0)
local firstTrailToken = trailRenderer.trailTokens[1]
local firstTrailState = trailRenderer.trailTokenState[1]
check("ball trail render caches are kept outside Roblox Frame instances",
    firstTrailState ~= nil and type(firstTrailState.diameter) == "number"
        and type(firstTrailState.transparency) == "number"
        and firstTrailToken.diameter == nil and firstTrailToken.transparency == nil)
local emptyTrailPose = MenuPreview.sample(first, 2)
emptyTrailPose.trail = nil
trailRenderer:render(emptyTrailPose, { x = 0, y = 0 })
local trailCleared = true
for _, trailToken in ipairs(trailRenderer.trailTokens) do
    if trailToken.Visible then
        trailCleared = false
        break
    end
end
check("ball trail hides pooled tokens when a later frame has no trail", trailCleared)
trailRenderer:destroy()

-- The showcase physics is sealed: rewriting the live physics must not move a single disc in a demo.
local sealedScene = Scene.build(SealedProfile, SealedReference)
check("the sealed pitch can still be drawn with a full 4v4 roster",
    #sealedScene.posts == 4 and sealedScene.playerCount == 8)
check("sealed modules are separate copies of the live ones",
    SealedCore ~= Core and SealedProfile ~= Profile and SealedReference ~= Reference)

local function sameFrames(a, b)
    if #a.frames ~= #b.frames then
        return false
    end
    for tick, frame in ipairs(a.frames) do
        for value = 1, 20 do
            if frame[value] ~= b.frames[tick][value] then
                return false
            end
        end
    end
    return true
end

local active = Profile.PhysicsBaseline.active
active.player.acceleration = 0.2
active.player.damping = 0.9
active.player.kickStrength = 9
active.ball.damping = 0.95
active.ball.invMass = 0.5
active.kickRangeExtra = 12
Profile.PlayerCount, Profile.PlayersPerTeam = 6, 3
for _, plane in ipairs(Reference.planes) do
    plane.bCoef = 1
end
for _, post in ipairs(Reference.posts) do
    post.radius = 20
end
Core.newWorld = function()
    error("the showcase must not use the live physics core")
end
Core.stepWorld = Core.newWorld
Core.addDisc = Core.newWorld

for index, play in ipairs(Plays) do
    local before = MenuPreview.getReplay(SealedCore, SealedProfile, SealedReference, Plays, index)
    local after = MenuPreview.simulate(SealedCore, SealedProfile, SealedReference, play)
    check(play.id .. ": identical after the live physics changes", after.report.goal and sameFrames(before, after))
end


-- Shop cosmetics and the "TÚ" marker on player tokens ------------------------------------------------------------
local CosmeticArt = require("../../src/ReplicatedStorage/HaxballLab/CosmeticArt")
Renderer.CosmeticArt = CosmeticArt
local cosmeticRenderer = Renderer.new(fakePlayerGui, scene, fakeUI, Scene)
local function countParts(holder)
    local n = 0
    for _, child in ipairs(holder.Children) do
        if child.Name == "CosmeticPart" and not child.Destroyed and child.Visible ~= false then
            n += 1
        end
    end
    return n
end
local function cosmeticFrame(cosmetic, isYou)
    return {
        players = {
            [1] = { id = 1, userId = 1, x = -100, y = 0, radius = 15, team = "red", label = "01", cosmetic = cosmetic, isYou = isYou },
            [5] = { id = 5, x = 100, y = 0, radius = 15, team = "blue", label = "05" },
        },
        ball = { x = 0, y = 0, radius = 10, visible = true },
    }
end
cosmeticRenderer:render(cosmeticFrame(nil, false), { x = 0, y = 0 })
local cosmeticToken = cosmeticRenderer.playerTokens[1]
check("every token has a cosmetic holder above its disc", cosmeticToken.cosmeticHolder ~= nil and cosmeticToken.cosmeticHolder.Parent == cosmeticToken.frame)
check("no cosmetic means nothing is drawn", countParts(cosmeticToken.cosmeticHolder) == 0 and cosmeticToken.youTag.Visible == false)
cosmeticRenderer:render(cosmeticFrame("crown", true), { x = 0, y = 0 })
check("a worn crown draws all of its parts", countParts(cosmeticToken.cosmeticHolder) == CosmeticArt.frameCount("crown"))
check("only the marked disc shows the TÚ tag", cosmeticToken.youTag.Visible == true and cosmeticRenderer.playerTokens[5].youTag.Visible == false)
check("the holder draws above the number and below the bot tag", cosmeticToken.cosmeticHolder.ZIndex > cosmeticToken.label.ZIndex and cosmeticToken.cosmeticHolder.ZIndex < cosmeticToken.botTag.ZIndex)
cosmeticRenderer:render(cosmeticFrame("santa", true), { x = 0, y = 0 })
check("swapping the cosmetic replaces the parts", countParts(cosmeticToken.cosmeticHolder) == CosmeticArt.frameCount("santa"))
cosmeticRenderer:render(cosmeticFrame(nil, false), { x = 0, y = 0 })
check("taking the cosmetic off clears it", countParts(cosmeticToken.cosmeticHolder) == 0 and cosmeticToken.youTag.Visible == false)
local partCount = countParts(cosmeticToken.cosmeticHolder)
cosmeticRenderer:render(cosmeticFrame("nonsense", false), { x = 0, y = 0 })
check("an unknown cosmetic id draws nothing", countParts(cosmeticToken.cosmeticHolder) == partCount)

-- Tiny 13 px shop discs should not allocate decorative layers that render below half a pixel.
-- ShopPanel's UIScale is applied after its rows are built. Exercise both an unmeasured holder
-- and the misleading non-zero pre-fit size so the minimum 0.4 scale is always respected.
local thumbnailsRenderable = true
local thumbnailsKeepVisibleArt = true
local thumbnailCosmeticCount = 0
local thumbnailCulledParts = 0
for _, absoluteSize in ipairs({ { X = 0, Y = 0 }, { X = 13, Y = 13 } }) do
    for id in pairs(CosmeticArt.Parts) do
        local thumbnail = fakeNode("Frame")
        local thumbnailPixelSize = 13 * 0.4
        thumbnail.AbsoluteSize = absoluteSize
        CosmeticArt.apply(fakeUI, thumbnail, id, 4, 0.5, thumbnailPixelSize)
        local drawn = 0
        for _, child in ipairs(thumbnail.Children) do
            if child.Name == "CosmeticPart" and not child.Destroyed then
                drawn += 1
                -- The supplied conservative size already includes ShopPanel.Fit's minimum UIScale.
                local pixelWidth = child.Size.ScaleX * thumbnailPixelSize
                local pixelHeight = child.Size.ScaleY * thumbnailPixelSize
                if pixelWidth < 0.5 or pixelHeight < 0.5 then
                    thumbnailsRenderable = false
                end
            end
        end
        if drawn == 0 then
            thumbnailsKeepVisibleArt = false
        end
        thumbnailCulledParts += CosmeticArt.frameCount(id) - drawn
        thumbnailCosmeticCount += 1
    end
end
check("shop thumbnails omit sub-pixel layers before and after UIScale measurement",
    thumbnailsRenderable and thumbnailsKeepVisibleArt and thumbnailCosmeticCount == 44
        and thumbnailCulledParts > 0)
Renderer.CosmeticArt = nil

-- Ping readout and its setting.
do
	check("ping: whole milliseconds", PingMeter.format(42.4) == "42 ms" and PingMeter.format(42.6) == "43 ms" and PingMeter.format(0) == "0 ms")
	check("ping: no reading shows dashes", PingMeter.format(nil) == "-- ms" and PingMeter.format(0 / 0) == "-- ms"
		and PingMeter.format(-5) == "-- ms" and PingMeter.format(math.huge) == "-- ms" and PingMeter.format("x") == "-- ms")
	check("ping: absurd readings are capped", PingMeter.format(123456) == "9999 ms")
	check("ping: the first working source wins", PingMeter.pick({ function() return nil end, function() return 31 end, function() return 99 end }) == 31)
	check("ping: a source that errors is skipped", PingMeter.pick({ function() error("no stats") end, function() return 55 end }) == 55)
	check("ping: bad numbers are skipped", PingMeter.pick({ function() return 0 / 0 end, function() return -1 end, function() return 12 end }) == 12)
	check("ping: no source works gives nil", PingMeter.pick({ function() return nil end }) == nil and PingMeter.pick({}) == nil)

	local model = SettingsModel.new()
	check("ping setting: off by default", model:getShowPing() == false)
	local seen = {}
	model:subscribeShowPing(function(show) table.insert(seen, show) end)
	check("ping setting: late subscribers are told the current choice", #seen == 1 and seen[1] == false)
	check("ping setting: turning on is reported once", model:setShowPing(true) == true and model:setShowPing(true) == false
		and #seen == 2 and seen[2] == true and model:getShowPing() == true)
	check("ping setting: only booleans are accepted", model:setShowPing("yes") == false and model:setShowPing(nil) == false
		and model:setShowPing(1) == false and model:getShowPing() == true)
	check("ping setting: turning off is reported", model:setShowPing(false) == true and seen[3] == false)
end

do
	-- Aim arc: it only exists while the ball is within reach and points from your disc to the ball, which is
	-- the direction the physics kicks in.
	local dx, dy, state = Renderer.kickAim(0, 0, 15, 27, 0, 10) -- gap 2: inside the kick range
	check("kick aim: the ball in range gives the disc-to-ball direction", dx == 1 and dy == 0 and state == "ready")
	dx, dy, state = Renderer.kickAim(0, 0, 15, 0, -35, 10) -- gap 10: about to be in range
	check("kick aim: a ball almost in range lights the arc softly", dx == 0 and dy == -1 and state == "near")
	dx, dy, state = Renderer.kickAim(0, 0, 15, 200, 0, 10)
	check("kick aim: a far ball shows nothing", dx == nil and dy == nil and state == nil)
	dx, dy = Renderer.kickAim(10, 10, 15, 10, 10, 10)
	check("kick aim: a ball exactly on the disc has no direction", dx == nil)
	dx, dy, state = Renderer.kickAim(0, 0, 15, 18, 18, 10)
	check("kick aim: the direction is a unit vector", state == "ready" and math.abs(dx * dx + dy * dy - 1) < 1e-9)
	check("kick aim: the range matches the physics extra reach", Renderer.kickAim(0, 0, 15, 15 + 10 + 3.9, 0, 10) == 1
		and select(3, Renderer.kickAim(0, 0, 15, 15 + 10 + 4.1, 0, 10)) == "near")
end

do
	-- HUD button row: centred on Roblox's top bar, never pushed a row lower by the inset.
	local HudInsets = require("../../src/ReplicatedStorage/HaxballLab/HudInsets")
	check("hud row: a 44px button is centred on a 58px bar", HudInsets.rowTop(58, 44) == 7)
	check("hud row: a short bar still keeps a 4px margin", HudInsets.rowTop(36, 44) == 4 and HudInsets.rowTop(0, 44) == 4)
	check("hud row: a taller bar centres lower", HudInsets.rowTop(66, 44) == 11)
	local wide1, wide2, wide3 = HudInsets.slot(1260, 58, 1), HudInsets.slot(1260, 58, 2), HudInsets.slot(1260, 58, 3)
	check("hud row: wide screens get one row of three equal buttons on the bar line", wide1.y == 7 and wide2.y == 7 and wide3.y == 7
		and wide2.x - wide1.x == 54 and wide3.x - wide2.x == 54 and wide1.size == 44 and not wide1.compact)
	local c1, c2, c3 = HudInsets.slot(844, 58, 1), HudInsets.slot(844, 58, 2), HudInsets.slot(844, 58, 3)
	check("hud row: compact screens stack the buttons under the bar, clear of the scoreboard", c1.compact and c1.x == 12 and c2.x == 12
		and c1.y >= 58 and c2.y - c1.y == 48 and c3.y - c2.y == 48 and c1.size == 40)
	check("hud row: bar height comes from the top-bar rectangle first", HudInsets.barHeight({
		TopbarInset = { Height = 58 }, GetGuiInset = function() return { Y = 36 } end,
	}) == 58)
	check("hud row: then from the gui inset", HudInsets.barHeight({
		TopbarInset = { Height = 0 }, GetGuiInset = function(self) return { Y = 36 } end,
	}) == 36)
	check("hud row: then from a default", HudInsets.barHeight(nil) == HudInsets.DefaultBarHeight
		and HudInsets.barHeight({ GetGuiInset = function() return { Y = 0 } end }, 40) == 40)
end

print(string.format("GUI_STADIUM_TESTS_OK passed=%d", passed))
