-- /tr de punta a punta: comando, colocación, área protegida, aviso al cliente, cobro y caducidad.
local Scenario = { title = "Tiro libre con /tr" }

function Scenario.run(sim)
	local admin = sim:addPlayer("JM_110611YT")
	sim:join(admin, "red", "play")
	sim:run(0.3)
	sim:fireOn(admin.serverPlayer, "Chatted", "/v4")
	sim:run(9) -- pasa el plazo del saque inicial y el balón queda libre

	local function ball() return sim.match.state.ball end
	sim:fireOn(admin.serverPlayer, "Chatted", "/tr")
	sim:run(0.3)
	local spotX, spotY = ball().x, ball().y
	sim:screenshot(admin, "01-tiro-libre")
	local ring = sim:findGui(admin, "FreeKickArea")
	sim:check("free-kick: the client draws the protected area", ring ~= nil and ring.Visible == true)
	sim:run(1)
	sim:check("free-kick: the ball stays on the spot", ball().x == spotX and ball().y == spotY and ball().vx == 0)
	local clear = true
	for slot, disc in ipairs(sim.match.state.players) do
		if slot ~= 1 and disc.ownerUserId ~= nil then
			local d = math.sqrt((disc.x - spotX) ^ 2 + (disc.y - spotY) ^ 2)
			if d < 74.9 then clear = false end
		end
	end
	sim:check("free-kick: only the taker is inside the area", clear)

	sim:keyboardDrive(admin, 0, 0, true)
	sim:run(0.3)
	sim:keyboardDrive(admin, 0, 0, false)
	sim:run(0.2)
	sim:check("free-kick: pressing kick releases the ball",
		math.abs(ball().x - spotX) + math.abs(ball().y - spotY) > 5)
	sim:check("free-kick: the area disappears once taken", ring ~= nil and ring.Visible == false)

	sim:run(9)
	sim:fireOn(admin.serverPlayer, "Chatted", "/tr")
	sim:run(0.3)
	sim:check("free-kick: a second one can start", ring ~= nil and ring.Visible == true)
	sim:run(5.5)
	sim:check("free-kick: it expires after five seconds", ring ~= nil and ring.Visible == false)
end

return Scenario
