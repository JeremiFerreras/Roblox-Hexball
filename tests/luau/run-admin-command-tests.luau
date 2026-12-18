-- Headless tests for the existing server-side admin command parser.
--   luau tests/luau/run-admin-command-tests.luau
local AdminCommandConfig = require("../../src/ServerScriptService/HaxballLab/AdminCommandConfig")

local passed = 0
local function check(name, condition)
	if not condition then
		error("FAIL " .. name, 2)
	end
	passed += 1
	print("PASS " .. name)
end

local grant = AdminCommandConfig.Parse("/mn 2500")
check("/mn parses a positive integer grant", grant ~= nil
	and grant.action == "grantMoney" and grant.amount == 2500)
local trimmed = AdminCommandConfig.Parse("  /mn   75  ")
check("/mn accepts surrounding and repeated whitespace", trimmed ~= nil
	and trimmed.action == "grantMoney" and trimmed.amount == 75)
local upper = AdminCommandConfig.Parse("/MN 900")
check("/mn is case-insensitive", upper ~= nil and upper.amount == 900)

check("/mn without an amount is rejected", AdminCommandConfig.Parse("/mn") == nil)
check("/mn zero is rejected", AdminCommandConfig.Parse("/mn 0") == nil)
check("/mn negative amounts are rejected", AdminCommandConfig.Parse("/mn -10") == nil)
check("/mn decimal amounts are rejected", AdminCommandConfig.Parse("/mn 10.5") == nil)
check("/mn extra arguments are rejected", AdminCommandConfig.Parse("/mn 10 player") == nil)
check("/mn non-numeric amounts are rejected", AdminCommandConfig.Parse("/mn abc") == nil)
check("/mn unsafe integer amounts are rejected",
	AdminCommandConfig.Parse("/mn 9007199254740992") == nil)

local freeKick = AdminCommandConfig.Parse("  /TR ")
check("/tr parses as a free kick", freeKick ~= nil and freeKick.action == "freeKick")
check("/tr takes no arguments", AdminCommandConfig.Parse("/tr 2") == nil)

local add = AdminCommandConfig.Parse("/v3 b")
check("existing /v3 b command still targets blue", add ~= nil
	and add.action == "add" and add.count == 3 and add.team == "blue")
local fill = AdminCommandConfig.Parse("/v4")
check("existing /v4 command still fills the opposing team", fill ~= nil
	and fill.action == "fill" and fill.count == 4)
local remove = AdminCommandConfig.Parse("/nobot")
check("legacy /nobot command still removes all bots",
	remove ~= nil and remove.action == "removeAll")
local botRemove = AdminCommandConfig.Parse("  /BOT REMOVE  ")
check("/bot remove parses as remove-all-bots",
	botRemove ~= nil and botRemove.action == "removeAll")
local goalFx = AdminCommandConfig.Parse("  /GoalFX ")
check("/goalfx parses, whatever the case", goalFx ~= nil and goalFx.action == "goalFx")
check("/goalfx takes no arguments", AdminCommandConfig.Parse("/goalfx 3") == nil)
check("unknown commands remain ignored", AdminCommandConfig.Parse("/money 500") == nil)
check("existing admin authorization remains case-insensitive",
	AdminCommandConfig.IsAuthorized("ZEOZATOYT") == true)
check("JM_110611YT is authorized case-insensitively",
	AdminCommandConfig.IsAuthorized("jm_110611yt") == true)
check("unknown usernames remain unauthorized",
	AdminCommandConfig.IsAuthorized("not-an-admin") == false)

print(string.format("PASS %d admin command checks", passed))
