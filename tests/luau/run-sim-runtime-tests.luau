-- Regression tests for the simulator's runtime contracts.
local Harness = require("../../sim/runtime/harness")

local function check(name, ok, detail)
	if not ok then
		error("FAIL " .. name .. " " .. tostring(detail or ""), 2)
	end
	print("PASS " .. name)
end

local sim = Harness.new({ sources = {}, tree = {} }, { seed = 17 })
local system, world = sim.system, sim.server
local workspace = world.service("Workspace")

-- Properties whose Roblox default is nil still have strict runtime types.
local camera = system.create(world, "Camera", "TypedCamera")
local okCameraString = pcall(function() workspace.CurrentCamera = "not a Camera" end)
check("nil-default references reject non-instance values", not okCameraString)
workspace.CurrentCamera = camera
check("nil-default references accept the required instance class", workspace.CurrentCamera == camera)
local wrongCameraClass = system.create(world, "Folder", "NotCamera")
local okWrongCamera = pcall(function() workspace.CurrentCamera = wrongCameraClass end)
check("nil-default references reject the wrong instance class", not okWrongCamera)

local cameraCFrame = pcall(function() camera.CFrame = "not a CFrame" end)
check("nil-default datatype properties reject strings", not cameraCFrame)
local bindable = system.create(world, "BindableFunction", "TypedBindable")
local badCallback = pcall(function() bindable.OnInvoke = "not a function" end)
check("nil-default callback properties reject non-functions", not badCallback)
bindable.OnInvoke = function() return true end
check("nil-default callback properties accept functions", bindable:Invoke() == true)

local action = system.create(world, "InputAction", "TypedAction")
local wrongActionType = pcall(function() action.Type = sim.enum.KeyCode.W end)
check("nil-default enum properties reject the wrong enum type", not wrongActionType)
local binding = system.create(world, "InputBinding", "TypedBinding")
local wrongKeyCode = pcall(function() binding.KeyCode = sim.enum.ScreenOrientation.Portrait end)
check("input binding enum properties validate the enum family", not wrongKeyCode)

-- Reparenting a subtree must emit ancestry events for every moved descendant and
-- keep the path index in sync (network Instance serialization relies on that index).
local oldRoot = system.create(world, "Folder", "OldRoot")
local newRoot = system.create(world, "Folder", "NewRoot")
local moved = system.create(world, "Folder", "Moved")
local nested = system.create(world, "Folder", "Nested")
local leaf = system.create(world, "Folder", "Leaf")
oldRoot.Parent = workspace
newRoot.Parent = workspace
moved.Parent = oldRoot
nested.Parent = moved
leaf.Parent = nested
sim.scheduler:flush(world)

local removed, added, ancestry = {}, {}, 0
oldRoot.DescendantRemoving:Connect(function(item) removed[item] = true end)
newRoot.DescendantAdded:Connect(function(item) added[item] = true end)
leaf.AncestryChanged:Connect(function() ancestry += 1 end)

moved.Parent = newRoot
sim.scheduler:flush(world)
check("DescendantRemoving includes every moved descendant",
	removed[moved] and removed[nested] and removed[leaf])
check("DescendantAdded includes every moved descendant",
	added[moved] and added[nested] and added[leaf])
check("AncestryChanged propagates to nested descendants", ancestry == 1, ancestry)
check("reparent removes old path entries",
	world.paths["Workspace.OldRoot.Moved"] == nil
		and world.paths["Workspace.OldRoot.Moved.Nested.Leaf"] == nil)
check("reparent indexes the full new subtree",
	world.paths["Workspace.NewRoot.Moved.Nested.Leaf"] == leaf)

local nameChanges = 0
moved:GetPropertyChangedSignal("Name"):Connect(function() nameChanges += 1 end)
moved.Name = "Renamed"
sim.scheduler:flush(world)
check("renaming fires the Name property signal", nameChanges == 1, nameChanges)
check("renaming refreshes descendant paths",
	world.paths["Workspace.NewRoot.Renamed.Nested.Leaf"] == leaf
		and world.paths["Workspace.NewRoot.Moved.Nested.Leaf"] == nil)

-- A failed require must release its lock so a corrected module can be retried.
local module = system.create(world, "ModuleScript", "Retryable")
local sourceKey = "__runtime_retry_probe"
system.record(module).source = sourceKey
sim.bundle.sources[sourceKey] = "error('intentional first-load failure')"
local firstOk, firstError = pcall(function() return world.require(module) end)
check("module error is surfaced", not firstOk and tostring(firstError):find("intentional", 1, true) ~= nil)
sim.bundle.sources[sourceKey] = "return { ready = true }"
local retryOk, retryValue = pcall(function() return world.require(module) end)
check("require can retry after a module error",
	retryOk and type(retryValue) == "table" and retryValue.ready == true)
check("successful retry is cached", retryOk and world.modules[module] == retryValue)

-- A 120 ms link with ±60 ms jitter must produce arrivals on both sides of 120 ms.
local link = sim.network:link({}, { delay = 120, jitter = 60, loss = 0 })
local minimum, maximum = math.huge, -math.huge
for _ = 1, 256 do
	local delayMs = (sim.network:arrival(link, "up", false) - sim.scheduler.now) * 1000
	minimum = math.min(minimum, delayMs)
	maximum = math.max(maximum, delayMs)
end
check("jitter stays within the configured 60–180 ms range",
	minimum >= 59.999 and maximum <= 180.001, string.format("%.2f–%.2f ms", minimum, maximum))
check("jitter is distributed on both sides of its 120 ms mean",
	minimum < 119 and maximum > 121, string.format("%.2f–%.2f ms", minimum, maximum))

print("sim runtime tests: PASS")
