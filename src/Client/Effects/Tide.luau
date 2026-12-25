--!strict
--- Lets this player walk while a black hole pulls at them, see Server/Services/Maw.

local Client = script.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Drag = require(Client.Effects.Disaster.Drag)

return function(_params: { [string]: any }): () -> ()
	return Drag(Disguise.Get("KeystoneTide"))
end
