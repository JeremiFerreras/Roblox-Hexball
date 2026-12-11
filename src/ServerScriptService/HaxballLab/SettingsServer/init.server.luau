-- Saves and restores each player's settings (Configuración) across sessions.
-- Protocol on the SettingsSync RemoteEvent:
--   client -> server  "hello"        the client is ready; the server answers "load"
--   server -> client  "load", data   the saved settings (a sanitized table) or nil when there are none
--   client -> server  "save", data   the current settings; only accepted after "hello", sanitized, rate limited
-- Studio runs session-only by design: DataStore access is off by default there and Studio could otherwise
-- write to the live experience's store. Published servers keep the settings between visits.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local lab = ReplicatedStorage:WaitForChild("SimpleSoccerGame")
local remote = lab:WaitForChild("Remotes"):WaitForChild("SettingsSync", 15)
assert(remote and remote:IsA("RemoteEvent"), "Simple Soccer remote SettingsSync missing or invalid")

local SettingsModel = require(lab:WaitForChild("SettingsModel"))
local SettingsStore = require(script.Parent:WaitForChild("SettingsStore"))

local dataStore
if not RunService:IsStudio() then
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore("SimpleSoccerSettings_v1")
	end)
	if ok then
		dataStore = result
	else
		warn("Settings persistence unavailable; using session-only settings: " .. tostring(result))
	end
end
local store = SettingsStore.new({ store = dataStore, sanitize = SettingsModel.sanitize })

local MIN_SAVE_GAP = 0.25
local greeted = {} -- userId -> true once the client said hello and got its data
local lastSave = {}

remote.OnServerEvent:Connect(function(player, kind, data)
	local userId = player.UserId
	if kind == "hello" then
		if greeted[userId] then
			return
		end
		greeted[userId] = true
		task.spawn(function()
			local saved = store:load(userId)
			if player.Parent then
				remote:FireClient(player, "load", saved)
			end
		end)
	elseif kind == "save" then
		local now = os.clock()
		if not greeted[userId] or type(data) ~= "table" or now - (lastSave[userId] or -1) < MIN_SAVE_GAP then
			return
		end
		lastSave[userId] = now
		task.spawn(function()
			store:record(userId, data)
		end)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local userId = player.UserId
	greeted[userId] = nil
	lastSave[userId] = nil
	task.spawn(function()
		store:release(userId)
	end)
end)

game:BindToClose(function()
	store:flushAll()
end)
