--!strict
--- Names for what players can see of Keystone. Not built yet: everything keeps its readable name.

local Disguise = {}

--- The name that something has in this server.
function Disguise.Get(readable: string): string
	return readable
end

return Disguise
