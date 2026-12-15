-- Global waiting room: one shared room per server where up to eight players walk around and play
-- with a practice ball while they wait. Independent from the match (LabServer); it simulates only
-- while somebody is inside and sends traffic only to the people inside.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")

local lab = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
local remotes = lab:WaitForChild("Remotes")
local function isWhole(value)
	return type(value) == "number" and value == math.floor(value)
end

local function requireRemote(name, className)
	local remote = remotes:WaitForChild(name, 15)
	assert(remote and remote:IsA(className), string.format("Simple Soccer remote %s missing or invalid", name))
	return remote
end
local controlRemote = requireRemote("LobbyControl", "RemoteEvent")
local inputStream = requireRemote("LobbyInput", "UnreliableRemoteEvent")
local stateStream = requireRemote("LobbyState", "UnreliableRemoteEvent")
local stadiumCueRemote = requireRemote("StadiumCue", "UnreliableRemoteEvent")

local Profile = require(lab:WaitForChild("StadiumReference2D"))
local LobbyWorld = require(lab:WaitForChild("LobbyWorld"))
local BallSoundGate = require(lab:WaitForChild("BallSoundGate"))
local NetCodec = require(lab:WaitForChild("NetCodec"))
local NetServer = require(script.Parent:WaitForChild("NetServer"))
local Physics2D = require(script.Parent:WaitForChild("Physics2D"))
local LobbyRoom = require(script.Parent:WaitForChild("LobbyRoom"))
local EmoteStore = require(script.Parent:WaitForChild("EmoteStore"))

-- Studio runs session-only recents by design. Avoid touching DataStoreService there:
-- API access is disabled by default, and Studio can otherwise write to the live experience's store.
-- Published servers retain persistence across sessions.
local emoteDataStore
if not RunService:IsStudio() then
	local emoteStoreOk, result = pcall(function()
		return DataStoreService:GetDataStore("SimpleSoccerEmotes_v1")
	end)
	if emoteStoreOk then
		emoteDataStore = result
	else
		warn("Emote recents persistence unavailable; using session-only recents: " .. tostring(result))
	end
end
local emoteStore = EmoteStore.new({ store = emoteDataStore, emotes = LobbyWorld.Emotes })

local room = LobbyRoom.new({
	Core = Physics2D.MatchCore,
	Profile = Profile,
	LobbyWorld = LobbyWorld,
	Codec = NetCodec,
})
local network = NetServer.new()
network:epoch(LobbyWorld.Id, LobbyWorld.Round, 0)
local ballGate = BallSoundGate.new()

-- UserId -> Player for everyone inside the room: the only recipients of lobby traffic.
local participants = {}
local lastRequest = {}
local lastBeltRequest = {} -- UserId -> os.clock of the last treadmill speed request
local lastEmote = {}
local stepDt = 1 / Profile.Simulation.tickRate.value
local accumulator = 0
local MAX_CATCH_UP = 8
-- LabServer clears this during intermission so match participants can enter the shared waiting room.
-- It is restored when the next kickoff begins, which removes them from the room again.
local IN_MATCH = "SimpleSoccerInMatch"

-- Server-owned lobby soundtrack. Sound instances replicate from SoundService, so every client
-- follows the same shuffled playlist; clients playing a match mute only their local music group.
local MUSIC_VOLUME = 0.10
local MUSIC_CROSSFADE = 2.4
local MUSIC_PRELOAD_TIMEOUT = 20
local MUSIC_TRACKS = {
	{ soundId = 140478223956093, name = "LobbyMusic_1" },
	{ soundId = 72812971093957, name = "LobbyMusic_2" },
	{ soundId = 74253903566892, name = "LobbyMusic_3" },
	{ soundId = 138093472752444, name = "LobbyMusic_4" },
}
local musicGroup = SoundService:FindFirstChild("SimpleSoccerLobbyMusic")
if not musicGroup then
	musicGroup = Instance.new("SoundGroup")
	musicGroup.Name = "SimpleSoccerLobbyMusic"
	musicGroup.Volume = 1
	musicGroup.Parent = SoundService
end
local musicSlots = {}
for slotIndex, suffix in ipairs({ "A", "B" }) do
	local sound = SoundService:FindFirstChild("SimpleSoccerLobbyMusic_" .. suffix)
	if not sound then
		sound = Instance.new("Sound")
		sound.Name = "SimpleSoccerLobbyMusic_" .. suffix
		sound.Parent = SoundService
	end
	sound.SoundGroup = musicGroup
	sound.Volume = 0
	sound.Looped = false
	musicSlots[slotIndex] = sound
end

local randomMusic = Random.new()
local musicBag = {}
local lastMusicId = nil
local musicTweens = {}
local musicRunning = false
local musicToken = 0

local function nextMusicTrack()
	if #musicBag == 0 then
		for index = 1, #MUSIC_TRACKS do
			musicBag[index] = index
		end
		for index = #musicBag, 2, -1 do
			local swapIndex = randomMusic:NextInteger(1, index)
			musicBag[index], musicBag[swapIndex] = musicBag[swapIndex], musicBag[index]
		end
		if #musicBag > 1 and MUSIC_TRACKS[musicBag[1]].soundId == lastMusicId then
			musicBag[1], musicBag[2] = musicBag[2], musicBag[1]
		end
	end
	local track = MUSIC_TRACKS[table.remove(musicBag, 1)]
	lastMusicId = track.soundId
	return track
end

local function cancelMusicTween(sound)
	local tween = musicTweens[sound]
	if tween then
		musicTweens[sound] = nil
		tween:Cancel()
	end
end

local function fadeMusic(sound, volume, duration, onComplete)
	cancelMusicTween(sound)
	if duration <= 0 then
		sound.Volume = volume
		if onComplete then onComplete() end
		return
	end
	local tween = TweenService:Create(
		sound,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
		{ Volume = volume }
	)
	musicTweens[sound] = tween
	tween.Completed:Connect(function(state)
		if musicTweens[sound] == tween then
			musicTweens[sound] = nil
			if state == Enum.PlaybackState.Completed and onComplete then onComplete() end
		end
	end)
	tween:Play()
end

local function preloadMusic(sound, track, token)
	cancelMusicTween(sound)
	sound:Stop()
	sound.SoundId = "rbxassetid://" .. tostring(track.soundId)
	sound.Volume = 0
	sound.Looped = false
	local result = { done = false, loaded = false }
	task.spawn(function()
		local ok, failure = pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
		result.loaded = ok and sound.IsLoaded and token == musicToken
		result.failure = ok and (not sound.IsLoaded and "asset did not load") or failure
		result.done = true
	end)
	return result
end

local function waitForMusicLoad(result, token)
	local deadline = os.clock() + MUSIC_PRELOAD_TIMEOUT
	while not result.done and token == musicToken and musicRunning and os.clock() < deadline do
		task.wait(0.1)
	end
	return result.done and result.loaded and token == musicToken and musicRunning
end

local function runMusicPlaylist(token)
	local activeIndex = nil
	local pendingIndex = 1
	local pendingTrack = nextMusicTrack()
	local pendingLoad = preloadMusic(musicSlots[pendingIndex], pendingTrack, token)

	while token == musicToken and musicRunning do
		if not waitForMusicLoad(pendingLoad, token) then
			if token ~= musicToken or not musicRunning then return end
			warn(string.format(
				"Lobby music: could not load %s (%s); skipping it",
				pendingTrack.name,
				tostring(pendingLoad.failure or "load timed out")
			))
			pendingTrack = nextMusicTrack()
			pendingLoad = preloadMusic(musicSlots[pendingIndex], pendingTrack, token)
			continue
		end

		local nextSound = musicSlots[pendingIndex]
		local activeSound = activeIndex and musicSlots[activeIndex] or nil
		if activeSound and activeSound.IsPlaying then
			local remaining = math.max(0, activeSound.TimeLength - activeSound.TimePosition)
			while remaining > MUSIC_CROSSFADE and token == musicToken and musicRunning do
				task.wait(math.min(0.25, remaining - MUSIC_CROSSFADE))
				remaining = math.max(0, activeSound.TimeLength - activeSound.TimePosition)
			end
		end
		if token ~= musicToken or not musicRunning then return end

		nextSound.TimePosition = 0
		nextSound:Play()
		if not nextSound.IsPlaying then
			warn("Lobby music: loaded track did not start: " .. pendingTrack.name)
			pendingTrack = nextMusicTrack()
			pendingLoad = preloadMusic(nextSound, pendingTrack, token)
			continue
		end

		if activeSound and activeSound.IsPlaying then
			local remaining = math.max(0, activeSound.TimeLength - activeSound.TimePosition)
			local fadeDuration = math.min(MUSIC_CROSSFADE, remaining, nextSound.TimeLength * 0.25)
			if fadeDuration > 0 then
				fadeMusic(activeSound, 0, fadeDuration, function() activeSound:Stop() end)
				fadeMusic(nextSound, MUSIC_VOLUME, fadeDuration)
				task.wait(fadeDuration)
			else
				activeSound:Stop()
				nextSound.Volume = MUSIC_VOLUME
			end
		else
			fadeMusic(nextSound, MUSIC_VOLUME, 1.5)
		end
		if token ~= musicToken or not musicRunning then return end

		activeIndex = pendingIndex
		pendingIndex = activeIndex == 1 and 2 or 1
		pendingTrack = nextMusicTrack()
		pendingLoad = preloadMusic(musicSlots[pendingIndex], pendingTrack, token)

		local playingSound = musicSlots[activeIndex]
		while playingSound.IsPlaying and token == musicToken and musicRunning do
			local remaining = math.max(0, playingSound.TimeLength - playingSound.TimePosition)
			if remaining <= MUSIC_CROSSFADE then break end
			task.wait(math.min(0.25, remaining - MUSIC_CROSSFADE))
		end
	end
end

local function stopBackgroundMusic()
	if not musicRunning then return end
	musicRunning = false
	musicToken += 1
	for _, sound in ipairs(musicSlots) do
		cancelMusicTween(sound)
		sound.Volume = 0
		sound:Stop()
	end
end

local function refreshBackgroundMusic(excludedPlayer)
	local hasLobbyListener = false
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= excludedPlayer and player:GetAttribute(IN_MATCH) ~= true
			and player:GetAttribute("SimpleSoccerWatchingMatch") ~= true then
			hasLobbyListener = true
			break
		end
	end
	if hasLobbyListener == musicRunning then return end
	if hasLobbyListener then
		musicRunning = true
		musicToken += 1
		task.spawn(runMusicPlaylist, musicToken)
	else
		stopBackgroundMusic()
	end
end


local function sendToRoom(remote, ...)
	for _, player in participants do
		remote:FireClient(player, ...)
	end
end

local function ackOf(slot)
	local queue = network.queues[slot]
	return queue and queue.ack or 0
end

local function sendReliable(player)
	controlRemote:FireClient(player, "snapshot", room:snapshot(ackOf))
end

local function leave(player, reason)
	local slot = room:leave(player.UserId)
	participants[player.UserId] = nil
	lastRequest[player.UserId] = nil
	lastBeltRequest[player.UserId] = nil
	lastEmote[player.UserId] = nil
	if slot then
		network:release(slot)
		-- Owners changed: the next publish sends everyone the reliable roster again.
		network.lastControlKey = nil
	end
	if reason and player.Parent then
		controlRemote:FireClient(player, reason)
	end
	return slot
end

local function throttled(player)
	local now = os.clock()
	if now - (lastRequest[player.UserId] or -1) < 0.25 then
		return true
	end
	lastRequest[player.UserId] = now
	return false
end

controlRemote.OnServerEvent:Connect(function(player, kind, value)
	if kind == "emote" then
		-- GESTOS panel: only the position in the shared list is accepted, from someone inside the room, about once
		-- per second. Everybody in the room (the sender too) gets "emote", userId, position.
		local now = os.clock()
		if not isWhole(value) or not LobbyWorld.Emotes[value] or not room:slotOf(player.UserId)
			or now - (lastEmote[player.UserId] or -1) < 0.6 then
			return
		end
		lastEmote[player.UserId] = now
		sendToRoom(controlRemote, "emote", player.UserId, value)
		task.spawn(function()
			emoteStore:record(player.UserId, value)
		end)
		return
	end
	if kind == "belt" then
		-- E / Q on the treadmill: +1 or -1 level, only from a runner standing on it, at most ~12 per second.
		local now = os.clock()
		if value ~= 1 and value ~= -1 or now - (lastBeltRequest[player.UserId] or -1) < 0.08 then
			return
		end
		lastBeltRequest[player.UserId] = now
		local level = room:changeBelt(player.UserId, value)
		if level then
			sendToRoom(controlRemote, "belt", level)
		end
		return
	end
	if kind == "enter" then
		if throttled(player) then
			return
		end
		if player:GetAttribute(IN_MATCH) == true then
			controlRemote:FireClient(player, "busy")
			return
		end
		local known = room:slotOf(player.UserId)
		local slot = room:join(player.UserId)
		if not slot then
			controlRemote:FireClient(player, "full")
			return
		end
		participants[player.UserId] = player
		if not known then
			-- A fresh arrival starts with clean input state and the roster is re-sent to all.
			network:release(slot)
			network.lastControlKey = nil
		end
		controlRemote:FireClient(player, "entered", slot)
		controlRemote:FireClient(player, "belt", room.beltLevel)
		-- Saved recent emoji (loaded once from the DataStore, then cached).
		task.spawn(function()
			local recent = emoteStore:load(player.UserId)
			if player.Parent then
				controlRemote:FireClient(player, "recents", recent)
			end
		end)
		sendReliable(player)
	elseif kind == "leave" then
		if room:slotOf(player.UserId) then
			leave(player, "left")
		end
	elseif kind == "ready" then
		-- The client finished building its view: send the roster once more so it can decode states.
		if room:slotOf(player.UserId) then
			sendReliable(player)
		end
	end
end)

inputStream.OnServerEvent:Connect(function(player, bytes)
	local slot = room:slotOf(player.UserId)
	if slot and typeof(bytes) == "buffer" then
		network:receive(slot, bytes, room.world.tick)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	leave(player)
	refreshBackgroundMusic(player)
	task.spawn(function()
		emoteStore:release(player.UserId)
	end)
end)

game:BindToClose(function()
	emoteStore:flushAll()
end)

-- A player who joined the match leaves the room automatically.
local function watch(player)
	player:GetAttributeChangedSignal(IN_MATCH):Connect(function()
		if player:GetAttribute(IN_MATCH) == true and room:slotOf(player.UserId) then
			leave(player, "left")
		end
		refreshBackgroundMusic()
	end)
	player:GetAttributeChangedSignal("SimpleSoccerWatchingMatch"):Connect(refreshBackgroundMusic)
	task.defer(refreshBackgroundMusic)
end
Players.PlayerAdded:Connect(watch)
for _, player in Players:GetPlayers() do
	watch(player)
end
refreshBackgroundMusic()

-- Ball sounds reuse the stadium cue channel and the same audibility gate as the match.
local function publishBallSounds(result)
	local ball, tick = room.ball, room.world.tick
	for _, event in ipairs(result.physicsEvents) do
		if event.kind == "kick" and event.targetId == ball.id then
			if ballGate:Kick(tick) then
				sendToRoom(stadiumCueRemote, true, math.sqrt(ball.vx * ball.vx + ball.vy * ball.vy))
			end
		elseif event.kind == "discContact" then
			local playerId
			if event.discA == ball.id and type(event.discB) == "number" then
				playerId = event.discB
			elseif event.discB == ball.id and type(event.discA) == "number" then
				playerId = event.discA
			end
			if playerId then
				local approach = math.max(0, -(event.normalSpeedBefore or 0))
				local speed = math.sqrt(ball.vx * ball.vx + ball.vy * ball.vy)
				if ballGate:Touch(playerId, tick, approach, speed) then
					sendToRoom(stadiumCueRemote, false, speed)
				end
			end
		end
	end
end

RunService.Heartbeat:Connect(function(dt)
	if room:count() == 0 then
		accumulator = 0
		return
	end
	accumulator = math.min(accumulator + dt, stepDt * MAX_CATCH_UP)
	local iterations = 0
	while accumulator >= stepDt and iterations < MAX_CATCH_UP do
		accumulator -= stepDt
		iterations += 1
		network:epoch(LobbyWorld.Id, LobbyWorld.Round, room.world.tick)
		local inputs = network:consume(room.world.tick + 1)
		local result = room:step(inputs)
		publishBallSounds(result)
		if result.beltLevel then
			sendToRoom(controlRemote, "belt", result.beltLevel)
		end
	end
	if iterations >= MAX_CATCH_UP and accumulator >= stepDt then
		accumulator = 0
	end
	-- The stream runs at 30 Hz: build the snapshot only when it is due.
	if iterations > 0 and room.world.tick - network.lastStateTick >= 2 then
		network:publish(room:snapshot(ackOf), function(snapshot)
			sendToRoom(controlRemote, "snapshot", snapshot)
		end, function(bytes)
			sendToRoom(stateStream, bytes)
		end)
	end
end)
