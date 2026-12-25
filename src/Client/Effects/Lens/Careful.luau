--!strict
--[[
	Starts an effect that takes over much of a device, and puts everything back at once if starting it fails halfway.

		return Careful(function(scope, params)
			...
			return receive      -- optional
		end)
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)

type Receive = (data: any) -> ()
type Params = { [string]: any }

return function(
	build: (scope: Scope.Scope, params: Params) -> Receive?
): (params: Params) -> (() -> (), Receive?)
	return function(params)
		local scope = Scope.new()
		local function stop()
			scope:Destroy()
		end
		local ok, result = pcall(build, scope, params)
		if not ok then
			stop()
			error(result, 0)
		end
		return stop, result
	end
end
