-- Draws shop cosmetics with plain GUI frames on top of a player disc.
-- Every part is described in disc-radius units (the disc centre is 0,0 and its top edge is y = -1) and
-- placed with scale coordinates, so a cosmetic keeps its proportions at any zoom with no per-frame work.
-- `ui` is the injectable table the renderers already use (new/color/scale/vector/udim/circleCorner...).
--
-- A cosmetic is drawn as ONE shape, not as a pile of pieces:
--   1. outline layer: every solid part, grown by OUTLINE, in dark ink (no per-part strokes), so the union of
--      the parts gets a single continuous contour and no line ever shows between two touching parts;
--   2. fill layer: the same solid parts in their colours, with a soft top-to-bottom gradient for volume;
--   3. detail layer: highlights, bands, stitches and jewels drawn over the fill, without contour.
-- Curves (brims, horns, tails, rings, moustache) are chains of overlapping discs sampled along a Bezier or an
-- ellipse, so they read as smooth strokes of varying width.
local Art = {}

Art.OUTLINE = 0.075

local INK = { 46, 32, 24 }
local GOLD = { 247, 201, 62 }
local RED = { 214, 56, 62 }
local WHITE = { 250, 248, 240 }

local function mix(color, target, amount)
	return {
		math.floor(color[1] + (target[1] - color[1]) * amount + 0.5),
		math.floor(color[2] + (target[2] - color[2]) * amount + 0.5),
		math.floor(color[3] + (target[3] - color[3]) * amount + 0.5),
	}
end

local function lighten(color, amount)
	return mix(color, { 255, 255, 255 }, amount)
end

local function darken(color, amount)
	return mix(color, { 0, 0, 0 }, amount)
end

-- kind: "rect" | "circle" (an ellipse when w ~= h); corner is a fraction of the shorter side (0 = square).
-- opts: rot (degrees), corner, shade (0..1 gradient strength), detail (drawn over the fill, no contour).
local function part(kind, x, y, w, h, color, opts)
	local result = { kind = kind, x = x, y = y, w = w, h = h, color = color }
	for key, value in pairs(opts or {}) do
		result[key] = value
	end
	return result
end

local function rect(x, y, w, h, color, opts)
	return part("rect", x, y, w, h, color, opts)
end

local function oval(x, y, w, h, color, opts)
	return part("circle", x, y, w, h, color, opts)
end

local function add(list, more)
	for _, item in ipairs(more) do
		table.insert(list, item)
	end
	return list
end

-- A smooth stroke: `n + 1` discs along a curve. fn(t) returns x, y, diameter for t in 0..1.
local function stroke(fn, n, color, opts)
	local parts = {}
	for index = 0, n do
		local x, y, d = fn(index / n)
		local flat = {}
		for key, value in pairs(opts or {}) do
			flat[key] = value
		end
		-- A gradient per disc would show as a string of beads: strokes stay flat, highlights are separate strokes.
		flat.shade = nil
		table.insert(parts, oval(x, y, d, d, color, flat))
	end
	return parts
end

-- A thin smooth streak (highlights, stripes): `n` slim ovals, each laid along its piece of the curve.
-- fn(t) returns x, y, width for t in 0..1.
local function streak(fn, n, color, opts)
	local parts = {}
	for index = 0, n - 1 do
		local x0, y0, w0 = fn(index / n)
		local x1, y1, w1 = fn((index + 1) / n)
		local dx, dy = x1 - x0, y1 - y0
		local length = math.sqrt(dx * dx + dy * dy)
		local piece = {}
		for key, value in pairs(opts or {}) do
			piece[key] = value
		end
		piece.rot = math.deg(math.atan2(dy, dx))
		table.insert(parts, oval((x0 + x1) / 2, (y0 + y1) / 2, length * 1.5 + (w0 + w1) / 2 * 0.4, (w0 + w1) / 2, color, piece))
	end
	return parts
end

local function bezier(p0, p1, p2, p3, t)
	local u = 1 - t
	local a, b, c, d = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
	return a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1], a * p0[2] + b * p1[2] + c * p2[2] + d * p3[2]
end

-- A tapering stroke along a cubic Bezier, from width d0 to width d1.
local function tube(p0, p1, p2, p3, d0, d1, n, color, opts)
	return stroke(function(t)
		local x, y = bezier(p0, p1, p2, p3, t)
		return x, y, d0 + (d1 - d0) * t
	end, n, color, opts)
end

local function mirrorX(list)
	local out = {}
	for _, item in ipairs(list) do
		local copy = {}
		for key, value in pairs(item) do
			copy[key] = value
		end
		copy.x = -item.x
		if item.rot then
			copy.rot = -item.rot
		end
		table.insert(out, copy)
	end
	return out
end

-- A ring of discs on an ellipse (rx, ry), from angle a0 to a1 in degrees.
local function ring(cx, cy, rx, ry, a0, a1, n, d, color, opts)
	return stroke(function(t)
		local angle = math.rad(a0 + (a1 - a0) * t)
		return cx + rx * math.cos(angle), cy + ry * math.sin(angle), d
	end, n, color, opts)
end

local DARK = { 34, 36, 44 }
local BLUE = { 60, 112, 205 }
local PURPLE = { 104, 66, 176 }
local BROWN = { 92, 54, 32 }

local function build()
	local parts = {}

	-- Sports headband: a band that bends around the forehead, with a red stripe and a knot with two tails.
	do
		local list = {}
		add(list, stroke(function(t)
			local x = -0.92 + 1.84 * t
			return x, -0.5 + 0.12 * (x / 0.92) ^ 2, 0.32
		end, 22, WHITE, { shade = 0.12 }))
		add(list, { oval(0.97, -0.34, 0.44, 0.17, WHITE, { rot = 28, shade = 0.12 }) })
		add(list, { oval(0.93, -0.16, 0.46, 0.16, WHITE, { rot = 62, shade = 0.12 }) })
		add(list, streak(function(t)
			local x = -0.9 + 1.8 * t
			return x, -0.5 + 0.12 * (x / 0.92) ^ 2, 0.075
		end, 8, RED, { detail = true }))
		add(list, { oval(0.97, -0.34, 0.36, 0.05, RED, { rot = 28, detail = true }) })
		add(list, { oval(0.93, -0.16, 0.38, 0.05, RED, { rot = 62, detail = true }) })
		parts.headband = list
	end

	-- Sunglasses: two glossy lenses, a bridge and the arms.
	do
		local list = {}
		add(list, { oval(-0.42, 0.04, 0.74, 0.5, DARK, { rot = 5, shade = 0.25 }) })
		add(list, { oval(0.42, 0.04, 0.74, 0.5, DARK, { rot = -5, shade = 0.25 }) })
		add(list, { rect(0, -0.07, 0.3, 0.11, DARK, { corner = 0.5 }) })
		add(list, { rect(-0.93, -0.12, 0.3, 0.1, DARK, { corner = 0.5, rot = -14 }) })
		add(list, { rect(0.93, -0.12, 0.3, 0.1, DARK, { corner = 0.5, rot = 14 }) })
		add(list, { oval(-0.56, -0.08, 0.3, 0.1, { 140, 164, 205 }, { rot = -28, detail = true }) })
		add(list, { oval(0.28, -0.08, 0.3, 0.1, { 140, 164, 205 }, { rot = -28, detail = true }) })
		add(list, { oval(-0.26, 0.2, 0.12, 0.06, { 92, 108, 140 }, { rot = -28, detail = true }) })
		add(list, { oval(0.58, 0.2, 0.12, 0.06, { 92, 108, 140 }, { rot = -28, detail = true }) })
		parts.shades = list
	end

	-- Baseball cap: a domed crown with panel seams, a button, a sweatband and a curved visor.
	do
		local list = {}
		add(list, { oval(0.7, -0.5, 1.12, 0.3, darken(BLUE, 0.28), { rot = -7, shade = 0.2 }) })
		add(list, { oval(0, -0.9, 1.62, 1.18, BLUE, { shade = 0.28 }) })
		add(list, { rect(0, -0.5, 1.5, 0.2, darken(BLUE, 0.2), { corner = 0.5, shade = 0.15 }) })
		add(list, { rect(0, -1.0, 0.045, 0.82, darken(BLUE, 0.3), { detail = true }) })
		add(list, { rect(-0.4, -0.95, 0.045, 0.78, darken(BLUE, 0.3), { rot = 22, detail = true }) })
		add(list, { rect(0.4, -0.95, 0.045, 0.78, darken(BLUE, 0.3), { rot = -22, detail = true }) })
		add(list, { oval(0, -1.46, 0.16, 0.1, darken(BLUE, 0.35), { detail = true }) })
		add(list, { oval(-0.35, -1.12, 0.3, 0.12, lighten(BLUE, 0.45), { rot = -32, detail = true }) })
		parts.cap = list
	end

	-- Classic handlebar moustache: two tapering strokes that curl up at the ends.
	do
		local half = tube({ -0.02, 0.5 }, { -0.4, 0.62 }, { -0.8, 0.6 }, { -0.9, 0.28 }, 0.32, 0.07, 14, BROWN, { shade = 0.28 })
		local list = add({}, half)
		add(list, mirrorX(half))
		add(list, { oval(0, 0.5, 0.3, 0.2, BROWN, { shade = 0.28 }) })
		local glint = streak(function(t)
			local x, y = bezier({ -0.05, 0.44 }, { -0.4, 0.55 }, { -0.76, 0.53 }, { -0.86, 0.3 }, t)
			return x, y, 0.08 - 0.06 * t
		end, 6, lighten(BROWN, 0.4), { detail = true })
		add(list, glint)
		add(list, mirrorX(glint))
		parts.mustache = list
	end

	-- Christmas hat: a red cone that droops to one side, a fluffy cuff and a pom-pom.
	do
		local list = {}
		add(list, tube({ 0, -0.96 }, { 0, -1.95 }, { 0.85, -2.35 }, { 1.12, -1.72 }, 1.5, 0.3, 20, RED, { shade = 0.28 }))
		add(list, { rect(0, -0.92, 1.84, 0.36, WHITE, { corner = 0.5, shade = 0.14 }) })
		add(list, { oval(1.12, -1.6, 0.46, 0.46, WHITE, { shade = 0.14 }) })
		for _, x in ipairs({ -0.62, -0.3, 0, 0.3, 0.62 }) do
			add(list, { oval(x, -0.86, 0.16, 0.12, { 224, 226, 232 }, { detail = true }) })
		end
		add(list, { oval(0.04, -1.5, 0.1, 0.56, lighten(RED, 0.35), { rot = 16, detail = true }) })
		parts.santa = list
	end

	-- Halo: a floating golden ring.
	do
		local list = ring(0, -1.52, 0.66, 0.21, 0, 360, 40, 0.15, GOLD, { shade = 0.3 })
		add(list, streak(function(t)
			local angle = math.rad(205 + 130 * t)
			return 0.66 * math.cos(angle), -1.52 + 0.21 * math.sin(angle), 0.05
		end, 7, lighten(GOLD, 0.55), { detail = true }))
		parts.halo = list
	end

	-- Little devil horns: two curved, tapering horns.
	do
		local horn = tube({ -0.44, -0.86 }, { -0.76, -1.06 }, { -0.74, -1.48 }, { -1.02, -1.78 }, 0.44, 0.06, 14, RED, { shade = 0.3 })
		local shine = streak(function(t)
			local x, y = bezier({ -0.5, -0.96 }, { -0.72, -1.1 }, { -0.72, -1.42 }, { -0.94, -1.66 }, t)
			return x, y, 0.1 - 0.08 * t
		end, 6, lighten(RED, 0.5), { detail = true })
		local list = add({}, horn)
		add(list, mirrorX(horn))
		add(list, shine)
		add(list, mirrorX(shine))
		parts.devil = list
	end

	-- Wizard hat: a wide brim, a tall cone that bends at the tip, a gold band and stars.
	do
		local list = {}
		add(list, tube({ -0.02, -1.0 }, { -0.02, -1.9 }, { 0.1, -2.42 }, { 0.78, -2.76 }, 1.2, 0.1, 22, PURPLE, { shade = 0.3 }))
		add(list, streak(function(t)
			local x, y = bezier({ -0.3, -1.1 }, { -0.3, -1.8 }, { -0.2, -2.3 }, { 0.3, -2.6 }, t)
			return x, y, 0.12 - 0.09 * t
		end, 7, lighten(PURPLE, 0.4), { detail = true }))
		add(list, { oval(0, -0.94, 2.1, 0.46, darken(PURPLE, 0.18), { rot = -3, shade = 0.22 }) })
		add(list, { oval(0, -1.1, 1.2, 0.28, GOLD, { shade = 0.3 }) })
		add(list, { rect(0.0, -1.1, 0.2, 0.2, darken(GOLD, 0.25), { corner = 0.2, detail = true }) })
		add(list, { rect(0.03, -1.78, 0.17, 0.17, GOLD, { rot = 45, detail = true }) })
		add(list, { rect(-0.2, -1.5, 0.12, 0.12, GOLD, { rot = 45, detail = true }) })
		add(list, { rect(0.2, -2.12, 0.1, 0.1, GOLD, { rot = 45, detail = true }) })
		add(list, { oval(-0.12, -1.8, 0.07, 0.07, GOLD, { detail = true }) })
		parts.wizard = list
	end

	-- Top hat: a glossy cylinder with a red band, a gold buckle and a curved brim.
	do
		local list = {}
		add(list, { oval(0, -0.98, 2.04, 0.4, DARK, { shade = 0.2 }) })
		add(list, { rect(0, -1.55, 1.22, 1.14, DARK, { corner = 0.1, shade = 0.3 }) })
		add(list, { oval(0, -2.1, 1.22, 0.3, lighten(DARK, 0.12), { shade = 0.2 }) })
		add(list, { rect(0, -1.2, 1.22, 0.24, RED, { detail = true }) })
		add(list, { rect(0.28, -1.2, 0.22, 0.26, GOLD, { corner = 0.14, detail = true }) })
		add(list, { rect(0.28, -1.2, 0.1, 0.14, darken(GOLD, 0.3), { corner = 0.2, detail = true }) })
		add(list, { rect(-0.4, -1.62, 0.08, 0.7, { 112, 118, 138 }, { corner = 0.5, detail = true }) })
		parts.tophat = list
	end

	-- King's crown: a band, five points with ball tips, jewels and a bright rim.
	do
		local list = {}
		for _, spike in ipairs({
			{ -0.66, -1.34, 0.28 },
			{ -0.33, -1.46, 0.3 },
			{ 0, -1.62, 0.42 },
			{ 0.33, -1.46, 0.3 },
			{ 0.66, -1.34, 0.28 },
		}) do
			add(list, { rect(spike[1], spike[2], spike[3], spike[3], GOLD, { rot = 45, shade = 0.28 }) })
		end
		add(list, { rect(0, -1.08, 1.66, 0.46, GOLD, { corner = 0.12, shade = 0.34 }) })
		for _, tip in ipairs({ { -0.66, -1.56 }, { -0.33, -1.7 }, { 0, -1.9 }, { 0.33, -1.7 }, { 0.66, -1.56 } }) do
			add(list, { oval(tip[1], tip[2], 0.15, 0.15, GOLD, { shade = 0.3 }) })
		end
		add(list, { rect(0, -1.27, 1.62, 0.05, lighten(GOLD, 0.6), { detail = true }) })
		add(list, { oval(-0.46, -1.06, 0.2, 0.2, { 66, 132, 226 }, { shade = 0.3, detail = true }) })
		add(list, { oval(0, -1.06, 0.26, 0.26, { 220, 52, 70 }, { shade = 0.3, detail = true }) })
		add(list, { oval(0.46, -1.06, 0.2, 0.2, { 70, 184, 110 }, { shade = 0.3, detail = true }) })
		add(list, { oval(-0.04, -1.1, 0.07, 0.05, WHITE, { detail = true }) })
		add(list, { oval(-0.5, -1.1, 0.05, 0.04, WHITE, { detail = true }) })
		add(list, { oval(0.42, -1.1, 0.05, 0.04, WHITE, { detail = true }) })
		parts.crown = list
	end

	return parts
end

Art.Parts = build()

function Art.has(id)
	return Art.Parts[id] ~= nil
end

local function rgb(ui, color)
	return ui.color(color[1], color[2], color[3])
end

-- The frames a cosmetic is drawn with, bottom to top: contour, fill, details. Each entry is
-- { spec = part, layer = "outline" | "fill" | "detail", grow = units added on every side }.
function Art.layers(id)
	local parts = id and Art.Parts[id]
	if not parts then
		return {}
	end
	local layers = {}
	for _, spec in ipairs(parts) do
		if not spec.detail then
			table.insert(layers, { spec = spec, layer = "outline", grow = Art.OUTLINE })
		end
	end
	for _, spec in ipairs(parts) do
		if not spec.detail then
			table.insert(layers, { spec = spec, layer = "fill", grow = 0 })
		end
	end
	for _, spec in ipairs(parts) do
		if spec.detail then
			table.insert(layers, { spec = spec, layer = "detail", grow = 0 })
		end
	end
	return layers
end

-- How many frames `apply` creates for a cosmetic.
function Art.frameCount(id)
	return #Art.layers(id)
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
-- Passing nil / an unknown id just clears it. `baseZ` is the ZIndex of the first frame.
function Art.apply(ui, holder, id, baseZ)
	Art.clear(holder)
	local layers = Art.layers(id)
	if not holder or #layers == 0 then
		return false
	end
	baseZ = baseZ or 24
	for index, entry in ipairs(layers) do
		local spec, grow = entry.spec, entry.grow
		local width, height = spec.w + grow * 2, spec.h + grow * 2
		local frame = ui.new("Frame")
		frame.Name = "CosmeticPart"
		frame.AnchorPoint = ui.vector(0.5, 0.5)
		frame.Position = ui.scale(0.5 + spec.x / 2, 0.5 + spec.y / 2)
		frame.Size = ui.scale(width / 2, height / 2)
		frame.BorderSizePixel = 0
		frame.Rotation = spec.rot or 0
		frame.ZIndex = baseZ + index
		frame.BackgroundTransparency = 0
		frame.BackgroundColor3 = rgb(ui, entry.layer == "outline" and INK or spec.color)
		frame.Parent = holder

		local corner = ui.new("UICorner")
		if spec.kind == "circle" then
			corner.CornerRadius = ui.circleCorner
		else
			-- The corner is a fraction of the shorter side; keep the same absolute radius after growing.
			local radius = (spec.corner or 0) * math.min(spec.w, spec.h) / math.min(width, height)
			corner.CornerRadius = ui.udim and ui.udim(math.min(0.5, radius), 0) or ui.circleCorner
		end
		corner.Parent = frame

		-- A soft vertical gradient gives the fill some volume; it needs the real ColorSequence type.
		if entry.layer ~= "outline" and (spec.shade or 0) > 0 and ColorSequence and ColorSequence.new then
			local gradient = ui.new("UIGradient")
			gradient.Color = ColorSequence.new(rgb(ui, lighten(spec.color, spec.shade)), rgb(ui, darken(spec.color, spec.shade * 0.7)))
			gradient.Rotation = 90
			gradient.Parent = frame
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

-- Test helper: every part must stay within a sane box around the disc and the frame count must stay small.
function Art.validate()
	for id, parts in pairs(Art.Parts) do
		assert(#parts > 0, id .. " has no parts")
		assert(Art.frameCount(id) <= 130, id .. " draws too many frames")
		local solid = 0
		for index, spec in ipairs(parts) do
			assert(spec.kind == "rect" or spec.kind == "circle", id .. " bad kind " .. index)
			assert(type(spec.color) == "table" and #spec.color == 3, id .. " bad colour " .. index)
			assert(spec.w > 0 and spec.h > 0, id .. " bad size " .. index)
			assert(math.abs(spec.x) <= 1.6 and spec.y >= -3 and spec.y <= 1, id .. " part " .. index .. " out of range")
			if not spec.detail then
				solid += 1
			end
		end
		assert(solid > 0, id .. " has no solid part to draw")
	end
	return true
end

return Art
