--!strict
--[[
	Who has the middle of the upper edge of the screen, so that two of them never lie on top of each other there: the bar of a game keeps its
	place, and the banner of a battle goes below it.

		Top.Take(scope, pixels)     -- a state: how many pixels from the upper edge are in use, or 0
		Top.Taken                   -- the most that anybody has, for whoever goes below them
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

local Top = {
	Taken = State.value(0),
}

local claims: { [State.State<number>]: number } = {}

local function update()
	local most = 0
	for _, pixels in claims do
		most = math.max(most, pixels)
	end
	Top.Taken:set(most)
end

--- Takes so many pixels for as long as the scope lives.
function Top.Take(scope: Scope.Scope, pixels: State.State<number>)
	scope:Add(pixels:observe(function(value)
		claims[pixels] = value
		update()
	end))
	scope:Add(function()
		claims[pixels] = nil
		update()
	end)
end

return Top
