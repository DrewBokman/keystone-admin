--!strict
--[[
	What moves and turns this player's character in the flood, and how it gets everything back. Swim decides where to.

		local carry = Carry(scope, own)
		carry.Move(velocity)          -- wherever the water takes them, also up and down
		carry.Push(velocity)          -- the same, but they walk, jump and fall by themselves
		carry.Turn(rotation)          -- turns the whole body, with nil the humanoid does that
		carry.Take(state)             -- from now on the humanoid only does what it is told
		carry.Leave()                 -- everything is as it was

	Only constraints and states that Roblox has are used. Joints are left alone, so it is the same for every kind of avatar and
	nothing can come apart. Other people see all of it, since a character is where its own device says.
]]

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local LocalCharacter = require(Client.LocalCharacter)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Carry = {
	Move: (velocity: Vector3) -> (),
	Push: (velocity: Vector3) -> (),
	Rest: () -> (),
	Turn: (rotation: CFrame?) -> (),
	Take: (state: Enum.HumanoidStateType) -> (),
	Release: (into: Enum.HumanoidStateType?) -> (),
	Leave: () -> (),
	--- Lets arms and legs flail, so much faster than somebody who falls. With nil they don't.
	Flail: (speed: number?) -> (),
	IsTaken: () -> boolean,
	--- Whether the humanoid may still jump by itself while the water has it. On touch screens it has to, since Roblox takes the
	--- button away as soon as jumping is switched off, and nobody could swim up without it.
	CanJump: () -> boolean,
	--- Whether we have told the humanoid to be in that state.
	IsTold: (state: Enum.HumanoidStateType) -> boolean,
	IsMoving: () -> boolean,
	--- Whether a joint is one of ours.
	IsOurs: (joint: Instance) -> boolean,
}

local State = Enum.HumanoidStateType
--- States that a humanoid would change to by itself in the middle of the water, because it finds no ground.
local LAND = {
	State.FallingDown,
	State.Freefall,
	State.GettingUp,
	State.Landed,
	State.Running,
	State.RunningNoPhysics,
	State.StrafingNoPhysics,
}
--- Studs per second squared with which the water moves somebody, and with which it pushes whoever walks.
local STRENGTH = 900
--- How hard and how quickly it turns them.
local TORQUE, TURNS = 4000, 22
--- Seconds in which the arms and legs begin and stop to flail.
local FADE = 0.2

--- How somebody falls: what the script that Roblox gives every avatar would play, which can be from a pack that they wear.
--- Nil in games that animate characters in another way. There the body is only turned.
local function findFall(own: LocalCharacter.Parts): Animation?
	local script = own.Character:FindFirstChild("Animate")
	local folder = script and script:FindFirstChild("fall")
	return folder and folder:FindFirstChildWhichIsA("Animation")
end

return function(scope: Scope.Scope, own: LocalCharacter.Parts): Carry
	local humanoid, root = own.Humanoid, own.Root
	local attachment: Attachment = New(scope, "Attachment", { Name = "KeystoneSwim", Parent = root })
	local mover: LinearVelocity = New(scope, "LinearVelocity", {
		Name = "KeystoneSwim",
		Attachment0 = attachment,
		RelativeTo = Enum.ActuatorRelativeTo.World,
		VelocityConstraintMode = Enum.VelocityConstraintMode.Vector,
		ForceLimitMode = Enum.ForceLimitMode.PerAxis,
		MaxAxesForce = Vector3.zero,
		Enabled = false,
		Parent = attachment,
	})
	local turner: AlignOrientation = New(scope, "AlignOrientation", {
		Name = "KeystoneSwim",
		Mode = Enum.OrientationAlignmentMode.OneAttachment,
		Attachment0 = attachment,
		Responsiveness = TURNS,
		MaxTorque = 0,
		Enabled = false,
		Parent = attachment,
	})
	--- Whether there may be a button for jumping, which has to stay there.
	local hasButton = UserInputService.TouchEnabled
	--- What was allowed before, while the water has them.
	local before: { [Enum.HumanoidStateType]: boolean }? = nil
	--- The state that we have told it.
	local told: Enum.HumanoidStateType? = nil
	local flails: AnimationTrack? = nil

	local function flail(speed: number?)
		local track = flails
		if not speed then
			flails = nil
			if track then
				track:Stop(FADE)
				track:Destroy()
			end
			return
		end
		if not track then
			local animator, animation = humanoid:FindFirstChildOfClass("Animator"), findFall(own)
			if not animator or not animation then
				return
			end
			-- Something else may be wrong with it, and then they don't flail.
			local ok, made = pcall(animator.LoadAnimation, animator, animation)
			if not ok then
				return
			end
			made.Priority = Enum.AnimationPriority.Action
			made.Looped = true
			made:Play(FADE)
			flails, track = made, made
		end
		(track :: AnimationTrack):AdjustSpeed(speed)
	end

	local function turn(rotation: CFrame?)
		turner.Enabled = rotation ~= nil
		if rotation then
			turner.MaxTorque = root.AssemblyMass * TORQUE
			turner.CFrame = rotation
		end
	end

	local function release(into: Enum.HumanoidStateType?)
		local known, state = before, told
		before, told = nil, nil
		if not known then
			return
		end
		for name, isEnabled in known do
			humanoid:SetStateEnabled(name, isEnabled)
		end
		-- Unless somebody else has told it something since.
		if humanoid.Health > 0 and humanoid:GetState() == state then
			local wanted = into or State.Freefall
			humanoid:ChangeState(if humanoid:GetStateEnabled(wanted) then wanted else State.Running)
		end
	end

	local carry: Carry = {
		Move = function(velocity: Vector3)
			local force = root.AssemblyMass * (STRENGTH + Workspace.Gravity)
			mover.MaxAxesForce = Vector3.one * force
			mover.VectorVelocity = velocity
			mover.Enabled = true
		end,
		Push = function(velocity: Vector3)
			local force = root.AssemblyMass * STRENGTH
			mover.MaxAxesForce = Vector3.new(force, 0, force)
			mover.VectorVelocity = velocity * Vector3.new(1, 0, 1)
			mover.Enabled = true
		end,
		Rest = function()
			mover.Enabled = false
		end,
		Turn = turn,
		Take = function(state: Enum.HumanoidStateType)
			if not before then
				local known: { [Enum.HumanoidStateType]: boolean } = {}
				for _, name in LAND do
					known[name] = humanoid:GetStateEnabled(name)
					humanoid:SetStateEnabled(name, false)
				end
				if not hasButton then
					known[State.Jumping] = humanoid:GetStateEnabled(State.Jumping)
					humanoid:SetStateEnabled(State.Jumping, false)
				end
				before = known
			end
			told = state
			if humanoid:GetState() ~= state then
				humanoid:ChangeState(state)
			end
		end,
		Release = release,
		Leave = function()
			mover.Enabled = false
			turn(nil)
			flail(nil)
			release()
		end,
		Flail = flail,
		IsTaken = function()
			return before ~= nil
		end,
		CanJump = function()
			return hasButton
		end,
		IsTold = function(state: Enum.HumanoidStateType)
			return told == state
		end,
		IsMoving = function()
			return mover.Enabled
		end,
		IsOurs = function(joint: Instance)
			return joint == mover or joint == turner
		end,
	}
	scope:Add(carry.Leave)
	return carry
end
