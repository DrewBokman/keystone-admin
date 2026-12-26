--!strict
--[[
	A meteor shower for everyone in the server, from shooting stars to a bombardment.

	The server draws up when and where every rock lands before it begins, and does everything that happens to people. Each
	device then plays the same show by the shared clock, from Client/Effects/Meteors, so nothing is drawn here, and whoever
	joins in the middle sees the right moment. Nothing on the map is ever changed.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Blast = require("@Server/Services/Blast")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Dangers = require("@Server/Services/Dangers")
local Effects = require("@Server/Effects")
local Ground = require("@Server/Services/Ground")
local Harm = require("@Server/Services/Harm")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Registry = require("@Server/Registry")
local States = require("@Server/Services/States")
local Timeline = require("@Features/Meteors/Shared/MeteorTimeline")
local Viewer = require("@Server/Services/Viewer")

type Context = Registry.Context
type Shower = {
	--- What devices get. Client/Effects/Meteors describes it.
	Params: { [string]: any },
	Deadly: boolean,
	Owner: Player,
	--- Level of whoever started it. They may have left or been demoted since.
	Level: number,
	Thread: thread?,
	--- Tells bots where the next ones come down.
	Warner: thread?,
}

local EFFECT = "Meteors"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 90
--- The strongest that can be started from the chat, where nobody is asked first.
local STRONGEST_IN_CHAT = 3
--- How far in front of someone the middle is, in studs: the first of these with ground.
local AHEAD = { 110, 75, 40 }

--- Studs that a rock is followed back from the ground, to see what it hits before that.
local WAY_BACK = 420
--- How level ground has to be for a crater, and how many studs higher or lower it may be at its rim.
local LEVEL, UNEVEN = 0.8, 2.5
--- Where else a giant may land when there is no ground at its place: so many places around the middle, at these parts of its
--- distance.
local CLOSER, SIDES = { 1, 0.6, 0.3, 0 }, 8
--- Part of its strength that a blast has left behind something solid. It doesn't hurt anybody there.
local SHELTERED = 0.3
--- Health that is lost in the middle, as a part of all that somebody can have. It falls to nothing where the danger ends.
local DAMAGE = 1.8
--- Seconds before an impact, and after it, that bots run from there.
local WARNS, SCARES = 4, 1.5

local STRENGTHS: { string } = {}
local WORDS: { [string]: string } = {}
for index, kind in Timeline.KINDS do
	STRENGTHS[index] = tostring(index)
	WORDS[STRENGTHS[index]] = kind.Words
end

local current: Shower? = nil
local random = Random.new()

--- The middle of the shower: around someone, or some way in front of them.
local function middle(parts: Characters.Parts, isAhead: boolean): Vector3
	local position = parts.Root.Position
	if isAhead then
		local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
		-- Someone who lies on their back looks at the sky.
		look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
		for _, distance in AHEAD do
			local ground = Ground.Find(position + look * distance)
			if ground then
				return ground
			end
		end
	end
	return Ground.Find(position) or position - Vector3.new(0, 3, 0)
end

--- Whether the ground is level and solid up to the rim of a crater.
local function isLevel(hit: RaycastResult, radius: number): boolean
	if hit.Normal.Y < LEVEL or hit.Material == Enum.Material.Water then
		return false
	end
	for _, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local from = hit.Position + side * radius + hit.Normal * UNEVEN
		if not Ground.Cast(from, hit.Normal * -2 * UNEVEN) then
			return false
		end
	end
	return true
end

--- Where a rock really lands: on whatever is in its way first, such as a roof. Nil where there is no ground, since then nobody
--- would see where it goes.
local function resolve(position: Vector3, drop: Timeline.Drop): Timeline.Rock?
	local ground = Ground.Find(position + drop.Offset)
	if not ground then
		return nil
	end
	local hit = Ground.Cast(ground - drop.Direction * WAY_BACK, drop.Direction * (WAY_BACK + 10))
	if not hit then
		return nil
	end
	return {
		At = drop.At,
		Place = hit.Position,
		Normal = hit.Normal,
		Direction = drop.Direction,
		Size = drop.Size,
		Seed = drop.Seed,
		IsGiant = if drop.IsGiant then true else nil,
		IsRough = if isLevel(hit, Timeline.crater(drop.Size, drop.IsGiant)) then nil else true,
	}
end

--- The rocks of a shower that land somewhere, in order. A giant looks for ground all around, since a bombardment without
--- it would lack what it is for.
local function land(position: Vector3, strength: number, seed: number): { Timeline.Rock }
	local rocks: { Timeline.Rock } = {}
	for _, drop in Timeline.drops(strength, seed) do
		local rock = resolve(position, drop)
		if not rock and drop.IsGiant then
			for _, closer in CLOSER do
				for side = 1, SIDES do
					local turned = CFrame.Angles(0, side / SIDES * 2 * math.pi, 0) * (drop.Offset * closer)
					rock = rock or resolve(position + turned - drop.Offset, drop)
				end
			end
		end
		if rock then
			table.insert(rocks, rock)
		end
	end
	return rocks
end

--- Whether something solid is between an impact and a place.
local function isBehind(rock: Timeline.Rock, place: Vector3): boolean
	local from = rock.Place + rock.Normal * 2
	return Ground.Cast(from, place - from) ~= nil
end

--- What an impact does to a clone. It hurts it as it would hurt somebody, unless whoever made it has a higher role.
local function hitCopy(shower: Shower, rock: Timeline.Rock, copy: Copies.Copy)
	local hurts, pushes = Timeline.danger(rock.Size, rock.IsGiant)
	local place = Copies.PlaceOf(copy)
	local offset = place - rock.Place
	local distance = offset.Magnitude
	if distance >= pushes then
		return
	end
	local isSheltered = isBehind(rock, place)
	local damage = 0
	if shower.Deadly and distance < hurts and not isSheltered and shower.Level >= copy.Level then
		damage = Copies.MaxHealthOf(copy) * DAMAGE * (1 - distance / hurts)
	end
	local out, up = Blast.At(offset, (1 - distance / pushes) * if isSheltered then SHELTERED else 1)
	Copies.Hurt(copy, damage, if out then out + Vector3.new(0, up, 0) else nil)
end

--- What an impact does to someone.
local function hit(shower: Shower, rock: Timeline.Rock, player: Player, parts: Characters.Parts)
	local hurts, pushes = Timeline.danger(rock.Size, rock.IsGiant)
	local distance = (parts.Root.Position - rock.Place).Magnitude
	if distance >= pushes then
		return
	end
	local isSheltered = isBehind(rock, parts.Root.Position)
	if
		shower.Deadly
		and distance < hurts
		and not isSheltered
		and Harm.MayDefeat(shower.Owner, shower.Level, player)
		and not Harm.IsProtected(player, parts)
	then
		local humanoid = parts.Humanoid
		Harm.Hurt(player, humanoid, humanoid.MaxHealth * math.min(DAMAGE * (1 - distance / hurts), 1))
		if humanoid.Health <= 0 then
			return
		end
	end
	local out, up = Blast.At(
		parts.Root.Position - rock.Place,
		(1 - distance / pushes) * if isSheltered then SHELTERED else 1
	)
	if out then
		Blast.Push(player, parts, out, up)
	end
end

--- Nothing comes down any more that bots have to run from.
local function calmBots(shower: Shower)
	if shower.Warner then
		task.cancel(shower.Warner)
		shower.Warner = nil
	end
	for _, rock in shower.Params.Rocks do
		Dangers.Forget(rock)
	end
end

--- Ends it for everyone at once.
local function finish()
	local shower = current
	if not shower then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	if shower.Params.Rocks[1] then
		Blast.StopAll()
	end
	calmBots(shower)
	if shower.Thread and shower.Thread ~= coroutine.running() then
		task.cancel(shower.Thread)
	end
end

--- Says of one rock after the other where it comes down, some time before it does.
local function warnBots(shower: Shower)
	local at: number, rocks: { Timeline.Rock } = shower.Params.At, shower.Params.Rocks
	for _, rock in rocks do
		task.wait(at + rock.At - WARNS - Workspace:GetServerTimeNow())
		local _, pushes = Timeline.danger(rock.Size, rock.IsGiant)
		Dangers.Note(rock, rock.Place, pushes, at + rock.At - Workspace:GetServerTimeNow() + SCARES)
	end
	shower.Warner = nil
end

--- Lets it fade on every device. From now on nothing lands, and nobody is thrown any further.
local function stop(shower: Shower)
	local params = shower.Params
	-- Whoever joins now is told as well.
	params.Ends = Workspace:GetServerTimeNow()
	if shower.Thread then
		task.cancel(shower.Thread)
	end
	calmBots(shower)
	if params.Rocks[1] then
		Blast.StopAll()
	end
	for _, player in Players:GetPlayers() do
		if Effects.Has(player, EFFECT) then
			Network.Push(player, "effectData", { Name = EFFECT, Data = { Ends = params.Ends } })
		end
	end
	shower.Thread = task.delay(Timeline.STOP, finish)
end

--- Waits for one rock after the other, and cleans up in the end.
local function play(shower: Shower)
	local at: number, rocks: { Timeline.Rock } = shower.Params.At, shower.Params.Rocks
	for _, rock in rocks do
		task.wait(at + rock.At - Workspace:GetServerTimeNow())
		for _, player in Players:GetPlayers() do
			local parts = Characters.Get(player)
			if parts then
				hit(shower, rock, player, parts)
			end
		end
		for _, copy in Copies.GetAll() do
			hitCopy(shower, rock, copy)
		end
	end
	task.wait(at + Timeline.over(shower.Params.Strength) - Workspace:GetServerTimeNow())
	finish()
end

local function show(player: Player, shower: Shower)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, shower.Params, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Meteors", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "meteors",
		Aliases = { "meteorshower" },
		Category = "Fun",
		Description = "Starts a meteor shower. Nobody gets hurt, unless deadly is on.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{ Name = "strength", Type = "option", Options = STRENGTHS, Words = WORDS, Default = "3" },
			{
				Name = "target",
				Type = "player",
				Description = "Around whom it comes down. Nobody means in front of you",
				Optional = true,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "Hurts people near an impact who rank below you",
				Default = "no",
			},
		},
		Undo = { States = { "Meteors", "Body" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: Player?, deadly: boolean)
			local strength = table.find(STRENGTHS, name) :: number
			local kind = Timeline.KINDS[strength]
			if context.FromChat and (deadly or strength > STRONGEST_IN_CHAT) then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current and not current.Params.Ends then
				context:Fail(
					"There is a meteor shower already. Wait until it is over, or use stopmeteors.",
					true
				)
			elseif deadly and kind.Rocks == 0 then
				context:Fail("Nothing lands at strength 1, so it can't hurt anyone. Use 2 to 5.", true)
			end
			local owner = context.Executor
			local viewer = target or Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local position = middle(parts :: Characters.Parts, target == nil and kind.Rocks > 0)
			local seed = random:NextInteger(1, 1000000)
			local rocks = land(position, strength, seed)
			-- One that was stopped may still fade.
			finish()
			local shower: Shower = {
				Params = {
					Position = position,
					At = Workspace:GetServerTimeNow(),
					Strength = strength,
					Seed = seed,
					Rocks = rocks,
				},
				Deadly = deadly,
				Owner = owner,
				Level = Permissions.GetRole(owner).Level,
			}
			current = shower
			shower.Warner = task.spawn(warnBots, shower)
			shower.Thread = task.spawn(play, shower)
			for _, player in Players:GetPlayers() do
				show(player, shower)
			end
			if kind.Rocks == 0 then
				return `Shooting stars cross the sky for {kind.Seconds} seconds.{if Lighting:GetSunDirection().Y
						> 0
					then " They look best at night, for example after time 0."
					else ""}`
			end
			local where = if target == nil
				then if viewer == owner then "in front of you" else `in front of {viewer.DisplayName}`
				elseif target == owner then "around you"
				else `around {target.DisplayName}`
			return `Meteors come down {where} for {kind.Seconds} seconds. {if deadly
				then "They hurt people nearby who rank below you."
				else "Nobody gets hurt."}`
		end,
	},
	{
		Name = "stopmeteors",
		Aliases = { "unmeteors" },
		Category = "Fun",
		Description = "Lets a meteor shower fade away right now.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			local shower = current
			if not shower or shower.Params.Ends then
				context:Nothing("There is no meteor shower to stop.")
			end
			stop(shower :: Shower)
			return "Stopped the meteor shower."
		end,
	},
} :: { Registry.Definition })
