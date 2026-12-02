local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local lab = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
-- Clients must not send join requests until this server has registered the control handler
-- and built the authoritative match state; RemoteEvents do not queue early client requests.
lab:SetAttribute("SimpleSoccerServerReady", false)
local remotes = lab:WaitForChild("Remotes")
local function requireRemote(name, className)
    local remote = remotes:WaitForChild(name, 15)
    assert(remote and remote:IsA(className), string.format("Simple Soccer remote %s missing or invalid", name))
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
local ShopCatalog = require(lab:WaitForChild("ShopCatalog"))
-- Shop traffic (buy / equip requests) has its own RemoteEvent, created here so the server is the owner.
local shopRemote = remotes:FindFirstChild("Shop")
if not shopRemote then
    shopRemote = Instance.new("RemoteEvent")
    shopRemote.Name = "Shop"
    shopRemote.Parent = remotes
end
local BallSoundGate = require(lab:WaitForChild("BallSoundGate"))
local NetCodec = require(lab:WaitForChild("NetCodec"))
local NetServer = require(script.Parent:WaitForChild("NetServer"))
local network = NetServer.new()
local lastAppliedMasks = {}
local debugEnabled = lab:GetAttribute("EnableSimpleSoccerDiagnostics") == true
local controlRequests = {}
local RosterAllocator = require(lab:WaitForChild("RosterAllocator"))
local Physics2D = require(script.Parent:WaitForChild("Physics2D"))
local PhysicsCore2D = Physics2D.MatchCore
local ClassicStadium2D = require(script.Parent:WaitForChild("ClassicStadium2D"))
local StadiumProfile2D = require(lab:WaitForChild("StadiumReference2D"))
local MatchPerformance = require(script.Parent:WaitForChild("MatchPerformance"))
local matchPerformance = MatchPerformance.new(StadiumProfile2D)
-- GetDataStore itself throws in Studio when the place is unpublished / not opened with Edit
-- or when API access is off. An uncaught error here killed this whole script before
-- SimpleSoccerServerReady was set, so the client waited forever. Fall back to session-only wallets.
local walletStoreOk, walletStore = pcall(function()
    return DataStoreService:GetDataStore("SimpleSoccerWallet_v1")
end)
if not walletStoreOk then
    warn("Simple Soccer wallet DataStore unavailable; wallets are session-only: " .. tostring(walletStore))
    walletStore = nil
end
local walletProfiles = {}
local walletWaitingForId = {}
local paidMatchTransactions = {}
local serverSessionId = game.JobId ~= "" and game.JobId or HttpService:GenerateGUID(false)

local function walletKey(userId)
    return "player:" .. tostring(userId)
end

local function readWalletBalance(value)
    local raw = type(value) == "table" and value.balance or value
    return math.max(0, math.floor(tonumber(raw) or 0))
end

local function syncWalletAttributes(userId)
    local profile = walletProfiles[userId]
    -- Keep the actual Player reference: Studio's synthetic negative UserIds are
    -- not guaranteed to round-trip through GetPlayerByUserId.
    local target = profile and profile.player
    if profile and target and target.Parent == Players and target.UserId == userId then
        target:SetAttribute("SimpleSoccerMoney", profile.balance)
        target:SetAttribute("SimpleSoccerMoneyReady", profile.loaded == true)
        -- Equipped cosmetic id ("" = none) replicates to every client, so everybody sees it on the disc.
        target:SetAttribute("SimpleSoccerCosmetic", profile.equipped or "")
        target:SetAttribute("SimpleSoccerOwned", ShopCatalog.serializeOwned(profile.owned))
    end
end

-- Cosmetics are stored as { owned = { "crown", ... }, equipped = "crown" | "" } beside the balance.
local function loadStoredCosmetics(profile, saved)
    if type(saved) ~= "table" then
        return
    end
    if type(saved.owned) == "table" then
        for _, id in ipairs(saved.owned) do
            if ShopCatalog.isValid(id) then
                profile.owned[id] = true
            end
        end
    end
    if type(saved.equipped) == "string" and profile.owned[saved.equipped] then
        profile.equipped = saved.equipped
    end
end

-- Cosmetics removed from the shop are refunded once (assigned after queueStoredChange exists).
local refundRetiredCosmetics

local function startWalletLoad(player)
    local userId = player.UserId
    if userId == 0 then
        if walletWaitingForId[player] then return end
        walletWaitingForId[player] = true
        task.spawn(function()
            while player.Parent == Players and player.UserId == 0 do
                task.wait()
            end
            walletWaitingForId[player] = nil
            if player.Parent == Players then
                startWalletLoad(player)
            end
        end)
        return
    end
    local existing = walletProfiles[userId]
    if existing then
        existing.player = player
        if existing.loaded then
            syncWalletAttributes(userId)
        end
        return
    end

    local profile = {
        player = player,
        balance = 0,
        loaded = false,
        pendingRewards = {},
        queuedTransactions = {},
        owned = {},
        equipped = nil,
        saving = false,
        persistent = userId > 0 and userId % 1 == 0 and walletStore ~= nil,
    }
    walletProfiles[userId] = profile
    player:SetAttribute("SimpleSoccerMoney", 0)
    player:SetAttribute("SimpleSoccerMoneyReady", false)
    player:SetAttribute("SimpleSoccerCosmetic", "")
    player:SetAttribute("SimpleSoccerOwned", "")

    -- Studio multi-client players use negative IDs. Keep their wallets session-only;
    -- those synthetic accounts must never create persistent DataStore records.
    if not profile.persistent then
        profile.loaded = true
        syncWalletAttributes(userId)
        return
    end

    task.spawn(function()
        local lastFailure
        for attempt = 1, 4 do
            local ok, saved = pcall(function()
                return walletStore:GetAsync(walletKey(userId))
            end)
            if ok then
                profile.balance = readWalletBalance(saved)
                loadStoredCosmetics(profile, saved)
                profile.loaded = true
                if refundRetiredCosmetics then
                    refundRetiredCosmetics(userId, profile, saved)
                end
                syncWalletAttributes(userId)
                return
            end
            lastFailure = saved
            task.wait(attempt)
        end

        -- Keep the server usable if Studio/API services are unavailable. Payouts still
        -- use UpdateAsync, so a later successful write reads the existing stored balance.
        profile.loaded = true
        profile.loadFailed = true
        syncWalletAttributes(userId)
        warn("Simple Soccer wallet load failed for " .. tostring(userId) .. ": " .. tostring(lastFailure))
    end)
end

local function flushWalletQueue(userId, profile)
    if profile.saving or #profile.pendingRewards == 0 then
        return
    end
    profile.saving = true

    task.spawn(function()
        local attempts = 0
        while #profile.pendingRewards > 0 and attempts < 4 do
            local batch = table.clone(profile.pendingRewards)
            local ok, saved = pcall(function()
                return walletStore:UpdateAsync(walletKey(userId), function(previous)
                    local data = type(previous) == "table" and previous or {
                        balance = readWalletBalance(previous),
                        recentTransactions = {},
                    }
                    local recent = type(data.recentTransactions) == "table" and data.recentTransactions or {}
                    for _, payout in ipairs(batch) do
                        local alreadyApplied = false
                        for _, existingId in ipairs(recent) do
                            if existingId == payout.id then
                                alreadyApplied = true
                                break
                            end
                        end
                        if not alreadyApplied then
                            -- Purchases are negative amounts; the stored balance never drops below zero.
                            data.balance = math.max(0, readWalletBalance(data.balance) + payout.amount)
                            if payout.item and ShopCatalog.isValid(payout.item) then
                                if type(data.owned) ~= "table" then
                                    data.owned = {}
                                end
                                if not table.find(data.owned, payout.item) then
                                    table.insert(data.owned, payout.item)
                                end
                            end
                            if payout.retire then
                                -- A cosmetic that left the shop: drop it for good (its refund is this payout's amount).
                                local at = type(data.owned) == "table" and table.find(data.owned, payout.retire)
                                if at then
                                    table.remove(data.owned, at)
                                end
                                if data.equipped == payout.retire then
                                    data.equipped = ""
                                end
                            end
                            if payout.equip ~= nil then
                                local owns = type(data.owned) == "table" and table.find(data.owned, payout.equip)
                                data.equipped = (payout.equip == "" or owns) and payout.equip or data.equipped
                            end
                            table.insert(recent, payout.id)
                        end
                    end
                    while #recent > 128 do
                        table.remove(recent, 1)
                    end
                    data.recentTransactions = recent
                    return data
                end)
            end)

            if ok and type(saved) == "table" then
                profile.balance = math.max(profile.balance, readWalletBalance(saved))
                local completed = {}
                for _, payout in ipairs(batch) do
                    completed[payout.id] = true
                    profile.queuedTransactions[payout.id] = nil
                end
                local remaining = {}
                for _, payout in ipairs(profile.pendingRewards) do
                    if not completed[payout.id] then
                        table.insert(remaining, payout)
                    end
                end
                profile.pendingRewards = remaining
                -- The stored balance already includes every flushed entry (rewards and purchases);
                -- anything still queued has been applied to this session but not stored yet.
                local queuedTotal = 0
                for _, payout in ipairs(remaining) do
                    queuedTotal += payout.amount
                end
                profile.balance = math.max(0, readWalletBalance(saved) + queuedTotal)
                attempts = 0
                syncWalletAttributes(userId)
            else
                attempts += 1
                task.wait(attempts)
            end
        end

        profile.saving = false
        if #profile.pendingRewards > 0 then
            warn("Simple Soccer wallet save is pending for " .. tostring(userId)
                .. "; the balance remains available in this server session")
        end
    end)
end

local function awardWallet(userId, amount, transactionId)
    if type(userId) ~= "number" or type(amount) ~= "number" or amount <= 0 then
        return
    end
    local profile = walletProfiles[userId]
    if not profile then
        local onlinePlayer
        for _, candidate in Players:GetPlayers() do
            if candidate.UserId == userId then
                onlinePlayer = candidate
                break
            end
        end
        if not onlinePlayer then
            warn("Simple Soccer could not load wallet for offline player " .. tostring(userId))
            return
        end
        startWalletLoad(onlinePlayer)
        profile = walletProfiles[userId]
    end

    task.spawn(function()
        while not profile.loaded do
            task.wait(0.05)
        end
        if profile.queuedTransactions[transactionId] then
            return
        end
        if not profile.persistent then
            profile.queuedTransactions[transactionId] = true
            profile.balance += amount
            syncWalletAttributes(userId)
            return
        end

        profile.queuedTransactions[transactionId] = true
        table.insert(profile.pendingRewards, { id = transactionId, amount = amount })
        -- Show the authoritative server balance immediately; UpdateAsync persists the queued award.
        profile.balance += amount
        syncWalletAttributes(userId)
        flushWalletQueue(userId, profile)
    end)
end

-- Shop: the server alone decides whether a purchase happens. The balance is spent in the session
-- immediately and the debit is queued like a reward, so it persists through the same UpdateAsync path.
local SHOP_COOLDOWN = 0.25
local shopCooldowns = {}

local function queueStoredChange(userId, profile, payout)
    if not profile.persistent then
        return
    end
    table.insert(profile.pendingRewards, payout)
    flushWalletQueue(userId, profile)
end

refundRetiredCosmetics = function(userId, profile, saved)
    if type(saved) ~= "table" or type(saved.owned) ~= "table" then
        return
    end
    for _, id in ipairs(saved.owned) do
        local price = ShopCatalog.Retired[id]
        if price then
            -- The id makes it idempotent: a retry or a second server cannot refund it twice.
            profile.balance += price
            queueStoredChange(userId, profile, { id = "retire-" .. id, amount = price, retire = id })
        end
    end
end

local function handleShopRequest(player, action, id)
    if type(action) ~= "string" or (id ~= nil and type(id) ~= "string") then
        return
    end
    local now = os.clock()
    if shopCooldowns[player] and now - shopCooldowns[player] < SHOP_COOLDOWN then
        return
    end
    shopCooldowns[player] = now

    local userId = player.UserId
    local profile = walletProfiles[userId]
    if not profile or profile.player ~= player or not profile.loaded then
        shopRemote:FireClient(player, action, id, false, "loading")
        return
    end

    if action == "buy" then
        local canBuy, priceOrReason = ShopCatalog.canBuy(id, profile.balance, profile.owned)
        if not canBuy then
            shopRemote:FireClient(player, "buy", id, false, priceOrReason)
            return
        end
        profile.balance -= priceOrReason
        profile.owned[id] = true
        profile.equipped = id -- a new cosmetic is worn right away
        queueStoredChange(userId, profile, {
            id = "buy:" .. id .. ":" .. HttpService:GenerateGUID(false),
            amount = -priceOrReason,
            item = id,
            equip = id,
        })
        syncWalletAttributes(userId)
        shopRemote:FireClient(player, "buy", id, true, "ok")
    elseif action == "equip" then
        local target = id
        if target == nil or target == "" then
            target = ""
        elseif not profile.owned[target] then
            shopRemote:FireClient(player, "equip", id, false, "notowned")
            return
        end
        profile.equipped = target ~= "" and target or nil
        queueStoredChange(userId, profile, {
            id = "equip:" .. HttpService:GenerateGUID(false),
            amount = 0,
            equip = target,
        })
        syncWalletAttributes(userId)
        shopRemote:FireClient(player, "equip", target, true, "ok")
    end
end
shopRemote.OnServerEvent:Connect(handleShopRequest)

Players.PlayerAdded:Connect(startWalletLoad)
for _, existingPlayer in ipairs(Players:GetPlayers()) do
    startWalletLoad(existingPlayer)
end

-- Give queued purchases and rewards a chance to reach the DataStore before the server closes.
game:BindToClose(function()
    if RunService:IsStudio() then
        return
    end
    local deadline = os.clock() + 20
    for userId, profile in pairs(walletProfiles) do
        if profile.persistent and #profile.pendingRewards > 0 then
            flushWalletQueue(userId, profile)
        end
    end
    while os.clock() < deadline do
        local waiting = false
        for _, profile in pairs(walletProfiles) do
            if profile.persistent and (profile.saving or #profile.pendingRewards > 0) then
                waiting = true
                break
            end
        end
        if not waiting then
            break
        end
        task.wait(0.2)
    end
end)
local MatchBotAI = require(script.Parent:WaitForChild("MatchBotAI"))
local botController = MatchBotAI.new(StadiumProfile2D)
local AdminCommandConfig = require(script.Parent:WaitForChild("AdminCommandConfig"))
local MatchRules2D = require(script.Parent:WaitForChild("MatchRules2D"))
local LocalMatch2D = require(script.Parent:WaitForChild("LocalMatch2D"))
local MatchAudioEvents = require(script.Parent:WaitForChild("MatchAudioEvents"))
local localMatch
local matchAudioEvents
local matchId = 0
local LabRegression = require(script.Parent:WaitForChild("LabRegression"))
local debugState = script.Parent:WaitForChild("DebugState")

Players.CharacterAutoLoads = false
local state = Physics2D.newState()
local matchState = MatchRules2D.newMatch()
local currentInput = { x = 0, y = 0, kick = false }
local currentInputs = { [1] = currentInput }
local lastCoreKickInputs = {}
local touchingCoreBall = {}
local playerUserSlots = {}
local slotUserIds = {}
local slotBotIds = {}
-- Teams explicitly filled by an admin stay filled as humans replace or leave bot slots.
local forcedFullTeams = { red = false, blue = false }
-- /nobot disables automatic balancing too, until an admin explicitly adds bots again.
local botBalancingEnabled = true
local nextBotIdentity = -100000
local teamPreferences = {}
-- UserId -> Player for everyone holding a slot: the only recipients of live match traffic.
local participants = {}
local lastKick = false
local facingX, facingY = 1, 0
local controlledPlayer = nil
local accumulator = 0
local stepDt = 1 / Physics2D.Config.tickRate
local recording = debugEnabled
local historyCapacity = 3600
local historyBuffer = {}
local historyWrite = 1
local historyCount = 0
local events = {}
local eventCapacity = 300
local pairMode = false
local crowdMode = false
local legacyMode = false
local speedRunRemaining = 0
local touchingBall = false
local touchingPlayers = false
local touchingCrowdPairs = {}
local metrics = {
	kickAttempts = 0,
	successfulKicks = 0,
	ballContacts = 0,
	ballWallBounces = 0,
	playerWallBounces = 0,
	lastKickSuccessTick = -1,
	playerContacts = 0,
	maxPlayerPenetration = 0,
	maxPlayerCorrection = 0,
	lastPlayerContactTick = -1,
	lastPlayerImpulse = 0,
	crowdContacts = 0,
	crowdContactsP1P2 = 0,
	crowdContactsP1Ball = 0,
	crowdContactsP2Ball = 0,
	crowdPeakPenetration = 0,
	crowdLastResidualPenetration = 0,
	crowdWorstResidualPenetration = 0,
	crowdLastSolverIterations = 0,
	crowdMaxSolverIterations = 0,
	lastCollisionSubsteps = 0,
	maxCollisionSubsteps = 0,
	regressionRan = false,
	regressionPassed = 0,
	regressionFailed = 0,
	regressionTotal = 0,
}
local function clearHistory()
	table.clear(historyBuffer)
	historyWrite, historyCount = 1, 0
end
local function logEvent(kind, data, eventTick)
	if not debugEnabled then
		return
	end
	local event = data or {}
	event.kind = kind
	event.tick = eventTick or state.tick + 1
	table.insert(events, event)
	if #events > eventCapacity then
		table.remove(events, 1)
	end
end
local SOUND_RULE_EVENTS = {
    goalScored = true,
    kickoffReset = true,
    kickoffComplete = true,
    kickoffTimeout = true,
    matchFinished = true,
}

-- Menu clients render their own local showcase, so live match traffic goes only to players with a
-- slot. Developer diagnostics keeps broadcasting so a spectating lab client still sees the pitch.
local function sendToMatch(remote, ...)
    if debugEnabled then
        remote:FireAllClients(...)
        return
    end
    for _, player in participants do
        remote:FireClient(player, ...)
    end
end

local function publishStadiumEvent(kind, data, eventTick, targetPlayer)
    if kind == "ballImpact" then
        -- Frequent and only meaningful right now: two values on the unreliable channel.
        sendToMatch(stadiumCueRemote, data.impactType == "kick", data.ballSpeed)
        return
    end
    local payload = table.clone(data or {})
    local round = localMatch and localMatch.round or 0
    payload.kind = kind
    payload.matchId = matchId
    payload.round = round
    payload.tick = eventTick or payload.tick or state.tick
    payload.eventId = string.format("%d:%d:%d:%s", matchId, round, payload.tick, kind)
    if targetPlayer then
        stadiumEventRemote:FireClient(targetPlayer, kind, payload)
    else
        sendToMatch(stadiumEventRemote, kind, payload)
    end
end

local function sendStadiumSync(player)
    publishStadiumEvent("matchSync", {
        phase = matchState.phase,
        score = table.clone(state.score),
        elapsedMatchTicks = localMatch and localMatch.elapsedTicks or 0,
        performance = matchPerformance:Snapshot(),
    }, state.tick, player)
end

local function clearMetrics()
	metrics.kickAttempts = 0
	metrics.successfulKicks = 0
	metrics.ballContacts = 0
	metrics.ballWallBounces = 0
	metrics.playerWallBounces = 0
	metrics.lastKickSuccessTick = -1
	metrics.playerContacts = 0
	metrics.maxPlayerPenetration = 0
	metrics.maxPlayerCorrection = 0
	metrics.lastPlayerContactTick = -1
	metrics.lastPlayerImpulse = 0
	metrics.crowdContacts = 0
	metrics.crowdContactsP1P2 = 0
	metrics.crowdContactsP1Ball = 0
	metrics.crowdContactsP2Ball = 0
	metrics.crowdPeakPenetration = 0
	metrics.crowdLastResidualPenetration = 0
	metrics.crowdWorstResidualPenetration = 0
	metrics.crowdLastSolverIterations = 0
	metrics.crowdMaxSolverIterations = 0
	metrics.lastCollisionSubsteps = 0
	metrics.maxCollisionSubsteps = 0
	metrics.regressionRan = false
	metrics.regressionPassed = 0
	metrics.regressionFailed = 0
	metrics.regressionTotal = 0
	table.clear(events)
	clearHistory()
	touchingBall = false
	touchingPlayers = false
	touchingCrowdPairs = {}
end
local function finite(n)
	return typeof(n) == "number" and n == n and math.abs(n) < 1e6
end

local function setController(player)
	-- Joining the Roblox server opens the menu; it does not consume a 4v4 slot.
	-- The actual roster allocation happens only after the player presses Jugar.
	if controlledPlayer == nil then
		controlledPlayer = player
	end
	-- The 2D match is rendered in GUI; keep the player's R15 avatar alive in the Hub.
	-- HubServer hides and freezes it while this player is in a match.
end

-- Menu clients read the team sizes from replicated attributes; they own no slot yet.
local function publishRoster()
	local red, blue, redBots, blueBots = 0, 0, 0, 0
	for slot in pairs(slotUserIds) do
		if slot <= StadiumProfile2D.PlayersPerTeam then
			red += 1
			if slotBotIds[slot] then redBots += 1 end
		else
			blue += 1
			if slotBotIds[slot] then blueBots += 1 end
		end
	end
	lab:SetAttribute("RosterRed", red)
	lab:SetAttribute("RosterBlue", blue)
	lab:SetAttribute("RosterRedBots", redBots)
	lab:SetAttribute("RosterBlueBots", blueBots)
end
publishRoster()

-- Team colours follow the votes of the players on the pitch. A tie keeps the colours already in
-- play (a join or leave must not reshuffle them); only the first draw is random.
local function publishTeamTheme()
	if next(slotUserIds) == nil then
		lab:SetAttribute("TeamColorTheme", nil) -- nobody is voting: back to the default look
		return
	end
	local redBlue, blackWhite = 0, 0
	for _, userId in pairs(slotUserIds) do
		local preference = teamPreferences[userId]
		if preference == "redBlue" then redBlue += 1
		elseif preference == "blackWhite" then blackWhite += 1 end
	end
	local theme
	if redBlue > blackWhite then theme = "redBlue"
	elseif blackWhite > redBlue then theme = "blackWhite"
	else theme = lab:GetAttribute("TeamColorTheme")
		or (math.random(1, 2) == 1 and "redBlue" or "blackWhite") end
	lab:SetAttribute("TeamColorTheme", theme)
end

local function assignMatchSlot(player, preferredTeam)
	local existing = playerUserSlots[player.UserId]
	if existing then return existing end
	-- A human replaces a bot in the selected team before an empty slot is used.
	local botSlot
	if preferredTeam then
		local first = preferredTeam == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
		local last = first + StadiumProfile2D.PlayersPerTeam - 1
		for slot = first, last do
			if slotBotIds[slot] then botSlot = slot break end
		end
	end
	local slot = botSlot or RosterAllocator.nextSlot(
		slotUserIds, StadiumProfile2D.PlayerCount, StadiumProfile2D.PlayersPerTeam, preferredTeam
	)
	if not slot then return nil end
	if botSlot then
		local botId = slotBotIds[slot]
		botController:RemoveBot(slot)
		matchPerformance:UnregisterSlot(slot, botId, true)
		slotBotIds[slot], slotUserIds[slot] = nil, nil
		if state.players and state.players[slot] then
			RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
			state.players[slot].isBot = false
		end
	end
	local playerDisc = state.players and state.players[slot]
	if not playerDisc then return nil end
	-- Activate before reserving the slot in the roster tables. If activation fails,
	-- the player must not be left as a phantom participant who can never receive a snapshot.
	RosterAllocator.activate(playerDisc, player.UserId)
	playerDisc.isBot = false
	playerUserSlots[player.UserId] = slot
	slotUserIds[slot] = player.UserId
	participants[player.UserId] = player
	matchPerformance:RegisterPlayer(
		player.UserId, player.Name, player.DisplayName, slot,
		slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", false,
        localMatch ~= nil and localMatch.elapsedTicks == 0 and matchState.phase == "kickoff"
	)
	player:SetAttribute("SimpleSoccerInMatch", matchState.phase ~= "finished")
	network:release(slot)
	currentInputs[slot] = { x = 0, y = 0, kick = false }
	lastCoreKickInputs[slot] = nil
	touchingCoreBall[slot] = nil
	publishRoster()
	return slot
end

local function buildPerformanceRoster()
	local roster = {}
	for slot = 1, StadiumProfile2D.PlayerCount do
		local userId = slotUserIds[slot]
		local player = userId and participants[userId]
		if slotBotIds[slot] then
			table.insert(roster, {
				userId = userId, name = "BOT", displayName = "BOT", slot = slot,
				team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", isBot = true,
			})
		elseif player then
			table.insert(roster, {
				userId = userId, name = player.Name, displayName = player.DisplayName, slot = slot,
				team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", isBot = false,
			})
		end
	end
	return roster
end

local function clearSlotControl(slot)
	network:release(slot)
	currentInputs[slot] = { x = 0, y = 0, kick = false }
	lastCoreKickInputs[slot] = nil
	touchingCoreBall[slot] = nil
	lastAppliedMasks[slot] = 0
end

local function addBotSlot(slot)
	if slotUserIds[slot] ~= nil or not state.players or not state.players[slot] then return false end
	nextBotIdentity -= 1
	local botId = nextBotIdentity
	local team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"
	local disc = state.players[slot]
	RosterAllocator.deactivate(disc, state.spawnPoints and state.spawnPoints[slot])
	disc.ownerUserId, disc.enabled, disc.isBot = botId, true, true
	slotUserIds[slot], slotBotIds[slot] = botId, botId
	botController:AddBot(slot, team, botId)
	matchPerformance:RegisterPlayer(botId, "BOT", "BOT", slot, team, true)
	clearSlotControl(slot)
	return true
end

local function removeBotSlot(slot)
	local botId = slotBotIds[slot]
	if not botId then return false end
	botController:RemoveBot(slot)
	matchPerformance:UnregisterSlot(slot, botId, true)
	slotBotIds[slot], slotUserIds[slot] = nil, nil
	if state.players and state.players[slot] then
		RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
		state.players[slot].isBot = false
	end
	clearSlotControl(slot)
	return true
end

local function reconcileBots()
	if not state.coreWorld or not state.players or not botBalancingEnabled then
		return false
	end
	local humans = { red = 0, blue = 0 }
	for slot, userId in pairs(slotUserIds) do
		if slotBotIds[slot] == nil and userId ~= nil then
			humans[slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue"] += 1
		end
	end
	local desired = { red = 0, blue = 0 }
	if humans.red > humans.blue then
		desired.blue = humans.red - humans.blue
	elseif humans.blue > humans.red then
		desired.red = humans.blue - humans.red
	end
	for _, team in ipairs({ "red", "blue" }) do
		if forcedFullTeams[team] then
			desired[team] = math.max(desired[team], StadiumProfile2D.PlayersPerTeam - humans[team])
		end
		desired[team] = math.clamp(desired[team], 0, StadiumProfile2D.PlayersPerTeam - humans[team])
	end
	local changed = false
	for _, team in ipairs({ "red", "blue" }) do
		local slots = {}
		for slot in pairs(slotBotIds) do
			if (slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue") == team then
				table.insert(slots, slot)
			end
		end
		table.sort(slots, function(a, b) return a > b end)
		while #slots > desired[team] do
			if removeBotSlot(table.remove(slots)) then changed = true end
		end
	end
	for _, team in ipairs({ "red", "blue" }) do
		local current = 0
		for slot in pairs(slotBotIds) do
			if (slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue") == team then current += 1 end
		end
		while current < desired[team] do
			local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
			local last = first + StadiumProfile2D.PlayersPerTeam - 1
			local freeSlot
			for slot = first, last do
				if slotUserIds[slot] == nil then freeSlot = slot break end
			end
			if not freeSlot or not addBotSlot(freeSlot) then break end
			current += 1
			changed = true
		end
	end
	if changed then
		publishRoster()
		publishTeamTheme()
		publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
	end
	return changed
end

local adminCommandTicks = {}

local function addBotsToTeam(team, requestedCount)
	if (team ~= "red" and team ~= "blue") or not state.coreWorld or not state.players then
		return 0
	end
	local count = math.clamp(math.floor(tonumber(requestedCount) or 0), 0, StadiumProfile2D.PlayersPerTeam)
	if count <= 0 then
		return 0
	end

	botBalancingEnabled = true
	local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
	local last = first + StadiumProfile2D.PlayersPerTeam - 1
	local added = 0
	for slot = first, last do
		if added >= count then
			break
		end
		if slotUserIds[slot] == nil and addBotSlot(slot) then
			added += 1
		end
	end

	if added > 0 then
		publishRoster()
		publishTeamTheme()
		publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
	end
	return added
end

local function fillTeamWithBots(team)
	if (team ~= "red" and team ~= "blue") or not state.coreWorld or not state.players then
		return 0
	end
	botBalancingEnabled = true
	forcedFullTeams[team] = true
	local first = team == "red" and 1 or StadiumProfile2D.PlayersPerTeam + 1
	local last = first + StadiumProfile2D.PlayersPerTeam - 1
	local occupied = 0
	for slot = first, last do
		if slotUserIds[slot] ~= nil then
			occupied += 1
		end
	end
	local added = 0
	for slot = first, last do
		if occupied >= StadiumProfile2D.PlayersPerTeam then
			break
		end
		if slotUserIds[slot] == nil and addBotSlot(slot) then
			occupied += 1
			added += 1
		end
	end
	if added > 0 then
		publishRoster()
		publishTeamTheme()
		publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
	end
	return added
end

local function removeAllBots()
	if not state.coreWorld or not state.players then
		return 0
	end

	botBalancingEnabled = false
	forcedFullTeams.red = false
	forcedFullTeams.blue = false

	local removed = 0
	for slot = 1, StadiumProfile2D.PlayerCount do
		if removeBotSlot(slot) then
			removed += 1
		end
	end

	if removed > 0 then
		publishRoster()
		publishTeamTheme()
		publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
	end
	return removed
end

local function handleAdminChatCommand(player, message)
	if not AdminCommandConfig.IsAuthorized(player.Name) then
		return
	end
	local parsed = AdminCommandConfig.Parse(message)
	if not parsed then
		return
	end
	-- Money grants use the existing wallet service and are also available while no match is active.
	if parsed.action ~= "grantMoney" and not state.coreWorld then
		return
	end

	local previous = adminCommandTicks[player.UserId]
	if previous and state.tick - previous < 15 then
		return
	end
	adminCommandTicks[player.UserId] = state.tick

	if parsed.action == "grantMoney" then
		local transactionId = string.format(
			"admin-grant:%s:%d:%s",
			serverSessionId,
			player.UserId,
			HttpService:GenerateGUID(false)
		)
		awardWallet(player.UserId, parsed.amount, transactionId)
		return
	end

	-- /nobot is independent of the admin's team slot.
	if parsed.action == "removeAll" then
		removeAllBots()
		return
	end

	local targetTeam = AdminCommandConfig.ResolveTargetTeam(
		parsed.team, playerUserSlots[player.UserId], StadiumProfile2D.PlayersPerTeam
	)
	if not targetTeam then
		return
	end

	if parsed.action == "fill" then
		fillTeamWithBots(targetTeam)
	elseif parsed.action == "add" then
		addBotsToTeam(targetTeam, parsed.count)
	end
end

local function onPlayerAdded(player)
	-- Wallet loading is already connected once near the top of this script.
	setController(player)
	player.Chatted:Connect(function(message)
		handleAdminChatCommand(player, message)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end
-- Frees the match slot a human holds (leaving the server or going back to the waiting room).
local function releaseMatchSlot(player)
	participants[player.UserId] = nil
	local slot = playerUserSlots[player.UserId]
	if slot then
		matchPerformance:UnregisterSlot(slot, player.UserId)
		network:release(slot)
		playerUserSlots[player.UserId] = nil
		slotUserIds[slot] = nil
		publishRoster()
		publishTeamTheme()
		currentInputs[slot] = { x = 0, y = 0, kick = false }
		lastCoreKickInputs[slot] = nil
		touchingCoreBall[slot] = nil
		if state.players and state.players[slot] then
			RosterAllocator.deactivate(state.players[slot], state.spawnPoints and state.spawnPoints[slot])
		end
	end
	return slot
end

-- Once the final result has been on screen for a moment, everybody goes back to the shared waiting
-- room. Nobody is placed in the next match automatically: they pick a team plate there if they want in.
local LOBBY_RETURN_TICKS = 360
local lobbyReturnAt, lobbyReturnResult = nil, nil
local function sendHumansToLobby(result)
	for userId, player in pairs(table.clone(participants)) do
		releaseMatchSlot(player)
		teamPreferences[userId] = nil
		if player.Parent then
			player:SetAttribute("SimpleSoccerInMatch", nil)
			controlRemote:FireClient(player, "matchLeft", {
				winner = result and result.winner or nil,
				draw = result and result.draw == true or false,
				red = result and result.red or nil,
				blue = result and result.blue or nil,
			})
		end
	end
	reconcileBots()
end

Players.PlayerRemoving:Connect(function(player)
    walletWaitingForId[player] = nil
    shopCooldowns[player] = nil
    local walletProfile = walletProfiles[player.UserId]
    if walletProfile and walletProfile.player == player then
        walletProfile.player = nil
    end
	controlRequests[player.UserId] = nil
	adminCommandTicks[player.UserId] = nil
	teamPreferences[player.UserId] = nil
	releaseMatchSlot(player)
	if player == controlledPlayer then
		controlledPlayer = nil
		for _, candidate in Players:GetPlayers() do
			if candidate ~= player then
				controlledPlayer = candidate
				break
			end
		end
		currentInput = { x = 0, y = 0, kick = false }
		if state.coreWorld then
			-- Removing the controller must not clear input owned by a different slot.
			currentInput = currentInputs[1] or currentInput
		else
			currentInputs[1] = currentInput
		end
		lastKick = false
		if state.players then
			local newSlot = controlledPlayer and playerUserSlots[controlledPlayer.UserId]
			if newSlot and state.players[newSlot] then
				state.players[newSlot].ownerUserId = controlledPlayer.UserId
			end
		elseif state.player then
			state.player.ownerUserId = controlledPlayer and controlledPlayer.UserId or nil
		end
	end
	reconcileBots()
end)

local function allocateInput(playerSlot, x, y, kick)
	if not finite(x) or not finite(y) then
		return nil
	end
	local magnitude = math.sqrt(x * x + y * y)
	if magnitude > 1 then
		x, y = x / magnitude, y / magnitude
	end
	local value = { x = x, y = y, kick = kick == true }
	local old = currentInputs[playerSlot] or { x = 0, y = 0, kick = false }
	if x ~= old.x or y ~= old.y or value.kick ~= old.kick then
		logEvent("input", { playerId = playerSlot, x = x, y = y, kick = value.kick })
	end
	currentInputs[playerSlot] = value
	return value
end
local function receiveInput(player, x, y, kick)
	local slot = playerUserSlots[player.UserId]
	if state.coreWorld then
		if slot then
			network:receive(slot, x, state.tick)
		end
		return
	end
	local slot = playerUserSlots[player.UserId]
	if not slot then
		return
	end
	if pairMode or crowdMode or legacyMode then
		if player ~= controlledPlayer then
			return
		end
		local value = allocateInput(1, x, y, kick)
		if value then
			currentInput = value
		end
		if value and x * x + y * y > 0.01 then
			local magnitude = math.sqrt(x * x + y * y)
			facingX, facingY = x / magnitude, y / magnitude
		end
		return
	end
	local value = allocateInput(slot, x, y, kick)
	if value and slot == 1 then
		currentInput = value
	end
end
inputRemote.OnServerEvent:Connect(receiveInput)
inputStream.OnServerEvent:Connect(receiveInput)

local function speed(d)
	return math.sqrt(d.vx * d.vx + d.vy * d.vy)
end
local function makeCoreState()
	local legacy = Physics2D.newState()
	local world = PhysicsCore2D.newWorld({
		tickRate = Physics2D.Config.tickRate,
		fieldHalfWidth = Physics2D.Config.fieldHalfWidth,
		fieldHalfHeight = Physics2D.Config.fieldHalfHeight,
		useBounds = false,
		solverMode = "classicDiscrete",
		-- Must match NetPrediction so the client forecasts the same chase the server simulates.
		breakawayAssist = StadiumProfile2D.BreakawayAssist,
	})
	-- Preserve stadium order: ball, static posts, then eight player discs.
	local ball = PhysicsCore2D.addDisc(world, {
		id = "ball",
		kind = "ball",
		x = 0,
		y = 0,
		radius = Physics2D.Config.ballRadius,
		invMass = Physics2D.Config.ballInvMass,
		damping = Physics2D.Config.ballDamping,
		traceMotion = true,
		bCoef = Physics2D.Config.ballBounce,
		kickable = true,
		collisionGroup = ClassicStadium2D.Groups.ball,
	})
	local stadiumGeometry = ClassicStadium2D.install(PhysicsCore2D, world)
	local spawnPoints = table.clone(StadiumProfile2D.SpawnPoints)
	local players = {}
	local playerCollisionMasks = {}
	for slot = 1, StadiumProfile2D.PlayerCount do
		local position = spawnPoints[slot]
		local disc = PhysicsCore2D.addDisc(world, {
			id = slot,
			kind = "player",
			team = slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue",
			x = position.x,
			y = position.y,
			radius = Physics2D.Config.playerRadius,
			invMass = Physics2D.Config.playerInvMass,
			damping = Physics2D.Config.playerDamping,
			kickDamping = Physics2D.Config.playerKickDamping,
			bCoef = Physics2D.Config.playerBounce,
			acceleration = Physics2D.Config.playerAcceleration,
			kickAcceleration = Physics2D.Config.playerKickAcceleration,
			kickStrength = Physics2D.Config.kickStrength,
			kickback = Physics2D.Config.kickback,
			kickRangeExtra = Physics2D.Config.kickRangeExtra,
			collisionGroup = slot <= StadiumProfile2D.PlayersPerTeam and ClassicStadium2D.Groups.red or ClassicStadium2D.Groups.blue,
			collisionMask = StadiumProfile2D.CollisionMasks.player,
            enabled = slotUserIds[slot] ~= nil,
		})
		disc.ownerUserId = slotUserIds[slot]
		disc.isBot = slotBotIds[slot] ~= nil
		players[slot] = disc
		playerCollisionMasks[slot] = disc.collisionMask
	end
	return {
		tick = 0,
		player = players[1],
		player2 = players[StadiumProfile2D.PlayersPerTeam + 1],
		players = players,
		ball = ball,
		score = legacy.score,
		coreWorld = world,
		stadiumGeometry = stadiumGeometry,
		spawnPoints = spawnPoints,
		playerCollisionMasks = playerCollisionMasks,
	}
end

local function newState(pairEnabled, crowdEnabled, legacyPhysicsEnabled, startWithKickoff)
	local useLegacy = pairEnabled == true or crowdEnabled == true or legacyPhysicsEnabled == true
	local new = useLegacy and Physics2D.newState() or makeCoreState()
	if not new.coreWorld then
		new.player.ownerUserId = controlledPlayer and controlledPlayer.UserId or nil
	end
	pairMode = pairEnabled == true
	crowdMode = crowdEnabled == true
	legacyMode = legacyPhysicsEnabled == true
	state = new
	matchPerformance:Reset(buildPerformanceRoster())
	matchId += 1
	-- Control request timestamps use match ticks, which start over here.
	table.clear(controlRequests)
	localMatch = new.coreWorld and LocalMatch2D.attach(new, {
		startWithKickoff = startWithKickoff == true,
		endRules = MatchRules2D.endConfig,
	}) or nil
	matchState = localMatch and localMatch.match or MatchRules2D.newMatch()
	-- Keep lobby membership mutually exclusive with the active match, except during intermission.
	for _, participant in pairs(participants) do
		participant:SetAttribute("SimpleSoccerInMatch", matchState.phase ~= "finished")
	end
	matchAudioEvents = localMatch
		and MatchAudioEvents.new(StadiumProfile2D, { ballSoundGate = BallSoundGate })
		or nil
	network:epoch(matchId, localMatch and localMatch.round or 0)
	lastAppliedMasks = {}
	currentInputs = {}
	for slot = 1, StadiumProfile2D.PlayerCount do
		currentInputs[slot] = { x = 0, y = 0, kick = false }
	end
	currentInput = currentInputs[1]
	lastCoreKickInputs = {}
	touchingCoreBall = {}
	lastKick = false
	facingX, facingY = 1, 0
	accumulator = 0
	speedRunRemaining = 0
	clearMetrics()
	touchingCrowdPairs = {}
	botController:Reset()
	for slot, botId in pairs(slotBotIds) do
		if state.players and state.players[slot] then
			botController:AddBot(slot, slot <= StadiumProfile2D.PlayersPerTeam and "red" or "blue", botId)
		end
	end
	return new
end
newState(false, false, false, true)
commandRemote.OnServerEvent:Connect(function(player, command)
	if not debugEnabled or player ~= controlledPlayer then
		return
	end
	if command == "reset" then
		newState(false, false, false, true)
		logEvent("scenarioReset", { scenario = "default" })
	elseif command == "setupKick" then
		local new = newState(false)
		new.player.x = -27
		logEvent("scenarioReset", { scenario = "kickFromRest", separation = 27 })
	elseif command == "setupWall" then
		local new = newState(false)
		new.ball.x = 0
		new.ball.y = 156
		new.ball.vy = 5
		logEvent("scenarioReset", { scenario = "ballWallBounce", ballY = new.ball.y, ballVy = new.ball.vy })
	elseif command == "setupGoalTest" then
		local new = newState(false)
		new.ball.x = 340
		new.ball.y = 0
		new.ball.vx = 12
		logEvent(
			"scenarioReset",
			{ scenario = "goalCrossing", ballX = new.ball.x, ballY = new.ball.y, ballVx = new.ball.vx }
		)
	elseif command == "setupSpeedRun" then
		local new = newState(false)
		new.player.x = -200
		new.player.y = 100
		currentInput = { x = 1, y = 0, kick = false }
		currentInputs[1] = currentInput
		speedRunRemaining = 120
		logEvent(
			"scenarioReset",
			{ scenario = "freeAccelerationRun", playerX = -200, playerY = 100, inputX = 1, inputY = 0 }
		)
	elseif command == "setupBallFastCrossing" then
		local new = newState(false, false, true)
		new.player.x = -40
		new.player.vx = 100
		new.ball.x = 0
		new.ball.y = 0
		logEvent("scenarioReset", { scenario = "fastPlayerBallCrossing", playerX = -40, playerVx = 100, ballX = 0 })
	elseif command == "setupBallFastDiagonal" then
		local new = newState(false, false, true)
		new.player.x = -40
		new.player.y = -40
		new.player.vx = 100
		new.player.vy = 100
		new.ball.x = 0
		new.ball.y = 0
		logEvent("scenarioReset", {
			scenario = "fastDiagonalPlayerBallCrossing",
			playerX = -40,
			playerY = -40,
			playerVx = 100,
			playerVy = 100,
			ballX = 0,
			ballY = 0,
		})
	elseif command == "setupMultiWall" then
		local new = newState(false, false, true)
		new.player.y = 100
		new.ball.x = 0
		new.ball.y = 0
		new.ball.vx = 3000
		logEvent("scenarioReset", { scenario = "multiWallBouncesInTick", ballX = 0, ballVx = 3000 })
	elseif command == "setupPairHeadOn" then
		local new = newState(true)
		new.player.x = -40
		new.player.vx = 2
		new.player2.x = 40
		new.player2.vx = -2
		logEvent("scenarioReset", { scenario = "playerHeadOn", p1x = -40, p1vx = 2, p2x = 40, p2vx = -2 })
	elseif command == "setupPairFastCrossing" then
		local new = newState(true)
		new.player.x = -40
		new.player.vx = 80
		new.player2.x = 40
		new.player2.vx = -80
		logEvent("scenarioReset", { scenario = "fastPairCrossing", p1x = -40, p1vx = 80, p2x = 40, p2vx = -80 })
	elseif command == "setupPairOblique" then
		local new = newState(true)
		new.player.x = -40
		new.player.y = -10
		new.player.vx = 2
		new.player2.x = 0
		new.player2.y = 15
		new.player2.vy = -0.8
		logEvent(
			"scenarioReset",
			{ scenario = "playerOblique", p1x = -40, p1y = -10, p1vx = 2, p2x = 0, p2y = 15, p2vy = -0.8 }
		)
	elseif command == "setupPairOverlap" then
		local new = newState(true)
		new.player.x = 0
		new.player.y = 0
		new.player2.x = 0
		new.player2.y = 0
		logEvent("scenarioReset", { scenario = "playerCoincidentCenters" })
	elseif command == "setupCrowdOverlap" then
		local new = newState(false, true)
		new.player.x = -14
		new.player2.x = 14
		new.ball.x = 0
		new.ball.y = 0
		logEvent("scenarioReset", { scenario = "threeDiscOverlap", p1x = -14, p2x = 14, ballX = 0 })
	elseif command == "setupCrowdApproach" then
		local new = newState(false, true)
		new.player.x = -32
		new.player.vx = 2
		new.player2.x = 32
		new.player2.vx = -2
		new.ball.x = 0
		new.ball.y = 0
		logEvent(
			"scenarioReset",
			{ scenario = "twoPlayersApproachBall", p1x = -32, p1vx = 2, p2x = 32, p2vx = -2, ballX = 0 }
		)
	elseif command == "runRegressionSuite" then
		local report = LabRegression.Run(Physics2D)
		metrics.regressionRan = true
		metrics.regressionPassed = report.passed
		metrics.regressionFailed = report.failed
		metrics.regressionTotal = report.total
		logEvent(
			"regressionSuiteCompleted",
			{ passed = report.passed, failed = report.failed, total = report.total, allPassed = report.allPassed }
		)
	elseif command == "toggleRecording" then
		recording = not recording
		logEvent("recordingChanged", { recording = recording })
	end
end)

local function snapshot()
	local p, p2, b = state.player, state.player2, state.ball
	local dx, dy = p.x - b.x, p.y - b.y
	local p2dx, p2dy = p.x - p2.x, p.y - p2.y
	local p2bdx, p2bdy = p2.x - b.x, p2.y - b.y
	local playerSnapshots = {}
	local redCount, blueCount, occupiedCount = 0, 0, 0
	if state.players then
		for slot, disc in ipairs(state.players) do
			if disc.ownerUserId ~= nil then
                occupiedCount += 1
                if disc.team == "red" then
                    redCount += 1
                elseif disc.team == "blue" then
                    blueCount += 1
                end
            end
			table.insert(playerSnapshots, {
				playerId = slot,
				team = disc.team,
				ownerUserId = disc.ownerUserId,
				isBot = slotBotIds[slot] ~= nil,
				x = disc.x,
				y = disc.y,
				vx = disc.vx,
				vy = disc.vy,
				speed = speed(disc),
				radius = disc.radius,
				collisionGroup = disc.collisionGroup,
				collisionMask = disc.collisionMask,
				ack = network.queues[slot] and network.queues[slot].ack or 0,
				kickHeld = disc.kickHeld,
				kickArmed = disc.kickArmed,
				kickCooldown = disc.kickCooldown,
				needsKickRelease = localMatch and localMatch.needsKickRelease[slot] or false,
				inputMask = lastAppliedMasks[slot] or 0,
			})
		end
	end
	return {
		tick = state.tick,
		gameTime = state.tick / Physics2D.Config.tickRate,
		matchId = matchId,
		round = localMatch and localMatch.round or 0,
		elapsedMatchTicks = localMatch and localMatch.elapsedTicks or 0,
		winner = matchState.winner,
		matchPhase = matchState.phase,
		pauseTicksRemaining = matchState.remainingTicks,
		kickoffTeam = matchState.kickoffTeam,
		lastGoal = matchState.lastGoal,
		lastTouch = matchState.lastTouch,
		player = { x = p.x, y = p.y, vx = p.vx, vy = p.vy, speed = speed(p), radius = p.radius },
		player2 = { x = p2.x, y = p2.y, vx = p2.vx, vy = p2.vy, speed = speed(p2), radius = p2.radius },
		players = playerSnapshots,
		playerCount = StadiumProfile2D.PlayerCount,
        occupiedPlayerCount = occupiedCount,
		redCount = redCount,
		blueCount = blueCount,
		ball = {
			x = b.x,
			y = b.y,
			vx = b.vx,
			vy = b.vy,
			speed = speed(b),
			radius = b.radius,
			collisionGroup = b.collisionGroup,
			collisionMask = b.collisionMask,
		},
		score = { red = state.score.red, blue = state.score.blue },
		ownerUserId = p.ownerUserId,
		physicsDiscCount = state.coreWorld and #state.coreWorld.discs or 0,
		input = { x = currentInput.x, y = currentInput.y, kick = currentInput.kick },
		separation = math.sqrt(dx * dx + dy * dy),
		playerSeparation = math.sqrt(p2dx * p2dx + p2dy * p2dy),
		player2BallSeparation = math.sqrt(p2bdx * p2bdx + p2bdy * p2bdy),
		touchingBall = not pairMode and math.sqrt(dx * dx + dy * dy) <= p.radius + b.radius + 0.02,
		touchingPlayer2Ball = crowdMode and math.sqrt(p2bdx * p2bdx + p2bdy * p2bdy) <= p2.radius + b.radius + 0.02,
		touchingPlayers = math.sqrt(p2dx * p2dx + p2dy * p2dy) <= p.radius + p2.radius + 0.02,
		pairMode = pairMode,
		crowdMode = crowdMode,
		coreMode = state.coreWorld ~= nil,
		legacyMode = legacyMode,
		ballActive = not pairMode,
		metrics = debugEnabled and table.clone(metrics) or nil,
		networkStats = debugEnabled and table.clone(network.stats) or nil,
		debugEnabled = debugEnabled,
		profileId = state.stadiumGeometry and state.stadiumGeometry.profileId or "legacy",
		recording = recording,
		historySamples = historyCount,
	}
end
controlRemote.OnServerEvent:Connect(function(player, kind, nonce, preference)
	local previous = controlRequests[player.UserId] or -100
	if state.tick - previous < 15 then
		if kind == "join" then
			controlRemote:FireClient(player, "busy")
		end
		return
	end
	if kind == "join" then
		-- Studio can briefly expose UserId 0 before assigning its synthetic negative ID.
		if type(player.UserId) ~= "number" or player.UserId == 0 or player.UserId % 1 ~= 0 then
			controlRemote:FireClient(player, "busy")
			return
		end
		-- The second argument is the side picked in the menu; anything else is rejected.
		if (nonce ~= nil and nonce ~= "red" and nonce ~= "blue")
			or (preference ~= "redBlue" and preference ~= "blackWhite" and preference ~= "both")
		then
			controlRemote:FireClient(player, "invalid")
			return
		end
		teamPreferences[player.UserId] = preference
		-- Protect the network callback from an allocator/runtime exception. If the
		-- slot was reserved before the exception, recover that authoritative slot.
		local allocationOk, slot = pcall(assignMatchSlot, player, nonce)
		if not allocationOk then
			warn("Simple Soccer join allocation failed for " .. tostring(player.UserId) .. ": " .. tostring(slot))
			slot = playerUserSlots[player.UserId]
			if not slot then
				teamPreferences[player.UserId] = nil
				controlRemote:FireClient(player, "busy")
				return
			end
		end
		if not slot then
			teamPreferences[player.UserId] = nil
			controlRemote:FireClient(player, "full")
			return
		end
		controlRequests[player.UserId] = state.tick

		-- Acknowledge immediately after the roster slot is authoritative. Do not let
		-- optional roster/theme/performance broadcasts turn a successful join into a
		-- client-side timeout.
		controlRemote:FireClient(player, "joined", slot)

		local snapshotOk, s = pcall(snapshot)
		if snapshotOk then
			s.resync = true
			local sent, sendFailure = pcall(function()
				snapshotRemote:FireClient(player, s)
			end)
			if not sent then
				warn("Simple Soccer join snapshot failed for " .. tostring(player.UserId) .. ": " .. tostring(sendFailure))
			end
		else
			warn("Simple Soccer join snapshot build failed for " .. tostring(player.UserId) .. ": " .. tostring(s))
		end

		local syncOk, syncFailure = pcall(function()
			reconcileBots()
			publishTeamTheme()
			publishStadiumEvent("performanceSync", matchPerformance:Snapshot(), state.tick)
			sendStadiumSync(player)
		end)
		if not syncOk then
			warn("Simple Soccer post-join sync failed for " .. tostring(player.UserId) .. ": " .. tostring(syncFailure))
		end
	elseif kind == "ready" then
		local slot = playerUserSlots[player.UserId]
		if not slot then
			return
		end
		controlRequests[player.UserId] = state.tick
		if network.queues[slot] then
			network.queues[slot].pending = {}
		end
		local s = snapshot()
		s.resync = true
		snapshotRemote:FireClient(player, s)
		sendStadiumSync(player)
	elseif kind == "ping" and type(nonce) == "number" and nonce % 1 == 0 and nonce >= 0 and nonce < 4294967296 then
		controlRequests[player.UserId] = state.tick
		controlRemote:FireClient(player, "pong", nonce, state.tick)
	end
end)
debugState.OnInvoke = function(request)
	local current = snapshot()
	if request == "regression" then
		return LabRegression.Run(Physics2D)
	end
	if request == "summary" then
		return {
			current = current,
			metrics = table.clone(metrics),
			eventCount = #events,
			historyCount = historyCount,
			recording = recording,
		}
	end
	local chronological = {}
	local limit = type(request) == "table" and math.clamp(request.limit or 600, 1, 1200) or 600
	local hasAfterTick = type(request) == "table" and type(request.afterTick) == "number"
	local afterTick = hasAfterTick and request.afterTick or -1
	local first = historyCount < historyCapacity and 1 or historyWrite
	local skip = hasAfterTick and 0 or math.max(0, historyCount - limit)
	for i = skip + 1, historyCount do
		local index = ((first + i - 2) % historyCapacity) + 1
		local sample = historyBuffer[index]
		if sample and sample.tick > afterTick then
			table.insert(chronological, table.clone(sample))
			if #chronological >= limit then
				break
			end
		end
	end
	local eventCopies = {}
	for _, event in events do
		table.insert(eventCopies, table.clone(event))
	end
	return {
		current = current,
		metrics = table.clone(metrics),
		events = eventCopies,
		history = chronological,
		recording = recording,
	}
end

-- Stadium sounds come only from interactions the authoritative simulation confirmed.
local function publishAll(audioEvents)
	for _, audioEvent in ipairs(audioEvents) do
		if debugEnabled then
			logEvent(audioEvent.kind, table.clone(audioEvent), audioEvent.tick)
		end
		publishStadiumEvent(audioEvent.kind, audioEvent, audioEvent.tick)
	end
end
local function awardMatchMoney(result)
    local transactionId = string.format(
        "%s:%d:%d",
        serverSessionId,
        matchId,
        result.round or (localMatch and localMatch.round or 0)
    )
    if paidMatchTransactions[transactionId] then
        return
    end
    paidMatchTransactions[transactionId] = true

    local standings = matchPerformance:Snapshot().players
    local topRecord = standings[1]
    local mvpUserId = topRecord and not topRecord.isBot and topRecord.userId or nil
    for _, record in ipairs(standings) do
        if not record.isBot and type(record.userId) == "number" then
            local reward = MatchPerformance.CalculateMoney(record, {
                won = matchState.winner ~= nil and record.team == matchState.winner,
                isMvp = record.userId == mvpUserId,
            })
            awardWallet(record.userId, reward, transactionId)
        end
    end
end

local function publishMatchAudio(result)
	for _, ruleEvent in ipairs(result.ruleEvents or {}) do
		if ruleEvent.kind == "matchStarted" then
			matchPerformance:Reset(buildPerformanceRoster())
			publishStadiumEvent("performanceReset", matchPerformance:Snapshot(), ruleEvent.tick)
		end
	end
	for _, award in ipairs(matchPerformance:Observe(result, state)) do
		publishStadiumEvent("performanceAward", award, award.tick)
	end
	local ball = state.ball
	for _, event in ipairs(result.physicsEvents) do
		if event.kind == "kick" and event.targetId == "ball" then
			local shooter = state.players[event.playerId]
			publishAll(matchAudioEvents:ObserveBallKick(ball, shooter, state.tick))
			publishAll(matchAudioEvents:ObserveKick(ball, shooter, state.tick))
		elseif event.kind == "discContact" then
			local playerId
			if event.discA == "ball" and type(event.discB) == "number" then
				playerId = event.discB
			elseif event.discB == "ball" and type(event.discA) == "number" then
				playerId = event.discA
			end
			if playerId then
				publishAll(matchAudioEvents:ObserveBallContact(ball, state.players[playerId], event, state.tick))
			end
		end
	end
    local matchFinished = false
	for _, event in ipairs(result.ruleEvents) do
		if debugEnabled then
			logEvent(event.kind, table.clone(event), event.tick)
		end
        if event.kind == "matchFinished" then
            matchFinished = true
        end
		if SOUND_RULE_EVENTS[event.kind] then
			publishStadiumEvent(event.kind, event, event.tick)
		end
	end
    if matchFinished then
        awardMatchMoney(result)
    end
	publishAll(matchAudioEvents:Step(ball, result.phase, state.tick))
end

-- Laboratory counters and event log for the 4v4 core. Never runs on a normal server.
local function recordCoreDiagnostics(result)
	local p, b = state.player, state.ball
	local coreInputs, kickAttempts = result.inputs, {}
	for slot = 1, StadiumProfile2D.PlayerCount do
		local input = coreInputs[slot] or {}
		if input.kick and not lastCoreKickInputs[slot] then
			table.insert(kickAttempts, slot)
		end
		lastCoreKickInputs[slot] = input.kick == true
	end
	local coreEvents, coreSubsteps = result.physicsEvents, result.substeps
	local stepInfo = {
		substeps = coreSubsteps,
		ballWallBounces = 0,
		playerWallBounces = 0,
		playerBallContacts = 0,
		lastPlayerBallContact = nil,
	}
	local acceptedKicks, currentTouches, contactsByPlayer = {}, {}, {}
	for _, event in ipairs(coreEvents) do
		if event.kind == "kick" then
			acceptedKicks[event.playerId] = true
			metrics.successfulKicks += 1
			metrics.lastKickSuccessTick = state.tick
			logEvent("kickApplied", {
				playerId = event.playerId,
				targetId = event.targetId,
				normalX = event.normalX,
				normalY = event.normalY,
			}, state.tick)
		elseif event.kind == "boundaryContact" then
			local count = event.count or 1
			if event.discId == "ball" then
				stepInfo.ballWallBounces += count
			elseif type(event.discId) == "number" then
				stepInfo.playerWallBounces += count
			end
		elseif
			event.kind == "planeContact"
			or event.kind == "segmentContact"
			or event.kind == "vertexContact"
		then
			if event.discId == "ball" then
				stepInfo.ballWallBounces += 1
			elseif type(event.discId) == "number" then
				stepInfo.playerWallBounces += 1
			end
		elseif event.kind == "discContact" then
			local playerId
			if event.discA == "ball" and type(event.discB) == "number" then
				playerId = event.discB
			elseif event.discB == "ball" and type(event.discA) == "number" then
				playerId = event.discA
			end
			if playerId then
				stepInfo.playerBallContacts += 1
				local nx, ny = event.normalX, event.normalY
				if event.discA == "ball" then
					nx, ny = -nx, -ny
				end
				local contact = {
					playerId = playerId,
					normalX = nx,
					normalY = ny,
					penetration = event.penetration,
					normalSpeedBefore = event.normalSpeedBefore,
					impulse = event.impulse,
				}
				stepInfo.lastPlayerBallContact = contact
				contactsByPlayer[playerId] = contact
				currentTouches[playerId] = true
			elseif type(event.discA) == "number" and type(event.discB) == "number" then
				metrics.playerContacts += 1
				metrics.lastPlayerContactTick = state.tick
				metrics.maxPlayerPenetration = math.max(metrics.maxPlayerPenetration, event.penetration or 0)
				metrics.lastPlayerImpulse = event.impulse or 0
				logEvent("playerPlayerContact", {
					playerA = event.discA,
					playerB = event.discB,
					normalX = event.normalX,
					normalY = event.normalY,
					penetration = event.penetration,
					normalSpeedBefore = event.normalSpeedBefore,
					impulse = event.impulse,
				}, state.tick)
			end
		end
	end
	metrics.kickAttempts += #kickAttempts
	for _, slot in ipairs(kickAttempts) do
		local accepted = acceptedKicks[slot] == true
		local actor = state.players[slot]
		local separation = math.sqrt((actor.x - b.x) ^ 2 + (actor.y - b.y) ^ 2)
		logEvent("kickAttempt", {
			playerId = slot,
			accepted = accepted,
			separation = separation,
			playerX = actor.x,
			playerY = actor.y,
			ballX = b.x,
			ballY = b.y,
		}, state.tick)
	end
	for slot, actor in ipairs(state.players) do
		local dx, dy = actor.x - b.x, actor.y - b.y
		local touching = math.sqrt(dx * dx + dy * dy) <= actor.radius + b.radius + 0.02
		if currentTouches[slot] and not touchingCoreBall[slot] then
			metrics.ballContacts += 1
			local contact = contactsByPlayer[slot] or {}
			logEvent("playerBallContact", {
				playerId = slot,
				separation = actor.radius + b.radius - (contact.penetration or 0),
				normalX = contact.normalX,
				normalY = contact.normalY,
				normalSpeedBefore = contact.normalSpeedBefore,
				impulse = contact.impulse,
				playerX = actor.x,
				playerY = actor.y,
				ballX = b.x,
				ballY = b.y,
			}, state.tick)
		end
		touchingCoreBall[slot] = touching
	end
	if result.roundChanged or result.phase == "goalPause" then
		touchingCoreBall = {}
		touchingBall = false
		lastCoreKickInputs = {}
	end
	metrics.lastCollisionSubsteps = stepInfo.substeps
	metrics.maxCollisionSubsteps = math.max(metrics.maxCollisionSubsteps, stepInfo.substeps)
	if stepInfo.ballWallBounces > 0 then
		metrics.ballWallBounces += stepInfo.ballWallBounces
		logEvent("ballBoundaryBounce", {
			count = stepInfo.ballWallBounces,
			x = b.x,
			y = b.y,
			vx = b.vx,
			vy = b.vy,
			substeps = stepInfo.substeps,
		}, state.tick)
	end
	if stepInfo.playerWallBounces > 0 then
		metrics.playerWallBounces += stepInfo.playerWallBounces
		logEvent("playerBoundaryBounce", {
			count = stepInfo.playerWallBounces,
			x = p.x,
			y = p.y,
			vx = p.vx,
			vy = p.vy,
			substeps = stepInfo.substeps,
		}, state.tick)
	end
	local separation = math.sqrt((p.x - b.x) ^ 2 + (p.y - b.y) ^ 2)
	touchingBall = separation <= p.radius + b.radius + 0.02
	return stepInfo
end

-- With nobody on the pitch the match is rewound once and then left alone.
local idle = true
RunService.Heartbeat:Connect(function(dt)
	if not debugEnabled and next(participants) == nil then
		if not idle then
			idle = true
			newState(false, false, false, true)
		end
		accumulator = 0
		return
	end
	idle = false
	local publishState
	accumulator += dt
	local iterations = 0
	while accumulator >= stepDt and iterations < 8 do
		local p, p2, b = state.player, state.player2, state.ball
		local pairResolution = nil
		local crowdResiduals = nil
		local physicsStepInfo = nil

		if pairMode then
			local _, resolution = Physics2D.stepPlayerPair(state)
			pairResolution = resolution
			local separation = math.sqrt((p.x - p2.x) ^ 2 + (p.y - p2.y) ^ 2)
			local nowTouching = separation <= p.radius + p2.radius + 0.02
			if resolution then
				metrics.maxPlayerPenetration = math.max(metrics.maxPlayerPenetration, resolution.penetration)
				metrics.maxPlayerCorrection =
					math.max(metrics.maxPlayerCorrection, resolution.correctionA + resolution.correctionB)
				if resolution and not touchingPlayers and (nowTouching or resolution.swept == true) then
					metrics.playerContacts += 1
					metrics.lastPlayerContactTick = state.tick
					metrics.lastPlayerImpulse = resolution.impulse
					logEvent("playerPlayerContact", {
						separation = resolution.swept and (p.radius + p2.radius - resolution.penetration) or separation,
						postStepSeparation = separation,
						penetration = resolution.penetration,
						correctionA = resolution.correctionA,
						correctionB = resolution.correctionB,
						normalX = resolution.normalX,
						normalY = resolution.normalY,
						normalSpeedBefore = resolution.normalSpeedBefore,
						impulse = resolution.impulse,
						swept = resolution.swept == true,
						impactFraction = resolution.impactFraction,
						p1x = p.x,
						p1y = p.y,
						p1vx = p.vx,
						p1vy = p.vy,
						p2x = p2.x,
						p2y = p2.y,
						p2vx = p2.vx,
						p2vy = p2.vy,
					}, state.tick)
				end
			end
			touchingPlayers = nowTouching
		elseif crowdMode then
			local _, impacts, residuals, maxResidual, iterationsUsed =
				Physics2D.stepThreeBody(state, Physics2D.Config.collisionIterations)
			crowdResiduals = residuals
			metrics.crowdLastSolverIterations = iterationsUsed
			metrics.crowdMaxSolverIterations = math.max(metrics.crowdMaxSolverIterations, iterationsUsed)
			local pairDefinitions = {
				{ key = "player1-player2", a = p, b = p2, metric = "crowdContactsP1P2" },
				{ key = "player1-ball", a = p, b = b, metric = "crowdContactsP1Ball" },
				{ key = "player2-ball", a = p2, b = b, metric = "crowdContactsP2Ball" },
			}
			for _, definition in pairDefinitions do
				local dx, dy = definition.a.x - definition.b.x, definition.a.y - definition.b.y
				local separation = math.sqrt(dx * dx + dy * dy)
				local isTouching = separation <= definition.a.radius + definition.b.radius + 0.02
				local impact = impacts[definition.key]
				if impact then
					metrics.crowdPeakPenetration = math.max(metrics.crowdPeakPenetration, impact.maxPenetration)
				end
				if isTouching and not touchingCrowdPairs[definition.key] then
					metrics.crowdContacts += 1
					metrics[definition.metric] += 1
					logEvent("threeDiscContact", {
						pair = definition.key,
						separation = separation,
						penetration = impact and impact.maxPenetration or 0,
						correctionA = impact and impact.correctionA or 0,
						correctionB = impact and impact.correctionB or 0,
						normalX = impact and impact.normalX or 0,
						normalY = impact and impact.normalY or 0,
						normalSpeedBefore = impact and impact.normalSpeedBefore or 0,
						impulseTotal = impact and impact.impulseTotal or 0,
						peakImpulseIncrement = impact and impact.peakImpulseIncrement or 0,
						lastImpulse = impact and impact.lastImpulse or 0,
						resolutionCount = impact and impact.resolutionCount or 0,
						residualPenetration = residuals[definition.key] or 0,
						p1x = p.x,
						p1y = p.y,
						p1vx = p.vx,
						p1vy = p.vy,
						p2x = p2.x,
						p2y = p2.y,
						p2vx = p2.vx,
						p2vy = p2.vy,
						ballX = b.x,
						ballY = b.y,
						ballVx = b.vx,
						ballVy = b.vy,
					}, state.tick)
				end
				touchingCrowdPairs[definition.key] = isTouching
			end
			metrics.crowdLastResidualPenetration = maxResidual
			metrics.crowdWorstResidualPenetration = math.max(metrics.crowdWorstResidualPenetration, maxResidual)
			touchingPlayers = touchingCrowdPairs["player1-player2"] == true
		elseif state.coreWorld then
			network:epoch(matchId, localMatch.round, state.tick)
			currentInputs = network:consume(state.tick + 1)
			local botInputs = botController:Step(state, state.tick + 1, localMatch.match)
			for slot, input in pairs(botInputs) do currentInputs[slot] = input end
			if speedRunRemaining > 0 then
				currentInputs[1] = { x = 1, y = 0, kick = false }
			end
			currentInput = currentInputs[1]
			local wasIntermission = matchState.phase == "finished"
			local result = localMatch:step(currentInputs)
			local isIntermission = result.phase == "finished"
			if wasIntermission ~= isIntermission then
				for _, participant in pairs(participants) do
					participant:SetAttribute("SimpleSoccerInMatch", not isIntermission)
				end
			end
			for slot, input in pairs(result.inputs) do
				lastAppliedMasks[slot] = NetCodec.mask(input.x, input.y, input.kick)
			end
			network:epoch(matchId, localMatch.round, state.tick)
			publishMatchAudio(result)
			local restarted = false
			for _, ruleEvent in ipairs(result.ruleEvents or {}) do
				if ruleEvent.kind == "matchFinished" then
					lobbyReturnAt = state.tick + LOBBY_RETURN_TICKS
					lobbyReturnResult = {
						winner = ruleEvent.winner,
						draw = ruleEvent.draw,
						red = state.score.red,
						blue = state.score.blue,
					}
				elseif ruleEvent.kind == "matchStarted" then
					restarted = true
				end
			end
			if lobbyReturnAt and (state.tick >= lobbyReturnAt or restarted) then
				lobbyReturnAt = nil
				sendHumansToLobby(lobbyReturnResult)
			end
			if debugEnabled then
				physicsStepInfo = recordCoreDiagnostics(result)
			end
			if speedRunRemaining > 0 then
				speedRunRemaining -= 1
				if speedRunRemaining == 0 then
					currentInput = { x = 0, y = 0, kick = false }
					currentInputs[1] = currentInput
					logEvent(
						"speedRunFinished",
						{ ticks = 120, playerX = p.x, playerVx = p.vx, playerSpeed = speed(p) },
						state.tick
					)
				end
			end
		else
			if currentInput.kick and not lastKick then
				metrics.kickAttempts += 1
				local dx, dy = b.x - p.x, b.y - p.y
				local separation = math.sqrt(dx * dx + dy * dy)
				local accepted = Physics2D.tryKick(state, facingX, facingY)
				if accepted then
					metrics.successfulKicks += 1
					metrics.lastKickSuccessTick = state.tick + 1
				end
				logEvent("kickAttempt", {
					accepted = accepted,
					separation = separation,
					playerX = p.x,
					playerY = p.y,
					ballX = b.x,
					ballY = b.y,
				})
			end
			lastKick = currentInput.kick
			local _, stepInfo = Physics2D.step(state, currentInput)
			physicsStepInfo = stepInfo
			if speedRunRemaining > 0 then
				speedRunRemaining -= 1
				if speedRunRemaining == 0 then
					currentInput = { x = 0, y = 0, kick = false }
					currentInputs[1] = currentInput
					logEvent(
						"speedRunFinished",
						{ ticks = 120, playerX = p.x, playerVx = p.vx, playerSpeed = speed(p) },
						state.tick
					)
				end
			end
			metrics.lastCollisionSubsteps = stepInfo.substeps
			metrics.maxCollisionSubsteps = math.max(metrics.maxCollisionSubsteps, stepInfo.substeps)
			if stepInfo.ballWallBounces > 0 then
				metrics.ballWallBounces += stepInfo.ballWallBounces
				logEvent("ballBoundaryBounce", {
					count = stepInfo.ballWallBounces,
					x = b.x,
					y = b.y,
					vx = b.vx,
					vy = b.vy,
					substeps = stepInfo.substeps,
				}, state.tick)
			end
			if stepInfo.playerWallBounces > 0 then
				metrics.playerWallBounces += stepInfo.playerWallBounces
				logEvent("playerBoundaryBounce", {
					count = stepInfo.playerWallBounces,
					x = p.x,
					y = p.y,
					vx = p.vx,
					vy = p.vy,
					substeps = stepInfo.substeps,
				}, state.tick)
			end
			local separation = math.sqrt((p.x - b.x) ^ 2 + (p.y - b.y) ^ 2)
			local nowTouching = separation <= p.radius + b.radius + 0.02
			if stepInfo.playerBallContacts > 0 and not touchingBall then
				metrics.ballContacts += 1
				local contact = stepInfo.lastPlayerBallContact or {}
				logEvent("playerBallContact", {
					separation = p.radius + b.radius - (contact.penetration or 0),
					postStepSeparation = separation,
					contactsThisTick = stepInfo.playerBallContacts,
					substep = contact.substep,
					substeps = stepInfo.substeps,
					normalX = contact.normalX,
					normalY = contact.normalY,
					normalSpeedBefore = contact.normalSpeedBefore,
					impulse = contact.impulse,
					penetration = contact.penetration,
					playerX = p.x,
					playerY = p.y,
					ballX = b.x,
					ballY = b.y,
				}, state.tick)
			end
			touchingBall = nowTouching
		end

		accumulator -= stepDt
		iterations += 1
		local current = recording and snapshot() or nil
		publishState = current
		if recording then
			historyBuffer[historyWrite] = {
				tick = current.tick,
				gameTime = current.gameTime,
				pairMode = pairMode,
				crowdMode = crowdMode,
				inputX = current.input.x,
				inputY = current.input.y,
				kick = current.input.kick,
				playerX = p.x,
				playerY = p.y,
				playerVx = p.vx,
				playerVy = p.vy,
				playerSpeed = current.player.speed,
				player2X = p2.x,
				player2Y = p2.y,
				player2Vx = p2.vx,
				player2Vy = p2.vy,
				player2Speed = current.player2.speed,
				players = current.players,
				ballX = b.x,
				ballY = b.y,
				ballVx = b.vx,
				ballVy = b.vy,
				ballSpeed = current.ball.speed,
				separation = current.separation,
				playerSeparation = current.playerSeparation,
				player2BallSeparation = current.player2BallSeparation,
				pairPenetration = pairResolution and pairResolution.penetration or 0,
				crowdContacts = metrics.crowdContacts,
				crowdResidual = metrics.crowdLastResidualPenetration,
				solverIterations = metrics.crowdLastSolverIterations,
				physicsSubsteps = physicsStepInfo and physicsStepInfo.substeps or 0,
				residualP1P2 = crowdResiduals and crowdResiduals["player1-player2"] or 0,
				residualP1Ball = crowdResiduals and crowdResiduals["player1-ball"] or 0,
				residualP2Ball = crowdResiduals and crowdResiduals["player2-ball"] or 0,
				pairNormalX = pairResolution and pairResolution.normalX or 0,
				pairNormalY = pairResolution and pairResolution.normalY or 0,
				pairImpulse = pairResolution and pairResolution.impulse or 0,
				touchingBall = current.touchingBall,
				touchingPlayers = current.touchingPlayers,
			}
			historyWrite = (historyWrite % historyCapacity) + 1
			historyCount = math.min(historyCapacity, historyCount + 1)
		end
	end
	-- Eight ticks is the catch-up budget. If the server is still behind after using it
	-- (overload or a long stall), drop the backlog instead of carrying it forever.
	if iterations >= 8 and accumulator >= stepDt then
		accumulator = 0
	end
	-- The 4v4 stream runs at 30 Hz: build the (comparatively heavy) snapshot only when it is due.
	if iterations > 0 and (not state.coreWorld or state.tick - network.lastStateTick >= 2) then
		local current = publishState or snapshot()
		network:publish(current, function(s)
			sendToMatch(snapshotRemote, s)
		end, function(b)
			sendToMatch(stateStream, b)
		end)
	end
end)

-- Signal readiness only after the complete server loop and join listener are registered.
lab:SetAttribute("SimpleSoccerServerReady", true)
