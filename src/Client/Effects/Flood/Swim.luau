--!strict
--[[
	What the flood does to this player's character. Roblox only knows swimming in water that is part of the terrain, so a
	constraint moves them, and this decides where to:

	  wades      Water at the legs slows them, running water pushes them along, and enough of it takes their feet away.
	  tumbles    The wave hits them: for a moment they are turned over and dragged under and can't do anything.
	  swims      Over the chest the water carries them. In the rush behind the wave they can only steer to the side a bit and
	             reach for something to hold on to, and it tires. In calm water they swim, dive, and jump out onto a roof.
	  lies       It has dropped them on the ground. They slide while it still pulls, and then get up.

	The water takes them around what stands in it, see Shared/FloodCourse, and what it does to a body is in Shared/FloodBody. The
	server knows the same rules, watches where they get to, and decides alone what it costs.

	It keeps its hands off whoever sits, flies, is frozen or held by something else, and leaves the humanoid as it was.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Body = require(Client.Parent.Shared.FloodBody)
local Breath = require(script.Parent.Breath)
local Carry = require(script.Parent.Carry)
local Course = require(Client.Parent.Shared.FloodCourse)
local EffectRunner = require(Client.EffectRunner)
local Holders = require(Client.Parent.Shared.FloodHolders)
local LocalCharacter = require(Client.LocalCharacter)
local MoveInput = require(Client.MoveInput)
local Reel = require(script.Parent.Reel)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)
local Tumble = require(Client.Parent.Shared.FloodTumble)

local smooth = Timeline.smooth
local State = Enum.HumanoidStateType
--- States in which somebody else decides what the humanoid does, unless we have told it that.
local OTHERS = {
	[State.Seated] = true,
	[State.Climbing] = true,
	[State.Dead] = true,
	[State.Physics] = true,
	[State.Ragdoll] = true,
	[State.PlatformStanding] = true,
}
local LEVEL = Vector3.new(1, 0, 1)
--- Studs of water over the middle of the body, if they stood, from which on they swim, and below which they stand again: when
--- it runs, and earlier when it is calm or they lie there. And over the middle of whoever floats.
local SWIMS, STANDS, STANDS_IN_CALM, FLOATS = 0.3, -1.1, -0.4, 0.9
--- Studs per second at which the body comes up by itself, at most, and at which it is dragged down and thrown up.
local RISES, DRAGGED, THROWN = 7, 24, 16
--- How far they have to look down or up, as the part of a stroke that goes there, before it doesn't stay at the surface.
local DIVES = 0.3
--- Studs that a jump gets out of the water, seconds that it takes at least and at most, and until the next one.
local LEAP, LEAPS_LEAST, LEAPS, AGAIN = 5.4, 0.1, 0.55, 0.9
--- The fastest that a jump can be, in studs per second, for experiences with a lot of gravity.
local LEAP_FASTEST = 90
--- What is left of the speed of a fall in the water, and the most studs per second.
local DIPS, DIPS_MOST = 0.35, 20
--- How quickly the water takes somebody along, per second, and how quickly while it tumbles them.
local GRIP, TUMBLE_GRIP = 3.2, 2.4
--- Studs per second of the water between which it takes the strokes away from somebody, and how much of them.
local EASY, WILD, TAKES = 7, 28, 0.75
--- How quickly swimming in that tires, and being out of it helps, per second, and how much of the strokes it costs.
local TIRES, RESTS, WEARY = 0.1, 0.07, 0.5
--- Studs from which they can hold on to something, what is left of the pull of the water then, and how much quicker it tires.
local HOLDS, HELD, HOLD_TIRES = 2.6, 0.2, 0.22
--- Studs that the middle of the body stays away from walls.
local ROOM = 1.3
--- Seconds between two looks whether something else holds them, for what isn't seen in every frame, and for new solid things.
local LOOKS, SENSES, REFRESHES = 0.25, 0.12, 1
--- Studs of water in which nobody stays lying on the ground.
local DROWNING = 2
--- Seconds that they lie there, at least and at most, and in which nothing knocks them over again.
local LIES, LIES_MOST, STEADY = 0.9, 6, 2.5
--- Seconds that it takes to be knocked over by shallow water.
local TRIPS = 1.1
--- Studs of ground that are looked for below them, and for the end of the map.
local BELOW, VOID = 14, 300
--- Speed that the spray of the wave gives whoever stands higher up, to the side and up.
local SHOVE, SHOVE_UP = 13, 7
--- Studs per second from which on a wall is felt.
local THUD = 9
--- How much faster than somebody who falls they flail.
local FLAILS = 1.9

--- Studs from the middle of somebody to their feet.
local function standingOf(own: LocalCharacter.Parts): number
	local standing = own.Root.Size.Y / 2 + own.Humanoid.HipHeight
	local leg = own.Character:FindFirstChild("Left Leg")
	if own.Humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart") then
		standing += leg.Size.Y
	end
	return standing
end

--- Rays that hit what people can't get through, and no people.
local function rays(stage: Stage.Stage): Course.Cast
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local refreshedAt = -math.huge
	return function(from, way)
		if stage.T - refreshedAt > REFRESHES then
			refreshedAt = stage.T
			local characters: { Instance } = {}
			for _, player in Players:GetPlayers() do
				if player.Character then
					table.insert(characters, player.Character)
				end
			end
			params.FilterDescendantsInstances = characters
		end
		return Workspace:Raycast(from, way, params)
	end
end

return function(scope: Scope.Scope, stage: Stage.Stage)
	local flood = stage.Flood
	local along = stage.Frame.XVector
	local breath, reel = Breath(scope, stage), Reel(scope)
	local cast = rays(stage)

	scope:Add(LocalCharacter.Watch(function(own): () -> ()
		local humanoid, root = own.Humanoid, own.Root
		local mine = Scope.new()
		local carry = Carry(mine, own)
		local way = Course.new()
		local velocity = Vector3.zero
		local nextLook, isHeld = 0, false
		local leapt, steadyUntil, thudAt = -math.huge, -math.huge, -math.huge
		local tumble: Tumble.Tumble? = nil
		--- Until when they lie there, and when they came to lie.
		local liesUntil: number?, lay = nil, 0
		local tired = 0
		--- Whether the wave is still to come where they are.
		local isAhead = Timeline.since(flood, stage.Eye.X, stage.Eye.Z, stage.T) < 0
		--- What isn't looked at in every frame.
		local sensedAt, shade, isMap = -math.huge, 1, true
		local health = humanoid.Health

		local function leave()
			tumble, liesUntil = nil, nil
			reel(0)
			carry.Leave()
		end

		--- Whether something else moves or holds them.
		local function lookForHolders(): boolean
			for _, name in Holders.EFFECTS do
				if EffectRunner.Has(name) then
					return true
				end
			end
			return Holders.HasJoint(root, carry.IsOurs)
		end

		--- Where their feet are, over the ground of the flood, or would be if whoever swims or lies on the ground stood up.
		local function feetOf(place: Vector3): number
			local standing = standingOf(own)
			local feet = place.Y - standing
			if carry.IsTaken() then
				local ground = cast(root.Position, Vector3.new(0, -standing, 0))
				return if ground then math.max(feet, place.Y - ground.Distance) else feet
			end
			return feet
		end

		--- What is heard and felt when the water throws them against something.
		local function thud(speed: number, from: Vector3)
			if stage.T - thudAt < 0.45 then
				return
			end
			thudAt = stage.T
			local hard = math.clamp(speed / 40, 0.15, 1)
			mine:Add(Sounds.Play("FloodSlam", { Volume = hard }))
			Shake.Hit("Crash", { Way = from, Strength = hard, IsHere = true, Owner = mine })
		end

		local function begin(seconds: number, strength: number, isShallow: boolean, towards: Vector3)
			local flat = towards * LEVEL
			local direction = if flat.Magnitude > 0.5 then flat.Unit else along
			tumble = {
				Began = stage.T,
				Seconds = seconds,
				Strength = strength,
				IsShallow = isShallow,
				From = root.CFrame.Rotation,
				To = Tumble.settled(direction, isShallow),
				Way = direction,
				Seed = (flood.Seed + (Players.LocalPlayer :: Player).UserId) % 997 + 10 * (stage.T % 7),
				IsCalm = stage.Reduced,
			}
			liesUntil = nil
			carry.Take(State.Physics)
			carry.Flail(FLAILS)
			reel(if isShallow then 0.4 * strength else 0.45 + 0.55 * strength)
			mine:Add(Sounds.Play("FloodTumble", { Volume = 0.4 + 0.6 * strength }))
		end

		--- Lets the water run around what is in the way, and stops them where they hit it.
		local function guide(goal: Vector3, dt: number): Vector3
			local now = stage.T
			Course.feel(way, velocity, root.AssemblyLinearVelocity, now)
			local flow, normal, distance = Course.around(way, cast, root.Position, goal, now, ROOM)
			if normal then
				local into = -velocity:Dot(normal)
				if into > 0 and distance < ROOM + 0.3 + into * math.min(dt, 0.05) then
					if into > THUD then
						thud(into, normal)
					end
					velocity += normal * into * 1.1
				end
			end
			return flow
		end

		local function sense(stream: Vector3)
			local now = stage.T
			if now - sensedAt < SENSES and now >= sensedAt then
				return
			end
			sensedAt = now
			shade = if stream.Magnitude > 2 then Course.lee(cast, root.Position, stream) else 1
			isMap = velocity.Magnitude < 1 or Course.hasGround(cast, root.Position, velocity, VOID)
		end

		local function follow(goal: Vector3, grip: number, dt: number)
			velocity = velocity:Lerp(goal, 1 - math.exp(-grip * math.min(dt, 0.1)))
		end

		--- The wave gets to them.
		local function meet(feet: number)
			local share, isSpray = Body.reach(flood, feet)
			local hit = share * Course.lee(cast, root.Position, along)
			if hit > Body.SPRAY then
				velocity = along * Body.SWEPT * (0.4 + 0.6 * hit)
				begin(Body.tumbles(flood, hit), math.clamp(hit, 0, 1), false, along)
			elseif isSpray and share < 1 then
				root.AssemblyLinearVelocity += along * SHOVE + Vector3.new(0, SHOVE_UP, 0)
				Shake.Hit("Crash", { Way = along, Strength = 0.4, IsHere = true, Owner = mine })
			end
		end

		local function tumbles(
			current: Tumble.Tumble,
			surface: number,
			place: Vector3,
			stream: Vector3,
			dt: number
		)
			local now = stage.T
			follow(guide(stream, dt), TUMBLE_GRIP, dt)
			carry.Turn(Tumble.rotation(current, now))
			if current.IsShallow then
				carry.Push(velocity)
			else
				local goal = surface - Tumble.depth(current, now)
				local ground = cast(root.Position, Vector3.new(0, -BELOW, 0))
				if ground then
					goal = math.max(goal, place.Y - ground.Distance + ROOM)
				end
				local up = math.clamp(5 * (goal - place.Y), -DRAGGED, THROWN)
				carry.Move(velocity * LEVEL + Vector3.new(0, up, 0))
				velocity = velocity * LEVEL + Vector3.new(0, up, 0)
			end
			if Tumble.share(current, now) < 1 then
				return
			end
			tumble = nil
			reel(0)
			steadyUntil = now + STEADY
			if current.IsShallow then
				lay, liesUntil = now, now + LIES
				carry.Flail(nil)
			else
				carry.Turn(nil)
				carry.Flail(nil)
			end
		end

		local function lies(depth: number, stream: Vector3, dt: number)
			local now = stage.T
			local load = Body.load(depth, stream, Vector3.zero)
			follow(guide(stream * smooth(0, Body.TOPPLES, load), dt), GRIP, dt)
			carry.Push(velocity)
			carry.Turn(Tumble.settled(if stream.Magnitude > 1 then stream else root.CFrame.UpVector, true))
			if load > Body.UNSTEADY and depth < DROWNING and now - lay < LIES_MOST then
				liesUntil = math.max(liesUntil or 0, now + 0.5 * LIES)
			elseif now > (liesUntil or 0) then
				liesUntil = nil
				steadyUntil = now + STEADY
				carry.Rest()
				carry.Turn(nil)
				carry.Release(State.GettingUp)
			end
		end

		--- Where they want to swim, at most 1 long.
		local function stroke(over: number): Vector3
			local camera = Workspace.CurrentCamera
			if not camera or MoveInput.IsTaken() then
				return Vector3.zero
			end
			local move = MoveInput.GetMove(humanoid)
			local look, right = camera.CFrame.LookVector, camera.CFrame.RightVector
			local ahead = if look.Y < -DIVES or over > 2.5 then look else Vector3.new(look.X, 0, look.Z).Unit
			return if ahead == ahead then right * move.X - ahead * move.Z else Vector3.zero
		end

		local function swims(over: number, stream: Vector3, canSteer: boolean, dt: number)
			local now = stage.T
			local wish = if canSteer then stroke(over) else Vector3.zero
			local wantsUp = canSteer and humanoid.Jump and not MoveInput.IsTaken()
			if canSteer then
				-- Where it may jump, it would do so out of a swim, again and again. Limp it doesn't, and is only kept upright.
				local isLimp = wantsUp and carry.CanJump()
				carry.Take(if isLimp then State.Physics else State.Swimming)
				carry.Turn(if isLimp then Tumble.settled(root.CFrame.LookVector, false) else nil)
			end
			local rush = smooth(EASY, WILD, stream.Magnitude)
			if wantsUp and over < 2.2 and now - leapt > AGAIN then
				-- Out of the water.
				leapt = now
				carry.Rest()
				carry.Release()
				root.AssemblyLinearVelocity = root.AssemblyLinearVelocity * LEVEL
					+ Vector3.new(
						0,
						math.min(math.sqrt(2 * Workspace.Gravity * LEAP), LEAP_FASTEST) * (1 - 0.3 * rush),
						0
					)
				return
			end
			-- Whoever reaches for something next to them can hold on to it for a while.
			local isHolding = false
			local flat = wish * LEVEL
			if stream.Magnitude > EASY and flat.Magnitude > 0.5 and tired < 1 then
				local hit = cast(root.Position, flat.Unit * HOLDS)
				isHolding = hit ~= nil and hit.Normal.Y < 0.5
			end
			local isWorking = rush > 0 and (isHolding or wish.Magnitude > 0.1)
			tired = math.clamp(
				tired + dt * (if isWorking then (if isHolding then HOLD_TIRES else TIRES) else -RESTS),
				0,
				1
			)
			if isHolding then
				stream *= HELD
			elseif rush > 0 then
				-- Nobody gets anywhere against it.
				local against = math.min(wish:Dot(stream.Unit), 0)
				wish -= stream.Unit * against * rush
			end
			local speed = humanoid.WalkSpeed * Body.STROKE * (1 - TAKES * rush) * (1 - WEARY * tired)
			-- The water goes around what is in the way. They themselves may want to get there.
			local goal = (if stream.Magnitude > 1 then guide(stream, dt) else stream) + wish * speed
			local isDiving = wish.Y < -0.05 or (over > 2.5 and wish.Magnitude > 0.1)
			if wantsUp then
				-- That works however tired they are.
				goal = goal * LEVEL + Vector3.new(0, math.max(speed, RISES), 0)
			elseif not isDiving then
				goal = goal * LEVEL + Vector3.new(0, math.clamp(3 * (over - FLOATS), -RISES, RISES), 0)
			end
			-- Whoever swims up stops at the surface.
			if goal.Y > 0 and over < FLOATS then
				goal = goal * LEVEL + Vector3.new(0, 3 * (over - FLOATS), 0)
			end
			follow(goal, GRIP, dt)
			carry.Move(velocity)
		end

		local function wades(depth: number, stream: Vector3, dt: number)
			local now = stage.T
			local walks = humanoid.MoveDirection * humanoid.WalkSpeed
			local slows = Body.slows(depth)
			local load = Body.load(depth, stream, walks * slows)
			-- It is never the same twice how much somebody can take.
			local most = Body.TOPPLES * (1 + 0.25 * math.noise(1.1 * now, root.Position.X * 0.1))
			if load > most and depth > Body.KNOCKS and now > steadyUntil then
				velocity = root.AssemblyLinearVelocity * LEVEL
				begin(TRIPS, 0.4, true, stream)
				return
			end
			local pushed = Body.push(load)
			if slows > 0.97 and pushed < 0.02 then
				carry.Rest()
				return
			end
			velocity = guide(stream * pushed, dt) + walks * slows
			carry.Push(velocity)
		end

		mine:Connect(RunService.PreSimulation, function(dt: number)
			local now = stage.T
			if now >= nextLook or now < nextLook - 1 then
				nextLook = now + LOOKS
				isHeld = lookForHolders()
			end
			local state = humanoid:GetState()
			local place = stage.Frame:PointToObjectSpace(root.Position)
			local surface, _, _, since = stage.Surface(place.X, place.Z, 3)
			local over = surface - place.Y
			local isStuck = isHeld or root.Anchored or state == State.Dead
			breath.Step(
				not isStuck and over > Body.HEAD and not Course.isPocket(cast, root.Position),
				humanoid.Health / math.max(humanoid.MaxHealth, 1),
				dt
			)

			local wasAhead = isAhead
			isAhead = since < 0
			if isStuck or humanoid.Sit or state == State.Seated then
				leave()
				return
			end
			local feet = feetOf(place)
			if wasAhead and since >= 0 and since < 1 and stage.Left == 1 then
				local ground = cast(root.Position, Vector3.new(0, -BELOW, 0))
				meet(Body.feet(feet, if ground then place.Y - ground.Distance else nil))
				state = humanoid:GetState()
			end
			local current = tumble
			-- Whoever has jumped out is left alone until they come down on the water again.
			local isFlying = now - leapt < LEAPS_LEAST
				or (now - leapt < LEAPS and (over < SWIMS or root.AssemblyLinearVelocity.Y > 0))
			if not current and (state == State.Climbing or isFlying) then
				leave()
				return
			end
			local stream = along * stage.StreamAt(place.X, place.Z)
			sense(stream)
			stream *= if isMap then shade else 0
			local canSteer = (not OTHERS[state] or carry.IsTold(state)) and not humanoid.PlatformStand
			local depth = surface - feet
			-- How far it is over the middle of their body if they stood, so that nobody swims in the mud.
			local least = if not carry.IsTaken()
				then SWIMS
				elseif liesUntil or Body.load(depth, stream, Vector3.zero) < Body.UNSTEADY then STANDS_IN_CALM
				else STANDS
			local isDeep = depth - standingOf(own) > least
			if current then
				tumbles(current, surface, place, stream, dt)
			elseif liesUntil and not isDeep then
				lies(depth, stream, dt)
			elseif isDeep then
				if not carry.IsMoving() then
					-- Water stops a fall within a few studs.
					local falls = root.AssemblyLinearVelocity
					velocity =
						Vector3.new(falls.X, math.clamp(DIPS * falls.Y, -DIPS_MOST, DIPS_MOST), falls.Z)
				end
				liesUntil = nil
				swims(over, stream, canSteer, dt)
			else
				if carry.IsTaken() then
					leave()
				end
				if canSteer and depth > Body.SHOES and not MoveInput.IsTaken() then
					wades(depth, stream, dt)
				else
					carry.Rest()
				end
			end
		end)
		-- What begins to move them has to find them as they were.
		mine:Connect(EffectRunner.Changing, function(name: string)
			if table.find(Holders.EFFECTS, name) then
				isHeld = true
				nextLook = stage.T + LOOKS
				leave()
			end
		end)
		-- The server has hurt them. What hits them comes with the water.
		mine:Connect(humanoid.HealthChanged, function(left: number)
			local lost = (health - left) / math.max(humanoid.MaxHealth, 1)
			health = left
			if lost > 0.04 and stage.Since > 0 and stage.Left == 1 then
				thud(100 * lost, along)
			end
		end)
		return function()
			leave()
			breath.Fill()
			mine:Destroy()
		end
	end))
end
