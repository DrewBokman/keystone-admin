--!strict
--- Lets this player walk while a black hole pulls at them, see Server/Maw.

local Disguise = require("@Shared/Disguise")
local Drag = require("@Client/Effects/Disaster/Drag")

return function(_params: { [string]: any }): () -> ()
	return Drag(Disguise.Get("KeystoneTide"))
end
