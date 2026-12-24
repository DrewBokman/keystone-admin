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
local Blast = require(Server.Services.Blast)
local Characters = require(Server.Characters)
local Copies = require(Server.Services.Copies)
local Effects = require(Server.Effects)
local Ground = require(Server.Services.Ground)
local Harm = require(Server.Services.Harm)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Timeline = require(Server.Parent.Shared.NukeTimeline)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context
type Nuke = {
	--- What devices get. Client/Effects/Nuke describes it.
	Params: { [string]: any },
	Deadly: boolean,
	Owner: Player,
	--- Level of whoever started it. They may have left or been demoted since.
	Level: number,
	Thread: thread?,
	--- Whom the front has reached already, and which copies of people.
	Reached: { [Player | Copies.Copy]: boolean },
}

local EFFECT = "Nuke"
local SIZE_NAMES = { "small", "medium", "large" }
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 180

--- How far in front of someone it lands, in radii of the fireball: the first of these with ground.
local AHEAD = { 5, 4, 3, 2 }

--- Studs per second outwards and up, for someone in the middle, see Services/Blast. It falls to nothing where the blast
--- ends.
local PUSH_OUT = 62
local PUSH_UP = 34
--- The weakest push that is worth it.
local LEAST_PUSH = 0.08

local current: Nuke? = nil

--- Under someone, or at the height of their feet when they are over nothing.
local function groundUnder(parts: Characters.Parts): Vector3
	return Ground.Find(parts.Root.Position) or parts.Root.Position - Vector3.new(0, 3, 0)
end

local function groundAhead(parts: Characters.Parts, R: number): Vector3
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	for _, distance in AHEAD do
		local ground = Ground.Find(parts.Root.Position + look * distance * R)
		if ground then
			return ground
		end
	end
	return groundUnder(parts)
end

--- How somebody is pushed who is so far from the middle: to the side and up, or nil when it isn't worth it.
local function pushAt(offset: Vector3, R: number): (Vector3?, number)
	local strength = 1 - offset.Magnitude / (Timeline.PUSH * R)
	if strength < LEAST_PUSH then
		return nil, 0
	end
	local out = offset * Vector3.new(1, 0, 1)
	local way = if out.Magnitude > 0.5 then out.Unit else Vector3.xAxis
	return way * PUSH_OUT * strength, PUSH_UP * strength
end

--- What the front does to someone when it gets there.
local function reach(nuke: Nuke, player: Player, parts: Characters.Parts, offset: Vector3)
	local R: number = nuke.Params.Radius
	if
		nuke.Deadly
		and offset.Magnitude <= Timeline.DEFEAT * R
		and Harm.MayDefeat(nuke.Owner, nuke.Level, player)
		and not Harm.IsProtected(player, parts)
	then
		parts.Humanoid.Health = 0
		return
	end
	local out, up = pushAt(offset, R)
	if out then
		Blast.Push(player, parts, out, up)
	end
end

--- And to a dancing copy of someone. A deadly one lets it fall apart, unless somebody of a higher role made it.
local function reachCopy(nuke: Nuke, copy: Copies.Copy, offset: Vector3)
	local R: number = nuke.Params.Radius
	local out, up = pushAt(offset, R)
	local isOver = nuke.Deadly and offset.Magnitude <= Timeline.DEFEAT * R and nuke.Level >= copy.Level
	Copies.Hurt(copy, if isOver then math.huge else 0, if out then out + Vector3.new(0, up, 0) else nil)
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
		Blast.Stop(player)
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
		for _, copy in Copies.GetAll() do
			local offset = copy.Parts.Root.Position - origin
			if not nuke.Reached[copy] and offset.Magnitude <= math.min(front, Timeline.PUSH * R) then
				nuke.Reached[copy] = true
				reachCopy(nuke, copy, offset)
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

local random = Random.new()

return Registry.AllowUnattended({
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
			local viewer = target or Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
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
				then `in front of {if viewer == owner then "you" else viewer.DisplayName}`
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
				context:Nothing("There is no nuke to stop.")
			end
			finish()
			return "Stopped the nuke."
		end,
	},
} :: { Registry.Definition })
