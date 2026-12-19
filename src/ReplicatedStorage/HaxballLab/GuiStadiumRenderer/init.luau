-- GUI-only renderer. This module never creates or moves physical Parts.
local Renderer = {}
Renderer.__index = Renderer
local EMPTY_LIST = {}

-- Shop cosmetics are drawn by a sibling module. Headless tests have no `script`, so they inject it
-- through `Renderer.CosmeticArt`; a missing module only means players are drawn without cosmetics.
do
    local found, module = pcall(function()
        return require(script.Parent:WaitForChild("CosmeticArt", 10))
    end)
    Renderer.CosmeticArt = found and module or nil
end
-- Goal celebrations, loaded the same way (and injected the same way by headless tests).
do
    local found, module = pcall(function()
        return require(script.Parent:WaitForChild("GoalEffects", 10))
    end)
    Renderer.GoalEffects = found and module or nil
end

local function defaultUI()
    return {
        new = function(className)
            return Instance.new(className)
        end,
        color = function(r, g, b)
            return Color3.fromRGB(r, g, b)
        end,
        offset = function(x, y)
            return UDim2.fromOffset(x, y)
        end,
        scale = function(x, y)
            return UDim2.fromScale(x, y)
        end,
        vector = function(x, y)
            return Vector2.new(x, y)
        end,
        udim = function(scale, offset)
            return UDim.new(scale, offset)
        end,
        circleCorner = UDim.new(1, 0),
        strokeBorder = Enum.ApplyStrokeMode.Border,
        boldFont = Enum.Font.GothamBold,
        siblingZIndex = Enum.ZIndexBehavior.Sibling,
    }
end

local function colorFrom(ui, palette, key)
    local rgb = palette[key]
    assert(rgb, "unknown GUI palette key: " .. tostring(key))
    return ui.color(rgb[1], rgb[2], rgb[3])
end

local function create(ui, className, parent, properties)
    local object = ui.new(className)
    for key, value in pairs(properties or {}) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function makeStroke(ui, parent, color, thickness)
    return create(ui, "UIStroke", parent, {
        Color = color,
        Thickness = thickness,
        ApplyStrokeMode = ui.strokeBorder,
    })
end

local function makeCircle(ui, parent, name, zIndex, fill, stroke, strokeWidth)
    local frame = create(ui, "Frame", parent, {
        Name = name,
        AnchorPoint = ui.vector(0.5, 0.5),
        BackgroundColor3 = fill or ui.color(0, 0, 0),
        BackgroundTransparency = fill and 0 or 1,
        BorderSizePixel = 0,
        Position = ui.offset(0, 0),
        Size = ui.offset(0, 0),
        Visible = false,
        ZIndex = zIndex,
    })
    create(ui, "UICorner", frame, { CornerRadius = ui.circleCorner })
    local border = nil
    if stroke then
        border = makeStroke(ui, frame, stroke, strokeWidth or 2)
    end
    return frame, border
end

local function makeLine(ui, parent, name, color, zIndex)
    return create(ui, "Frame", parent, {
        Name = name,
        AnchorPoint = ui.vector(0.5, 0.5),
        BackgroundColor3 = color,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Position = ui.offset(0, 0),
        Size = ui.offset(0, 0),
        Visible = false,
        ZIndex = zIndex,
    })
end

local function placeLine(ui, frame, x1, y1, x2, y2, thickness)
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx * dx + dy * dy)
    frame.Visible = length > 0.01
    if not frame.Visible then
        return
    end
    frame.Position = ui.offset((x1 + x2) * 0.5, (y1 + y2) * 0.5)
    frame.Size = ui.offset(length, math.max(1, thickness))
    frame.Rotation = math.deg(math.atan2(dy, dx))
end

-- The arc is drawn as a few short straight pieces on a circle just outside the disc.
local ARC_SEGMENTS = 4
local ARC_HALF_ANGLE = math.rad(38)

local function near(a, b)
    return math.abs(a - b) < 1e-4
end

-- Perceived brightness (0-255) of a palette triple. Player numbers are white on dark discs, but the
-- white side of the black-white theme needs dark numbers or they disappear into the disc.
local LIGHT_DISC_BRIGHTNESS = 160
local function brightness(rgb)
    return rgb[1] * 0.299 + rgb[2] * 0.587 + rgb[3] * 0.114
end

-- Repaints one token's number for the colour of the team it currently wears.
function Renderer:_paintNumber(token, team)
    local light = brightness(self.scene.palette[team]) > LIGHT_DISC_BRIGHTNESS
    if token.numberOnLight == light then
        return
    end
    token.numberOnLight = light
    if light then
        token.label.TextColor3 = self.ui.color(35, 39, 38)
        token.label.TextStrokeColor3 = self.ui.color(245, 247, 240)
    else
        token.label.TextColor3 = colorFrom(self.ui, self.scene.palette, "ball")
        token.label.TextStrokeColor3 = self.ui.color(45, 57, 43)
    end
end

function Renderer.new(playerGui, scene, ui, sceneApi, hostFrame)
    assert(playerGui and scene and sceneApi, "PlayerGui, scene data, and scene API are required")
    ui = ui or defaultUI()
    local self = setmetatable({
        ui = ui,
        scene = scene,
        sceneApi = sceneApi,
        -- For mounted previews, measure the frame that owns the clipping boundary directly.
        viewportFrame = hostFrame,
        renderLayout = {},
        requestedCamera = {},
        renderCamera = {},
        lastScale = nil,
        lastOrigin = nil,
        playerTokens = {},
        debugLines = {},
        mounted = hostFrame ~= nil,
    }, Renderer)

    local rootParent = playerGui
    if hostFrame then
        -- Menu previews mount the exact same renderer inside a responsive panel.
        -- The standard live-match path still owns a full-screen ScreenGui.
        self.gui = nil
        rootParent = hostFrame
    else
        self.gui = create(ui, "ScreenGui", playerGui, {
            Name = "SimpleSoccerStadium2D",
            ResetOnSpawn = false,
            IgnoreGuiInset = true,
            DisplayOrder = 0,
            ZIndexBehavior = ui.siblingZIndex,
        })
        rootParent = self.gui
    end
    self.root = create(ui, "Frame", rootParent, {
        Name = "Viewport",
        AnchorPoint = ui.vector(0, 0),
        Position = ui.offset(0, 0),
        Size = ui.scale(1, 1),
        BackgroundColor3 = colorFrom(ui, scene.palette, "outerGrass"),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 0,
    })

    -- The lobby is a warm waiting room. Keep its simple room/court UI separate from
    -- the pitch geometry so the entire match field can be released from view.
    self.lobbyRoomFrame = create(ui, "Frame", self.root, {
        Name = "LobbyRoomFrame",
        AnchorPoint = ui.vector(0.5, 0.5),
        Position = ui.scale(0.5, 0.5),
        Size = ui.scale(0.95, 0.90),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 2,
    })
    self.lobbyRoomStroke = makeStroke(ui, self.lobbyRoomFrame, ui.color(69, 48, 31), 4)
    self.lobbyFloorLines = {}
    for index = 1, 13 do
        local plank = create(ui, "Frame", self.lobbyRoomFrame, {
            Name = "FloorPlank" .. index,
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(index / 14, 0.5),
            Size = ui.scale(0.0015, 0.98),
            BackgroundColor3 = ui.color(117, 83, 51),
            BackgroundTransparency = 0.78,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 2,
        })
        table.insert(self.lobbyFloorLines, plank)
    end
    self.lobbyCourt = create(ui, "Frame", self.lobbyRoomFrame, {
        Name = "PracticeCourt",
        AnchorPoint = ui.vector(0.5, 0.5),
        Position = ui.scale(0.79, 0.52),
        Size = ui.scale(0.29, 0.59),
        BackgroundColor3 = ui.color(91, 128, 79),
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 3,
    })
    makeStroke(ui, self.lobbyCourt, ui.color(239, 235, 211), 2)
    create(ui, "Frame", self.lobbyCourt, {
        Name = "Midline",
        AnchorPoint = ui.vector(0.5, 0.5),
        Position = ui.scale(0.5, 0.5),
        Size = ui.scale(0.006, 0.96),
        BackgroundColor3 = ui.color(239, 235, 211),
        BackgroundTransparency = 0.25,
        BorderSizePixel = 0,
        ZIndex = 4,
    })
    self.lobbyCourtCircle = create(ui, "Frame", self.lobbyCourt, {
        Name = "CenterCircle",
        AnchorPoint = ui.vector(0.5, 0.5),
        Position = ui.scale(0.5, 0.5),
        Size = ui.scale(0.28, 0.28),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 4,
    })
    create(ui, "UICorner", self.lobbyCourtCircle, { CornerRadius = ui.circleCorner })
    makeStroke(ui, self.lobbyCourtCircle, ui.color(239, 235, 211), 1.5)
    create(ui, "TextLabel", self.lobbyRoomFrame, {
        Name = "PracticeCourtTitle",
        AnchorPoint = ui.vector(0.5, 0.5),
        Position = ui.scale(0.79, 0.20),
        Size = ui.scale(0.26, 0.08),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "CANCHA DE PRÁCTICA",
        TextColor3 = ui.color(69, 48, 31),
        TextScaled = true,
        Font = ui.boldFont,
        Visible = false,
        ZIndex = 5,
    })

    -- Static pitch geometry lives in a viewport-sized layer. Its children are positioned
    -- around the real viewport centre; camera motion still moves this one layer as a unit.
    -- A zero-sized parent made the showcase's world origin depend on an out-of-viewport offset.
    self.world = create(ui, "Frame", self.root, {
        Name = "World",
        AnchorPoint = ui.vector(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = ui.offset(0, 0),
        Size = ui.scale(1, 1),
        ZIndex = 1,
    })

    local grass = scene.grass
    self.grass = create(ui, "Frame", self.world, {
        Name = "ClassicGrass",
        AnchorPoint = ui.vector(0, 0),
        Position = ui.offset(0, 0),
        Size = ui.offset(0, 0),
        BackgroundColor3 = colorFrom(ui, scene.palette, "grass"),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 1,
    })

    self.stripeFrames = {}
    for _, stripe in ipairs(scene.stripes) do
        local frame = makeLine(ui, self.grass, stripe.id,
            colorFrom(ui, scene.palette, stripe.color), 2)
        table.insert(self.stripeFrames, { frame = frame, source = stripe })
    end

    -- Faint team-coloured floor inside each goal; sits under the lines and posts.
    self.goalZoneFrames = {}
    for _, zone in ipairs(scene.goalZones or {}) do
        local frame = create(ui, "Frame", self.world, {
            Name = zone.id,
            AnchorPoint = ui.vector(0, 0),
            BackgroundColor3 = colorFrom(ui, scene.palette, zone.team),
            BackgroundTransparency = 0.72,
            BorderSizePixel = 0,
            Position = ui.offset(0, 0),
            Size = ui.offset(0, 0),
            Visible = false,
            ZIndex = 3,
        })
        table.insert(self.goalZoneFrames, { frame = frame, source = zone })
    end

    self.lineFrames = {}
    for _, line in ipairs(scene.lines) do
        local frame = makeLine(ui, self.world, line.id,
            colorFrom(ui, scene.palette, line.color), line.layer == "goal" and 6 or 5)
        table.insert(self.lineFrames, { frame = frame, source = line })
    end

    -- Its stroke is resized with the zoom in _placeStatic so it weighs the same as the halfway line.
    self.centerCircle, self.centerCircleStroke = makeCircle(ui, self.world, "CenterCircle", 7, nil,
        colorFrom(ui, scene.palette, "line"), 2.2)
    self.postFrames = {}
    for _, post in ipairs(scene.posts) do
        local frame, border = makeCircle(ui, self.world, post.id, 8,
            colorFrom(ui, scene.palette, post.fill),
            colorFrom(ui, scene.palette, post.stroke), 2.4)
        table.insert(self.postFrames, { frame = frame, source = post, border = border })
    end

    -- Decorations and particles of the current map (the scene may already carry one).
    self.stripeVersion = scene.stripeVersion or 0
    self.decorFrames = {}
    self:_rebuildDecor()
    self:_rebuildAmbient()

    for slot = 1, scene.playerCount do
        local team = slot <= scene.playersPerTeam and "red" or "blue"
        local frame, border = makeCircle(ui, self.root, "Player" .. slot, 20,
            colorFrom(ui, scene.palette, team),
            colorFrom(ui, scene.palette, "goal"), 2.4)
        local avatar = create(ui, "ImageLabel", frame, {
            Name = "Avatar",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 0.5),
            Size = ui.scale(0.66, 0.66),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Image = "",
            Visible = false,
            ZIndex = 21,
        })
        create(ui, "UICorner", avatar, { CornerRadius = ui.circleCorner })
        local botTag = create(ui, "TextLabel", frame, {
            Name = "BotTag",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 0.02),
            Size = ui.offset(32, 14),
            BackgroundColor3 = ui.color(25, 27, 29),
            BackgroundTransparency = 0.04,
            BorderSizePixel = 0,
            Text = "BOT",
            TextColor3 = colorFrom(ui, scene.palette, "ball"),
            TextSize = 9,
            TextScaled = false,
            TextWrapped = false,
            Font = ui.boldFont,
            Visible = false,
            ZIndex = 24,
        })
        create(ui, "UICorner", botTag, { CornerRadius = ui.circleCorner })
        local label = create(ui, "TextLabel", frame, {
            Name = "Number",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 0.5),
            Size = ui.scale(0.88, 0.88),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = string.format("%02d", slot),
            TextColor3 = colorFrom(ui, scene.palette, "ball"),
            TextStrokeColor3 = ui.color(45, 57, 43),
            TextStrokeTransparency = 0.32,
            TextScaled = true,
            TextWrapped = false,
            Font = ui.boldFont,
            ZIndex = 22,
        })
        -- Shop cosmetic on top of the disc, plus the "TÚ" marker shown in shop previews.
        local Art = Renderer.CosmeticArt
        local cosmeticHolder, cosmeticScale
        if Art then
            cosmeticHolder = Art.newHolder(ui, frame, 23)
            cosmeticScale = create(ui, "UIScale", cosmeticHolder, { Scale = 1 })
        end
        local youTag = create(ui, "Frame", frame, {
            Name = "YouTag",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 1.62),
            Size = ui.offset(30, 16),
            BackgroundColor3 = ui.color(255, 214, 77),
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 26,
        })
        create(ui, "UICorner", youTag, { CornerRadius = ui.circleCorner })
        makeStroke(ui, youTag, ui.color(45, 30, 8), 1.6)
        create(ui, "Frame", youTag, {
            Name = "Pointer",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 0),
            Size = ui.offset(8, 8),
            Rotation = 45,
            BackgroundColor3 = ui.color(255, 214, 77),
            BorderSizePixel = 0,
            ZIndex = 25,
        })
        create(ui, "TextLabel", youTag, {
            Name = "YouText",
            AnchorPoint = ui.vector(0.5, 0.5),
            Position = ui.scale(0.5, 0.5),
            Size = ui.scale(1, 1),
            BackgroundTransparency = 1,
            Text = "TÚ",
            TextColor3 = ui.color(45, 30, 8),
            TextSize = 11,
            Font = ui.boldFont,
            ZIndex = 27,
        })
        local assistMarkA = makeLine(ui, frame, "RecoveryMarkA", ui.color(188, 199, 163), 25)
        local assistMarkB = makeLine(ui, frame, "RecoveryMarkB", ui.color(188, 199, 163), 25)
        assistMarkA.BackgroundTransparency = 0.42
        assistMarkB.BackgroundTransparency = 0.42
        -- White arc on the side of the ball when it is within kick reach (only ever shown for the local player).
        local arcLines = {}
        for index = 1, ARC_SEGMENTS do
            arcLines[index] = makeLine(ui, frame, "AimArc" .. index, ui.color(255, 255, 255), 25)
            arcLines[index].BackgroundTransparency = 0.2
        end
        self.playerTokens[slot] = {
            frame = frame, border = border, avatar = avatar, label = label, botTag = botTag,
            cosmeticHolder = cosmeticHolder, cosmeticScale = cosmeticScale, youTag = youTag,
            assistMarkA = assistMarkA, assistMarkB = assistMarkB, arcLines = arcLines,
        }
    end

    self.ballToken, self.ballBorder = makeCircle(ui, self.root, "Ball", 22,
        colorFrom(ui, scene.palette, "ball"),
        colorFrom(ui, scene.palette, "goal"), 2.2)

    for index = 1, 3 do
        self.debugLines[index] = makeLine(ui, self.root, "DebugLine" .. index,
            colorFrom(ui, scene.palette, "debug"), 18)
    end

    self.grassRect = grass
    return self
end

-- Small springy pop when a cosmetic is swapped (used by the shop preview). Real UI only.
function Renderer:popCosmetic(slot)
    local token = self.playerTokens[slot]
    if not (token and token.cosmeticScale and typeof(token.cosmeticScale) == "Instance") then
        return
    end
    token.cosmeticScale.Scale = 0.35
    game:GetService("TweenService"):Create(
        token.cosmeticScale,
        TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
        { Scale = 1 }
    ):Play()
end

-- Reapply every team-tinted UI element after the server changes the global team theme.
-- The palette is shared by the live match and menus, but Roblox UI properties keep the
-- old Color3 values until explicitly refreshed.
function Renderer:refreshTeamTheme()
    for _, entry in ipairs(self.goalZoneFrames) do
        entry.frame.BackgroundColor3 = colorFrom(self.ui, self.scene.palette, entry.source.team)
    end
    for _, entry in ipairs(self.lineFrames) do
        local key = entry.source.color
        if key == "red" or key == "blue" then
            entry.frame.BackgroundColor3 = colorFrom(self.ui, self.scene.palette, key)
        end
    end
    for _, entry in ipairs(self.postFrames) do
        entry.frame.BackgroundColor3 = colorFrom(self.ui, self.scene.palette, entry.source.fill)
    end
    for slot, token in ipairs(self.playerTokens) do
        local team = token.team or (slot <= self.scene.playersPerTeam and "red" or "blue")
        token.team = team
        token.frame.BackgroundColor3 = colorFrom(self.ui, self.scene.palette, team)
        -- The disc may have gone from dark to light (or back): force the number to be repainted.
        token.numberOnLight = nil
        self:_paintNumber(token, team)
    end
end

-- Static drawings of the current map (see GuiStadiumScene.MapThemes): lines, circles and rectangles
-- in world units, drawn between the ground markings and the field lines.
function Renderer:_rebuildDecor()
    for _, entry in ipairs(self.decorFrames or EMPTY_LIST) do
        entry.frame:Destroy()
    end
    self.decorFrames = {}
    local map = self.scene.map
    local ui = self.ui
    for index, spec in ipairs(map and map.decor or EMPTY_LIST) do
        local frame, border
        local transparency = 1 - (spec.alpha or 1)
        if spec.kind == "line" then
            frame = makeLine(ui, self.world, "Decor" .. index,
                ui.color(spec.color[1], spec.color[2], spec.color[3]), 4)
            frame.BackgroundTransparency = transparency
        elseif spec.kind == "circle" then
            local fill = spec.fill and ui.color(spec.fill[1], spec.fill[2], spec.fill[3]) or nil
            local stroke = spec.stroke and ui.color(spec.stroke[1], spec.stroke[2], spec.stroke[3]) or nil
            frame, border = makeCircle(ui, self.world, "Decor" .. index, 4, fill, stroke, spec.strokeW)
            if fill then
                frame.BackgroundTransparency = transparency
            end
            if border then
                border.Transparency = transparency
            end
        else
            local fill = spec.fill and ui.color(spec.fill[1], spec.fill[2], spec.fill[3]) or nil
            frame = create(ui, "Frame", self.world, {
                Name = "Decor" .. index,
                AnchorPoint = ui.vector(0.5, 0.5),
                BackgroundColor3 = fill or ui.color(0, 0, 0),
                BackgroundTransparency = fill and transparency or 1,
                BorderSizePixel = 0,
                Position = ui.offset(0, 0),
                Size = ui.offset(0, 0),
                Visible = false,
                ZIndex = 4,
            })
            if spec.round then
                create(ui, "UICorner", frame, { CornerRadius = ui.circleCorner })
            end
            if spec.stroke then
                border = makeStroke(ui, frame, ui.color(spec.stroke[1], spec.stroke[2], spec.stroke[3]),
                    spec.strokeW or 1.5)
                border.Transparency = transparency
            end
        end
        table.insert(self.decorFrames, { frame = frame, source = spec, border = border })
    end
    -- Positions are computed in _placeStatic, which runs again on the next render.
    self.lastScale = nil
end

-- Floating particles of the current map (leaves, dust, snow, embers). Only the live match draws
-- them: mounted previews (menus, shop) skip them.
function Renderer:_rebuildAmbient()
    local previous = self.ambient
    if previous then
        for _, particle in ipairs(previous.particles) do
            particle.frame:Destroy()
        end
    end
    self.ambient = nil
    local map = self.scene.map
    local spec = map and map.ambient
    if not spec or self.mounted or Renderer.AmbientEnabled == false then
        return
    end
    local ui = self.ui
    local bounds = self.scene.bounds
    local function between(range)
        return range[1] + math.random() * (range[2] - range[1])
    end
    local particles = {}
    for index = 1, spec.count do
        local color = spec.colors[(index - 1) % #spec.colors + 1]
        local frame = create(ui, "Frame", self.world, {
            Name = "Ambient" .. index,
            AnchorPoint = ui.vector(0.5, 0.5),
            BackgroundColor3 = ui.color(color[1], color[2], color[3]),
            BackgroundTransparency = 1 - (spec.alpha or 0.8),
            BorderSizePixel = 0,
            Position = ui.offset(0, 0),
            Size = ui.offset(0, 0),
            Visible = false,
            ZIndex = 9,
        })
        if spec.shape ~= "rect" then
            create(ui, "UICorner", frame, { CornerRadius = ui.circleCorner })
        end
        table.insert(particles, {
            frame = frame,
            size = between(spec.size),
            x = bounds.minX + math.random() * (bounds.maxX - bounds.minX),
            y = bounds.minY + math.random() * (bounds.maxY - bounds.minY),
            vx = between(spec.speedX),
            vy = between(spec.speedY),
            sway = spec.sway or 0,
            swayFreq = 0.8 + math.random() * 1.4,
            phase = math.random() * 6.28,
            spin = spec.spin and between(spec.spin) or 0,
            rot = math.random() * 360,
        })
    end
    self.ambient = { spec = spec, particles = particles, lastClock = os.clock() }
end

function Renderer:_updateAmbient(layout)
    local ambient = self.ambient
    if not ambient then
        return
    end
    local now = os.clock()
    local dt = math.clamp(now - ambient.lastClock, 0, 0.1)
    ambient.lastClock = now
    local bounds = self.scene.bounds
    local rect = ambient.spec.shape == "rect"
    for _, p in ipairs(ambient.particles) do
        p.x += (p.vx + math.cos(now * p.swayFreq + p.phase) * p.sway) * dt
        p.y += p.vy * dt
        p.rot += p.spin * dt
        if p.y < bounds.minY - 12 then
            p.y = bounds.maxY + 12
            p.x = bounds.minX + math.random() * (bounds.maxX - bounds.minX)
        elseif p.y > bounds.maxY + 12 then
            p.y = bounds.minY - 12
            p.x = bounds.minX + math.random() * (bounds.maxX - bounds.minX)
        end
        if p.x > bounds.maxX + 12 then
            p.x = bounds.minX - 12
        elseif p.x < bounds.minX - 12 then
            p.x = bounds.maxX + 12
        end
        local sx, sy = Renderer.worldToViewport(p.x, p.y, layout)
        p.frame.Position = self.ui.offset(sx, sy)
        p.frame.Size = self.ui.offset(p.size * layout.scale * (rect and 1.5 or 1), p.size * layout.scale)
        p.frame.Rotation = p.rot
        if not p.frame.Visible then
            p.frame.Visible = true
        end
    end
end

-- Repaint everything that depends on the map after GuiStadiumScene.applyMapTheme changed the scene:
-- ground, stripes (rebuilt if their pattern changed), lines, posts, ball, decor and particles.
function Renderer:refreshMapTheme()
    local ui, scene = self.ui, self.scene
    local palette = scene.palette
    self.root.BackgroundColor3 = self.lobbyMode and ui.color(207, 177, 125)
        or colorFrom(ui, palette, "outerGrass")
    self.grass.BackgroundColor3 = colorFrom(ui, palette, "grass")

    if self.stripeVersion ~= (scene.stripeVersion or 0) then
        for _, entry in ipairs(self.stripeFrames) do
            entry.frame:Destroy()
        end
        self.stripeFrames = {}
        for _, stripe in ipairs(scene.stripes) do
            local frame = makeLine(ui, self.grass, stripe.id, colorFrom(ui, palette, stripe.color), 2)
            table.insert(self.stripeFrames, { frame = frame, source = stripe })
        end
        self.stripeVersion = scene.stripeVersion or 0
    else
        for _, entry in ipairs(self.stripeFrames) do
            entry.frame.BackgroundColor3 = colorFrom(ui, palette, entry.source.color)
        end
    end

    for _, entry in ipairs(self.lineFrames) do
        entry.frame.BackgroundColor3 = colorFrom(ui, palette, entry.source.color)
    end
    if self.centerCircleStroke then
        self.centerCircleStroke.Color = colorFrom(ui, palette, "line")
    end
    for _, entry in ipairs(self.postFrames) do
        entry.frame.BackgroundColor3 = colorFrom(ui, palette, entry.source.fill)
        if entry.border then
            entry.border.Color = colorFrom(ui, palette, entry.source.stroke)
        end
    end
    if self.ballToken then
        self.ballToken.BackgroundColor3 = colorFrom(ui, palette, "ball")
    end
    if self.ballBorder then
        self.ballBorder.Color = colorFrom(ui, palette, "goal")
    end
    for _, token in ipairs(self.trailTokens or EMPTY_LIST) do
        token.BackgroundColor3 = colorFrom(ui, palette, "ball")
    end
    for _, token in ipairs(self.playerTokens) do
        if token.border then
            token.border.Color = colorFrom(ui, palette, token.kicking and "ball" or "goal")
        end
    end

    -- Team discs, goal tints and numbers follow the (possibly corrected) team colours.
    self:refreshTeamTheme()
    self:_rebuildDecor()
    self:_rebuildAmbient()
    self.lastScale = nil
end

-- Intermission keeps only moving player discs on screen: no pitch, ball, or match numbers.
function Renderer:setLobbyMode(enabled)
    enabled = enabled == true
    if self.lobbyMode == enabled then
        return
    end
    self.lobbyMode = enabled
    self.world.Visible = not enabled
    self.root.BackgroundColor3 = enabled
        and self.ui.color(207, 177, 125)
        or colorFrom(self.ui, self.scene.palette, "outerGrass")
    self.lobbyRoomFrame.Visible = enabled
    for _, plank in ipairs(self.lobbyFloorLines) do
        plank.Visible = enabled
    end
    self.lobbyCourt.Visible = enabled
    self.lobbyCourtCircle.Visible = enabled
    self.lobbyRoomFrame.PracticeCourtTitle.Visible = enabled
    if enabled and self.ballToken then
        self.ballToken.Visible = false
    end
    if enabled then
        for _, line in ipairs(self.debugLines) do
            line.Visible = false
        end
    end
end

-- World-space layout: logical (x, y) maps to (x * scale, -y * scale) relative to the
-- World container. It only depends on the zoom, so it is rebuilt when the scale
-- changes (window resize) and never while the camera merely moves.
function Renderer:_placeStatic(layout)
    local scale = layout.scale
    local width, height = layout.width, layout.height
    local lastScale = self.lastScale
    if lastScale and near(lastScale, scale)
        and near(self.lastViewportWidth or -1, width)
        and near(self.lastViewportHeight or -1, height) then
        return
    end

    local grass = self.grassRect
    local grassX, grassY = Renderer.worldToViewport(grass.minX, grass.maxY, layout)
    self.grass.Position = self.ui.offset(grassX, grassY)
    self.grass.Size = self.ui.offset((grass.maxX - grass.minX) * scale, (grass.maxY - grass.minY) * scale)

    for _, entry in ipairs(self.stripeFrames) do
        local stripe = entry.source
        local x1 = (stripe.a.x - grass.minX) * scale
        local y1 = (grass.maxY - stripe.a.y) * scale
        local x2 = (stripe.b.x - grass.minX) * scale
        local y2 = (grass.maxY - stripe.b.y) * scale
        placeLine(self.ui, entry.frame, x1, y1, x2, y2, stripe.thickness * scale)
    end

    for _, entry in ipairs(self.lineFrames) do
        local line = entry.source
        local x1, y1 = Renderer.worldToViewport(line.a.x, line.a.y, layout)
        local x2, y2 = Renderer.worldToViewport(line.b.x, line.b.y, layout)
        placeLine(self.ui, entry.frame, x1, y1, x2, y2, line.thickness * scale)
    end

    for _, entry in ipairs(self.goalZoneFrames) do
        local zone = entry.source
        local x, y = Renderer.worldToViewport(zone.minX, zone.maxY, layout)
        entry.frame.Position = self.ui.offset(x, y)
        entry.frame.Size = self.ui.offset((zone.maxX - zone.minX) * scale, (zone.maxY - zone.minY) * scale)
        entry.frame.Visible = true
    end

    local circle = self.scene.circles[1]
    if circle then
        local x, y = Renderer.worldToViewport(circle.x, circle.y, layout)
        self.centerCircle.Position = self.ui.offset(x, y)
        self.centerCircle.Size = self.ui.offset(circle.radius * 2 * scale, circle.radius * 2 * scale)
        self.centerCircle.Visible = true
        if self.centerCircleStroke then
            self.centerCircleStroke.Thickness = math.max(1, circle.thickness * scale)
        end
    end

    for _, entry in ipairs(self.postFrames) do
        local post = entry.source
        local x, y = Renderer.worldToViewport(post.x, post.y, layout)
        local diameter = post.radius * 2 * scale
        entry.frame.Position = self.ui.offset(x, y)
        entry.frame.Size = self.ui.offset(diameter, diameter)
        entry.frame.Visible = true
    end

    for _, entry in ipairs(self.decorFrames or EMPTY_LIST) do
        local spec = entry.source
        if spec.kind == "line" then
            local x1, y1 = Renderer.worldToViewport(spec.x1, spec.y1, layout)
            local x2, y2 = Renderer.worldToViewport(spec.x2, spec.y2, layout)
            placeLine(self.ui, entry.frame, x1, y1, x2, y2, (spec.w or 1.5) * scale)
        elseif spec.kind == "circle" then
            local x, y = Renderer.worldToViewport(spec.x, spec.y, layout)
            local diameter = spec.r * 2 * scale
            entry.frame.Position = self.ui.offset(x, y)
            entry.frame.Size = self.ui.offset(diameter, diameter)
            entry.frame.Visible = true
            if entry.border then
                entry.border.Thickness = math.max(1, (spec.strokeW or 1.5) * scale)
            end
        else
            local x, y = Renderer.worldToViewport(spec.x, spec.y, layout)
            entry.frame.Position = self.ui.offset(x, y)
            entry.frame.Size = self.ui.offset(spec.w * scale, spec.h * scale)
            entry.frame.Rotation = spec.rot or 0
            entry.frame.Visible = true
            if entry.border then
                entry.border.Thickness = math.max(1, (spec.strokeW or 1.5) * scale)
            end
        end
    end

    self.lastScale = scale
    self.lastViewportWidth = width
    self.lastViewportHeight = height
end

-- Convert logical stadium coordinates to pixels relative to a viewport-sized World layer.
-- Keeping the origin at the viewport centre makes static markings, goals and moving players share
-- exactly the same coordinate frame, regardless of parent layout or screen aspect ratio.
function Renderer.worldToViewport(x, y, layout)
    assert(type(layout) == "table" and type(layout.width) == "number" and type(layout.height) == "number"
        and type(layout.scale) == "number" and layout.scale > 0, "valid viewport layout is required")
    return layout.width * 0.5 + x * layout.scale, layout.height * 0.5 - y * layout.scale
end

-- UIScale multiplies AbsoluteSize and also scales descendant pixel offsets.
-- The renderer expresses geometry using UDim2 offsets, so using the already-scaled
-- AbsoluteSize directly would apply every ancestor UIScale twice (oversized and shifted pitch).
function Renderer.getAncestorUIScale(guiObject)
    local total = 1
    local current = guiObject
    while current do
        -- Production callers pass Roblox Instances. Headless renderer tests may supply
        -- lightweight table stand-ins without the Instance:GetChildren API.
        local getChildren = current.GetChildren
        if type(getChildren) == "function" then
            for _, child in ipairs(getChildren(current)) do
                local isA = child.IsA
                if type(isA) == "function" and isA(child, "UIScale") then
                    local value = child.Scale
                    if type(value) == "number" and value == value and value > 0 and math.abs(value) < 1e6 then
                        total *= value
                    end
                end
            end
        end
        current = current.Parent
    end
    return total
end

-- Convert screen-space AbsoluteSize back to the local offset coordinate space.
function Renderer.unscaleViewportSize(width, height, ancestorScale)
    assert(type(width) == "number" and width > 0 and type(height) == "number" and height > 0,
        "viewport dimensions must be positive")
    assert(type(ancestorScale) == "number" and ancestorScale > 0
        and ancestorScale == ancestorScale and math.abs(ancestorScale) < 1e6,
        "ancestor UIScale must be positive and finite")
    return width / ancestorScale, height / ancestorScale
end

-- Return a uniform scale that fits the full stadium bounds inside a viewport.
-- padding is a fraction of the maximum edge-to-edge fit (1 = exact fit, 0.88 = 6% inset per side).
function Renderer.fitBoundsScale(width, height, bounds, padding)
    assert(type(width) == "number" and width > 0 and type(height) == "number" and height > 0,
        "viewport dimensions must be positive")
    assert(type(bounds) == "table" and type(bounds.minX) == "number" and type(bounds.maxX) == "number"
        and type(bounds.minY) == "number" and type(bounds.maxY) == "number",
        "stadium bounds are required")
    local spanWidth, spanHeight = bounds.maxX - bounds.minX, bounds.maxY - bounds.minY
    assert(spanWidth > 0 and spanHeight > 0, "stadium bounds must have positive area")
    local inset = tonumber(padding) or 1
    if inset ~= inset then
        inset = 1
    end
    inset = math.clamp(inset, 0.5, 1)
    return math.min(width / spanWidth, height / spanHeight) * inset
end

-- Camera zoom multiplier (1 = normal view). Only the match camera uses it.
function Renderer:setZoom(zoom)
    self.zoomFactor = type(zoom) == "number" and zoom == zoom and math.clamp(zoom, 0.5, 3) or nil
end

-- Where a kick would send the ball: the line from your disc to the ball (that is what the physics uses; see
-- applyInputAndKick). Returns a unit vector in world axes and "ready" when the ball is inside the kick range
-- or "near" when it is about to be, or nil when it is too far for the arc to mean anything. Pure.
-- The range matches PhysicsCore2D's kickRangeExtra (4); "near" lights the arc a little before the touch.
local KICK_READY_GAP = 4
local KICK_NEAR_GAP = 14
function Renderer.kickAim(actorX, actorY, actorRadius, ballX, ballY, ballRadius)
    local dx, dy = ballX - actorX, ballY - actorY
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance ~= distance or distance < 1e-6 then
        return nil
    end
    local gap = distance - (actorRadius or 15) - (ballRadius or 10)
    if gap < KICK_READY_GAP then
        return dx / distance, dy / distance, "ready"
    elseif gap < KICK_NEAR_GAP then
        return dx / distance, dy / distance, "near"
    end
    return nil
end

function Renderer:render(frame, focus)
    local viewportOwner = self.viewportFrame or self.root
    local viewport = viewportOwner.AbsoluteSize
    local absoluteWidth = viewport and viewport.X or 0
    local absoluteHeight = viewport and viewport.Y or 0
    if absoluteWidth <= 0 or absoluteHeight <= 0 then
        return false
    end
    -- Walking every ancestor's children (the PlayerGui holds all the screens) allocates arrays and calls IsA on each
    -- child; doing that 60 times a second is pure churn. The scale only changes with the window size, so it is
    -- cached for that size and refreshed twice a second in case a UIScale was edited.
    local clock = os.clock()
    local scaleCache = self.scaleCache
    if not scaleCache then
        scaleCache = { w = -1, h = -1, value = 1, at = -math.huge }
        self.scaleCache = scaleCache
    end
    if scaleCache.w ~= absoluteWidth or scaleCache.h ~= absoluteHeight or clock - scaleCache.at > 0.5 then
        scaleCache.w, scaleCache.h, scaleCache.at = absoluteWidth, absoluteHeight, clock
        scaleCache.value = Renderer.getAncestorUIScale(viewportOwner)
    end
    local ancestorScale = scaleCache.value
    local width, height = Renderer.unscaleViewportSize(absoluteWidth, absoluteHeight, ancestorScale)
    if width <= 0 or height <= 0 then
        return false
    end

    local layout = self.sceneApi.fit(width, height, self.renderLayout)
    local zoom = self.zoomFactor
    if zoom and zoom ~= 1 and not self.fitWholePitch then
        -- Replays push the camera in; steps of 1/40 keep the static pitch from being re-laid out every frame.
        layout.scale *= math.floor(zoom * 40 + 0.5) / 40
    end
    if self.fitWholePitch then
        -- Spectator panels show the complete stadium instead of the match camera crop.
        local bounds = self.scene.bounds
        layout.scale = Renderer.fitBoundsScale(width, height, bounds, self.fitPadding)
    end
    -- The requested focus is clamped so the view never leaves the stadium.
    local requestedCamera = self.requestedCamera
    requestedCamera.x = focus and type(focus.x) == "number" and focus.x or 0
    requestedCamera.y = focus and type(focus.y) == "number" and focus.y or 0
    local camera = self.sceneApi.clampCamera(layout, self.scene.bounds, requestedCamera, self.renderCamera)
    self:_placeStatic(layout)
    self:_updateAmbient(layout)

    -- The World layer fills the real viewport. Move it only by the camera delta from
    -- the viewport centre; static geometry itself is laid out around that same centre.
    local originX, originY = self.sceneApi.toViewport(0, 0, layout, camera)
    local worldOffsetX, worldOffsetY = originX - width * 0.5, originY - height * 0.5
    local lastOrigin = self.lastOrigin
    if not lastOrigin or not near(lastOrigin.x, worldOffsetX) or not near(lastOrigin.y, worldOffsetY) then
        self.world.Position = self.ui.offset(worldOffsetX, worldOffsetY)
        if not lastOrigin then
            lastOrigin = {}
            self.lastOrigin = lastOrigin
        end
        lastOrigin.x, lastOrigin.y = worldOffsetX, worldOffsetY
    end

    local players = frame.players or EMPTY_LIST
    for slot = 1, self.scene.playerCount do
        local token = self.playerTokens[slot]
        local actor = players[slot]
        local visible = actor ~= nil and actor.visible ~= false
        if token.visible ~= visible then
            token.visible = visible
            token.frame.Visible = visible
        end
        if not visible then
            token.assistMarkA.Visible = false
            token.assistMarkB.Visible = false
            for _, line in ipairs(token.arcLines) do
                line.Visible = false
            end
                    end
        if visible then
            local px, py = self.sceneApi.toViewport(actor.x, actor.y, layout, camera)
            local diameter = math.max(8, (actor.radius or 15) * 2 * layout.scale)
            token.frame.Position = self.ui.offset(px, py)
            if token.diameter ~= diameter then
                token.diameter = diameter
                token.frame.Size = self.ui.offset(diameter, diameter)
            end
            local team = actor.team == "blue" and "blue" or "red"
            local kicking = actor.kicking == true
            if token.kicking ~= kicking and token.border then
                token.kicking = kicking
                local key = kicking and "ball" or "goal"
                token.border.Color = colorFrom(self.ui, self.scene.palette, key)
                token.border.Thickness = kicking and 3.6 or 2.4
            end
            if token.team ~= team then
                token.team = team
                token.frame.BackgroundColor3 = colorFrom(self.ui, self.scene.palette, team)
                self:_paintNumber(token, team)
            end
            local text = actor.label or string.format("%02d", actor.id or slot)
            if token.text ~= text then
                token.text = text
                token.label.Text = text
            end
            local userId = actor.userId
            -- User identity is stable across render frames. Avoid rebuilding the thumbnail URI
            -- and touching Image/Visible unless the replicated owner actually changes.
            if token.avatarUserId ~= userId then
                token.avatarUserId = userId
                local avatarUri = type(userId) == "number" and userId > 0 and userId < 9007199254740992
                    and ("rbxthumb://type=AvatarHeadShot&id=" .. tostring(math.floor(userId)) .. "&w=48&h=48")
                    or ""
                token.avatar.Image = avatarUri
                token.avatar.Visible = avatarUri ~= ""
            end
            local cosmetic = actor.cosmetic
            if token.cosmeticId ~= cosmetic and token.cosmeticHolder then
                token.cosmeticId = cosmetic
                -- Mounted renderers are compact menu/shop previews. Skip sub-pixel cosmetic
                -- layers there; the full-screen match renderer keeps the complete artwork.
                Renderer.CosmeticArt.apply(self.ui, token.cosmeticHolder, cosmetic, 23,
                    self.mounted and 0.5 or nil)
            end
            local isYou = actor.isYou == true
            if token.isYou ~= isYou then
                token.isYou = isYou
                token.youTag.Visible = isYou
            end
            -- A tiny two-stroke caret points toward the confirmed carrier. It is local to the
            -- assisted player, not a halo, speed trail or team-wide status effect.
            local markA, markB = token.assistMarkA, token.assistMarkB
            local target = actor.isYou == true and actor.breakawayAssist == true
                and players[actor.assistTargetSlot] or nil
            if target and target ~= actor and target.visible ~= false then
                local tx, ty = self.sceneApi.toViewport(target.x, target.y, layout, camera)
                local dx, dy = tx - px, ty - py
                local length = math.sqrt(dx * dx + dy * dy)
                if length > 1e-4 then
                    local ux, uy = dx / length, dy / length
                    local perpX, perpY = -uy, ux
                    local cx, cy = diameter * 0.5, diameter * 0.5
                    local tipX, tipY = cx + ux * (diameter * 0.5 + 1.5), cy + uy * (diameter * 0.5 + 1.5)
                    local baseX, baseY = tipX - ux * 4.2, tipY - uy * 4.2
                    placeLine(self.ui, markA,
                        baseX + perpX * 2.3, baseY + perpY * 2.3, tipX, tipY, 1.15)
                    placeLine(self.ui, markB,
                        baseX - perpX * 2.3, baseY - perpY * 2.3, tipX, tipY, 1.15)
                else
                    markA.Visible, markB.Visible = false, false
                end
            else
                markA.Visible, markB.Visible = false, false
            end
            -- Aim arc: only when the ball is within reach, pointing where a kick would send it (disc to ball).
            local arcLines = token.arcLines
            local hx, hy, aimState
            local aimBall = frame.ball
            if actor.isYou == true and self.aimArc ~= false and aimBall ~= nil and aimBall.visible ~= false then
                hx, hy, aimState = Renderer.kickAim(actor.x, actor.y, actor.radius, aimBall.x, aimBall.y, aimBall.radius)
            end
            if hx ~= nil then
                local tipX, tipY = self.sceneApi.toViewport(actor.x + hx * 20, actor.y + hy * 20, layout, camera)
                local sx, sy = tipX - px, tipY - py
                local length = math.sqrt(sx * sx + sy * sy)
                if length > 1e-4 then
                    local centre = math.atan2(sy, sx)
                    local cx, cy = diameter * 0.5, diameter * 0.5
                    local radius = diameter * 0.5 + math.max(3, diameter * 0.18)
                    local thickness = math.max(2, diameter * 0.085)
                    local previousX, previousY
                    local transparency = aimState == "ready" and 0.1 or 0.6
                    for index = 1, ARC_SEGMENTS do
                        if arcLines[index].BackgroundTransparency ~= transparency then
                            arcLines[index].BackgroundTransparency = transparency
                        end
                    end
                    for index = 0, ARC_SEGMENTS do
                        local angle = centre - ARC_HALF_ANGLE + (2 * ARC_HALF_ANGLE) * (index / ARC_SEGMENTS)
                        local pointX, pointY = cx + math.cos(angle) * radius, cy + math.sin(angle) * radius
                        if index > 0 then
                            placeLine(self.ui, arcLines[index], previousX, previousY, pointX, pointY, thickness)
                        end
                        previousX, previousY = pointX, pointY
                    end
                else
                    for _, line in ipairs(arcLines) do
                        line.Visible = false
                    end
                end
            else
                for _, line in ipairs(arcLines) do
                    if line.Visible then
                        line.Visible = false
                    end
                end
            end
            local botVisible = actor.isBot == true
            if token.botTag.Visible ~= botVisible then
                token.botTag.Visible = botVisible
            end
            -- Scale the floating BOT pill with the player token so it remains
            -- legible without overwhelming the disc when the field is zoomed out.
            local badgeWidth = math.max(22, math.min(32, diameter * 0.72))
            local badgeHeight = math.max(10, math.min(14, diameter * 0.32))
            local badgeTextSize = math.max(7, math.min(9, diameter * 0.22))
            if token.botTagWidth ~= badgeWidth then
                token.botTagWidth = badgeWidth
                token.botTag.Size = self.ui.offset(badgeWidth, badgeHeight)
            end
            if token.botTagTextSize ~= badgeTextSize then
                token.botTagTextSize = badgeTextSize
                token.botTag.TextSize = badgeTextSize
            end
        end
    end

    local ball = frame.ball
    local ballVisible = ball ~= nil and ball.visible ~= false
    if self.ballToken.Visible ~= ballVisible then
        self.ballToken.Visible = ballVisible
    end
    if ballVisible then
        local bx, by = self.sceneApi.toViewport(ball.x, ball.y, layout, camera)
        local diameter = math.max(6, (ball.radius or 10) * 2 * layout.scale)
        self.ballToken.Position = self.ui.offset(bx, by)
        if self.ballDiameter ~= diameter then
            self.ballDiameter = diameter
            self.ballToken.Size = self.ui.offset(diameter, diameter)
        end
    end

    self:_renderGoalEffect(frame.goalEffect, ball, layout, camera)
    self:_renderFreeKick(frame.freeKick, layout, camera)
    self:_renderTrail(frame.trail, layout, camera, ball)

    local debug = frame.debugLines or EMPTY_LIST
    for index, lineFrame in ipairs(self.debugLines) do
        local line = debug[index]
        local lineVisible = line ~= nil and line.visible ~= false
        if lineVisible then
            local x1, y1 = self.sceneApi.toViewport(line.a.x, line.a.y, layout, camera)
            local x2, y2 = self.sceneApi.toViewport(line.b.x, line.b.y, layout, camera)
            placeLine(self.ui, lineFrame, x1, y1, x2, y2, 1.5)
            lineFrame.BackgroundColor3 = self.ui.color(line.color[1], line.color[2], line.color[3])
        elseif lineFrame.Visible then
            lineFrame.Visible = false
        end
    end
    return true
end

-- Goal celebration on top of the pitch; the effect also decides how visible the ball still is.
function Renderer:_renderGoalEffect(request, ball, layout, camera)
    local player = self.goalEffects
    if not player then
        if not request or not Renderer.GoalEffects then
            return
        end
        player = Renderer.GoalEffects.newPlayer(self.ui, self.ballToken.Parent)
        self.goalEffects = player
    end
    local alpha = 1
    if request and ball then
        local palette = self.scene.palette
        alpha = player:update(request, ball, function(x, y)
            return self.sceneApi.toViewport(x, y, layout, camera)
        end, layout.scale, {
            team = colorFrom(self.ui, palette, request.team == "blue" and "blue" or "red"),
            ball = colorFrom(self.ui, palette, "ball"),
        })
    else
        player:stop()
    end
    if self.ballAlpha ~= alpha then
        self.ballAlpha = alpha
        self.ballToken.BackgroundTransparency = 1 - alpha
        self.ballBorder.Transparency = 1 - alpha
    end
end

-- Ring around a free kick spot. Built the first time one is taken.
function Renderer:_renderFreeKick(freeKick, layout, camera)
    local ring = self.freeKickRing
    if not freeKick then
        if ring and ring.Visible then
            ring.Visible = false
        end
        return
    end
    if not ring then
        ring = create(self.ui, "Frame", self.ballToken.Parent, {
            Name = "FreeKickArea",
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = self.ui.color(255, 255, 255),
            BackgroundTransparency = 0.9,
            BorderSizePixel = 0,
            ZIndex = math.max(1, self.ballToken.ZIndex - 2),
        })
        create(self.ui, "UICorner", ring, { CornerRadius = self.ui.circleCorner })
        create(self.ui, "UIStroke", ring, { Color = self.ui.color(255, 214, 90), Thickness = 2 })
        self.freeKickRing = ring
    end
    local x, y = self.sceneApi.toViewport(freeKick.x, freeKick.y, layout, camera)
    local diameter = freeKick.radius * 2 * layout.scale
    ring.Position = self.ui.offset(x, y)
    ring.Size = self.ui.offset(diameter, diameter)
    ring.Visible = true
end

-- Fading dots behind the ball. Created only for views that supply a trail.
function Renderer:_renderTrail(trail, layout, camera, ball)
    self.trailTokens = self.trailTokens or {}
    self.trailTokenState = self.trailTokenState or {}
    if type(trail) ~= "table" then
        -- A missing trail must not leave the previous frame's dots visible.
        for _, token in ipairs(self.trailTokens) do
            if token.Visible then
                token.Visible = false
            end
        end
        return
    end
    for index, dot in ipairs(trail) do
        local token = self.trailTokens[index]
        if not token then
            token = makeCircle(self.ui, self.root, "BallTrail" .. index, 18,
                colorFrom(self.ui, self.scene.palette, "ball"))
            self.trailTokens[index] = token
        end
        local state = self.trailTokenState[index]
        if not state then
            state = {}
            self.trailTokenState[index] = state
        end
        local visible = dot.visible == true
        if token.Visible ~= visible then
            token.Visible = visible
        end
        if visible then
            local x, y = self.sceneApi.toViewport(dot.x, dot.y, layout, camera)
            local diameter = math.max(2, (4 + 8 * dot.strength) * layout.scale)
            -- Only touch Position when the dot moved by more than a quarter pixel: every write dirties the UI layout.
            if state.x == nil or math.abs(state.x - x) > 0.25 or math.abs(state.y - y) > 0.25 then
                state.x, state.y = x, y
                token.Position = self.ui.offset(x, y)
            end
            if state.diameter ~= diameter then
                state.diameter = diameter
                token.Size = self.ui.offset(diameter, diameter)
            end
            -- Dots close to the ball fade out instead of popping off, so a slowing ball keeps a short tail to the end.
            local near = 1
            if ball then
                local dx, dy = dot.x - ball.x, dot.y - ball.y
                local reach = (ball.radius or 10) * 2.2
                local distanceSquared = dx * dx + dy * dy
                near = distanceSquared >= reach * reach and 1 or math.sqrt(distanceSquared) / reach
            end
            local transparency = math.floor((1 - 0.55 * dot.strength * near) * 50 + 0.5) / 50
            if state.transparency ~= transparency then
                state.transparency = transparency
                token.BackgroundTransparency = transparency
            end
        end
    end
    -- Trails can shrink between frames; hide unused pooled Frames rather than leaving ghosts.
    for index = #trail + 1, #self.trailTokens do
        local token = self.trailTokens[index]
        if token.Visible then
            token.Visible = false
        end
    end
end

function Renderer:destroy()
    if self.gui then
        self.gui:Destroy()
        self.gui = nil
    elseif self.root then
        self.root:Destroy()
    end
    self.root = nil
end

return Renderer
