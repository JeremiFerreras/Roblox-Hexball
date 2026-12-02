-- Draws shop cosmetics with plain GUI frames on top of a player disc.
-- Every part is described in disc-radius units (the disc centre is 0,0 and its top edge is y = -1) and
-- placed with scale coordinates, so a cosmetic keeps its proportions at any zoom with no per-frame work.
-- `ui` is the injectable table the renderers already use (new/color/scale/vector/udim/circleCorner...).
local Art = {}

local INK = { 52, 36, 24 }
local GOLD = { 247, 201, 62 }
local GOLD_DARK = { 214, 160, 36 }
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
		rect(0, -0.5, 1.96, 0.34, WHITE, { corner = 0.3 }),
		rect(0, -0.5, 1.96, 0.09, RED, { noStroke = true }),
		circle(0, -0.5, 0.16, RED, { noStroke = true }),
	},
	shades = {
		rect(-0.38, 0.02, 0.66, 0.4, { 28, 30, 36 }, { corner = 0.38 }),
		rect(0.38, 0.02, 0.66, 0.4, { 28, 30, 36 }, { corner = 0.38 }),
		rect(0, -0.03, 0.2, 0.07, { 28, 30, 36 }, { noStroke = true }),
		rect(-0.52, -0.08, 0.2, 0.07, { 150, 170, 190 }, { rot = -20, noStroke = true }),
		rect(0.24, -0.08, 0.2, 0.07, { 150, 170, 190 }, { rot = -20, noStroke = true }),
	},
	cap = {
		rect(0.62, -0.78, 1.0, 0.22, { 38, 82, 160 }, { corner = 0.5 }),
		rect(0, -1.0, 1.62, 0.86, { 60, 112, 205 }, { corner = 0.5 }),
		rect(0, -0.78, 1.62, 0.12, { 38, 82, 160 }, { noStroke = true }),
		circle(0, -1.44, 0.18, { 38, 82, 160 }),
	},
	mustache = {
		rect(-0.27, 0.46, 0.62, 0.24, { 78, 46, 28 }, { corner = 0.5, rot = 14 }),
		rect(0.27, 0.46, 0.62, 0.24, { 78, 46, 28 }, { corner = 0.5, rot = -14 }),
		circle(0, 0.42, 0.2, { 78, 46, 28 }),
	},
	santa = {
		rect(0.1, -1.96, 0.5, 0.34, { 196, 38, 46 }, { corner = 0.5, rot = 22 }),
		rect(0, -1.58, 0.86, 0.46, { 204, 44, 52 }, { corner = 0.25, rot = 8 }),
		rect(-0.02, -1.2, 1.24, 0.5, { 210, 48, 56 }, { corner = 0.2, rot = 4 }),
		rect(0, -0.9, 1.78, 0.32, WHITE, { corner = 0.5 }),
		circle(0.42, -2.12, 0.36, WHITE),
	},
	halo = {
		{ kind = "ring", x = 0, y = -1.5, w = 1.32, h = 0.42, color = GOLD, thickness = 3 },
		{ kind = "ring", x = 0, y = -1.5, w = 1.32, h = 0.42, color = { 255, 238, 160 }, thickness = 1, noStroke = true },
	},
	devil = {
		rect(-0.68, -1.02, 0.34, 0.78, RED, { corner = 0.5, rot = -26 }),
		rect(0.68, -1.02, 0.34, 0.78, RED, { corner = 0.5, rot = 26 }),
		rect(-0.82, -1.38, 0.18, 0.28, { 255, 150, 140 }, { corner = 0.5, rot = -26, noStroke = true }),
		rect(0.82, -1.38, 0.18, 0.28, { 255, 150, 140 }, { corner = 0.5, rot = 26, noStroke = true }),
	},
	wizard = {
		rect(0.2, -2.52, 0.34, 0.44, { 108, 72, 188 }, { corner = 0.5, rot = 24 }),
		rect(0, -2.1, 0.62, 0.5, { 100, 66, 176 }, { corner = 0.2, rot = 6 }),
		rect(0, -1.66, 0.94, 0.5, { 94, 60, 168 }, { corner = 0.15, rot = 3 }),
		rect(0, -1.24, 1.3, 0.5, { 88, 56, 160 }, { corner = 0.1 }),
		rect(0, -1.0, 2.1, 0.26, { 76, 46, 140 }, { corner = 0.5 }),
		rect(0, -1.12, 1.3, 0.14, GOLD, { noStroke = true }),
		rect(-0.08, -1.7, 0.24, 0.24, GOLD, { rot = 45, noStroke = true }),
		rect(-0.08, -1.7, 0.24, 0.24, GOLD, { rot = 0, noStroke = true }),
	},
	tophat = {
		rect(0, -1.52, 1.18, 0.96, { 36, 36, 44 }, { corner = 0.1 }),
		rect(0, -1.13, 1.18, 0.2, RED, { noStroke = true }),
		rect(0, -1.0, 2.0, 0.22, { 30, 30, 38 }, { corner = 0.5 }),
		rect(-0.3, -1.66, 0.12, 0.5, { 90, 92, 104 }, { corner = 0.5, noStroke = true }),
	},
	crown = {
		rect(-0.62, -1.52, 0.4, 0.4, GOLD, { rot = 45 }),
		rect(0, -1.66, 0.48, 0.48, GOLD, { rot = 45 }),
		rect(0.62, -1.52, 0.4, 0.4, GOLD, { rot = 45 }),
		rect(0, -1.14, 1.64, 0.4, GOLD, { corner = 0.12 }),
		rect(0, -1.26, 1.64, 0.1, { 255, 232, 130 }, { noStroke = true }),
		circle(0, -1.1, 0.2, RED),
		circle(-0.55, -1.1, 0.14, { 70, 130, 230 }),
		circle(0.55, -1.1, 0.14, { 70, 130, 230 }),
		circle(-0.62, -1.7, 0.12, WHITE, { noStroke = true }),
		circle(0.62, -1.7, 0.12, WHITE, { noStroke = true }),
		circle(0, -1.86, 0.14, RED),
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
		if child.Name == "CosmeticPart" and not child.Destroyed then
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
