--!strict
--- Lets this player walk while the wind of a tornado pulls at them, see Server/Services/Whirl.

local Client = script.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Drag = require(Client.Effects.Disaster.Drag)

return function(_params: { [string]: any }): () -> ()
	return Drag(Disguise.Get("KeystoneWind"))
end
