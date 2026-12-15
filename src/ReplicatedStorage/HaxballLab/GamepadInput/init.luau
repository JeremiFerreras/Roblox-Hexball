-- Gamepad input adapter. Roblox gamepad axes are reduced to the game's digital 8-way input mask.
-- Kept pure so the deadzone, directions and button mapping can be regression-tested without Roblox services.
local GamepadInput = {}

local SECTOR = math.pi / 4
local DEFAULT_DEADZONE = 0.22
local DIRECTIONS = {
	[0] = { 1, 0 },
	[1] = { 1, 1 },
	[2] = { 0, 1 },
	[3] = { -1, 1 },
	[4] = { -1, 0 },
	[5] = { -1, -1 },
	[6] = { 0, -1 },
	[7] = { 1, -1 },
}
local DPAD = {
	DPadRight = { 1, 0 },
	DPadUp = { 0, 1 },
	DPadLeft = { -1, 0 },
	DPadDown = { 0, -1 },
}

local function finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- x/y are the left thumbstick's axes. Roblox reports up as positive Y.
-- Returns an 8-way digital direction so gamepad and keyboard share the same network protocol.
function GamepadInput.direction(x, y, deadzone)
	if not finite(x) or not finite(y) then
		return 0, 0, nil
	end
	local threshold = finite(deadzone) and math.clamp(deadzone, 0, 0.95) or DEFAULT_DEADZONE
	if math.sqrt(x * x + y * y) < threshold then
		return 0, 0, nil
	end
	local angle = math.atan2(y, x)
	if angle < 0 then
		angle += 2 * math.pi
	end
	local index = math.floor(angle / SECTOR + 0.5) % 8
	local direction = DIRECTIONS[index]
	return direction[1], direction[2], index
end

function GamepadInput.dpadDirection(keyCodeName)
	local direction = DPAD[keyCodeName]
	if direction then
		return direction[1], direction[2]
	end
	return 0, 0
end

function GamepadInput.isGamepad(userInputTypeName)
	return type(userInputTypeName) == "string" and string.sub(userInputTypeName, 1, 7) == "Gamepad"
end

-- A = Xbox A / PlayStation Cross; X = Xbox X / PlayStation Square.
function GamepadInput.isKickButton(keyCodeName)
	return keyCodeName == "ButtonA" or keyCodeName == "ButtonX"
end

function GamepadInput.isBackButton(keyCodeName)
	return keyCodeName == "ButtonB"
end

return GamepadInput
