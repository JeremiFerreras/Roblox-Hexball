-- The only host difference the simulator cares about: how to compile a script with its own globals.
local Compat = {}

function Compat.compile(source, chunkName, env)
	if setfenv then
		local chunk, failure = loadstring(source, "=" .. chunkName)
		if not chunk then
			error("compile error: " .. tostring(failure), 0)
		end
		setfenv(chunk, env)
		return chunk
	end
	local chunk, failure = load(source, "=" .. chunkName, "t", env)
	if not chunk then
		error("compile error: " .. tostring(failure), 0)
	end
	return chunk
end

return Compat
