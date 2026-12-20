local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

-- The server owns and synchronizes the lobby playlist. Mute its shared group only for this
-- client while their match attribute is active, so lobby players on the same server still hear it.
task.spawn(function()
    -- The group is created by LobbyServer; give it time, but never wait forever if the server has no music.
    local musicGroup = game:GetService("SoundService"):WaitForChild("SimpleSoccerLobbyMusic", 30)
    if not musicGroup then
        return
    end
    local function updateLobbyMusicMute()
        musicGroup.Volume = (player:GetAttribute("SimpleSoccerInMatch") == true
            or player:GetAttribute("SimpleSoccerWatchingMatch") == true) and 0 or 1
    end
    updateLobbyMusicMute()
    player:GetAttributeChangedSignal("SimpleSoccerInMatch"):Connect(updateLobbyMusicMute)
    player:GetAttributeChangedSignal("SimpleSoccerWatchingMatch"):Connect(updateLobbyMusicMute)
end)
local StarterGui = game:GetService("StarterGui")

task.spawn(function()
    for _ = 1, 12 do
        local ok = pcall(function()
            StarterGui:SetCore("ResetButtonCallback", false)
        end)
        if ok then return end
        task.wait(0.25)
    end
    warn("Simple Soccer could not disable the Roblox reset button")
end)
local lab = ReplicatedStorage:WaitForChild("SimpleSoccerGame", 20)
if not lab then
    error("Simple Soccer: ReplicatedStorage.SimpleSoccerGame did not replicate")
end
local function setBootStage(stage, detail, bootError)
    lab:SetAttribute("ClientBootStage", stage)
    if detail then lab:SetAttribute("ClientBootDetail", detail) end
    if bootError then lab:SetAttribute("ClientBootError", tostring(bootError)) end
end
local remotes = lab:WaitForChild("Remotes", 20)
if not remotes then
    setBootStage("ERROR", "No se encontraron los canales de red", "Remotes no replicados")
    error("Simple Soccer: Remotes folder did not replicate")
end
local function requireRemote(name, className)
    local remote = remotes:WaitForChild(name, 20)
    if not remote or not remote:IsA(className) then
        local message = string.format("Remote %s missing or expected %s", name, className)
        setBootStage("ERROR", "No se pudo preparar la conexión", message)
        error("Simple Soccer: " .. message)
    end
    return remote
end
local inputRemote = requireRemote("Input", "RemoteEvent")
local snapshotRemote = requireRemote("Snapshot", "RemoteEvent")
local commandRemote = requireRemote("DebugCommand", "RemoteEvent")
local inputStream = requireRemote("InputStream", "UnreliableRemoteEvent")
local stateStream = requireRemote("StateStream", "UnreliableRemoteEvent")
local controlRemote = requireRemote("Control", "RemoteEvent")
local stadiumEventRemote = requireRemote("StadiumEvent", "RemoteEvent")
local stadiumCueRemote = requireRemote("StadiumCue", "UnreliableRemoteEvent")
local processStadiumCue = nil
local processStadiumEvent = nil
local handlePerformanceMessage = nil
local showPerformanceAward = nil
local clearPerformanceFeed = nil
local earlyPerformanceEvents = {}
local earlyStadiumEvents = {}
local breakawayAssistActive, breakawayAssistCarrierSlot = false, nil
local breakawayAssistMatchId, breakawayAssistRound = nil, nil
local processSnapshot = nil
local processStatePacket = nil
local processControlEvent = nil
local earlySnapshots = {}
local earlyStatePackets = {}
local earlyControlEvents = {}

local function retainEarly(queue, payload, limit)
    queue[#queue + 1] = payload
    if #queue > limit then
        table.remove(queue, 1)
    end
end

-- Register the listeners before requiring any gameplay module or waiting for input assets.
-- The ReplicatedStorage input-context name is resolved later; incoming state is buffered meanwhile.
snapshotRemote.OnClientEvent:Connect(function(snapshot)
    if processSnapshot then
        processSnapshot(snapshot)
    else
        retainEarly(earlySnapshots, snapshot, 4)
    end
end)
stateStream.OnClientEvent:Connect(function(packet)
    if processStatePacket then
        processStatePacket(packet)
    else
        retainEarly(earlyStatePackets, packet, 8)
    end
end)
controlRemote.OnClientEvent:Connect(function(kind, nonce)
    if processControlEvent then
        processControlEvent(kind, nonce)
    else
        retainEarly(earlyControlEvents, { kind = kind, nonce = nonce }, 8)
    end
end)
stadiumEventRemote.OnClientEvent:Connect(function(kind, payload)
    if processStadiumEvent then
        processStadiumEvent(kind, payload)
    else
        retainEarly(earlyStadiumEvents, { kind = kind, payload = payload }, 24)
    end
end)
-- Ball sounds are only worth playing at the moment they happen, so nothing is buffered.
stadiumCueRemote.OnClientEvent:Connect(function(isKick, ballSpeed)
    if processStadiumCue then
        processStadiumCue(isKick, ballSpeed)
    end
end)

setBootStage("LOADING_MODULES", "Módulos locales: física 2D, reglas 4v4, predicción y red")
local NetCodec = require(lab:WaitForChild("NetCodec"))
local NetInputClient = require(lab:WaitForChild("NetInputClient"))
local netInput = NetInputClient.new()
local NetPrediction = require(lab:WaitForChild("NetPrediction"))
local SnapshotBuffer = require(lab:WaitForChild("SnapshotBuffer"))
local presentation = SnapshotBuffer.new()
local NetMetrics = require(lab:WaitForChild("NetMetrics"))
local networkMetrics = NetMetrics.new()
local nextMetricsAt, nextHudAt = 0, 0
-- Opt-in (diagnostics): how long each rendered frame takes on this client, to tell client load from server load.
local frameSumMs, frameMaxMs, frameCount = 0, 0, 0
local function resetInputs(matchId, round, ack)
	networkMetrics:count("cancelledInputs", #netInput.pending)
	netInput:reset(matchId, round, ack)
end
local function confirmInputs(ack)
	local _, confirmed = netInput:confirm(ack, os.clock())
	for _, entry in ipairs(confirmed or {}) do
		networkMetrics:add("ackMs", entry.ms)
		networkMetrics:count("confirmedInputs")
	end
end
local bootstrap, ownSlot, latest
local lastAuthorityAt = 0
local nextPingAt = 0
local pingNonce = 0
local pingTimes = {}
local rtt = 0
local function sendWire(b, reliable)
	networkMetrics:count("inputPackets")
	networkMetrics:count("inputBytes", buffer.len(b))
	if reliable then
		networkMetrics:count("reliableFallbackPackets")
	end
	if reliable then
		inputRemote:FireServer(b)
	else
		inputStream:FireServer(b)
	end
end
local StadiumProfile2D = require(lab:WaitForChild("StadiumReference2D"))
local inputFolder = ReplicatedStorage:WaitForChild("Inputs", 20)
local inputContext = inputFolder and inputFolder:WaitForChild("SimpleSoccerControls", 20)
if not inputContext then
    setBootStage("ERROR", "No se encontraron los controles", "Inputs.SimpleSoccerControls no está disponible")
    error("Simple Soccer: ReplicatedStorage.Inputs.SimpleSoccerControls did not replicate")
end
local moveAction = inputContext:WaitForChild("Move", 10)
local kickAction = inputContext:WaitForChild("Kick", 10)
if not moveAction or not kickAction then
    setBootStage("ERROR", "Faltan acciones de control", "Se requieren Move y Kick")
    error("Simple Soccer: Move/Kick input actions did not replicate")
end

-- Touch devices (phones/tablets without a keyboard) get an on-screen stick + kick button.
-- Keyboard/gamepad keep using the Input Action System; both sources are merged.
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TouchInput = require(lab:WaitForChild("TouchInput"))
local GamepadInput = require(lab:WaitForChild("GamepadInput"))
local playerGui = player:WaitForChild("PlayerGui")

-- These are assigned as their modules are constructed below; keeping them forward-declared lets
-- controller navigation follow the active menu/modal without coupling input to UI internals.
local mainMenu, settingsPanel, shopPanel, profilePanel = nil, nil, nil, nil
local rumbleGamepad
local nextGamepadSelectionAt = 0
local function connectedGamepads()
    local ok, result = pcall(function()
        return UserInputService:GetConnectedGamepads()
    end)
    return ok and result or {}
end
local activeGamepad = connectedGamepads()[1]
local function gamepadUiActive()
    return (mainMenu ~= nil and not mainMenu.closed)
        or (settingsPanel ~= nil and settingsPanel.isOpen)
        or (shopPanel ~= nil and shopPanel.opened)
        or (profilePanel ~= nil and profilePanel.isOpen)
end
local maintainGamepadSelection
do
    local function selectableInfo(object, viewport)
        if not object or not (object:IsA("GuiButton") or object:IsA("TextBox")) or not object.Selectable then
            return nil
        end
        local screen
        local node = object
        while node and node ~= playerGui do
            if node:IsA("GuiObject") and not node.Visible then
                return nil
            end
            if node:IsA("ScreenGui") then
                if not node.Enabled then
                    return nil
                end
                screen = node
            end
            node = node.Parent
        end
        if not screen then
            return nil
        end
        local position, size = object.AbsolutePosition, object.AbsoluteSize
        if size.X <= 0 or size.Y <= 0 or position.X + size.X <= 0 or position.Y + size.Y <= 0
            or position.X >= viewport.X or position.Y >= viewport.Y then
            return nil
        end
        return screen.DisplayOrder
    end
    local selectionPriority = {
        CloseButton = 0, Close = 0,
        PlayButton = 1, RedTeam = 2, BlueTeam = 3,
        JoinButton = 4, PrivateJoin = 5, PrivateCreate = 6,
        CreateButton = 7, PrivateButton = 8, BackButton = 9,
        BrowserBack = 9, LobbyBackButton = 9,
        Tab_cosmetics = 4, Tab_passes = 5,
        FriendsToggle = 10, Hit = 15, Action = 16,
        SettingsButton = 25, ShopButton = 26,
    }
    function maintainGamepadSelection()
        if not activeGamepad then
            return
        end
        if not gamepadUiActive() then
            if GuiService.SelectedObject ~= nil then
                GuiService.SelectedObject = nil
            end
            return
        end
        local camera = workspace:FindFirstChildOfClass("Camera")
        if not camera then
            return
        end
        local viewport = camera.ViewportSize
        local candidates, highestOrder = {}, -math.huge
        for _, object in ipairs(playerGui:GetDescendants()) do
            local order = selectableInfo(object, viewport)
            if order then
                highestOrder = math.max(highestOrder, order)
                table.insert(candidates, {
                    object = object,
                    order = order,
                    priority = selectionPriority[object.Name] or 50,
                    position = object.AbsolutePosition,
                })
            end
        end
        if #candidates == 0 then
            GuiService.SelectedObject = nil
            return
        end
        local selected = GuiService.SelectedObject
        if selected and selectableInfo(selected, viewport) == highestOrder then
            return
        end
        table.sort(candidates, function(a, b)
            if a.order ~= b.order then return a.order > b.order end
            if a.priority ~= b.priority then return a.priority < b.priority end
            if a.position.Y ~= b.position.Y then return a.position.Y < b.position.Y end
            return a.position.X < b.position.X
        end)
        GuiService.SelectedObject = candidates[1].object
    end
end
pcall(function()
    GuiService.AutoSelectGuiEnabled = activeGamepad ~= nil
end)
pcall(function()
    GuiService.GuiNavigationEnabled = activeGamepad ~= nil
end)
playerGui.DescendantAdded:Connect(function(object)
    if object:IsA("GuiButton") or object:IsA("TextBox") then
        nextGamepadSelectionAt = 0
    end
end)

local touchControls = nil
if TouchInput.isTouchDevice(UserInputService) then
    -- The default Roblox thumbstick/jump button would fight our own controls.
    task.spawn(function()
        local scripts = player:WaitForChild("PlayerScripts", 20)
        local module = scripts and scripts:WaitForChild("PlayerModule", 20)
        if module then
            pcall(function()
                require(module):GetControls():Disable()
            end)
        end
    end)
    local touchGui = Instance.new("ScreenGui")
    touchGui.Name = "SimpleSoccerTouch"
    touchGui.ResetOnSpawn = false
    touchGui.IgnoreGuiInset = true
    touchGui.DisplayOrder = 30
    touchGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
    touchGui.Parent = playerGui
    touchControls = TouchInput.new(touchGui, UserInputService)
end
local ClassicReference230 = require(lab:WaitForChild("ClassicReference230"))
local StadiumAudio = require(lab:WaitForChild("StadiumAudio"))
local SettingsModel = require(lab:WaitForChild("SettingsModel"))
local MatchTiming = require(lab:WaitForChild("MatchTiming"))
local SettingsPanel = require(lab:WaitForChild("SettingsPanel"))
local CrowdChantDirector = require(lab:WaitForChild("CrowdChantDirector"))
-- Developer tooling (debug panel, probes and status attributes) exists only behind this flag.
local showDiagnostics = lab:GetAttribute("EnableSimpleSoccerDiagnostics") == true
local stadiumAudio = StadiumAudio.new({ diagnostics = showDiagnostics })
local chantDirector = CrowdChantDirector.new(stadiumAudio)
-- Settings: the model holds the volumes; the audio module applies them through SoundGroups.
local settingsModel = SettingsModel.new()

-- Keys the player chose in Configuración. Keyboard keys are written into the Input Action System bindings
-- (Move: Up/Down/Left/Right, Kick: KeyCode); gamepad keys are matched by name where the buttons are read.
local function isGamepadKickKey(keyName)
    return keyName == settingsModel:getBinding("gamepad", "kick")
        or keyName == settingsModel:getBinding("gamepad", "kickAlt")
        or keyName == settingsModel:getBinding("gamepad", "kickTrigger")
end
local function applyKeyboardBindings()
    local function keyCode(id)
        local ok, code = pcall(function() return Enum.KeyCode[settingsModel:getBinding("keyboard", id)] end)
        return ok and code or nil
    end
    local move = moveAction:FindFirstChild("KeyboardWASD")
    if move then
        for property, id in pairs({ Up = "moveUp", Down = "moveDown", Left = "moveLeft", Right = "moveRight" }) do
            local code = keyCode(id)
            if code then pcall(function() move[property] = code end) end
        end
    end
    local kick = kickAction:FindFirstChild("KeyboardX")
    local kickCode = keyCode("kick")
    if kick and kickCode then pcall(function() kick.KeyCode = kickCode end) end
end
settingsModel:subscribeBindings(applyKeyboardBindings)

-- Touch layout chosen in Configuración (sizes, opacity, parked positions) and the drag editor.
if touchControls then
    settingsModel:subscribeTouch(function()
        local function position(target)
            local x, y = settingsModel:getTouchPosition(target)
            return x and { x = x, y = y } or nil
        end
        touchControls:setLayout({
            stickScale = settingsModel:getTouch("stickScale"),
            kickScale = settingsModel:getTouch("kickScale"),
            opacity = settingsModel:getTouch("opacity"),
        }, position("stick"), position("kick"))
    end)
    settingsModel:onTouchEdit(function()
        if settingsPanel then settingsPanel:close() end
        touchControls:beginEdit(function(target, x, y)
            settingsModel:setTouchPosition(target, x, y)
        end, function()
            settingsModel:setTouchPosition("stick", nil, nil)
            settingsModel:setTouchPosition("kick", nil, nil)
        end, nil)
    end)
end
settingsModel:subscribe(function(id, value)
    stadiumAudio:SetMixVolume(id, value)
end)
settingsPanel = SettingsPanel.new({ playerGui = playerGui, model = settingsModel })
-- Saved settings: ask the server for them once ("hello" -> "load"), then send every change a moment after it
-- happens. Changes made before the saved data arrives are not sent, so they can never overwrite it.
do
    local syncRemote = lab:WaitForChild("Remotes"):WaitForChild("SettingsSync", 15)
    if syncRemote and syncRemote:IsA("RemoteEvent") then
        local loaded, saveQueued = false, false
        settingsModel:onChanged(function()
            if not loaded or saveQueued then
                return
            end
            saveQueued = true
            task.delay(1.5, function()
                saveQueued = false
                syncRemote:FireServer("save", settingsModel:serialize())
            end)
        end)
        syncRemote.OnClientEvent:Connect(function(kind, data)
            if kind == "load" and not loaded then
                if data ~= nil then
                    local applied, failure = pcall(function()
                        return settingsModel:applySaved(data)
                    end)
                    if not applied then
                        warn("Simple Soccer could not apply saved settings: " .. tostring(failure))
                    end
                end
                loaded = true
            end
        end)
        syncRemote:FireServer("hello")
    else
        warn("Simple Soccer settings will not be saved: SettingsSync remote missing")
    end
end
-- Ping readout (Configuración > Mostrar ping): Roblox's own "Data Ping" first, the input round trip as backup.
do
    local PingMeter = require(lab:WaitForChild("PingMeter"))
    local pingGui = Instance.new("ScreenGui")
    pingGui.Name = "SimpleSoccerPing"
    pingGui.ResetOnSpawn = false
    pingGui.IgnoreGuiInset = true
    pingGui.DisplayOrder = 40
    pingGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
    pingGui.Parent = player:WaitForChild("PlayerGui")
    local pingMeter = PingMeter.new(pingGui, {
        function()
            return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
        end,
        function()
            local rtt = netInput:rttSeconds()
            return rtt and rtt * 1000 or nil
        end,
    })
    settingsModel:subscribeShowPing(function(show)
        pingMeter:setVisible(show)
    end)
end
-- Shop: cosmetics bought with money. Every client reads each player's equipped cosmetic from a
-- replicated Player attribute, so the server and all other players see it on the disc.
local ShopCatalog = require(lab:WaitForChild("ShopCatalog"))
local PlayStyles = require(lab:WaitForChild("PlayStyles"))
local HudInsets = require(lab:WaitForChild("HudInsets"))
local styleState = require(lab:WaitForChild("StyleState")).new()
local StyleIcons = require(lab:WaitForChild("StyleIcons"))
-- Prediction of the player's own disc. Everything else (ball, other discs) stays on the shared interpolated
-- timeline, and PredictionGate decides each frame how much of the prediction may be drawn. One table because
-- this script is close to Luau's limit of 200 local variables. PredictionEnabled = false turns it all off.
local pred = {
	options = {
		styleOf = function()
			return styleState.known and styleState.equipped or nil
		end,
	},
	gate = require(lab:WaitForChild("PredictionGate")).new(),
	others = {},
	maxLead = 0.15,
}
pred.model = NetPrediction.new(pred.options)
-- Goal replay state lives in one table: this script is close to Luau's limit of 200 local variables.
local replay = { probe = require(lab:WaitForChild("FrameProbe")).new(), director = require(lab:WaitForChild("ReplayDirector")), pending = nil, state = nil, view = nil, poses = {} }
replay.recorder = replay.director.newRecorder()
-- Goal effect cards: one panel for the lobby bar, the shop and the inventory, created the first time it is asked for.
replay.getCards = function()
    if replay.cards == nil and not replay.cardsFailed then
        local built, result = pcall(function()
            return require(lab:WaitForChild("GoalCardPanel")).new({
                playerGui = player:WaitForChild("PlayerGui"),
                remote = remotes:WaitForChild("Cards", 10),
            })
        end)
        if built then
            replay.cards = result
        else
            replay.cardsFailed = true
        end
    end
    return replay.cards
end
local CosmeticArt = require(lab:WaitForChild("CosmeticArt"))
local equippedCosmetics = {}
local cosmeticPlayerConnections = {}

local function refreshEquippedCosmetic(other)
    local userId = other.UserId
    if type(userId) ~= "number" then return end
    local id = other:GetAttribute("SimpleSoccerCosmetic")
    equippedCosmetics[userId] = type(id) == "string" and id ~= "" and id or nil
end

local function trackCosmeticPlayer(other)
    refreshEquippedCosmetic(other)
    local previous = cosmeticPlayerConnections[other]
    if previous then previous:Disconnect() end
    cosmeticPlayerConnections[other] = other:GetAttributeChangedSignal("SimpleSoccerCosmetic"):Connect(function()
        refreshEquippedCosmetic(other)
    end)
end

local function untrackCosmeticPlayer(other)
    local connection = cosmeticPlayerConnections[other]
    if connection then
        connection:Disconnect()
        cosmeticPlayerConnections[other] = nil
    end
    equippedCosmetics[other.UserId] = nil
end

Players.PlayerAdded:Connect(trackCosmeticPlayer)
Players.PlayerRemoving:Connect(untrackCosmeticPlayer)
for _, other in ipairs(Players:GetPlayers()) do trackCosmeticPlayer(other) end

local function cosmeticOfUser(userId)
    return equippedCosmetics[userId]
end
-- The playback deps that only exist later (renderer, scene) are filled in where the menu is built.
local shopOptions = {
    player = player,
    playerGui = player:WaitForChild("PlayerGui"),
    Catalog = ShopCatalog,
    keyName = function() return not settingsModel.capturing and settingsModel:getBinding("keyboard", "shop") or "" end,
    keyLabel = function() return SettingsModel.keyLabel(settingsModel:getBinding("keyboard", "shop")) end,
    Styles = PlayStyles,
    Icons = StyleIcons,
    styleState = styleState,
    Art = CosmeticArt,
    getCards = function()
        return replay.getCards()
    end,
    -- Cosmetic playback is optional and expensive; do not require its modules during match startup.
    loadPreviewDependencies = function()
        return {
            Preview = require(lab:WaitForChild("MenuPreview")),
            Plays = require(lab:WaitForChild("ShowcasePlays")),
            physics = require(lab:WaitForChild("ShowcasePhysics")),
            ballSoundGate = require(lab:WaitForChild("BallSoundGate")),
        }
    end,
}
local shopBuilt
shopBuilt, shopPanel = pcall(function()
    return require(lab:WaitForChild("ShopPanel")).new(shopOptions)
end)
if not shopBuilt then
    warn("Simple Soccer shop unavailable: " .. tostring(shopPanel))
    shopPanel = nil
end
task.spawn(function()
    local shopRemote = remotes:WaitForChild("Shop", 60)
    if shopPanel and shopRemote then
        shopPanel:setRemote(shopRemote)
    end
    if shopRemote then
        -- Only this player is told which style is worn; ask once in case the first message came before we listened.
        shopRemote.OnClientEvent:Connect(function(kind, id, ok, owned)
            if kind == "styles" and ok == true and type(id) == "string" then
                styleState:set(id, type(owned) == "string" and owned or "")
            end
        end)
        shopRemote:FireServer("styles")
    end
end)
-- Touch controls must not steer the player while a finger is working the settings window.
settingsPanel:onToggle(function(isOpen)
    if touchControls then
        if isOpen then
            touchControls:release()
        end
        touchControls.paused = isOpen
    end
end)
-- The server rolls one visual pitch per match and announces it with "mapTheme" and "matchSync".
-- The scene is built later in this file, so keep the announced id until applyMapTheme is ready.
local currentMapId = "normal"
local applyMapTheme = nil
local function noteMap(id)
    if type(id) ~= "string" or id == currentMapId then
        return
    end
    currentMapId = id
    if applyMapTheme then
        applyMapTheme()
    end
end

-- Área del tiro libre en curso, según el último aviso del servidor.
local freeKickView = nil
processStadiumEvent = function(kind, payload)
    if kind == "mapTheme" then
        noteMap(payload and payload.map)
        return
    end
    if kind == "matchSync" and payload then
        noteMap(payload.map)
        freeKickView = payload.freeKick and payload.freeKick.active and payload.freeKick or nil
        if freeKickView then freeKickView.matchId, freeKickView.round = payload.matchId, payload.round end
    end
    if kind == "goalEffect" then
        replay.scorer = payload
        return
    end
    if kind == "freeKick" then
        freeKickView = payload and payload.active and payload or nil
        return
    end
    if kind == "goalReplay" and type(payload) == "table" and type(payload.goalTick) == "number"
        and type(payload.startTick) == "number" and type(payload.endTick) == "number" then
        replay.pending = { info = payload, at = os.clock() }
        return
    end
    if kind == "goalReplaySkip" then
        replay.pending = nil
        replay.finish()
        return
    end
    if kind == "breakawayAssist" then
        breakawayAssistActive = payload ~= nil and payload.active == true
        breakawayAssistCarrierSlot = breakawayAssistActive and payload.carrierSlot or nil
        breakawayAssistMatchId = payload and payload.matchId or nil
        breakawayAssistRound = payload and payload.round or nil
        return
    end
    if kind == "matchSync" then
        breakawayAssistActive, breakawayAssistCarrierSlot = false, nil
        breakawayAssistMatchId, breakawayAssistRound = payload and payload.matchId or nil, payload and payload.round or nil
    end
    if kind == "matchSync" or kind == "performanceSync" or kind == "performanceReset" or kind == "performanceAward" then
        if handlePerformanceMessage then
            handlePerformanceMessage(kind, payload)
        else
            retainEarly(earlyPerformanceEvents, { kind = kind, payload = payload }, 64)
        end
        if kind ~= "matchSync" then return end
    end
    local ok, failure = pcall(function()
        stadiumAudio:HandleEvent(kind, payload)
        chantDirector:HandleEvent(kind)
    end)
    if showDiagnostics then
        lab:SetAttribute("LastStadiumEventReceived", tostring(kind))
        lab:SetAttribute("LastStadiumAudioError", not ok and tostring(failure) or nil)
    end
    if not ok then
        warn("Stadium audio event failed: " .. tostring(kind) .. " | " .. tostring(failure))
    end
end
processStadiumCue = function(isKick, ballSpeed)
    replay.probe:note(isKick == true and "ballKick" or "ballTouch")
    local ok, failure = pcall(function()
        stadiumAudio:PlayBallImpact({ impactType = isKick == true and "kick" or "touch", ballSpeed = ballSpeed })
    end)
    if not ok then
        warn("Stadium ball audio failed: " .. tostring(failure))
    end
end
local stadiumRenderer = nil
-- Each client owns its cosmetic trail; the server still owns all ball movement and settings persistence.
local ballTrailController = require(lab:WaitForChild("BallTrail")).new()
settingsModel:subscribeFlag("ballTrail", function(on)
    ballTrailController:setEnabled(on)
end)
-- Aim arc (Configuración > Arco de dirección): the renderer reads its `aimArc` field on every frame.
settingsModel:subscribeFlag("aimArc", function(on)
    if stadiumRenderer then
        stadiumRenderer.aimArc = on
    end
end)
local createMainMenu = nil
local returnToLobby = nil
-- Shared waiting room (LobbyClient). Built defensively: if anything fails the menu works without it.
local lobbyClient = nil
local LobbyViewModule = require(lab:WaitForChild("LobbyView"))
local UiIcons = require(lab:WaitForChild("UiIcons"))
local function nameOfPlayer(userId)
    local other = Players:GetPlayerByUserId(userId)
    return other and (other.DisplayName ~= "" and other.DisplayName or other.Name) or "Jugador"
end
local matchHud = nil
local firstRenderReady = false

local snapshotAge = 0
local lastSentX, lastSentY, lastSentKick = 0, 0, false
local syntheticInputDelayMs = 0
local delayedInputQueue = {}

-- The whole developer panel. Normal players never create these instances.
local function buildDiagnostics()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SimpleSoccerDebug"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 30
	gui.Parent = player:WaitForChild("PlayerGui")
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromOffset(500, 190)
	label.Position = UDim2.fromOffset(14, 14)
	label.BackgroundTransparency = 0.18
	label.BackgroundColor3 = Color3.fromRGB(15, 20, 25)
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.Code
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = "Simple Soccer diagnostics | opt-in"
	label.Parent = gui

	local predictionLabel = Instance.new("TextLabel")
	predictionLabel.Name = "NetworkPredictionDebug"
	predictionLabel.Size = UDim2.fromOffset(370, 90)
	predictionLabel.Position = UDim2.new(1, -384, 0, 14)
	predictionLabel.BackgroundTransparency = 0.18
	predictionLabel.BackgroundColor3 = Color3.fromRGB(15, 20, 25)
	predictionLabel.TextColor3 = Color3.fromRGB(255, 235, 150)
	predictionLabel.Font = Enum.Font.Code
	predictionLabel.TextSize = 13
	predictionLabel.TextXAlignment = Enum.TextXAlignment.Left
	predictionLabel.TextYAlignment = Enum.TextYAlignment.Top
	predictionLabel.TextWrapped = true
	predictionLabel.Text = "Interpolación autoritativa compartida | estado 60 Hz"
	predictionLabel.Parent = gui
	-- Client-local console: PlayerGui.SimpleSoccerDebug.NetworkDiagnostics:Invoke().
	local networkDiagnostics = Instance.new("BindableFunction")
	networkDiagnostics.Name = "NetworkDiagnostics"
	networkDiagnostics.OnInvoke = function()
		local report = networkMetrics:report()
		report.presentation = presentation.status and table.clone(presentation.status) or nil
		report.pendingInputs = #netInput.pending
		report.authority = latest
				and {
					matchId = latest.matchId,
					round = latest.round,
					tick = latest.tick,
					ownSlot = ownSlot,
					ageMs = math.max(0, os.clock() - lastAuthorityAt) * 1000,
				}
			or nil
		report.inputs = { sequence = netInput.seq, acknowledged = netInput.ack, mask = netInput.mask }
		report.presentationTick = presentation.status and presentation.status.tick or nil
		report.inputRttMs = (netInput:rttSeconds() or 0) * 1000
		return report
	end
	networkDiagnostics.Parent = gui
	local calibrationLabel = Instance.new("TextLabel")
	calibrationLabel.Name = "StadiumCalibrationDebug"
	calibrationLabel.Size = UDim2.fromOffset(760, 82)
	calibrationLabel.Position = UDim2.fromOffset(14, 466)
	calibrationLabel.BackgroundTransparency = 0.18
	calibrationLabel.BackgroundColor3 = Color3.fromRGB(15, 20, 25)
	calibrationLabel.TextColor3 = Color3.fromRGB(190, 225, 255)
	calibrationLabel.Font = Enum.Font.Code
	calibrationLabel.TextSize = 12
	calibrationLabel.TextXAlignment = Enum.TextXAlignment.Left
	calibrationLabel.TextYAlignment = Enum.TextYAlignment.Top
	calibrationLabel.TextWrapped = true
	local bounds = StadiumProfile2D.Bounds
	local goals = StadiumProfile2D.Goals
	local studsPerUnit = StadiumProfile2D.Presentation.studsPerUnit
	calibrationLabel.Text = string.format(
		"CLASSIC | physics/presentation reference independent classic-game reference\nLogical %dx%d | goal opening %d | geometry %dP/%dS/%dV/%d posts\nVisual %.2f studs/unit | independent reference; official comparison pending",
		bounds.spanWidth,
		bounds.spanHeight,
		goals.openingWidth,
		#ClassicReference230.planes,
		#ClassicReference230.segments,
		#ClassicReference230.vertices,
		#ClassicReference230.posts,
		studsPerUnit
	)
	calibrationLabel.Parent = gui

	local function makeButton(name, text, x, width, y)
		local button = Instance.new("TextButton")
		button.Name = name
		button.Size = UDim2.fromOffset(width, 30)
		button.Position = UDim2.fromOffset(x, y)
		button.BackgroundColor3 = Color3.fromRGB(35, 55, 70)
		button.TextColor3 = Color3.new(1, 1, 1)
		button.Font = Enum.Font.GothamMedium
		button.TextSize = 13
		button.Text = text
		button.Parent = gui
		return button
	end
	local resetButton = makeButton("ResetScenario", "Reiniciar", 14, 92, 212)
	local kickSetupButton = makeButton("KickScenario", "Preparar patada", 112, 122, 212)
	local wallSetupButton = makeButton("WallScenario", "Probar pared", 240, 102, 212)
	local recordButton = makeButton("RecordingToggle", "Pausar registro", 348, 120, 212)
	local headOnButton = makeButton("PairHeadOn", "Choque frontal", 14, 132, 248)
	local obliqueButton = makeButton("PairOblique", "Choque oblicuo", 152, 132, 248)
	local overlapButton = makeButton("PairOverlap", "Centros coincidentes", 290, 178, 248)
	local crowdOverlapButton = makeButton("CrowdOverlap", "Trío solapado", 14, 132, 284)
	local crowdApproachButton = makeButton("CrowdApproach", "Dos al balón", 152, 132, 284)
	local fastCrossingButton = makeButton("FastCrossing", "Cruce rápido", 290, 132, 284)
	local fastBallButton = makeButton("FastBall", "Jugador-balón rápido", 14, 142, 320)
	local speedRunButton = makeButton("SpeedRun", "Velocidad constante", 14, 152, 356)
	local regressionButton = makeButton("RegressionSuite", "Ejecutar pruebas", 174, 160, 356)
	local fastDiagonalButton = makeButton("FastDiagonal", "Diagonal rápida", 162, 132, 320)
	local multiWallButton = makeButton("MultiWall", "Rebotes múltiples", 300, 160, 320)
	local goalTestButton = makeButton("GoalTest", "Tiro a gol", 14, 120, 392)
	local latencyButtons = {}
	for index, delayMs in ipairs({ 0, 50, 100, 150, 200, 300, 500 }) do
		latencyButtons[delayMs] = makeButton(
			"InputDelay" .. delayMs,
			delayMs == 0 and "Delay 0" or (tostring(delayMs) .. " ms"),
			14 + (index - 1) * 70,
			66,
			428
		)
	end
	resetButton.Activated:Connect(function()
		commandRemote:FireServer("reset")
	end)
	kickSetupButton.Activated:Connect(function()
		commandRemote:FireServer("setupKick")
	end)
	wallSetupButton.Activated:Connect(function()
		commandRemote:FireServer("setupWall")
	end)
	recordButton.Activated:Connect(function()
		commandRemote:FireServer("toggleRecording")
	end)
	headOnButton.Activated:Connect(function()
		commandRemote:FireServer("setupPairHeadOn")
	end)
	obliqueButton.Activated:Connect(function()
		commandRemote:FireServer("setupPairOblique")
	end)
	overlapButton.Activated:Connect(function()
		commandRemote:FireServer("setupPairOverlap")
	end)
	crowdOverlapButton.Activated:Connect(function()
		commandRemote:FireServer("setupCrowdOverlap")
	end)
	crowdApproachButton.Activated:Connect(function()
		commandRemote:FireServer("setupCrowdApproach")
	end)
	fastCrossingButton.Activated:Connect(function()
		commandRemote:FireServer("setupPairFastCrossing")
	end)
	fastBallButton.Activated:Connect(function()
		commandRemote:FireServer("setupBallFastCrossing")
	end)
	speedRunButton.Activated:Connect(function()
		commandRemote:FireServer("setupSpeedRun")
	end)
	regressionButton.Activated:Connect(function()
		commandRemote:FireServer("runRegressionSuite")
	end)
	fastDiagonalButton.Activated:Connect(function()
		commandRemote:FireServer("setupBallFastDiagonal")
	end)
	multiWallButton.Activated:Connect(function()
		commandRemote:FireServer("setupMultiWall")
	end)
	goalTestButton.Activated:Connect(function()
		commandRemote:FireServer("setupGoalTest")
	end)

	local function setSyntheticInputDelay(delayMs)
		syntheticInputDelayMs = delayMs
		table.clear(delayedInputQueue)
		lastSentX, lastSentY, lastSentKick = nil, nil, nil
		for value, button in pairs(latencyButtons) do
			button.BackgroundColor3 = value == delayMs and Color3.fromRGB(130, 95, 30) or Color3.fromRGB(35, 55, 70)
		end
	end
	for delayMs, button in pairs(latencyButtons) do
		button.Activated:Connect(function()
			setSyntheticInputDelay(delayMs)
		end)
	end
	return { label = label, prediction = predictionLabel, record = recordButton }
end
local diagnostics = showDiagnostics and buildDiagnostics() or nil

matchHud = Instance.new("ScreenGui")
matchHud.Name = "SimpleSoccerHUD"
matchHud.ResetOnSpawn = false
matchHud.IgnoreGuiInset = true
matchHud.DisplayOrder = 20
matchHud.Parent = player:WaitForChild("PlayerGui")
matchHud.Enabled = false

-- Discreet game version: it belongs to the match HUD, so it never appears in menus or replays.
local versionLabel = Instance.new("TextLabel")
versionLabel.Name = "GameVersion"
versionLabel.AnchorPoint = Vector2.new(0, 1)
versionLabel.Position = UDim2.new(0, 12, 1, -8)
versionLabel.Size = UDim2.fromOffset(110, 18)
versionLabel.BackgroundTransparency = 1
versionLabel.BorderSizePixel = 0
versionLabel.Font = Enum.Font.GothamMedium
versionLabel.Text = "v" .. SettingsModel.GameVersion
versionLabel.TextSize = 13
versionLabel.TextColor3 = Color3.new(1, 1, 1)
versionLabel.TextTransparency = 0.48
versionLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
versionLabel.TextStrokeTransparency = 0.88
versionLabel.TextXAlignment = Enum.TextXAlignment.Left
versionLabel.Active = false
versionLabel.Visible = settingsModel:getShowVersion()
versionLabel.ZIndex = 2
versionLabel.Parent = matchHud
settingsModel:subscribeShowVersion(function(show)
    versionLabel.Visible = show
end)

-- Wrapped in a block (with its few shared names declared above it): the client script is close to Luau's limit of 200 locals.
local animateUi, cancelUiTweens, awardGuiInset, clearAwardFeed
do
    local TweenService = game:GetService("TweenService")
    local TextService = game:GetService("TextService")

    local uiTweens = setmetatable({}, { __mode = "k" })

    function animateUi(object, seconds, goal, style, direction)
    	local propertyTweens = uiTweens[object]
    	if not propertyTweens then
    		propertyTweens = {}
    		uiTweens[object] = propertyTweens
    	end

    	local previousTweens = {}
    	for property in pairs(goal) do
    		local previous = propertyTweens[property]
    		if previous then
    			previousTweens[previous] = true
    		end
    	end
    	for previous in pairs(previousTweens) do
    		previous:Cancel()
    	end
    	-- Re-register after cancellation in case Completed ran immediately and cleared the map.
    	uiTweens[object] = propertyTweens

    	local animation = TweenService:Create(object,
    		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), goal)
    	for property in pairs(goal) do
    		propertyTweens[property] = animation
    	end
    	animation.Completed:Connect(function()
    		for property, current in pairs(propertyTweens) do
    			if current == animation then
    				propertyTweens[property] = nil
    			end
    		end
    		if next(propertyTweens) == nil and uiTweens[object] == propertyTweens then
    			uiTweens[object] = nil
    		end
    	end)
    	animation:Play()
    	return animation
    end

    function cancelUiTweens(object)
    	local propertyTweens = uiTweens[object]
    	if not propertyTweens then return end
    	local active = {}
    	for _, animation in pairs(propertyTweens) do
    		active[animation] = true
    	end
    	uiTweens[object] = nil
    	for animation in pairs(active) do
    		animation:Cancel()
    	end
    end
    local awardToastContainer = Instance.new("Frame")
    awardToastContainer.Name = "MatchAwardFeed"
    awardToastContainer.AnchorPoint = Vector2.new(1, 0)
    awardGuiInset = game:GetService("GuiService"):GetGuiInset()
    awardToastContainer.Position = UDim2.new(1, -10, 0, awardGuiInset.Y + 8)
    awardToastContainer.Size = UDim2.fromOffset(220, 106)
    awardToastContainer.BackgroundTransparency = 1
    awardToastContainer.Parent = matchHud

    -- Preserve the compact 220 px design on desktop, but reduce it on narrow phones.
    local awardFeedScale = Instance.new("UIScale")
    awardFeedScale.Parent = awardToastContainer
    local function updateAwardFeedScale()
        local width = matchHud.AbsoluteSize.X
        local scale = width > 0 and math.clamp(width / 420, 0.75, 1) or 1
        -- AnchorPoint.Y = 0 keeps the top edge at the safe-area offset while scaling.
        awardFeedScale.Scale = scale
        -- On narrow screens the feed would sit under the centred match clock: start below it.
        local top = awardGuiInset.Y + 8
        if width > 0 and width < 600 then top = math.max(top, 112) end
        awardToastContainer.Position = UDim2.new(1, -10, 0, top)
    end
    matchHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateAwardFeedScale)
    updateAwardFeedScale()

    local awardToastLayout = Instance.new("UIListLayout")
    awardToastLayout.FillDirection = Enum.FillDirection.Vertical
    awardToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    awardToastLayout.VerticalAlignment = Enum.VerticalAlignment.Top
    awardToastLayout.SortOrder = Enum.SortOrder.LayoutOrder
    awardToastLayout.Padding = UDim.new(0, 3)
    awardToastLayout.Parent = awardToastContainer

    -- Small right-aligned stack: at most three active notices, each sized to its label.
    local awardToastSequence = 0
    local activeAwardWrappers = {}

    function clearAwardFeed()
        for _, wrapper in ipairs(activeAwardWrappers) do
            if wrapper and wrapper.Parent then
                local card = wrapper:FindFirstChild("Card")
                if card then
                    cancelUiTweens(card)
                end
                wrapper:Destroy()
            end
        end
        table.clear(activeAwardWrappers)
        for _, child in ipairs(awardToastContainer:GetChildren()) do
            if child:IsA("Frame") and child ~= awardToastLayout then
                child:Destroy()
            end
        end
    end

    local function addAwardDots(parent, dotColor, dotTransparency, columns, rows, spacing)
        for row = 1, rows do
            for column = 1, columns do
                local dot = Instance.new("Frame")
                dot.Name = "TextureDot"
                dot.Size = UDim2.fromOffset(3, 3)
                dot.Position = UDim2.fromOffset(5 + (column - 1) * spacing, 5 + (row - 1) * spacing)
                dot.BackgroundColor3 = dotColor
                dot.BackgroundTransparency = dotTransparency
                dot.BorderSizePixel = 0
                dot.Parent = parent
                Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
            end
        end
    end

    -- Each award is a small drawn icon (see UiIcons), never a text symbol: fonts can show those as boxes.
    local awardIcons = {
        ["Gol"] = "ball",
        ["Autogol"] = "ballx",
        ["Asistencia directa"] = "chevron2",
        ["Asistencia indirecta"] = "chevron2",
        ["Preasistencia"] = "chevron2",
        ["Pase clave"] = "arrow",
        ["Pase progresivo"] = "arrow",
        ["Cambio de orientación"] = "swap",
        ["Intercepción"] = "diamond",
        ["Intercepción clave"] = "diamond",
        ["Recuperación"] = "diamond",
        ["Corte clave"] = "diamondfill",
        ["Parada decisiva"] = "diamondfill",
        ["Entrada ganada"] = "diamondfill",
        ["Pérdida peligrosa"] = "alert",
        ["Pérdida crítica"] = "alert",
        ["Despeje"] = "chevron",
        ["Tiro a puerta"] = "arrow",
    }

    local function createAwardToast(award)
        awardToastSequence += 1
        local eventName = tostring(award.eventName or "Acción")
        -- Count Unicode characters, not UTF-8 bytes (Spanish labels contain accents).
        local eventLength = utf8.len(eventName) or #eventName
        local eventFontSize = eventLength >= 21 and 13 or (eventLength >= 15 and 14 or 16)
        local textBounds = TextService:GetTextSize(
            eventName,
            eventFontSize,
            Enum.Font.GothamBold,
            Vector2.new(220, 22)
        )
        local leftWidth = math.clamp(math.ceil(textBounds.X + 32), 68, 200)
        local pointsWidth = 48
        local totalWidth = leftWidth + pointsWidth
        local positiveAward = (award.points or 0) > 0

        local wrapper = Instance.new("Frame")
        wrapper.Name = "AwardRow_" .. tostring(awardToastSequence)
        wrapper.Size = UDim2.fromOffset(totalWidth, 28)
        wrapper.BackgroundTransparency = 1
        wrapper.BorderSizePixel = 0
        wrapper.LayoutOrder = -awardToastSequence
        wrapper.Parent = awardToastContainer

        local toast = Instance.new("CanvasGroup")
        toast.Name = "Card"
        toast.AnchorPoint = Vector2.new(1, 0)
        toast.Position = UDim2.new(1, 18, 0, 0)
        toast.Size = UDim2.fromOffset(totalWidth, 28)
        toast.BackgroundColor3 = Color3.fromRGB(29, 46, 34)
        toast.BackgroundTransparency = 0
        toast.GroupTransparency = 1
        toast.BorderSizePixel = 0
        toast.ClipsDescendants = true
        toast.Parent = wrapper

        Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 4)
        local outline = Instance.new("UIStroke", toast)
        outline.Color = Color3.fromRGB(21, 35, 26)
        outline.Transparency = 0.18
        outline.Thickness = 1

        local creamPanel = Instance.new("Frame")
        creamPanel.Name = "EventPanel"
        creamPanel.Size = UDim2.fromOffset(leftWidth, 28)
        creamPanel.BackgroundColor3 = Color3.fromRGB(246, 240, 218)
        creamPanel.BorderSizePixel = 0
        creamPanel.ClipsDescendants = true
        creamPanel.Parent = toast
        addAwardDots(creamPanel, Color3.fromRGB(216, 207, 174), 0.66, math.ceil(leftWidth / 9), 2, 9)

        local pointsPanel = Instance.new("Frame")
        pointsPanel.Name = "PointsPanel"
        pointsPanel.Position = UDim2.fromOffset(leftWidth, 0)
        pointsPanel.Size = UDim2.fromOffset(pointsWidth, 28)
        pointsPanel.BackgroundColor3 = Color3.fromRGB(27, 45, 33)
        pointsPanel.BorderSizePixel = 0
        pointsPanel.ClipsDescendants = true
        pointsPanel.Parent = toast
        addAwardDots(pointsPanel, Color3.fromRGB(77, 105, 78), 0.78, 5, 2, 9)

        local eventIcon = UiIcons.make(creamPanel, awardIcons[eventName] or "diamondfill", 16,
            Color3.fromRGB(38, 43, 35), Color3.fromRGB(214, 76, 60))
        eventIcon.Name = "EventIcon"
        eventIcon.Position = UDim2.fromOffset(14, 14)

        local eventLabel = Instance.new("TextLabel")
        eventLabel.Name = "EventName"
        eventLabel.Position = UDim2.fromOffset(28, 0)
        eventLabel.Size = UDim2.new(1, -32, 1, 0)
        eventLabel.BackgroundTransparency = 1
        eventLabel.Font = Enum.Font.GothamBold
        eventLabel.Text = eventName
        eventLabel.TextSize = eventFontSize
        eventLabel.TextColor3 = Color3.fromRGB(35, 39, 33)
        eventLabel.TextXAlignment = Enum.TextXAlignment.Left
        eventLabel.TextYAlignment = Enum.TextYAlignment.Center
        eventLabel.TextTruncate = Enum.TextTruncate.AtEnd
        eventLabel.TextWrapped = false
        eventLabel.Parent = creamPanel

        local pointsLabel = Instance.new("TextLabel")
        pointsLabel.Name = "Points"
        pointsLabel.Size = UDim2.fromScale(1, 1)
        pointsLabel.BackgroundTransparency = 1
        pointsLabel.Font = Enum.Font.GothamBlack
        pointsLabel.Text = positiveAward and ("+" .. tostring(award.points)) or tostring(award.points or 0)
        pointsLabel.TextSize = 17
        pointsLabel.TextColor3 = positiveAward and Color3.fromRGB(76, 225, 133) or Color3.fromRGB(222, 143, 119)
        pointsLabel.TextXAlignment = Enum.TextXAlignment.Center
        pointsLabel.TextYAlignment = Enum.TextYAlignment.Center
        pointsLabel.Parent = pointsPanel

        return wrapper, toast
    end

    local function removeAwardWrapper(wrapper)
        for index, existing in ipairs(activeAwardWrappers) do
            if existing == wrapper then
                table.remove(activeAwardWrappers, index)
                break
            end
        end
        if wrapper and wrapper.Parent then
            local card = wrapper:FindFirstChild("Card")
            if card then cancelUiTweens(card) end
            wrapper:Destroy()
        end
    end

    local function showAwardToast(award)
        if type(award) ~= "table" or type(award.points) ~= "number" then return end

        -- awardSeq is the authoritative duplicate guard in handlePerformanceMessage.
        -- Do not collapse separate valid actions just because their labels and points match.
        local wrapper, toast = createAwardToast(award)
        table.insert(activeAwardWrappers, wrapper)

        -- Match the reference clip: right-aligned rows, three at most, newest at the top.
        while #activeAwardWrappers > 3 do
            local oldest = table.remove(activeAwardWrappers, 1)
            if oldest and oldest.Parent then
                local card = oldest:FindFirstChild("Card")
                if card then cancelUiTweens(card) end
                oldest:Destroy()
            end
        end

        animateUi(toast, 0.2,
            { Position = UDim2.new(1, 0, 0, 0), GroupTransparency = 0 }, Enum.EasingStyle.Quint)

        local holdSeconds = award.eventName == "Gol" and 2.65
            or ((award.points or 0) <= -30 and 2.35 or 1.8)
        task.delay(0.16 + holdSeconds, function()
            if not wrapper.Parent then return end
            local leave = animateUi(toast, 0.18,
                { Position = UDim2.new(1, 14, 0, 0), GroupTransparency = 1 }, Enum.EasingStyle.Quint,
                Enum.EasingDirection.In)
            leave.Completed:Once(function()
                removeAwardWrapper(wrapper)
            end)
        end)
    end

    showPerformanceAward = showAwardToast
end
-- A public room has its own colours (set on its members); everyone else follows the default match.
local currentTeamTheme = player:GetAttribute("SimpleSoccerRoomTheme") or lab:GetAttribute("TeamColorTheme") or "redBlue"
local function teamName(team)
    if currentTeamTheme == "blackWhite" then
        return team == "red" and "NEGRO" or "BLANCO"
    end
    return team == "red" and "ROJO" or "AZUL"
end
local matchHudStatus
local hudPanel = Instance.new("Frame")
hudPanel.Name = "ScorePanel"
hudPanel.AnchorPoint = Vector2.new(0.5, 0)
hudPanel.Position = UDim2.new(0.5, 0, 0, 14)
hudPanel.Size = UDim2.fromOffset(350, 62)
hudPanel.BackgroundColor3 = Color3.fromRGB(36, 57, 43)
hudPanel.BackgroundTransparency = 0.10
hudPanel.BorderSizePixel = 0
hudPanel.Parent = matchHud
-- Narrow phone screens: shrink the fixed-size scoreboard instead of letting it crowd the pitch.
local hudScale = Instance.new("UIScale")
local function updateHudScale()
    local width = matchHud.AbsoluteSize.X
    hudScale.Scale = width > 0 and math.clamp(width / 820, 0.72, 1) or 1
end
hudScale.Parent = hudPanel
matchHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateHudScale)
updateHudScale()
-- Gear to the right of Roblox's topbar cluster (menu, chat, player list), same height.
do
    -- These ScreenGuis ignore the inset (y = 0 is the window's top), so the gear is centred on Roblox's top bar.
    local top = HudInsets.rowTop(HudInsets.barHeight(game:GetService("GuiService")))
    local gear = settingsPanel:gameButton(matchHud, UDim2.fromOffset(238, top))
    -- On a narrow (portrait) screen the scoreboard and timer fill the middle, so the gear goes to the right corner.
    local barHeight = HudInsets.barHeight(game:GetService("GuiService"))
    local function placeGear()
        local width = matchHud.AbsoluteSize.X
        if width > 0 and width < HudInsets.NarrowWidth then
            gear.Position = UDim2.new(1, -52, 0, top)
            gear.Size = UDim2.fromOffset(44, 44)
        else
            local slot = HudInsets.slot(width, barHeight, 2)
            gear.Position = UDim2.fromOffset(slot.x, slot.y)
            gear.Size = UDim2.fromOffset(slot.size, slot.size)
        end
    end
    matchHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeGear)
    placeGear()
end
local lobbyGui = Instance.new("ScreenGui")
lobbyGui.Name = "SimpleSoccerLobby"
lobbyGui.ResetOnSpawn = false
lobbyGui.IgnoreGuiInset = true
lobbyGui.DisplayOrder = 25
lobbyGui.Enabled = false
lobbyGui.Parent = player:WaitForChild("PlayerGui")

-- The intermission reuses the exact LobbyView + LobbyServer room used by the menu's LOBBY button.
local lobbyRoomHost = Instance.new("Frame")
lobbyRoomHost.Name = "IntermissionRoomHost"
lobbyRoomHost.AnchorPoint = Vector2.new(0.5, 0.5)
-- Covers the whole screen: any smaller box leaves bands where the 3D sky shows through the transparent ScreenGui.
lobbyRoomHost.Position = UDim2.fromScale(0.5, 0.5)
lobbyRoomHost.Size = UDim2.fromScale(1, 1)
lobbyRoomHost.BackgroundTransparency = 1
lobbyRoomHost.BorderSizePixel = 0
lobbyRoomHost.ClipsDescendants = true
lobbyRoomHost.ZIndex = 1
lobbyRoomHost.Parent = lobbyGui

local lobbyScales = {}
local function addLobbyScale(parent)
    local scale = Instance.new("UIScale")
    scale.Parent = parent
    table.insert(lobbyScales, scale)
end

-- Cash is only shown on the waiting-room screen, never on the in-match HUD.
local function formatWalletMoney(amount)
    local digits = tostring(math.max(0, math.floor(tonumber(amount) or 0)))
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if grouped:sub(1, 1) == "," then
        grouped = grouped:sub(2)
    end
    return grouped
end

local lobbyWalletLabel = Instance.new("TextLabel")
lobbyWalletLabel.Name = "LobbyWalletBalance"
lobbyWalletLabel.AnchorPoint = Vector2.new(0, 1)
lobbyWalletLabel.Position = UDim2.new(0, 18, 1, -18)
lobbyWalletLabel.Size = UDim2.fromOffset(204, 42)
lobbyWalletLabel.BackgroundColor3 = Color3.fromRGB(27, 43, 33)
lobbyWalletLabel.BackgroundTransparency = 0.08
lobbyWalletLabel.BorderSizePixel = 0
lobbyWalletLabel.Font = Enum.Font.GothamBlack
lobbyWalletLabel.Text = "$0"
lobbyWalletLabel.TextColor3 = Color3.fromRGB(244, 247, 232)
lobbyWalletLabel.TextSize = 21
lobbyWalletLabel.TextXAlignment = Enum.TextXAlignment.Center
lobbyWalletLabel.ZIndex = 80
lobbyWalletLabel.Parent = lobbyGui
Instance.new("UICorner", lobbyWalletLabel).CornerRadius = UDim.new(0, 10)
UiIcons.beside(lobbyWalletLabel, "cash", 26)
local walletStroke = Instance.new("UIStroke", lobbyWalletLabel)
walletStroke.Color = Color3.fromRGB(157, 181, 139)
walletStroke.Transparency = 0.35
addLobbyScale(lobbyWalletLabel)

local function refreshLobbyWallet()
    -- Money starts at zero, so the lobby never needs a blocking "loading" label.
    local balance = player:GetAttribute("SimpleSoccerMoney")
    if type(balance) ~= "number" then
        balance = 0
    end
    lobbyWalletLabel.Text = "$" .. formatWalletMoney(balance)
end
player:GetAttributeChangedSignal("SimpleSoccerMoney"):Connect(refreshLobbyWallet)
player:GetAttributeChangedSignal("SimpleSoccerMoneyReady"):Connect(refreshLobbyWallet)
refreshLobbyWallet()

-- Wrapped in a block (with its few shared names declared above it): the client script is close to Luau's limit of 200 locals.
local mvpSubtitle, mvpResult, renderMvpBoard, updateScoreboard
do
    local MatchStatsTable = require(lab:WaitForChild("MatchStatsTable"))
    local ScoreboardPanel = require(lab:WaitForChild("ScoreboardPanel"))
    local mvpPanel = Instance.new("Frame")
    mvpPanel.Name = "MatchMVPBoard"
    mvpPanel.AnchorPoint = Vector2.new(1, 0)
    mvpPanel.Position = UDim2.new(1, -18, 0, 76)
    mvpPanel.Size = UDim2.fromOffset(424, 330)
    mvpPanel.BackgroundColor3 = Color3.fromRGB(27, 43, 33)
    mvpPanel.BackgroundTransparency = 0.06
    mvpPanel.BorderSizePixel = 0
    mvpPanel.Parent = lobbyGui
    Instance.new("UICorner", mvpPanel).CornerRadius = UDim.new(0, 12)
    local mvpStroke = Instance.new("UIStroke", mvpPanel)
    mvpStroke.Color = Color3.fromRGB(157, 181, 139)
    mvpStroke.Transparency = 0.42
    addLobbyScale(mvpPanel)
    local mvpTitle = Instance.new("TextLabel")
    mvpTitle.Position = UDim2.fromOffset(13, 8)
    mvpTitle.Size = UDim2.new(1, -26, 0, 23)
    mvpTitle.BackgroundTransparency = 1
    mvpTitle.Font = Enum.Font.GothamBlack
    mvpTitle.Text = "RESUMEN DEL PARTIDO"
    mvpTitle.TextSize = 15
    mvpTitle.TextColor3 = Color3.fromRGB(244, 247, 232)
    mvpTitle.TextXAlignment = Enum.TextXAlignment.Left
    mvpTitle.Parent = mvpPanel
    mvpSubtitle = Instance.new("TextLabel")
    mvpSubtitle.Position = UDim2.fromOffset(13, 30)
    mvpSubtitle.Size = UDim2.new(1, -26, 0, 16)
    mvpSubtitle.BackgroundTransparency = 1
    mvpSubtitle.Font = Enum.Font.GothamMedium
    mvpSubtitle.Text = "CLASIFICACIÓN · PUNTOS DEL ENCUENTRO"
    mvpSubtitle.TextSize = 9
    mvpSubtitle.TextColor3 = Color3.fromRGB(172, 190, 166)
    mvpSubtitle.TextXAlignment = Enum.TextXAlignment.Left
    mvpSubtitle.Parent = mvpPanel
    local mvpStats = MatchStatsTable.new({
        parent = mvpPanel,
        width = 398,
        position = UDim2.fromOffset(13, 52),
        maxRows = 8,
        columns = {
            MatchStatsTable.Columns.goals,
            MatchStatsTable.Columns.assists,
            MatchStatsTable.Columns.passes,
            MatchStatsTable.Columns.shots,
            MatchStatsTable.Columns.points,
        },
    })
    mvpPanel.Size = UDim2.fromOffset(424, 52 + mvpStats.height + 14)
    -- Final score on the right of the title ("GANA ROJO 3 - 1" / "EMPATE 2 - 2").
    mvpResult = Instance.new("TextLabel")
    mvpResult.Name = "MatchResult"
    mvpResult.AnchorPoint = Vector2.new(1, 0)
    mvpResult.Position = UDim2.new(1, -13, 0, 8)
    mvpResult.Size = UDim2.fromOffset(210, 23)
    mvpResult.BackgroundTransparency = 1
    mvpResult.Font = Enum.Font.GothamBlack
    mvpResult.Text = ""
    mvpResult.TextSize = 13
    mvpResult.TextColor3 = Color3.fromRGB(160, 230, 150)
    mvpResult.TextXAlignment = Enum.TextXAlignment.Right
    mvpResult.Parent = mvpPanel
    -- lobbyGui uses the default (global) ZIndex order, and the lobby room draws its walls, court and discs at
    -- ZIndex 1+, so a panel left at ZIndex 1 ended up underneath them. Lift it and everything inside it above the room.
    mvpPanel.ZIndex = 90
    for _, item in ipairs(mvpPanel:GetDescendants()) do
        if item:IsA("GuiObject") then
            item.ZIndex = 90 + item.ZIndex
        end
    end

    local performancePlayers = {}
    local performanceRevision = 0
    local performanceSeenAwards = {}
    local renderedMvpRevision = -1
    local renderedMvpTheme = nil
    local function sortPerformancePlayers()
        table.sort(performancePlayers, function(a, b)
            if a.points ~= b.points then return a.points > b.points end
            if (a.goals or 0) ~= (b.goals or 0) then return (a.goals or 0) > (b.goals or 0) end
            if (a.assists or 0) ~= (b.assists or 0) then return (a.assists or 0) > (b.assists or 0) end
            if (a.interceptions or 0) ~= (b.interceptions or 0) then return (a.interceptions or 0) > (b.interceptions or 0) end
            return a.userId < b.userId
        end)
    end
    function renderMvpBoard()
        local resultText = ""
        local final = latest
        if final and final.score then
            local red, blue = final.score.red or 0, final.score.blue or 0
            if final.winner then
                resultText = string.format("GANA %s  %d - %d", string.upper(teamName(final.winner)), red, blue)
            else
                resultText = string.format("EMPATE  %d - %d", red, blue)
            end
        end
        if mvpResult.Text ~= resultText then mvpResult.Text = resultText end
        if renderedMvpRevision == performanceRevision and renderedMvpTheme == currentTeamTheme then return end
        renderedMvpRevision = performanceRevision
        renderedMvpTheme = currentTeamTheme
        mvpStats:render(performancePlayers, { theme = currentTeamTheme, youUserId = player.UserId })
    end
    local function applyPerformanceSnapshot(snapshot)
        table.clear(performancePlayers)
        for _, record in ipairs(snapshot and snapshot.players or {}) do
            table.insert(performancePlayers, table.clone(record))
        end
        sortPerformancePlayers()
        performanceRevision += 1
    end
    local function clearPerformanceFeed()
        table.clear(performanceSeenAwards)
        clearAwardFeed()
    end
    handlePerformanceMessage = function(kind, payload)
        if not payload then return end
        if kind == "matchSync" or kind == "performanceSync" or kind == "performanceReset" then
            applyPerformanceSnapshot(kind == "matchSync" and payload.performance or payload)
            if kind == "performanceReset" then clearPerformanceFeed() end
            return
        end
        if kind == "performanceAward" then
            local sequence = payload.awardSeq
            if sequence and performanceSeenAwards[sequence] then return end
            if sequence then performanceSeenAwards[sequence] = true end
            local record
            for _, item in ipairs(performancePlayers) do
                if item.userId == payload.userId then record = item; break end
            end
            if not record then
                record = { userId = payload.userId, name = payload.playerName, displayName = payload.displayName,
                    team = payload.team, points = 0, goals = 0, assists = 0, preAssists = 0 }
                table.insert(performancePlayers, record)
            end
            record.name = payload.playerName or record.name
            record.displayName = payload.displayName or record.displayName
            record.team = payload.team or record.team
            record.points = payload.total or ((record.points or 0) + (payload.points or 0))
            record.goals = payload.goals or record.goals or 0
            record.assists = payload.assists or record.assists or 0
            record.preAssists = payload.preAssists or record.preAssists or 0
            record.passes = payload.passes or record.passes or 0
            record.shotsOnTarget = payload.shotsOnTarget or record.shotsOnTarget or 0
            record.interceptions = payload.interceptions or record.interceptions or 0
            record.defensiveActions = payload.defensiveActions or record.defensiveActions or 0
            sortPerformancePlayers()
            performanceRevision += 1
            -- Progressive carries still contribute to the match total, but are omitted from
            -- the compact notification feed because their leading symbol is not consistently rendered.
            if payload.userId == player.UserId and showPerformanceAward
                and payload.eventName ~= "Conducción progresiva" then
                showPerformanceAward(payload)
            end
        end
    end
    for _, event in ipairs(earlyPerformanceEvents) do
        handlePerformanceMessage(event.kind, event.payload)
    end
    table.clear(earlyPerformanceEvents)

    -- Hold-to-open panel: connection quality + goals/assists/passes (the key is set in Configuración).
    local cachedSummary, summaryAge = nil, math.huge
    local scoreboard = ScoreboardPanel.new({
        playerGui = playerGui,
        userId = player.UserId,
        bindings = function()
            return {
                keyboard = settingsModel:getBinding("keyboard", "scoreboard"),
                gamepad = settingsModel:getBinding("gamepad", "scoreboard"),
            }
        end,
        canShow = function() return ownSlot ~= nil and latest ~= nil and not settingsModel.capturing end,
        players = function() return performancePlayers end,
        theme = function() return currentTeamTheme end,
        network = function()
            local now = os.clock()
            if now - summaryAge > 1 then
                summaryAge = now
                local ok, report = pcall(function() return networkMetrics:report() end)
                cachedSummary = ok and report and report.samples and report.samples.rttMs or nil
            end
            return rtt > 0 and rtt * 1000 or nil, cachedSummary
        end,
    })
    updateScoreboard = function(dt)
        scoreboard:update(dt)
    end
end

do
    local top = HudInsets.rowTop(HudInsets.barHeight(game:GetService("GuiService")))
    local lobbyGear = settingsPanel:gameButton(lobbyGui, UDim2.fromOffset(236, top))
    local function placeLobbyGear()
        local width = lobbyGui.AbsoluteSize.X
        if width > 0 and width < 520 then
            lobbyGear.Position = UDim2.fromOffset(112, top)
        else
            lobbyGear.Position = UDim2.fromOffset(236, top)
        end
    end
    lobbyGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeLobbyGear)
    placeLobbyGear()
end
-- Shop button of the intermission waiting room, above the cash label (Z also opens it on keyboards).
if shopPanel then
    shopPanel:button(lobbyGui, {
        Name = "ShopButton",
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 18, 1, -68),
        Size = UDim2.fromOffset(204, 42),
        ZIndex = 80,
    })
end
local lobbyModeVisible = false
local intermissionLobbyView = nil
local function updateLobbyScale()
    local width = lobbyGui.AbsoluteSize.X
    local scale = width > 0 and math.clamp(width / 760, 0.55, 1) or 1
    for _, item in ipairs(lobbyScales) do
        item.Scale = scale
    end
end
lobbyGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateLobbyScale)
updateLobbyScale()
local hudCorner = Instance.new("UICorner")
hudCorner.CornerRadius = UDim.new(0, 10)
hudCorner.Parent = hudPanel
local hudStroke = Instance.new("UIStroke")
hudStroke.Color = Color3.fromRGB(157, 181, 139)
hudStroke.Transparency = 0.58
hudStroke.Thickness = 1
hudStroke.Parent = hudPanel
local function makeHudLabel(name, text, position, size, color, textSize, font)
    local item = Instance.new("TextLabel")
    item.Name = name
    item.Position = position
    item.Size = size
    item.BackgroundTransparency = 1
    item.Text = text
    item.TextColor3 = color
    item.Font = font or Enum.Font.GothamBold
    item.TextSize = textSize
    item.TextXAlignment = Enum.TextXAlignment.Center
    item.TextYAlignment = Enum.TextYAlignment.Center
    item.Parent = hudPanel
    return item
end
local redScoreLabel = makeHudLabel("RedScore", teamName("red") .. "  0", UDim2.fromOffset(12, 5), UDim2.fromOffset(112, 34), currentTeamTheme == "blackWhite" and Color3.fromRGB(198, 205, 197) or Color3.fromRGB(213, 139, 128), 19)
local scoreDivider = makeHudLabel("ScoreDivider", ":", UDim2.fromOffset(161, 5), UDim2.fromOffset(28, 34), Color3.fromRGB(220, 226, 207), 21)
local blueScoreLabel = makeHudLabel("BlueScore", "0  " .. teamName("blue"), UDim2.fromOffset(226, 5), UDim2.fromOffset(112, 34), currentTeamTheme == "blackWhite" and Color3.fromRGB(245, 247, 240) or Color3.fromRGB(143, 172, 210), 19)
-- Thin team-colour bars at both ends of the scoreboard tie it to the pitch. Their colour is painted
-- from the scene palette (see MatchHudStatus:refreshTheme), so it always matches the discs and goals.
local function makeTeamChip(name, x)
    local chip = Instance.new("Frame")
    chip.Name = name
    chip.Position = UDim2.fromOffset(x, 11)
    chip.Size = UDim2.fromOffset(5, 22)
    chip.BorderSizePixel = 0
    chip.Parent = hudPanel
    Instance.new("UICorner", chip).CornerRadius = UDim.new(1, 0)
    -- The light outline keeps the charcoal side visible on the dark scoreboard.
    local outline = Instance.new("UIStroke")
    outline.Color = Color3.fromRGB(199, 235, 187)
    outline.Transparency = 0.5
    outline.Thickness = 1
    outline.Parent = chip
    return chip
end
local redTeamChip = makeTeamChip("RedTeamChip", 8)
local blueTeamChip = makeTeamChip("BlueTeamChip", 337)
-- Match clock: a highlighted pill under the scoreboard ("2:15 / 4:30", "GOL DE ORO 0:42").
local clockPill = Instance.new("Frame")
clockPill.Name = "MatchClock"
clockPill.AnchorPoint = Vector2.new(0.5, 0)
clockPill.Position = UDim2.new(0.5, 0, 1, 8)
clockPill.Size = UDim2.fromOffset(190, 36)
clockPill.BackgroundColor3 = Color3.fromRGB(24, 38, 28)
clockPill.BackgroundTransparency = 0.08
clockPill.BorderSizePixel = 0
clockPill.Parent = hudPanel
Instance.new("UICorner", clockPill).CornerRadius = UDim.new(1, 0)
local clockStroke = Instance.new("UIStroke")
clockStroke.Color = Color3.fromRGB(199, 235, 187)
clockStroke.Transparency = 0.45
clockStroke.Thickness = 1.5
clockStroke.Parent = clockPill
-- Short landscape screens (phones): the clock sits beside the scoreboard instead of under it,
-- where it would cover the top of the pitch.
local function updateClockPlacement()
    local size = matchHud.AbsoluteSize
    if size.Y > 0 and size.Y < 480 and size.X >= 640 then
        clockPill.AnchorPoint = Vector2.new(0, 0.5)
        clockPill.Position = UDim2.new(1, 10, 0.5, 0)
    else
        clockPill.AnchorPoint = Vector2.new(0.5, 0)
        clockPill.Position = UDim2.new(0.5, 0, 1, 8)
    end
end
matchHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateClockPlacement)
updateClockPlacement()
local clockLabel = Instance.new("TextLabel")
clockLabel.Name = "Time"
clockLabel.Size = UDim2.fromScale(1, 1)
clockLabel.BackgroundTransparency = 1
clockLabel.Font = Enum.Font.GothamBlack
clockLabel.TextSize = 22
clockLabel.RichText = true
clockLabel.TextColor3 = Color3.fromRGB(244, 247, 232)
clockLabel.Text = "0:00"
clockLabel.Parent = clockPill
local CLOCK_STYLE = {
    regular = { text = Color3.fromRGB(244, 247, 232), fill = Color3.fromRGB(24, 38, 28), soft = "#B9D3A8" },
    warning = { text = Color3.fromRGB(255, 214, 120), fill = Color3.fromRGB(52, 38, 18), soft = "#E8C98A" },
    overtime = { text = Color3.fromRGB(43, 32, 8), fill = Color3.fromRGB(236, 190, 70), soft = "#5A4410" },
    final = { text = Color3.fromRGB(220, 232, 205), fill = Color3.fromRGB(40, 58, 44), soft = "#B9D3A8" },
}
local MATCH_TIMING = MatchTiming.config(StadiumProfile2D.MatchRules)
local statusLabel = makeHudLabel("MatchStatus", "PREPARANDO PARTIDA", UDim2.fromOffset(10, 37), UDim2.new(1, -20, 0, 19), Color3.fromRGB(196, 211, 181), 11, Enum.Font.GothamMedium)
-- Compact exit control beside Settings. L opens the same confirmation on keyboard.
local leaveTopInset = HudInsets.rowTop(HudInsets.barHeight(game:GetService("GuiService")))
-- PC: la fila de Roblox (menu, chat, lista) ocupa la izquierda de la barra
-- superior; SALIR se coloca a la derecha de esa fila. En pantallas estrechas
-- se queda a la izquierda, como hasta ahora.
local function leaveRowX()
    local width = matchHud.AbsoluteSize.X
    if width > 0 and width < HudInsets.NarrowWidth then return 12 end
    return HudInsets.slot(width, HudInsets.barHeight(game:GetService("GuiService")), 1).x
end
local function leaveRowSize()
    local width = matchHud.AbsoluteSize.X
    return HudInsets.slot(width, HudInsets.barHeight(game:GetService("GuiService")), 1).size
end
local function leaveRowY()
    local width = matchHud.AbsoluteSize.X
    if width > 0 and width < HudInsets.NarrowWidth then return leaveTopInset end
    return HudInsets.slot(width, HudInsets.barHeight(game:GetService("GuiService")), 1).y
end
local leaveButton = Instance.new("TextButton")
leaveButton.Name = "LeaveMatchButton"
leaveButton.Position = UDim2.fromOffset(leaveRowX(), leaveRowY())
leaveButton.Size = UDim2.fromOffset(44, 44)
leaveButton.BackgroundColor3 = Color3.fromRGB(35, 55, 41)
leaveButton.BackgroundTransparency = 0.1
leaveButton.BorderSizePixel = 0
leaveButton.AutoButtonColor = false
leaveButton.ClipsDescendants = true
leaveButton.Text = ""
leaveButton.Visible = false
leaveButton.ZIndex = 30
leaveButton.Parent = matchHud
Instance.new("UICorner", leaveButton).CornerRadius = UDim.new(1, 0)
local leaveButtonStroke = Instance.new("UIStroke")
leaveButtonStroke.Color = Color3.fromRGB(157, 181, 139)
leaveButtonStroke.Transparency = 0.62
leaveButtonStroke.Thickness = 1
leaveButtonStroke.Parent = leaveButton

local leaveKeycap = Instance.new("TextLabel")
leaveKeycap.Name = "KeyHint"
leaveKeycap.Position = UDim2.fromOffset(11, 4)
leaveKeycap.Size = UDim2.fromOffset(22, 20)
leaveKeycap.BackgroundColor3 = Color3.fromRGB(238, 232, 210)
leaveKeycap.BorderSizePixel = 0
leaveKeycap.Font = Enum.Font.GothamBlack
leaveKeycap.Text = "L"
leaveKeycap.TextSize = 12
leaveKeycap.TextColor3 = Color3.fromRGB(48, 54, 42)
leaveKeycap.ZIndex = 31
leaveKeycap.Parent = leaveButton
Instance.new("UICorner", leaveKeycap).CornerRadius = UDim.new(0, 6)

local leaveButtonLabel = Instance.new("TextLabel")
leaveButtonLabel.Name = "Label"
leaveButtonLabel.Position = UDim2.new(0, 0, 0, 27)
leaveButtonLabel.Size = UDim2.new(1, 0, 0, 12)
leaveButtonLabel.BackgroundTransparency = 1
leaveButtonLabel.Font = Enum.Font.GothamBold
leaveButtonLabel.Text = "SALIR"
leaveButtonLabel.TextSize = 8
leaveButtonLabel.TextXAlignment = Enum.TextXAlignment.Center
leaveButtonLabel.TextColor3 = Color3.fromRGB(222, 231, 214)
leaveButtonLabel.TextTransparency = 1
leaveButtonLabel.ZIndex = 31
leaveButtonLabel.Parent = leaveButton

local leaveConfirm = Instance.new("CanvasGroup")
leaveConfirm.Name = "LeaveMatchConfirm"
leaveConfirm.Position = UDim2.fromOffset(leaveRowX(), leaveRowY() + 40)
leaveConfirm.Size = UDim2.fromOffset(218, 86)
leaveConfirm.BackgroundColor3 = Color3.fromRGB(27, 43, 33)
leaveConfirm.BackgroundTransparency = 0.04
leaveConfirm.GroupTransparency = 1
leaveConfirm.BorderSizePixel = 0
leaveConfirm.Visible = false
leaveConfirm.ZIndex = 32
leaveConfirm.Parent = matchHud
Instance.new("UICorner", leaveConfirm).CornerRadius = UDim.new(0, 11)
local leaveConfirmStroke = Instance.new("UIStroke")
leaveConfirmStroke.Color = Color3.fromRGB(157, 181, 139)
leaveConfirmStroke.Transparency = 0.42
leaveConfirmStroke.Thickness = 1
leaveConfirmStroke.Parent = leaveConfirm
local leaveConfirmScale = Instance.new("UIScale")
leaveConfirmScale.Scale = 0.96
leaveConfirmScale.Parent = leaveConfirm

local leaveConfirmTitle = Instance.new("TextLabel")
leaveConfirmTitle.Name = "Title"
leaveConfirmTitle.Position = UDim2.fromOffset(12, 7)
leaveConfirmTitle.Size = UDim2.new(1, -24, 0, 21)
leaveConfirmTitle.BackgroundTransparency = 1
leaveConfirmTitle.Font = Enum.Font.GothamBlack
leaveConfirmTitle.Text = "¿SALIR DE LA PARTIDA?"
leaveConfirmTitle.TextSize = 12
leaveConfirmTitle.TextColor3 = Color3.fromRGB(244, 247, 232)
leaveConfirmTitle.TextXAlignment = Enum.TextXAlignment.Left
leaveConfirmTitle.ZIndex = 33
leaveConfirmTitle.Parent = leaveConfirm

local leaveConfirmStatus = Instance.new("TextLabel")
leaveConfirmStatus.Name = "Status"
leaveConfirmStatus.Position = UDim2.fromOffset(12, 28)
leaveConfirmStatus.Size = UDim2.new(1, -24, 0, 15)
leaveConfirmStatus.BackgroundTransparency = 1
leaveConfirmStatus.Font = Enum.Font.GothamMedium
leaveConfirmStatus.Text = "Volverás al menú."
leaveConfirmStatus.TextSize = 10
leaveConfirmStatus.TextColor3 = Color3.fromRGB(184, 198, 178)
leaveConfirmStatus.TextXAlignment = Enum.TextXAlignment.Left
leaveConfirmStatus.ZIndex = 33
leaveConfirmStatus.Parent = leaveConfirm

local leaveCancelButton = Instance.new("TextButton")
leaveCancelButton.Name = "CancelLeaveMatch"
leaveCancelButton.Position = UDim2.fromOffset(10, 53)
leaveCancelButton.Size = UDim2.fromOffset(94, 25)
leaveCancelButton.BackgroundColor3 = Color3.fromRGB(54, 72, 55)
leaveCancelButton.BorderSizePixel = 0
leaveCancelButton.AutoButtonColor = false
leaveCancelButton.Text = "SEGUIR"
leaveCancelButton.TextColor3 = Color3.fromRGB(231, 237, 220)
leaveCancelButton.TextSize = 10
leaveCancelButton.Font = Enum.Font.GothamBold
leaveCancelButton.ZIndex = 33
leaveCancelButton.Parent = leaveConfirm
Instance.new("UICorner", leaveCancelButton).CornerRadius = UDim.new(0, 6)

local leaveAcceptButton = Instance.new("TextButton")
leaveAcceptButton.Name = "ConfirmLeaveMatch"
leaveAcceptButton.Position = UDim2.fromOffset(114, 53)
leaveAcceptButton.Size = UDim2.fromOffset(94, 25)
leaveAcceptButton.BackgroundColor3 = Color3.fromRGB(150, 82, 68)
leaveAcceptButton.BorderSizePixel = 0
leaveAcceptButton.AutoButtonColor = false
leaveAcceptButton.Text = "SALIR"
leaveAcceptButton.TextColor3 = Color3.fromRGB(255, 244, 231)
leaveAcceptButton.TextSize = 10
leaveAcceptButton.Font = Enum.Font.GothamBlack
leaveAcceptButton.ZIndex = 33
leaveAcceptButton.Parent = leaveConfirm
Instance.new("UICorner", leaveAcceptButton).CornerRadius = UDim.new(0, 6)

local leaveConfirmOpen = false
local leaveRequestPending = false
local leaveRequestSequence = 0

local function hideLeaveConfirmation(instant)
    leaveConfirmOpen = false
    if instant then
        cancelUiTweens(leaveConfirm)
        cancelUiTweens(leaveConfirmScale)
        leaveConfirm.Visible = false
        leaveConfirm.GroupTransparency = 1
        leaveConfirmScale.Scale = 0.96
        return
    end
    local close = animateUi(leaveConfirm, 0.16, {
        GroupTransparency = 1,
        Position = UDim2.fromOffset(leaveRowX(), leaveRowY() + 45),
    }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
    close.Completed:Once(function()
        if not leaveConfirmOpen then leaveConfirm.Visible = false end
    end)
    animateUi(leaveConfirmScale, 0.16, { Scale = 0.96 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
end

local function openLeaveConfirmation()
    if not leaveButton.Visible or leaveRequestPending or leaveConfirmOpen then return end
    leaveConfirmOpen = true
    cancelUiTweens(leaveConfirm)
    cancelUiTweens(leaveConfirmScale)
    leaveConfirm.Visible = true
    leaveConfirmStatus.Text = "Volverás al menú."
    leaveAcceptButton.Text = "SALIR"
    leaveAcceptButton.Active = true
    leaveConfirm.Position = UDim2.fromOffset(leaveRowX(), leaveRowY() + 45)
    leaveConfirm.GroupTransparency = 1
    leaveConfirmScale.Scale = 0.96
    animateUi(leaveConfirm, 0.2, {
        GroupTransparency = 0,
        Position = UDim2.fromOffset(leaveRowX(), leaveRowY() + 40),
    }, Enum.EasingStyle.Quint)
    animateUi(leaveConfirmScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Quint)
end

-- Small badge with the style you wear (only you ever see it; nothing here reads other players' styles).
local styleBadge = Instance.new("TextLabel")
styleBadge.Name = "OwnPlayStyle"
styleBadge.AnchorPoint = Vector2.new(0, 0)
styleBadge.Position = UDim2.fromOffset(292, leaveTopInset)
styleBadge.Size = UDim2.fromOffset(44, 44)
styleBadge.BackgroundTransparency = 0.1
styleBadge.BorderSizePixel = 0
styleBadge.Font = Enum.Font.GothamBlack
styleBadge.TextSize = 11
styleBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
styleBadge.TextTransparency = 0.12
styleBadge.Visible = false
styleBadge.ZIndex = 5
styleBadge.Parent = matchHud
local styleBadgeStroke = Instance.new("UIStroke")
styleBadgeStroke.Color = Color3.fromRGB(157, 181, 139)
styleBadgeStroke.Transparency = 0.62
styleBadgeStroke.Thickness = 1
styleBadgeStroke.Parent = styleBadge
local styleBadgeCorner = Instance.new("UICorner", styleBadge)
styleBadgeCorner.CornerRadius = UDim.new(1, 0)
-- This runs for every snapshot (through refreshLeaveVisibility), so the glyph (dozens of Frames) is only
-- rebuilt when the equipped style actually changes; the rest is a single Visible check.
local styleBadgeDrawn = nil
local function refreshStyleBadge()
    local style = PlayStyles.get(styleState.equipped) or PlayStyles.get(PlayStyles.DEFAULT)
    if styleBadgeDrawn ~= style.id or not styleBadge:FindFirstChild("Glyph") then
        styleBadgeDrawn = style.id
        styleBadge.Text = ""
        styleBadge.BackgroundColor3 = Color3.fromRGB(style.color[1], style.color[2], style.color[3])
        local old = styleBadge:FindFirstChild("Glyph")
        if old then old:Destroy() end
        StyleIcons.draw(styleBadge, style)
    end
    local visible = ownSlot ~= nil and matchHud.Enabled
    if styleBadge.Visible ~= visible then
        styleBadge.Visible = visible
    end
end
styleState:onChanged(refreshStyleBadge)

local function refreshLeaveVisibility()
    local visible = ownSlot ~= nil and matchHud.Enabled
    refreshStyleBadge()
    if leaveButton.Visible ~= visible then leaveButton.Visible = visible end
    if not visible and (leaveConfirm.Visible or leaveRequestPending) then
        leaveRequestPending = false
        leaveRequestSequence += 1
        hideLeaveConfirmation(true)
    end
end
matchHud:GetPropertyChangedSignal("Enabled"):Connect(refreshLeaveVisibility)

local function clearLeaveControl()
    leaveRequestPending = false
    leaveRequestSequence += 1
    hideLeaveConfirmation(true)
    leaveButton.Visible = false
    leaveButton.Active = true
    leaveAcceptButton.Active = true
    leaveAcceptButton.Text = "SALIR"
end

local function layoutMatchHudControls()
    local width = matchHud.AbsoluteSize.X
    local narrow = width > 0 and width < 520
    local x = leaveRowX()
    local barHeight = HudInsets.barHeight(game:GetService("GuiService"))
    local leaveSlot = HudInsets.slot(width, barHeight, 1)
    local styleSlot = HudInsets.slot(width, barHeight, 3)

    -- Desktop: three equal 44px controls with 10px gutters, all on one baseline.
    -- Narrow screens retain the previous split layout: leave/style left, gear right.
    if narrow then
        leaveButton.Size = UDim2.fromOffset(38, 34)
        leaveKeycap.Position = UDim2.fromOffset(6, 6)
        leaveKeycap.Size = UDim2.fromOffset(22, 22)
        leaveButtonLabel.Position = UDim2.fromOffset(34, 0)
        leaveButtonLabel.Size = UDim2.fromOffset(48, 34)
        leaveButtonLabel.TextSize = 10
        leaveButtonLabel.TextXAlignment = Enum.TextXAlignment.Left
        leaveButtonLabel.TextTransparency = 1
        leaveButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 9)
        styleBadge.Size = UDim2.fromOffset(28, 28)
        styleBadge.Position = UDim2.fromOffset(x + 6, leaveTopInset + 42)
        styleBadgeCorner.CornerRadius = UDim.new(0, 7)
    else
        leaveButton.Size = UDim2.fromOffset(leaveSlot.size, leaveSlot.size)
        leaveKeycap.Position = UDim2.fromOffset(11, 4)
        leaveKeycap.Size = UDim2.fromOffset(22, 20)
        leaveButtonLabel.Position = UDim2.new(0, 0, 0, 27)
        leaveButtonLabel.Size = UDim2.new(1, 0, 0, 12)
        leaveButtonLabel.TextSize = 8
        leaveButtonLabel.TextXAlignment = Enum.TextXAlignment.Center
        leaveButtonLabel.TextTransparency = 0.12
        leaveButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
        styleBadge.Size = UDim2.fromOffset(styleSlot.size, styleSlot.size)
        styleBadge.Position = UDim2.fromOffset(styleSlot.x, styleSlot.y)
        styleBadgeCorner.CornerRadius = UDim.new(1, 0)
    end

    leaveButton.Position = UDim2.fromOffset(leaveRowX(), leaveRowY())
    if leaveConfirm.Visible then
        leaveConfirm.Position = UDim2.fromOffset(x, leaveRowY() + 40)
    end
end
layoutMatchHudControls()
matchHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutMatchHudControls)
leaveButton.Activated:Connect(openLeaveConfirmation)
leaveButton.MouseEnter:Connect(function()
    if matchHud.AbsoluteSize.X > 0 and matchHud.AbsoluteSize.X < 520 then
        animateUi(leaveButton, 0.16, { Size = UDim2.fromOffset(86, 34) }, Enum.EasingStyle.Quint)
        animateUi(leaveButtonLabel, 0.14, { TextTransparency = 0 }, Enum.EasingStyle.Quint)
    else
        animateUi(leaveButton, 0.16, { Size = UDim2.fromOffset(leaveRowSize() + 2, leaveRowSize() + 2) }, Enum.EasingStyle.Quint)
        animateUi(leaveButtonLabel, 0.14, { TextTransparency = 0 }, Enum.EasingStyle.Quint)
    end
end)
leaveButton.MouseLeave:Connect(function()
    if matchHud.AbsoluteSize.X > 0 and matchHud.AbsoluteSize.X < 520 then
        animateUi(leaveButton, 0.16, { Size = UDim2.fromOffset(38, 34) }, Enum.EasingStyle.Quint)
        animateUi(leaveButtonLabel, 0.14, { TextTransparency = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
    else
        animateUi(leaveButton, 0.16, { Size = UDim2.fromOffset(leaveRowSize(), leaveRowSize()) }, Enum.EasingStyle.Quint)
        animateUi(leaveButtonLabel, 0.14, { TextTransparency = 0.12 }, Enum.EasingStyle.Quint)
    end
end)
leaveCancelButton.Activated:Connect(function()
    if not leaveRequestPending then hideLeaveConfirmation(false) end
end)
leaveAcceptButton.Activated:Connect(function()
    if leaveRequestPending or ownSlot == nil then return end
    leaveRequestPending = true
    leaveRequestSequence += 1
    local request = leaveRequestSequence
    leaveConfirmStatus.Text = "Solicitando salida..."
    leaveAcceptButton.Text = "..."
    leaveAcceptButton.Active = false
    controlRemote:FireServer("leaveMatch")
    task.delay(4, function()
        if leaveRequestPending and leaveRequestSequence == request then
            leaveRequestPending = false
            leaveConfirmStatus.Text = "No llegó respuesta. Reintenta."
            leaveAcceptButton.Text = "SALIR"
            leaveAcceptButton.Active = true
        end
    end)
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if not gameProcessed and input.KeyCode == Enum.KeyCode.F8 then
        replay.probe:setEnabled(not replay.probe:isEnabled())
        return
    end
    if gameProcessed or settingsModel.capturing or input.UserInputType ~= Enum.UserInputType.Keyboard
        or input.KeyCode.Name ~= settingsModel:getBinding("keyboard", "leave") then return end
    openLeaveConfirmation()
end)

-- Control reminder for keyboard players (touch devices already show their stick and kick button).
-- It appears once, when the player first takes a slot, and fades away by itself.
local controlHint = nil
local controlHintText = nil
local controlHintShown = false
local CONTROL_HINT_SECONDS = 8
if not touchControls then
    controlHint = Instance.new("CanvasGroup")
    controlHint.Name = "ControlHint"
    controlHint.AnchorPoint = Vector2.new(0.5, 1)
    controlHint.Position = UDim2.new(0.5, 0, 1, -22)
    controlHint.Size = UDim2.fromOffset(290, 34)
    controlHint.BackgroundColor3 = Color3.fromRGB(36, 57, 43)
    controlHint.BackgroundTransparency = 0.1
    controlHint.GroupTransparency = 1
    controlHint.BorderSizePixel = 0
    controlHint.Visible = false
    controlHint.Parent = matchHud
    Instance.new("UICorner", controlHint).CornerRadius = UDim.new(1, 0)
    local hintStroke = Instance.new("UIStroke")
    hintStroke.Color = Color3.fromRGB(157, 181, 139)
    hintStroke.Transparency = 0.58
    hintStroke.Thickness = 1
    hintStroke.Parent = controlHint
    local hintText = Instance.new("TextLabel")
    hintText.Name = "Text"
    hintText.Size = UDim2.fromScale(1, 1)
    hintText.BackgroundTransparency = 1
    hintText.Font = Enum.Font.GothamMedium
    hintText.TextSize = 14
    hintText.TextColor3 = Color3.fromRGB(220, 226, 207)
    hintText.Text = settingsModel:controlHint(activeGamepad ~= nil)
    hintText.Parent = controlHint
    controlHintText = hintText
end
local function showControlHint()
    if not controlHint or controlHintShown then
        return
    end
    controlHintShown = true
    controlHint.Visible = true
    cancelUiTweens(controlHint)
    animateUi(controlHint, 0.28, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
    task.delay(CONTROL_HINT_SECONDS, function()
        if not controlHint or not controlHint.Parent then return end
        local leave = animateUi(controlHint, 0.52, { GroupTransparency = 1 },
            Enum.EasingStyle.Quint, Enum.EasingDirection.In)
        leave.Completed:Once(function()
            controlHint.Visible = false
        end)
    end)
end
-- (snapshotAge, lastSent*, syntheticInputDelayMs and delayedInputQueue are declared once, above, so the
-- diagnostics panel and the input path share them.)
local function readAction(action, fallback)
	local ok, value = pcall(function()
		return action:GetState()
	end)
	if not ok then
		return fallback
	end
	if typeof(value) == "Vector2" or typeof(value) == "boolean" then
		return value
	end
	if type(value) == "table" and value.Value ~= nil then
		return value.Value
	end
	return fallback
end
local hasReceivedSnapshot = false
local function acceptSnapshot(s)
	if
		latest
		and (
			s.matchId < latest.matchId
			or s.matchId == latest.matchId
				and (s.round < latest.round or s.round == latest.round and s.tick < latest.tick)
		)
	then
		return false
	end
	local reset = latest and (s.matchId ~= latest.matchId or s.round ~= latest.round or s.tick < latest.tick)
	if reset or not latest then
		table.clear(delayedInputQueue)
		lastSentX, lastSentY, lastSentKick = nil, nil, nil
	end
	local unique = not latest or reset or s.tick > latest.tick
	latest = s
    if not hasReceivedSnapshot then
        hasReceivedSnapshot = true
        setBootStage("SYNCHRONIZING", "Estado inicial recibido; sincronizando jugadores y balón")
    end
	if unique then
		snapshotAge = 0
		lastAuthorityAt = os.clock()
		presentation:push(s, lastAuthorityAt)
		replay.recorder:push(s)
	end
	local slot
	for i, d in ipairs(s.players or {}) do
		if d.ownerUserId == player.UserId then
			slot = i
			break
		end
	end
	if s.coreMode and slot then
		if ownSlot == slot and netInput.matchId == s.matchId and netInput.round == s.round then
			confirmInputs(s.players[slot].ack or 0)
		end
		if reset or s.resync or ownSlot ~= slot or netInput.matchId ~= s.matchId or netInput.round ~= s.round then
			table.clear(delayedInputQueue)
			resetInputs(s.matchId, s.round, s.players[slot].ack or 0)
		end
		if unique or ownSlot ~= slot then
			-- A restore rebuilds the forecast from this state, so restoring from every state of a burst
			-- (the network delivers two or three per frame) only to throw the first ones away is wasted
			-- CPU. Keep the newest and restore once, before the next forecast is drawn.
			pred.pendingState, pred.pendingSlot = s, slot
		end
	elseif netInput.matchId then
		table.clear(delayedInputQueue)
		resetInputs(nil, nil, 0)
	end
	ownSlot = slot
	refreshLeaveVisibility()
	return true
end
processSnapshot = function(s)
    networkMetrics:count("fullSnapshotPackets")
    -- Bootstrap carries ownership/static configuration; dynamic packets carry no diagnostics.
    if not latest or s.matchId > latest.matchId or s.matchId == latest.matchId and s.round >= latest.round then
        bootstrap = s
    end
    if s.resync and latest and s.matchId == latest.matchId and s.round == latest.round
        and s.tick < latest.tick and ownSlot then
        resetInputs(s.matchId, s.round, math.max(s.players[ownSlot].ack or 0, latest.players[ownSlot].ack or 0))
    end
    acceptSnapshot(s)
end

processStatePacket = function(b)
    networkMetrics:count("statePackets")
    if typeof(b) == "buffer" then
        networkMetrics:count("stateBytes", buffer.len(b))
    end
    local s = NetCodec.decodeState(b, bootstrap)
    if s and (not latest or s.matchId ~= latest.matchId or s.round ~= latest.round or s.tick > latest.tick) then
        if not acceptSnapshot(s) then
            networkMetrics:count("rejectedStates")
        end
    else
        networkMetrics:count("rejectedStates")
    end
end

-- Public rooms: one model and one request channel for the whole client session; each menu draws them.
local roomClient = (function()
    local model = require(lab:WaitForChild("RoomBrowserModel")).new(player.UserId)
    local net = require(lab:WaitForChild("RoomBrowserNet")).new({ remote = controlRemote, model = model })
    return { model = model, net = net }
end)()

processControlEvent = function(kind, nonce)
    -- Studio can expose UserId 0 for a moment; membership needs the real one.
    if player.UserId ~= 0 then
        roomClient.model.userId = player.UserId
    end
    if roomClient.net:handle(kind, nonce) then
        return
    end
    if kind == "pong" and pingTimes[nonce] then
        local sample = math.max(0, os.clock() - pingTimes[nonce])
        pingTimes[nonce] = nil
        networkMetrics:add("rttMs", sample * 1000)
        rtt = rtt == 0 and sample or rtt * 0.8 + sample * 0.2
    elseif kind == "joined" then
        -- The acknowledgement already carries the authoritative slot. Do not make
        -- the menu wait for the separate Snapshot RemoteEvent to establish ownership.
        if type(nonce) == "number" then
            ownSlot = nonce
        end
        refreshLeaveVisibility()
        if mainMenu then
            mainMenu:onJoined()
        end
    elseif kind == "full" then
        if mainMenu then
            mainMenu:onFull()
        end
    elseif kind == "busy" then
        if mainMenu then
            mainMenu:onBusy()
        end
    elseif kind == "invalid" then
        if mainMenu then
            mainMenu:onRejected()
        end
    elseif kind == "leaveRejected" then
        leaveRequestPending = false
        leaveRequestSequence += 1
        leaveAcceptButton.Text = "SALIR"
        leaveAcceptButton.Active = true
        leaveConfirmStatus.Text = nonce == "too-fast" and "Espera un momento." or "No se pudo salir. Reintenta."
    elseif kind == "matchLeft" then
        if returnToLobby then
            returnToLobby(type(nonce) == "table" and nonce or {})
        end
    end
end

-- Replay reliable bootstrap snapshots first, then the most recent unreliable packets.
for _, snapshot in ipairs(earlySnapshots) do
    processSnapshot(snapshot)
end
table.clear(earlySnapshots)
for _, packet in ipairs(earlyStatePackets) do
    processStatePacket(packet)
end
table.clear(earlyStatePackets)
for _, event in ipairs(earlyControlEvents) do
    processControlEvent(event.kind, event.nonce)
end
table.clear(earlyControlEvents)
for _, event in ipairs(earlyStadiumEvents) do
    processStadiumEvent(event.kind, event.payload)
end
table.clear(earlyStadiumEvents)

-- The menu and live match share the same logical Classic stadium scene.
-- The full-screen GUI renderer is created only when a match or spectator view needs it.
setBootStage("BUILDING_PITCH", "Preparando Hub, escena lógica y menú 4v4")
local GuiStadiumScene = require(lab:WaitForChild("GuiStadiumScene"))
local GuiStadiumRenderer = require(lab:WaitForChild("GuiStadiumRenderer"))
local stadiumScene = GuiStadiumScene.build(StadiumProfile2D, ClassicReference230)
replay.goalEffects = require(lab:WaitForChild("GoalEffects")).newTracker()
shopOptions.Renderer = GuiStadiumRenderer
shopOptions.sceneApi = GuiStadiumScene
-- The shop's fallback scene is separate from the live match so it always stays visually classic.
shopOptions.scene = GuiStadiumScene.build(StadiumProfile2D, ClassicReference230)
local function applyTeamTheme()
    currentTeamTheme = player:GetAttribute("SimpleSoccerRoomTheme") or lab:GetAttribute("TeamColorTheme") or "redBlue"
    GuiStadiumScene.applyTeamTheme(stadiumScene, currentTeamTheme)
    if stadiumRenderer and stadiumRenderer.refreshTeamTheme then
        stadiumRenderer:refreshTeamTheme()
    end
    if matchHudStatus then
        matchHudStatus:refreshTheme(currentTeamTheme, stadiumScene.palette)
    end
end
applyTeamTheme()
lab:GetAttributeChangedSignal("TeamColorTheme"):Connect(applyTeamTheme)
player:GetAttributeChangedSignal("SimpleSoccerRoomTheme"):Connect(applyTeamTheme)
applyMapTheme = function()
    GuiStadiumScene.applyMapTheme(stadiumScene, currentMapId)
    if stadiumRenderer and stadiumRenderer.refreshMapTheme then
        stadiumRenderer:refreshMapTheme()
    end
    if matchHudStatus then
        matchHudStatus:refreshTheme(currentTeamTheme, stadiumScene.palette)
    end
end
applyMapTheme() -- also paints a map announced before the scene existed
local rendererFailed = false
local function ensureStadiumRenderer()
    if stadiumRenderer and stadiumRenderer.gui then
        return true
    end
    if rendererFailed then
        return false
    end
    local built, result = pcall(function()
        return GuiStadiumRenderer.new(player:WaitForChild("PlayerGui"), stadiumScene, nil, GuiStadiumScene)
    end)
    if not built then
        rendererFailed = true
        setBootStage("VISUAL_ERROR", "No se pudo construir la cancha", tostring(result))
        warn("Simple Soccer GUI initialization failed: " .. tostring(result))
        return false
    end
    stadiumRenderer = result
    stadiumRenderer.aimArc = settingsModel:getFlag("aimArc")
    if stadiumRenderer.gui then
        stadiumRenderer.gui.Enabled = false
    end
    return true
end

-- Lobby and Hub startup do not depend on the not-yet-mounted match renderer.
do
    local lobbyOk, lobbyFailure = pcall(function()
        local function lobbyRemote(name, className)
            local remote = remotes:WaitForChild(name, 10)
            assert(remote and remote:IsA(className), "lobby remote " .. name .. " missing")
            return remote
        end
        local lobbyControl = lobbyRemote("LobbyControl", "RemoteEvent")
        local lobbyInput = lobbyRemote("LobbyInput", "UnreliableRemoteEvent")
        local lobbyState = lobbyRemote("LobbyState", "UnreliableRemoteEvent")
        local client = require(lab:WaitForChild("LobbyClient")).new({
            remotes = { control = lobbyControl, input = lobbyInput, state = lobbyState },
            userId = player.UserId,
            Core = require(lab:WaitForChild("PhysicsCore2D")),
            Profile = StadiumProfile2D,
            LobbyWorld = require(lab:WaitForChild("LobbyWorld")),
            Codec = NetCodec,
            NetInputClient = NetInputClient,
            NetPrediction = NetPrediction,
            SnapshotBuffer = SnapshotBuffer,
        })
        client.playerRadius = StadiumProfile2D.PhysicsBaseline.active.player.radius
        client.ballRadius = StadiumProfile2D.PhysicsBaseline.active.ball.radius
        client.onChanged = function(active)
            if touchControls and not ownSlot then
                touchControls:setEnabled(active)
            end
            -- Phones play in landscape everywhere (menu included); this keeps the setting after a reset.
            pcall(function()
                if active then
                    if touchControls then
                        player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
                    end
                elseif not ownSlot then
                    player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
                end
            end)
        end
        lobbyControl.OnClientEvent:Connect(function(kind, value, extra)
            client:handleControl(kind, value, extra)
        end)
        lobbyState.OnClientEvent:Connect(function(bytes)
            client:handleState(bytes)
        end)
        lobbyClient = client
    end)
    if not lobbyOk then
        warn("Simple Soccer waiting room unavailable: " .. tostring(lobbyFailure))
    end

    -- The lobby is 2D: no avatar or 3D world is needed, so the 3D renderer stays off.
    pcall(function()
        RunService:Set3dRenderingEnabled(false)
    end)

    -- Do not expose team buttons while the server is still loading modules or before
    -- Control.OnServerEvent is connected. Early RemoteEvent requests are not queued.
    setBootStage("WAITING_FOR_SERVER", "Esperando a que el servidor prepare los equipos 4v4")
    local serverReadyDeadline = os.clock() + 30
    while lab:GetAttribute("SimpleSoccerServerReady") ~= true and os.clock() < serverReadyDeadline do
        task.wait(0.1)
    end
    if lab:GetAttribute("SimpleSoccerServerReady") ~= true then
        setBootStage("ERROR", "El servidor de partida no terminó de iniciar",
            "Revisa Output del servidor y vuelve a iniciar la sesión")
        warn("Simple Soccer: server did not publish SimpleSoccerServerReady within 30 seconds")
        return
    end

    do
        local ok, result = pcall(function()
            return require(lab:WaitForChild("ProfilePanel")).new({
                playerGui = playerGui,
                remote = remotes:WaitForChild("Profile", 10),
                userId = player.UserId,
            })
        end)
        if ok then
            profilePanel = result
        else
            warn("Simple Soccer profiles unavailable: " .. tostring(result))
        end
    end

    local MainMenu = require(lab:WaitForChild("MainMenu"))
    createMainMenu = function()
    mainMenu = MainMenu.new({
        player = player,
        lobby = lobbyClient,
        LobbyView = LobbyViewModule,
        LobbyWorld = require(lab:WaitForChild("LobbyWorld")),
        nameOf = nameOfPlayer,
        cosmeticOf = cosmeticOfUser,
        shop = shopPanel,
        profile = profilePanel,
        cards = replay.getCards(),
        inventory = select(2, pcall(function()
            return require(lab:WaitForChild("InventoryPanel")).new({
                player = player,
                playerGui = player:WaitForChild("PlayerGui"),
                cards = replay.getCards(),
                Catalog = ShopCatalog,
                Art = CosmeticArt,
                remote = function()
                    return remotes:FindFirstChild("Shop")
                end,
            })
        end)),
        playerGui = player:WaitForChild("PlayerGui"),
        settings = settingsPanel,
        lab = lab,
        rooms = roomClient,
        RoomBrowserView = require(lab:WaitForChild("RoomBrowserView")),
        RoomWaitingView = require(lab:WaitForChild("RoomWaitingView")),
        RoomPreviewView = require(lab:WaitForChild("RoomPreviewView")),
        PrivateRoomView = require(lab:WaitForChild("PrivateRoomView")),
        getTeamPreference = function()
            return settingsModel:getTeamPreference()
        end,
        onSpectate = function(roomId, name)
            roomClient.openPitch(roomId, name)
        end,
        onJoin = function(team, preference)
            -- A new seat starts from a clean stream: nothing left over from another match may win.
            if not ownSlot then
                roomClient.resetStream()
            end
            -- A player registered in a public room (the server sets this attribute) takes a seat in that
            -- room's match; without it the request goes to the default match as before.
            controlRemote:FireServer("join", team, preference, player:GetAttribute("SimpleSoccerRoomId"))
        end,
    })
    end
    createMainMenu()
    firstRenderReady = true
    setBootStage("READY", "Menú principal listo · simulación local preparada")
    lab:SetAttribute("ClientBootReady", true)
    -- The 2D lobby needs no 3D world.
    pcall(function()
        RunService:Set3dRenderingEnabled(false)
    end)
end

-- Match intermission is a visit to the same authoritative waiting room as the menu's LOBBY button.
-- Both use LobbyView and LobbyClient; only the host and the overlaid countdown/MVP panel differ.
local function showIntermissionRoom()
    if not lobbyClient then
        mvpSubtitle.Text = "SALA DE ESPERA NO DISPONIBLE"
        return
    end
    if not intermissionLobbyView then
        intermissionLobbyView = LobbyViewModule.new(lobbyRoomHost, {
            nameOf = nameOfPlayer,
            cosmeticOf = cosmeticOfUser,
            playerRadius = lobbyClient.playerRadius,
            ballRadius = lobbyClient.ballRadius,
        })
    end
    lobbyClient:attachView(intermissionLobbyView)
    lobbyClient.onFull = function()
        mvpSubtitle.Text = "SALA COMPLETA · ESPERANDO"
    end
    lobbyClient.onBusy = function()
        mvpSubtitle.Text = "CONECTANDO CON LA SALA..."
    end
    lobbyClient.onFailed = function()
        mvpSubtitle.Text = "NO SE PUDO ENTRAR A LA SALA"
    end
    if not lobbyClient:isInside() then
        lobbyClient:enter()
    end
    lobbyGui.Enabled = true
    matchHud.Enabled = false
    if stadiumRenderer and stadiumRenderer.gui then
        stadiumRenderer.gui.Enabled = false
    end
end

local function hideIntermissionRoom()
    if lobbyClient then
        if lobbyClient:isInside() then
            lobbyClient:leave()
        end
        lobbyClient:detachView()
    end
    if intermissionLobbyView then
        intermissionLobbyView:destroy()
        intermissionLobbyView = nil
    end
    lobbyGui.Enabled = false
    matchHud.Enabled = true
    if stadiumRenderer and stadiumRenderer.gui then
        stadiumRenderer.gui.Enabled = true
    end
end

local function sendCoreInput(move, kick, now)
	local mask = NetCodec.mask(move.X, move.Y, kick)
	local tick = latest.tick + math.floor(math.max(0, now - lastAuthorityAt) * 60)
	local command = netInput:sample(mask, tick, now)
	if command then
		networkMetrics:count("queuedInputs")
	end
	local b, reliable = netInput:packet(now)
	if b then
		if syntheticInputDelayMs <= 0 then
			sendWire(b, reliable)
		else
			table.insert(
				delayedInputQueue,
				{ due = now + syntheticInputDelayMs / 1000, wire = b, reliable = reliable }
			)
		end
	end
	return command
end

local gamepadStickMove = Vector2.zero
local gamepadDpad = {}
local gamepadKickButtons = {}
local function readGamepadMove()
	local dx, dy = 0, 0
	for keyName, down in pairs(gamepadDpad) do
		if down then
			local x, y = GamepadInput.dpadDirection(keyName)
			dx += x
			dy += y
		end
	end
	local x, y = GamepadInput.direction(gamepadStickMove.X + dx, gamepadStickMove.Y + dy)
	return Vector2.new(x, y)
end

-- Keyboard/gamepad move merged with the touch stick (touch wins while a finger is on it).
local function readMove()
	if touchControls and (touchControls.moveX ~= 0 or touchControls.moveY ~= 0) then
		return Vector2.new(touchControls.moveX, touchControls.moveY)
	end
	local gamepadMove = gamepadUiActive() and Vector2.zero or readGamepadMove()
	if gamepadMove.Magnitude > 0 then
		return gamepadMove
	end
	local move = readAction(moveAction, Vector2.zero)
	return typeof(move) == "Vector2" and move or Vector2.zero
end
local function readKick()
	return readAction(kickAction, false) == true
		or (not gamepadUiActive() and next(gamepadKickButtons) ~= nil)
		or (touchControls ~= nil and touchControls.kick)
end

local function onKickEdge(kick)
	if latest and latest.matchPhase == "finished" then
		if lobbyClient and lobbyClient.active then
			lobbyClient:onKickEdge(readMove(), kick)
		end
		return
	end
	if lobbyClient and lobbyClient.active and not ownSlot then
		lobbyClient:onKickEdge(readMove(), kick)
		return
	end
	if not (latest and latest.coreMode and ownSlot) then
		return
	end
	local move = readMove()
	local command = sendCoreInput(move, kick, os.clock())
	if command then
		pred.model:recordKickEdge(command.mask)
	end
end

-- Wrapped in a block: the client script is close to Luau's limit of 200 local variables.
do
	-- Short vibration on a kick (Xbox and PlayStation pads where the platform allows it; silently skipped otherwise).
	function rumbleGamepad()
		if not activeGamepad or not settingsModel:getFlag("rumble") then return end
		pcall(function()
			local haptics = game:GetService("HapticService")
			if not haptics:IsVibrationSupported(activeGamepad) then return end
			if not haptics:IsMotorSupported(activeGamepad, Enum.VibrationMotor.Small) then return end
			haptics:SetMotor(activeGamepad, Enum.VibrationMotor.Small, 0.45)
			task.delay(0.09, function()
				pcall(function() haptics:SetMotor(activeGamepad, Enum.VibrationMotor.Small, 0) end)
			end)
		end)
	end
	local function refreshControlHint()
		if controlHintText then
			controlHintText.Text = settingsModel:controlHint(activeGamepad ~= nil)
		end
	end
	settingsModel:subscribeBindings(refreshControlHint)
	local function setGamepadNavigation()
		local connected = activeGamepad ~= nil
		pcall(function()
			GuiService.AutoSelectGuiEnabled = connected
		end)
		pcall(function()
			GuiService.GuiNavigationEnabled = connected
		end)
		nextGamepadSelectionAt = 0
		refreshControlHint()
	end
	setGamepadNavigation()

	UserInputService.GamepadConnected:Connect(function(gamepad)
		if not activeGamepad then
			activeGamepad = gamepad
			gamepadStickMove = Vector2.zero
			table.clear(gamepadDpad)
			table.clear(gamepadKickButtons)
			setGamepadNavigation()
		end
	end)
	UserInputService.GamepadDisconnected:Connect(function(gamepad)
		if activeGamepad ~= gamepad then
			return
		end
		local wasKicking = next(gamepadKickButtons) ~= nil
		gamepadStickMove = Vector2.zero
		table.clear(gamepadDpad)
		table.clear(gamepadKickButtons)
		activeGamepad = connectedGamepads()[1]
		setGamepadNavigation()
		if wasKicking then
			onKickEdge(readKick())
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not activeGamepad and GamepadInput.isGamepad(input.UserInputType.Name) then
			activeGamepad = input.UserInputType
			setGamepadNavigation()
		end
		if input.UserInputType ~= activeGamepad or input.KeyCode ~= Enum.KeyCode.Thumbstick1 then
			return
		end
		gamepadStickMove = Vector2.new(input.Position.X, input.Position.Y)
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not activeGamepad and GamepadInput.isGamepad(input.UserInputType.Name) then
			activeGamepad = input.UserInputType
			setGamepadNavigation()
		end
		if input.UserInputType ~= activeGamepad then
			return
		end
		local keyName = input.KeyCode.Name
		if GamepadInput.isBackButton(keyName) then
			if UserInputService:GetFocusedTextBox() then
				return
			end
			if settingsPanel and settingsPanel:closeChangelog() then
				return
			elseif settingsPanel and settingsPanel.isOpen then
				settingsPanel:close()
			elseif shopPanel and shopPanel.opened then
				shopPanel:close()
			elseif profilePanel and profilePanel.isOpen then
				profilePanel:close()
			elseif mainMenu and not mainMenu.closed and mainMenu.back then
				mainMenu:back()
			end
			return
		end
		if keyName == settingsModel:getBinding("gamepad", "settings") and not gamepadUiActive() and not processed then
			if settingsPanel then settingsPanel:open() end
			return
		end
		if gamepadUiActive() or processed or UserInputService:GetFocusedTextBox() then
			return
		end
		local dx, dy = GamepadInput.dpadDirection(keyName)
		if dx ~= 0 or dy ~= 0 then
			gamepadDpad[keyName] = true
			return
		end
		if isGamepadKickKey(keyName) then
			local wasKicking = next(gamepadKickButtons) ~= nil
			gamepadKickButtons[keyName] = true
			if not wasKicking then
				onKickEdge(true)
				rumbleGamepad()
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType ~= activeGamepad then
			return
		end
		local keyName = input.KeyCode.Name
		gamepadDpad[keyName] = nil
		if isGamepadKickKey(keyName) then
			local wasKicking = next(gamepadKickButtons) ~= nil
			gamepadKickButtons[keyName] = nil
			if wasKicking and next(gamepadKickButtons) == nil then
				onKickEdge(readKick())
			end
		end
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		local wasKicking = next(gamepadKickButtons) ~= nil
		gamepadStickMove = Vector2.zero
		table.clear(gamepadDpad)
		table.clear(gamepadKickButtons)
		if wasKicking then
			onKickEdge(readKick())
		end
	end)
end

kickAction.Pressed:Connect(function()
	onKickEdge(true)
end)
kickAction.Released:Connect(function()
	onKickEdge(readKick())
end)
if touchControls then
	touchControls.onKick = function(down)
		onKickEdge(down or readAction(kickAction, false) == true)
	end
end

-- Camera focus is eased in logical space (frame-rate independent) and then clamped to the
-- stadium by the renderer, so teleports after goals glide and walls never reveal empty space.
local CAMERA_SMOOTHING_SECONDS = 0.1
local cameraFocus = nil

-- Goal replays ------------------------------------------------------------------------------------------------------
-- The server judged a goal worth showing and holds the match in its goal pause. We play back the path we recorded
-- from the authoritative snapshots, with the HUD off, black bars and a camera that closes in on the finish.
function replay.finish()
    if not replay.state then
        return
    end
    local state = replay.state
    replay.state = nil
    if replay.view then
        replay.view:hide()
    end
    if stadiumRenderer then
        stadiumRenderer:setZoom(1)
    end
    local finished = latest ~= nil and latest.matchPhase == "finished"
    if matchHud and state.hudWasEnabled and not finished then
        matchHud.Enabled = true
    end
    if touchControls and state.touchWasEnabled and not finished then
        touchControls:setEnabled(true)
    end
end
function replay.start(info)
    local frames = replay.recorder:extract(info.startTick, info.goalTick, info.endTick)
    if not frames then
        return false
    end
    local plan = replay.director.plan(frames, info.startTick, info.goalTick, info.endTick)
    if not replay.view then
        local built, view = pcall(function()
            return require(lab:WaitForChild("ReplayView")).new(player:WaitForChild("PlayerGui"))
        end)
        if not built then
            warn("Simple Soccer replay view unavailable: " .. tostring(view))
            return false
        end
        replay.view = view
        view:onSkip(function()
            controlRemote:FireServer("replaySkip")
        end)
    end
    replay.state = {
        player = replay.director.newPlayer(frames, plan),
        matchId = latest and latest.matchId,
        hudWasEnabled = matchHud ~= nil and matchHud.Enabled,
        touchWasEnabled = touchControls ~= nil and touchControls.enabled ~= false,
    }
    if matchHud then
        matchHud.Enabled = false
    end
    if touchControls then
        touchControls:release()
        touchControls:setEnabled(false)
    end
    cameraFocus = nil -- the first film frame starts on the ball, not where the camera was
    replay.view:show({ title = info.title, detail = info.detail, scorer = info.scorer, assist = info.assist, team = info.team })
    return true
end
-- Returns the replay poses to draw this frame, or nil when the live match is being shown.
function replay.update(dt, now)
    if replay.state then
        if not latest or latest.matchId ~= replay.state.matchId or latest.matchPhase ~= "goalPause" then
            replay.finish()
            return nil
        end
        local film = replay.state.player
        film:advance(dt)
        film:sample(replay.poses)
        replay.view:setProgress(film:progress(), film:speed() < 1)
        if stadiumRenderer then
            stadiumRenderer:setZoom(film:zoom())
        end
        if film:done() then
            replay.finish()
            return nil
        end
        return replay.poses
    end
    local pending = replay.pending
    if not pending then
        return nil
    end
    local phase = latest and latest.matchPhase
    if not latest or now - pending.at > 6 or phase == "finished" or phase == "kickoff" then
        replay.pending = nil
        return nil
    end
    -- Wait for the last tick of the clip (the goal celebration) before cutting to the film.
    if phase == "goalPause" and (replay.recorder:lastTick() or 0) >= pending.info.endTick then
        replay.pending = nil
        if replay.start(pending.info) then
            return replay.update(0, now)
        end
    end
    return nil
end
-- HUD status and score state live in their own ModuleScript. Keeping these caches out of
-- this already large client chunk avoids Luau's 200-local limit without changing match logic.
matchHudStatus = require(lab:WaitForChild("MatchHudStatus")).new({
    redScoreLabel = redScoreLabel,
    blueScoreLabel = blueScoreLabel,
    redTeamChip = redTeamChip,
    blueTeamChip = blueTeamChip,
    clockPill = clockPill,
    clockLabel = clockLabel,
    statusLabel = statusLabel,
    teamName = teamName,
    colorFromRGB = Color3.fromRGB,
    matchTiming = MatchTiming,
    timingConfig = MATCH_TIMING,
    clockStyle = CLOCK_STYLE,
})
matchHudStatus:refreshTheme(currentTeamTheme, stadiumScene.palette)

-- Reuse render payloads and actor records. The renderer consumes them synchronously and never
-- retains them, so this removes per-frame garbage without changing the presented state.
local playerActors = {}
local playerActorRecords = {}
local playerLabels = {}
for slot = 1, StadiumProfile2D.PlayerCount do
    playerLabels[slot] = string.format("%02d", slot)
end
local renderBall = {}
local renderFrame = { players = playerActors, ball = renderBall }
local debugLines = {}
local debugYellow = { 255, 220, 70 }
local debugLineRecords = {
    { color = { 70, 255, 130 } },
    { color = { 80, 220, 255 } },
    { color = { 255, 110, 90 } },
}
local zeroFocus = { x = 0, y = 0 }

-- The match is over: the server took us out of it. Drop the match view and go back to the lobby.
-- Forgets everything about the match on screen; the next state received starts from scratch.
roomClient.resetStream = function()
	-- Menus and previews always show the classic pitch; the next match announces its own.
	noteMap("normal")
	replay.pending = nil
	replay.finish()
	replay.recorder:clear()
	clearLeaveControl()
	ownSlot, latest, bootstrap = nil, nil, nil
	lastAuthorityAt = 0
	table.clear(delayedInputQueue)
	lastSentX, lastSentY, lastSentKick = nil, nil, nil
	resetInputs(nil, nil, 0)
	presentation = SnapshotBuffer.new()
	pred.model = NetPrediction.new(pred.options)
	pred.pendingState, pred.pendingSlot = nil, nil
	pred.gate:reset()
	cameraFocus = nil
end

returnToLobby = function(result)
	-- A roster snapshot can clear ownSlot just before the reliable matchLeft control arrives.
	-- Keep accepting the server's exit acknowledgement while the match HUD is still active.
	if ownSlot == nil and mainMenu and (not matchHud or not matchHud.Enabled) then
		return
	end
	local watched = roomClient.watching
	roomClient.watching = nil
	if roomClient.bar then
		roomClient.bar:hide()
	end
	roomClient.resetStream()
	lobbyModeVisible = false
	hideIntermissionRoom()
	if stadiumRenderer and stadiumRenderer.gui then
		stadiumRenderer.gui.Enabled = false
	end
	if matchHud then
		matchHud.Enabled = false
	end
	if touchControls then
		touchControls:setEnabled(false)
	end
	pcall(function()
		player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)
	if not createMainMenu then
		return
	end
	pcall(function() RunService:Set3dRenderingEnabled(false) end)
	createMainMenu()
	local notice = result.voluntary and "SALISTE DE LA PARTIDA · Pulsa JUEGO RÁPIDO para volver" or "Pulsa JUEGO RÁPIDO para otra partida"
	if result.draw then
		notice = "EMPATE " .. tostring(result.red or 0) .. " - " .. tostring(result.blue or 0) .. " · " .. notice
	elseif result.winner then
		notice = "GANA " .. string.upper(teamName(result.winner)) .. " " .. tostring(result.red or 0) .. " - "
			.. tostring(result.blue or 0) .. " · " .. notice
	end
	if watched and not result.winner and not result.draw then
		notice = "La partida que mirabas terminó · " .. notice
	end
	if mainMenu then
		if result.stopped then
			mainMenu:showBrowser()
		else
			mainMenu:showLobby(notice)
		end
	end
end

-- Watching a match: the same pitch and scoreboard as playing, with no seat and no controls. The
-- server only ever sends state here; input is never read while ownSlot is nil.
roomClient.openPitch = function(roomId, name)
	if not mainMenu or ownSlot then
		return
	end
	if not roomClient.bar then
		roomClient.bar = require(lab:WaitForChild("SpectatorBar")).new({
			playerGui = player:WaitForChild("PlayerGui"),
			palette = require(lab:WaitForChild("MainMenu")).Palette,
			onStop = function()
				-- The order is retried from the frame loop if it cannot be sent yet.
				roomClient.leaveWanted = true
				returnToLobby({ stopped = true })
			end,
		})
	end
	roomClient.resetStream()
	roomClient.watching = roomId
	nextPingAt = 0
	local closingMenu = mainMenu
	mainMenu = nil
	closingMenu:close(function()
		if roomClient.watching ~= roomId then
			return
		end
		if not ensureStadiumRenderer() then
			roomClient.leaveWanted = true
			roomClient.watching = nil
			returnToLobby({ stopped = true })
			return
		end
		pcall(function() RunService:Set3dRenderingEnabled(false) end)
		if stadiumRenderer and stadiumRenderer.gui then
			stadiumRenderer.gui.Enabled = true
		end
		if matchHud then
			matchHud.Enabled = true
		end
		if touchControls then
			touchControls:setEnabled(false)
			pcall(function()
				player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
			end)
		end
		roomClient.bar:show(name)
	end)
end

-- Where to draw the player's own disc this frame, or nil to draw it on the shared timeline like everyone else.
-- The forecast runs ahead of the server by about the round trip (capped by pred.maxLead); the ball and the other
-- discs are drawn from `poses` (buffered, interpolated). PredictionGate keeps the two timelines from ever being
-- shown overlapping or in disagreement, so the ball and the opponents never come from the forecast.
pred.flush = function()
	local s, slot = pred.pendingState, pred.pendingSlot
	if not s then
		return
	end
	pred.pendingState, pred.pendingSlot = nil, nil
	local model = pred.model
	model:restore(s, slot)
	if model.correctionSample then
		networkMetrics:add("playerCorrection", model.correction)
		networkMetrics:add("ballCorrection", model.ballCorrection)
		if model.correction > 0.01 then
			networkMetrics:count("playerCorrections")
		end
	end
end

pred.draw = function(now, dt, move, kick, poses)
	pred.flush()
	local model, gate = pred.model, pred.gate
	local own, ownDisc = poses.players[ownSlot], latest.players[ownSlot]
	if
		lab:GetAttribute("PredictionEnabled") == false
		or not (latest.coreMode and own and ownDisc)
		or (latest.matchPhase ~= "playing" and latest.matchPhase ~= "goalPause")
	then
		gate:reset()
		pred.weight = 0 -- nothing is drawn ahead: the diagnostics must not keep showing the last blend
		return nil
	end
	-- Two different leads. The input lead is the true round trip: the server applies the input sent at client
	-- time t to the tick est(t) + RTT, so the forecast must replay inputs on exactly that clock or it
	-- drifts from the server whenever the ping is high. The display lead is how far ahead the disc is drawn,
	-- and it is capped (pred.maxLead): further ahead means a bigger gap to everything on the shared timeline.
	local override = lab:GetAttribute("PredictionLeadSeconds")
	local inputLead = math.clamp(type(override) == "number" and override or (netInput:rttSeconds() or 0), 0, 0.4)
	local lead = math.min(inputLead, pred.maxLead)
	local estimatedTick = presentation:estimatedTick(now)
	model:setTiming(estimatedTick and presentation.offset or nil, inputLead)
	local actor, ball, remotePoses = model:advance((estimatedTick or latest.tick) + lead * 60, NetCodec.mask(move.X, move.Y, kick))
	if not actor then
		gate:reset()
		pred.weight = 0
		return nil
	end
	local drawn = model:visual(actor, ball, dt)

	-- What the shared timeline shows around the disc: the ball and every other occupied disc.
	local others, count = pred.others, 0
	for slot, disc in ipairs(latest.players) do
		local pose = (remotePoses and remotePoses[slot]) or poses.players[slot]
		if slot ~= ownSlot and disc.ownerUserId ~= nil and pose then
			count += 1
			local entry = others[count]
			if not entry then
				entry = { x = 0, y = 0, radius = 15 }
				others[count] = entry
			end
			entry.x, entry.y, entry.radius = pose.x, pose.y, disc.radius or 15
		end
	end
	count += 1
	local ballEntry = others[count]
	if not ballEntry then
		ballEntry = { x = 0, y = 0, radius = 10 }
		others[count] = ballEntry
	end
	ballEntry.x, ballEntry.y, ballEntry.radius = poses.ball.x, poses.ball.y, latest.ball.radius or 10

	-- The forecast error is only measured when a state arrives. If the stream stalls the last measurement says
	-- nothing about the present, and the forecast would keep running ahead of a frozen world (up to half a
	-- second), so a state older than 0.2 s counts as an unusable forecast: the disc returns to the shared timeline.
	local errorUnits = model.correction
	if now - lastAuthorityAt > 0.2 then
		-- A stale authority stream invalidates every forecast, not just our own disc.
		errorUnits = math.huge
		remotePoses = nil
	end
	local x, y, weight =
		gate:resolve(drawn.x, drawn.y, own.x, own.y, ownDisc.radius or 15, others, count, errorUnits, dt)
	pred.weight = weight
	return x, y, remotePoses
end

RunService.RenderStepped:Connect(function(dt)
	replay.probe:begin(dt)
	if updateScoreboard then updateScoreboard(dt) end
	local move = readMove()
	local kick = readKick()
	local now = os.clock()
	if now >= nextGamepadSelectionAt then
		nextGamepadSelectionAt = now + 0.25
		maintainGamepadSelection()
	end
	if roomClient.leaveWanted and (not roomClient.model.spectating or roomClient.net:leave()) then
		roomClient.leaveWanted = false
	end
	if roomClient.watching then
		-- A missing or stale picture is asked for again, once a second, until it arrives.
		local stale = not latest or now - lastAuthorityAt > 1.5
		roomClient.bar:setStale(stale)
		if stale and now >= nextPingAt then
			nextPingAt = now + 1
			controlRemote:FireServer("ready")
		end
	end
	replay.probe:mark("input")
	if mainMenu and not ownSlot then
		mainMenu:update(dt)
		if lobbyClient then
			lobbyClient:update(dt, move, kick)
		end
		replay.probe:mark("menu")
		return
	elseif mainMenu then
		local closingMenu = mainMenu
		mainMenu = nil
		closingMenu:close(function()
			-- Switch to the 2D pitch only after the transition curtain covers the screen.
			local intermissionNow = latest ~= nil and latest.matchPhase == "finished"
			if not intermissionNow and not ensureStadiumRenderer() then
				-- Preserve the working Hub and release the seat rather than strand the player
				-- on an empty match screen if deferred renderer construction fails.
				pcall(function() RunService:Set3dRenderingEnabled(false) end)
				controlRemote:FireServer("leaveMatch")
				return
			end
			pcall(function() RunService:Set3dRenderingEnabled(false) end)
			if not intermissionNow then
				if stadiumRenderer and stadiumRenderer.gui then
					stadiumRenderer.gui.Enabled = true
				end
				if matchHud then
					matchHud.Enabled = true
				end
			end
			if touchControls then
				-- The pitch is landscape; the menu may have been used in portrait.
				pcall(function()
					player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
				end)
				touchControls:setEnabled(true)
			end
		end)
		setBootStage("READY", "Conectado · partida 4v4 sincronizada")
	end
	-- Goal replay: the match is paused by the server, the HUD goes away and the exact path is filmed again.
	replay.probe:mark("menu")
	local replayPoses = replay.update(dt, now)
	replay.probe:mark("replay")
	local intermissionActive = latest ~= nil and ownSlot ~= nil and latest.matchPhase == "finished"
	if intermissionActive then
		if not lobbyModeVisible then
			lobbyModeVisible = true
			table.clear(delayedInputQueue)
			-- The break between matches is a visit to the shared waiting room (with the MVP board).
			showIntermissionRoom()
		end
		if lobbyClient then
			lobbyClient:update(dt, move, kick)
		end
	elseif lobbyModeVisible then
		lobbyModeVisible = false
		if not ensureStadiumRenderer() then
			controlRemote:FireServer("leaveMatch")
		end
		hideIntermissionRoom()
	end
	if controlHint and not controlHintShown and ownSlot and latest and latest.matchPhase ~= "finished" then
		showControlHint()
	end

	replay.probe:mark("intermission")
	snapshotAge = latest and math.max(0, now - lastAuthorityAt) or 0
	if ownSlot and now >= nextPingAt then
		nextPingAt = now + 1
		if not latest or now - lastAuthorityAt > 1 then
			controlRemote:FireServer("ready")
		elseif showDiagnostics then
			pingNonce = (pingNonce + 1) % 4294967296
			-- Keep late replies measurable across subsequent probes; retain at most eight.
			pingTimes[(pingNonce - 8) % 4294967296] = nil
			pingTimes[pingNonce] = now
			controlRemote:FireServer("ping", pingNonce)
		end
	end
	if latest and latest.coreMode and ownSlot and not intermissionActive then
		sendCoreInput(move, kick, now)
	elseif latest and not latest.coreMode and not intermissionActive then
		if move.X ~= lastSentX or move.Y ~= lastSentY or kick ~= lastSentKick then
			lastSentX, lastSentY, lastSentKick = move.X, move.Y, kick
			inputRemote:FireServer(move.X, move.Y, kick)
		end
	end
	if not intermissionActive then
		while delayedInputQueue[1] and delayedInputQueue[1].due <= now do
			local queued = table.remove(delayedInputQueue, 1)
			sendWire(queued.wire, queued.reliable)
		end
	end
	replay.probe:mark("network")
	if not latest then
        if now >= nextPingAt - 0.05 then
            setBootStage("WAITING_FOR_STATE", "Solicitando sincronización inicial al servidor")
        end
		return
	end

	-- The match renderer and interpolation buffer are hidden during the shared intermission.
	-- Keep authoritative snapshots, resync pings, lobby movement and MVP updates running above,
	-- but skip prediction, 2D scene sampling, camera work and hidden HUD writes for this frame.
	if intermissionActive and lobbyGui.Enabled and not matchHud.Enabled then
		-- Only skip the match renderer once the replacement room is actually mounted.
		-- If LobbyClient failed to load, keep the old pitch visible as a safe fallback.
		local seconds = math.ceil((latest.pauseTicksRemaining or 0) / 60)
		local countdown = string.format("SIGUIENTE PARTIDO EN %02d", seconds)
		if mvpSubtitle.Text ~= countdown then
			mvpSubtitle.Text = countdown
		end
		renderMvpBoard()
		return
	end

	replay.probe:mark("network")
	local poses, status = presentation:sample(now)
	replay.probe:mark("sample")
	local ownX, ownY, predictedRemotePoses
	local freeKick = freeKickView
	if freeKick and (replayPoses or latest.matchPhase ~= "playing"
		or freeKick.matchId ~= latest.matchId or freeKick.round ~= latest.round) then
		freeKick = nil
	end
	renderFrame.freeKick = freeKick
	if replayPoses then
		poses = replayPoses
		pred.gate:reset()
	elseif ownSlot and freeKick then
		-- El servidor mueve y limita los discos: se dibuja su estado, sin predicción.
		pred.gate:reset()
	elseif ownSlot then
		ownX, ownY, predictedRemotePoses = pred.draw(now, dt, move, kick, poses)
	end
	replay.probe:mark("predict")
	if now >= nextMetricsAt then
		nextMetricsAt = now + 0.05
		networkMetrics:add("snapshotAgeMs", snapshotAge * 1000)
		if status then
			networkMetrics:add("renderLagMs", status.renderLagMs)
			networkMetrics:add("adaptiveDelayMs", status.delayMs)
		end
	end
	if diagnostics then
		frameSumMs += dt * 1000
		frameMaxMs = math.max(frameMaxMs, dt * 1000)
		frameCount += 1
	end
	if diagnostics and now >= nextHudAt then
		nextHudAt = now + 1
		local report = networkMetrics:report()
		local frameLine = string.format(
			"\nCLIENT frame avg %.1f / max %.1f ms | SERVER step avg %.2f / max %.2f ms | beat max %.1f ms",
			frameSumMs / math.max(1, frameCount), frameMaxMs, lab:GetAttribute("ServerStepMsAvg") or 0,
			lab:GetAttribute("ServerStepMsMax") or 0, lab:GetAttribute("ServerBeatMsMax") or 0)
		frameSumMs, frameMaxMs, frameCount = 0, 0, 0
		diagnostics.prediction.Text = string.format(
			"NET v4 | RTT %.0f ms | state age %.0f ms\nACK p95 %s ms | pending %d | render %.0f FPS | stream %.0f Hz\nHermite buffer %.0f ms | underflows %d | saltos %d | input delay %d ms\nprediction %.0f%% drawn | error p95 %s units",
			(netInput:rttSeconds() or rtt) * 1000,
			snapshotAge * 1000,
			report.samples.ackMs.p95 and string.format("%.0f", report.samples.ackMs.p95) or "--",
			#netInput.pending,
			status and status.renderFps or 0,
			status and status.sourceRateHz or 0,
			status and status.delayMs or 0,
			status and status.underflows or 0,
			status and status.clockSteps or 0,
			syntheticInputDelayMs,
			(pred.weight or 0) * 100,
			report.samples.playerCorrection.p95 and string.format("%.2f", report.samples.playerCorrection.p95) or "--"
		) .. frameLine
	end
	replay.probe:mark("diagnostics")
	local extraDiscMode = latest.pairMode or latest.crowdMode
	table.clear(playerActors)
	if latest.coreMode and latest.players and #latest.players > 0 then
		for slot, disc in ipairs(latest.players) do
			-- The server reserves ten physics discs, but only owned slots are real
			-- lobby players. Keep explicit pair/crowd regression actors visible.
			local regressionActor = latest.pairMode and (slot == 1 or slot == 6)
				or latest.crowdMode and slot <= 3
			local occupied = disc.ownerUserId ~= nil or regressionActor == true
			if occupied then
				local remotePose = (predictedRemotePoses and predictedRemotePoses[slot]) or poses.players[slot] or disc
				local px, py = remotePose.x, remotePose.y
				if ownX and slot == ownSlot then
					px, py = ownX, ownY
				end
				local actor = playerActorRecords[slot]
				if not actor then
					actor = {}
					playerActorRecords[slot] = actor
				end
				actor.id = slot
				actor.team = disc.team
				actor.userId = disc.ownerUserId
				actor.isBot = disc.isBot == true
				actor.cosmetic = actor.isBot and disc.cosmetic
					or (disc.ownerUserId and cosmeticOfUser(disc.ownerUserId) or nil)
				actor.x = px
				actor.y = py
				actor.radius = disc.radius or 15
				actor.label = latest.matchPhase == "finished" and "" or playerLabels[slot]
				-- Marks the player's own disc (the renderer draws the small TÚ pointer under it).
				actor.isYou = slot == ownSlot and latest.matchPhase ~= "finished"
                actor.breakawayAssist = actor.isYou
                    and breakawayAssistActive
                    and breakawayAssistMatchId == latest.matchId
                    and breakawayAssistRound == latest.round
                    and latest.matchPhase == "playing"
                actor.assistTargetSlot = actor.breakawayAssist and breakawayAssistCarrierSlot or nil
                actor.visible = true
				playerActors[slot] = actor
			end
		end
	else
		local first = playerActorRecords[1]
		if not first then first = {}; playerActorRecords[1] = first end
		first.id, first.team = 1, "red"
		first.x, first.y = poses.player.x, poses.player.y
		first.radius, first.label, first.visible = latest.player.radius or 15, "01", true
        first.breakawayAssist, first.assistTargetSlot = false, nil
        playerActors[1] = first

		local second = playerActorRecords[2]
		if not second then second = {}; playerActorRecords[2] = second end
		second.id, second.team = 2, "blue"
		second.x, second.y = poses.player2.x, poses.player2.y
		second.radius, second.label, second.visible = latest.player2.radius or 15, "02", extraDiscMode == true
        second.breakawayAssist, second.assistTargetSlot = false, nil
        playerActors[2] = second
	end

	-- Keep the ball on the authoritative interpolated timeline shared with remote players.
	-- The local whole-world predictor holds remote inputs between snapshots; its future ball
	-- forecast can therefore invent, advance, or later correct an opponent/bot contact.
	replay.probe:mark("actors")
	local ballPose = poses.ball
	if showDiagnostics then
		local first, second, third = debugLineRecords[1], debugLineRecords[2], debugLineRecords[3]
		first.a, first.b = poses.player, ballPose
		first.color = latest.touchingBall and debugLineRecords[1].color or debugYellow
		first.visible = not latest.pairMode
		second.a, second.b = poses.player, poses.player2
		second.color = latest.touchingPlayers and debugLineRecords[1].color or debugLineRecords[2].color
		second.visible = extraDiscMode
		third.a, third.b = poses.player2, ballPose
		third.color = latest.touchingPlayer2Ball and debugLineRecords[1].color or debugLineRecords[3].color
		third.visible = latest.crowdMode
		debugLines[1], debugLines[2], debugLines[3] = first, second, third
		renderFrame.debugLines = debugLines
	else
		renderFrame.debugLines = nil
	end

	-- Follow our own disc; spectators (and a full lobby) follow the ball instead of slot 1.
	local target = ownSlot and playerActors[ownSlot]
	if replayPoses then
		target = replayPoses.ball
	elseif latest.matchPhase == "finished" then
		target = zeroFocus
	elseif not target then
		target = latest.coreMode and ballPose or poses.player
	end
	if not cameraFocus then
		cameraFocus = { x = target.x, y = target.y }
	else
		local blend = 1 - math.exp(-math.max(0, dt) / CAMERA_SMOOTHING_SECONDS)
		cameraFocus.x += (target.x - cameraFocus.x) * blend
		cameraFocus.y += (target.y - cameraFocus.y) * blend
	end
	local lobbyActive = latest.matchPhase == "finished"
	if lobbyActive then
		local seconds = math.ceil((latest.pauseTicksRemaining or 0) / 60)
		local countdown = string.format("SIGUIENTE PARTIDO EN %02d", seconds)
		if mvpSubtitle.Text ~= countdown then
			mvpSubtitle.Text = countdown
		end
		renderMvpBoard()
	end
	replay.probe:mark("camera")
	if stadiumRenderer then
        renderBall.x, renderBall.y = ballPose.x, ballPose.y
        renderBall.radius = latest.ball.radius or 10
        renderBall.visible = not lobbyActive and not latest.pairMode
        -- Sample the same interpolated/replayed pose used for the ball itself; never predict a separate trail.
        ballTrailController:observe(dt)
        renderFrame.trail = ballTrailController:sample(
            ballPose.x, ballPose.y, now, latest.matchId, latest.round,
            replayPoses ~= nil, renderBall.visible, renderBall.radius
        )
        local scorer = replay.scorer
        renderFrame.goalEffect = replay.goalEffects:frame(latest, now, replayPoses ~= nil,
            scorer and latest.lastGoal and scorer.tick == latest.lastGoal.tick and scorer.id or nil)
        replay.probe:mark("trail+goalFx")
        local rendered = stadiumRenderer:render(renderFrame, cameraFocus)
        replay.probe:mark("render")
        if rendered and not firstRenderReady then
            firstRenderReady = true
            setBootStage("READY", "Cancha y primer estado preparados · 4 contra 4")
            lab:SetAttribute("ClientBootReady", true)
        end
    end
	matchHudStatus:update(latest, currentTeamTheme)
	replay.probe:mark("hud")

	-- The diagnostics text is expensive to build; skip it entirely unless it is visible.
	if diagnostics and latest.metrics then
		local m = latest.metrics
		local lastTouchLine = latest.lastTouch
				and string.format(
					"Last: %s #%d (%s)",
					teamName(latest.lastTouch.team),
					latest.lastTouch.playerId,
					latest.lastTouch.kind
				)
			or "Last: -"
		local p2Line = (latest.players and #latest.players > 0)
				and string.format(
					"Roster: %d | %s %d / %s %d | %s",
					latest.playerCount,
					teamName("red"),
					latest.redCount,
					teamName("blue"),
					latest.blueCount,
					lastTouchLine
				)
			or (
				(latest.pairMode or latest.crowdMode)
						and string.format(
							"P2: (%.2f, %.2f) speed %.2f | %s",
							latest.player2.x,
							latest.player2.y,
							latest.player2.speed,
							lastTouchLine
						)
					or ("P2: inactive | " .. lastTouchLine)
			)
		local ballLine = latest.pairMode and "Ball: inactive in player-pair test"
			or string.format("Ball: (%.2f, %.2f) speed %.2f", latest.ball.x, latest.ball.y, latest.ball.speed)
		local contactLine = latest.crowdMode
				and string.format(
					"Separations P1-P2 %.2f | P1-ball %.2f | P2-ball %.2f",
					latest.playerSeparation,
					latest.separation,
					latest.player2BallSeparation
				)
			or (
				latest.pairMode
						and string.format("P1-P2: %.2f | contacts: %d", latest.playerSeparation, m.playerContacts)
					or string.format(
						"P1-ball: %.2f | contacts: %d | ball walls: %d",
						latest.separation,
						m.ballContacts,
						m.ballWallBounces
					)
			)
		local diagnosticsLine = latest.crowdMode
				and string.format(
					"3-disc test | contacts %d | peak overlap %.3f | residual %.4f/max %.4f | iter %d/%d",
					m.crowdContacts,
					m.crowdPeakPenetration,
					m.crowdLastResidualPenetration,
					m.crowdWorstResidualPenetration,
					m.crowdLastSolverIterations,
					m.crowdMaxSolverIterations
				)
			or string.format(
				"Max penetration %.3f | correction %.3f | impulse %.3f | substeps %d/%d | suite %s",
				m.maxPlayerPenetration,
				m.maxPlayerCorrection,
				m.lastPlayerImpulse,
				m.lastCollisionSubsteps,
				m.maxCollisionSubsteps,
				m.regressionRan and string.format("%d/%d", m.regressionPassed, m.regressionTotal) or "pendiente"
			)
		local matchLine = string.format("Score %s %d - %d %s | %s", teamName("red"), latest.score.red, latest.score.blue, teamName("blue"), matchHudStatus:getStatus())
		diagnostics.label.Text = string.format(
			"Simple Soccer | WASD move | X kick\nTick: %d | t=%.2f s | %s\n%s\nKicks: %d attempts / %d accepted (last %d)\nP1: (%.2f, %.2f) speed %.2f\n%s\n%s\n%s\n%s\n%s | samples %d",
			latest.tick,
			latest.gameTime,
			latest.crowdMode and "THREE-DISC TEST"
				or (
					latest.pairMode and "PAIR TEST"
					or (
						latest.coreMode and ("CORE v1 | owner " .. tostring(latest.ownerUserId or "-"))
						or (latest.legacyMode and "LEGACY CCD TEST" or ("owner " .. tostring(latest.ownerUserId or "-")))
					)
				),
			matchLine,
			m.kickAttempts,
			m.successfulKicks,
			m.lastKickSuccessTick,
			latest.player.x,
			latest.player.y,
			latest.player.speed,
			p2Line,
			ballLine,
			contactLine,
			diagnosticsLine,
			latest.recording and "recording" or "paused",
			latest.historySamples or 0
		)
		diagnostics.record.Text = latest.recording and "Pausar registro" or "Reanudar registro"
	end	replay.probe:mark("diagText")
	replay.probe:finish()
end)
