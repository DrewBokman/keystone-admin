--!strict
--[[
	One huge wave that is seen from far away, breaks over the map, and pulls back out, for everyone in the server.

	The server says from where, when and how strong, and Services/Surge/Surges runs it. Each device plays the same wave
	by the shared clock, from Client/Effects/Tsunami, and lets the water take its player along, just as a flood does.
	Neither the terrain nor anything else on the map is ever changed.
]]

local Workspace = game:GetService("Workspace")

local Characters = require("@Server/Characters")
local Land = require("@Server/Services/Surge/Land")
local Permissions = require("@Server/Permissions")
local Registry = require("@Server/Registry")
local Surges = require("@Server/Services/Surge/Surges")
local Timeline = require("@Features/Tsunami/Shared/TsunamiTimeline")
local Viewer = require("@Server/Services/Viewer")
local Water = require("@Server/Services/Surge/Water")

type Context = Registry.Context

local EFFECT = "Tsunami"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- The strongest that can be started from the chat, where nobody is asked first.
local STRONGEST_IN_CHAT = 4
local STRENGTHS = { "1", "2", "3", "4", "5" }
local WORDS = {
	["1"] = "To the knees",
	["2"] = "Over your head",
	["3"] = "Up to the second floor",
	["4"] = "Over small houses",
	["5"] = "Over the roofs",
}
--- Studs before the middle at which the wave begins, at least and at most, and how far beyond the last person.
local REACH, BEYOND = NumberRange.new(820, 1100), 400
--- Studs that somebody can be below the surface of the sea around them.
local WADES = 8
--- How far its way is off from straight at whoever it is for, in radians at most, where there is no sea that says so.
local ASIDE = 0.2

local random = Random.new()

return Registry.AllowUnattended({
	{
		Name = "tsunami",
		Aliases = { "tidalwave" },
		Category = "Fun",
		Description = "Sends one huge wave over the map that everyone sees coming. It carries people away and pulls back out.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{ Name = "strength", Type = "option", Options = STRENGTHS, Words = WORDS, Default = "3" },
			{
				Name = "target",
				Type = "player",
				Options = Land.SIDES,
				Description = "Whom it comes for, or the side that it comes from. Nobody means you, and from the sea if there is one",
				Optional = true,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "The wave, walls and drowning hurt people who rank below you",
				Default = "no",
			},
		},
		Undo = { States = { "Tsunami", "Body" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: (Player | string)?, deadly: boolean)
			local strength = table.find(STRENGTHS, name) :: number
			if context.FromChat and strength > STRONGEST_IN_CHAT then
				context:Fail(
					`From the chat it can be as strong as {STRONGEST_IN_CHAT}. Use the command bar for more, which asks first.`,
					true
				)
			end
			local busy = Surges.WhyBusy()
			if busy then
				context:Fail(busy, true)
			end
			local owner = context.Executor
			local side = if type(target) == "string" then target else nil
			local viewer = if target and not side then target :: Player else Viewer.Of(owner)
			local found = Characters.Get(viewer)
			if not found then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local root = (found :: Characters.Parts).Root
			local ground = Water.FindGround(root.Position)
			if not ground then
				context:Fail(
					"There is no ground around you that a wave could run over. Try it where the map is.",
					true
				)
			end

			local position = Vector3.new(root.Position.X, ground :: number, root.Position.Z)
			local sea = Land.FindSea(root.Position, if side then Land.AngleOf(side) else nil)
			if sea and sea.Height > position.Y and sea.Height < root.Position.Y + WADES then
				-- Around an island most of the ground is below the sea, but a wave comes on top of that.
				position = Vector3.new(position.X, sea.Height, position.Z)
			end
			--- From where it comes, seen from the middle.
			local from: number
			if side then
				from = Land.AngleOf(side) :: number
			elseif sea then
				from = sea.Angle
			else
				-- Where they look, so that they see it come.
				local look = root.CFrame.LookVector
				from = math.atan2(look.Z, look.X) + random:NextNumber(-ASIDE, ASIDE)
			end
			local params: { [string]: any } = {
				Position = position,
				Heading = from + math.pi,
				Strength = strength,
				Reach = math.clamp(Water.Spread(position) + BEYOND, REACH.Min, REACH.Max),
				Seed = random:NextInteger(1, 1000000),
				At = Workspace:GetServerTimeNow(),
				Deadly = deadly,
				-- Where the sea of the map begins and how high it is, so that it can draw back.
				Shore = if sea then -sea.Away else nil,
				Tide = if sea then sea.Height - position.Y else nil,
			}
			local surge = Timeline.surge(params :: any)
			Surges.Begin({
				Effect = EFFECT,
				Called = "a tsunami",
				Stop = "stoptsunami",
				Params = params,
				Over = surge.Over,
				Water = Water.Over({
					Surge = surge,
					Deadly = deadly,
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
				}),
			})
			local where = if side then ` from the {side}` elseif sea then " from the sea" else ""
			local arrives = math.round(-surge.Since(0, 0, 0))
			local rest = if deadly
				then "It hurts people who rank below you."
				else "It sweeps people away, but nobody gets hurt."
			return `A tsunami of strength {strength} comes{where} and gets here in {arrives} seconds. {rest}`
		end,
	},
	{
		Name = "stoptsunami",
		Aliases = { "untsunami" },
		Category = "Fun",
		Description = "Lets a tsunami run off right away.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not Surges.Stop(EFFECT) then
				context:Nothing("There is no tsunami to stop.")
			end
			return "The water runs off."
		end,
	},
} :: { Registry.Definition })
