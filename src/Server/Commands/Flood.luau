--!strict
--[[
	A flood that comes over the whole map as a wave, stands there, and runs off without a trace, for everyone in the server.

	The server says where, when and how high, and Services/Surges runs it. Each device plays the same show by the shared clock,
	from Client/Effects/Flood, and lets the water take its player along. So nothing is drawn here, whoever joins in the middle
	sees the right moment, and neither the terrain nor anything else on the map is ever changed.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Surges = require(Server.Services.Surges)
local Timeline = require(Server.Parent.Shared.FloodTimeline)
local Viewer = require(Server.Services.Viewer)
local Water = require(Server.Services.Water)

type Context = Registry.Context
local EFFECT = "Flood"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- Studs over the ground, and seconds for which the water is high.
local LOWEST, HIGHEST, USUAL = 6, 60, "18"
local SHORTEST, LONGEST, LASTS = 5, 60, "30"
--- The highest that can be started from the chat, where nobody is asked first.
local HIGHEST_IN_CHAT = 30
--- Studs before the middle at which the wave begins, at least and at most, and how far beyond the last person.
local REACH, BEYOND = NumberRange.new(450, 1000), 120
--- How far the way of the wave is off from straight at whoever runs it, in radians at most.
local ASIDE = 0.25

local random = Random.new()

return Registry.AllowUnattended({
	{
		Name = "flood",
		Category = "Fun",
		Description = "Lets a wave flood the whole map. It sweeps people away, they swim, and the water runs off again.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "height",
				Type = "number",
				Description = "Studs that the water rises over the ground",
				Default = USUAL,
				Min = LOWEST,
				Max = HIGHEST,
			},
			{
				Name = "seconds",
				Type = "number",
				Description = "How long the water stays high",
				Default = LASTS,
				Min = SHORTEST,
				Max = LONGEST,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "The wave, what it throws people against and drowning hurt people who rank below you",
				Default = "yes",
			},
		},
		Undo = { States = { "Flood", "Body" }, ForEveryone = true },
		Run = function(context: Context, height: number, seconds: number, deadly: boolean)
			if context.FromChat and height > HIGHEST_IN_CHAT then
				context:Fail(
					`From the chat the water can rise {HIGHEST_IN_CHAT} studs. Use the command bar for more, which asks first.`,
					true
				)
			end
			local busy = Surges.WhyBusy()
			if busy then
				context:Fail(busy, true)
			end
			local owner = context.Executor
			local who = Viewer.Of(owner)
			local found = Characters.Get(who)
			if not found then
				context:Fail(Viewer.Missing(owner, who), true)
			end
			local root = (found :: Characters.Parts).Root
			local ground = Water.FindGround(root.Position)
			if not ground then
				context:Fail(
					"There is no ground around you that water could stand on. Try it where the map is.",
					true
				)
			end
			local position = Vector3.new(root.Position.X, ground :: number, root.Position.Z)
			local look = root.CFrame.LookVector
			local seed = random:NextInteger(1, 1000000)
			local params: { [string]: any } = {
				Position = position,
				-- Towards whoever runs it, so that they see it come.
				Heading = math.atan2(-look.Z, -look.X) + random:NextNumber(-ASIDE, ASIDE),
				Height = height,
				Seconds = seconds,
				Reach = math.clamp(Water.Spread(position) + BEYOND, REACH.Min, REACH.Max),
				Seed = seed,
				At = Workspace:GetServerTimeNow(),
				Deadly = deadly,
			}
			local _, _, _, over = Timeline.times(params :: any)
			Surges.Begin({
				Effect = EFFECT,
				Called = "a flood",
				Stop = "stopflood",
				Params = params,
				Over = over,
				Water = Water.new({
					Flood = params :: any,
					Deadly = deadly,
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
				}),
			})
			local arrives = math.round(Timeline.WARN + params.Reach / Timeline.speed(params :: any))
			local rest = if deadly
				then "It hurts people who rank below you."
				else "It sweeps people away, but nobody gets hurt."
			return `A wave gets here in {arrives} seconds and the water rises {math.round(height)} studs. {rest}`
		end,
	},
	{
		Name = "stopflood",
		Aliases = { "unflood" },
		Category = "Fun",
		Description = "Lets the water of a flood run off right away.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not Surges.Stop(EFFECT) then
				context:Nothing("There is no flood to stop.")
			end
			return "The water runs off."
		end,
	},
} :: { Registry.Definition })
