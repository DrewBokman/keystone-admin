--!strict
--[[
	An earthquake for everyone in the server, from 1 to 9 like a magnitude.

	The server says where, when and how strong, and Services/Tremor does what happens to people and to loose things. Each
	device then plays the same one by the shared clock, from Client/Effects/Earthquake, so nothing is drawn here, and whoever
	joins in the middle feels the right moment. Nothing on the map is ever changed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Dangers = require(Server.Services.Dangers)
local Effects = require(Server.Effects)
local Ground = require(Server.Services.Ground)
local Network = require(Server.Network)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Timeline = require(Server.Parent.Shared.QuakeTimeline)
local Tremor = require(Server.Services.Tremor)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context
type Quake = {
	--- What devices get. Client/Effects/Earthquake describes it.
	Params: { [string]: any },
	Tremor: Tremor.Tremor,
	--- Seconds until it is still, and until nothing is left.
	Still: number,
	Over: number,
	Thread: thread?,
}

local EFFECT = "Earthquake"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 90
--- The strongest that can be started from the chat, where nobody is asked first.
local STRONGEST_IN_CHAT = 6
--- How far in front of someone the middle is, in studs, for the weakest and for each one stronger: the wider it opens the
--- farther away it has to be to be seen. Where there is no ground, closer.
local AHEAD, FARTHER = 18, 2
local CLOSER = { 1, 0.6, 0.3, 0 }
--- The crack runs across the way that they look, but at an angle of so many degrees, so that they see along it.
local ASKEW = NumberRange.new(28, 48)
--- Studs around the middle from which bots run.
local SCARES = 70

local STRENGTHS: { string } = {}
local WORDS: { [string]: string } = {}
for index, kind in Timeline.KINDS do
	STRENGTHS[index] = tostring(index)
	WORDS[STRENGTHS[index]] = kind.Words
end

local current: Quake? = nil
local random = Random.new()

--- Ends it for everyone at once.
local function finish()
	local quake = current
	if not quake then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	Dangers.Forget(EFFECT)
	quake.Tremor:Finish()
	if quake.Thread and quake.Thread ~= coroutine.running() then
		task.cancel(quake.Thread)
	end
end

--- Does what is due until it is over.
local function play(quake: Quake)
	local params, tremor = quake.Params, quake.Tremor
	local at: number = params.At
	-- Whatever goes wrong with one thing or person, the rest has to be put back, and there has to be a next earthquake.
	local worked, problem = pcall(function()
		tremor:Gather()
		while true do
			local t = Workspace:GetServerTimeNow() - at
			if t > quake.Still then
				break
			end
			tremor:Step(t)
			task.wait(Tremor.TICK)
		end
	end)
	if not worked then
		warn(`[Keystone] The earthquake shakes nobody any more: {problem}`)
	end
	-- While the cracks close.
	tremor:Finish()
	task.wait(at + quake.Over - Workspace:GetServerTimeNow())
	finish()
end

local function show(player: Player, quake: Quake)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, quake.Params, true)
end

--- Where the middle is and at which angle the crack runs through it: in front of someone.
local function choose(parts: Characters.Parts, strength: number): (Vector3, number)
	local position = parts.Root.Position
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local askew = math.rad(random:NextNumber(ASKEW.Min, ASKEW.Max))
		* if random:NextNumber() < 0.5 then -1 else 1
	local heading = math.atan2(look.Z, look.X) + askew
	for _, share in CLOSER do
		local place = Ground.Find(position + look * share * (AHEAD + FARTHER * strength))
		if place then
			return place, heading
		end
	end
	return position - Vector3.new(0, 3, 0), heading
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Earthquake", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "earthquake",
		Aliases = { "quake" },
		Category = "Fun",
		Description = "Shakes the whole server. From 5 on the ground cracks, and from 6 on people stumble. Nobody gets hurt.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{ Name = "strength", Type = "option", Options = STRENGTHS, Words = WORDS, Default = "6" },
			{
				Name = "target",
				Type = "player",
				Description = "In front of whom the ground cracks. Nobody means in front of you",
				Optional = true,
			},
		},
		Undo = { States = { "Earthquake", "Body" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: Player?)
			local strength = table.find(STRENGTHS, name) :: number
			if context.FromChat and strength > STRONGEST_IN_CHAT then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current and not current.Params.Ends then
				context:Fail(
					"There is an earthquake already. Wait until it is over, or use stopearthquake.",
					true
				)
			end
			local owner = context.Executor
			local viewer = target or Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local position, heading = choose(parts :: Characters.Parts, strength)
			-- One that was stopped may still fade.
			finish()
			local seed = random:NextInteger(1, 1000000)
			local still, _, over = Timeline.times(strength, Timeline.shocks(strength, seed))
			local quake: Quake = {
				Params = {
					Position = position,
					At = Workspace:GetServerTimeNow(),
					Strength = strength,
					Heading = heading,
					Seed = seed,
				},
				Tremor = Tremor.new({ Position = position, Strength = strength, Seed = seed }),
				Still = still,
				Over = over,
			}
			current = quake
			if Timeline.KINDS[strength].Length > 0 then
				Dangers.Note(EFFECT, position, SCARES, still)
			end
			for _, player in Players:GetPlayers() do
				show(player, quake)
			end
			quake.Thread = task.spawn(play, quake)
			local where = if Timeline.KINDS[strength].Length == 0
				then ""
				elseif viewer == owner then " The ground cracks in front of you."
				else ` The ground cracks in front of {viewer.DisplayName}.`
			local count = Timeline.KINDS[strength].Aftershocks
			local after = if count == 0
				then ""
				elseif count == 1 then " An aftershock follows."
				else ` {count} aftershocks follow.`
			return `An earthquake of strength {strength} begins: {Timeline.KINDS[strength].Words}.{where}{after}`
		end,
	},
	{
		Name = "stopearthquake",
		Aliases = { "unearthquake", "stopquake" },
		Category = "Fun",
		Description = "Lets an earthquake calm down right now, and the ground close.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			local quake = current
			if not quake or quake.Params.Ends then
				context:Nothing("There is no earthquake to stop.")
			end
			local stopped = quake :: Quake
			local params = stopped.Params
			-- Whoever joins now is told as well.
			params.Ends = Workspace:GetServerTimeNow()
			if stopped.Thread then
				task.cancel(stopped.Thread)
			end
			stopped.Tremor:Finish()
			Dangers.Forget(EFFECT)
			for _, player in Players:GetPlayers() do
				if Effects.Has(player, EFFECT) then
					Network.Push(player, "effectData", { Name = EFFECT, Data = { Ends = params.Ends } })
				end
			end
			stopped.Thread = task.delay(Timeline.STOP, finish)
			return "Stopped the earthquake."
		end,
	},
} :: { Registry.Definition })
