--!strict
--[[
	A sandstorm for everyone in the server, in three strengths.

	The server chooses where it comes from and when, and lets the wind push whoever walks, see Services/Sand. Each device
	plays the same show by the shared clock, from Client/Effects/Sandstorm. Nobody gets hurt, and nothing on the map changes.
]]

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Registry = require(Server.Registry)
local Sand = require(Server.Services.Sand)
local Spectacle = require(Server.Services.Spectacle)
local Timeline = require(Server.Parent.Shared.SandstormTimeline)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context

--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 60
--- How far it comes from beside where somebody looks, in radians at most.
local ASIDE = 0.3

local random = Random.new()
local storm = Spectacle.new("Sandstorm", Timeline.STOP)

local STRENGTHS: { string } = {}
local WORDS: { [string]: string } = {}
for index, kind in Timeline.KINDS do
	STRENGTHS[index] = kind.Name
	WORDS[kind.Name] = kind.Words
end
local SPELLINGS = {
	["1"] = "light",
	["2"] = "strong",
	["3"] = "extreme",
	weak = "light",
	medium = "strong",
	haboob = "extreme",
}

--- Where the wind blows to: towards somebody, from about where they look, so that they see the wall come.
local function headingFor(parts: Characters.Parts): Vector3
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local way: Vector3 = CFrame.Angles(0, random:NextNumber(-ASIDE, ASIDE), 0):VectorToWorldSpace(-look)
	return way
end

return Registry.AllowUnattended({
	{
		Name = "sandstorm",
		Aliases = { "duststorm", "haboob" },
		Category = "Fun",
		Description = "Sends a wall of sand over the map. Nobody sees far in it, and walking against the wind is slow. Nobody gets hurt.",
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "strength",
				Type = "option",
				Options = STRENGTHS,
				Also = SPELLINGS,
				Words = WORDS,
				Default = "strong",
			},
			{
				Name = "target",
				Type = "player",
				Description = "Who sees it come. Nobody means you",
				Optional = true,
			},
			{
				Name = "seconds",
				Type = "number",
				Description = "How long you are in the middle of it",
				Default = Timeline.USUAL,
				Min = Timeline.SHORTEST,
				Max = Timeline.LONGEST,
			},
		},
		Undo = { States = { "Sandstorm" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: Player?, seconds: number)
			if storm:IsOn() then
				context:Fail(
					"There is a sandstorm already. Wait until it is over, or use stopsandstorm.",
					true
				)
			end
			local owner = context.Executor
			local viewer = target or Viewer.Of(owner)
			local found = Characters.Get(viewer)
			if not found then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local parts = found :: Characters.Parts
			local params: Timeline.Storm = {
				Heading = headingFor(parts),
				Place = parts.Root.Position,
				Seconds = seconds,
				Strength = table.find(STRENGTHS, name) :: number,
				Seed = random:NextInteger(1, 1000000),
			}
			local _, over = Timeline.times(seconds)
			storm:Start(params :: any, over, {
				Every = Sand.TICK,
				Step = function(t, left)
					Sand.Look(params, t, left)
				end,
				Done = Sand.Calm,
			})
			local where = if viewer == owner then "you" else viewer.DisplayName
			return `A wall of sand gets to {where} in {math.round(Timeline.ARRIVES)} seconds and lasts about {math.round(
				seconds
			)}. Nobody gets hurt.`
		end,
	},
	{
		Name = "stopsandstorm",
		Aliases = { "unsandstorm" },
		Category = "Fun",
		Description = "Lets a sandstorm clear up.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not storm:Stop() then
				context:Nothing("There is no sandstorm to stop.")
			end
			return "The sandstorm clears up."
		end,
	},
} :: { Registry.Definition })
