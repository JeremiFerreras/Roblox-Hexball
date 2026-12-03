#!/usr/bin/env python3
"""Makes sim/runtime/harness.luau aware of several simultaneous matches (phase 2).

Run once from the repository root:  python3 tools/patch_sim_harness.py
Without it the harness keeps only the LAST attached match as "the match", resets its tick history every
time a second session attaches, and compares every client against one history, so a second session
would produce false network/score failures. The patch changes nothing when only one match exists."""
import pathlib, sys

path = pathlib.Path("sim/runtime/harness.luau")
text = path.read_text(encoding="utf-8")
if "sessionMatches" in text:
    print("already patched")
    sys.exit(0)

def swap(old, new):
    global text
    if text.count(old) != 1:
        sys.exit("anchor not found exactly once:\n" + old[:120])
    text = text.replace(old, new)

swap("""			local match = attach(...)
			self.match = match
			self.history = {}
""", """			local match = attach(...)
			-- The default session's match is "the match" the scenarios inspect; matches of other
			-- sessions are observed too, but must not replace it or wipe its history.
			local attachOptions = select(2, ...)
			local sessionId = type(attachOptions) == "table" and attachOptions.sessionId or nil
			if sessionId ~= nil and sessionId ~= "main" then
				self.sessionMatches = self.sessionMatches or {}
				self.sessionMatches[sessionId] = match
			else
				self.match = match
				self.history = {}
			end
""")

swap("""	local total = state.score.red + state.score.blue
	local previous = self.scoreTotal
	if previous and match == self.scoreMatch then""", """	local total = state.score.red + state.score.blue
	local previous = match.simScoreTotal
	if previous then""")
swap("""	self.scoreTotal, self.scoreMatch = total, match
""", """	match.simScoreTotal = total
""")

swap("""	self.history[match.round .. ":" .. state.tick] = { ball.x, ball.y, state.score.red, state.score.blue }
""", """	local historyKey = match.round .. ":" .. state.tick
	local entries = self.history[historyKey]
	if not entries then
		entries = {}
		self.history[historyKey] = entries
	end
	entries[#entries + 1] = { ball.x, ball.y, state.score.red, state.score.blue }
""")

start = text.index("function Harness:compareState(world, state)")
end_ = text.index("function Harness:start()")
text = text[:start] + '''function Harness:compareState(world, state)
	-- Several sessions can reach the same round/tick: the decoded state must equal one of them.
	local entries = self.history[state.round .. ":" .. state.tick]
	if entries then
		world.compared = world.compared + 1
		local matched, detail = false, ""
		for _, truth in ipairs(entries) do
			local dx = math.abs(truth[1] - state.ball.x)
			local dy = math.abs(truth[2] - state.ball.y)
			local scoreMatches = truth[3] == state.score.red and truth[4] == state.score.blue
			local positionMatches = dx <= WIRE_POSITION_EPSILON and dy <= WIRE_POSITION_EPSILON
			if positionMatches and scoreMatches then
				matched = true
				break
			end
			detail = string.format(
				"%s tick %d position delta (%.8f, %.8f), score %d:%d vs %d:%d",
				world.name, state.tick, dx, dy, state.score.red, state.score.blue, truth[3], truth[4]
			)
		end
		self:check("network: decoded state matches the server within f32 wire precision", matched, detail)
	end
end

''' + text[end_:]
path.write_text(text, encoding="utf-8")
print("patched", path)
