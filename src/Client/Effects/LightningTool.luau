--!strict
--[[
	Tells the server where the player aims with their lightning staff. What comes of it is decided there, see
	Server/Services/LightningTool.

	Params: Cooldown, the seconds that the staff takes to charge.
]]

local Client = script.Parent.Parent
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)
local Shooter = require(script.Parent.Wield.Shooter)

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	Shooter(scope, {
		Marker = "KeystoneOrb",
		Cooldown = params.Cooldown,
		Shoot = function(ray)
			return Net.Strike(ray.Origin, ray.Direction), nil
		end,
	})
	return function()
		scope:Destroy()
	end
end
