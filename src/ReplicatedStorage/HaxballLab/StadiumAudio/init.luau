-- Client-side stadium ambience, transition, shot and priority goal playback.
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")
local Catalog = require(script.Parent:WaitForChild("StadiumAudioCatalog"))

local Audio = {}
Audio.__index = Audio
local FADE = 2.2
-- Resting volume of the crowd bed; reactions raise or lower it for a few seconds.
local BASE_AMBIENT = 0.29
-- While a reaction is holding the crowd volume, only an equal or bigger one may change it.
local BOOST_GOAL, BOOST_WHISTLE, BOOST_PLAY = 3, 2, 1

local COOLDOWNS = {
    dangerousAttack = 8, fastBreak = 7, nearMiss = 4.5,
    sustainedPressure = 18, boxThreat = 9,
    shotAttempt = 2.2, shotOnTarget = 2.0,
    goalScored = 0.75, kickoffReset = 1.5,
    kickoffComplete = 1.5, kickoffTimeout = 2, matchFinished = 2,
}

-- Player-facing mix (Settings > Sonidos). Every sound is routed through one category SoundGroup,
-- and the categories sit under a master group, so sliders scale the whole mix without touching
-- the per-cue fades. Category ids match SettingsModel.Categories.
local GROUP_OF_SLOT = {
    ambient = "ambient",
    goal = "goal",
    whistle = "whistle",
    ball = "ball",
    transition = "crowd",
    reaction = "crowd",
    shot = "crowd",
    chant = "crowd",
}

local function makeSound(name, group)
    local sound = Instance.new("Sound")
    sound.Name = name
    sound.Volume = 0
    sound.Looped = false
    sound.SoundGroup = group
    sound.Parent = SoundService
    return sound
end

-- options.diagnostics publishes the playback state as SoundService attributes for debugging.
function Audio.new(options)
    local self = setmetatable({}, Audio)
    self.diagnostics = options ~= nil and options.diagnostics == true
    self.enabled = true
    self.baseVolume = BASE_AMBIENT
    self.ambientVolume = self.baseVolume
    self.ambientRunning = false
    self.ambientToken = 0
    self.currentAmbient = nil
    self.random = Random.new()
    self.tweens = {}
    self.cueTokens = {}
    self.pendingCues = {}
    self.lastRegions = {}
    self.lastAmbientSelection = nil
    self.ambientUnavailable = {}
    self.currentAmbientKey = nil
    self.lastBallImpactAt = -math.huge
    self.ballBusyUntil = 0
    self.lastBallImpactRegionIndex = nil
    self.lastBallImpactWasTouch = false
    self.lastEventAt = {}
    self.seenIds = {}
    self.seenQueue = {}
    self.intensityToken = 0
    self.boostPriority = 0
    self.boostUntil = 0
    self.masterGroup = Instance.new("SoundGroup")
    self.masterGroup.Name = "SimpleSoccerMaster"
    self.masterGroup.Parent = SoundService
    self.groups = {}
    local function groupFor(id)
        if not self.groups[id] then
            local group = Instance.new("SoundGroup")
            group.Name = "SimpleSoccer_" .. id
            group.Parent = self.masterGroup
            self.groups[id] = group
        end
        return self.groups[id]
    end
    self.ambientSlots = {
        makeSound("StadiumCrowd_A", groupFor(GROUP_OF_SLOT.ambient)),
        makeSound("StadiumCrowd_B", groupFor(GROUP_OF_SLOT.ambient)),
    }
    self.cueSlots = {
        transition = makeSound("StadiumTransition", groupFor(GROUP_OF_SLOT.transition)),
        reaction = makeSound("StadiumCrowdReaction", groupFor(GROUP_OF_SLOT.reaction)),
        shot = makeSound("StadiumShotReaction", groupFor(GROUP_OF_SLOT.shot)),
        goal = makeSound("StadiumGoalReaction", groupFor(GROUP_OF_SLOT.goal)),
        whistle = makeSound("StadiumWhistleCandidate", groupFor(GROUP_OF_SLOT.whistle)),
        chant = makeSound("StadiumChant", groupFor(GROUP_OF_SLOT.chant)),
        ball = makeSound("SoccerBallImpact", groupFor(GROUP_OF_SLOT.ball)),
    }
    -- Kicks and whistles must not wait for a download the first time they are needed.
    self:_preload({ ball = "BallImpact", whistle = "Whistles" })
    return self
end

function Audio:_preload(channels)
    local sounds = {}
    for layer, key in pairs(channels) do
        local sound = self.cueSlots[layer]
        sound.SoundId = "rbxassetid://" .. tostring(Catalog.Get(key).soundId)
        table.insert(sounds, sound)
    end
    task.spawn(function()
        -- A failure here is harmless: PlayExternalCue retries and reports it when the cue is used.
        pcall(function()
            ContentProvider:PreloadAsync(sounds)
        end)
    end)
end

function Audio:_status(layer, state, detail)
    if not self.diagnostics then return end
    pcall(function()
        SoundService:SetAttribute("StadiumAudioLastCueLayer", layer)
        SoundService:SetAttribute("StadiumAudioLastCueState", state)
        SoundService:SetAttribute("StadiumAudioLastCueDetail", detail and tostring(detail) or "")
    end)
end

function Audio:_ambientStatus(key, state, detail)
    if not self.diagnostics then return end
    pcall(function()
        SoundService:SetAttribute("StadiumAudioLastAmbientKey", tostring(key or ""))
        SoundService:SetAttribute("StadiumAudioLastAmbientState", tostring(state or ""))
        SoundService:SetAttribute("StadiumAudioLastAmbientDetail", detail and tostring(detail) or "")
    end)
end

function Audio:_tween(sound, value, seconds, onComplete)
    if self.tweens[sound] then
        self.tweens[sound]:Cancel()
        self.tweens[sound] = nil
    end
    if seconds <= 0 then
        sound.Volume = value
        if onComplete then onComplete() end
        return
    end
    local tween = TweenService:Create(
        sound,
        TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
        { Volume = value }
    )
    self.tweens[sound] = tween
    tween.Completed:Connect(function(state)
        if self.tweens[sound] == tween then
            self.tweens[sound] = nil
            if state == Enum.PlaybackState.Completed and onComplete then onComplete() end
        end
    end)
    tween:Play()
end

function Audio:_region(key, requestedIndex)
    local asset = Catalog.Get(key)
    if not asset or #asset.regions == 0 then return nil end
    local index = requestedIndex
    if not index then
        index = self.random:NextInteger(1, #asset.regions)
        if #asset.regions > 1 and index == self.lastRegions[key] then
            index = index % #asset.regions + 1
        end
    end
    if not asset.regions[index] then return nil end
    self.lastRegions[key] = index
    return asset, asset.regions[index]
end

function Audio:_loadAmbient(sound, token)
    local deadline = os.clock() + 10
    while not sound.IsLoaded and os.clock() < deadline do
        if token ~= self.ambientToken or not self.ambientRunning then return false end
        task.wait(0.05)
    end
    return sound.IsLoaded and token == self.ambientToken and self.ambientRunning
end

function Audio:_pickAmbient()
    local candidates = {}
    for selectionIndex, selection in ipairs(Catalog.AmbientPlaylist) do
        if not self.ambientUnavailable[selection.key] then
            table.insert(candidates, selectionIndex)
        end
    end
    if #candidates == 0 then
        self:_ambientStatus("none", "unavailable", "all ambient assets failed to load")
        return nil
    end

    local position = self.random:NextInteger(1, #candidates)
    if #candidates > 1 and candidates[position] == self.lastAmbientSelection then
        position = position % #candidates + 1
    end
    local selectionIndex = candidates[position]
    self.lastAmbientSelection = selectionIndex
    return Catalog.GetAmbientSelection(selectionIndex)
end

function Audio:_ambientLoadFailed(key, reason, token, slotIndex)
    self.ambientUnavailable[key] = true
    self:_ambientStatus(key, "load_failed", reason)
    warn(string.format("Stadium audio: ambient %s failed (%s); trying another bed", tostring(key), tostring(reason)))
    task.delay(0.1, function()
        if token == self.ambientToken and self.ambientRunning then
            self:_ambientCycle(token, slotIndex)
        end
    end)
end

function Audio:_ambientCycle(token, slotIndex)
    if not self.enabled or not self.ambientRunning or token ~= self.ambientToken then return end
    local asset, region, assetKey, regionIndex = self:_pickAmbient()
    if not asset then return end
    local sound = self.ambientSlots[slotIndex]
    local oldIndex = self.currentAmbient
    local oldSound = oldIndex and self.ambientSlots[oldIndex] or nil
    sound:Stop()
    sound.SoundId = "rbxassetid://" .. tostring(asset.soundId)
    sound.PlaybackRegionsEnabled = true
    sound.PlaybackRegion = NumberRange.new(region[1], region[2])
    sound.Looped = false
    sound.Volume = 0
    self:_ambientStatus(assetKey, "loading", string.format(
        "asset=%d region=%d %.3f-%.3f s",
        asset.soundId, regionIndex, region[1], region[2]
    ))

    task.spawn(function()
        if not self:_loadAmbient(sound, token) then
            if token == self.ambientToken and self.ambientRunning then
                self:_ambientLoadFailed(assetKey, "asset did not load within 10 seconds", token, slotIndex)
            end
            return
        end

        -- Roblox may report a decoded TimeLength that differs slightly from the source MP3.
        -- Clamp the full-loop region to the actual loaded duration, then set it again post-load.
        local actualEnd = math.min(region[2], sound.TimeLength)
        if sound.TimeLength <= region[1] or actualEnd <= region[1] then
            self:_ambientLoadFailed(
                assetKey,
                string.format("invalid loaded duration %.3f s for region %.3f-%.3f s", sound.TimeLength, region[1], region[2]),
                token,
                slotIndex
            )
            return
        end
        sound.PlaybackRegionsEnabled = true
        sound.PlaybackRegion = NumberRange.new(region[1], actualEnd)
        sound:Play()
        if not sound.IsPlaying then
            self:_ambientLoadFailed(assetKey, "loaded sound did not enter playback", token, slotIndex)
            return
        end
        self.ambientUnavailable[assetKey] = nil
        self.currentAmbient = slotIndex
        self.currentAmbientKey = assetKey
        self:_ambientStatus(assetKey, "playing", string.format(
            "asset=%d region=%d %.3f-%.3f s (loaded %.3f s)",
            asset.soundId, regionIndex, region[1], actualEnd, sound.TimeLength
        ))
        self:_tween(sound, self.ambientVolume, FADE)
        if oldSound and oldSound ~= sound and oldSound.IsPlaying then
            self:_tween(oldSound, 0, FADE, function() oldSound:Stop() end)
        end
        task.delay(math.max(1, actualEnd - region[1] - FADE), function()
            if token == self.ambientToken and self.ambientRunning then
                self:_ambientCycle(token, slotIndex == 1 and 2 or 1)
            end
        end)
    end)
end

function Audio:StartAmbient(volume)
    if not self.enabled then return false end
    self.baseVolume = volume or self.baseVolume
    -- A resync while a reaction is still playing must not cut that reaction short.
    local boosted = os.clock() < self.boostUntil
    if not boosted then self.ambientVolume = self.baseVolume end
    if self.ambientRunning then
        if not boosted then self:SetAmbientIntensity(self.ambientVolume, 1) end
        return true
    end
    self.ambientRunning = true
    self.ambientToken += 1
    self.currentAmbient = nil
    self.currentAmbientKey = nil
    self.lastAmbientSelection = nil
    self.ambientUnavailable = {}
    self:_ambientCycle(self.ambientToken, 1)
    return true
end

function Audio:SetAmbientIntensity(volume, seconds)
    self.ambientVolume = math.clamp(volume, 0, 1)
    -- Only the current bed: the other slot may be fading out and must be allowed to stop.
    local sound = self.currentAmbient and self.ambientSlots[self.currentAmbient]
    if sound and sound.IsPlaying then
        self:_tween(sound, self.ambientVolume, seconds or 1)
    end
end

function Audio:_boost(volume, holdSeconds, priority)
    local now = os.clock()
    if now < self.boostUntil and priority < self.boostPriority then return end
    self.boostPriority, self.boostUntil = priority, now + holdSeconds
    self.intensityToken += 1
    local token = self.intensityToken
    self:SetAmbientIntensity(volume, 0.9)
    task.delay(holdSeconds, function()
        if token == self.intensityToken and self.ambientRunning then
            self.boostUntil = 0
            self:SetAmbientIntensity(self.baseVolume, 2)
        end
    end)
end

function Audio:StopAmbient(seconds)
    self.ambientToken += 1
    self.ambientRunning = false
    self.currentAmbient = nil
    self.currentAmbientKey = nil
    self.intensityToken += 1
    self.boostUntil = 0
    for _, sound in ipairs(self.ambientSlots) do
        if sound.IsPlaying then
            self:_tween(sound, 0, seconds or FADE, function() sound:Stop() end)
        else
            sound:Stop()
        end
    end
end

function Audio:PlayExternalCue(layer, soundId, startSec, endSec, options)
    options = options or {}
    if not self.enabled or (type(soundId) ~= "number" and type(soundId) ~= "string") then return false end
    if type(startSec) ~= "number" or type(endSec) ~= "number"
        or startSec < 0 or endSec <= startSec or endSec - startSec > 420 then return false end
    local sound = self.cueSlots[layer]
    if not sound then return false end
    if (sound.IsPlaying or self.pendingCues[layer]) and options.replace ~= true then
        self:_status(layer, "busy", "higher priority sound already occupies this channel")
        return false
    end

    local token = (self.cueTokens[layer] or 0) + 1
    self.cueTokens[layer] = token
    self.pendingCues[layer] = nil
    sound:Stop()
    local contentId = "rbxassetid://" .. tostring(soundId)
    local ready = sound.SoundId == contentId and sound.IsLoaded
    sound.SoundId = contentId
    sound.PlaybackRegionsEnabled = true
    sound.PlaybackRegion = NumberRange.new(startSec, endSec)
    sound.Looped = false
    sound.Volume = 0

    local targetVolume = math.clamp(options.volume or 0.3, 0, 1)
    local fadeIn = math.clamp(options.fadeIn or 0.2, 0, (endSec - startSec) * 0.45)
    local fadeOut = math.clamp(options.fadeOut or 0.45, 0, (endSec - startSec) * 0.45)

    local function start()
        local timeLength = sound.TimeLength
        local actualEnd = math.min(endSec, timeLength)
        if timeLength <= startSec or actualEnd <= startSec then
            self:_status(layer, "invalid_region", string.format("TimeLength %.3f, region %.3f-%.3f", timeLength, startSec, endSec))
            warn(string.format("Stadium audio: %s region is outside asset TimeLength", layer))
            return
        end

        sound.PlaybackRegionsEnabled = true
        sound.PlaybackRegion = NumberRange.new(startSec, actualEnd)
        sound:Play()
        if not sound.IsPlaying then
            self:_status(layer, "play_failed", sound.SoundId)
            warn(string.format("Stadium audio: %s loaded but did not enter playback", layer))
            return
        end
        self:_status(layer, "playing", sound.SoundId)

        local duration = actualEnd - startSec
        local safeFadeOut = math.min(fadeOut, duration * 0.45)
        self:_tween(sound, targetVolume, fadeIn)
        task.delay(math.max(0, duration - safeFadeOut), function()
            if self.cueTokens[layer] ~= token then return end
            self:_tween(sound, 0, safeFadeOut, function()
                if self.cueTokens[layer] == token then
                    sound:Stop()
                    self:_status(layer, "ended", sound.SoundId)
                end
            end)
        end)
    end

    -- An already decoded asset plays on this frame instead of after a preload round trip.
    if ready then
        start()
        return true
    end

    self.pendingCues[layer] = true
    self:_status(layer, "loading", sound.SoundId)
    task.spawn(function()
        local loaded, loadError = pcall(function()
            ContentProvider:PreloadAsync({ sound })
        end)
        if self.cueTokens[layer] ~= token or not self.enabled then return end
        self.pendingCues[layer] = nil
        if not loaded or not sound.IsLoaded then
            local reason = loaded and "Sound.IsLoaded remained false" or loadError
            self:_status(layer, "load_failed", reason)
            warn(string.format("Stadium audio: %s failed to load (%s)", layer, tostring(reason)))
            return
        end
        start()
    end)
    return true
end

function Audio:PlayCue(layer, key, options)
    options = options or {}
    local asset, region = self:_region(key, options.regionIndex)
    if not asset then return false end
    return self:PlayExternalCue(layer, asset.soundId, region[1], region[2], options)
end

-- Plays accepted kicks and actual player-ball contacts; misses never reach this channel.
function Audio:PlayBallImpact(payload)
    payload = payload or {}
    if not self.enabled then return false end

    local now = os.clock()
    local sound = self.cueSlots.ball
    if not sound then return false end
    local isTouch = payload.impactType == "touch"
    -- A kick is the sound that matters: it cuts off a dribble touch, and the tail of an earlier
    -- kick (some clips last longer than a quick one-two).
    local preempt = not isTouch
        and (self.lastBallImpactWasTouch or now - self.lastBallImpactAt >= 0.13)
    if not preempt and (sound.IsPlaying or self.pendingCues.ball or now < self.ballBusyUntil
        or now - self.lastBallImpactAt < 0.13) then
        return false
    end
    local selections = isTouch and Catalog.BallTouchSelections or Catalog.BallImpactSelections
    local choiceCount = #selections
    if choiceCount == 0 then return false end

    local randomChoice = self.random:NextInteger(1, choiceCount)
    local sourceRegionIndex = selections[randomChoice]
    if choiceCount > 1 and sourceRegionIndex == self.lastBallImpactRegionIndex then
        sourceRegionIndex = selections[randomChoice % choiceCount + 1]
    end

    local asset = Catalog.Get("BallImpact")
    local region = asset and asset.regions[sourceRegionIndex]
    if not asset or not region then return false end

    local regionDuration = region[2] - region[1]
    local busyDuration = isTouch
        and math.max(0.18, regionDuration + 0.04)
        or math.max(0.22, regionDuration + 0.08)
    self.ballBusyUntil = now + busyDuration

    local ballSpeed = type(payload.ballSpeed) == "number" and math.max(0, payload.ballSpeed) or 0
    local minVolume, maxVolume = isTouch and 0.25 or 0.30, isTouch and 0.34 or 0.38
    local volume = minVolume + math.clamp(ballSpeed / 18, 0, 1) * (maxVolume - minVolume)
    local queued = self:PlayExternalCue("ball", asset.soundId, region[1], region[2], {
        volume = volume,
        fadeIn = 0.006,
        fadeOut = 0.03,
        replace = preempt,
    })
    if not queued then
        self.ballBusyUntil = now
        return false
    end

    self.lastBallImpactAt = now
    self.lastBallImpactWasTouch = isTouch
    self.lastBallImpactRegionIndex = sourceRegionIndex
    self:_status("ball", "queued", string.format(
        "asset=%d impact=%s sourceClip=%d region=%.3f-%.3f s volume=%.3f",
        asset.soundId, isTouch and "touch" or "kick", sourceRegionIndex, region[1], region[2], volume
    ))
    return true
end

function Audio:_acceptEvent(kind, payload)
    local eventId = payload and payload.eventId
    if eventId and self.seenIds[eventId] then return false end
    if eventId then
        self.seenIds[eventId] = true
        table.insert(self.seenQueue, eventId)
        if #self.seenQueue > 128 then
            self.seenIds[table.remove(self.seenQueue, 1)] = nil
        end
    end
    local now = os.clock()
    local cooldown = COOLDOWNS[kind] or 0
    if now - (self.lastEventAt[kind] or -math.huge) < cooldown then return false end
    self.lastEventAt[kind] = now
    return true
end

function Audio:HandleEvent(kind, payload)
    payload = payload or {}
    if kind == "matchSync" then
        return self:StartAmbient(BASE_AMBIENT)
    end
    if not self:_acceptEvent(kind, payload) then return false end
    if self.diagnostics then
        pcall(function() SoundService:SetAttribute("StadiumAudioLastEvent", kind) end)
    end

    if kind == "kickoffComplete" then
        self:_boost(0.32, 3.5, BOOST_PLAY)
        self:PlayCue("whistle", "Whistles", {
            volume = 0.38, fadeIn = 0.04, fadeOut = 0.3, replace = true,
        })
    elseif kind == "kickoffReset" then
        self:_boost(0.15, 4, BOOST_PLAY)
        -- The goal swell still occupies this channel; the fall takes it over.
        self:PlayCue("transition", "Falling", { volume = 0.13, fadeIn = 0.45, fadeOut = 0.9, replace = true })
    elseif kind == "kickoffTimeout" then
        self:_boost(0.29, 2.5, BOOST_WHISTLE)
        self:PlayCue("whistle", "Whistles", {
            volume = 0.40, fadeIn = 0.03, fadeOut = 0.35, replace = true,
        })
        self:PlayCue("transition", "Rising", { volume = 0.12, fadeIn = 0.4, fadeOut = 0.8 })
    elseif kind == "goalScored" then
        self:_boost(0.60, 7, BOOST_GOAL)
        local played = self:PlayCue("goal", "Sustained", {
            volume = 0.68, fadeIn = 0.18, fadeOut = 1.35, replace = true,
        })
        if not played then
            self:PlayCue("shot", "ShortReaction", {
                volume = 0.52, fadeIn = 0.12, fadeOut = 0.85, replace = true,
            })
        end
        self:PlayCue("transition", "Rising", {
            volume = 0.16, fadeIn = 0.45, fadeOut = 0.95, replace = true,
        })
    elseif kind == "shotOnTarget" then
        self:_boost(0.43, 3.2, BOOST_PLAY)
        self:PlayCue("shot", "ShortReaction", {
            volume = 0.42, fadeIn = 0.08, fadeOut = 0.65, replace = true,
        })
    elseif kind == "shotAttempt" then
        self:PlayCue("transition", "Rising", { volume = 0.16, fadeIn = 0.2, fadeOut = 0.7 })
    elseif kind == "fastBreak" then
        self:_boost(0.40, 3.4, BOOST_PLAY)
        self:PlayCue("transition", "Rising", { volume = 0.20, fadeIn = 0.25, fadeOut = 0.8 })
        self:PlayCue("reaction", "ShortReaction", { volume = 0.20, fadeIn = 0.2, fadeOut = 0.55 })
    elseif kind == "dangerousAttack" or kind == "boxThreat" then
        self:PlayCue("transition", "Rising", { volume = kind == "boxThreat" and 0.17 or 0.13, fadeIn = 0.3, fadeOut = 0.8 })
    elseif kind == "nearMiss" then
        self:_boost(0.38, 2.8, BOOST_PLAY)
        self:PlayCue("shot", "ShortReaction", {
            volume = 0.33, fadeIn = 0.12, fadeOut = 0.6, replace = true,
        })
    elseif kind == "sustainedPressure" then
        self:_boost(0.44, 4.8, BOOST_PLAY)
        self:PlayCue("reaction", "Sustained", { volume = 0.34, fadeIn = 0.45, fadeOut = 1.2 })
    elseif kind == "matchFinished" then
        self:_boost(0.50, 7, BOOST_GOAL)
        -- Time can run out in the middle of a move: the final whistle says why play stopped.
        self:PlayCue("whistle", "Whistles", {
            volume = 0.40, fadeIn = 0.03, fadeOut = 0.35, replace = true,
        })
        self:PlayCue("goal", "Sustained", {
            volume = 0.56, fadeIn = 0.35, fadeOut = 1.4, replace = true,
        })
    end
    return true
end

-- id is "master" or a category id ("ambient", "goal", "whistle", "ball", "crowd"); value is 0..1.
function Audio:SetMixVolume(id, value)
    local group = id == "master" and self.masterGroup or self.groups[id]
    if not group or type(value) ~= "number" or value ~= value then return false end
    group.Volume = math.clamp(value, 0, 1)
    return true
end

function Audio:SetEnabled(enabled)
    self.enabled = enabled == true
    if not self.enabled then
        self:StopAmbient(1)
        for layer, sound in pairs(self.cueSlots) do
            self.cueTokens[layer] = (self.cueTokens[layer] or 0) + 1
            self.pendingCues[layer] = nil
            sound:Stop()
            sound.Volume = 0
        end
    end
end

function Audio:Destroy()
    self:StopAmbient(0)
    for _, sound in pairs(self.cueSlots) do sound:Stop(); sound:Destroy() end
    for _, sound in ipairs(self.ambientSlots) do sound:Stop(); sound:Destroy() end
    self.masterGroup:Destroy()
end

return Audio
