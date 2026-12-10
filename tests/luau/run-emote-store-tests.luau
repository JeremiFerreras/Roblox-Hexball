local EmoteStore = require("../../src/ServerScriptService/HaxballLab/EmoteStore")
local passed, failed = 0, 0
local function check(name, ok)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name) end
end
local emotes = { "A", "B", "C", "D", "E", "F", "G", "H" }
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
	return EmoteStore.new({ store = store, emotes = emotes, schedule = function(_, fn) table.insert(scheduled, fn) end, wait = function() end, warn = function() end })
end

do
	local s = make(fakeStore({ ["player:1"] = { recent = { "C", "A", "Z", "C", "B" } } }))
	local list = s:load(1)
	check("saved symbols come back as list positions; unknown and repeated ones are dropped", #list == 3 and list[1] == 3 and list[2] == 1 and list[3] == 2)
	check("a stranger starts with nothing", #s:load(2) == 0)
end
do
	local store = fakeStore()
	local s = make(store)
	s:record(1, 2)
	s:record(1, 5)
	s:record(1, 2)
	check("the last used goes first and repeats move to the front", table.concat(s:load(1), ",") == "2,5")
	check("spamming queues a single delayed save", #scheduled == 1 and store.writes == 0)
	scheduled[1]()
	check("the delayed save stores the symbols, not positions", store.writes == 1 and table.concat(store.data["player:1"].recent, ",") == "B,E")
	s:record(1, 7)
	s:release(1)
	check("leaving saves pending changes", store.writes == 2 and store.data["player:1"].recent[1] == "G")
	check("and forgets the player", s.entries[1] == nil)
	for index = 1, 8 do s:record(3, index) end
	check("only the last six are kept", #s:load(3) == EmoteStore.Slots and s:load(3)[1] == 8)
	s:record(3, 99)
	check("a position outside the list is ignored", s:load(3)[1] == 8)
end
do
	local store = fakeStore({ ["player:1"] = { recent = { "A" } } }, true)
	local s = make(store)
	check("a failed read starts empty", #s:load(1) == 0)
	s:record(1, 4)
	s:release(1)
	check("and never overwrites what was saved", store.writes == 0 and store.data["player:1"].recent[1] == "A")
end
do
	local store = fakeStore(nil, false, true)
	local s = make(store)
	s:record(1, 4)
	check("a failed write keeps the change pending for the next try", s:flush(1) == false and s.entries[1].dirty == true)
	local offline = make(nil)
	offline:record(1, 4)
	check("without a DataStore it works for the session", offline:load(1)[1] == 4 and offline:flush(1) == false)
end
print(string.format("EMOTE_STORE_TESTS %s passed=%d failed=%d", failed == 0 and "OK" or "FAIL", passed, failed))
if failed > 0 then error("failed") end
