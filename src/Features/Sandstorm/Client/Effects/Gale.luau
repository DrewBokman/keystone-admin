--!strict
--- Lets this player walk in the wind of a sandstorm, slower against it. Nobody is moved while they stand, see
--- Server/Sand.

local Disguise = require("@Shared/Disguise")
local Drag = require("@Client/Effects/Disaster/Drag")

return function(_params: { [string]: any }): () -> ()
	return Drag(Disguise.Get("KeystoneGale"), true)
end
