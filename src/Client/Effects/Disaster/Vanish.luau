--!strict
--[[
	Lets everything that a show has in the world fade at once when somebody stops it, whatever goes on in it meanwhile.
	Particles, bands, lights and parts get clearer together, so nothing disappears from one frame to the next.

	What the show still changes by itself is taken over as the new value and faded as well.
]]

type Faded = { Class: string, Property: string }
--- What is known of an instance: what fades of it, what we set that to, and what it would be without us.
type Known = { Faded: Faded, Own: any, Real: any }

--- Which property fades of what.
local FADED = {
	{ Class = "ParticleEmitter", Property = "Transparency" },
	{ Class = "Trail", Property = "Transparency" },
	{ Class = "Beam", Property = "Transparency" },
	{ Class = "Light", Property = "Brightness" },
	{ Class = "Decal", Property = "Transparency" },
	{ Class = "BasePart", Property = "Transparency" },
} :: { Faded }

local function find(instance: Instance): Faded?
	for _, faded in FADED do
		if instance:IsA(faded.Class) then
			return faded
		end
	end
	return nil
end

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
	--- Those that were looked at, of which some have nothing that could fade.
	local seen: { [Instance]: true } = {}
	return function(left)
		for _, instance in root:GetDescendants() do
			if not seen[instance] then
				seen[instance] = true
				local faded = find(instance)
				if faded then
					known[instance] =
						{ Faded = faded, Own = nil, Real = (instance :: any)[faded.Property] } :: Known
				end
			end
			local one = known[instance]
			if not one then
				continue
			end
			local target, property = instance :: any, one.Faded.Property
			local now = target[property]
			if one.Own ~= nil and now ~= one.Own then
				one.Real = now
			end
			target[property] = if one.Faded.Class == "Light" then one.Real * left else clearer(one.Real, left)
			one.Own = target[property]
		end
	end
end
