-- Server-side allowlist and parser for the small set of in-game admin commands.
-- Commands:
--   /v1, /v2, /v3: add that many bots to the administrator's opposing team.
--   /v1 a, /v2 a, /v3 a: add that many bots to left/red.
--   /v1 b, /v2 b, /v3 b: add that many bots to right/blue.
--   /v4: fill the opposing team to four; /v4 a and /v4 b target a side directly.
--   /bot remove: remove every bot from the current match and disable automatic balancing.
--   /nobot: legacy alias for /bot remove.
--   /tr: give yourself a free kick where you stand.
--   /goalfx: open a goal effect card (a new one if any is missing, otherwise a replay of a random one).
--   /mn <amount>: grant that amount of in-game money to the authorized sender.
-- Edit AUTHORIZED_USERNAMES to grant or revoke access. Use Roblox usernames (Player.Name),
-- not display names. Matching is case-insensitive.
local AdminCommandConfig = {}

-- === EDITABLE ADMIN USERNAME LIST ===
AdminCommandConfig.AUTHORIZED_USERNAMES = {
	"zeozatoyt",
	"JM_110611YT",
}

function AdminCommandConfig.IsAuthorized(username)
	if type(username) ~= "string" then
		return false
	end

	local normalized = string.lower(username)
	for _, allowedName in ipairs(AdminCommandConfig.AUTHORIZED_USERNAMES) do
		if type(allowedName) == "string" and string.lower(allowedName) == normalized then
			return true
		end
	end
	return false
end

function AdminCommandConfig.Parse(message)
	if type(message) ~= "string" then
		return nil
	end

	local normalized = string.lower(string.match(message, "^%s*(.-)%s*$") or "")
	if normalized == "/bot remove" or normalized == "/nobot" then
		return { action = "removeAll" }
	end

	if normalized == "/tr" then
		return { action = "freeKick" }
	end

	if normalized == "/goalfx" then
		return { action = "goalFx" }
	end

	local amountText = string.match(normalized, "^/mn%s+(%d+)$")
	if amountText then
		local amount = tonumber(amountText)
		-- Keep grants to exact, positive integers that Luau numbers can represent safely.
		if amount and amount >= 1 and amount <= 9007199254740991 and amount % 1 == 0 then
			return { action = "grantMoney", amount = amount }
		end
		return nil
	end

	local version, side = string.match(normalized, "^/v([1-4])%s+([ab])$")
	if not version then
		version = string.match(normalized, "^/v([1-4])$")
	end
	if not version then
		return nil
	end

	local count = tonumber(version)
	local team = side == "a" and "red" or side == "b" and "blue" or nil
	return {
		action = count == 4 and "fill" or "add",
		count = count,
		team = team,
	}
end

function AdminCommandConfig.ResolveTargetTeam(team, senderSlot, playersPerTeam)
	if team == "red" or team == "blue" then
		return team
	end
	if type(senderSlot) ~= "number" or type(playersPerTeam) ~= "number"
		or playersPerTeam < 1 or senderSlot % 1 ~= 0 or playersPerTeam % 1 ~= 0 then
		return nil
	end
	return senderSlot <= playersPerTeam and "blue" or "red"
end

return AdminCommandConfig
