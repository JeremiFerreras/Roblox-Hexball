-- Draws shop cosmetics with plain GUI frames on top of a player disc.
-- Every part is described in disc-radius units (the disc centre is 0,0 and its top edge is y = -1) and
-- placed with scale coordinates, so a cosmetic keeps its proportions at any zoom with no per-frame work.
-- `ui` is the injectable table the renderers already use (new/color/scale/vector/udim/circleCorner...).
local Art = {}

local INK = { 52, 36, 24 }
local GOLD = { 247, 201, 62 }
local RED = { 205, 52, 58 }
local WHITE = { 250, 248, 240 }

-- kind: "rect" | "circle" | "ring"; corner is a fraction of the shorter side (0 = square).
local function rect(x, y, w, h, color, extra)
	local part = { kind = "rect", x = x, y = y, w = w, h = h, color = color }
	for key, value in pairs(extra or {}) do
		part[key] = value
	end
	return part
end

local function circle(x, y, d, color, extra)
	local part = { kind = "circle", x = x, y = y, w = d, h = d, color = color }
	for key, value in pairs(extra or {}) do
		part[key] = value
	end
	return part
end

Art.Parts = {
	headband = {
		rect(0, -0.5, 1.96, 0.3, WHITE, { corner = 0.3 }),
		rect(0, -0.5, 1.96, 0.08, RED, { noStroke = true }),
	},
	shades = {
		rect(-0.38, 0.02, 0.66, 0.4, { 28, 30, 36 }, { corner = 0.38 }),
		rect(0.38, 0.02, 0.66, 0.4, { 28, 30, 36 }, { corner = 0.38 }),
		rect(0, -0.03, 0.2, 0.07, { 28, 30, 36 }, { noStroke = true }),
	},
	cap = {
		rect(0.62, -0.78, 1.0, 0.22, { 38, 82, 160 }, { corner = 0.5 }),
		rect(0, -1.0, 1.62, 0.86, { 60, 112, 205 }, { corner = 0.5 }),
	},
	mustache = {
		rect(-0.27, 0.46, 0.62, 0.24, { 78, 46, 28 }, { corner = 0.5, rot = 14 }),
		rect(0.27, 0.46, 0.62, 0.24, { 78, 46, 28 }, { corner = 0.5, rot = -14 }),
	},
	santa = {
		rect(0, -1.5, 1.0, 0.8, { 204, 44, 52 }, { corner = 0.3 }),
		rect(0, -0.9, 1.78, 0.32, WHITE, { corner = 0.5 }),
		circle(0.42, -2.0, 0.36, WHITE),
	},
	halo = {
		{ kind = "ring", x = 0, y = -1.5, w = 1.32, h = 0.42, color = GOLD, thickness = 3 },
	},
	devil = {
		rect(-0.68, -1.02, 0.34, 0.78, RED, { corner = 0.5, rot = -26 }),
		rect(0.68, -1.02, 0.34, 0.78, RED, { corner = 0.5, rot = 26 }),
	},
	wizard = {
		rect(0, -1.62, 0.9, 1.1, { 94, 60, 168 }, { corner = 0.12 }),
		rect(0, -1.0, 2.0, 0.26, { 76, 46, 140 }, { corner = 0.5 }),
		rect(0, -2.28, 0.46, 0.4, { 108, 72, 188 }, { corner = 0.5 }),
	},
	tophat = {
		rect(0, -1.52, 1.18, 0.96, { 36, 36, 44 }, { corner = 0.1 }),
		rect(0, -1.0, 2.0, 0.22, { 30, 30, 38 }, { corner = 0.5 }),
	},
	crown = {
		rect(-0.58, -1.52, 0.4, 0.4, GOLD, { rot = 45 }),
		rect(0, -1.62, 0.46, 0.46, GOLD, { rot = 45 }),
		rect(0.58, -1.52, 0.4, 0.4, GOLD, { rot = 45 }),
		rect(0, -1.14, 1.6, 0.4, GOLD, { corner = 0.12 }),
	},
}

function Art.has(id)
	return Art.Parts[id] ~= nil
end

local function rgb(ui, color)
	return ui.color(color[1], color[2], color[3])
end

-- Removes the drawn parts (and only them) from a holder.
function Art.clear(holder)
	if not holder then
		return
	end
	-- Headless test nodes keep their children in a plain `Children` table.
	local children = type(holder.GetChildren) == "function" and holder:GetChildren() or holder.Children or {}
	for _, child in ipairs(children) do
		-- Real Instances have no `Destroyed` member (reading it throws); only test nodes carry that flag.
		if child.Name == "CosmeticPart" and (typeof(child) == "Instance" or not child.Destroyed) then
			child:Destroy()
		end
	end
end

-- Draws cosmetic `id` inside `holder`, a transparent frame that covers the disc exactly.
-- Passing nil / an unknown id just clears it. `baseZ` is the ZIndex of the first part.
function Art.apply(ui, holder, id, baseZ)
	Art.clear(holder)
	local parts = id and Art.Parts[id]
	if not holder or not parts then
		return false
	end
	baseZ = baseZ or 24
	for index, spec in ipairs(parts) do
		local isCircle = spec.kind == "circle" or spec.kind == "ring"
		local frame = ui.new("Frame")
		frame.Name = "CosmeticPart"
		frame.AnchorPoint = ui.vector(0.5, 0.5)
		frame.Position = ui.scale(0.5 + spec.x / 2, 0.5 + spec.y / 2)
		frame.Size = ui.scale(spec.w / 2, spec.h / 2)
		frame.BorderSizePixel = 0
		frame.Rotation = spec.rot or 0
		frame.ZIndex = baseZ + index
		if spec.kind == "ring" then
			frame.BackgroundTransparency = 1
		else
			frame.BackgroundColor3 = rgb(ui, spec.color)
			frame.BackgroundTransparency = 0
		end
		frame.Parent = holder

		local corner = ui.new("UICorner")
		if isCircle then
			corner.CornerRadius = ui.circleCorner
		else
			corner.CornerRadius = ui.udim and ui.udim(math.min(0.5, spec.corner or 0), 0) or ui.circleCorner
		end
		corner.Parent = frame

		if spec.kind == "ring" or not spec.noStroke then
			local stroke = ui.new("UIStroke")
			stroke.Color = spec.kind == "ring" and rgb(ui, spec.color) or rgb(ui, INK)
			stroke.Thickness = spec.kind == "ring" and (spec.thickness or 3) or 1.1
			stroke.ApplyStrokeMode = ui.strokeBorder
			stroke.Parent = frame
		end
	end
	return true
end

-- Frame that tokens keep permanently on top of the disc; cosmetics are drawn inside it.
function Art.newHolder(ui, parent, zIndex)
	local holder = ui.new("Frame")
	holder.Name = "Cosmetic"
	holder.AnchorPoint = ui.vector(0.5, 0.5)
	holder.Position = ui.scale(0.5, 0.5)
	holder.Size = ui.scale(1, 1)
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.ZIndex = zIndex or 23
	holder.Parent = parent
	return holder
end

-- Test helper: every part must stay within a sane box around the disc.
function Art.validate()
	for id, parts in pairs(Art.Parts) do
		assert(#parts > 0, id .. " has no parts")
		for index, part in ipairs(parts) do
			assert(part.kind == "rect" or part.kind == "circle" or part.kind == "ring", id .. " bad kind " .. index)
			assert(type(part.color) == "table" and #part.color == 3, id .. " bad colour " .. index)
			assert(part.w > 0 and part.h > 0, id .. " bad size " .. index)
			assert(math.abs(part.x) <= 1.6 and part.y >= -3 and part.y <= 1, id .. " part " .. index .. " out of range")
		end
	end
	return true
end

return Art
