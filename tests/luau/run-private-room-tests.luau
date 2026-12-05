-- Headless checks for private rooms and the cross-server return (Phases 5 and 6).
--   luau tests/luau/run-private-room-tests.luau
local Service = require("../../src/ServerScriptService/HaxballLab/PrivateRoomService")
local Directory = require("../../src/ServerScriptService/HaxballLab/RejoinDirectory")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local clock = 1000
local values, broken = {}, false
local store = {
	set = function(key, value, ttl)
		assert(not broken, "store down")
		values[key] = { value = value, expires = clock + ttl }
	end,
	get = function(key)
		assert(not broken, "store down")
		local entry = values[key]
		return entry and clock < entry.expires and entry.value or nil
	end,
	remove = function(key)
		values[key] = nil
	end,
}
local sent, reserved, canSend, friends = {}, 0, true, {}
local seed = 0
local service = Service.new({
	store = store,
	reserve = function()
		reserved += 1
		return "access-" .. reserved, "server-" .. reserved
	end,
	send = function(player, destination)
		if canSend then
			table.insert(sent, { userId = player.UserId, destination = destination })
		end
		return canSend
	end,
	isFriend = function(player, ownerId)
		return friends[player.UserId .. ":" .. ownerId] == true
	end,
	now = function() return clock end,
	random = function(n)
		seed = (seed * 31 + 17) % 100003
		return seed % n + 1
	end,
})
local function user(id) return { UserId = id } end

local ok, why = service:create(user(1), { friendsOnly = false })
check("a private room needs friends only, a password or both", not ok and why == "private-needs-lock")
ok, why = service:create(user(1), { password = "abc" })
check("too short a password is refused", not ok and why == "bad-password")
ok, why = service:create(user(1), { password = 42 })
check("a password that is not text is refused", not ok and why == "bad-request")

local made
ok, made = service:create(user(1), { password = "gol-1234" })
check("a password room is reserved and its creator sent there", ok and #made.code == 6
	and sent[1].userId == 1 and sent[1].destination.accessCode == "access-1")
local record = values["code:" .. made.code].value
check("the typed password is not stored", record.passwordHash ~= nil and record.passwordHash ~= "gol-1234"
	and record.password == nil)
ok, why = service:create(user(1), { password = "gol-1234" })
check("rooms cannot be made in a burst", not ok and why == "too-fast")

ok, why = service:join(user(2), made.code, "mal")
check("a wrong password does not get in", not ok and why == "wrong-password" and #sent == 1)
ok = service:join(user(2), " " .. string.lower(made.code) .. " ", "gol-1234")
check("the right password gets in, however the code is typed", ok and sent[2].userId == 2)
check("the arrival is admitted on that server only", service:arrive("server-1", 2) ~= nil
	and service:arrive("server-1", 3) == nil and service:arrive("server-9", 2) == nil)
ok, why = service:join(user(2), "ZZZZZZ", "x")
check("an unknown code says so", not ok and why == "no-private-room")

for _ = 1, 5 do
	service:join(user(4), made.code, "mal")
end
ok, why = service:join(user(4), made.code, "gol-1234")
check("guessing is cut off", not ok and why == "too-many-attempts")
clock += 61
check("and allowed again later", service:join(user(4), made.code, "gol-1234") == true)

clock += 20
service:refresh("server-1")
ok, made = service:create(user(1), { friendsOnly = true, password = "doble" })
ok, why = service:join(user(5), made.code, "doble")
check("with both locks the password alone is not enough", not ok and why == "friends-only")
friends["5:1"] = true
ok, why = service:join(user(5), made.code, "otra")
check("nor is the friendship alone", not ok and why == "wrong-password")
check("friend with the password gets in", service:join(user(5), made.code, "doble") == true)

clock += 20
ok, made = service:create(user(1), { friendsOnly = true })
friends["6:1"] = true
check("a friends room needs no password", service:join(user(6), made.code, nil) == true)
canSend = false
ok, why = service:join(user(6), made.code, nil)
check("a failed teleport is reported", not ok and why == "teleport-failed")
clock += 20
local before = 0
for _ in pairs(values) do before += 1 end
ok, why = service:create(user(7), { password = "limpio" })
local live = 0
for key in pairs(values) do
	if string.sub(key, 1, 5) == "code:" then live += 1 end
end
check("a room whose creator could not travel leaves no code behind", not ok and why == "teleport-failed" and live == 3)
canSend = true
broken = true
ok, why = service:join(user(8), made.code, nil)
check("a storage failure is not counted as a wrong guess", not ok and why == "store-error"
	and #(service.failures[8] or {}) == 0)
broken = false
clock += 10000
ok, why = service:join(user(6), made.code, nil)
check("a code nobody refreshes expires", not ok and why == "no-private-room")

-- The way back across servers -------------------------------------------------------------------------------
local trips = {}
local function directory(job)
	return Directory.new({
		store = store,
		teleport = function(player, destination)
			table.insert(trips, destination)
			return true
		end,
		jobId = function() return job end,
		now = function() return clock end,
	})
end
local origin, other = directory("A"), directory("B")
origin:publish(9, { name = "Sala", seconds = 60, accessCode = "access-1" })
check("the server holding the seat answers for itself", origin:offer(9) == nil)
local offer = other:offer(9)
check("another server offers the way back, without server details", offer.remote == true and offer.seconds == 60
	and offer.jobId == nil and offer.accessCode == nil)
check("going back uses the stored destination", other:go(user(9)) == true and trips[1].jobId == "A"
	and trips[1].accessCode == "access-1")
clock += 61
ok, why = other:go(user(9))
check("after the seat expires there is no trip", other:offer(9) == nil and not ok and why == "reservation-expired")

print(string.format("PRIVATE_ROOM_TESTS_OK passed=%d", passed))
