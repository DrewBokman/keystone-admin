--!strict
--[[
	The wind that moves people, for whatever makes one: the tornado and the sandstorm.

	Somebody in the wind has a constraint in their root part, which their own device follows, since that simulates the
	character. The server only says how strong the wind is, in an attribute, and the device adds what they walk, see
	Client/Effects/Disaster/Drag. Each kind of wind is an effect of its own, which says what it allows, so an anti-cheat
	knows it.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Readings = require(script.Parent.Readings)

type Parts = Characters.Parts

export type Kind = {
	Effect: string,
	--- What holds the constraint, in the root part.
	Name: string,
	--- What this wind allows somebody with such a WalkSpeed.
	Allows: (walkSpeed: number) -> Effects.Allows,
}

local Gust = {}

--- What is left of someone's walking speed in the wind.
Gust.WALKING = 0.9
--- How hard people are pushed, in studs per second squared and per unit of mass.
Gust.FORCE = 900

--- The attribute that says where to the wind blows, and how fast.
local PULL = "Pull"
--- Changes of the wind that nobody feels, in studs per second. Each one that is set goes to every device.
local PULL_STEP = 0.5
--- Studs above someone in which a roof counts.
local ROOF = 12
--- Studs in which walls are looked for at least, and how far apart two rays are. One of them alone can hit a lamp post.
local WALL_REACH = 16
local WALL_WIDTH = 1.5

function Gust.Find(parts: Parts, name: string): LinearVelocity?
	local attachment = parts.Root:FindFirstChild(name)
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end

--- Pushes a character with a constraint until the cleanup that is returned is called. Its velocity comes later.
function Gust.Attach(parts: Parts, name: string): (Attachment, LinearVelocity, () -> ())
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	local pusher = Instance.new("LinearVelocity")
	pusher.Enabled = false
	pusher.RelativeTo = Enum.ActuatorRelativeTo.World
	pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	pusher.ForceLimitsEnabled = true
	pusher.Attachment0 = attachment
	pusher.Parent = attachment
	attachment.Parent = parts.Root
	return attachment, pusher, function()
		attachment:Destroy()
	end
end

--- Sets the wind that someone feels. It starts the effect if they don't have it.
function Gust.Blow(player: Player, parts: Parts, kind: Kind, pull: Vector3)
	local walkSpeed = parts.Humanoid.WalkSpeed
	if not Effects.Has(player, kind.Effect) then
		Effects.StartOnBoth(player, kind.Effect, function(body)
			local _, pusher, cleanup = Gust.Attach(body, kind.Name)
			pusher.ForceLimitMode = Enum.ForceLimitMode.PerAxis
			return cleanup
		end, {}, kind.Allows(walkSpeed))
	end
	local pusher = Gust.Find(parts, kind.Name)
	if not pusher then
		return
	end
	local attachment = pusher.Parent :: Attachment
	-- Coils and commands change how fast someone walks.
	if attachment:GetAttribute("WalkSpeed") ~= walkSpeed then
		attachment:SetAttribute("WalkSpeed", walkSpeed)
		Effects.SetAllows(player, kind.Effect, kind.Allows(walkSpeed))
	end
	-- Only over the ground, so they can jump and fall.
	local most = parts.Root.AssemblyMass * Gust.FORCE
	pusher.MaxAxesForce = Vector3.new(most, 0, most)
	local last = attachment:GetAttribute(PULL)
	if typeof(last) ~= "Vector3" then
		pusher.VectorVelocity = pull
	elseif (last - pull).Magnitude < PULL_STEP then
		return
	end
	-- From here on their own device sets the velocity, and adds what they walk, which it knows at once.
	attachment:SetAttribute(PULL, pull)
	pusher.Enabled = true
end

--- Whether someone has a wall between them and where the wind comes from, and whether there is a roof over them.
function Gust.Shelter(root: Vector3, windward: Vector3, distance: number): (boolean, boolean)
	local params = Readings.SolidParams()
	local ray = windward * math.max(distance, WALL_REACH)
	local aside = Vector3.new(windward.Z, 0, -windward.X) * WALL_WIDTH
	local hasWall = Workspace:Raycast(root + aside, ray, params) ~= nil
		and Workspace:Raycast(root - aside, ray, params) ~= nil
	return hasWall, Workspace:Raycast(root, Vector3.new(0, ROOF, 0), params) ~= nil
end

return Gust
