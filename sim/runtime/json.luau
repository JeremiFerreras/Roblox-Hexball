-- Minimal JSON encoder for the simulator output protocol.
local Json = {}

local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function quote(text)
	return '"' .. string.gsub(text, '[%c"\\]', function(ch)
		return escapes[ch] or string.format("\\u%04x", string.byte(ch))
	end) .. '"'
end

local function write(value, out)
	local kind = type(value)
	if kind == "string" then
		out[#out + 1] = quote(value)
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			out[#out + 1] = "null"
		elseif value == math.floor(value) and math.abs(value) < 1e15 then
			out[#out + 1] = string.format("%.0f", value)
		else
			out[#out + 1] = string.format("%.3f", value)
		end
	elseif kind == "boolean" then
		out[#out + 1] = value and "true" or "false"
	elseif kind == "table" then
		if value[1] ~= nil or next(value) == nil then
			out[#out + 1] = "["
			for index, item in ipairs(value) do
				if index > 1 then
					out[#out + 1] = ","
				end
				write(item, out)
			end
			out[#out + 1] = "]"
		else
			local keys = {}
			for key in pairs(value) do
				keys[#keys + 1] = tostring(key)
			end
			table.sort(keys)
			out[#out + 1] = "{"
			for index, key in ipairs(keys) do
				if index > 1 then
					out[#out + 1] = ","
				end
				out[#out + 1] = quote(key)
				out[#out + 1] = ":"
				write(value[key], out)
			end
			out[#out + 1] = "}"
		end
	else
		out[#out + 1] = "null"
	end
end

function Json.encode(value)
	local out = {}
	write(value, out)
	return table.concat(out)
end

return Json
