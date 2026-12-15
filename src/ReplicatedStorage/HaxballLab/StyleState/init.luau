-- What THIS client knows about its own play styles (PlayStyles). The server only ever sends this to the
-- owner (remote "Shop", kind "styles"), never as a Player attribute, so no UI can show another player's style.
local PlayStyles = require(script.Parent:WaitForChild("PlayStyles"))

local State = {}
State.__index = State

function State.new()
	return setmetatable({ equipped = PlayStyles.DEFAULT, owned = {}, listeners = {}, known = false }, State)
end

-- equipped: style id; ownedText: "firme,rematador" (the free default is implied).
function State:set(equipped, ownedText)
	local owned = PlayStyles.parseOwned(ownedText)
	local wear = PlayStyles.isOwned(equipped, owned) and equipped or PlayStyles.DEFAULT
	self.equipped, self.owned, self.known = wear, owned, true
	for _, listener in ipairs(table.clone(self.listeners)) do
		listener(self)
	end
end

function State:onChanged(listener)
	table.insert(self.listeners, listener)
end

return State
