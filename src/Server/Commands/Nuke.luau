--!strict
--[[
	One very large, entirely fictional bomb, for everyone in the server.

	The server decides who, where, when, how large, the seed, and everything that happens to people. Each device
	then plays the same show by the shared clock, from Client/Effects/Nuke, so nothing is drawn here and whoever
	joins in the middle sees the right moment. Nothing on the map is ever changed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Config = require(Server.Parent.Config) :: any
local Effects = require(Server.Effects)
local Lift = require(Server.Services.Lift)
local Permissions = require(Server.Permissions)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local Timeline = require(Server.Parent.Shared.NukeTimeline)

type Context = Registry.Context
type Nuke = {
	--- What devices get. Client/Effects/Nuke describes it.
	Params: { [string]: any },
	Deadly: boolean,
	Owner: Player,
	--- Level of whoever started it. They may have left or been demoted since.
	Level: number,
	Thread: thread?,
	--- Whom the front has reached already.
	Reached: { [Player]: boolean },
}

local EFFECT = "Nuke"
local SIZE_NAMES = { "small", "medium", "large" }
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 180

--- How far in front of someone it lands, in radii of the fireball: the first of these with ground.
local AHEAD = { 5, 4, 3, 2 }
--- Studs above someone from which ground is looked for, so that it lands on roofs and hills but not on a sky that
--- is built over the map, and how far down.
local LOOK_ABOVE = 60
local LOOK_DOWN = 600
--- Parts that can't be seen are no ground. This many are passed through.
local UNSEEN = 0.95
local MAX_UNSEEN = 12

--- The effect that people have while the blast pushes them, so with the attribute "Keystone_Blast", and for how
--- many seconds.
local BLAST = "Blast"
local PUSH_SECONDS = 0.3
--- Studs per second outwards and up, for someone in the middle. It falls to nothing where the blast ends.
local PUSH_OUT = 62
local PUSH_UP = 34
--- What the anti-cheat leaves to those who are pushed, also until they have landed and stopped.
local BLAST_ALLOWS: Effects.Allows = { Limits = { Speed = PUSH_OUT + PUSH_UP, FreeAir = true }, Tail = 5 }
--- The weakest push that is worth it.
local LEAST_PUSH = 0.08
--- How hard they are pushed, in studs per second squared.
local PUSH_FORCE = 900
--- Seconds that someone is carried by the hardest push. All the way there has to be ground, at most this many studs
--- below them, and this many places are looked at.
local FLIGHT = 1
local SAFE_DROP = 20
local LOOKS = 4

local current: Nuke? = nil

--- The ground that can be seen at a place, or nil.
local function findGround(spot: Vector3): Vector3?
	local from = spot + Vector3.new(0, LOOK_ABOVE, 0)
	local bottom = from.Y - LOOK_DOWN
	for _ = 1, MAX_UNSEEN do
		local hit = Workspace:Raycast(from, Vector3.new(0, bottom - from.Y, 0), Readings.SolidParams())
		if not hit then
			return nil
		end
		if hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Transparency < UNSEEN then
			return hit.Position
		end
		from = hit.Position - Vector3.new(0, 0.1, 0)
		if from.Y <= bottom then
			return nil
		end
	end
	return nil
end

--- Under someone, or at the height of their feet when they are over nothing.
local function groundUnder(parts: Characters.Parts): Vector3
	return findGround(parts.Root.Position) or parts.Root.Position - Vector3.new(0, 3, 0)
end

local function groundAhead(parts: Characters.Parts, R: number): Vector3
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	for _, distance in AHEAD do
		local ground = findGround(parts.Root.Position + look * distance * R)
		if ground then
			return ground
		end
	end
	return groundUnder(parts)
end

--- Whether someone who flies that far from a place has ground below them all the way. Walls stop them.
local function isSafe(from: Vector3, flight: Vector3): boolean
	local params = Readings.SolidParams()
	local wall = if flight.Magnitude > 1 then Workspace:Raycast(from, flight, params) else nil
	if wall then
		flight = flight.Unit * math.max(wall.Distance - 1, 0)
	end
	for index = 0, LOOKS do
		local below = from + flight * (index / LOOKS)
		if not Workspace:Raycast(below, Vector3.new(0, -SAFE_DROP, 0), params) then
			return false
		end
	end
	return true
end

--- Whether damage doesn't reach someone: god mode, of Keystone or not, and force fields, also those after a
--- spawn or during a launch.
local function isProtected(player: Player, parts: Characters.Parts): boolean
	return Effects.Has(player, "God")
		or parts.Humanoid.MaxHealth == math.huge
		or parts.Character:FindFirstChildWhichIsA("ForceField") ~= nil
end

--- Whether a nuke may defeat someone: only those who rank below whoever started it.
local function mayDefeat(nuke: Nuke, player: Player): boolean
	if player == nuke.Owner or not Permissions.IsKnown(player) then
		return false
	end
	local level = nuke.Level
	if nuke.Owner.Parent == Players then
		level = math.min(level, Permissions.GetRole(nuke.Owner).Level)
	end
	return Permissions.GetRole(player).Level < level
end

--[[
	PUSHES PLAYERS. This is the only place where the nuke moves anyone, and an anti-cheat has to know it: for
	PUSH_SECONDS they have the effect "Blast", with the attribute Keystone_Blast, and get up to PUSH_OUT studs per
	second outwards and PUSH_UP upwards. They keep flying for a moment after it. Keystone's own allows that with
	BLAST_ALLOWS.

	The push is a constraint, because the player's own device simulates the character.
]]
local function push(player: Player, parts: Characters.Parts, out: Vector3, strength: number)
	-- Nobody is thrown together with a vehicle.
	if parts.Humanoid.SeatPart or parts.Root.Anchored or not Lift.IsFree(player) then
		return
	end
	-- Nor off the map or into a gap: there they get less of it, or only a lift. Someone in the air gets nothing.
	local outwards: Vector3? = nil
	for _, share in { 1, 0.5, 0 } do
		local try = out * PUSH_OUT * strength * share
		if isSafe(parts.Root.Position, try * FLIGHT) then
			outwards = try
			break
		end
	end
	if not outwards then
		return
	end
	local velocity = outwards + Vector3.new(0, PUSH_UP * strength, 0)
	Effects.Start(player, BLAST, function(body)
		local attachment = Instance.new("Attachment")
		attachment.Name = "KeystoneBlast"
		local pusher = Instance.new("LinearVelocity")
		pusher.RelativeTo = Enum.ActuatorRelativeTo.World
		pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		pusher.VectorVelocity = velocity
		pusher.ForceLimitsEnabled = true
		pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
		pusher.MaxForce = body.Root.AssemblyMass * PUSH_FORCE
		pusher.Attachment0 = attachment
		pusher.Parent = attachment
		attachment.Parent = body.Root
		return function()
			attachment:Destroy()
		end
	end, false, BLAST_ALLOWS)
	task.delay(PUSH_SECONDS, Effects.Stop, player, BLAST)
end

--- What the front does to someone when it gets there.
local function reach(nuke: Nuke, player: Player, parts: Characters.Parts, offset: Vector3)
	local R: number = nuke.Params.Radius
	local distance = offset.Magnitude
	if
		nuke.Deadly
		and distance <= Timeline.DEFEAT * R
		and mayDefeat(nuke, player)
		and not isProtected(player, parts)
	then
		parts.Humanoid.Health = 0
		return
	end
	local strength = 1 - distance / (Timeline.PUSH * R)
	if strength >= LEAST_PUSH then
		local out = offset * Vector3.new(1, 0, 1)
		push(player, parts, if out.Magnitude > 0.5 then out.Unit else Vector3.xAxis, strength)
	end
end

--- Ends it for everyone at once.
local function finish()
	local nuke = current
	if not nuke then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
		Effects.Stop(player, BLAST)
	end
	if nuke.Thread and nuke.Thread ~= coroutine.running() then
		task.cancel(nuke.Thread)
	end
end

--- Waits for the detonation, lets the front run over people, and cleans up in the end.
local function play(nuke: Nuke)
	local origin: Vector3, at: number, R: number = nuke.Params.Position, nuke.Params.At, nuke.Params.Radius
	task.wait(at - Workspace:GetServerTimeNow())
	local last = Timeline.arrival(Timeline.PUSH * R, R)
	while true do
		local t = Workspace:GetServerTimeNow() - at
		local front = Timeline.shockRadius(t, R)
		for _, player in Players:GetPlayers() do
			local parts = Characters.Get(player)
			if parts and not nuke.Reached[player] then
				local offset = parts.Root.Position - origin
				if offset.Magnitude <= math.min(front, Timeline.PUSH * R) then
					nuke.Reached[player] = true
					reach(nuke, player, parts, offset)
				end
			end
		end
		if t > last then
			break
		end
		task.wait()
	end
	task.wait(at + Timeline.END - Workspace:GetServerTimeNow())
	finish()
end

local function show(player: Player, nuke: Nuke)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, nuke.Params, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

--- The siren from Config, as a content ID, or nil without one.
local function readSiren(): string?
	local id = Config.NukeSiren
	if id == nil or id == 0 then
		return nil
	elseif type(id) ~= "number" or id < 0 or id % 1 ~= 0 then
		warn("[Keystone] Config.NukeSiren: needs the ID of a sound, or 0 for none.")
		return nil
	end
	return `rbxassetid://{string.format("%d", id)}`
end
local siren = readSiren()

local random = Random.new()

return {
	{
		Name = "nuke",
		Category = "Fun",
		Description = "Drops a huge bomb with a mushroom cloud. People are only pushed, unless deadly is on.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "target",
				Type = "player",
				Description = "Where it lands. Nobody means the ground in front of you",
				Optional = true,
			},
			{ Name = "size", Type = "option", Options = SIZE_NAMES, Default = "medium" },
			{
				Name = "deadly",
				Type = "boolean",
				Description = "Defeats people nearby who rank below you",
				Default = "no",
			},
		},
		Run = function(context: Context, target: Player?, size: string, deadly: boolean)
			if context.FromChat then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current then
				context:Fail("There is a nuke already. Wait until it is over, or use stopnuke.", true)
			end
			local owner = context.Executor
			local parts = Characters.Get(target or owner)
			if not parts then
				context:Fail(
					`{if target and target ~= owner then target.DisplayName .. " doesn't" else "You don't"} have a living character right now.`,
					true
				)
			end
			local R = Timeline.SIZES[size]
			local position = if target
				then groundUnder(parts :: Characters.Parts)
				else groundAhead(parts :: Characters.Parts, R)
			local nuke: Nuke = {
				Params = {
					Position = position,
					At = Workspace:GetServerTimeNow() - Timeline.START,
					Radius = R,
					Seed = random:NextInteger(1, 1000000),
					Heading = random:NextNumber(0, 2 * math.pi),
					Siren = siren,
				},
				Deadly = deadly,
				Owner = owner,
				Level = Permissions.GetRole(owner).Level,
				Reached = {},
			}
			current = nuke
			nuke.Thread = task.spawn(play, nuke)
			for _, player in Players:GetPlayers() do
				show(player, nuke)
			end
			local where = if not target
				then "in front of you"
				elseif target == owner then "on you"
				else `on {target.DisplayName}`
			return `A {size} nuke lands {where} in {-Timeline.START} seconds. {if deadly
				then "It defeats people nearby who rank below you."
				else "Nobody gets hurt."}`
		end,
	},
	{
		Name = "stopnuke",
		Aliases = { "unnuke" },
		Category = "Fun",
		Description = "Ends a nuke at once and cleans up after it.",
		Run = function(context: Context)
			if not current then
				context:Fail("There is no nuke to stop.")
			end
			finish()
			return "Stopped the nuke."
		end,
	},
} :: { Registry.Definition }
