--!strict
--- How this device shows capes: what its player picked with the capes command, or what suits it.

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)

local CapeStyle = {}

--- "smooth" or "simple".
CapeStyle.Current = State.computed(
	Scope.new(),
	{ Session.Catalog, Device.LowQuality },
	function(catalog, isLow): string
		return catalog.Interface.CapeStyle or if isLow then "simple" else "smooth"
	end
)

return CapeStyle
