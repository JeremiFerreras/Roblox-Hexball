-- Serializes what one client's screen shows: every visible GUI object with its final rectangle
-- and the properties the renderer (sim/render.py) needs.
local Snapshot = {}

local function round(value)
	return math.floor(value * 10 + 0.5) / 10
end

local function color(value)
	return { math.floor(value.R * 255 + 0.5), math.floor(value.G * 255 + 0.5), math.floor(value.B * 255 + 0.5) }
end

function Snapshot.capture(sim, client)
	local system, layout, enum = sim.system, sim.layout, sim.enum
	local record = system.record
	local cache = {}

	local function visit(inst)
		local rec = record(inst)
		local x, y, w, h, k = layout.rect(inst, cache)
		local node = { c = rec.class, n = rec.name, r = { round(x), round(y), round(w), round(h) } }
		node.z = inst.ZIndex
		if inst.Rotation ~= 0 then
			node.rot = round(inst.Rotation)
		end
		if inst.ClipsDescendants or rec.class == "ScrollingFrame" or rec.class == "CanvasGroup" then
			node.clip = true
		end
		if inst.BackgroundTransparency < 1 then
			node.bg = color(inst.BackgroundColor3)
			node.bgt = inst.BackgroundTransparency
		end
		if rec.class == "CanvasGroup" then
			node.group = inst.GroupTransparency
		end
		if rec.def.props.Text ~= nil then
			local content = inst.Text
			local isPlaceholder = rec.class == "TextBox" and content == ""
			if isPlaceholder then
				content = inst.PlaceholderText
			end
			if content ~= "" and inst.TextTransparency < 1 then
				node.text = content
				node.tc = color(isPlaceholder and inst.PlaceholderColor3 or inst.TextColor3)
				node.tt = inst.TextTransparency
				node.ts = inst.TextSize * k
				node.font = inst.Font.Name
				node.xa = inst.TextXAlignment.Name
				node.ya = inst.TextYAlignment.Name
				node.scaled = inst.TextScaled or nil
				node.wrap = inst.TextWrapped or nil
				node.rich = inst.RichText or nil
				node.k = k
				if inst.TextStrokeTransparency < 1 then
					node.stroke_text = color(inst.TextStrokeColor3)
					node.stroke_text_t = inst.TextStrokeTransparency
				end
				local limit = layout.child(inst, "UITextSizeConstraint")
				if limit then
					node.tmin, node.tmax = limit.MinTextSize * k, limit.MaxTextSize * k
				end
				local padding = layout.child(inst, "UIPadding")
				if padding then
					node.pad = {
						round(padding.PaddingLeft.Scale * w + padding.PaddingLeft.Offset * k),
						round(padding.PaddingTop.Scale * h + padding.PaddingTop.Offset * k),
						round(padding.PaddingRight.Scale * w + padding.PaddingRight.Offset * k),
						round(padding.PaddingBottom.Scale * h + padding.PaddingBottom.Offset * k),
					}
				end
			end
		end
		if rec.class == "ImageLabel" and inst.Image ~= "" then
			node.image = inst.Image
		end
		local corner = layout.child(inst, "UICorner")
		if corner then
			local radius = corner.CornerRadius
			node.corner = round(math.min(radius.Scale * math.min(w, h) + radius.Offset * k, math.min(w, h) / 2))
		end
		local stroke = layout.child(inst, "UIStroke")
		if stroke and stroke.Enabled and stroke.Transparency < 1 and stroke.Thickness > 0 then
			node.stroke = {
				color = color(stroke.Color), w = round(stroke.Thickness * k), t = stroke.Transparency,
				text = stroke.ApplyStrokeMode == enum.ApplyStrokeMode.Contextual and rec.def.props.Text ~= nil,
			}
		end
		local gradient = layout.child(inst, "UIGradient")
		if gradient and gradient.Enabled then
			local colors, alphas = {}, {}
			for _, key in ipairs(gradient.Color.Keypoints) do
				local c = color(key.Value)
				colors[#colors + 1] = { key.Time, c[1], c[2], c[3] }
			end
			for _, key in ipairs(gradient.Transparency.Keypoints) do
				alphas[#alphas + 1] = { key.Time, key.Value }
			end
			node.gradient = { colors = colors, alphas = alphas, rot = gradient.Rotation }
		end
		local children = {}
		for index, child in ipairs(rec.children) do
			if record(child).def.isa.GuiObject then
				if child.Visible then
					children[#children + 1] = { inst = child, index = index, z = child.ZIndex }
				end
			elseif record(child).class == "Folder" then
				for sub, inner in ipairs(record(child).children) do
					if record(inner).def.isa.GuiObject and inner.Visible then
						children[#children + 1] = { inst = inner, index = index + sub / 100000, z = inner.ZIndex }
					end
				end
			end
		end
		if #children > 0 then
			table.sort(children, function(a, b)
				if a.z ~= b.z then
					return a.z < b.z
				end
				return a.index < b.index
			end)
			node.children = {}
			for _, entry in ipairs(children) do
				node.children[#node.children + 1] = visit(entry.inst)
			end
		end
		return node
	end

	local screens = {}
	for index, gui in ipairs(record(client.playerGui).children) do
		if record(gui).class == "ScreenGui" and gui.Enabled then
			screens[#screens + 1] = { gui = gui, index = index }
		end
	end
	table.sort(screens, function(a, b)
		if a.gui.DisplayOrder ~= b.gui.DisplayOrder then
			return a.gui.DisplayOrder < b.gui.DisplayOrder
		end
		return a.index < b.index
	end)
	local frame = { w = client.viewport.X, h = client.viewport.Y, screens = {} }
	for _, entry in ipairs(screens) do
		local children = {}
		for index, child in ipairs(record(entry.gui).children) do
			if record(child).def.isa.GuiObject and child.Visible then
				children[#children + 1] = { inst = child, index = index, z = child.ZIndex }
			end
		end
		table.sort(children, function(a, b)
			if a.z ~= b.z then
				return a.z < b.z
			end
			return a.index < b.index
		end)
		local out = {}
		for _, item in ipairs(children) do
			out[#out + 1] = visit(item.inst)
		end
		frame.screens[#frame.screens + 1] = { name = record(entry.gui).name, children = out }
	end
	return frame
end

return Snapshot
