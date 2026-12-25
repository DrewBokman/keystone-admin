--!strict
--[[
	Shows staff the course for races that they are setting: every checkpoint with its number, for a while after each change.

	Params: Points, the start line first. The server sends all of them again when one is added or taken away.
]]

local Client = script.Parent.Parent
local Gates = require(script.Parent.Game.Gates)
local Scope = require(Client.Core.Scope)

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local own = scope:Child()
	local function show(points: { Vector3 })
		own:Destroy()
		own = scope:Child()
		local wanted: { [number]: string } = {}
		for index in points do
			wanted[index] = "plain"
		end
		Gates.new(own, points, false).Show(wanted)
	end
	show(params.Points)
	return function()
		scope:Destroy()
	end, function(data)
		show(data)
	end
end
