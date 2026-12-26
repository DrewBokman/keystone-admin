--!strict
--[[
	The grapple hook: a tool that shoots a hook with a rope. The request is "hook", with Do as "shoot", where the holder aims, or
	"drop".

	The server decides where the hook ends: something firm in sight and in reach holds it, and small loose things of the map and
	clones and bots are pulled over instead. Whoever hangs on it is moved by their own device, see Client/Effects/Grapple, by
	the rules in Shared/Grapple, since that simulates their character. For as long as the rope holds, the anti-cheat lets them
	move as fast as that can, and until they stand again only as far as they are thrown.

	The rope is no way to fly: it is cut when somebody is further from the hook than it is long, stays above it, or can't hold on
	any more, and so is what it allows.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Footing = require("./Footing")
local Lift = require("@Server/Services/Lift")
local Loose = require("@Server/Services/Loose")
local Network = require("@Server/Network")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local Swinging = require("@Features/Gadgets/Shared/Grapple")
local ToolModel = require("@Server/Services/ToolModel")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

type Hanging = {
	Hook: ToolShows.Hook,
	Grant: PowerTools.Grant,
	Parts: Characters.Parts,
	--- What the hook is in, and where that was.
	Part: BasePart?,
	At: CFrame,
	--- When they were last below the hook, or on the ground.
	BelowAt: number,
}
--- Somebody who has let go and isn't down yet.
type Falling = { Parts: Characters.Parts, Since: number, Grounded: number }

local Grapple = {
	COMMAND = "grapple",
	--- Seconds until it can be shot again.
	COOLDOWN = 0.45,
}

local EFFECT = Swinging.EFFECT
--- Studs that something loose can be large to be pulled over, how fast that is at most, and how far in front of the holder it
--- comes down.
local SMALL, FASTEST, BEFORE = 9, 90, 5
--- Seconds that the way over takes at least and at most, and studs per second in between.
local QUICKEST, SLOWEST, PULLS = 0.4, 1.1, 75
--- Seconds between looks at who hangs somewhere, and studs that a position can be off that arrived late.
local LOOKS, SLACK = 0.1, 14
--- Seconds that somebody can be over the hook, that a fall takes at most, and that count as standing.
local ABOVE, LONGEST, STANDS = 2.5, 9, 0.25
--- Studs that whatever holds the hook may move.
local MOVES = 1
--- In the whole server: shots at once and per second.
local MOST_SHOTS, SHOTS_PER_SECOND = 24, 12
--- Where the end of the tool is, from the holder's middle.
local MUZZLE = Vector3.new(1.2, 0.6, -2.2)

local BODY, DARK, STEEL, ROPE, LIGHT =
	Color3.fromRGB(236, 178, 62),
	Color3.fromRGB(48, 50, 56),
	Color3.fromRGB(178, 184, 194),
	Color3.fromRGB(196, 168, 126),
	Color3.fromRGB(120, 255, 176)

local hooks: { ToolShows.Hook } = {}
local audience = Audience.new("Ropes", { Hooks = hooks })
local mayShoot = PowerTools.NewBudget(MOST_SHOTS, SHOTS_PER_SECOND)
local hanging: { [Player]: Hanging } = {}
local falling: { [Player]: Falling } = {}
local lastId = 0
local looking: RBXScriptConnection? = nil
local lookedAt = 0

--- A grip with a drum of rope that turns, and a hook with three claws at the end of a barrel. Devices take the hook away while
--- it is out, and turn the drum.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Grapple Hook",
		ToolTip = "Click to shoot the hook. Hold to reel in, jump to let go",
		Grip = CFrame.new(0, -0.25, 0.1),
	})
	local metal, plastic = Enum.Material.Metal, Enum.Material.SmoothPlastic
	local cylinder = Enum.PartType.Cylinder
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local detail = Disguise.Get("KeystoneGun")
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		model.Add(detail, { Size = size, CFrame = at, Color = color, Material = material, Shape = shape })
	end
	model.Add("Handle", { Size = Vector3.new(0.28, 0.85, 0.38), Color = DARK, Material = plastic })
	add(Vector3.new(0.5, 0.5, 1.5), CFrame.new(0, 0.6, -0.35), BODY, plastic)
	add(Vector3.new(0.42, 0.14, 1.1), CFrame.new(0, 0.9, -0.25), DARK, plastic)
	add(Vector3.new(1.1, 0.34, 0.34), CFrame.new(0, 0.62, -1.5) * along, STEEL, metal, cylinder)
	add(Vector3.new(0.16, 0.46, 0.46), CFrame.new(0, 0.62, -1.2) * along, DARK, metal, cylinder)
	add(Vector3.new(0.16, 0.46, 0.46), CFrame.new(0, 0.62, -2) * along, DARK, metal, cylinder)
	add(Vector3.new(0.14, 0.1, 0.42), CFrame.new(0, 0.26, -0.36) * CFrame.Angles(0.3, 0, 0), DARK, plastic)
	add(Vector3.new(0.3, 0.55, 0.3), CFrame.new(0, 0.15, -0.95) * CFrame.Angles(-0.2, 0, 0), DARK, plastic)
	add(Vector3.new(0.12, 0.12, 0.12), CFrame.new(0, 1, 0.14), LIGHT, Enum.Material.Neon)
	-- The drum, between two cheeks.
	local drum = Disguise.Get("KeystoneDrum")
	model.Add(drum, {
		Size = Vector3.new(0.5, 0.66, 0.66),
		CFrame = CFrame.new(0, 0.62, 0.62),
		Color = ROPE,
		Material = Enum.Material.Fabric,
		Shape = cylinder,
		Moves = true,
	})
	for _, side in { -1, 1 } do
		model.Add(drum, {
			Size = Vector3.new(0.1, 0.9, 0.9),
			CFrame = CFrame.new(side * 0.3, 0.62, 0.62),
			Color = BODY,
			Material = plastic,
			Shape = cylinder,
			Moves = true,
		})
		-- Shows that it turns.
		model.Add(drum, {
			Size = Vector3.new(0.04, 0.62, 0.14),
			CFrame = CFrame.new(side * 0.36, 0.62, 0.62),
			Color = DARK,
			Material = plastic,
			Moves = true,
		})
	end
	-- The hook. Its first part is the shaft.
	local hook = Disguise.Get("KeystoneHook")
	model.Add(hook, {
		Size = Vector3.new(0.7, 0.16, 0.16),
		CFrame = CFrame.new(0, 0.62, -2.3) * along,
		Color = STEEL,
		Material = metal,
		Shape = cylinder,
		Moves = true,
	})
	for index = 1, 3 do
		local turn = CFrame.new(0, 0.62, -2.62) * CFrame.Angles(0, 0, index * 2 * math.pi / 3)
		model.Add(hook, {
			Size = Vector3.new(0.12, 0.44, 0.12),
			CFrame = turn * CFrame.new(0, 0.18, 0.04) * CFrame.Angles(0.5, 0, 0),
			Color = STEEL,
			Material = metal,
			Moves = true,
		})
		model.Add(hook, {
			Size = Vector3.new(0.1, 0.3, 0.1),
			CFrame = turn * CFrame.new(0, 0.36, 0.24) * CFrame.Angles(1.3, 0, 0),
			Color = BODY,
			Material = metal,
			Moves = true,
		})
	end
	return model.Tool
end

------------------------------------------------------------------------------------- letting go

local function allows(limits: { [string]: any }): Effects.Allows
	return { Limits = limits :: any }
end

--- Ends a hook for everybody.
local function drop(hook: ToolShows.Hook)
	if table.find(hooks, hook) then
		Audience.Forget(hooks, hook)
		audience.Send({ Over = hook.Id })
	end
end

--- Tells whoever hangs on a hook that it doesn't hold any more.
local function tellHolder(player: Player, hook: ToolShows.Hook)
	if player.Parent == Players then
		Network.Push(player, "effectData", { Name = "Grapple", Data = { Over = hook.Id } })
	end
end

--- Lets somebody go, who then may only fly on as they were thrown until they stand again.
local function letGo(player: Player)
	local hang = hanging[player]
	if not hang then
		return
	end
	hanging[player] = nil
	drop(hang.Hook)
	if Effects.Has(player, EFFECT) then
		Effects.SetAllows(player, EFFECT, allows(Swinging.LeavingLimits(Workspace.Gravity)))
		falling[player] = { Parts = hang.Parts, Since = os.clock(), Grounded = 0 }
	end
end

local function land(player: Player)
	falling[player] = nil
	if not hanging[player] then
		Effects.Stop(player, EFFECT)
	end
end

--- Why a rope doesn't hold somebody any more.
local function isOver(player: Player, hang: Hanging, now: number): boolean
	local parts, hook = hang.Parts, hang.Hook
	if
		Characters.Get(player) == nil
		or parts.Character.Parent == nil
		or not PowerTools.IsHeld(hang.Grant)
		or parts.Humanoid.SeatPart ~= nil
		or not Lift.IsFree(player)
		or not Effects.Has(player, EFFECT)
	then
		return true
	end
	local part = hang.Part
	if
		part and (not part:IsDescendantOf(Workspace) or (part.Position - hang.At.Position).Magnitude > MOVES)
	then
		return true
	end
	local place = parts.Root.Position
	local late = Swinging.SPEED * math.min(player:GetNetworkPing(), 0.4)
	local isNear, isBelow = Swinging.Holds(hook.Place, place, SLACK + late)
	local height = if isBelow then 0 else Readings.HeightOverGround(parts, Readings.SolidParams())
	if height and height < 2 then
		hang.BelowAt = now
	end
	-- Written so that somebody who is nowhere is let go of.
	return not isNear or now - hang.BelowAt > ABOVE
end

local function look()
	local now = os.clock()
	local dt = now - lookedAt
	if dt < LOOKS then
		return
	end
	lookedAt = now
	for player, hang in table.clone(hanging) do
		if isOver(player, hang, now) then
			letGo(player)
			tellHolder(player, hang.Hook)
		end
	end
	for player, fall in table.clone(falling) do
		local parts = fall.Parts
		local height = if parts.Character.Parent and Characters.Get(player)
			then Readings.HeightOverGround(parts, Readings.SolidParams())
			else 0
		fall.Grounded = if height and height < 1 then fall.Grounded + dt else 0
		if fall.Grounded >= STANDS or now - fall.Since > LONGEST or not Lift.IsFree(player) then
			land(player)
		end
	end
	if not next(hanging) and not next(falling) and looking then
		looking:Disconnect()
		looking = nil
	end
end

------------------------------------------------------------------------------------- shooting

--- The velocity at which something gets from a place to another in an arc.
local function throwTo(from: Vector3, to: Vector3): (Vector3, number)
	local way = to - from
	local seconds = math.clamp(way.Magnitude / PULLS, QUICKEST, SLOWEST)
	local speed = way / seconds + Vector3.new(0, 0.5 * Workspace.Gravity * seconds, 0)
	return if speed.Magnitude > FASTEST + Workspace.Gravity / 2 then speed.Unit * FASTEST else speed, seconds
end

--- Where something that is pulled over comes down: in front of the holder.
local function goalOf(parts: Characters.Parts, from: Vector3): Vector3
	local back = (from - parts.Root.Position) * Vector3.new(1, 0, 1)
	return parts.Root.Position
		+ (if back.Magnitude > 0.1 then back.Unit * math.min(BEFORE, back.Magnitude) else Vector3.zero)
end

--- Pulls a small loose thing over once the hook is there.
local function pullThing(grant: PowerTools.Grant, root: BasePart, seconds: number)
	task.delay(seconds, function()
		local parts = Characters.Get(grant.Player)
		if not parts or not PowerTools.IsHeld(grant) or not Loose.Take(root) then
			return
		end
		local speed, takes = throwTo(root.Position, goalOf(parts, root.Position))
		root.AssemblyLinearVelocity = speed
		task.delay(takes + 0.5, Loose.LetGo, root)
	end)
end

local function pullCopy(grant: PowerTools.Grant, copy: Copies.Copy, seconds: number)
	task.delay(seconds, function()
		local parts = Characters.Get(grant.Player)
		if parts and PowerTools.IsHeld(grant) and not PowerTools.CheckCopy(grant, copy) then
			local from = Copies.PlaceOf(copy)
			Copies.Push(copy, (throwTo(from, goalOf(parts, from))))
		end
	end)
end

--- Whether a hook holds on to a part: it stays where it is, and isn't somebody.
local function isFirm(part: Instance): boolean
	return part:IsA("Terrain") or (part:IsA("BasePart") and part:IsGrounded())
end

--- Something loose that is small enough to be pulled over.
local function isSmall(part: BasePart): boolean
	local size = part.Size
	return math.max(size.X, size.Y, size.Z) <= SMALL and Loose.IsLoose(part.AssemblyRootPart or part)
end

local function tell(
	grant: PowerTools.Grant,
	from: Vector3,
	place: Vector3,
	normal: Vector3?,
	kind: ToolShows.HookKind,
	thing: BasePart?
): ToolShows.Hook
	lastId += 1
	local now = Workspace:GetServerTimeNow()
	local hook: ToolShows.Hook = {
		Id = lastId,
		Holder = grant.Player,
		From = from,
		Place = place,
		Normal = normal,
		At = now,
		Lands = now + (place - from).Magnitude / Swinging.HOOK,
		Kind = kind,
		Thing = thing,
	}
	table.insert(hooks, hook)
	audience.Wake()
	audience.Send({ Hook = hook })
	if kind ~= "holds" then
		-- It comes back by itself.
		task.delay(hook.Lands - now + ToolShows.HOOK_BACK, Audience.Forget, hooks, hook)
	end
	return hook
end

local function shoot(grant: PowerTools.Grant, parts: Characters.Parts, aim: Aim.Aim): any
	local player = grant.Player
	if not Lift.IsFree(player) or parts.Humanoid.SeatPart or parts.Root.Anchored then
		return PowerTools.Refuse("You can't use it while something holds you. Try again when you are free.")
	elseif not mayShoot() then
		return PowerTools.Refuse("Too many hooks are being shot right now. Try again in a moment.")
	end
	letGo(player)
	grant.Ready = Workspace:GetServerTimeNow() + Grapple.COOLDOWN

	local params = Aim.ParamsWithout(parts.Character)
	local function isSolid(part: BasePart): boolean
		return part.CanCollide and not Aim.IsBody(part)
	end
	-- From the hand to what the camera points at.
	local start = Aim.StartOf(aim, parts.Root)
	local seen = Aim.Cast(start, aim.Direction * 2 * Swinging.REACH, params, isSolid)
	local copy, along = Copies.Find(
		start,
		aim.Direction,
		if seen then (seen.Position - start).Magnitude else Swinging.REACH,
		Copies.BODY
	)
	local goal = if copy
		then start + aim.Direction * along
		elseif seen then seen.Position
		else start + aim.Direction * Swinging.REACH
	local flat = aim.Direction * Vector3.new(1, 0, 1)
	local facing = if flat.Magnitude > 0.01
		then CFrame.lookAt(Vector3.zero, flat)
		else parts.Root.CFrame.Rotation
	local from = parts.Root.Position + facing * (MUZZLE * parts.Character:GetScale())
	if Workspace:Raycast(parts.Root.Position, from - parts.Root.Position, Readings.SolidParams()) then
		-- Not through a wall that they stand at.
		from = parts.Root.Position + Vector3.yAxis
	end
	local way = goal - from
	if way.Magnitude < 1 then
		return PowerTools.Refuse("That is too close. Aim further away.")
	elseif way.Magnitude > Swinging.REACH then
		tell(grant, from, from + way.Unit * Swinging.REACH, nil, "misses")
		return { Ok = true }
	end
	if copy then
		local refusal = PowerTools.CheckCopy(grant, copy)
		if refusal then
			return PowerTools.Refuse(refusal)
		end
		local body = Copies.PartsOf(copy)
		local hook = tell(grant, from, goal, nil, "pulls", if body then body.Root else nil)
		pullCopy(grant, copy, hook.Lands - hook.At)
		return { Ok = true }
	end
	-- What the camera sees over a wall may be behind it for the hook.
	local hit = Aim.Cast(from, way + way.Unit * 0.5, params, isSolid)
	if not hit then
		tell(grant, from, goal, nil, "misses")
		return { Ok = true }
	end
	local part = hit.Instance :: BasePart
	if not isFirm(part) then
		if not isSmall(part) then
			return PowerTools.Refuse("That is too loose to hold you. Aim at something that stands firmly.")
		end
		local hook = tell(grant, from, hit.Position, hit.Normal, "pulls", part)
		pullThing(grant, part.AssemblyRootPart or part, hook.Lands - hook.At)
		return { Ok = true }
	end
	local hook = tell(grant, from, hit.Position, hit.Normal, "holds")
	falling[player] = nil
	hanging[player] = {
		Hook = hook,
		Grant = grant,
		Parts = parts,
		Part = if part:IsA("Terrain") then nil else part,
		At = part.CFrame,
		BelowAt = os.clock() + 1,
	}
	Effects.Start(player, EFFECT, function(): () -> ()
		return function() end
	end, false, allows(Swinging.Limits()))
	looking = looking or RunService.Heartbeat:Connect(look)
	return { Ok = true, Hook = hook }
end

local tools = PowerTools.Define({
	Effect = "Grapple",
	Params = { Cooldown = Grapple.COOLDOWN },
	Command = Grapple.COMMAND,
	Request = "hook",
	Noun = "grapple hook",
	Build = build,
	Given = function(grant)
		audience.Hold(grant.Player)
		Footing.Watch(grant.Player, EFFECT)
	end,
	Taken = function(grant)
		audience.Release(grant.Player)
		Footing.LetDown(grant.Player)
		Footing.Forget(grant.Player, EFFECT)
	end,
	TakenOut = function() end,
	PutAway = function(grant)
		letGo(grant.Player)
	end,
	NeedsCharge = function(payload)
		return payload.Do ~= "drop"
	end,
	Use = function(grant, parts, aim, payload)
		if payload.Do == "shoot" then
			return shoot(grant, parts, aim)
		elseif payload.Do == "drop" then
			letGo(grant.Player)
			return { Ok = true }
		end
		return PowerTools.Refuse("A grapple hook can't do that.")
	end,
})
Grapple.Give = tools.Give
Grapple.Take = tools.Take

Players.PlayerRemoving:Connect(function(player)
	letGo(player)
	falling[player] = nil
end)

return Grapple
