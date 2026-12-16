-- Server-side allowlist and parser for the public chat commands available to every player.
-- Admin-only commands (/v1../v4, /bot remove, /nobot, /mn) stay in AdminCommandConfig; this
-- module only exposes safe, read-mostly commands plus two local quality-of-life toggles.
-- Commands:
--   /help or /ayuda: list the available commands (private reply to the sender).
--   /stats or /mis stats: personal performance summary of the current match (private reply).
--   /score or /resultado: current score and match clock (private reply).
--   /top: top three performers of the current match (public channel message).
--   /gg: quick sportsmanship greeting (public channel message).
--   /muteoff: silence own client audio locally (no effect on other players).
--   /muteon: restore own client audio locally.
-- All parsing is case-insensitive and ignores surrounding/repeated whitespace. Unknown slash
-- commands are ignored here so they can still fall through to the admin parser.
local UserCommandConfig = {}

UserCommandConfig.GG_PHRASES = {
	"¡GG! Buen partido ⚽",
	"¡GG! Nos vemos en la próxima cancha",
	"¡GG! Que siga la racha",
	"¡GG! Buen fútbol, compañeros",
}

-- Rate limits in seconds between executions of the same command for the same player.
UserCommandConfig.RATE_LIMIT_SECONDS = 1.5

local COMMAND_NAMES = {
	["/help"] = "help",
	["/ayuda"] = "help",
	["/stats"] = "stats",
	["/mis stats"] = "stats",
	["/score"] = "score",
	["/resultado"] = "score",
	["/top"] = "top",
	["/gg"] = "gg",
	["/muteoff"] = "muteOff",
	["/muteon"] = "muteOn",
}

function UserCommandConfig.Normalize(message)
	if type(message) ~= "string" then
		return nil
	end
	local trimmed = string.match(message, "^%s*(.-)%s*$") or ""
	if string.sub(trimmed, 1, 1) ~= "/" then
		return nil
	end
	return string.lower(string.gsub(trimmed, "%s+", " "))
end

function UserCommandConfig.Parse(message)
	local normalized = UserCommandConfig.Normalize(message)
	if not normalized then
		return nil
	end
	local action = COMMAND_NAMES[normalized]
	if not action then
		return nil
	end
	return { action = action }
end

-- True when the text is a known user command. Kept for symmetry with the admin config and
-- for tests that assert user and admin command sets never overlap.
function UserCommandConfig.IsUserCommand(message)
	return UserCommandConfig.Parse(message) ~= nil
end

return UserCommandConfig
