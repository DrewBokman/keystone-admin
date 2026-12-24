--!strict
--[[
	Tells the server where the player aims with their rocket launcher. Where the rocket flies and what it does is decided
	there, see Server/Services/RocketLauncher. Client/Effects/Rockets draws it.

	Params: Cooldown, the seconds until the next rocket is loaded.
]]

local Client = script.Parent.Parent
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)
local Shooter = require(script.Parent.Wield.Shooter)

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	Shooter(scope, {
		Marker = "KeystoneRocket",
		Cooldown = params.Cooldown,
		Shoot = function(ray)
			local isDone, message = Net.UseTool("rocket", { Origin = ray.Origin, Direction = ray.Direction })
			return isDone, message
		end,
	})
	return function()
		scope:Destroy()
	end
end
