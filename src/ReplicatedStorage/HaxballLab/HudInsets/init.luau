-- Where the row of round HUD buttons (leave, settings, style) sits at the top of the screen.
--
-- Our ScreenGuis ignore the GUI inset, so y = 0 is the very top of the window. Roblox draws its own top bar
-- (menu, chat) there, and our buttons share its row: their centre goes on the bar's centre line. Adding the
-- bar's height on top of that (what the HUD did before) pushed the buttons a row lower, onto the pitch, in the
-- real client; Studio's emulated bar hid the mistake.
-- Pure apart from the optional GuiService argument, so the numbers are unit-tested.
local HudInsets = {}

HudInsets.ButtonSize = 44
HudInsets.MinTop = 4
-- Used when neither the top-bar rectangle nor the GUI inset says how tall the bar is.
HudInsets.DefaultBarHeight = 58

-- Height of Roblox's top bar in pixels. `guiService` is GuiService (nil in tests); `fallback` is used last.
function HudInsets.barHeight(guiService, fallback)
	local height = 0
	if guiService then
		local ok, rect = pcall(function()
			return guiService.TopbarInset
		end)
		if ok and rect and rect.Height and rect.Height > 0 then
			height = rect.Height
		end
		if height <= 0 then
			local okInset, inset = pcall(function()
				return guiService:GetGuiInset()
			end)
			if okInset and inset and inset.Y > 0 then
				height = inset.Y
			end
		end
	end
	if height <= 0 then
		height = fallback or HudInsets.DefaultBarHeight
	end
	return height
end

-- Top edge for a control of `size` pixels centred on a bar of `barHeight`.
function HudInsets.rowTop(barHeight, size)
	size = size or HudInsets.ButtonSize
	return math.max(HudInsets.MinTop, math.floor((barHeight - size) / 2 + 0.5))
end

-- Where the n-th round HUD button goes (1 = leave, 2 = settings, 3 = style) on a screen `width` px wide.
--   wide    (>= CompactWidth): one row to the right of Roblox's own buttons, on the bar's centre line.
--   compact (phones and small windows in landscape): the scoreboard and timer take the middle of the top, so the
--           buttons stack down the left edge under the bar instead of running into the scoreboard.
-- Portrait (< NarrowWidth) has its own layout in the HUD and is not handled here.
HudInsets.NarrowWidth = 520
HudInsets.CompactWidth = 1000
HudInsets.RowLeft = 184
HudInsets.RowStep = 54
function HudInsets.slot(width, barHeight, index)
	if width < HudInsets.CompactWidth then
		local size = 40
		return { x = 12, y = barHeight + 8 + (index - 1) * (size + 8), size = size, compact = true }
	end
	return {
		x = HudInsets.RowLeft + (index - 1) * HudInsets.RowStep,
		y = HudInsets.rowTop(barHeight, HudInsets.ButtonSize),
		size = HudInsets.ButtonSize,
		compact = false,
	}
end

return HudInsets
