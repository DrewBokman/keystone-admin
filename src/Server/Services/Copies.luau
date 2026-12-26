--!strict
--[[
	The dancing copies of ;clone and the bots of ;bot, for everything that hits, holds or throws people: tools find them here,
	and can do to them what they do to somebody. The NPCs of the experience are never in here, however much they look like one.

		local copy, along = Copies.Find(from, direction, 100, 2)
		Copies.Hurt(copy, 50, Vector3.new(0, 30, 40))
		local release = Copies.Hold(copy, false, function() ... end)

	While it stands it is anchored and costs nothing. It never collides with anything, wherever it is, and rays don't hit it. So it
	can't lock anybody in, push them or stop a shot of the experience, and Find works out where it is instead. When it flies,
	the server moves it along a way that it checks for walls and ground, with constraints, so that devices see it move
	smoothly. Only what is left of one that fell apart lies in the map as loose parts, for a moment.

	Clones have a body all the time. Bots are light: numbers here, which every device draws for itself. Being thrown, lying, getting
	up, being hurt and falling apart are numbers too, so a storm over a thousand of them makes no instances. Only Hold gives a
	light one a body, because something real has to be there for a tool to carry, and it goes away again soon after that. So
	Parts can be nil, and PlaceOf, HealthOf and the others work either way.

	Whoever was copied doesn't notice any of it. When one ends is up to whoever made it, see
	Features/Clones/Server/Clones and Features/Bots/Server/Bots, and it can end in whatever state it is.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Blast = require("./Blast")
local Bodies = require("./Bodies")
local Characters = require("../Characters")
local Disguise = require("@Shared/Disguise")
local Rays = require("@Features/Bots/Server/Bots/Rays")
local Readings = require("./Readings")

--- What it does: it dances or walks, somebody holds it, it flies or slides, it lies there, it gets up, or it fell apart.
type State = "stands" | "held" | "flies" | "lies" | "rises" | "broken"

--- What a light copy needs from whoever draws it.
export type Light = {
	--- Where its middle is on devices, which are a moment behind, and which way it faces there, as the angle around Y.
	See: () -> (Vector3, number),
	--- Makes a body for it with its middle at that place, in the world and with an anchored root, and the animation that it
	--- plays there. IsLoose is whether it will be carried and not stand still.
	Solidify: (isLoose: boolean) -> (Characters.Parts?, AnimationTrack?),
	--- Its body goes away at the end of this step.
	Dissolve: () -> (),
	--- Something has taken that much of its health, and so much is left. Called before it falls apart.
	Hurt: ((damage: number, left: number) -> ())?,
}

--- Somebody's copy. Only Name, Level, Scale and Foot are for others, and Parts through PartsOf.
export type Copy = {
	--- Its body, which light ones only have while something holds them and a moment longer.
	Parts: Characters.Parts?,
	Light: Light?,
	--- That of a light one. Those with a body have it in their Humanoid.
	Health: number,
	MaxHealth: number,
	--- Its place in the list of all.
	Index: number,
	--- Such as "Bob's clone".
	Name: string,
	--- Level of whoever made it, at that time.
	Level: number,
	Track: AnimationTrack?,
	Scale: number,
	--- Studs from its middle to the ground while it stands.
	Foot: number,
	State: State,
	--- When that began.
	Since: number,
	--- Everything of it that could collide.
	Pieces: { BasePart },
	--- What tells its holder that it is gone or free.
	OnFree: (() -> ())?,
	--- What moves it while it flies, and what both are in. The experience may destroy any of it.
	Holder: Attachment?,
	Pull: AlignPosition?,
	Turn: AlignOrientation?,
	--- Where its middle is, which way it faces, as the angle around Y, and how far it leans back, in radians.
	Place: Vector3,
	Facing: number,
	Lean: number,
	Speed: Vector3,
	Spin: number,
	--- How far it leans once it lies, which is decided when it comes down, and how far it did when it began to get up.
	Lying: number?,
	Leant: number,
	--- The way that it turns to, and until when nothing pulls it down, as with people who are pushed.
	Towards: number,
	RisesUntil: number,
	--- For light ones: where it was when somebody last looked for walls behind it, how high the ground was where it was thrown from, and
	--- how long it has been standing with a body.
	Checked: Vector3,
	Floor: number,
	StandsFor: number,
	--- Takes it away for good.
	OnEnd: () -> (),
	IsGone: boolean,
}

local Copies = {
	--- Studs around the middle of a body, from head to foot, that count as a hit.
	BODY = 1.3,
	--- The most light ones that can have a body at once.
	MOST_HELD = 40,
	--- Seconds that one that fell apart is still there, until nothing of it is left.
	FALLS_APART = 3.1,
	--- Rays that light ones which fly may still use in this frame. Whoever moves them sets it.
	Rays = 0,
}

--- Half of how long that middle is.
local HALF = 1.8
--- Studs that it needs in front of a wall, and from its middle to the ground while it lies.
local ROOM, LYING = 1.2, 0.6
--- Something steeper is a wall.
local STEEP = 0.5
--- What is left of its speed after a wall and after the ground.
local OFF_WALL, OFF_GROUND = 0.35, 0.28
--- Studs per second at which it bounces off the ground, falls over although it came down upright, is thrown at least to turn
--- over, and has stopped.
local BOUNCES, HARD, TURNS_OVER, STOPPED = 32, 60, 18, 2
--- Studs per second that it loses while it slides, in a second.
local FRICTION = 55
--- Radians per second that it turns over, and that it leans to where it should be, and how fast it turns to its way.
local SPIN, LEANS, TURNS = 5.5, 9, 10
--- Seconds that it lies, and that getting up takes.
local LIES, RISES = 0.5, 0.55
--- The least gravity for it, seconds after which it doesn't come down any more, and studs over the depth in which Roblox
--- destroys everything.
local LEAST_GRAVITY, LONGEST, DEPTH = 25, 12, 25
--- The fastest that it is let go of.
local LOOSE = 40
--- Studs over the ground from which it is put down on it when it is frozen, as with people.
local JUMP = 9
--- Seconds that its parts lie around, and in which they fade after that.
local PARTS, FADES, FADE_STEPS = 2.4, 0.7, 7
--- How fast the parts fly off to the sides and up.
local SCATTER, SCATTER_UP = 14, 16
--- What they are made of then: as light as something can be.
local LIGHT = PhysicalProperties.new(0.01, 0.5, 0.2)
--- Studs below it in which there is ground, unless it was carried through that.
local DEEP = 2000
--- How fast it dances while it flies, which looks like it flails.
local FLAILS = 1.7

--- Seconds after which a light one that stands loses its body: devices have to know by then where it stands.
local SOLID = 0.25

local LEVEL = Vector3.new(1, 0, 1)

local all: { Copy } = {}
--- How many light ones have a body.
local solid = 0
local stepping: RBXScriptConnection? = nil
local random = Random.new()

------------------------------------------------------------------------------------- how it stands

local function below(place: Vector3, studs: number): RaycastResult?
	return Workspace:Raycast(place, Vector3.new(0, -studs, 0), Readings.SolidParams())
end

local function setState(copy: Copy, state: State)
	copy.State, copy.Since = state, os.clock()
	copy.StandsFor = 0
end

local function setTempo(copy: Copy, tempo: number)
	if copy.Track then
		copy.Track:AdjustSpeed(tempo)
	end
end

--- Studs from its middle to the ground, however far it leans.
local function footOf(copy: Copy): number
	local lying = LYING * copy.Scale
	return lying + (copy.Foot - lying) * math.abs(math.cos(copy.Lean))
end

--- Which way its root faces, without up and down.
local function facingOf(root: BasePart): Vector3
	-- While it lies its face looks up or down, and its head shows the way.
	local look = root.CFrame.LookVector * LEVEL
	if look.Magnitude < 0.3 then
		look = root.CFrame.UpVector * LEVEL * -math.sign(root.CFrame.LookVector.Y)
	end
	return if look.Magnitude > 0.01 then look.Unit else -Vector3.zAxis
end

--- The angle around Y at which something looks that way.
local function angleOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

--- Which way it faces, without up and down.
local function lookOf(copy: Copy): Vector3
	local parts = copy.Parts
	if parts then
		return facingOf(parts.Root)
	end
	return Vector3.new(-math.sin(copy.Facing), 0, -math.cos(copy.Facing))
end

local function dropConstraints(copy: Copy)
	if copy.Holder then
		copy.Holder:Destroy()
	end
	copy.Holder, copy.Pull, copy.Turn = nil, nil, nil
end

--- Anchors it upright with its middle at a place.
local function plant(copy: Copy, place: Vector3)
	copy.Place, copy.Lean = place, 0
	local parts = copy.Parts
	if not parts then
		return
	end
	local root = parts.Root
	dropConstraints(copy)
	root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
	root.Anchored = true
	local model = parts.Character
	model:PivotTo(
		CFrame.new(place) * CFrame.Angles(0, copy.Facing, 0) * root.CFrame:ToObjectSpace(model:GetPivot())
	)
end

--- Gives it what moves it, from where it is now.
local function attach(copy: Copy, root: BasePart)
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneCopy")
	local pull = Instance.new("AlignPosition")
	pull.Mode = Enum.PositionAlignmentMode.OneAttachment
	pull.Attachment0 = attachment
	pull.RigidityEnabled = true
	pull.Position = root.Position
	pull.Parent = attachment
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.RigidityEnabled = true
	turn.CFrame = root.CFrame.Rotation
	turn.Parent = attachment
	attachment.Parent = root
	copy.Holder, copy.Pull, copy.Turn = attachment, pull, turn
end

--- Roblox lets characters collide by itself, before every step of the physics.
local function touchNothing(copy: Copy)
	for _, piece in copy.Pieces do
		if piece.CanCollide then
			piece.CanCollide = false
		end
	end
end

--- Lets something move it. It goes on not touching anything.
local function loosen(root: BasePart)
	if root.Anchored then
		root.Anchored = false
		-- No device may move it another way.
		if root:CanSetNetworkOwnership() then
			root:SetNetworkOwner(nil)
		end
	end
end

------------------------------------------------------------------------------------- how it flies

--- It is on the ground with its middle at a place: bounces, slides, or comes to rest.
local function touchDown(copy: Copy, place: Vector3, delta: number)
	copy.Place = place
	local impact, slide = -copy.Speed.Y, copy.Speed * LEVEL
	if not copy.Lying and copy.Spin == 0 and impact < HARD then
		plant(copy, place)
		setTempo(copy, 1)
		setState(copy, "stands")
		return
	end
	-- Onto its back or its face, whichever is nearer.
	local lying = copy.Lying or math.pi / 2 + math.round((copy.Lean - math.pi / 2) / math.pi) * math.pi
	copy.Lying = lying
	if impact > BOUNCES then
		copy.Speed = slide * 0.7 + Vector3.new(0, impact * OFF_GROUND, 0)
		return
	end
	local speed = math.max(slide.Magnitude - FRICTION * delta, 0)
	copy.Speed = if speed > 0 then slide.Unit * speed else Vector3.zero
	if speed < STOPPED and math.abs(lying - copy.Lean) < 0.05 then
		setTempo(copy, 0)
		setState(copy, "lies")
	end
end

--- Moves it one step along its way, in front of walls and over the ground.
local function fly(copy: Copy, now: number, delta: number)
	local params = Readings.SolidParams()
	local isPushed = now < copy.RisesUntil
	if not isPushed then
		copy.Speed -= Vector3.new(0, math.max(Workspace.Gravity, LEAST_GRAVITY) * delta, 0)
	end
	if copy.Lying then
		copy.Lean += math.clamp(copy.Lying - copy.Lean, -LEANS * delta, LEANS * delta)
	else
		copy.Lean += copy.Spin * delta
	end
	local left = (copy.Towards - copy.Facing + math.pi) % (2 * math.pi) - math.pi
	copy.Facing += left * math.min(delta * TURNS, 1)
	local room = ROOM * copy.Scale

	local aside = copy.Speed * LEVEL * delta
	--- Where its middle would get into a slope.
	local slope: Vector3? = nil
	if aside.Magnitude > 1e-4 then
		local wall = Workspace:Raycast(copy.Place, aside + aside.Unit * room, params)
		if wall and wall.Normal.Y < STEEP then
			local normal = wall.Normal * LEVEL
			normal = if normal.Magnitude > 0.01 then normal.Unit else -aside.Unit
			local into = math.min(copy.Speed:Dot(normal), 0)
			copy.Speed -= normal * into * (1 + OFF_WALL)
			aside = Vector3.zero
		elseif wall and wall.Distance <= aside.Magnitude then
			slope, aside = wall.Position, aside.Unit * wall.Distance
		end
	end
	local rise = copy.Speed.Y * delta
	if rise > 0 and Workspace:Raycast(copy.Place, Vector3.new(0, rise + room, 0), params) then
		copy.Speed, rise = copy.Speed * LEVEL, 0
	end
	local place, foot = copy.Place + aside, footOf(copy)
	local hit = if rise <= 0 and not slope then below(place, foot - rise) else nil
	local ground = slope or if hit then hit.Position else nil
	copy.Place = place + Vector3.new(0, rise, 0)
	if not ground then
		if
			now - copy.Since > LONGEST
			or copy.Place.Y < Workspace.FallenPartsDestroyHeight + DEPTH
			or not Copies.IsThere(copy)
		then
			copy.OnEnd()
		end
		return
	end

	touchDown(copy, Vector3.new(place.X, ground.Y + foot, place.Z), delta)
end

--- Gets it up, from its back or its face.
local function rise(copy: Copy, now: number)
	local ground = copy.Place.Y - footOf(copy)
	-- The nearest way to stand upright, slowly at first and in the end.
	local upright = math.round(copy.Leant / (2 * math.pi)) * 2 * math.pi
	local share = math.clamp((now - copy.Since) / RISES, 0, 1)
	copy.Lean = copy.Leant + (upright - copy.Leant) * share * share * (3 - 2 * share)
	copy.Place = Vector3.new(copy.Place.X, ground + footOf(copy), copy.Place.Z)
	if share == 1 then
		plant(copy, copy.Place)
		setTempo(copy, 1)
		setState(copy, "stands")
	end
end

--- Tells whoever looks after a light one that it needs no body any more.
local function dissolve(copy: Copy)
	local light = copy.Light
	if light and copy.Parts then
		solid -= 1
		dropConstraints(copy)
		light.Dissolve()
		copy.Parts, copy.Track = nil, nil
		copy.Pieces = {}
	end
end

local function step(delta: number)
	local now = os.clock()
	local isBusy = false
	for _, copy in table.clone(all) do
		local parts = copy.Parts
		if copy.IsGone or not parts or copy.State == "broken" then
			continue
		elseif copy.State == "stands" and copy.Light then
			isBusy = true
			copy.StandsFor += delta
			if copy.StandsFor > SOLID then
				dissolve(copy)
			end
			continue
		elseif copy.State == "stands" or parts.Root.Anchored then
			continue
		end
		isBusy = true
		touchNothing(copy)
		if copy.State == "flies" then
			fly(copy, now, delta)
		elseif copy.State == "lies" and now - copy.Since > LIES then
			copy.Leant = copy.Lean
			setState(copy, "rises")
		elseif copy.State == "rises" then
			rise(copy, now)
		end
		local pull, turn = copy.Pull, copy.Turn
		if pull and turn and not copy.IsGone then
			pull.Position = copy.Place
			turn.CFrame = CFrame.Angles(0, copy.Facing, 0) * CFrame.Angles(copy.Lean, 0, 0)
		end
	end
	if not isBusy and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end
local function run()
	stepping = stepping or RunService.PreSimulation:Connect(step)
end

--- Sends it off from where it is, or from another place if it has to be put there first.
local function launch(copy: Copy, speed: Vector3, spin: number, pushedFor: number, from: Vector3?)
	local root = if copy.Parts then copy.Parts.Root else nil
	if root then
		loosen(root)
		if not copy.Pull then
			attach(copy, root)
			copy.Place, copy.Facing, copy.Lean = from or root.Position, angleOf(facingOf(root)), 0
		end
	end
	copy.Checked = copy.Place
	if copy.State == "stands" or copy.State == "lies" then
		copy.Floor = copy.Place.Y - footOf(copy)
	end
	copy.Speed, copy.Spin, copy.Lying = speed, spin, nil
	copy.Towards = copy.Facing
	copy.RisesUntil = os.clock() + pushedFor
	setTempo(copy, FLAILS)
	setState(copy, "flies")
	if root then
		run()
	end
end

--[[
	The same for one without a body, a tenth of a second or more at a time. It goes on by its speed at once. One ray for all of
	the way since the last one finds walls, slopes and floors, when there is one left, and otherwise it comes down as high as where it
	was thrown from. So with very many in the air one can be in a wall for a moment, and is put back in front of it.
]]
local function glide(copy: Copy, now: number, delta: number)
	local floats = math.clamp(copy.RisesUntil - (now - delta), 0, delta)
	local falls = delta - floats
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
	local move = copy.Speed * delta - Vector3.new(0, gravity * falls * falls / 2, 0)
	copy.Speed -= Vector3.new(0, gravity * falls, 0)
	if copy.Lying then
		copy.Lean += math.clamp(copy.Lying - copy.Lean, -LEANS * delta, LEANS * delta)
	else
		copy.Lean += copy.Spin * delta
	end
	local left = (copy.Towards - copy.Facing + math.pi) % (2 * math.pi) - math.pi
	copy.Facing += left * math.min(delta * TURNS, 1)

	local before = copy.Place
	local place = before + move
	local foot, room = footOf(copy), ROOM * copy.Scale
	local ground: number? = nil
	if Copies.Rays > 0 and Rays.Used + 2 <= Rays.MOST then
		Copies.Rays -= 1
		local way = place - copy.Checked
		local flat = way * LEVEL
		if flat.Magnitude > 1e-3 then
			way += flat.Unit * room
		end
		local isDown = way.Y <= 0
		way += Vector3.new(0, if isDown then -foot else room, 0)
		local hit = Rays.Cast(copy.Checked, way)
		if hit and hit.Normal.Y >= STEEP then
			-- The way to its feet crosses the ground earlier than its feet do. They are on it where it is that deep.
			if place.Y - foot <= hit.Position.Y + 0.01 or hit.Distance < 0.05 then
				ground = hit.Position.Y
			end
		elseif hit then
			local normal = hit.Normal * LEVEL
			if normal.Magnitude > 0.3 then
				normal = normal.Unit
				local into = math.min(copy.Speed:Dot(normal), 0)
				copy.Speed -= normal * into * (1 + OFF_WALL)
				local spot = hit.Position + normal * room
				place = Vector3.new(spot.X, place.Y, spot.Z)
			else
				copy.Speed = Vector3.new(copy.Speed.X, math.min(copy.Speed.Y, 0), copy.Speed.Z)
				place = Vector3.new(before.X, math.min(before.Y, hit.Position.Y - room), before.Z)
			end
		end
		if not ground and isDown then
			-- Its feet are ahead of that ray when it flies far to the side, or it has come to a wall.
			local over = Vector3.new(place.X, math.max(copy.Checked.Y, place.Y), place.Z)
			local under = Rays.Cast(over, Vector3.new(0, place.Y - over.Y - foot, 0))
			if under and under.Normal.Y >= STEEP then
				ground = under.Position.Y
			end
		end
		copy.Checked = place
	elseif copy.Speed.Y <= 0 and place.Y - foot <= copy.Floor then
		-- Without a ray the ground is as high as where it came from. If that is wrong it falls on when somebody looks.
		ground = copy.Floor
	end
	copy.Place = place
	if ground and copy.Speed.Y <= 0 then
		touchDown(copy, Vector3.new(place.X, ground + foot, place.Z), delta)
		copy.Checked = copy.Place
	elseif now - copy.Since > LONGEST or place.Y < Workspace.FallenPartsDestroyHeight + DEPTH then
		copy.OnEnd()
	end
end

------------------------------------------------------------------------------------- how it ends

--- Whoever holds it doesn't any more.
local function free(copy: Copy)
	local onFree = copy.OnFree
	copy.OnFree = nil
	if onFree then
		onFree()
	end
end

--- Lets it fall into its parts, which fade a moment later. They weigh next to nothing, so they push nobody.
local function fallApart(copy: Copy, speed: Vector3)
	setState(copy, "broken")
	free(copy)
	local parts = copy.Parts
	if not parts or copy.Light then
		-- Devices let it fly apart, and whoever looks after it ends it when nothing is left.
		if parts then
			copy.Place = parts.Root.Position
			dissolve(copy)
		end
		return
	end
	dropConstraints(copy)
	if copy.Track then
		copy.Track:Stop(0)
	end
	local model, root = parts.Character, parts.Root
	root.Anchored = true
	for _, joint in model:GetDescendants() do
		if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") or joint:IsA("BallSocketConstraint") then
			joint:Destroy()
		end
	end
	for _, piece in copy.Pieces do
		piece.CustomPhysicalProperties = LIGHT
	end
	for _, part in model:GetChildren() do
		if not part:IsA("BasePart") or part == root then
			continue
		end
		part.CanCollide = true
		if part:CanSetNetworkOwnership() then
			part:SetNetworkOwner(nil)
		end
		local way = random:NextUnitVector()
		part.AssemblyLinearVelocity = speed
			+ way * LEVEL * SCATTER
			+ Vector3.new(0, random:NextNumber(0.4, 1) * SCATTER_UP, 0)
		part.AssemblyAngularVelocity = random:NextUnitVector() * random:NextNumber(4, 14)
	end
	task.delay(PARTS, function()
		for index = 1, FADE_STEPS do
			if copy.IsGone then
				return
			end
			for _, instance in model:GetDescendants() do
				if (instance:IsA("BasePart") or instance:IsA("Decal")) and instance.Transparency < 1 then
					-- The same share of what is left of it each time, and all of it in the end.
					instance.Transparency += (1 - instance.Transparency) / (FADE_STEPS + 1 - index)
				end
			end
			task.wait(FADES / FADE_STEPS)
		end
		if not copy.IsGone then
			copy.OnEnd()
		end
	end)
end

------------------------------------------------------------------------------------- for others

--- An avatar of nobody in particular, in plain colors.
local function describeNobody(): HumanoidDescription
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = Color3.fromRGB(224, 178, 142)
	description.LeftArmColor, description.RightArmColor = description.HeadColor, description.HeadColor
	description.TorsoColor = Color3.fromRGB(96, 104, 120)
	description.LeftLegColor = Color3.fromRGB(62, 66, 78)
	description.RightLegColor = description.LeftLegColor
	return description
end

--- Makes a body into one that nothing of the experience can touch or mistake for somebody.
local function quiet(parts: Characters.Parts): Characters.Parts
	local model, humanoid = parts.Character, parts.Humanoid
	model.Name = Disguise.Get("KeystoneCopy")
	for _, instance in model:GetDescendants() do
		if instance:IsA("LuaSourceContainer") then
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
		end
	end
	parts.Root.Anchored = true
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	-- It never walks by itself, and must not try to stand up while something of Keystone moves it.
	humanoid.EvaluateStateMachine = false
	return parts
end

--- Makes a body that looks as a description says, and that nothing of the experience can touch or mistake for somebody. It isn't
--- in the world yet, and its root is anchored. Read gets every script of it before that is destroyed, for what is in there. Yields.
function Copies.BuildFrom(
	describe: () -> HumanoidDescription,
	rigType: Enum.HumanoidRigType,
	scale: number,
	read: ((container: Instance) -> ())?
): Characters.Parts?
	local ok, result = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(describe(), rigType)
	end)
	if not ok then
		warn(`[Keystone] Could not copy an avatar: {result}`)
		return nil
	end
	local model: Model = result
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end

	for _, instance in if read then model:GetDescendants() else {} do
		if instance:IsA("LuaSourceContainer") then
			(read :: (container: Instance) -> ())(instance)
		end
	end
	local parts = quiet({ Character = model, Humanoid = humanoid, Root = root })
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
	return parts
end

--- Scripts of the experience that want to know of each body that Build makes, before it is in the world.
local handlers: { (player: Player?, body: Model) -> () } = {}

--- Runs handler(player, body) for each body that Build makes. API.OnCopy has what it may do.
function Copies.OnBuilt(handler: (player: Player?, body: Model) -> ())
	table.insert(handlers, handler)
end

--- Lets handlers change a body. One that fails or waits doesn't hold up the others.
local function finish(copy: Characters.Parts, player: Player?): Characters.Parts?
	for _, handler in handlers do
		task.spawn(handler, player, copy.Character)
	end
	local isWhole = copy.Root:IsDescendantOf(copy.Character) and copy.Humanoid.Parent == copy.Character
	if not isWhole then
		copy.Character:Destroy()
		return nil
	end
	-- What they put on it could collide.
	return if #handlers > 0 then quiet(copy) else copy
end

--- The same for a body that looks like somebody, with as many parts as they have, or like nobody, with as many as people have here.
--- Yields.
function Copies.Build(parts: Characters.Parts?, read: ((container: Instance) -> ())?): Characters.Parts?
	-- Now, since they can have another body once Roblox has answered.
	local player = if parts then Players:GetPlayerFromCharacter(parts.Character) else nil
	-- What Roblox knows about the looks of an older body is often nothing, because the experience has dressed it.
	if parts and Bodies.IsOld(parts.Humanoid) then
		Bodies.Await(parts.Character)
	end
	local copy = if parts and Bodies.IsOld(parts.Humanoid) then Bodies.CopyOld(parts) else nil
	if parts and copy then
		for _, child in if read then parts.Character:GetChildren() else {} do
			if child:IsA("LuaSourceContainer") then
				(read :: (container: Instance) -> ())(child)
			end
		end
		return finish(quiet(copy), player)
	end
	local built = Copies.BuildFrom(
		function()
			return if parts then parts.Humanoid:GetAppliedDescription() else describeNobody()
		end,
		if parts then parts.Humanoid.RigType else Bodies.Kind(),
		if parts then parts.Character:GetScale() else 1,
		read
	)
	return if built then finish(built, player) else nil
end

local function enlist(copy: Copy)
	table.insert(all, copy)
	copy.Index = #all
end

--- Takes it off the list. The last one gets its place.
local function strike(copy: Copy)
	local last = all[#all]
	all[copy.Index], last.Index = last, copy.Index
	all[#all] = nil
end

--- Takes on a copy that stands in the world, whose root is anchored. OnEnd is called when it has fallen apart or off the map,
--- and has to end up in what this returns first, which destroys it. The second is the copy.
function Copies.Add(
	parts: Characters.Parts,
	name: string,
	level: number,
	track: AnimationTrack,
	onEnd: () -> ()
): (() -> (), Copy)
	local pieces: { BasePart } = {}
	for _, instance in parts.Character:GetDescendants() do
		if instance:IsA("BasePart") then
			table.insert(pieces, instance)
		end
	end
	local copy: Copy = {
		Parts = parts,
		Health = parts.Humanoid.Health,
		MaxHealth = parts.Humanoid.MaxHealth,
		Index = 0,
		Name = name,
		Level = level,
		Track = track,
		Scale = parts.Character:GetScale(),
		Foot = Readings.StandingHeight(parts),
		State = "stands",
		Since = os.clock(),
		Pieces = pieces,
		Place = parts.Root.Position,
		Facing = 0,
		Lean = 0,
		Speed = Vector3.zero,
		Spin = 0,
		Leant = 0,
		Towards = 0,
		RisesUntil = 0,
		Checked = parts.Root.Position,
		Floor = 0,
		StandsFor = 0,
		OnEnd = onEnd,
		IsGone = false,
	}
	enlist(copy)
	return function()
		if copy.IsGone then
			return
		end
		copy.IsGone = true
		strike(copy)
		free(copy)
		parts.Character:Destroy()
	end,
		copy
end

--- Takes on one without a body. Whoever does moves it with Step ten times a second or less, and with Place, Facing and Walk
--- while it stands. OnEnd is called when it has fallen off the map. Returns what ends it, and the copy.
function Copies.AddLight(
	light: Light,
	name: string,
	level: number,
	scale: number,
	foot: number,
	health: number,
	onEnd: () -> ()
): (() -> (), Copy)
	local copy: Copy = {
		Light = light,
		Health = health,
		MaxHealth = health,
		Index = 0,
		Name = name,
		Level = level,
		Scale = scale,
		Foot = foot,
		State = "stands",
		Since = os.clock(),
		Pieces = {},
		Place = Vector3.zero,
		Facing = 0,
		Lean = 0,
		Speed = Vector3.zero,
		Spin = 0,
		Leant = 0,
		Towards = 0,
		RisesUntil = 0,
		Checked = Vector3.zero,
		Floor = 0,
		StandsFor = 0,
		OnEnd = onEnd,
		IsGone = false,
	}
	enlist(copy)
	return function()
		if copy.IsGone then
			return
		end
		copy.IsGone = true
		strike(copy)
		free(copy)
		dissolve(copy)
	end,
		copy
end

--- Moves one without a body on while something throws it or it gets up. With a body that happens by itself.
function Copies.Step(copy: Copy, now: number, delta: number)
	if copy.Parts or copy.IsGone then
		return
	elseif copy.State == "flies" then
		glide(copy, now, delta)
	elseif copy.State == "lies" and now - copy.Since > LIES then
		copy.Leant = copy.Lean
		setState(copy, "rises")
	elseif copy.State == "rises" then
		rise(copy, now)
	end
end

--- Whether it is there and in one piece.
function Copies.IsThere(copy: Copy): boolean
	if copy.IsGone or copy.State == "broken" then
		return false
	end
	local parts = copy.Parts
	return parts == nil or parts.Root:IsDescendantOf(Workspace)
end

--- Its body, or nil while it has none.
function Copies.PartsOf(copy: Copy): Characters.Parts?
	return copy.Parts
end

--- What devices know its body by, if it only has one while something holds it: the number in its attribute Bot. A body that has just
--- been made can get to a device later than the news about it, and is nil in them.
function Copies.MarkOf(copy: Copy): number?
	local parts = copy.Parts
	local mark = if copy.Light and parts then parts.Character:GetAttribute(Disguise.Get("Bot")) else nil
	return if type(mark) == "number" then mark else nil
end

--- Where its middle is, as people see it, and which way it faces, as the angle around Y.
function Copies.PlaceOf(copy: Copy): (Vector3, number)
	local parts = copy.Parts
	if parts then
		return parts.Root.Position, angleOf(facingOf(parts.Root))
	elseif copy.Light then
		return copy.Light.See()
	end
	return copy.Place, copy.Facing
end

function Copies.HealthOf(copy: Copy): number
	local parts = copy.Parts
	return if parts then parts.Humanoid.Health else copy.Health
end

function Copies.MaxHealthOf(copy: Copy): number
	local parts = copy.Parts
	return if parts then parts.Humanoid.MaxHealth else copy.MaxHealth
end

--- Whether something could hold one more now, as far as that is up to how many are held already.
function Copies.CanHold(copy: Copy): boolean
	return copy.Light == nil or copy.Parts ~= nil or solid < Copies.MOST_HELD
end

--- Whether somebody holds it, such as a gravity gun or the ice of a freeze ray.
function Copies.IsHeld(copy: Copy): boolean
	return copy.State == "held"
end

--- Whether it stands there and dances, or walks.
function Copies.Stands(copy: Copy): boolean
	return copy.State == "stands"
end

--- All of them that are there and in one piece.
function Copies.GetAll(): { Copy }
	local there = {}
	for _, copy in all do
		if Copies.IsThere(copy) then
			table.insert(there, copy)
		end
	end
	return there
end

--- The first one on a way of so many studs, within some studs next to it, and how far along it is. With Copies.BODY it is
--- one that is really hit. Without one it returns the length.
function Copies.Find(from: Vector3, direction: Vector3, length: number, reach: number): (Copy?, number)
	local found: Copy? = nil
	local first = length
	for _, copy in Copies.GetAll() do
		-- Where the way comes closest to the middle of the body, from head to foot.
		local half = HALF * copy.Scale
		local place, up = Vector3.zero, Vector3.yAxis
		if copy.Parts then
			local frame = copy.Parts.Root.CFrame
			place, up = frame.Position, frame.UpVector
		else
			local facing
			place, facing = Copies.PlaceOf(copy)
			if copy.Lean ~= 0 then
				up = (CFrame.Angles(0, facing, 0) * CFrame.Angles(copy.Lean, 0, 0)).UpVector
			end
		end
		local offset = from - place
		local tilt, ahead = direction:Dot(up), direction:Dot(offset)
		local flat = 1 - tilt * tilt
		local at = if flat > 1e-4 then (up:Dot(offset) - tilt * ahead) / flat else 0
		at = math.clamp(at, -half, half)
		local along = at * tilt - ahead
		local aside = (offset + direction * along - up * at).Magnitude
		if along > 0 and along <= first and aside <= reach * math.max(copy.Scale, 1) then
			found, first = copy, along
		end
	end
	return found, first
end

--- A place for its middle that doesn't put its feet into the ground.
function Copies.OverGround(copy: Copy, place: Vector3): Vector3
	local ground = below(place, copy.Foot)
	return if ground then Vector3.new(place.X, ground.Position.Y + copy.Foot, place.Z) else place
end

--- Says where one without a body is by now and which way it faces, as the angle around Y. For whoever lets it walk, on a way that
--- they have checked. Returns false when something else has it, such as a gravity gun or a push, or it still has its body.
function Copies.Walk(copy: Copy, place: Vector3, facing: number): boolean
	if copy.IsGone or copy.State ~= "stands" or copy.Parts then
		return false
	end
	copy.Place, copy.Facing, copy.Lean = place, facing, 0
	return true
end

--- Throws it at so many studs per second. It turns over, lands, and gets up again. Returns false when somebody holds it.
function Copies.Push(copy: Copy, speed: Vector3): boolean
	if not Copies.IsThere(copy) or copy.State == "held" then
		return false
	end
	-- Backwards when it is pushed from ahead, and over its face from behind.
	local back = lookOf(copy):Dot(speed) <= 0
	local spin = if speed.Magnitude < TURNS_OVER then 0 elseif back then SPIN else -SPIN
	launch(copy, speed, spin, Blast.SECONDS)
	-- It turns to the side that it flies to, so that it doesn't roll sideways.
	local flat = speed * LEVEL
	if flat.Magnitude > 1 then
		copy.Towards = angleOf(if back then -flat else flat)
	end
	return true
end

--- Lets it come out somewhere else at a speed, facing an angle around Y, as from a portal. Returns false when somebody holds it.
function Copies.Emerge(copy: Copy, place: Vector3, facing: number, speed: Vector3): boolean
	if not Copies.IsThere(copy) or copy.State == "held" then
		return false
	end
	local parts = copy.Parts
	if parts then
		-- At once, or it would be pulled there through everything in between.
		parts.Root.CFrame = CFrame.new(place) * CFrame.Angles(0, facing, 0)
		copy.Lean = 0
	end
	copy.Place, copy.Facing = place, facing
	launch(copy, speed, if speed.Magnitude < TURNS_OVER then 0 else -SPIN, 0, place)
	copy.Floor = place.Y - copy.Foot
	copy.Towards = if (speed * LEVEL).Magnitude > 1 then angleOf(speed * LEVEL) else facing
	return true
end

--- Notes what scripts of the experience have done to the health of a light one while it has a body, which they can only do to that.
function Copies.Notice(copy: Copy)
	local parts = copy.Parts
	local light = copy.Light
	if not parts or not light then
		return
	end
	local before = copy.Health
	copy.Health = math.clamp(parts.Humanoid.Health, 0, copy.MaxHealth)
	if copy.Health < before and light.Hurt then
		light.Hurt(before - copy.Health, copy.Health)
	end
end

--- Takes some of its health, and throws it at a speed if there is one. Without any left it falls apart.
function Copies.Hurt(copy: Copy, damage: number, speed: Vector3?)
	if not Copies.IsThere(copy) then
		return
	end
	local before = Copies.HealthOf(copy)
	copy.Health = math.max(before - damage, 0)
	if copy.Parts then
		copy.Parts.Humanoid.Health = copy.Health
	end
	if damage > 0 and copy.Light and copy.Light.Hurt then
		copy.Light.Hurt(if damage < math.huge then damage else before, copy.Health)
	end
	if copy.Health <= 0 then
		fallApart(copy, speed or Vector3.zero)
	elseif speed then
		Copies.Push(copy, speed)
	end
end

--- Where it can be let go of, for somebody who sees it from a place. Nothing stopped it on the way there, so it may be in the
--- ground or below it. Then it is put back in front of what is between them.
local function clearPlace(copy: Copy, place: Vector3, eyes: Vector3): Vector3
	if below(place, DEEP) then
		return place
	end
	local way = place - eyes
	local hit = Workspace:Raycast(eyes, way, Readings.SolidParams())
	if not hit then
		return place
	end
	return Copies.OverGround(copy, hit.Position - way.Unit * math.min(ROOM * copy.Scale, hit.Distance))
end

--- Holds it: in one place on the ground, or loose for something that moves it. Nothing else can until it is released with what
--- this returns, which gets the eyes of whoever moved it. OnFree is called then, or when it is gone. It has a body as soon as this
--- returns. Nil when too many have one already, or it got none.
function Copies.Hold(copy: Copy, isLoose: boolean, onFree: () -> ()): ((eyes: Vector3?) -> ())?
	if not copy.Parts and copy.Light then
		if solid >= Copies.MOST_HELD then
			return nil
		end
		copy.Place, copy.Facing = copy.Light.See()
		local made, track = copy.Light.Solidify(isLoose)
		if not made then
			return nil
		end
		solid += 1
		made.Humanoid.Health = copy.Health
		copy.Parts, copy.Track = made, track
		for _, instance in made.Character:GetDescendants() do
			if instance:IsA("BasePart") then
				table.insert(copy.Pieces, instance)
			end
		end
	end
	local parts = copy.Parts
	if not parts then
		return nil
	end
	local root = parts.Root
	copy.Facing = angleOf(facingOf(root))
	copy.Lean = 0
	copy.OnFree = onFree
	if isLoose then
		dropConstraints(copy)
		loosen(root)
		setTempo(copy, FLAILS)
		run()
	else
		local ground = below(root.Position, copy.Foot + JUMP)
		plant(
			copy,
			if ground
				then Vector3.new(root.Position.X, ground.Position.Y + copy.Foot, root.Position.Z)
				else root.Position
		)
		setTempo(copy, 0)
	end
	setState(copy, "held")
	return function(eyes)
		if copy.OnFree ~= onFree then
			return
		end
		if isLoose or not below(root.Position, copy.Foot + 0.5) then
			local speed = root.AssemblyLinearVelocity
			local from = if eyes then clearPlace(copy, root.Position, eyes) else nil
			launch(copy, if speed.Magnitude > LOOSE then speed.Unit * LOOSE else speed, 0, 0, from)
		else
			copy.Place = root.Position
			setTempo(copy, 1)
			setState(copy, "stands")
			if copy.Light then
				run()
			end
		end
		free(copy)
	end
end

return Copies
