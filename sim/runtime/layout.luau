-- Screen geometry of GUI objects: UDim2, anchor points, padding, list layouts, aspect ratio
-- constraints, scrolling canvases and UIScale. The game reads it (AbsoluteSize/Position, touch
-- hit tests) and the renderer draws it, so both always agree.
local Layout = {}

function Layout.new(system, types, enum)
	local Vector2 = types.Vector2
	local self = {}
	local record = system.record

	local function child(inst, className)
		for _, other in ipairs(record(inst).children) do
			if record(other).class == className then
				return other
			end
		end
		return nil
	end
	self.child = child

	local function isGuiObject(inst)
		return record(inst).def.isa.GuiObject == true
	end

	local function aspect(inst, w, h, parentW, parentH)
		local constraint = child(inst, "UIAspectRatioConstraint")
		if not constraint then
			return w, h
		end
		local ratio = constraint.AspectRatio
		if constraint.AspectType == enum.AspectType.ScaleWithParentSize then
			if constraint.DominantAxis == enum.DominantAxis.Width then
				w = parentW
				h = w / ratio
				if h > parentH then
					h = parentH
					w = h * ratio
				end
			else
				h = parentH
				w = h * ratio
				if w > parentW then
					w = parentW
					h = w / ratio
				end
			end
		elseif h <= 0 or w <= 0 then
			return 0, 0 -- FitWithinMaxSize never grows an axis
		elseif w / h > ratio then
			w = h * ratio
		else
			h = w / ratio
		end
		return w, h
	end

	local function size(inst, parentW, parentH)
		local s = inst.Size
		local w = s.X.Scale * parentW + s.X.Offset
		local h = s.Y.Scale * parentH + s.Y.Offset
		local limit = child(inst, "UISizeConstraint")
		if limit then
			w = math.max(limit.MinSize.X, math.min(limit.MaxSize.X, w))
			h = math.max(limit.MinSize.Y, math.min(limit.MaxSize.Y, h))
		end
		return aspect(inst, math.max(0, w), math.max(0, h), parentW, parentH)
	end

	local compute

	-- Content box (unscaled) that children of `inst` are laid out in.
	local function contentBox(inst, box)
		local x, y, w, h = box.x, box.y, box.w, box.h
		if record(inst).class == "ScrollingFrame" then
			local canvas = inst.CanvasSize
			local cw = math.max(w, canvas.X.Scale * w + canvas.X.Offset)
			local ch = math.max(0, canvas.Y.Scale * h + canvas.Y.Offset)
			if inst.AutomaticCanvasSize == enum.AutomaticSize.Y then
				local total, count = 0, 0
				local list = child(inst, "UIListLayout")
				for _, item in ipairs(record(inst).children) do
					if isGuiObject(item) and item.Visible then
						local _, itemH = size(item, w, h)
						if list then
							total = total + itemH
							count = count + 1
						else
							total = math.max(total, item.Position.Y.Offset + itemH)
						end
					end
				end
				if list and count > 1 then
					total = total + (count - 1) * list.Padding.Offset
				end
				local padding = child(inst, "UIPadding")
				if padding then
					total = total + padding.PaddingTop.Offset + padding.PaddingBottom.Offset
				end
				ch = math.max(ch, total)
			end
			ch = math.max(h, ch)
			local scroll = inst.CanvasPosition
			x, y, w, h = x - scroll.X, y - scroll.Y, cw, ch
		end
		local padding = child(inst, "UIPadding")
		if padding then
			local left = padding.PaddingLeft.Scale * w + padding.PaddingLeft.Offset
			local right = padding.PaddingRight.Scale * w + padding.PaddingRight.Offset
			local top = padding.PaddingTop.Scale * h + padding.PaddingTop.Offset
			local bottom = padding.PaddingBottom.Scale * h + padding.PaddingBottom.Offset
			x, y, w, h = x + left, y + top, math.max(0, w - left - right), math.max(0, h - top - bottom)
		end
		return x, y, w, h
	end

	local function listPosition(parent, list, target, px, py, pw, ph)
		local items = {}
		for index, item in ipairs(record(parent).children) do
			if isGuiObject(item) and item.Visible then
				items[#items + 1] = { item = item, index = index }
			end
		end
		table.sort(items, function(a, b)
			if list.SortOrder == enum.SortOrder.LayoutOrder then
				if a.item.LayoutOrder ~= b.item.LayoutOrder then
					return a.item.LayoutOrder < b.item.LayoutOrder
				end
			elseif a.item.Name ~= b.item.Name then
				return a.item.Name < b.item.Name
			end
			return a.index < b.index
		end)
		local horizontal = list.FillDirection == enum.FillDirection.Horizontal
		local extent = horizontal and pw or ph
		local gap = list.Padding.Scale * extent + list.Padding.Offset
		local total, before, own = 0, 0, nil
		for i, entry in ipairs(items) do
			local w, h = size(entry.item, pw, ph)
			if entry.item == target then
				before = total
				own = { w = w, h = h }
			end
			total = total + (horizontal and w or h) + (i < #items and gap or 0)
		end
		if not own then
			return nil
		end
		local x, y = px, py
		if horizontal then
			if list.HorizontalAlignment == enum.HorizontalAlignment.Center then
				x = px + (pw - total) / 2
			elseif list.HorizontalAlignment == enum.HorizontalAlignment.Right then
				x = px + pw - total
			end
			x = x + before
			if list.VerticalAlignment == enum.VerticalAlignment.Center then
				y = py + (ph - own.h) / 2
			elseif list.VerticalAlignment == enum.VerticalAlignment.Bottom then
				y = py + ph - own.h
			end
		else
			if list.VerticalAlignment == enum.VerticalAlignment.Center then
				y = py + (ph - total) / 2
			elseif list.VerticalAlignment == enum.VerticalAlignment.Bottom then
				y = py + ph - total
			end
			y = y + before
			if list.HorizontalAlignment == enum.HorizontalAlignment.Center then
				x = px + (pw - own.w) / 2
			elseif list.HorizontalAlignment == enum.HorizontalAlignment.Right then
				x = px + pw - own.w
			end
		end
		return x, y, own.w, own.h
	end

	-- Unscaled box plus the accumulated UIScale transform: screen = k * unscaled + (tx, ty).
	compute = function(inst, cache)
		if cache and cache[inst] then
			return cache[inst]
		end
		local rec = record(inst)
		local result
		if rec.def.isa.LayerCollector then
			local viewport = rec.world.viewport
			local top = inst.IgnoreGuiInset and 0 or rec.world.inset
			result = { x = 0, y = top, w = viewport.X, h = viewport.Y - top, k = 1, tx = 0, ty = 0 }
		else
			local parent = rec.parent
			if not parent then
				result = { x = 0, y = 0, w = 0, h = 0, k = 1, tx = 0, ty = 0 }
			elseif not isGuiObject(parent) and not record(parent).def.isa.LayerCollector then
				result = compute(parent, cache) -- folders and the like are transparent to layout
				if isGuiObject(inst) then
					result = { x = result.x, y = result.y, w = result.w, h = result.h, k = result.k, tx = result.tx,
						ty = result.ty }
				end
			else
				local pbox = compute(parent, cache)
				local px, py, pw, ph = contentBox(parent, pbox)
				local x, y, w, h
				local list = child(parent, "UIListLayout")
				if list then
					x, y, w, h = listPosition(parent, list, inst, px, py, pw, ph)
				end
				if not x then
					w, h = size(inst, pw, ph)
					local pos, anchor = inst.Position, inst.AnchorPoint
					x = px + pos.X.Scale * pw + pos.X.Offset - anchor.X * w
					y = py + pos.Y.Scale * ph + pos.Y.Offset - anchor.Y * h
				end
				local k, tx, ty = pbox.k, pbox.tx, pbox.ty
				local scale = child(inst, "UIScale")
				if scale and scale.Scale ~= 1 then
					local s = scale.Scale
					local anchor = inst.AnchorPoint
					local ax, ay = x + anchor.X * w, y + anchor.Y * h
					-- screen = parent(ax + s * (u - ax))
					tx = tx + k * ax * (1 - s)
					ty = ty + k * ay * (1 - s)
					k = k * s
				end
				result = { x = x, y = y, w = w, h = h, k = k, tx = tx, ty = ty }
			end
		end
		if cache then
			cache[inst] = result
		end
		return result
	end

	function self.rect(inst, cache)
		local box = compute(inst, cache)
		return box.k * box.x + box.tx, box.k * box.y + box.ty, box.k * box.w, box.k * box.h, box.k
	end

	function self.absoluteSize(inst)
		local _, _, w, h = self.rect(inst)
		return Vector2.new(w, h)
	end

	function self.absolutePosition(inst)
		local x, y = self.rect(inst)
		-- Roblox reports positions below the top bar inset.
		return Vector2.new(x, y - record(inst).world.inset)
	end

	return self
end

return Layout
