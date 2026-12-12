-- A compact table of per-player match statistics, shared by the end-of-match card and the Tab panel.
-- Rows are built once; render() only rewrites text. Presentation only: the numbers come from the server's
-- MatchPerformance snapshot (goals, assists, passes, shotsOnTarget, points...), already sorted.
local MatchStatsTable = {}
MatchStatsTable.__index = MatchStatsTable

local INK = Color3.fromRGB(244, 247, 232)
local MUTED = Color3.fromRGB(172, 190, 166)
local ROW = Color3.fromRGB(34, 52, 40)
local ROW_FIRST = Color3.fromRGB(47, 71, 49)
local ROW_YOU = Color3.fromRGB(62, 92, 58)
local ACCENT = Color3.fromRGB(119, 239, 148)

local TEAM_COLORS = {
	redBlue = { red = Color3.fromRGB(221, 143, 132), blue = Color3.fromRGB(150, 183, 224) },
	blackWhite = { red = Color3.fromRGB(199, 207, 195), blue = Color3.fromRGB(245, 247, 240) },
}

-- Standard columns. width in pixels; `format` turns a record into the cell text.
local function whole(id)
	return function(record)
		return tostring(math.floor(tonumber(record[id]) or 0))
	end
end
MatchStatsTable.Columns = {
	goals = { id = "goals", title = "GOL", width = 38, format = whole("goals") },
	assists = { id = "assists", title = "ASI", width = 38, format = whole("assists") },
	passes = { id = "passes", title = "PAS", width = 38, format = whole("passes") },
	shots = { id = "shots", title = "TIR", width = 38, format = whole("shotsOnTarget") },
	points = {
		id = "points", title = "PTS", width = 50,
		format = function(record)
			local points = math.floor(tonumber(record.points) or 0)
			return points < 0 and tostring(points) or ("+" .. tostring(points))
		end,
		color = ACCENT,
	},
}

-- Text of one cell. Pure.
function MatchStatsTable.cellText(column, record)
	return column.format(record)
end

-- The name shown for a player. Pure.
function MatchStatsTable.nameOf(record)
	local name = record.displayName or record.name or "Jugador"
	if record.isBot == true then
		return name .. " · BOT"
	end
	return name
end

-- options: parent, width, columns (list of MatchStatsTable.Columns entries), maxRows (8), rowHeight (26),
-- headerHeight (16), gap (4), Position
function MatchStatsTable.new(options)
	local self = setmetatable({}, MatchStatsTable)
	self.columns = options.columns
	self.maxRows = options.maxRows or 8
	local rowHeight = options.rowHeight or 26
	local headerHeight = options.headerHeight or 16
	local gap = options.gap or 4
	local width = options.width
	self.height = headerHeight + gap + self.maxRows * (rowHeight + gap) - gap

	local frame = Instance.new("Frame")
	frame.Name = "MatchStatsTable"
	frame.BackgroundTransparency = 1
	frame.Position = options.position or UDim2.fromOffset(0, 0)
	frame.Size = UDim2.fromOffset(width, self.height)
	frame.Parent = options.parent
	self.frame = frame

	-- Columns are laid out from the right edge; the name takes what is left.
	local x = width - 8
	for index = #self.columns, 1, -1 do
		x -= self.columns[index].width
		self.columns[index].x = x
	end
	local nameX, nameWidth = 36, x - 36 - 4

	local function label(parent, name, text, position, size, font, textSize, color, alignment)
		local item = Instance.new("TextLabel")
		item.Name = name
		item.Position = position
		item.Size = size
		item.BackgroundTransparency = 1
		item.Font = font
		item.Text = text
		item.TextSize = textSize
		item.TextColor3 = color
		item.TextXAlignment = alignment or Enum.TextXAlignment.Center
		item.Parent = parent
		return item
	end

	label(frame, "NameHeader", "JUGADOR", UDim2.fromOffset(nameX, 0), UDim2.fromOffset(nameWidth, headerHeight),
		Enum.Font.GothamBold, 9, MUTED, Enum.TextXAlignment.Left)
	for _, column in ipairs(self.columns) do
		label(frame, "Header_" .. column.id, column.title, UDim2.fromOffset(column.x, 0),
			UDim2.fromOffset(column.width, headerHeight), Enum.Font.GothamBold, 9, MUTED)
	end

	self.rows = {}
	for index = 1, self.maxRows do
		local top = headerHeight + gap + (index - 1) * (rowHeight + gap)
		local row = Instance.new("Frame")
		row.Name = "Row_" .. tostring(index)
		row.Position = UDim2.fromOffset(0, top)
		row.Size = UDim2.fromOffset(width, rowHeight)
		row.BackgroundColor3 = index == 1 and ROW_FIRST or ROW
		row.BackgroundTransparency = index == 1 and 0.05 or 0.28
		row.BorderSizePixel = 0
		row.Visible = false
		row.Parent = frame
		Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)
		local swatch = Instance.new("Frame")
		swatch.Name = "TeamMark"
		swatch.Position = UDim2.fromOffset(0, 4)
		swatch.Size = UDim2.fromOffset(4, rowHeight - 8)
		swatch.BorderSizePixel = 0
		swatch.Parent = row
		local rank = label(row, "Rank", tostring(index), UDim2.fromOffset(8, 0), UDim2.fromOffset(22, rowHeight),
			Enum.Font.GothamBlack, 12, index == 1 and Color3.fromRGB(160, 230, 150) or Color3.fromRGB(184, 198, 178))
		local name = label(row, "Name", "", UDim2.fromOffset(nameX, 0), UDim2.fromOffset(nameWidth, rowHeight),
			Enum.Font.GothamBold, 12, INK, Enum.TextXAlignment.Left)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local cells = {}
		for _, column in ipairs(self.columns) do
			cells[column.id] = label(row, "Cell_" .. column.id, "", UDim2.fromOffset(column.x, 0),
				UDim2.fromOffset(column.width, rowHeight), Enum.Font.GothamBlack, 12, column.color or INK)
		end
		self.rows[index] = { frame = row, swatch = swatch, rank = rank, name = name, cells = cells, first = index == 1 }
	end
	return self
end

-- players: sorted list of snapshot records. options: theme ("redBlue" | "blackWhite"), youUserId.
function MatchStatsTable:render(players, options)
	options = options or {}
	local colors = TEAM_COLORS[options.theme] or TEAM_COLORS.redBlue
	for index, widgets in ipairs(self.rows) do
		local record = players[index]
		widgets.frame.Visible = record ~= nil
		if record then
			widgets.name.Text = MatchStatsTable.nameOf(record)
			widgets.swatch.BackgroundColor3 = colors[record.team] or MUTED
			local isYou = options.youUserId ~= nil and record.userId == options.youUserId
			widgets.frame.BackgroundColor3 = isYou and ROW_YOU or (widgets.first and ROW_FIRST or ROW)
			widgets.frame.BackgroundTransparency = (isYou or widgets.first) and 0.05 or 0.28
			for _, column in ipairs(self.columns) do
				widgets.cells[column.id].Text = MatchStatsTable.cellText(column, record)
			end
		end
	end
end

return MatchStatsTable
