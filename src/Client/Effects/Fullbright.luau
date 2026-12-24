--!strict
--[[
	Lights up the world on this device only.

	The server and the experience can still change lighting meanwhile. Those changes are
	remembered and shown once the effect stops.
]]

local Lighting = game:GetService("Lighting")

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
	local releases: { () -> () } = {}

	--- Holds a property at a value until released.
	local function hold(instance: Instance, property: string, value: any)
		local target = instance :: any
		local real = target[property]
		local connection = instance:GetPropertyChangedSignal(property):Connect(function()
			if target[property] ~= value then
				real = target[property]
				target[property] = value
			end
		end)
		target[property] = value
		table.insert(releases, function()
			connection:Disconnect()
			target[property] = real
		end)
	end

	--- Commands about fog take an atmosphere out and put it back. It is held through that, and what it
	--- shows then isn't its real density.
	local held: { [Instance]: boolean } = {}
	local function holdAtmosphere(instance: Instance)
		if instance:IsA("Atmosphere") and not held[instance] then
			held[instance] = true
			hold(instance, "Density", 0)
		end
	end

	for property, value in BRIGHT do
		hold(Lighting, property, value)
	end
	for _, child in Lighting:GetChildren() do
		holdAtmosphere(child)
	end
	local added = Lighting.ChildAdded:Connect(holdAtmosphere)

	return function()
		added:Disconnect()
		for _, release in releases do
			release()
		end
	end
end
