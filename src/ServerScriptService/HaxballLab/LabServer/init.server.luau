local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local lab = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
-- Everything is 2D: nobody needs a 3D avatar, so do not spawn characters.
Players.CharacterAutoLoads = false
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
local GoalCards = require(lab:WaitForChild("GoalCards"))
local cardsRemote = remotes:FindFirstChild("Cards")
if not cardsRemote then
    cardsRemote = Instance.new("RemoteEvent")
    cardsRemote.Name = "Cards"
    cardsRemote.Parent = remotes
end
local BallSoundGate = require(lab:WaitForChild("BallSoundGate"))
local NetCodec = require(lab:WaitForChild("NetCodec"))
local NetServer = require(script.Parent:WaitForChild("NetServer"))
local debugEnabled = lab:GetAttribute("EnableSimpleSoccerDiagnostics") == true
local RosterAllocator = require(lab:WaitForChild("RosterAllocator"))
local PlayStyles = require(lab:WaitForChild("PlayStyles"))
local Physics2D = require(script.Parent:WaitForChild("Physics2D"))
local ClassicStadium2D = require(script.Parent:WaitForChild("ClassicStadium2D"))
local StadiumProfile2D = require(lab:WaitForChild("StadiumReference2D"))
-- Pitch looks: the server only needs the catalogue to roll one per match (pure module, no Instances).
local MapCatalog = require(lab:WaitForChild("GuiStadiumScene"))
local MatchPerformance = require(script.Parent:WaitForChild("MatchPerformance"))
local MatchGoalQuality = require(script.Parent:WaitForChild("MatchGoalQuality"))
local PlayerRatings = require(script.Parent:WaitForChild("PlayerRatings"))
local RatingsKeeper = require(script.Parent:WaitForChild("RatingsKeeper"))
local SettingsStore = require(script.Parent:WaitForChild("SettingsStore"))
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
-- Stat ratings (40-99 per stat) are kept between matches. Studio runs session-only, like the settings store:
-- it could otherwise write to the live experience's data.
local ratingsDataStore
if not RunService:IsStudio() then
    local ratingsOk, ratingsResult = pcall(function()
        return DataStoreService:GetDataStore("SimpleSoccerRatings_v1")
    end)
    if ratingsOk then
        ratingsDataStore = ratingsResult
    else
        warn("Stat ratings persistence unavailable; ratings are session-only: " .. tostring(ratingsResult))
    end
end
local ratingsKeeper = RatingsKeeper.new({
    ratings = PlayerRatings,
    store = SettingsStore.new({ store = ratingsDataStore, sanitize = PlayerRatings.sanitize }),
})
local walletProfiles = {}
local walletWaitingForId = {}
local serverSessionId = game.JobId ~= "" and game.JobId or HttpService:GenerateGUID(false)

-- Looks a connected player up by UserId through the player list: negative Studio ids are not found by
-- Players:GetPlayerByUserId, and the profile window must also work in a Studio test.
local function findPlayer(userId)
    for _, player in ipairs(Players:GetPlayers()) do
        if player.UserId == userId then
            return player
        end
    end
    return nil
end

local function walletKey(userId)
    return "player:" .. tostring(userId)
end

local function readWalletBalance(value)
    local raw = type(value) == "table" and value.balance or value
    return math.max(0, math.floor(tonumber(raw) or 0))
end

-- Cartas de gol en el mismo registro de la billetera: cobro y premio se guardan en una sola escritura.
local function sendCards(profile)
    local target = profile and profile.player
    -- Solo cuando el cliente ya escucha y lo pidió, igual que los estilos.
    if profile.cardsWanted and target and target.Parent == Players and profile.loaded and not profile.loadFailed then
        cardsRemote:FireClient(target, "state", {
            balance = profile.balance,
            owned = GoalCards.serialize(profile.fxOwned),
            equipped = profile.fxEquipped or "",
            progress = profile.cardProgress,
            unseen = profile.cardUnseen or "",
        })
    end
end

local function loadStoredCards(profile, saved)
    if type(saved) ~= "table" then
        return
    end
    profile.fxOwned = {}
    for _, id in ipairs(type(saved.fxOwned) == "table" and saved.fxOwned or {}) do
        if GoalCards.get(id) then
            profile.fxOwned[id] = true
        end
    end
    profile.fxEquipped = profile.fxOwned[saved.fxEquipped] and saved.fxEquipped or nil
    profile.cardProgress = math.clamp(math.floor(tonumber(saved.cardProgress) or 0), 0, GoalCards.MatchesPerCard - 1)
    profile.cardUnseen = profile.fxOwned[saved.cardUnseen] and saved.cardUnseen or nil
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

-- Play styles ("Estilos") live in the same stored record: styleOwned = { "firme", ... }, styleEquipped = "firme".
-- They are NEVER put in a replicated attribute: only the owner is told (shopRemote "styles"), so other
-- players cannot read anybody's style from the UI or from the Player object.
local function loadStoredStyles(profile, saved)
    if type(saved) ~= "table" then
        return
    end
    if type(saved.styleOwned) == "table" then
        for _, id in ipairs(saved.styleOwned) do
            if PlayStyles.isValid(id) and PlayStyles.get(id).price > 0 then
                profile.styleOwned[id] = true
            end
        end
    end
    if type(saved.styleEquipped) == "string" and PlayStyles.isOwned(saved.styleEquipped, profile.styleOwned) then
        profile.styleEquipped = saved.styleEquipped
    end
end

local function sendStyles(profile)
    local target = profile.player
    if profile.stylesWanted and target and target.Parent == Players and shopRemote then
        shopRemote:FireClient(target, "styles", profile.styleEquipped, true, PlayStyles.serializeOwned(profile.styleOwned))
    end
end

-- Cosmetics removed from the shop are refunded once (assigned after queueStoredChange exists).
local refundRetiredCosmetics

local reloadFailedWallet -- assigned below, once the retired-cosmetic refund exists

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
    -- Someone coming back may have played and spent on another server since: once nothing here is
    -- waiting to be saved, the stored wallet is the truth and is read again.
    if existing and existing.player ~= player and existing.persistent and existing.loaded
        and not existing.saving and #existing.pendingRewards == 0 then
        existing = nil
    end
    if existing then
        existing.player = player
        existing.stylesWanted = false -- the new connection asks again once it listens
        existing.cardsWanted = false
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
        styleOwned = {},
        styleEquipped = PlayStyles.DEFAULT,
        fxOwned = {},
        fxEquipped = nil,
        cardProgress = 0,
        cardUnseen = nil,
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
                loadStoredStyles(profile, saved)
                loadStoredCards(profile, saved)
                profile.loaded = true
                if refundRetiredCosmetics then
                    refundRetiredCosmetics(userId, profile, saved)
                end
                syncWalletAttributes(userId)
                sendStyles(profile)
                sendCards(profile)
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
        reloadFailedWallet(userId, profile)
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
                            -- A purchase the stored wallet cannot honour (already owned, or the money
                            -- was spent elsewhere) neither charges nor delivers.
                            local refused = payout.amount < 0 and payout.item ~= nil
                                and ((type(data.owned) == "table" and table.find(data.owned, payout.item) ~= nil)
                                    or readWalletBalance(data.balance) < -payout.amount)
                            if payout.amount < 0 and payout.style ~= nil then
                                refused = (type(data.styleOwned) == "table" and table.find(data.styleOwned, payout.style) ~= nil)
                                    or readWalletBalance(data.balance) < -payout.amount
                            end
                            if payout.amount < 0 and payout.fx ~= nil then
                                refused = (type(data.fxOwned) == "table" and table.find(data.fxOwned, payout.fx) ~= nil)
                                    or readWalletBalance(data.balance) < -payout.amount
                            end
                            -- Purchases are negative amounts; the stored balance never drops below zero.
                            if not refused then
                                data.balance = math.max(0, readWalletBalance(data.balance) + payout.amount)
                            end
                            if not refused and payout.item and ShopCatalog.isValid(payout.item) then
                                if type(data.owned) ~= "table" then
                                    data.owned = {}
                                end
                                if not table.find(data.owned, payout.item) then
                                    table.insert(data.owned, payout.item)
                                end
                            end
                            if not refused and payout.style and PlayStyles.isValid(payout.style) then
                                if type(data.styleOwned) ~= "table" then
                                    data.styleOwned = {}
                                end
                                if not table.find(data.styleOwned, payout.style) then
                                    table.insert(data.styleOwned, payout.style)
                                end
                            end
                            if not refused and payout.fx and GoalCards.get(payout.fx) then
                                if type(data.fxOwned) ~= "table" then
                                    data.fxOwned = {}
                                end
                                if not table.find(data.fxOwned, payout.fx) then
                                    table.insert(data.fxOwned, payout.fx)
                                end
                                data.cardUnseen = payout.fx
                            end
                            if payout.progress ~= nil then
                                data.cardProgress = payout.progress
                            end
                            if payout.seen then
                                data.cardUnseen = ""
                            end
                            if payout.fxEquip ~= nil then
                                local owns = type(data.fxOwned) == "table" and table.find(data.fxOwned, payout.fxEquip)
                                if payout.fxEquip == "" or owns then
                                    data.fxEquipped = payout.fxEquip
                                end
                            end
                            if payout.styleEquip ~= nil then
                                local owns = PlayStyles.isOwned(payout.styleEquip, PlayStyles.parseOwned(
                                    table.concat(type(data.styleOwned) == "table" and data.styleOwned or {}, ",")))
                                if owns then
                                    data.styleEquipped = payout.styleEquip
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
                -- Same for cosmetics: what is stored, plus what is still on its way there.
                if not profile.loadFailed then
                    local owned = {}
                    for _, id in ipairs(type(saved.owned) == "table" and saved.owned or {}) do
                        if ShopCatalog.isValid(id) then
                            owned[id] = true
                        end
                    end
                    for _, payout in ipairs(remaining) do
                        if payout.item then
                            owned[payout.item] = true
                        end
                    end
                    profile.owned = owned
                    if profile.equipped and not owned[profile.equipped] then
                        profile.equipped = nil
                    end
                end
                if not profile.loadFailed then
                    local styles = {}
                    for _, id in ipairs(type(saved.styleOwned) == "table" and saved.styleOwned or {}) do
                        if PlayStyles.isValid(id) and PlayStyles.get(id).price > 0 then
                            styles[id] = true
                        end
                    end
                    for _, payout in ipairs(remaining) do
                        if payout.style then
                            styles[payout.style] = true
                        end
                    end
                    profile.styleOwned = styles
                    if not PlayStyles.isOwned(profile.styleEquipped, styles) then
                        profile.styleEquipped = PlayStyles.DEFAULT
                    end
                end
                -- Una compra rechazada por el registro guardado no deja el efecto puesto en la sesión.
                if not profile.loadFailed then
                    local effects = {}
                    for _, id in ipairs(type(saved.fxOwned) == "table" and saved.fxOwned or {}) do
                        if GoalCards.get(id) then
                            effects[id] = true
                        end
                    end
                    for _, payout in ipairs(remaining) do
                        if payout.fx then
                            effects[payout.fx] = true
                        end
                    end
                    profile.fxOwned = effects
                    if profile.fxEquipped and not effects[profile.fxEquipped] then
                        profile.fxEquipped = nil
                    end
                    if profile.cardUnseen and not effects[profile.cardUnseen] then
                        profile.cardUnseen = nil
                    end
                end
                attempts = 0
                syncWalletAttributes(userId)
                sendCards(profile)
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

local WALLET_RETRY_SECONDS = 15
reloadFailedWallet = function(userId, profile)
    while profile.loadFailed and walletProfiles[userId] == profile and profile.player.Parent == Players do
        task.wait(WALLET_RETRY_SECONDS)
        local ok, saved = pcall(function()
            return walletStore:GetAsync(walletKey(userId))
        end)
        if ok and walletProfiles[userId] == profile then
            local balance = readWalletBalance(saved)
            for _, payout in ipairs(profile.pendingRewards) do
                balance += payout.amount
            end
            profile.balance = math.max(0, balance)
            loadStoredCosmetics(profile, saved)
            loadStoredStyles(profile, saved)
            loadStoredCards(profile, saved)
            -- Lo que aún está en cola ya es del jugador en esta sesión.
            for _, payout in ipairs(profile.pendingRewards) do
                if payout.fx then
                    profile.fxOwned[payout.fx] = true
                end
            end
            profile.loadFailed = false
            refundRetiredCosmetics(userId, profile, saved)
            syncWalletAttributes(userId)
            sendStyles(profile)
        end
    end
end

local passGrants = require(script.Parent:WaitForChild("PassGrants")).new({
    catalog = ShopCatalog,
    check = function(player, passId)
        return game:GetService("MarketplaceService"):GetPassOwnershipAsync(player, passId)
    end,
    wallet = {
        ready = function(player)
            local profile = walletProfiles[player.UserId]
            return profile ~= nil and profile.player == player and profile.loaded and not profile.loadFailed
        end,
        owns = function(player, id)
            local profile = walletProfiles[player.UserId]
            return profile ~= nil and profile.owned[id] == true
        end,
        grant = function(player, id, passId, wear)
            local userId = player.UserId
            local profile = walletProfiles[userId]
            if not profile then
                return
            end
            profile.owned[id] = true
            if wear then
                profile.equipped = id
            end
            queueStoredChange(userId, profile, {
                id = "pass:" .. passId .. ":" .. HttpService:GenerateGUID(false),
                amount = 0,
                item = id,
                equip = wear and id or nil,
            })
            syncWalletAttributes(userId)
        end,
    },
    reply = function(player, kind, id, ok, reason)
        shopRemote:FireClient(player, kind, id, ok, reason)
    end,
})
game:GetService("MarketplaceService").PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
    passGrants:PurchaseFinished(player, passId, purchased)
end)
Players.PlayerRemoving:Connect(function(player)
    passGrants:PlayerRemoving(player)
end)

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
    if action == "styles" then
        -- The client asks once it is listening; the answer (and later changes) go to this player only.
        if profile and profile.player == player then
            profile.stylesWanted = true
            if profile.loaded and not profile.loadFailed then
                sendStyles(profile)
            end
        end
        return
    end
    -- While the stored wallet could not be read, what the player owns is unknown: nothing is spent.
    if not profile or profile.player ~= player or not profile.loaded or profile.loadFailed then
        shopRemote:FireClient(player, action, id, false, "loading")
        return
    end

    if action == "restore" then
        passGrants:Restore(player)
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
    elseif action == "buystyle" then
        local canBuy, priceOrReason = PlayStyles.canBuy(id, profile.balance, profile.styleOwned)
        if not canBuy then
            shopRemote:FireClient(player, "buystyle", id, false, priceOrReason)
            return
        end
        profile.balance -= priceOrReason
        profile.styleOwned[id] = true
        profile.styleEquipped = id -- a new style is worn right away
        queueStoredChange(userId, profile, {
            id = "style:" .. id .. ":" .. HttpService:GenerateGUID(false),
            amount = -priceOrReason,
            style = id,
            styleEquip = id,
        })
        syncWalletAttributes(userId)
        shopRemote:FireClient(player, "buystyle", id, true, "ok")
        sendStyles(profile)
    elseif action == "equipstyle" then
        if not PlayStyles.isValid(id) then
            shopRemote:FireClient(player, "equipstyle", id, false, "unknown")
            return
        end
        if not PlayStyles.isOwned(id, profile.styleOwned) then
            shopRemote:FireClient(player, "equipstyle", id, false, "notowned")
            return
        end
        profile.styleEquipped = id
        queueStoredChange(userId, profile, {
            id = "stylewear:" .. HttpService:GenerateGUID(false),
            amount = 0,
            styleEquip = id,
        })
        shopRemote:FireClient(player, "equipstyle", id, true, "ok")
        sendStyles(profile)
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

local cardRandom = Random.new()
local function drawCard(profile)
    local id = GoalCards.roll(profile.fxOwned, function()
        return cardRandom:NextNumber()
    end)
    if id then
        profile.fxOwned[id] = true
        profile.cardUnseen = id
    end
    return id
end

-- Cada partida completa suma; a la cuarta, carta gratis.
local function countCardMatch(userId, transactionId)
    local profile = walletProfiles[userId]
    local key = tostring(transactionId) .. "-card"
    if not profile or not profile.loaded or profile.loadFailed or profile.queuedTransactions[key]
        or not next((GoalCards.odds(profile.fxOwned))) then
        return
    end
    profile.queuedTransactions[key] = true
    profile.cardProgress += 1
    local id = nil
    if profile.cardProgress >= GoalCards.MatchesPerCard then
        profile.cardProgress = 0
        id = drawCard(profile)
    end
    queueStoredChange(userId, profile, { id = key, amount = 0, progress = profile.cardProgress, fx = id })
    sendCards(profile)
end

local cardCooldowns = {}
cardsRemote.OnServerEvent:Connect(function(player, action, id)
    local userId = player.UserId
    local profile = walletProfiles[userId]
    if type(action) ~= "string" or (id ~= nil and type(id) ~= "string")
        or not profile or profile.player ~= player or not profile.loaded or profile.loadFailed then
        return
    end
    if action == "state" then
        profile.cardsWanted = true
        sendCards(profile)
    elseif action == "buy" then
        local now = os.clock()
        -- Con una carta sin abrir no se compra otra: un doble toque no cobra dos veces.
        if (cardCooldowns[player] and now - cardCooldowns[player] < 1) or profile.cardUnseen
            or profile.balance < GoalCards.Price then
            return
        end
        cardCooldowns[player] = now
        local effect = drawCard(profile)
        if not effect then
            return
        end
        profile.balance -= GoalCards.Price
        queueStoredChange(userId, profile, {
            id = "card:" .. HttpService:GenerateGUID(false), amount = -GoalCards.Price, fx = effect,
        })
        syncWalletAttributes(userId)
        sendCards(profile)
    elseif action == "equip" and (id == "" or profile.fxOwned[id]) then
        profile.fxEquipped = id ~= "" and id or nil
        queueStoredChange(userId, profile, { id = "fxwear:" .. HttpService:GenerateGUID(false), amount = 0, fxEquip = id })
        sendCards(profile)
    elseif action == "seen" and profile.cardUnseen then
        profile.cardUnseen = nil
        queueStoredChange(userId, profile, { id = "fxseen:" .. HttpService:GenerateGUID(false), amount = 0, seen = true })
    end
end)

local function welcomeWallet(player)
    startWalletLoad(player)
    passGrants:PlayerAdded(player)
end
Players.PlayerAdded:Connect(welcomeWallet)
for _, existingPlayer in ipairs(Players:GetPlayers()) do
    welcomeWallet(existingPlayer)
end

-- Give queued purchases and rewards a chance to reach the DataStore before the server closes.
game:BindToClose(function()
    if RunService:IsStudio() then
        return
    end
    ratingsKeeper:flushAll()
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
local AdminCommandConfig = require(script.Parent:WaitForChild("AdminCommandConfig"))
local MatchRules2D = require(script.Parent:WaitForChild("MatchRules2D"))
local LocalMatch2D = require(script.Parent:WaitForChild("LocalMatch2D"))
local MatchAudioEvents = require(script.Parent:WaitForChild("MatchAudioEvents"))
local LabRegression = require(script.Parent:WaitForChild("LabRegression"))
local MatchSession = require(script.Parent:WaitForChild("MatchSession"))
local MatchSessionManager = require(script.Parent:WaitForChild("MatchSessionManager"))
local RoomManager = require(script.Parent:WaitForChild("RoomManager"))
-- Everything that crosses servers goes through TeleportGate; the rest of the server sees plain calls.
local TeleportGate = require(script.Parent:WaitForChild("TeleportGate"))
local rejoin = require(script.Parent:WaitForChild("RejoinDirectory")).new({
    store = TeleportGate.store("SimpleSoccerRejoin"),
    teleport = TeleportGate.send,
    jobId = TeleportGate.jobId,
})
local PublicRoomRegistry = require(script.Parent:WaitForChild("PublicRoomRegistry"))
local debugState = script.Parent:WaitForChild("DebugState")

Players.CharacterAutoLoads = false

-- Every match of this server is a MatchSession built from the same modules. The default session
-- ("main") serves the current Hub flow; further sessions (public rooms) are created through the
-- manager and keep their own state, roster, bots, network queues and audio events.
-- Player profiles (#12): identity, ratings, activity and goal maps, likes.
local profileService
do
    local data = require(script.Parent:WaitForChild("ProfileData"))
    local function dataStore(name)
        if RunService:IsStudio() then
            return nil
        end
        local ok, result = pcall(function()
            return DataStoreService:GetDataStore(name)
        end)
        if ok then
            return result
        end
        warn("Profile persistence unavailable (" .. name .. "); session-only: " .. tostring(result))
        return nil
    end
    local remote = lab:WaitForChild("Remotes"):WaitForChild("Profile")
    profileService = require(script.Parent:WaitForChild("ProfileService")).new({
        ratings = PlayerRatings,
        keeper = ratingsKeeper,
        data = data,
        activity = SettingsStore.new({ store = dataStore("SimpleSoccerProfiles_v1"), sanitize = data.sanitize }),
        likes = require(script.Parent:WaitForChild("LikeStore")).new({ store = dataStore("SimpleSoccerLikes_v1") }),
        identityOf = function(userId)
            local player = findPlayer(userId)
            return player and { name = player.Name, displayName = player.DisplayName }
        end,
        countryOf = function(userId)
            local player = findPlayer(userId)
            if not player then
                return nil
            end
            local ok, code = pcall(function()
                return game:GetService("LocalizationService"):GetCountryRegionForPlayerAsync(player)
            end)
            return ok and type(code) == "string" and code or nil
        end,
        send = function(userId, ...)
            local player = findPlayer(userId)
            if player then
                remote:FireClient(player, ...)
            end
        end,
    })
    local avatars = require(script.Parent:WaitForChild("ProfileAvatars"))
    remote.OnServerEvent:Connect(function(player, action, targetId)
        if action == "get" and type(targetId) == "number" and findPlayer(targetId) then
            task.spawn(avatars.ensure, targetId)
        end
        profileService:handle(player.UserId, action, targetId)
    end)
    Players.PlayerRemoving:Connect(function(player)
        avatars.release(player.UserId)
        task.spawn(function()
            profileService:release(player.UserId)
        end)
    end)
    game:BindToClose(function()
        profileService.options.activity:flushAll()
    end)
end

local sessionDeps = {
    ProfileData = require(script.Parent:WaitForChild("ProfileData")),
    StadiumProfile2D = StadiumProfile2D,
    MapCatalog = MapCatalog,
    Physics2D = Physics2D,
    ClassicStadium2D = ClassicStadium2D,
    MatchRules2D = MatchRules2D,
    LocalMatch2D = LocalMatch2D,
    MatchAudioEvents = MatchAudioEvents,
    MatchPerformance = MatchPerformance,
    MatchGoalQuality = MatchGoalQuality,
    MatchBotAI = MatchBotAI,
    ShopCatalog = ShopCatalog,
    PlayStyles = PlayStyles,
    ReplayDirector = require(lab:WaitForChild("ReplayDirector")),
    RosterAllocator = RosterAllocator,
    NetServer = NetServer,
    NetCodec = NetCodec,
    BallSoundGate = BallSoundGate,
    LabRegression = LabRegression,
    AdminCommandConfig = AdminCommandConfig,
}
local sessionRemotes = {
    snapshot = snapshotRemote,
    stateStream = stateStream,
    stadiumEvent = stadiumEventRemote,
    stadiumCue = stadiumCueRemote,
    control = controlRemote,
}

local manager
local roomManager

local function buildSession(id, overrides)
    local isPrimary = overrides.isPrimary == true
    return MatchSession.new({
        id = id,
        isPrimary = isPrimary,
        deps = sessionDeps,
        remotes = sessionRemotes,
        debugEnabled = debugEnabled,
        serverSessionId = serverSessionId,
        listPlayers = function()
            return Players:GetPlayers()
        end,
        hooks = {
            awardWallet = awardWallet,
            countCardMatch = countCardMatch,
            goalEffectOf = function(userId)
                local profile = walletProfiles[userId]
                return profile and profile.fxEquipped or nil
            end,
            applyProfile = function(played)
                task.spawn(function()
                    profileService:applyMatch(played)
                end)
            end,
            -- Match finished: rate every human (their own thread, the read can yield).
            applyRatings = function(entries)
                for _, entry in ipairs(entries) do
                    local profile = not entry.isBot and walletProfiles[entry.userId] or nil
                    entry.style = profile and profile.styleEquipped or nil
                end
                task.spawn(function()
                    ratingsKeeper:applyMatch(entries)
                    -- Players who already left have nothing more to wait for: save and forget them.
                    for _, entry in ipairs(entries) do
                        if not entry.isBot and not Players:GetPlayerByUserId(entry.userId) then
                            ratingsKeeper:release(entry.userId)
                        end
                    end
                end)
            end,
            -- Authoritative play style of a human (PlayStyles id); bots never have one.
            styleOf = function(userId)
                local profile = walletProfiles[userId]
                return profile and profile.styleEquipped or nil
            end,
            -- The Hub menu reads the default match's team sizes and colours from replicated attributes.
            -- Other sessions never touch them (a room's numbers must not appear in another menu).
            onRosterChanged = function(session, counts)
                if session.isPrimary then
                    lab:SetAttribute("RosterRed", counts.red)
                    lab:SetAttribute("RosterBlue", counts.blue)
                    lab:SetAttribute("RosterRedBots", counts.redBots)
                    lab:SetAttribute("RosterBlueBots", counts.blueBots)
                elseif roomManager then
                    roomManager:SetRoomInfo(session.id, { roster = counts })
                end
            end,
            onThemeChanged = function(session, theme)
                if session.isPrimary then
                    lab:SetAttribute("TeamColorTheme", theme)
                else
                    for _, member in ipairs(session:Members()) do
                        member:SetAttribute("SimpleSoccerRoomTheme", theme)
                    end
                    for _, watcher in ipairs(session:Spectators()) do
                        watcher:SetAttribute("SimpleSoccerRoomTheme", theme)
                    end
                    if roomManager then
                        roomManager:SetRoomInfo(session.id, { theme = theme })
                    end
                end
            end,
            onMemberJoined = function(player, session)
                manager:MemberJoined(player, session)
            end,
            onMatchFinished = function(session, result)
                if roomManager then
                    roomManager:OnMatchFinished(session, result)
                end
            end,
            onMemberLeft = function(player, session)
                if not session.isPrimary then
                    player:SetAttribute("SimpleSoccerRoomTheme", nil)
                end
                manager:MemberLeft(player, session)
            end,
        },
    })
end

-- The default match plus up to four public rooms.
manager = MatchSessionManager.new({ factory = buildSession, maxSessions = 5, primaryId = "main" })
MatchSessionManager.Current = manager
manager:Create("main", {})

-- Public rooms: registry (who is where, lifecycle) joined to the sessions. Players that subscribed
-- through "roomList" get the list again whenever any room changes.
local roomSubscribers = {}
local roomActionAt = {}
local leaveMatchAt = {}
local ROOM_ACTION_COOLDOWN = 0.3
-- Browser previews: one watched room per menu player, ten pictures a second.
local roomWatchers = {}
local ROOM_PREVIEW_INTERVAL = 0.1
local sincePreview = 0

local function setRoomAttribute(userId, roomId)
    for _, candidate in Players:GetPlayers() do
        if candidate.UserId == userId then
            candidate:SetAttribute("SimpleSoccerRoomId", roomId)
            break
        end
    end
end

-- This server's rooms plus the private rooms still waiting to start (other servers' rooms, shown locked).
local privateRooms
local function roomListFor()
    local list = roomManager:List()
    for _, line in ipairs(privateRooms and privateRooms:Listing() or {}) do
        table.insert(list, {
            id = "private:" .. line.code,
            name = "Privada de " .. line.ownerName,
            isPrivate = true,
            code = line.code,
            lock = line.lock,
            status = "waiting",
            playerCount = line.players,
            maxPlayers = 8,
            spectatorCount = 0,
            ownerName = line.ownerName,
            members = {},
        })
    end
    return list
end

local function pushRoomList(player)
    controlRemote:FireClient(player, "roomList", roomListFor())
end

roomManager = RoomManager.new({
    registryModule = PublicRoomRegistry,
    sessions = manager,
    -- The server keeps Sala 1 and Sala 2 open for good and adds Sala 3 and 4 only while they are needed.
    -- (a reserved private server holds only its own room, so it keeps none)
    managed = (not TeleportGate.isReserved()) and { permanent = 2, maxSlots = 4, crowdAt = 6, spawnCooldown = 30 } or nil,
    onChanged = function(kind, view)
        if kind == "started" and privateRooms then
            -- On a reserved server the one room has begun: it leaves the shared list.
            privateRooms:RoomStarted()
        end
        if kind == "removed" or kind == "finished" then
            for _, member in ipairs(view.members) do
                setRoomAttribute(member.userId, nil)
                if member.role == "spectator" then
                    local watcher = Players:GetPlayerByUserId(member.userId)
                    if watcher then
                        watcher:SetAttribute("SimpleSoccerRoomTheme", nil)
                    end
                end
            end
        end
        for subscriber in pairs(roomSubscribers) do
            if subscriber.Parent then
                pushRoomList(subscriber)
            else
                roomSubscribers[subscriber] = nil
            end
        end
    end,
})
RoomManager.Current = roomManager
roomManager:EnsureManaged()

privateRooms = require(script.Parent:WaitForChild("PrivateGateway")).new({
    onListing = function()
        for subscriber in pairs(roomSubscribers) do
            if subscriber.Parent then
                pushRoomList(subscriber)
            else
                roomSubscribers[subscriber] = nil
            end
        end
    end,
    gate = TeleportGate,
    service = require(script.Parent:WaitForChild("PrivateRoomService")).new({
        store = TeleportGate.store("SimpleSoccerPrivate"),
        index = TeleportGate.index("SimpleSoccerPrivateIndex"),
        reserve = TeleportGate.reserve,
        send = TeleportGate.send,
        isFriend = function(player, ownerId)
            return player:IsFriendsWith(ownerId)
        end,
    }),
    rooms = roomManager,
    remote = controlRemote,
    busy = function(player)
        return roomManager:RoomOf(player) ~= nil or manager:SessionOf(player) ~= nil
    end,
    setRoom = setRoomAttribute,
})

-- Room requests from a menu client. Every answer is one "roomResult" with ok/reason and the room view.
local function handleRoomRequest(player, kind, a, b)
    local now = os.clock()
    -- List and preview requests are spaced apart from orders: opening the browser and pressing a button
    -- right away must not lose the press.
    local bucket = (kind == "roomList" or kind == "roomWatch" or kind == "roomReservation") and kind or "order"
    local times = roomActionAt[player] or {}
    roomActionAt[player] = times
    if now - (times[bucket] or -100) < ROOM_ACTION_COOLDOWN then
        return
    end
    times[bucket] = now
    local function reply(action, ok, reasonOrView)
        controlRemote:FireClient(player, "roomResult", {
            action = action,
            ok = ok == true,
            reason = ok and nil or reasonOrView,
            room = ok and reasonOrView or nil,
        })
    end
    if kind == "roomList" then
        roomSubscribers[player] = true
        pushRoomList(player)
    elseif kind == "roomCreate" and roomManager:IsManaged() then
        -- The server keeps the public rooms; a player who wants their own makes a private one.
        reply("create", false, "managed-only")
    elseif kind == "roomCreate" then
        -- Room names are shown to other players, so text typed by a client is never used here (it would
        -- need Roblox's text filter first). The name comes from the already moderated display name.
        local roomName = "Sala de " .. tostring(player.DisplayName or player.Name)
        local view, reason = roomManager:Create(player, #roomName <= 28 and roomName or nil)
        if view then
            setRoomAttribute(player.UserId, view.id)
        end
        reply("create", view ~= nil, view or reason)
    elseif kind == "roomJoin" then
        if type(a) ~= "string" or (b ~= nil and b ~= "player" and b ~= "spectator") then
            reply("join", false, "invalid")
            return
        end
        local view, reason = roomManager:Join(player, a, b)
        if view then
            setRoomAttribute(player.UserId, view.id)
            if b == "spectator" then
                player:SetAttribute("SimpleSoccerRoomTheme", view.theme or roomManager:Theme(view.id))
            end
        end
        reply("join", view ~= nil, view or reason)
    elseif kind == "roomLeave" then
        local watched = roomManager:SpectatedSession(player)
        local ok, reason = roomManager:Leave(player)
        if ok then
            -- Leaving on purpose keeps nothing, even right after coming back.
            roomManager:DropReservation(player.UserId)
        end
        setRoomAttribute(player.UserId, nil)
        if watched then
            player:SetAttribute("SimpleSoccerRoomTheme", nil)
        end
        reply("leave", ok, ok and { id = nil } or reason)
    elseif kind == "roomWatch" then
        -- Looking is not joining: no seat, no membership, no match traffic. nil stops it.
        roomWatchers[player] = type(a) == "string" and a or nil
    elseif kind == "roomReservation" then
        local here = roomManager:Reservation(player)
        if here then
            controlRemote:FireClient(player, "roomReservation", here)
        else
            task.spawn(function()
                local away = rejoin:offer(player.UserId)
                if player.Parent then
                    controlRemote:FireClient(player, "roomReservation", away or false)
                end
            end)
        end
    elseif kind == "roomResume" then
        if roomManager:Reservation(player) then
            local view, reason = roomManager:Resume(player)
            if view then
                setRoomAttribute(player.UserId, view.id)
                player:SetAttribute("SimpleSoccerRoomTheme", view.theme)
                task.spawn(function()
                    rejoin:clear(player.UserId)
                end)
            end
            reply("resume", view ~= nil, view or reason)
        else
            task.spawn(function()
                local ok, reason = rejoin:go(player)
                if player.Parent then
                    reply("resume", ok, ok and { remote = true } or reason)
                end
            end)
        end
    elseif kind == "roomTeam" then
        local view, reason = roomManager:SetTeam(player, a)
        reply("team", view ~= nil, view or reason)
    elseif kind == "roomStart" then
        local roomId = roomManager:RoomOf(player)
        if not roomId then
            reply("start", false, "not-in-room")
            return
        end
        local view, reason = roomManager:Start(player, roomId)
        reply("start", view ~= nil, view or reason)
    end
end

-- Public chat commands (/help, /stats, /score, /top, /gg, /muteoff, /muteon). Every player may
-- use them; the answers are built from authoritative server state so nobody can fake a score.
-- Private replies go through the Control remote ("chatReply"); public ones post to the default
-- TextChatService channel and fall back to a private reply when the chat service is unavailable.
local UserCommandConfig = require(script.Parent:WaitForChild("UserCommandConfig"))
local userCommandAt = {}
local textChatService = game:GetService("TextChatService")
local function formatClock(seconds)
    return string.format("%d:%02d", math.floor(seconds) // 60, math.floor(seconds) % 60)
end
local function broadcastChat(text)
    local ok = pcall(function()
        local channel = textChatService:GetChannelByKeyword("All")
            or textChatService:FindFirstChildOfClass("TextChatChannel")
        if channel then
            channel:SendSystemMessage(text)
            return true
        end
        return false
    end)
    return ok == true
end
local function handleUserChatCommand(player, message)
    local parsed = UserCommandConfig.Parse(message)
    if not parsed then
        return false
    end
    local now = os.clock()
    local times = userCommandAt[player] or {}
    userCommandAt[player] = times
    if now - (times[parsed.action] or -100) < UserCommandConfig.RATE_LIMIT_SECONDS then
        return true
    end
    times[parsed.action] = now
    if parsed.action == "help" then
        controlRemote:FireClient(player, "chatReply", { text =
            "Comandos: /help lista · /stats tus stats del partido · /score marcador y reloj"
            .. " · /top mejores jugadores · /gg despedida · /muteoff y /muteon silencia tu audio" })
    elseif parsed.action == "muteOff" or parsed.action == "muteOn" then
        controlRemote:FireClient(player, parsed.action == "muteOff" and "clientMuteOff" or "clientMuteOn")
    else
        -- Score-like commands act on the match the sender is playing in (or spectating).
        local session = manager:SessionOf(player) or manager:Primary()
        if parsed.action == "score" then
            local summary = session and session:ScoreSummary() or nil
            if summary and (summary.phase == "playing" or summary.phase == "goalPause"
                or summary.phase == "kickoff" or summary.phase == "finished") then
                controlRemote:FireClient(player, "chatReply", { text = string.format(
                    "Marcador Rojo %d - %d Azul · tiempo %s (%s)",
                    summary.red, summary.blue, formatClock(summary.seconds), summary.phase
                ) })
            else
                controlRemote:FireClient(player, "chatReply", { text = "Todavía no hay un partido en curso." })
            end
        elseif parsed.action == "stats" then
            local snapshot = session and session:PerformanceSnapshot() or nil
            local record = snapshot and snapshot.byUser and snapshot.byUser[player.UserId] or nil
            if record then
                controlRemote:FireClient(player, "chatReply", { text = string.format(
                    "Tus stats: %d puntos · %d goles · %d asistencias · %d pases · %d intercepciones",
                    record.points, record.goals, record.assists, record.passes, record.interceptions
                ) })
            else
                controlRemote:FireClient(player, "chatReply", { text = "No tienes estadísticas en un partido activo." })
            end
        elseif parsed.action == "top" then
            local snapshot = session and session:PerformanceSnapshot() or nil
            local players = snapshot and snapshot.players or {}
            local lines = {}
            for index = 1, math.min(3, #players) do
                local entry = players[index]
                if not entry.isBot then
                    table.insert(lines, string.format(
                        "%d) %s — %d pts (%d G, %d A)", index, entry.displayName, entry.points, entry.goals, entry.assists
                    ))
                end
            end
            if #lines == 0 then
                controlRemote:FireClient(player, "chatReply", { text = "Aún no hay estadísticas de este partido." })
            else
                local header = "Top del partido:"
                local body = table.concat(lines, " · ")
                if not broadcastChat(header .. " " .. body) then
                    controlRemote:FireClient(player, "chatReply", { text = header .. " " .. body })
                end
            end
        elseif parsed.action == "gg" then
            local phrase = UserCommandConfig.GG_PHRASES[math.random(#UserCommandConfig.GG_PHRASES)]
            local text = player.DisplayName .. ": " .. phrase
            if not broadcastChat(text) then
                controlRemote:FireClient(player, "chatReply", { text = phrase })
            end
        end
    end
    return true
end

local adminGrantAt = {}
local function handleAdminChatCommand(player, message)
    if not AdminCommandConfig.IsAuthorized(player.Name) then
        return
    end
    local parsed = AdminCommandConfig.Parse(message)
    if not parsed then
        return
    end
    -- Money grants use the wallet service and are also available while no match is active.
    if parsed.action == "grantMoney" then
        local now = os.clock()
        if adminGrantAt[player.UserId] and now - adminGrantAt[player.UserId] < 0.25 then
            return
        end
        adminGrantAt[player.UserId] = now
        local transactionId = string.format(
            "admin-grant:%s:%d:%s",
            serverSessionId,
            player.UserId,
            HttpService:GenerateGUID(false)
        )
        awardWallet(player.UserId, parsed.amount, transactionId)
        return
    end
    -- /goalfx: a real card from the draw (kept, no charge) or, with the collection complete, a replay of one.
    if parsed.action == "goalFx" then
        local userId = player.UserId
        local profile = walletProfiles[userId]
        local now = os.clock()
        if not profile or profile.player ~= player or not profile.loaded or profile.loadFailed
            or (adminGrantAt[userId] and now - adminGrantAt[userId] < 1) then
            return
        end
        adminGrantAt[userId] = now
        local id = profile.cardUnseen
        if not id or id == "" then
            id = drawCard(profile)
            if id then
                queueStoredChange(userId, profile, {
                    id = "admin-card:" .. HttpService:GenerateGUID(false), amount = 0, fx = id,
                })
            else
                id = GoalCards.Effects[cardRandom:NextInteger(1, #GoalCards.Effects)].id
            end
        end
        -- The reveal goes first so the client opens it at once instead of waiting for the lobby.
        cardsRemote:FireClient(player, "reveal", id)
        sendCards(profile)
        return
    end
    -- Bot commands act on the match the admin is playing in (the default match if they are in none).
    local session = manager:SessionOf(player) or manager:Primary()
    if session then
        session:HandleAdmin(player, parsed)
    end
end

local function onPlayerAdded(player)
    -- Wallet loading is already connected once near the top of this script.
    local primary = manager:Primary()
    if primary then
        primary:SetController(player)
    end
    player.Chatted:Connect(function(message)
        -- User commands first: if the text was a public command it never reaches the admin parser.
        if handleUserChatCommand(player, message) then
            return
        end
        handleAdminChatCommand(player, message)
    end)
    privateRooms:PlayerAdded(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
    onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player)
    task.spawn(function()
        ratingsKeeper:release(player.UserId)
    end)
    walletWaitingForId[player] = nil
    shopCooldowns[player] = nil
    adminGrantAt[player.UserId] = nil
    local walletProfile = walletProfiles[player.UserId]
    if walletProfile and walletProfile.player == player then
        walletProfile.player = nil
    end
    roomSubscribers[player] = nil
    roomWatchers[player] = nil
    roomActionAt[player] = nil
    leaveMatchAt[player] = nil
    local userId = player.UserId
    local accessCode = privateRooms:AccessCode()
    local kept = roomManager:Disconnect(player) and roomManager:KeptSeat(userId)
    privateRooms:PlayerRemoving(player)
    manager:ForgetPlayer(player)
    if kept then
        -- Lets another server offer the way back, if that is where the player lands.
        task.spawn(function()
            kept.accessCode = accessCode
            rejoin:publish(userId, kept)
        end)
    end
end)

-- Client -> server traffic is routed by who the sender is, never by anything the sender claims:
-- a player's input only ever reaches the session that holds their slot.
local function routeInput(player, x, y, kick)
    local session = manager:SessionOf(player)
    if session then
        session:ReceiveInput(player, x, y, kick)
    end
end
inputRemote.OnServerEvent:Connect(routeInput)
inputStream.OnServerEvent:Connect(routeInput)

commandRemote.OnServerEvent:Connect(function(player, command)
    local primary = manager:Primary()
    if primary then
        primary:RunDebugCommand(player, command)
    end
end)

-- join: the optional fourth argument names a room; without it the default match is used.
controlRemote.OnServerEvent:Connect(function(player, kind, nonce, preference, roomId)
    if kind == "privateStatus" or kind == "privateCreate" or kind == "privateJoin" or kind == "privateExit" then
        privateRooms:Handle(player, kind, nonce, preference)
        return
    end
    if kind ~= "ping" and kind ~= "ready" and not privateRooms:Allows(player) then
        return
    end
    if kind == "replaySkip" then
        local current = manager:SessionOf(player)
        if current then
            current:VoteReplaySkip(player)
        end
        return
    end
    if kind == "leaveMatch" then
        local now = os.clock()
        if leaveMatchAt[player] and now - leaveMatchAt[player] < 0.75 then
            controlRemote:FireClient(player, "leaveRejected", "too-fast")
            return
        end
        leaveMatchAt[player] = now
        local roomId = roomManager:RoomOf(player)
        local left, reason
        if roomId then
            left, reason = roomManager:Leave(player)
            if left then
                roomManager:DropReservation(player.UserId)
                setRoomAttribute(player.UserId, nil)
                player:SetAttribute("SimpleSoccerRoomTheme", nil)
            end
        else
            local currentSession = manager:SessionOf(player)
            if currentSession then
                left, reason = currentSession:LeavePlayer(player)
            else
                left, reason = false, "not-in-match"
            end
        end
        if left then
            player:SetAttribute("SimpleSoccerInMatch", nil)
            controlRemote:FireClient(player, "matchLeft", { voluntary = true })
        else
            controlRemote:FireClient(player, "leaveRejected", reason or "not-in-match")
        end
        return
    end
    if kind == "roomList" or kind == "roomCreate" or kind == "roomJoin" or kind == "roomLeave" or kind == "roomStart"
        or kind == "roomTeam" or kind == "roomWatch" or kind == "roomReservation" or kind == "roomResume" then
        handleRoomRequest(player, kind, nonce, preference)
        return
    end
    if kind == "join" then
        -- Seats in a room's match are only for registered players of that room.
        if roomId ~= nil and type(roomId) == "string" and not manager:SessionOf(player) then
            local allowed = roomManager:CanSeat(player, roomId)
            if not allowed then
                controlRemote:FireClient(player, "invalid")
                return
            end
        end
        local session = manager:ResolveForJoin(player, roomId)
        if not session then
            controlRemote:FireClient(player, "invalid")
            return
        end
        session:HandleControl(player, kind, nonce, preference)
        return
    end
    local session = manager:SessionOf(player)
    if kind == "ready" then
        -- Watchers hold no seat; their resync goes to the match they watch.
        session = session or roomManager:SpectatedSession(player)
    end
    if kind == "ping" then
        -- Menu clients measure latency before they hold a slot.
        session = session or manager:Primary()
    end
    if session then
        session:HandleControl(player, kind, nonce, preference)
    end
end)

debugState.OnInvoke = function(request)
    local primary = manager:Primary()
    return primary and primary:DebugState(request) or nil
end

-- Opt-in server timing (EnableSimpleSoccerDiagnostics): how long the whole Heartbeat of this script takes and how
-- far apart Heartbeats are, published once a second as attributes for the client overlay. It reads a clock twice
-- per frame and nothing else, and does nothing at all when diagnostics are off.
local perfSum, perfMax, perfBeatMax, perfCount, perfNextAt = 0, 0, 0, 0, 0
RunService.Heartbeat:Connect(function(dt)
    local startedAt = debugEnabled and os.clock() or 0
    manager:Step(dt)
    roomManager:Step(dt)
    privateRooms:Step(dt)
    if debugEnabled then
        local took = (os.clock() - startedAt) * 1000
        perfSum += took
        perfCount += 1
        perfMax = math.max(perfMax, took)
        perfBeatMax = math.max(perfBeatMax, dt * 1000)
        if startedAt >= perfNextAt then
            perfNextAt = startedAt + 1
            lab:SetAttribute("ServerStepMsAvg", perfSum / math.max(1, perfCount))
            lab:SetAttribute("ServerStepMsMax", perfMax)
            lab:SetAttribute("ServerBeatMsMax", perfBeatMax)
            perfSum, perfMax, perfBeatMax, perfCount = 0, 0, 0, 0
        end
    end
    sincePreview += dt
    if sincePreview >= ROOM_PREVIEW_INTERVAL then
        sincePreview %= ROOM_PREVIEW_INTERVAL
        for watcher, roomId in pairs(roomWatchers) do
            if manager:SessionOf(watcher) then
                roomWatchers[watcher] = nil
            else
                local picture = roomManager:Preview(roomId)
                if not picture then
                    roomWatchers[watcher] = nil
                end
                controlRemote:FireClient(watcher, "roomPreview", picture or { id = roomId, closed = true })
            end
        end
    end
end)

-- Signal readiness only after the complete server loop and join listener are registered.
lab:SetAttribute("SimpleSoccerServerReady", true)
