--!strict
--[[
	What the experience's own scripts move a character with: the forces and velocities that they put on it.

	Only scripts on the server can do that, since what a device makes stays there. So it explains how someone moved,
	but no more than it can do itself: a push of 50 studs/s doesn't explain 300, and something that only hangs on a
	character, such as a balloon, explains nothing.
]]

local Workspace = game:GetService("Workspace")

--- Seconds for which a push still explains movement after it ended. It has to arrive, and nobody stops at once.
local MEMORY = 3
--- A push explains so many times its own speed.
local SLACK = 1.2
--- Share of a character's weight that a force needs to matter.
local WEAK = 0.1
--- Share of gravity that a force has to take away before nobody comes down any more.
local WEIGHTLESS = 0.95
--- Studs per second squared of a force to the side that makes any speed possible.
local PULL = 5

--- What can move somebody, and whether that is a constraint. The others act on the part that they are in.
local CLASSES: { [string]: boolean } = {
	LinearVelocity = true,
	AlignPosition = true,
	VectorForce = true,
	BodyVelocity = false,
	BodyPosition = false,
	BodyForce = false,
}

export type Track = {
	Root: BasePart,
	--- Each with its class.
	Movers: { [Instance]: string },
	--- The fastest that something pushed lately, whether it went up, and until when that counts.
	Speed: number,
	IsUp: boolean,
	Until: number,
	Connections: { RBXScriptConnection },
}

--- What it explains: a speed, staying in the air, and how much of gravity it takes away, in studs per second squared.
export type Reading = { Speed: number, FreeAir: boolean, Lift: number }

local Movers = {}

local NONE: Reading = table.freeze({ Speed = 0, FreeAir = false, Lift = 0 }) :: any

--- The part that a mover acts on, or nil. For a constraint that is the one of its first attachment.
local function getPart(mover: any, class: string): BasePart?
	local holder = mover.Parent
	if CLASSES[class] then
		local attachment = mover.Attachment0
		holder = attachment and attachment.Parent
	end
	return if holder and holder:IsA("BasePart") then holder else nil
end

--- What one mover does now: the speed that it aims for, whether that goes up, and the force of it.
local function measure(mover: any, class: string, weight: number): (number, boolean, Vector3?)
	local least = WEAK * weight
	if CLASSES[class] and not mover.Enabled then
		return 0, false, nil
	elseif class == "LinearVelocity" then
		if mover.ForceLimitsEnabled and mover.MaxForce < least then
			return 0, false, nil
		elseif mover.VelocityConstraintMode == Enum.VelocityConstraintMode.Vector then
			local velocity = mover.VectorVelocity
			-- Relative to something that turns, any direction may be up.
			local isWorld = mover.RelativeTo == Enum.ActuatorRelativeTo.World
			return velocity.Magnitude, if isWorld then velocity.Y >= 0 else true, nil
		elseif mover.VelocityConstraintMode == Enum.VelocityConstraintMode.Line then
			return math.abs(mover.LineVelocity), true, nil
		end
		return mover.PlaneVelocity.Magnitude, true, nil
	elseif class == "BodyVelocity" then
		local velocity, force = mover.Velocity, mover.MaxForce
		local x = if force.X >= least then velocity.X else 0
		local y = if force.Y >= least then velocity.Y else 0
		local z = if force.Z >= least then velocity.Z else 0
		return Vector3.new(x, y, z).Magnitude, force.Y >= least and y >= 0, nil
	elseif class == "AlignPosition" then
		if mover.MaxForce < least and not mover.RigidityEnabled then
			return 0, false, nil
		end
		return mover.MaxVelocity, true, nil
	elseif class == "BodyPosition" then
		local force = mover.MaxForce
		return if force.Magnitude < least then 0 else math.huge, force.Y >= least, nil
	end
	-- Forces add up, so these are left to the caller.
	return 0, false, mover.Force
end

--- Takes note of what is pushing now, out of these movers. Returns the force of all of them, and the mass that it moves.
local function note(
	track: Track,
	now: number,
	gravity: number,
	movers: { [Instance]: string }
): (Vector3, number)
	local root = track.Root
	local mass = math.max(root.AssemblyMass, 0.001)
	local weight = mass * gravity
	local assembly = root.AssemblyRootPart
	local force = Vector3.zero
	for mover, class in movers do
		local part = getPart(mover, class)
		-- Something that only hangs on the character moves itself.
		if not part or part.AssemblyRootPart ~= assembly then
			continue
		end
		local speed, isUp, push = measure(mover, class, weight)
		if push then
			force += push
		elseif speed > 0 then
			if now > track.Until then
				track.Speed, track.IsUp = 0, false
			end
			track.Speed = math.max(track.Speed, speed * SLACK)
			track.IsUp = track.IsUp or isUp
			track.Until = now + MEMORY
		end
	end
	return force, mass
end

--- Starts watching a character for what pushes it.
function Movers.new(character: Model, root: BasePart): Track
	local track: Track = {
		Root = root,
		Movers = {},
		Speed = 0,
		IsUp = false,
		Until = -math.huge,
		Connections = {},
	}
	local function add(instance: Instance)
		local class = instance.ClassName
		if CLASSES[class] ~= nil then
			track.Movers[instance] = class
		end
	end
	for _, instance in character:GetDescendants() do
		add(instance)
	end
	table.insert(track.Connections, character.DescendantAdded:Connect(add))
	table.insert(
		track.Connections,
		character.DescendantRemoving:Connect(function(instance)
			local class = track.Movers[instance]
			if class then
				-- A short one can come and go between two samples. Not when the whole character is going away.
				if track.Root:IsDescendantOf(Workspace) then
					note(track, os.clock(), Workspace.Gravity, { [instance] = class })
				end
				track.Movers[instance] = nil
			end
		end)
	)
	return track
end

--- What pushes, or pushed a moment ago, explains now. Don't change what it returns.
function Movers.Read(track: Track, now: number, gravity: number): Reading
	if not next(track.Movers) and now > track.Until then
		return NONE
	end
	local force, mass = note(track, now, gravity, track.Movers)
	local pull = Vector3.new(force.X, 0, force.Z).Magnitude / mass
	local lift = math.max(0, force.Y / mass)
	local isPushed = now <= track.Until
	return {
		Speed = if pull > PULL then math.huge elseif isPushed then track.Speed else 0,
		FreeAir = (isPushed and track.IsUp) or lift >= WEIGHTLESS * gravity,
		Lift = math.min(lift, gravity),
	}
end

function Movers.Stop(track: Track)
	for _, connection in track.Connections do
		connection:Disconnect()
	end
	table.clear(track.Movers)
end

return Movers
