--!strict
--[[
	Tells the server where the player aims with their freeze ray. Whom it hits is decided there, see
	Server/Services/FreezeRay. Client/Effects/Frost draws the beam and the ice.

	Params: Cooldown, the seconds that the ray takes to charge.
]]

local Client = script.Parent.Parent
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)
local Shooter = require(script.Parent.Wield.Shooter)

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	Shooter(scope, {
		Marker = "KeystoneTank",
		Cooldown = params.Cooldown,
		Shoot = function(ray)
			local isDone, message = Net.UseTool("freeze", { Origin = ray.Origin, Direction = ray.Direction })
			return isDone, message
		end,
	})
	return function()
		scope:Destroy()
	end
end
