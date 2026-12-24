--!strict
--[[
	The holder's half of a tool that does something where they click, tap or pull the trigger.

		Shooter(scope, { Marker = "KeystoneOrb", Cooldown = 1.8, Shoot = function(ray) return Net.UseTool("strike", ray) end })

	Shoot asks the server and returns whether it did, and something to tell the player if there is. What comes of it is
	decided there.
]]

local Client = script.Parent.Parent.Parent
local Aim = require(script.Parent.Aim)
local Follow = require(script.Parent.Follow)
local Scope = require(Client.Core.Scope)
local Toasts = require(Client.Stores.Toasts)

export type Options = {
	--- The part that tells such a tool from others.
	Marker: string,
	--- Seconds that it takes to charge. The server knows better when that is over. Here it only saves requests that
	--- would be refused.
	Cooldown: number,
	Shoot: (ray: Ray) -> (boolean, string?),
}

--- Seconds until the next try after one that was refused.
local AGAIN = 0.3

return function(scope: Scope.Scope, options: Options)
	local aim = Aim(scope)
	local readyAt = 0

	local function shoot()
		local ray = aim()
		if not ray or os.clock() < readyAt then
			return
		end
		readyAt = os.clock() + options.Cooldown
		local isDone, message = options.Shoot(ray)
		if not isDone then
			readyAt = os.clock() + AGAIN
		end
		if message and not scope:IsDestroyed() then
			Toasts.Show({ Kind = "warning", Text = message }, nil, { Key = "tool" })
		end
	end

	Follow(scope, options.Marker, function(held, tool)
		held:Connect(tool.Activated, function()
			-- The touch behind it may only be told right after.
			task.defer(shoot)
		end)
	end)
end
