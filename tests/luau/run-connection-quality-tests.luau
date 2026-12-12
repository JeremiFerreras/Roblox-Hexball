local Quality = require("../../src/ReplicatedStorage/HaxballLab/ConnectionQuality")

local passed = 0
local function check(name, condition)
	assert(condition, "FAIL " .. name)
	passed += 1
	print("PASS " .. name)
end

check("a low, steady ping is good", Quality.classify(45, 5) == "good")
check("ping just under the limit is still good", Quality.classify(119, 44) == "good")
check("a high ping makes it unstable", Quality.classify(140, 5) == "unstable")
check("a good average with big swings is unstable", Quality.classify(50, 60) == "unstable")
check("a very high ping is bad", Quality.classify(260, 5) == "bad")
check("huge jitter is bad even with a low ping", Quality.classify(40, 150) == "bad")
check("no measurement yet has no level", Quality.classify(nil, 0) == nil and Quality.classify(0 / 0, 0) == nil and Quality.classify(-5, 0) == nil)
check("missing jitter counts as steady", Quality.classify(30, nil) == "good")
check("too few samples give no jitter", Quality.jitterOf({ count = 3, p50 = 40, p95 = 300 }) == 0)
check("jitter is p95 minus the median", Quality.jitterOf({ count = 50, p50 = 40, p95 = 95 }) == 55)
check("bad summaries give no jitter", Quality.jitterOf(nil) == 0 and Quality.jitterOf({ count = 50 }) == 0)
local text = Quality.describe(48.4, { count = 40, p50 = 45, p95 = 60 })
check("describe gives the label, rounded ping and colour", text.level == "good" and text.label == "BUENA" and text.pingMs == 48 and text.jitterMs == 15)
check("describe tells when it is unstable", Quality.describe(60, { count = 40, p50 = 40, p95 = 100 }).label == "INESTABLE")
check("describe without a ping says it is measuring", Quality.describe(nil, nil).level == nil and Quality.describe(nil, nil).pingMs == nil)
check("every level has a label, detail and colour", (function()
	for _, level in pairs(Quality.Levels) do
		if not (level.label and level.detail and level.color) then return false end
	end
	return true
end)())
print(string.format("CONNECTION_QUALITY_TESTS_OK passed=%d", passed))
