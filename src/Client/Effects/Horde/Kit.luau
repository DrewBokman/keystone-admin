--!strict
--- What the bodies of all levels have in common.

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Wire = require(Client.Parent.Shared.HordeWire)

--- Something that can be drawn for a bot. It is used again for others with the same look.
export type Body = {
	--- Which of the levels it is for, see Levels.
	Level: number,
	--- What it looks like, or nil for the gray one of somebody whose look isn't there yet.
	Look: Wire.Look?,
	Instance: Instance,
	--- What is moved. All else hangs on it by joints.
	Root: BasePart,
	--- Where it waits while nobody needs it. Moving it there is cheaper than taking it out of the world.
	Away: CFrame,
	--- When it was made. Roblox puts clothes on a body in the moments after that.
	MadeAt: number,
	--- When it was last changed.
	ShownAt: number,
	--- When it was last noted to be moved, and where in the list of what is.
	Flush: number,
	Place: number,
	--- Whether it does nothing that a script has to change, as long as its bot stands still.
	IsAtRest: boolean,
	--- Whether another one took over from it, and it only stays until that one is sure to be seen.
	IsLeaving: boolean,
	--- Whether an Animator moves it, see Full. All others are a Puppet.
	IsAnimated: boolean,
	--- What only its own module knows.
	Own: any,
}

--- How high the bodies wait, how many studs apart, and how many in a row.
local AWAY, APART, ROW = 1e5, 16, 64

local Kit = {}

local made = 0

--- A place for a body where nobody sees it.
function Kit.Away(): CFrame
	made += 1
	return CFrame.new(made % ROW * APART, AWAY, made // ROW % ROW * APART)
end

--- Makes a part that nothing can feel or find.
function Kit.Quiet(part: BasePart)
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
end

--- A plain part.
function Kit.Part(name: string, size: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CastShadow = false
	part.Massless = true
	Kit.Quiet(part)
	return part
end

--- A humanoid only for what it draws, such as clothes and animations. It never moves anything or shows a name.
function Kit.Calm(humanoid: Humanoid)
	humanoid.EvaluateStateMachine = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
end

--- What everything of a bot is called.
function Kit.Name(): string
	return Disguise.Get("KeystoneBot")
end

return Kit
