--!strict
--[[
	This player's character while a gadget moves it: a jetpack, a grapple hook or a hoverboard. Each works out where it goes, and
	this lets it go there and gives everything back.

		local body = Body(scope, own, "KeystoneRide")
		if not body.IsKept() then
			body.Move(velocity, rotation)      -- in every PreSimulation, while it has it
		end
		body.Rest()                            -- the humanoid walks and falls by itself again

	Only a constraint and a state that Roblox has are used, so walls and floors go on stopping them, everybody else sees it, and
	no kind of avatar comes apart. No state is switched off, since a flood does that and puts it back.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local EffectRunner = require("@Client/EffectRunner")
local Holders = require("@Shared/Surge/FloodHolders")
local LocalCharacter = require("@Client/LocalCharacter")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")

--- What is below somebody: studs from their feet to it, which way it faces, and whether it is water.
export type Ground = { Height: number, Normal: Vector3, IsWater: boolean }

export type Body = {
	--- Moves the character at a velocity, and turns it.
	Move: (velocity: Vector3, rotation: CFrame) -> (),
	--- Lets the humanoid have it again. Its speed stays what it is.
	Rest: () -> (),
	--- Whether this has it right now.
	IsTaken: () -> boolean,
	--- Whether something else holds or moves the player, so that no gadget may.
	IsKept: () -> boolean,
	--- What is within so many studs below their feet, or a place that far ahead of them.
	Ground: (reach: number, ahead: Vector3?, withWater: boolean?) -> Ground?,
	--- Studs from the middle of the body to its feet.
	Standing: () -> number,
}

local State = Enum.HumanoidStateType
--- Studs per second squared with which it is moved, and how hard and quickly it is turned.
local STRENGTH, TORQUE, TURNS = 2600, 6000, 28
--- What pushes somebody for a moment, which a gadget lets happen.
local PUSHES = { "Blast", "Gale", "Stagger", "Trip", "Dizzy" }
--- Seconds between two looks at who is in the way of a ray.
local REFRESHES = 1

return function(scope: Scope.Scope, own: LocalCharacter.Parts, name: string, except: { string }): Body
	local humanoid, root = own.Humanoid, own.Root
	local attachment: Attachment = New(scope, "Attachment", { Name = name, Parent = root })
	local mover: LinearVelocity = New(scope, "LinearVelocity", {
		Name = name,
		Attachment0 = attachment,
		RelativeTo = Enum.ActuatorRelativeTo.World,
		VelocityConstraintMode = Enum.VelocityConstraintMode.Vector,
		ForceLimitsEnabled = true,
		ForceLimitMode = Enum.ForceLimitMode.Magnitude,
		Enabled = false,
		Parent = attachment,
	})
	local turner: AlignOrientation = New(scope, "AlignOrientation", {
		Name = name,
		Mode = Enum.OrientationAlignmentMode.OneAttachment,
		Attachment0 = attachment,
		Responsiveness = TURNS,
		Enabled = false,
		Parent = attachment,
	})
	local isTaken = false
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local refreshedAt = -math.huge

	local function standing(): number
		local leg = own.Character:FindFirstChild("Left Leg")
		local isOld = humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart")
		return root.Size.Y / 2 + humanoid.HipHeight + (if isOld then (leg :: BasePart).Size.Y else 0)
	end

	local function rest()
		if not isTaken then
			return
		end
		isTaken = false
		mover.Enabled, turner.Enabled = false, false
		-- Unless somebody else has told it something since.
		if humanoid.Health > 0 and humanoid:GetState() == State.Physics then
			humanoid:ChangeState(State.Freefall)
		end
	end
	scope:Add(rest)

	local body: Body = {
		Move = function(velocity, rotation)
			local mass = root.AssemblyMass
			mover.MaxForce = mass * (STRENGTH + Workspace.Gravity)
			mover.VectorVelocity = velocity
			turner.MaxTorque = mass * TORQUE
			turner.CFrame = rotation
			if not isTaken then
				isTaken = true
				mover.Enabled, turner.Enabled = true, true
			end
			-- Walking and landing would each have another idea of how fast they are.
			if humanoid:GetState() ~= State.Physics then
				humanoid:ChangeState(State.Physics)
			end
		end,
		Rest = rest,
		IsTaken = function()
			return isTaken
		end,
		IsKept = function()
			if
				root.Anchored
				or humanoid.Health <= 0
				or humanoid.Sit
				or humanoid.SeatPart ~= nil
				or humanoid:GetState() == State.Climbing
			then
				return true
			end
			for _, effect in Holders.EFFECTS do
				if not table.find(except, effect) and EffectRunner.Has(effect) then
					return true
				end
			end
			for _, effect in PUSHES do
				if EffectRunner.Has(effect) then
					return true
				end
			end
			return false
		end,
		Ground = function(reach, ahead, withWater)
			local now = os.clock()
			if now - refreshedAt > REFRESHES then
				refreshedAt = now
				local characters: { Instance } = {}
				for _, player in Players:GetPlayers() do
					if player.Character then
						table.insert(characters, player.Character)
					end
				end
				params.FilterDescendantsInstances = characters
			end
			params.IgnoreWater = not withWater
			local foot = standing()
			local from = root.Position + (ahead or Vector3.zero)
			local hit = Workspace:Raycast(from, Vector3.new(0, -foot - reach, 0), params)
			return if hit
				then {
					Height = hit.Distance - foot,
					Normal = hit.Normal,
					IsWater = hit.Material == Enum.Material.Water,
				}
				else nil
		end,
		Standing = standing,
	}
	return body
end
