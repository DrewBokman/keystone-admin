--!strict
--- How this device shows capes: what its player picked with the capes command, or what suits it.

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)

local CapeStyle = {}

local scope = Scope.new()

--- Whether the player picked it. Otherwise it follows their graphics quality.
CapeStyle.IsChosen = State.computed(scope, { Session.Catalog }, function(catalog): boolean
	return catalog.Interface.CapeStyle ~= nil
end)

--- "smooth" or "simple".
CapeStyle.Current = State.computed(
	scope,
	{ Session.Catalog, Device.LowQuality },
	function(catalog, isLow): string
		return catalog.Interface.CapeStyle or if isLow then "simple" else "smooth"
	end
)

return CapeStyle
