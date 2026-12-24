--!strict
--[[
	Where somebody aims with a tool. Their device sends a ray, from their camera through what they point at, and everything
	else is decided here: whether that can be, what it hits, and whom. Rays go through the dancing copies of people, so
	Copies.Find and FindBody say whether one is in the way.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Effects = require(Server.Effects)

--- A ray whose direction is one stud long.
export type Aim = { Origin: Vector3, Direction: Vector3 }

--- Parts more transparent than this can't be seen. So many of them are passed through.
local UNSEEN, PASSED = 0.9, 12
--- Positions beyond this can't be meant.
local FARTHEST = 1e6

local Aim = {}

--- A vector from a device, if it is one that can be used.
local function readVector(value: unknown): Vector3?
	if typeof(value) ~= "Vector3" then
		return nil
	end
	-- Which isn't true for what isn't a number either.
	return if value.Magnitude < FARTHEST then value else nil
end

--- The ray in a request, or nil when there is none that can be used.
function Aim.Read(payload: unknown): Aim?
	if type(payload) ~= "table" then
		return nil
	end
	local origin, direction = readVector((payload :: any).Origin), readVector((payload :: any).Direction)
	if not origin or not direction or direction.Magnitude < 1e-3 then
		return nil
	end
	return { Origin = origin, Direction = direction.Unit }
end

--- Whether a part can be seen.
function Aim.IsSeen(part: BasePart): boolean
	return part.Transparency < UNSEEN
end

--- For rays that pass through somebody.
function Aim.ParamsWithout(character: Instance): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	return params
end

--- The first thing on a way that can be seen, or that isSolid says yes to if it is given.
function Aim.Cast(
	from: Vector3,
	way: Vector3,
	params: RaycastParams,
	isSolid: ((part: BasePart) -> boolean)?
): RaycastResult?
	local stop, along = from + way, way.Unit
	for _ = 1, PASSED do
		local hit = Workspace:Raycast(from, stop - from, params)
		if not hit or hit.Instance:IsA("Terrain") then
			return hit
		end
		local part = hit.Instance :: BasePart
		if if isSolid then isSolid(part) else Aim.IsSeen(part) then
			return hit
		end
		from = hit.Position + along * 0.05
		if (stop - from):Dot(along) <= 0 then
			return nil
		end
	end
	return nil
end

--- Whether a part belongs to somebody, also to an NPC.
function Aim.IsBody(part: Instance): boolean
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return true
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return false
end

--- The player whose character a part is in, with what they wear and hold.
function Aim.PlayerOf(part: Instance): Player?
	for _, player in Players:GetPlayers() do
		if player.Character and part:IsDescendantOf(player.Character) then
			return player
		end
	end
	return nil
end

--- How far along a way of so many studs somebody's middle is, and how far next to it.
local function measure(from: Vector3, direction: Vector3, position: Vector3): (number, number)
	local along = (position - from):Dot(direction)
	return along, (from + direction * along - position).Magnitude
end

--- Whoever is closest to a way of so many studs, within some studs next to it, so that nobody has to be hit exactly.
--- Not whoever can't be seen, which would show where they are. Returns how far along they are as well.
function Aim.FindPerson(
	holder: Player,
	from: Vector3,
	direction: Vector3,
	length: number,
	reach: number
): (Player?, number)
	local found: Player? = nil
	local first = length
	for _, player in Players:GetPlayers() do
		local parts = if player ~= holder then Characters.Get(player) else nil
		if parts and not Effects.Has(player, "Invisible") then
			local along, aside = measure(from, direction, parts.Root.Position)
			-- Written so that somebody who is nowhere isn't found.
			if along > 0 and along <= first and aside <= reach then
				found, first = player, along
			end
		end
	end
	return found, first
end

--- Like FindPerson, also for the dancing copies of people: a player, a copy or neither.
function Aim.FindBody(
	holder: Player,
	from: Vector3,
	direction: Vector3,
	length: number,
	reach: number
): (Player?, Copies.Copy?, number)
	local who, along = Aim.FindPerson(holder, from, direction, length, reach)
	local copy, nearer = Copies.Find(from, direction, along, reach)
	return if copy then nil else who, copy, nearer
end

--- The part of a ray that is ahead of somebody, since their camera can be behind them: where it begins.
function Aim.StartOf(aim: Aim, root: BasePart): Vector3
	return aim.Origin + aim.Direction * math.max((root.Position - aim.Origin):Dot(aim.Direction), 0)
end

return Aim
