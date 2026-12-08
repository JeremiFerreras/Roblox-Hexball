local Core = require("../../src/ReplicatedStorage/HaxballLab/PhysicsCore2D")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

local function addDisc(world, id, x, vx, collisionGroup, collisionMask)
	return Core.addDisc(world, {
		id = id,
		kind = "player",
		x = x,
		y = 0,
		vx = vx or 0,
		vy = 0,
		radius = 10,
		invMass = 1,
		damping = 1,
		bCoef = 0.5,
		collisionGroup = collisionGroup or 1,
		collisionMask = collisionMask or 1,
	})
end

-- Exact center overlap must be resolved deterministically, not silently ignored.
do
	local world = Core.newWorld({
		solverMode = "classicDiscrete",
		useBounds = false,
	})
	local a = addDisc(world, "a", 0, 0)
	local b = addDisc(world, "b", 0, 0)
	Core.stepWorld(world, {})
	local dx, dy = a.x - b.x, a.y - b.y
	local separation = math.sqrt(dx * dx + dy * dy)
	check("coincident discs are separated", separation >= a.radius + b.radius - 1e-6)
end

-- A fast head-on pair crosses the entire contact zone in one logical tick.
-- Live worlds opt into microsteps while retaining the reference collision geometry/order.
do
	local world = Core.newWorld({
		solverMode = "classicDiscrete",
		continuousCollisionSubsteps = true,
		maxSubsteps = 128,
		useBounds = false,
	})
	-- Actual in-game red/blue flags and player collision mask.
	local a = addDisc(world, "fast-a", -60, 120, 2, 39)
	local b = addDisc(world, "fast-b", 60, -120, 4, 39)
	local _, events, substeps = Core.stepWorld(world, {})
	local foundContact = false
	for _, event in ipairs(events) do
		if event.kind == "discContact" and (
			(event.discA == "fast-a" and event.discB == "fast-b")
			or (event.discA == "fast-b" and event.discB == "fast-a")
		) then
			foundContact = true
		end
	end
	check("fast collision uses multiple substeps", substeps > 1)
	check("fast opposing discs generate a contact event", foundContact)
	check("fast opposing discs do not pass through each other", a.x < b.x)
end

print(string.format("PASS %d physics collision regression checks", passed))
