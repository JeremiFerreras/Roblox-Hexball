-- Draws shop cosmetics with plain GUI frames on top of a player disc.
-- Every part is described in disc-radius units (the disc centre is 0,0 and its top edge is y = -1) and
-- placed with scale coordinates, so a cosmetic keeps its proportions at any zoom with no per-frame work.
-- `ui` is the injectable table the renderers already use (new/color/scale/vector/udim/circleCorner...).
--
-- A cosmetic is drawn as ONE shape, not as a pile of pieces:
--   1. outline layer: every solid part, grown by OUTLINE, in dark ink (no per-part strokes), so the union of
--      the parts gets a single continuous contour and no line ever shows between two touching parts;
--   2. fill layer: the same solid parts in flat colours (a simple, cartoon look: no gradients or glints);
--   3. detail layer: highlights, bands, stitches and jewels drawn over the fill, without contour.
-- Curves (brims, horns, tails, rings, moustache) are chains of overlapping discs sampled along a Bezier or an
-- ellipse, so they read as smooth strokes of varying width.
local Art = {}

Art.OUTLINE = 0.055

-- Worn items are drawn smaller than they are designed so they sit on the disc instead of dominating it.
-- Scale is applied around the point where a hat meets the head (0, PIVOT_Y); 1 keeps the designed size.
local PIVOT_Y = -0.9
Art.Scale = {
	headband = 1, sprout = 0.8, beanie = 0.8, cap = 0.82, party = 0.7, cone = 0.66, santa = 0.7, bunny = 0.62,
	cat = 0.8, halo = 0.8, chef = 0.7, ball = 0.72, devil = 0.78, cowboy = 0.8, mohawk = 0.74, wizard = 0.62,
	pirate = 0.8, viking = 0.74, tophat = 0.72, propeller = 0.74, trophy = 0.66, crown = 0.78,
}
-- Colours are pulled a little towards grey so they sit with the muted team and pitch colours.
local MUTE = 0.28

local INK = { 52, 44, 40 }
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
-- opts: rot (degrees), corner, detail (drawn over the fill, no contour).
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
		table.insert(parts, oval(x, y, d, d, color, opts))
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

local DARK = { 40, 42, 52 }
local BLUE = { 66, 118, 210 }
local PURPLE = { 112, 72, 184 }
local GREEN = { 84, 178, 96 }
local ORANGE = { 245, 150, 52 }
local PINK = { 246, 156, 190 }
local CREAM = { 244, 232, 196 }

-- A straight, tapering spike (ears, cones, mohawk): a tube between two points.
local function spike(x0, y0, x1, y1, d0, d1, n, color, opts)
	return tube({ x0, y0 }, { x0 + (x1 - x0) / 3, y0 + (y1 - y0) / 3 }, { x0 + (x1 - x0) * 2 / 3, y0 + (y1 - y0) * 2 / 3 }, { x1, y1 }, d0, d1, n, color, opts)
end

local function build()
	local parts = {}

	-- Sports headband: a band bending around the forehead, a red stripe and a knot tail.
	do
		local list = stroke(function(t)
			local x = -0.92 + 1.84 * t
			return x, -0.5 + 0.12 * (x / 0.92) ^ 2, 0.32
		end, 18, WHITE)
		add(list, { oval(0.97, -0.34, 0.44, 0.17, WHITE, { rot = 28 }) })
		add(list, { oval(0.93, -0.16, 0.46, 0.16, WHITE, { rot = 62 }) })
		add(list, streak(function(t)
			local x = -0.9 + 1.8 * t
			return x, -0.5 + 0.12 * (x / 0.92) ^ 2, 0.09
		end, 8, RED, { detail = true }))
		parts.headband = list
	end

	-- Sprout: a stem with two leaves.
	do
		local list = { rect(0, -1.3, 0.12, 0.6, GREEN, { corner = 0.5 }) }
		add(list, { oval(-0.3, -1.68, 0.6, 0.3, GREEN, { rot = -28 }) })
		add(list, { oval(0.3, -1.68, 0.6, 0.3, GREEN, { rot = 28 }) })
		add(list, { oval(0, -1.1, 0.4, 0.2, darken(GREEN, 0.2)) })
		parts.sprout = list
	end

	-- Beanie: a round knitted hat with a ribbed cuff and a pom-pom.
	do
		local list = { oval(0, -0.82, 1.7, 1.2, { 214, 82, 96 }) }
		add(list, { rect(0, -0.55, 1.78, 0.36, darken({ 214, 82, 96 }, 0.18), { corner = 0.5 }) })
		add(list, { oval(0, -1.52, 0.42, 0.42, WHITE) })
		for _, x in ipairs({ -0.5, -0.17, 0.17, 0.5 }) do
			add(list, { rect(x, -0.55, 0.05, 0.26, darken({ 214, 82, 96 }, 0.4), { detail = true }) })
		end
		parts.beanie = list
	end

	-- Baseball cap: a domed crown, a band, a button and a curved visor.
	do
		local list = { oval(0.7, -0.5, 1.12, 0.3, darken(BLUE, 0.25), { rot = -7 }) }
		add(list, { oval(0, -0.9, 1.62, 1.18, BLUE) })
		add(list, { rect(0, -0.5, 1.5, 0.2, darken(BLUE, 0.18), { corner = 0.5 }) })
		add(list, { oval(0, -1.46, 0.16, 0.1, darken(BLUE, 0.35), { detail = true }) })
		add(list, { rect(0, -1.0, 0.05, 0.8, darken(BLUE, 0.3), { detail = true }) })
		parts.cap = list
	end

	-- Party hat: a striped cone with a gold tassel.
	do
		local list = spike(-0.04, -0.96, 0.1, -2.15, 1.1, 0.14, 12, { 232, 82, 150 })
		add(list, { oval(0.1, -2.18, 0.3, 0.3, GOLD) })
		add(list, { rect(-0.02, -1.0, 1.04, 0.2, { 232, 82, 150 }, { corner = 0.4 }) })
		add(list, { oval(0.0, -1.12, 0.78, 0.14, WHITE, { rot = -3, detail = true }) })
		add(list, { oval(0.04, -1.5, 0.52, 0.12, WHITE, { rot = -5, detail = true }) })
		add(list, { oval(0.07, -1.82, 0.28, 0.1, WHITE, { rot = -6, detail = true }) })
		parts.party = list
	end

	-- Traffic cone: orange cone with two white stripes on a square base.
	do
		local list = spike(0, -1.05, 0, -2.3, 1.0, 0.16, 12, ORANGE)
		add(list, { rect(0, -0.98, 1.26, 0.2, darken(ORANGE, 0.15), { corner = 0.3 }) })
		add(list, { rect(0, -1.45, 0.66, 0.15, WHITE, { detail = true }) })
		add(list, { rect(0, -1.82, 0.4, 0.13, WHITE, { detail = true }) })
		parts.cone = list
	end

	-- Christmas hat: a red cone that droops to one side, a fluffy cuff and a pom-pom.
	do
		local list = tube({ 0, -0.96 }, { 0, -1.95 }, { 0.85, -2.35 }, { 1.12, -1.72 }, 1.5, 0.3, 16, RED)
		add(list, { rect(0, -0.92, 1.84, 0.36, WHITE, { corner = 0.5 }) })
		add(list, { oval(1.12, -1.6, 0.46, 0.46, WHITE) })
		parts.santa = list
	end

	-- Bunny ears: two long ears with a pink inside.
	do
		local ear = spike(-0.42, -0.9, -0.5, -2.35, 0.5, 0.36, 10, WHITE)
		local inner = spike(-0.42, -1.0, -0.48, -2.1, 0.22, 0.14, 8, PINK, { detail = true })
		local list = add({}, ear)
		add(list, mirrorX(ear))
		add(list, inner)
		add(list, mirrorX(inner))
		parts.bunny = list
	end

	-- Cat ears: two pointed ears with a pink inside.
	do
		local ear = spike(-0.62, -0.88, -0.78, -1.62, 0.62, 0.08, 8, ORANGE)
		local inner = spike(-0.6, -0.95, -0.72, -1.4, 0.3, 0.06, 6, PINK, { detail = true })
		local list = add({}, ear)
		add(list, mirrorX(ear))
		add(list, inner)
		add(list, mirrorX(inner))
		parts.cat = list
	end

	-- Halo: a floating golden ring.
	parts.halo = ring(0, -1.52, 0.66, 0.21, 0, 360, 40, 0.15, GOLD)

	-- Chef hat: a puffy white toque on a band.
	do
		local list = {
			oval(-0.46, -1.5, 0.78, 0.78, WHITE),
			oval(0.46, -1.5, 0.78, 0.78, WHITE),
			oval(0, -1.78, 0.9, 0.9, WHITE),
			rect(0, -1.0, 1.2, 0.46, WHITE, { corner = 0.12 }),
			rect(0, -0.86, 1.2, 0.1, { 214, 218, 226 }, { detail = true }),
		}
		parts.chef = list
	end

	-- Soccer ball on the head.
	do
		local list = { oval(0, -1.45, 0.96, 0.96, WHITE) }
		add(list, { oval(0, -1.45, 0.3, 0.3, DARK, { detail = true }) })
		for _, spot in ipairs({ { -0.36, -1.62 }, { 0.36, -1.62 }, { -0.24, -1.17 }, { 0.24, -1.17 } }) do
			add(list, { oval(spot[1], spot[2], 0.16, 0.16, DARK, { detail = true }) })
		end
		parts.ball = list
	end

	-- Little devil horns: two curved, tapering horns.
	do
		local horn = tube({ -0.44, -0.86 }, { -0.76, -1.06 }, { -0.74, -1.48 }, { -1.02, -1.78 }, 0.44, 0.06, 16, RED)
		parts.devil = add(add({}, horn), mirrorX(horn))
	end

	-- Cowboy hat: a brim curled up at both ends and a dented crown with a band.
	do
		local brown = { 170, 112, 58 }
		local list = {
			oval(0, -0.96, 1.9, 0.34, brown),
			oval(-0.98, -1.1, 0.5, 0.26, brown, { rot = -35 }),
			oval(0.98, -1.1, 0.5, 0.26, brown, { rot = 35 }),
			oval(0, -1.44, 1.04, 0.92, brown),
			rect(0, -1.12, 1.0, 0.16, darken(brown, 0.3), { detail = true }),
			oval(0, -1.88, 0.5, 0.12, darken(brown, 0.25), { detail = true }),
		}
		parts.cowboy = list
	end

	-- Punk mohawk: a row of tall rounded pink spikes on a base.
	do
		local pink = { 236, 72, 153 }
		local list = {}
		for _, sp in ipairs({ { -0.6, 0.8, -4 }, { -0.3, 1.05, -2 }, { 0, 1.25, 0 }, { 0.3, 1.05, 2 }, { 0.6, 0.8, 4 } }) do
			add(list, { oval(sp[1], -0.88 - sp[2] / 2, 0.3, sp[2], pink, { rot = sp[3] }) })
		end
		add(list, { oval(0, -0.88, 1.4, 0.3, pink) })
		parts.mohawk = list
	end

	-- Wizard hat: a wide brim, a tall cone bent at the tip, a gold band and two stars.
	do
		local list = tube({ -0.02, -1.0 }, { -0.02, -1.9 }, { 0.1, -2.42 }, { 0.78, -2.76 }, 1.2, 0.1, 16, PURPLE)
		add(list, { oval(0, -0.94, 2.1, 0.46, darken(PURPLE, 0.18), { rot = -3 }) })
		add(list, { oval(0, -1.1, 1.2, 0.28, GOLD) })
		add(list, { rect(0.03, -1.78, 0.17, 0.17, GOLD, { rot = 45, detail = true }) })
		add(list, { rect(-0.2, -1.45, 0.12, 0.12, GOLD, { rot = 45, detail = true }) })
		parts.wizard = list
	end

	-- Pirate hat: a black bicorne with a skull and crossbones.
	do
		local list = {
			oval(0, -1.2, 2.0, 0.7, DARK),
			oval(-0.98, -1.4, 0.44, 0.56, DARK, { rot = 28 }),
			oval(0.98, -1.4, 0.44, 0.56, DARK, { rot = -28 }),
			oval(0, -1.52, 1.0, 0.7, DARK),
			oval(0, -1.28, 0.3, 0.26, WHITE, { detail = true }),
			rect(0, -1.1, 0.5, 0.07, WHITE, { rot = 25, detail = true }),
			rect(0, -1.1, 0.5, 0.07, WHITE, { rot = -25, detail = true }),
		}
		parts.pirate = list
	end

	-- Viking helmet: a steel dome with a gold band and two curved horns.
	do
		local steel = { 168, 176, 190 }
		local horn = tube({ -0.72, -0.98 }, { -1.12, -1.02 }, { -1.22, -1.5 }, { -1.0, -1.82 }, 0.36, 0.1, 16, CREAM)
		local list = add({}, horn)
		add(list, mirrorX(horn))
		add(list, { oval(0, -0.95, 1.5, 1.0, steel) })
		add(list, { rect(0, -0.62, 1.5, 0.2, GOLD, { corner = 0.4 }) })
		for _, x in ipairs({ -0.5, 0, 0.5 }) do
			add(list, { oval(x, -0.62, 0.1, 0.1, darken(GOLD, 0.3), { detail = true }) })
		end
		parts.viking = list
	end

	-- Top hat: a cylinder with a red band and a gold buckle.
	do
		parts.tophat = {
			oval(0, -0.98, 2.04, 0.4, DARK),
			rect(0, -1.55, 1.22, 1.14, DARK, { corner = 0.1 }),
			oval(0, -2.1, 1.22, 0.3, lighten(DARK, 0.14)),
			rect(0, -1.2, 1.22, 0.24, RED, { detail = true }),
			rect(0.28, -1.2, 0.22, 0.26, GOLD, { corner = 0.14, detail = true }),
		}
	end

	-- Propeller cap: a bright dome with a spinning two-blade propeller.
	do
		parts.propeller = {
			oval(0, -0.85, 1.6, 1.1, { 232, 70, 80 }),
			rect(0, -0.55, 1.5, 0.18, darken({ 232, 70, 80 }, 0.2), { corner = 0.5 }),
			rect(0, -1.52, 0.12, 0.26, DARK, { corner = 0.3 }),
			oval(-0.4, -1.7, 0.78, 0.18, BLUE, { rot = -6 }),
			oval(0.4, -1.7, 0.78, 0.18, GOLD, { rot = 6 }),
			oval(0, -1.68, 0.2, 0.2, DARK),
		}
	end

	-- Golden trophy cup.
	do
		parts.trophy = {
			oval(-0.52, -1.82, 0.36, 0.46, GOLD),
			oval(0.52, -1.82, 0.36, 0.46, GOLD),
			oval(0, -1.84, 0.96, 0.8, GOLD),
			rect(0, -1.42, 0.16, 0.4, GOLD),
			rect(0, -1.12, 0.66, 0.2, GOLD, { corner = 0.3 }),
			oval(0, -2.0, 0.5, 0.22, lighten(GOLD, 0.55), { detail = true }),
			oval(-0.52, -1.82, 0.14, 0.2, { 200, 150, 30 }, { detail = true }),
			oval(0.52, -1.82, 0.14, 0.2, { 200, 150, 30 }, { detail = true }),
		}
	end

	-- King's crown: a band, five points with ball tips and three jewels.
	do
		local list = {}
		for _, sp in ipairs({
			{ -0.66, -1.34, 0.28 },
			{ -0.33, -1.46, 0.3 },
			{ 0, -1.62, 0.42 },
			{ 0.33, -1.46, 0.3 },
			{ 0.66, -1.34, 0.28 },
		}) do
			add(list, { rect(sp[1], sp[2], sp[3], sp[3], GOLD, { rot = 45 }) })
		end
		add(list, { rect(0, -1.08, 1.66, 0.46, GOLD, { corner = 0.12 }) })
		for _, tip in ipairs({ { -0.66, -1.56 }, { -0.33, -1.7 }, { 0, -1.9 }, { 0.33, -1.7 }, { 0.66, -1.56 } }) do
			add(list, { oval(tip[1], tip[2], 0.15, 0.15, GOLD) })
		end
		add(list, { oval(-0.46, -1.06, 0.2, 0.2, BLUE, { detail = true }) })
		add(list, { oval(0, -1.06, 0.26, 0.26, { 220, 52, 70 }, { detail = true }) })
		add(list, { oval(0.46, -1.06, 0.2, 0.2, GREEN, { detail = true }) })
		parts.crown = list
	end

	return parts
end

Art.Parts = build()
local layersCache = {}

function Art.has(id)
	return Art.Parts[id] ~= nil
end

local function rgb(ui, color)
	return ui.color(color[1], color[2], color[3])
end

-- The frames a cosmetic is drawn with, bottom to top: contour, fill, details. Each entry is
-- { spec = part, layer = "outline" | "fill" | "detail", grow = units added on every side }.
local function toned(color)
	local gray = color[1] * 0.3 + color[2] * 0.59 + color[3] * 0.11
	return darken(mix(color, { gray, gray, gray }, MUTE), 0.03)
end

-- The designed part, scaled for wearing and with the muted colour.
local function worn(spec, scale)
	local copy = {}
	for key, value in pairs(spec) do
		copy[key] = value
	end
	copy.x = spec.x * scale
	copy.y = PIVOT_Y + (spec.y - PIVOT_Y) * scale
	copy.w = spec.w * scale
	copy.h = spec.h * scale
	copy.color = toned(spec.color)
	return copy
end

function Art.layers(id)
	local designed = id and Art.Parts[id]
	if not designed then
		return {}
	end
	local cached = layersCache[id]
	if cached then
		return cached
	end
	local scale = Art.Scale[id] or 1
	local parts = {}
	for index, spec in ipairs(designed) do
		parts[index] = worn(spec, scale)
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
	layersCache[id] = layers
	return layers
end

-- How many visible layers a cosmetic uses.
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
-- Existing part frames are reused on swaps; hidden surplus frames stay in the holder's local pool.
-- Passing nil / an unknown id hides the current drawing. `baseZ` is the ZIndex of the first frame.
function Art.apply(ui, holder, id, baseZ, minPixelSize, fallbackPixelSize)
    if not holder then
        return false
    end

    local pool = {}
    local children = type(holder.GetChildren) == "function" and holder:GetChildren() or holder.Children or {}
    for _, child in ipairs(children) do
        if child.Name == "CosmeticPart" and (typeof(child) == "Instance" or not child.Destroyed) then
            table.insert(pool, child)
        end
    end

    local layers = Art.layers(id)
    if #layers == 0 then
        for _, frame in ipairs(pool) do
            frame.Visible = false
        end
        return false
    end
    baseZ = baseZ or 24

    -- Optional culling for tiny shop thumbnails and mounted previews. A supplied fallbackPixelSize
    -- accounts for the ancestor UIScale before the first layout pass.
    local measuredSize
    if type(minPixelSize) == "number" and minPixelSize > 0 then
        local conservativeSize = type(fallbackPixelSize) == "number" and fallbackPixelSize > 0
            and fallbackPixelSize or nil
        local ok, size = pcall(function()
            return holder.AbsoluteSize
        end)
        if ok and size and size.X > 0 and size.Y > 0 then
            if conservativeSize then
                measuredSize = {
                    X = math.min(size.X, conservativeSize),
                    Y = math.min(size.Y, conservativeSize),
                }
            else
                measuredSize = size
            end
        elseif conservativeSize then
            measuredSize = { X = conservativeSize, Y = conservativeSize }
        end
    end

    local used = 0
    for index, entry in ipairs(layers) do
        local spec, grow = entry.spec, entry.grow
        local width, height = spec.w + grow * 2, spec.h + grow * 2
        local visibleAtTargetSize = not measuredSize
            or (width * measuredSize.X * 0.5 >= minPixelSize
                and height * measuredSize.Y * 0.5 >= minPixelSize)
        if visibleAtTargetSize then
            used += 1
            local frame = pool[used]
            if not frame then
                frame = ui.new("Frame")
                frame.Name = "CosmeticPart"
                frame.Parent = holder
                pool[used] = frame
            end
            frame.Visible = true
            frame.AnchorPoint = ui.vector(0.5, 0.5)
            frame.Position = ui.scale(0.5 + spec.x / 2, 0.5 + spec.y / 2)
            frame.Size = ui.scale(width / 2, height / 2)
            frame.BorderSizePixel = 0
            frame.Rotation = spec.rot or 0
            frame.ZIndex = baseZ + index
            frame.BackgroundTransparency = 0
            frame.BackgroundColor3 = rgb(ui, entry.layer == "outline" and INK or spec.color)

            local corner
            local nested = type(frame.GetChildren) == "function" and frame:GetChildren() or frame.Children or {}
            for _, child in ipairs(nested) do
                if child.ClassName == "UICorner" then
                    corner = child
                    break
                end
            end
            if not corner then
                corner = ui.new("UICorner")
                corner.Parent = frame
            end
            if spec.kind == "circle" then
                corner.CornerRadius = ui.circleCorner
            else
                -- The corner is a fraction of the shorter side; keep the same absolute radius after growing.
                local radius = (spec.corner or 0) * math.min(spec.w, spec.h) / math.min(width, height)
                corner.CornerRadius = ui.udim and ui.udim(math.min(0.5, radius), 0) or ui.circleCorner
            end
        end
    end

    for index = used + 1, #pool do
        pool[index].Visible = false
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
