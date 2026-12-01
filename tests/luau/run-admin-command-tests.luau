local Admin = require("../../src/ServerScriptService/HaxballLab/AdminCommandConfig")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

check("admin: zeozatoyt is authorized", Admin.IsAuthorized("zeozatoyt"))
check("admin: username matching is case-insensitive", Admin.IsAuthorized("ZEOZATOYT"))
check("admin: unrelated users are not authorized", not Admin.IsAuthorized("anotherPlayer"))
check("admin: display-name lookalikes are not authorized", not Admin.IsAuthorized("zeozatoyt2"))

local defaultCommand = Admin.Parse("/v4")
check("parse: /v4 fills the opposite side", defaultCommand ~= nil and defaultCommand.team == nil)
local sideA = Admin.Parse(" /V4   A ")
check("parse: /v4 a selects the left/red team", sideA ~= nil and sideA.team == "red")
local sideB = Admin.Parse("/v4 b")
check("parse: /v4 b selects the right/blue team", sideB ~= nil and sideB.team == "blue")
check("parse: unrelated and malformed commands are ignored",
	Admin.Parse("/v4 c") == nil and Admin.Parse("/v4 a extra") == nil
		and Admin.Parse("/v4a") == nil and Admin.Parse("v4") == nil
		and Admin.Parse(4) == nil)

check("target: a red player fills blue by default",
	Admin.ResolveTargetTeam(nil, 1, 4) == "blue")
check("target: a blue player fills red by default",
	Admin.ResolveTargetTeam(nil, 5, 4) == "red")
check("target: explicit team works without a player slot",
	Admin.ResolveTargetTeam("red", nil, 4) == "red")
check("target: default command needs a valid player slot",
	Admin.ResolveTargetTeam(nil, nil, 4) == nil)

print(string.format("PASS %d admin command checks", passed))
