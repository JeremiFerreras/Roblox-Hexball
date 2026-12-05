-- Roblox value types used by the game, with the arithmetic and fields the engine gives them.
local Types = {}

local kinds = setmetatable({}, { __mode = "k" }) -- metatable -> Roblox type name

local function define(name, methods, meta)
	meta = meta or {}
	if not meta.__index then
		meta.__index = function(self, key)
			local method = methods[key]
			if method ~= nil then
				return method
			end
			error(string.format("%s is not a valid member of %s", tostring(key), name), 2)
		end
	end
	meta.__newindex = function(_, key)
		error(string.format("%s cannot be assigned to (%s is immutable)", tostring(key), name), 2)
	end
	kinds[meta] = name
	return meta
end

local function make(meta, fields)
	return setmetatable(fields, meta)
end

function Types.kindOf(value)
	local meta = getmetatable(value)
	return meta and kinds[meta] or nil
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

-- Vector2 ---------------------------------------------------------------------
local v2Methods = {}
local V2
local function vector2(x, y)
	return make(V2, { X = x or 0, Y = y or 0 })
end
function v2Methods:Lerp(other, t)
	return vector2(lerp(self.X, other.X, t), lerp(self.Y, other.Y, t))
end
function v2Methods:Dot(other)
	return self.X * other.X + self.Y * other.Y
end
V2 = define("Vector2", v2Methods, {
	__index = function(self, key)
		if key == "Magnitude" then
			return math.sqrt(self.X * self.X + self.Y * self.Y)
		elseif key == "Unit" then
			local m = math.sqrt(self.X * self.X + self.Y * self.Y)
			return vector2(self.X / m, self.Y / m)
		end
		local method = v2Methods[key]
		if method then
			return method
		end
		error(tostring(key) .. " is not a valid member of Vector2", 2)
	end,
	__add = function(a, b) return vector2(a.X + b.X, a.Y + b.Y) end,
	__sub = function(a, b) return vector2(a.X - b.X, a.Y - b.Y) end,
	__mul = function(a, b)
		if type(a) == "number" then return vector2(a * b.X, a * b.Y) end
		if type(b) == "number" then return vector2(a.X * b, a.Y * b) end
		return vector2(a.X * b.X, a.Y * b.Y)
	end,
	__div = function(a, b)
		if type(b) == "number" then return vector2(a.X / b, a.Y / b) end
		return vector2(a.X / b.X, a.Y / b.Y)
	end,
	__unm = function(a) return vector2(-a.X, -a.Y) end,
	__eq = function(a, b) return a.X == b.X and a.Y == b.Y end,
	__tostring = function(a) return string.format("%g, %g", a.X, a.Y) end,
})
Types.Vector2 = { new = vector2, zero = vector2(0, 0), one = vector2(1, 1), xAxis = vector2(1, 0), yAxis = vector2(0, 1) }

local V3
local function vector3(x, y, z)
	return make(V3, { X = x or 0, Y = y or 0, Z = z or 0 })
end
V3 = define("Vector3", {}, {
	__index = function(self, key)
		if key == "Magnitude" then
			return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		end
		error(tostring(key) .. " is not a valid member of Vector3", 2)
	end,
	__add = function(a, b) return vector3(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end,
	__sub = function(a, b) return vector3(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end,
	__eq = function(a, b) return a.X == b.X and a.Y == b.Y and a.Z == b.Z end,
})
Types.Vector3 = { new = vector3, zero = vector3(0, 0, 0) }

-- Only what the game uses to aim its camera.
local CF = define("CFrame", {})
Types.CFrame = {
	lookAt = function(eye, target)
		local look = target - eye
		local length = look.Magnitude
		assert(length > 0, "CFrame.lookAt: the eye is on the target")
		return make(CF, { Position = eye, LookVector = vector3(look.X / length, look.Y / length, look.Z / length) })
	end,
}

-- Color3 ------------------------------------------------------------------------
local c3Methods = {}
local C3
local function color(r, g, b)
	return make(C3, { R = r or 0, G = g or 0, B = b or 0 })
end
function c3Methods:Lerp(other, t)
	return color(lerp(self.R, other.R, t), lerp(self.G, other.G, t), lerp(self.B, other.B, t))
end
C3 = define("Color3", c3Methods, { __eq = function(a, b) return a.R == b.R and a.G == b.G and a.B == b.B end })
Types.Color3 = {
	new = color,
	fromRGB = function(r, g, b) return color((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end,
	fromHex = function(hex)
		hex = string.gsub(hex, "#", "")
		return color(tonumber(string.sub(hex, 1, 2), 16) / 255, tonumber(string.sub(hex, 3, 4), 16) / 255,
			tonumber(string.sub(hex, 5, 6), 16) / 255)
	end,
}

-- UDim / UDim2 -------------------------------------------------------------------
local U1
local function udim(scale, offset)
	return make(U1, { Scale = scale or 0, Offset = offset or 0 })
end
U1 = define("UDim", {}, {
	__add = function(a, b) return udim(a.Scale + b.Scale, a.Offset + b.Offset) end,
	__sub = function(a, b) return udim(a.Scale - b.Scale, a.Offset - b.Offset) end,
	__eq = function(a, b) return a.Scale == b.Scale and a.Offset == b.Offset end,
})
Types.UDim = { new = udim }

local u2Methods = {}
local U2
local function udim2(x, y)
	return make(U2, { X = x, Y = y, Width = x, Height = y })
end
function u2Methods:Lerp(other, t)
	return udim2(udim(lerp(self.X.Scale, other.X.Scale, t), lerp(self.X.Offset, other.X.Offset, t)),
		udim(lerp(self.Y.Scale, other.Y.Scale, t), lerp(self.Y.Offset, other.Y.Offset, t)))
end
U2 = define("UDim2", u2Methods, {
	__add = function(a, b) return udim2(a.X + b.X, a.Y + b.Y) end,
	__sub = function(a, b) return udim2(a.X - b.X, a.Y - b.Y) end,
	__eq = function(a, b) return a.X == b.X and a.Y == b.Y end,
})
Types.UDim2 = {
	new = function(a, b, c, d)
		if type(a) == "table" then return udim2(a, b) end
		return udim2(udim(a, b), udim(c, d))
	end,
	fromScale = function(x, y) return udim2(udim(x, 0), udim(y, 0)) end,
	fromOffset = function(x, y) return udim2(udim(0, x), udim(0, y)) end,
}

-- Sequences, ranges, tween info --------------------------------------------------
local NR = define("NumberRange", {})
Types.NumberRange = { new = function(a, b)
	local max = b or a
	assert(a <= max, "NumberRange: min is greater than max")
	return make(NR, { Min = a, Max = max })
end }

local CSK = define("ColorSequenceKeypoint", {})
local CS = define("ColorSequence", {})
local function colorKey(t, value)
	assert(Types.kindOf(value) == "Color3", "ColorSequenceKeypoint needs a Color3")
	return make(CSK, { Time = t, Value = value })
end
Types.ColorSequenceKeypoint = { new = colorKey }
Types.ColorSequence = { new = function(a, b)
	local keys
	if Types.kindOf(a) == "Color3" then
		keys = { colorKey(0, a), colorKey(1, b or a) }
	else
		keys = a
		assert(#keys >= 2 and keys[1].Time == 0 and keys[#keys].Time == 1, "ColorSequence keypoints must span 0..1")
	end
	return make(CS, { Keypoints = keys })
end }

local NSK = define("NumberSequenceKeypoint", {})
local NS = define("NumberSequence", {})
local function numberKey(t, value, envelope)
	return make(NSK, { Time = t, Value = value, Envelope = envelope or 0 })
end
Types.NumberSequenceKeypoint = { new = numberKey }
Types.NumberSequence = { new = function(a, b)
	local keys
	if type(a) == "number" then
		keys = { numberKey(0, a), numberKey(1, b or a) }
	else
		keys = a
		assert(#keys >= 2 and keys[1].Time == 0 and keys[#keys].Time == 1, "NumberSequence keypoints must span 0..1")
	end
	return make(NS, { Keypoints = keys })
end }

-- Enum: items are unique objects; every item the game touches is recorded for API validation.
function Types.newEnum(record)
	local itemMeta = define("EnumItem", {}, {
		__tostring = function(item) return "Enum." .. item.EnumType .. "." .. item.Name end,
	})
	local groups = {}
	return setmetatable({}, { __index = function(_, enumName)
		local group = groups[enumName]
		if not group then
			local items = {}
			group = setmetatable({}, { __index = function(_, itemName)
				local item = items[itemName]
				if not item then
					item = make(itemMeta, { Name = itemName, EnumType = enumName })
					items[itemName] = item
					record(enumName, itemName)
				end
				return item
			end })
			groups[enumName] = group
		end
		return group
	end })
end

local TI = define("TweenInfo", {})
function Types.newTweenInfo(enum)
	return { new = function(duration, style, direction, repeatCount, reverses, delayTime)
		return make(TI, {
			Time = duration or 1,
			EasingStyle = style or enum.EasingStyle.Quad,
			EasingDirection = direction or enum.EasingDirection.Out,
			RepeatCount = repeatCount or 0,
			Reverses = reverses or false,
			DelayTime = delayTime or 0,
		})
	end }
end

-- Random: seeded and repeatable (not the engine's generator).
local R
local rMethods = {}
local function step(self)
	local state = (rawget(self, "state") * 48271) % 2147483647
	rawset(self, "state", state)
	return state / 2147483647
end
function rMethods:NextNumber(a, b)
	a, b = a or 0, b or 1
	return a + (b - a) * step(self)
end
function rMethods:NextInteger(a, b)
	return a + math.floor(step(self) * (b - a + 1))
end
R = define("Random", rMethods)
Types.Random = { new = function(seed)
	local random = setmetatable({ state = (math.floor(seed or 12345) % 2147483646) + 1 }, R)
	for _ = 1, 4 do
		step(random) -- small seeds would otherwise start with tiny values
	end
	return random
end }

return Types
