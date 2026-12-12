-- PredictionGate: the local disc is only drawn ahead of the shared timeline when that cannot show a false
-- overlap or an unfair-looking correction. These tests try to provoke exactly that.
local Gate = require("../../src/ReplicatedStorage/HaxballLab/PredictionGate")

local passed = 0
local function check(name, condition, detail)
	assert(condition, "FAIL " .. name .. (detail and (" :: " .. tostring(detail)) or ""))
	passed += 1
	print("PASS " .. name)
end

local function near(a, b, tolerance)
	return math.abs(a - b) <= (tolerance or 1e-6)
end

local RADIUS = 15
local STEP = 1 / 60

local function disc(x, y, radius)
	return { x = x, y = y, radius = radius or 15 }
end

local function gapTo(x, y, other)
	return math.sqrt((other.x - x) ^ 2 + (other.y - y) ^ 2) - RADIUS - other.radius
end

-- Runs the gate for `seconds` with a constant situation and returns the last result.
local function settle(gate, seconds, predicted, shared, others, errorUnits)
	local x, y, weight
	for _ = 1, math.floor(seconds / STEP + 0.5) do
		x, y, weight = gate:resolve(predicted.x, predicted.y, shared.x, shared.y, RADIUS, others, #others, errorUnits, STEP)
	end
	return x, y, weight
end

-- Trust starts at zero and is earned slowly ---------------------------------------------------------------------------
do
	local gate = Gate.new()
	check("a new gate trusts nothing", gate.weight == 0)
	local others = { disc(400, 0) }
	local x, _, weight = gate:resolve(100, 0, 90, 0, RADIUS, others, #others, 0, STEP)
	check("the first frame still draws the shared pose almost entirely", weight < 0.06 and x < 91)
	local _, _, after = settle(gate, 0.1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 0)
	check("trust returns gradually, not in one frame", after > 0.2 and after < 0.5, after)
	local fx, fy, full = settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 0)
	check("far from everything the prediction is drawn as it is", full == 1 and near(fx, 100) and near(fy, 0))
end

-- Contact: never draw the local disc ahead of the others when it is about to touch them -------------------------------
do
	local ball = disc(200, 0, 10)
	local gate = Gate.new()
	settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, { ball }, 0)
	check("trust is full while the ball is far", gate.weight == 1)
	-- The predicted disc is now close to the ball (gap 20 -> 4), the shared one still behind.
	local x, _, weight = settle(gate, 0.2, { x = 171, y = 0 }, { x = 150, y = 0 }, { ball }, 0)
	check("close to the ball the prediction is dropped", weight == 0 and near(x, 150), weight)
	check("the drawn pose then equals the shared pose exactly", near(x, 150))
	local _, _, back = settle(gate, 0.2, { x = 100, y = 0 }, { x = 90, y = 0 }, { ball }, 0)
	check("trust does not jump back the moment the contact ends", back < 1, back)
end

do
	local gate = Gate.new()
	local mate = disc(300, 40)
	local x = select(1, settle(gate, 0.5, { x = 270, y = 40 }, { x = 255, y = 40 }, { mate }, 0))
	check("the same rule protects against other players", near(x, 255))
end

-- Error: a forecast that disagrees with the server is not drawn -------------------------------------------------------
do
	local gate = Gate.new()
	local others = { disc(500, 500) }
	settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 0.5)
	check("a small error keeps the prediction", gate.weight == 1)
	local _, _, midWeight = settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 4)
	check("a moderate error gives partial trust", midWeight > 0 and midWeight < 1, midWeight)
	local x, _, weight = settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 20)
	check("a large error (a style the client does not know, packet loss) shows the shared pose", weight == 0 and near(x, 90))
	check("nil error means unknown, not bad", select(3, settle(Gate.new(), 1, { x = 1, y = 0 }, { x = 0, y = 0 }, others, nil)) == 1)
end

-- Trust falls faster than it rises --------------------------------------------------------------------------------------
do
	local gate = Gate.new()
	local others = { disc(500, 500) }
	settle(gate, 1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 0)
	local _, _, fell = settle(gate, 0.1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 20)
	local rising = Gate.new()
	local _, _, rose = settle(rising, 0.1, { x = 100, y = 0 }, { x = 90, y = 0 }, others, 0)
	check("it takes about 0.1 s to lose all trust", fell <= 0.02, fell)
	check("it takes much longer to win it back", rose < 0.35, rose)
end

-- The drawn pose must not overlap anything the shared timeline does not overlap ------------------------------------------
do
	-- Blend that would overlap even though both ends are clear: the disc passes the obstacle between them.
	local gate = Gate.new()
	gate.weight = 0.5
	local obstacle = disc(50, 0, 10)
	-- Weight 0.5 would draw the disc at x = 50, right on top of the obstacle (both ends are clear).
	local x, y, weight = gate:resolve(100, 0, 0, 0, RADIUS, { obstacle }, 1, 0, 0)
	check("a drawn overlap is cut back to the largest safe weight", gapTo(x, y, obstacle) >= -1e-6 and weight < 0.5, weight)
	check("and it is not cut back further than needed", weight > 0.2 and weight <= 0.25 + 1e-6, weight)

	-- The shared pose itself overlaps (a real contact): nothing better exists, and nothing worse is drawn.
	local touching = Gate.new()
	touching.weight = 1
	local wall = disc(10, 0, 15)
	local sx, sy, sw = settle(touching, 0.3, { x = 60, y = 0 }, { x = 5, y = 0 }, { wall }, 0)
	check("during a real contact the shared pose is returned untouched", sw == 0 and near(sx, 5) and near(sy, 0))

	-- The predicted disc has already moved away from a disc that the shared timeline still shows touching it:
	-- drawing it apart would show a gap where the server still has contact.
	local leaving = Gate.new()
	leaving.weight = 1
	local ball = disc(40, 0, 10)
	local lx, _, lw = settle(leaving, 0.3, { x = -80, y = 0 }, { x = 10, y = 0 }, { ball }, 0)
	check("a contact still on the shared timeline keeps the shared pose", lw == 0 and near(lx, 10), lw)
end

-- Randomised search for a false overlap -------------------------------------------------------------------------------------
do
	local state = 12345
	local function random()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
	local worst = math.huge
	local violations, frames, usedPrediction = 0, 0, 0
	for _ = 1, 400 do
		local gate = Gate.new()
		local others = {}
		for i = 1, 1 + math.floor(random() * 8) do
			others[i] = disc(random() * 800 - 400, random() * 400 - 200, random() < 0.2 and 10 or 15)
		end
		local sharedX, sharedY = random() * 800 - 400, random() * 400 - 200
		local velX, velY = random() * 5 - 2.5, random() * 5 - 2.5
		local lead = 6 + math.floor(random() * 10) -- ticks ahead, up to the cap used by the client
		for _ = 1, 240 do
			sharedX += velX
			sharedY += velY
			if random() < 0.04 then
				velX, velY = random() * 5 - 2.5, random() * 5 - 2.5
			end
			local predictedX, predictedY = sharedX + velX * lead, sharedY + velY * lead
			local sharedClear = true
			for _, other in ipairs(others) do
				if gapTo(sharedX, sharedY, other) < 0 then
					sharedClear = false
				end
			end
			local x, y, weight = gate:resolve(predictedX, predictedY, sharedX, sharedY, RADIUS, others, #others, random() * 3, STEP)
			frames += 1
			if weight > 0 then
				usedPrediction += 1
			end
			-- Between the two poses, and weight within bounds.
			local along = (x - sharedX) * (predictedX - sharedX) + (y - sharedY) * (predictedY - sharedY)
			assert(weight >= 0 and weight <= 1 and along >= -1e-6, "blend left its segment")
			if sharedClear then
				for _, other in ipairs(others) do
					local gap = gapTo(x, y, other)
					worst = math.min(worst, gap)
					if gap < -1e-6 then
						violations += 1
					end
				end
			else
				assert(weight == 0 and near(x, sharedX) and near(y, sharedY), "an overlapping shared pose must be returned as is")
			end
		end
	end
	check("randomised play never draws a disc overlapping when the shared timeline does not", violations == 0, violations)
	check("the prediction is genuinely used when it is safe", usedPrediction > frames * 0.2, usedPrediction / frames)
end

-- Configuration ------------------------------------------------------------------------------------------------------------
do
	local ok = pcall(Gate.new, { nope = 1 })
	check("unknown options are rejected", not ok)
	ok = pcall(Gate.new, { contactNear = 50, contactFar = 10 })
	check("an inverted contact band is rejected", not ok)
	local gate = Gate.new({ contactNear = 0, contactFar = 10 })
	check("options override the defaults", gate.config.contactFar == 10 and gate.config.fallSeconds == 0.1)
	gate.weight = 0.7
	gate:reset()
	check("reset forgets the trust", gate.weight == 0)
end

print(string.format("PASS %d prediction gate checks", passed))
