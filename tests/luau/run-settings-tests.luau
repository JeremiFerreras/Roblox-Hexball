-- Settings persistence: SettingsModel save/load/sanitize, SettingsStore and the renderer's heading memory.
local SettingsModel = require("../../src/ReplicatedStorage/HaxballLab/SettingsModel")
local SettingsStore = require("../../src/ServerScriptService/HaxballLab/SettingsStore")

local passed, failed = 0, 0
local function check(name, ok)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name) end
end

-- Model: flags -------------------------------------------------------------------------------------------
do
	local model = SettingsModel.new()
	check("aim arc starts on", model:getFlag("aimArc") == true)
	check("ball trail starts on", model:getFlag("ballTrail") == true)
	local seen = {}
	model:subscribeFlag("aimArc", function(on) table.insert(seen, on) end)
	check("subscribing reports the current value at once", #seen == 1 and seen[1] == true)
	check("toggling reports the change", model:setFlag("aimArc", false) == true and seen[2] == false)
	check("setting the same value again is not a change", model:setFlag("aimArc", false) == false)
	check("unknown flags and non-booleans are rejected", model:setFlag("nope", true) == false and model:setFlag("aimArc", "yes") == false)
	local trailSeen = {}
	model:subscribeFlag("ballTrail", function(on) table.insert(trailSeen, on) end)
	check("ball trail setting notifies and toggles", trailSeen[1] == true and model:setFlag("ballTrail", false) == true and trailSeen[2] == false)
end

-- Model: change notifications ----------------------------------------------------------------------------
do
	local model = SettingsModel.new()
	local changes = 0
	model:onChanged(function() changes += 1 end)
	model:set("master", 0.5)
	model:set("master", 0.5)
	model:setTeamPreference("redBlue")
	model:setShowPing(true)
	model:setFlag("aimArc", false)
	model:setFlag("ballTrail", false)
	model:setTouch("opacity", 0.6)
	model:setTouchPosition("kick", 0.8, 0.7)
	check("each real change notifies once, repeats do not", changes == 7)
end

-- Model: touch layout --------------------------------------------------------------------------------------
do
	local model = SettingsModel.new()
	check("touch defaults", model:getTouch("stickScale") == 1 and model:getTouch("kickScale") == 1 and model:getTouch("opacity") == 1)
	model:setTouch("stickScale", 9)
	model:setTouch("opacity", 0)
	check("touch values are clamped to their range", model:getTouch("stickScale") == 1.6 and model:getTouch("opacity") == 0.3)
	model:setTouch("kickScale", 1.07)
	check("touch values snap to the step", math.abs(model:getTouch("kickScale") - 1.05) < 1e-9)
	check("unknown touch key is rejected", model:setTouch("bogus", 1) == false)
	check("positions start automatic", select(1, model:getTouchPosition("stick")) == nil)
	model:setTouchPosition("stick", 2, -1)
	local x, y = model:getTouchPosition("stick")
	check("positions are clamped to the screen", x == 0.95 and y == 0.05)
	check("bad positions are rejected", model:setTouchPosition("stick", "a", 0.5) == false and model:setTouchPosition("bogus", 0.5, 0.5) == false)
	local calls = 0
	model:subscribeTouch(function() calls += 1 end)
	model:resetTouch()
	check("reset restores defaults and automatic positions", model:getTouch("stickScale") == 1 and select(1, model:getTouchPosition("stick")) == nil and calls == 2)
	check("resetting twice changes nothing", model:resetTouch() == false)
	local edits = 0
	model:onTouchEdit(function() edits += 1 end)
	model:requestTouchEdit()
	check("the editor request reaches its listener", edits == 1)
end

-- Model: sanitize / serialize / applySaved ---------------------------------------------------------------
do
	check("non-tables are rejected", SettingsModel.sanitize(nil) == nil and SettingsModel.sanitize("x") == nil and SettingsModel.sanitize(5) == nil)
	local dirty = {
		volumes = { master = 7, goal = -2, hacker = 1, ambient = "loud", crowd = 0 / 0 },
		team = "purple", showPing = "yes", showVersion = true,
		flags = { aimArc = false, ballTrail = true, evil = true },
		touch = { stickScale = 99, opacity = 0.65, kick = { x = 5, y = 0.5 }, stick = { x = "a", y = 1 } },
		extra = { deep = {} },
	}
	local clean = SettingsModel.sanitize(dirty)
	check("volumes are clamped and unknown or invalid ones dropped", clean.volumes.master == 1 and clean.volumes.goal == 0 and clean.volumes.hacker == nil and clean.volumes.ambient == nil and clean.volumes.crowd == nil)
	check("invalid team and non-boolean flags are dropped", clean.team == nil and clean.showPing == nil and clean.showVersion == true)
	check("only known flags survive", clean.flags.aimArc == false and clean.flags.ballTrail == true and clean.flags.evil == nil)
	check("touch values are clamped, positions validated", clean.touch.stickScale == 1.6 and math.abs(clean.touch.opacity - 0.65) < 1e-9 and clean.touch.kick.x == 0.95 and clean.touch.stick == nil)
	check("unknown top-level keys are dropped", clean.extra == nil and clean.v == SettingsModel.SavedVersion)

	local model = SettingsModel.new()
	model:set("master", 0.4)
	model:set("goal", 0.25)
	model:setTeamPreference("blackWhite")
	model:setShowPing(true)
	model:setFlag("aimArc", false)
	model:setFlag("ballTrail", false)
	model:setTouch("stickScale", 1.3)
	model:setTouchPosition("kick", 0.82, 0.74)
	local saved = model:serialize()
	local roundTrip = SettingsModel.sanitize(saved)
	check("a serialized model passes sanitize unchanged", roundTrip.volumes.master == 0.4 and roundTrip.team == "blackWhite" and roundTrip.touch.kick.x == 0.82 and roundTrip.flags.aimArc == false and roundTrip.flags.ballTrail == false)

	local fresh = SettingsModel.new()
	local saves, volumeEvents = 0, {}
	fresh:onChanged(function() saves += 1 end)
	fresh:subscribe(function(id, value) volumeEvents[id] = value end)
	check("applying saved data succeeds", fresh:applySaved(saved) == true)
	check("everything comes back", fresh:get("master") == 0.4 and fresh:get("goal") == 0.25 and fresh:getTeamPreference() == "blackWhite" and fresh:getShowPing() == true and fresh:getFlag("aimArc") == false and fresh:getFlag("ballTrail") == false and fresh:getTouch("stickScale") == 1.3)
	local kx, ky = fresh:getTouchPosition("kick")
	check("positions come back", kx == 0.82 and ky == 0.74)
	check("listeners hear the loaded values (the audio mix updates)", volumeEvents.master == 0.4 and volumeEvents.goal == 0.25)
	check("loading does not trigger a save", saves == 0)
	check("bad data is refused without touching anything", fresh:applySaved("garbage") == false and fresh:get("master") == 0.4)
	fresh:set("master", 0.9)
	check("later changes save again", saves == 1)
	local partial = SettingsModel.new()
	partial:applySaved({ volumes = { master = 0.2 } })
	check("partial data leaves the rest at its defaults", partial:get("master") == 0.2 and partial:get("goal") == 1 and partial:getFlag("aimArc") == true and partial:getFlag("ballTrail") == true)
end

-- Store ----------------------------------------------------------------------------------------------------
local function fakeStore(initial, failRead, failWrite)
	local data = initial or {}
	local store = { writes = 0, data = data }
	function store:GetAsync(key) if failRead then error("down") end return data[key] end
	function store:UpdateAsync(key, transform) if failWrite then error("full") end self.writes += 1 data[key] = transform(data[key]) end
	return store
end
local scheduled = {}
local function make(store)
	scheduled = {}
	return SettingsStore.new({ store = store, sanitize = SettingsModel.sanitize, schedule = function(_, fn) table.insert(scheduled, fn) end, wait = function() end, warn = function() end })
end
do
	local s = make(fakeStore({ ["player:1"] = { volumes = { master = 0.3, x = 1 }, showPing = true } }))
	local loaded = s:load(1)
	check("saved settings come back sanitized", loaded and loaded.volumes.master == 0.3 and loaded.volumes.x == nil and loaded.showPing == true)
	check("a stranger has nothing saved", s:load(2) == nil)
end
do
	local store = fakeStore()
	local s = make(store)
	check("garbage from a client is refused", s:record(1, "x") == false and s:record(1, nil) == false)
	s:record(1, { volumes = { master = 0.5 } })
	s:record(1, { volumes = { master = 0.6 } })
	check("several saves queue one delayed write", #scheduled == 1 and store.writes == 0)
	scheduled[1]()
	check("the delayed write stores the latest sanitized data", store.writes == 1 and store.data["player:1"].volumes.master == 0.6)
	s:record(1, { team = "redBlue" })
	s:release(1)
	check("leaving saves pending changes and forgets the player", store.writes == 2 and store.data["player:1"].team == "redBlue" and s.entries[1] == nil)
end
do
	local store = fakeStore({ ["player:1"] = { team = "redBlue" } }, true)
	local s = make(store)
	check("a failed read starts empty", s:load(1) == nil)
	s:record(1, { team = "blackWhite" })
	s:release(1)
	check("and never overwrites what was saved", store.writes == 0 and store.data["player:1"].team == "redBlue")
end
do
	local store = fakeStore(nil, false, true)
	local s = make(store)
	s:record(1, { team = "both" })
	check("a failed write stays pending", s:flush(1) == false and s.entries[1].dirty == true)
	local offline = make(nil)
	offline:record(1, { team = "both" })
	check("without a DataStore it works for the session", offline:load(1).team == "both" and offline:flush(1) == false)
end

-- Control bindings -----------------------------------------------------------------------------------------
do
	local model = SettingsModel.new()
	check("keyboard defaults", model:getBinding("keyboard", "kick") == "X" and model:getBinding("keyboard", "scoreboard") == "Tab" and model:getBinding("keyboard", "moveUp") == "W")
	check("gamepad defaults keep A/X and add the triggers", model:getBinding("gamepad", "kick") == "ButtonA" and model:getBinding("gamepad", "kickAlt") == "ButtonX" and model:getBinding("gamepad", "kickTrigger") == "ButtonR2" and model:getBinding("gamepad", "scoreboard") == "ButtonL2")
	local notified = 0
	model:subscribeBindings(function() notified += 1 end)
	local saves = 0
	model:onChanged(function() saves += 1 end)
	local ok, swapped = model:setBinding("keyboard", "kick", "Space")
	check("a free key is simply assigned", ok and swapped == nil and model:getBinding("keyboard", "kick") == "Space" and notified == 2 and saves == 1)
	ok, swapped = model:setBinding("keyboard", "shop", "W")
	check("a key in use swaps with its owner", ok and swapped == "moveUp" and model:getBinding("keyboard", "shop") == "W" and model:getBinding("keyboard", "moveUp") == "Z")
	local seen = {}
	local unique = true
	for _, action in ipairs(SettingsModel.ControlActions.keyboard) do
		local key = model:getBinding("keyboard", action.id)
		if seen[key] then unique = false end
		seen[key] = true
	end
	check("no key is ever used by two actions", unique)
	check("reserved keys are refused", select(2, model:setBinding("keyboard", "kick", "Escape")) == "not-allowed" and select(2, model:setBinding("gamepad", "kick", "ButtonB")) == "not-allowed" and select(2, model:setBinding("gamepad", "kick", "DPadUp")) == "not-allowed")
	check("keyboard keys do not go to the gamepad and the other way round", model:setBinding("gamepad", "kick", "Space") == false and model:setBinding("keyboard", "kick", "ButtonA") == false)
	check("unknown actions and devices are refused", select(2, model:setBinding("keyboard", "dance", "G")) == "unknown-action" and select(2, model:setBinding("touch", "kick", "G")) == "unknown-action")
	check("assigning the same key again changes nothing", select(1, model:setBinding("keyboard", "kick", "Space")) == true and saves == 2)
	check("a trigger can take a button", select(1, model:setBinding("gamepad", "scoreboard", "ButtonSelect")) and model:getBinding("gamepad", "scoreboard") == "ButtonSelect")
	check("reset restores one device only", model:resetBindings("keyboard") and model:getBinding("keyboard", "kick") == "X" and model:getBinding("gamepad", "scoreboard") == "ButtonSelect")
	check("resetting defaults again changes nothing", model:resetBindings("keyboard") == false)

	model:setBinding("keyboard", "scoreboard", "G")
	model:setBinding("gamepad", "kickTrigger", "ButtonL1")
	local saved = SettingsModel.sanitize(model:serialize())
	check("bindings survive serialize and sanitize", saved.bindings.keyboard.scoreboard == "G" and saved.bindings.gamepad.kickTrigger == "ButtonL1")
	local fresh = SettingsModel.new()
	local freshSaves = 0
	fresh:onChanged(function() freshSaves += 1 end)
	fresh:applySaved(model:serialize())
	check("applying restores them without saving again", fresh:getBinding("keyboard", "scoreboard") == "G" and fresh:getBinding("gamepad", "kickTrigger") == "ButtonL1" and freshSaves == 0)

	local clash = SettingsModel.new()
	clash:applySaved({ bindings = { keyboard = { kick = "W", moveUp = "W" }, gamepad = { kick = "ButtonB", scoreboard = "ButtonR1" } } })
	check("saved data that uses a key twice is ignored for that device", clash:getBinding("keyboard", "kick") == "X" and clash:getBinding("keyboard", "moveUp") == "W")
	check("invalid saved keys fall back to the defaults, valid ones apply", clash:getBinding("gamepad", "kick") == "ButtonA" and clash:getBinding("gamepad", "scoreboard") == "ButtonR1")
	local partial = SettingsModel.new()
	partial:applySaved({ bindings = { keyboard = { scoreboard = "H" } } })
	check("an old save without the new actions keeps their defaults", partial:getBinding("keyboard", "scoreboard") == "H" and partial:getBinding("keyboard", "kick") == "X")
	check("garbage bindings are dropped by sanitize", SettingsModel.sanitize({ bindings = { keyboard = { kick = 5, shop = {} }, pad = { kick = "ButtonA" } } }).bindings.keyboard.kick == nil)
	check("key labels read well", SettingsModel.keyLabel("Tab") == "TAB" and SettingsModel.keyLabel("ButtonR2") == "R2" and SettingsModel.keyLabel("Zero") == "0" and SettingsModel.keyLabel("X") == "X")
end

print(string.format("settings tests: %d passed, %d failed", passed, failed))
if failed > 0 then error("settings tests failed") end
