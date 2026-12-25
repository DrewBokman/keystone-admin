--!strict
--[[
	A volcano that grows out of the ground, erupts, and sinks back without a trace, for everyone in the server.

	The server says where and when, and Services/Mountain does everything that happens to people. Each device then plays the
	same show by the shared clock, from Client/Effects/Volcano, so nothing is drawn here, and whoever joins in the middle
	sees the right moment. Nothing on the map is ever changed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Blast = require(Server.Services.Blast)
local Characters = require(Server.Characters)
local Dangers = require(Server.Services.Dangers)
local Effects = require(Server.Effects)
local Mountain = require(Server.Services.Mountain)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Timeline = require(Server.Parent.Shared.VolcanoTimeline)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context
type Volcano = {
	--- What devices get. Client/Effects/Volcano describes it.
	Params: { [string]: any },
	Kind: Timeline.Kind,
	Mountain: Mountain.Mountain,
	Thread: thread?,
}

local EFFECT = "Volcano"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 150
--- The strongest that can be started from the chat, where nobody is asked first.
local STRONGEST_IN_CHAT = 2

local STRENGTHS: { string } = {}
local SPELLINGS: { [string]: string } = {}
local WORDS: { [string]: string } = {}
for index, kind in Timeline.KINDS do
	STRENGTHS[index] = tostring(index)
	SPELLINGS[kind.Name] = STRENGTHS[index]
	WORDS[STRENGTHS[index]] = kind.Words
end

local current: Volcano? = nil
local random = Random.new()

--- Ends it for everyone at once.
local function finish()
	local volcano = current
	if not volcano then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	Blast.StopAll()
	Dangers.Forget(EFFECT)
	if volcano.Thread and volcano.Thread ~= coroutine.running() then
		task.cancel(volcano.Thread)
	end
end

--- Does what is due until it is over.
local function play(volcano: Volcano)
	local params = volcano.Params
	local _, _, over = Timeline.times(volcano.Kind)
	while true do
		local now = Workspace:GetServerTimeNow()
		local ends: number? = params.Ends
		local left = if ends then 1 - Timeline.smooth(0, Timeline.STOP, now - ends) else 1
		if now - params.At > over or left <= 0 then
			break
		end
		-- Whatever goes wrong with one person or copy, there has to be a next volcano.
		local worked, problem = pcall(volcano.Mountain.Step, volcano.Mountain, now - params.At, left)
		if not worked then
			warn(`[Keystone] The volcano ended early: {problem}`)
			break
		end
		task.wait(Mountain.TICK)
	end
	finish()
end

local function show(player: Player, volcano: Volcano)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, volcano.Params, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Volcano", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "volcano",
		Aliases = { "eruption" },
		Category = "Fun",
		Description = "Lets a volcano grow out of the ground and erupt. Its lava hurts, unless deadly is off.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "strength",
				Type = "option",
				Options = STRENGTHS,
				Also = SPELLINGS,
				Words = WORDS,
				Default = "2",
			},
			{
				Name = "target",
				Type = "player",
				Description = "Whom it grows next to. Nobody means in front of you",
				Optional = true,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "Lava and bombs hurt people who rank below you",
				Default = "yes",
			},
		},
		Undo = { States = { "Volcano", "Body" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: Player?, deadly: boolean)
			local strength = table.find(STRENGTHS, name) :: number
			if context.FromChat and strength > STRONGEST_IN_CHAT then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current and current.Params.Ends then
				context:Fail("The last volcano is still sinking. Try again in 3 seconds.", true)
			elseif current then
				context:Fail("There is a volcano already. Wait until it is over, or use stopvolcano.", true)
			end
			local owner = context.Executor
			local who = target or Viewer.Of(owner)
			local found = Characters.Get(who)
			if not found then
				context:Fail(Viewer.Missing(owner, who), true)
			end
			local parts = found :: Characters.Parts
			local look = parts.Root.CFrame.LookVector
			local place: Vector3? = nil
			local size = strength
			while size >= 1 do
				place = Mountain.Find(Timeline.KINDS[size], parts.Root.Position, look)
				if place then
					break
				end
				size -= 1
			end
			if not place then
				context:Fail(
					`There is no open, level ground for a volcano near {if who == owner
						then "you"
						else who.DisplayName}. Try it somewhere else.`,
					true
				)
			end
			local kind = Timeline.KINDS[size]
			local seed = random:NextInteger(1, 1000000)
			local at = Workspace:GetServerTimeNow()
			local mountain = Mountain.new({
				Position = place :: Vector3,
				Kind = kind,
				Seed = seed,
				Deadly = deadly,
				Owner = owner,
				Level = Permissions.GetRole(owner).Level,
			})
			local volcano: Volcano = {
				Params = {
					Position = place,
					At = at,
					Strength = size,
					Seed = seed,
					Bombs = mountain.Bombs,
				},
				Kind = kind,
				Mountain = mountain,
			}
			current = volcano
			local _, _, over = Timeline.times(kind)
			Dangers.Note(EFFECT, place :: Vector3, 1.2 * kind.Radius, over)
			for _, player in Players:GetPlayers() do
				show(player, volcano)
			end
			-- After that, since it ends at once if its first step goes wrong.
			volcano.Thread = task.spawn(play, volcano)
			local where = if who == owner then "near you" else `near {who.DisplayName}`
			return `A {kind.Name} volcano grows out of the ground {where} and erupts in {Timeline.ERUPT} seconds.{if size
					< strength
				then " There is no room for a larger one."
				else ""} {if deadly then "Its lava hurts people who rank below you." else "Nobody gets hurt."}`
		end,
	},
	{
		Name = "stopvolcano",
		Aliases = { "unvolcano" },
		Category = "Fun",
		Description = "Lets a volcano sink back into the ground right away.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			local volcano = current
			if not volcano or volcano.Params.Ends then
				context:Nothing("There is no volcano to stop.")
			end
			local params = (volcano :: Volcano).Params
			-- Whoever joins now is told as well.
			params.Ends = Workspace:GetServerTimeNow()
			for _, player in Players:GetPlayers() do
				if Effects.Has(player, EFFECT) then
					Network.Push(player, "effectData", { Name = EFFECT, Data = { Ends = params.Ends } })
				end
			end
			return "Stopped the volcano."
		end,
	},
} :: { Registry.Definition })
