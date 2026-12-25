--!strict
--[[
	Lets everything that a show has in the world fade at once when somebody stops it, whatever goes on in it meanwhile.
	Particles, bands, lights and parts get clearer together, so nothing disappears from one frame to the next.

	What the show still changes by itself is taken over as the new value and faded as well.
]]

--- What is known of a value: what we set, and what it would be without us.
type Known = { Own: any, Real: any }

--- Which property fades of what.
local FADED = {
	{ Class = "ParticleEmitter", Property = "Transparency" },
	{ Class = "Trail", Property = "Transparency" },
	{ Class = "Beam", Property = "Transparency" },
	{ Class = "Light", Property = "Brightness" },
	{ Class = "Decal", Property = "Transparency" },
	{ Class = "BasePart", Property = "Transparency" },
}

local function clearer(real: any, left: number): any
	if typeof(real) == "NumberSequence" then
		local keys: { NumberSequenceKeypoint } = {}
		for index, key in real.Keypoints do
			keys[index] =
				NumberSequenceKeypoint.new(key.Time, 1 - (1 - key.Value) * left, key.Envelope * left)
		end
		return NumberSequence.new(keys)
	end
	return 1 - (1 - real) * left
end

--- Returns what shows only a part of everything below something, from 1, which is all of it, to 0.
return function(root: Instance): (left: number) -> ()
	local known: { [Instance]: Known } = {}
	return function(left)
		for _, instance in root:GetDescendants() do
			for _, faded in FADED do
				if not instance:IsA(faded.Class) then
					continue
				end
				local target = instance :: any
				local now = target[faded.Property]
				local own = known[instance]
				if not own then
					own = { Own = nil, Real = now }
					known[instance] = own
				elseif now ~= own.Own then
					own.Real = now
				end
				target[faded.Property] = if faded.Class == "Light"
					then own.Real * left
					else clearer(own.Real, left)
				own.Own = target[faded.Property]
				break
			end
		end
	end
end
