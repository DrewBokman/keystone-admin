--!strict
--[[
	Finds out where a bolt ends. Like a real one it prefers what is tall: of several places close together it takes the
	highest. It stays far away from people, those of the game too, and goes through what can't be seen. Without
	anything below it never gets to the ground and goes out in the air.

	Towers and mountains can be higher than the clouds, so it looks from far above. What floats up there on its own, such
	as a lobby in the sky, isn't what the storm is over, and is passed.

	Every device looks for itself, which spares a message for each flash. All find the same, except where
	the map isn't there yet for one of them.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Target = {}

export type Target = {
	Position: Vector3,
	--- Which way the surface faces, and what it belongs to. Nil if there is none.
	Normal: Vector3?,
	Instance: Instance?,
}

--- Studs that it stays away from every character, to the side.
Target.SAFE = 60
--- Studs above and below the middle of the storm between which something to strike is looked for.
local UP, DOWN = 1500, 400
--- Studs of air above the clouds, at most, below something that belongs to a building: a floor of it.
local FLOOR = 40
--- Parts more transparent than this can't be seen. So many of them are passed through.
local UNSEEN, PASSED = 0.9, 8
--- Around a place that much is looked at, in rings of so many studs.
local RINGS = { { Radius = 9, Count = 5 }, { Radius = 21, Count = 7 } }
--- If someone is near: other places, in a spiral of so many studs.
local TRIES, SPIRAL = 24, 34
--- Parts around a place in which somebody is looked for, at most.
local LOOKED_AT = 1500
local GOLDEN = math.pi * (3 - math.sqrt(5))

local function isPart(instance: Instance): boolean
	return instance:IsA("BasePart") and not instance:IsA("Terrain")
end

--- The first thing below a place that can be seen.
local function look(from: Vector3, bottom: number, params: RaycastParams): RaycastResult?
	for _ = 1, PASSED do
		if from.Y <= bottom then
			return nil
		end
		local hit = Workspace:Raycast(from, Vector3.new(0, bottom - from.Y, 0), params)
		if not hit or not isPart(hit.Instance) or (hit.Instance :: BasePart).Transparency < UNSEEN then
			return hit
		end
		from = hit.Position - Vector3.new(0, 0.05, 0)
	end
	return nil
end

--- The highest thing at a place that is on the ground, even if it is higher than the clouds.
local function lookFromAbove(
	x: number,
	z: number,
	top: number,
	middle: number,
	params: RaycastParams
): RaycastResult?
	local bottom = middle - DOWN
	local hit = look(Vector3.new(x, middle + UP, z), bottom, params)
	if not hit or hit.Position.Y <= top then
		return hit
	end
	-- From inside a solid tower nothing is found on the way up, and in a room its ceiling.
	local from = Vector3.new(x, top, z)
	local above = Workspace:Raycast(from, Vector3.yAxis * (hit.Position.Y - top - 0.1), params)
	return if above and above.Distance > FLOOR then look(from, bottom, params) else hit
end

--- Whether something belongs to somebody, such as an NPC, or to what that wears. Known has what was found out about
--- containers before.
local function isSomeone(instance: Instance, known: { [Instance]: boolean }): boolean
	local container = instance.Parent
	if not container or container == Workspace then
		return false
	end
	local answer = known[container]
	if answer == nil then
		answer = (container:IsA("Model") and container:FindFirstChildOfClass("Humanoid") ~= nil)
			or isSomeone(container, known)
		known[container] = answer
	end
	return answer
end

--- Whether there is somebody around a place who isn't a player.
local function isBeside(place: Vector3, known: { [Instance]: boolean }): boolean
	local params = OverlapParams.new()
	params.MaxParts = LOOKED_AT
	for _, part in Workspace:GetPartBoundsInRadius(place, Target.SAFE, params) do
		if isSomeone(part, known) then
			return true
		end
	end
	return false
end

--- Whether the characters of all players are far enough away.
function Target.isSafe(place: Vector3): boolean
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and character.Parent then
			local away = (character:GetPivot().Position - place) * Vector3.new(1, 0, 1)
			if away.Magnitude < Target.SAFE then
				return false
			end
		end
	end
	return true
end

--- Where a bolt from the clouds above a place ends. Top is how high the clouds are for everyone. Returns nil if there
--- is somebody everywhere.
function Target.find(place: Vector3, top: number, isNear: boolean): Target?
	local characters: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters
	local known: { [Instance]: boolean } = {}

	for try = 0, if isNear then TRIES else 3 do
		local spot = place
			+ Vector3.new(math.cos(try * GOLDEN), 0, math.sin(try * GOLDEN)) * SPIRAL * math.sqrt(try)
		if not Target.isSafe(spot) then
			continue
		end
		local best = lookFromAbove(spot.X, spot.Z, top, place.Y, params)
		if isNear then
			for _, ring in RINGS do
				for index = 1, ring.Count do
					local angle = 2 * math.pi * index / ring.Count
					local from = Vector3.new(
						spot.X + math.cos(angle) * ring.Radius,
						place.Y,
						spot.Z + math.sin(angle) * ring.Radius
					)
					local hit = lookFromAbove(from.X, from.Z, top, place.Y, params)
					-- The first one wins unless another is clearly higher.
					if hit and (not best or hit.Position.Y > best.Position.Y + 1) and Target.isSafe(from) then
						best = hit
					end
				end
			end
		end
		if not best then
			return { Position = Vector3.new(spot.X, place.Y, spot.Z) }
		elseif not isSomeone(best.Instance, known) and not isBeside(best.Position, known) then
			return { Position = best.Position, Normal = best.Normal, Instance = best.Instance }
		end
	end
	return nil
end

return Target
