-- Verify the server chat hook, both admin permissions, /v4 and /bot remove.
local Scenario = { title = "Comandos administrativos /v4 y /bot remove" }

local function countRoster(state)
	local counts = { redHumans = 0, blueHumans = 0, redBots = 0, blueBots = 0 }
	for _, disc in ipairs(state.players or {}) do
		if disc.ownerUserId ~= nil then
			local side = disc.team == "red" and "red" or "blue"
			if disc.isBot then counts[side .. "Bots"] += 1
			else counts[side .. "Humans"] += 1 end
		end
	end
	return counts
end

local function teamSize(counts, team)
	return counts[team .. "Humans"] + counts[team .. "Bots"]
end

function Scenario.run(sim)
	local admin = sim:addPlayer("JM_110611YT")
	sim:join(admin, "red", "play")
	sim:run(0.3)
	local other = sim:addPlayer("NotAdmin")
	sim:join(other, "blue", "play")
	sim:run(0.4)

	local even = countRoster(sim.match.state)
	sim:check("admin-command: setup reaches a balanced 1v1 without bots",
		even.redHumans == 1 and even.blueHumans == 1
			and even.redBots == 0 and even.blueBots == 0)

	sim:fireOn(other.serverPlayer, "Chatted", "/v4")
	sim:run(0.1)
	local unauthorized = countRoster(sim.match.state)
	sim:check("admin-command: non-authorized username cannot run /v4",
		unauthorized.redBots == 0 and unauthorized.blueBots == 0)

	sim:fireOn(admin.serverPlayer, "Chatted", "/v4")
	sim:run(0.3)
	local enemyFilled = countRoster(sim.match.state)
	sim:check("admin-command: /v4 fills the opponent team to four",
		enemyFilled.redHumans == 1 and enemyFilled.blueHumans == 1
			and enemyFilled.blueBots == 3 and teamSize(enemyFilled, "blue") == 4,
		string.format("blue team %d humans + %d bots",
			enemyFilled.blueHumans, enemyFilled.blueBots))

	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 a")
	sim:run(0.3)
	local leftFilled = countRoster(sim.match.state)
	sim:check("admin-command: /v4 a fills the left team without replacing its human",
		leftFilled.redHumans == 1 and leftFilled.redBots == 3 and teamSize(leftFilled, "red") == 4
			and leftFilled.blueBots == 3)

	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 b")
	sim:run(0.3)
	local bothFilled = countRoster(sim.match.state)
	sim:check("admin-command: /v4 b is idempotent on an already full side",
		bothFilled.redBots == 3 and bothFilled.blueBots == 3
			and teamSize(bothFilled, "red") == 4 and teamSize(bothFilled, "blue") == 4)

	local extraBlue = sim:addPlayer("Blue replacement")
	sim:join(extraBlue, "blue", "play")
	sim:run(0.4)
	local afterJoin = countRoster(sim.match.state)
	sim:check("admin-command: a human replaces one forced bot without shrinking a filled side",
		afterJoin.blueHumans == 2 and afterJoin.blueBots == 2
			and teamSize(afterJoin, "blue") == 4 and afterJoin.redBots == 3)

	sim:removePlayer(extraBlue)
	sim:run(0.4)
	local afterLeave = countRoster(sim.match.state)
	sim:check("admin-command: leaving a forced side restores the vacated bot slot",
		afterLeave.blueHumans == 1 and afterLeave.blueBots == 3
			and teamSize(afterLeave, "blue") == 4)

	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 x")
	sim:fireOn(admin.serverPlayer, "Chatted", "/v4 a extra")
	sim:run(0.1)
	local malformed = countRoster(sim.match.state)
	sim:check("admin-command: malformed commands do not alter the roster",
		malformed.redBots == 3 and malformed.blueBots == 3)

	-- The alias must remain protected by the same allowlist.
	sim:run(0.3)
	sim:fireOn(other.serverPlayer, "Chatted", "/bot remove")
	sim:run(0.1)
	local unauthorizedRemove = countRoster(sim.match.state)
	sim:check("admin-command: non-admin cannot use /bot remove",
		unauthorizedRemove.redBots == 3 and unauthorizedRemove.blueBots == 3)

	-- /bot remove applies to this match, keeps both humans and prevents auto-fill from restoring bots.
	sim:run(0.3)
	sim:fireOn(admin.serverPlayer, "Chatted", "/bot remove")
	sim:run(0.3)
	local removed = countRoster(sim.match.state)
	sim:check("admin-command: /bot remove removes every bot from the current match",
		removed.redHumans == 1 and removed.blueHumans == 1
			and removed.redBots == 0 and removed.blueBots == 0)
	sim:run(0.6)
	local stable = countRoster(sim.match.state)
	sim:check("admin-command: /bot remove disables automatic bot balancing",
		stable.redBots == 0 and stable.blueBots == 0
			and stable.redHumans == 1 and stable.blueHumans == 1)
end

return Scenario
