--!strict
--[[
	Lights up the world on this device only.

	The server and the experience can still change lighting meanwhile. Those changes are
	remembered and shown once the effect stops.
]]

local Lighting = game:GetService("Lighting")

local Client = script.Parent.Parent
local Keep = require(script.Parent.Lens.Keep)
local Scope = require(Client.Core.Scope)

local WHITE = Color3.new(1, 1, 1)

local BRIGHT: { [string]: any } = {
	Ambient = WHITE,
	OutdoorAmbient = WHITE,
	Brightness = 2,
	ExposureCompensation = 0,
	GlobalShadows = false,
	FogEnd = 1000000,
}

return function(_params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local keep = Keep.new(scope)

	--- Commands about fog take an atmosphere out and put it back. It is held through that, and what it
	--- shows then isn't its real density.
	local function holdAtmosphere(instance: Instance)
		if instance:IsA("Atmosphere") then
			keep.Hold(instance, "Density", 0)
		end
	end

	for property, value in BRIGHT do
		keep.Hold(Lighting, property, value)
	end
	for _, child in Lighting:GetChildren() do
		holdAtmosphere(child)
	end
	scope:Connect(Lighting.ChildAdded, holdAtmosphere)

	return function()
		scope:Destroy()
	end
end
