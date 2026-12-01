-- Server-side allowlist and parser for the small set of in-game admin commands.
-- Commands:
--   /v4   fills the opposite team of the admin (admin must have joined a side).
--   /v4 a fills the left/red team; /v4 b fills the right/blue team.
-- Edit AUTHORIZED_USERNAMES to grant or revoke access. Use Roblox usernames (Player.Name),
-- not display names. Matching is case-insensitive.
local AdminCommandConfig = {}

-- === EDITABLE ADMIN USERNAME LIST ===
AdminCommandConfig.AUTHORIZED_USERNAMES = {
	"zeozatoyt",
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
	if normalized == "/v4" then
		return { team = nil }
	end
	local side = string.match(normalized, "^/v4%s+([ab])$")
	if side == "a" then
		return { team = "red" }
	elseif side == "b" then
		return { team = "blue" }
	end
	return nil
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
