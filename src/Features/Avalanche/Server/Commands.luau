--!strict
--[[
	Snow that breaks loose, thunders down a slope, and buries whoever is in its way up to the chest, for everyone in the server.

	The server looks for a slope near whoever it is for, says where it runs and how strong it is, and
	Services/Surge/Surges runs it. Each device plays the same one by the shared clock, from Client/Effects/Avalanche,
	and lets the snow take its player along. The map is never changed: the snow is only drawn, and melts.
]]

local Workspace = game:GetService("Workspace")

local Characters = require("@Server/Characters")
local Ground = require("@Server/Services/Ground")
local Land = require("@Server/Services/Surge/Land")
local Permissions = require("@Server/Permissions")
local Registry = require("@Server/Registry")
local Surges = require("@Server/Services/Surge/Surges")
local Timeline = require("@Features/Avalanche/Shared/AvalancheTimeline")
local Viewer = require("@Server/Services/Viewer")
local Water = require("@Server/Services/Surge/Water")

type Context = Registry.Context

local EFFECT = "Avalanche"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- The strongest that can be started from the chat, where nobody is asked first.
local STRONGEST_IN_CHAT = 4
local STRENGTHS = { "1", "2", "3", "4", "5" }
local WORDS = {
	["1"] = "Knocks people over",
	["2"] = "Sweeps people along",
	["3"] = "Buries people to the chest",
	["4"] = "Wider and faster",
	["5"] = "Covers houses in powder",
}
--- Studs before the middle at which it begins where there is no slope, and where it begins to get slower then.
local FROM, SLOWS = -520, -40
--- Studs before the middle at which it gets slower at the latest, for whoever stands on the slope.
local LATEST = -15
--- The longest way that it takes. A higher slope breaks loose in the middle.
local LONGEST = 640
--- How far its way is off from straight at whoever it is for, in radians at most, where no slope says so.
local ASIDE = 0.2

local random = Random.new()

return Registry.AllowUnattended({
	{
		Name = "avalanche",
		Aliases = { "snowslide" },
		Category = "Fun",
		Description = "Sends an avalanche down a slope nearby, or over flat ground without one. It sweeps people along and buries them to the chest.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{ Name = "strength", Type = "option", Options = STRENGTHS, Words = WORDS, Default = "3" },
			{
				Name = "target",
				Type = "player",
				Options = Land.SIDES,
				Description = "Whom it comes for, or the side that it comes from. Nobody means you, down the best slope",
				Optional = true,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "The snow and what it throws people against hurt people who rank below you",
				Default = "no",
			},
		},
		Undo = { States = { "Avalanche", "Body" }, ForEveryone = true },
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
			local hit = Ground.Cast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -300, 0))
			if not hit then
				context:Fail(
					"There is no ground below you that snow could run over. Try it where the map is.",
					true
				)
			end

			local position = (hit :: RaycastResult).Position
			local slope = Land.FindSlope(position, if side then Land.AngleOf(side) else nil)
			--- From where it comes, seen from the middle.
			local from: number
			if slope then
				from = slope.Angle
			elseif side then
				from = Land.AngleOf(side) :: number
			else
				-- Where they look, so that they see it come.
				local look = root.CFrame.LookVector
				from = math.atan2(look.Z, look.X) + random:NextNumber(-ASIDE, ASIDE)
			end
			local params: { [string]: any } = {
				Position = position,
				Heading = from + math.pi,
				Strength = strength,
				From = if slope then -math.min(slope.Top, LONGEST) else FROM,
				Slows = if slope then math.min(-slope.Foot, LATEST) else SLOWS,
				To = Timeline.kind(strength).Past,
				IsSlope = slope ~= nil,
				Ground = {},
				Seed = random:NextInteger(1, 1000000),
				At = Workspace:GetServerTimeNow(),
				Deadly = deadly,
			}
			params.Ground = Land.Survey(Timeline.surge(params :: any).Frame, strength, params.From, params.To)
			local surge = Timeline.surge(params :: any)
			Surges.Begin({
				Effect = EFFECT,
				Called = "an avalanche",
				Stop = "stopavalanche",
				Params = params,
				Over = surge.Over,
				Water = Water.Over({
					Surge = surge,
					Deadly = deadly,
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
				}),
			})
			local where = if slope
				then "comes down the slope"
				elseif side then `comes over the ground from the {side}, since there is no slope there,`
				else "comes over the ground, since there is no slope nearby,"
			local arrives = math.round(-surge.Since(0, 0, 0))
			local rest = if deadly
				then "It hurts people who rank below you."
				else "It buries people, but nobody gets hurt."
			return `An avalanche of strength {strength} {where} and gets here in {arrives} seconds. {rest}`
		end,
	},
	{
		Name = "stopavalanche",
		Aliases = { "unavalanche" },
		Category = "Fun",
		Description = "Lets the snow of an avalanche vanish right away, and frees whoever is in it.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not Surges.Stop(EFFECT) then
				context:Nothing("There is no avalanche to stop.")
			end
			return "The snow is gone."
		end,
	},
} :: { Registry.Definition })
