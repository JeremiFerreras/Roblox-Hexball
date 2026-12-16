-- Country names in Spanish and small flags drawn with frames (no images, no flag emoji).
-- Flags are simplified: stripes plus at most one mark. An unknown country shows its two letters.
local CountryFlags = {}

local function c(r, g, b)
	return Color3.fromRGB(r, g, b)
end
local RED, WHITE, BLUE, GREEN = c(206, 17, 38), c(245, 245, 245), c(0, 45, 98), c(0, 135, 81)
local YELLOW, BLACK, SKY = c(252, 209, 22), c(20, 20, 20), c(116, 172, 223)

-- h = horizontal stripes { colour, share }, v = vertical ones; dot = centre disc; cross = centred cross;
-- canton = top-left block.
local COUNTRIES = {
	DO = { "República Dominicana", h = { { BLUE, 1 }, { RED, 1 } }, checker = { RED, BLUE }, cross = WHITE },
	MX = { "México", v = { { GREEN, 1 }, { WHITE, 1 }, { RED, 1 } }, dot = c(140, 100, 40) },
	AR = { "Argentina", h = { { SKY, 1 }, { WHITE, 1 }, { SKY, 1 } }, dot = YELLOW },
	CO = { "Colombia", h = { { YELLOW, 2 }, { BLUE, 1 }, { RED, 1 } } },
	CL = { "Chile", h = { { WHITE, 1 }, { RED, 1 } }, canton = BLUE },
	PE = { "Perú", v = { { RED, 1 }, { WHITE, 1 }, { RED, 1 } } },
	VE = { "Venezuela", h = { { YELLOW, 1 }, { BLUE, 1 }, { RED, 1 } } },
	EC = { "Ecuador", h = { { YELLOW, 2 }, { BLUE, 1 }, { RED, 1 } }, dot = c(120, 90, 50) },
	BO = { "Bolivia", h = { { RED, 1 }, { YELLOW, 1 }, { GREEN, 1 } } },
	PY = { "Paraguay", h = { { RED, 1 }, { WHITE, 1 }, { BLUE, 1 } } },
	UY = { "Uruguay", h = { { WHITE, 1 }, { BLUE, 1 }, { WHITE, 1 }, { BLUE, 1 }, { WHITE, 1 } }, canton = YELLOW },
	BR = { "Brasil", h = { { GREEN, 1 } }, dot = YELLOW },
	GT = { "Guatemala", v = { { SKY, 1 }, { WHITE, 1 }, { SKY, 1 } } },
	HN = { "Honduras", h = { { BLUE, 1 }, { WHITE, 1 }, { BLUE, 1 } }, dot = BLUE },
	SV = { "El Salvador", h = { { BLUE, 1 }, { WHITE, 1 }, { BLUE, 1 } } },
	NI = { "Nicaragua", h = { { SKY, 1 }, { WHITE, 1 }, { SKY, 1 } } },
	CR = { "Costa Rica", h = { { BLUE, 1 }, { WHITE, 1 }, { RED, 2 }, { WHITE, 1 }, { BLUE, 1 } } },
	PA = { "Panamá", h = { { WHITE, 1 }, { BLUE, 1 } }, canton = RED },
	CU = { "Cuba", h = { { BLUE, 1 }, { WHITE, 1 }, { BLUE, 1 }, { WHITE, 1 }, { BLUE, 1 } }, canton = RED },
	PR = { "Puerto Rico", h = { { RED, 1 }, { WHITE, 1 }, { RED, 1 }, { WHITE, 1 }, { RED, 1 } }, canton = BLUE },
	US = { "Estados Unidos", h = { { RED, 1 }, { WHITE, 1 }, { RED, 1 }, { WHITE, 1 }, { RED, 1 } }, canton = BLUE },
	ES = { "España", h = { { RED, 1 }, { YELLOW, 2 }, { RED, 1 } } },
	FR = { "Francia", v = { { BLUE, 1 }, { WHITE, 1 }, { RED, 1 } } },
	IT = { "Italia", v = { { GREEN, 1 }, { WHITE, 1 }, { RED, 1 } } },
	DE = { "Alemania", h = { { BLACK, 1 }, { RED, 1 }, { YELLOW, 1 } } },
	NL = { "Países Bajos", h = { { RED, 1 }, { WHITE, 1 }, { BLUE, 1 } } },
	PL = { "Polonia", h = { { WHITE, 1 }, { RED, 1 } } },
	PT = { "Portugal", v = { { GREEN, 2 }, { RED, 3 } }, dot = YELLOW },
	GB = { "Reino Unido", h = { { BLUE, 1 } }, cross = RED },
	CA = { "Canadá", v = { { RED, 1 }, { WHITE, 2 }, { RED, 1 } }, dot = RED },
	JP = { "Japón", h = { { WHITE, 1 } }, dot = RED },
}

function CountryFlags.name(code)
	local country = type(code) == "string" and COUNTRIES[code]
	if country then
		return country[1]
	end
	return type(code) == "string" and #code == 2 and code or "País desconocido"
end

local function block(parent, x, y, width, height, color, z)
	local item = Instance.new("Frame")
	item.Position = UDim2.fromScale(x, y)
	item.Size = UDim2.fromScale(width, height)
	item.BackgroundColor3 = color
	item.BorderSizePixel = 0
	item.ZIndex = z
	item.Parent = parent
	return item
end

-- Draws the flag of `code` filling `host` (which it empties first).
function CountryFlags.draw(host, code)
	for _, child in ipairs(host:GetChildren()) do
		child:Destroy()
	end
	local z = host.ZIndex
	local country = type(code) == "string" and COUNTRIES[code]
	if not country then
		local letters = Instance.new("TextLabel")
		letters.Name = "Letters"
		letters.Size = UDim2.fromScale(1, 1)
		letters.BackgroundColor3 = c(90, 100, 90)
		letters.BorderSizePixel = 0
		letters.Font = Enum.Font.GothamBold
		letters.TextSize = 12
		letters.TextColor3 = WHITE
		letters.Text = type(code) == "string" and code or "?"
		letters.ZIndex = z + 1
		letters.Parent = host
		return
	end
	local stripes, vertical = country.h or country.v, country.v ~= nil
	local total, at = 0, 0
	for _, stripe in ipairs(stripes) do
		total += stripe[2]
	end
	for _, stripe in ipairs(stripes) do
		local share = stripe[2] / total
		if vertical then
			block(host, at, 0, share, 1, stripe[1], z + 1)
		else
			block(host, 0, at, 1, share, stripe[1], z + 1)
		end
		at += share
	end
	if country.checker then
		block(host, 0, 0, 0.5, 0.5, country.checker[2], z + 2)
		block(host, 0.5, 0, 0.5, 0.5, country.checker[1], z + 2)
		block(host, 0, 0.5, 0.5, 0.5, country.checker[1], z + 2)
		block(host, 0.5, 0.5, 0.5, 0.5, country.checker[2], z + 2)
	end
	if country.canton then
		block(host, 0, 0, 0.42, 0.5, country.canton, z + 2)
	end
	if country.cross then
		block(host, 0.43, 0, 0.14, 1, country.cross, z + 3)
		block(host, 0, 0.39, 1, 0.22, country.cross, z + 3)
	end
	if country.dot then
		local dot = block(host, 0.5, 0.5, 0.24, 0.36, country.dot, z + 3)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = dot
	end
end

return CountryFlags
