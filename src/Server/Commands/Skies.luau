--!strict
--[[
	Shows in the sky, for everyone in the server and only to look at: an eclipse of the sun and an aurora.

	The server chooses when, for how long and the seed, and at which time of day it is seen, from what its own Lighting has.
	Each device then plays it by the shared clock, from Client/Effects/Eclipse and Aurora, and holds the time of day and the light
	for itself. So nothing of the game's is changed here, and nothing has to be put back.
]]

local Lighting = game:GetService("Lighting")

local Server = script.Parent.Parent
local AuroraTimeline = require(Server.Parent.Shared.AuroraTimeline)
local EclipseTimeline = require(Server.Parent.Shared.EclipseTimeline)
local Effects = require(Server.Effects)
local Registry = require(Server.Registry)
local Spectacle = require(Server.Services.Spectacle)
local Wonders = require(Server.Services.Wonders)

type Context = Registry.Context

--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 30
--- Seconds between two looks at the time of day, and hours by which nobody but a command or a script moves it meanwhile.
local EVERY, JUMP = 0.5, 0.5
--- How high over the horizon bots look for the aurora, in radians, and the part of them that stops for it.
local AURORA_HEIGHT, AURORA_SHARE = 0.6, 0.45
--- What hides the sky, and what is said about it.
local HIDDEN = {
	{ Effect = "Weather", Words = "The clouds hide it until you use clearweather." },
	{ Effect = "Sandstorm", Words = "Nobody sees it until the sandstorm is over." },
}

local STYLE_WORDS: { [string]: string } = {
	green = "green with violet edges",
	violet = "violet and pink",
	red = "deep red, very high",
	blue = "blue and turquoise",
	rainbow = "each curtain in another color",
	storm = "bright and fast, also over your head",
	calm = "a quiet green arc",
}
--- What else people type for them.
local STYLE_SPELLINGS: { [string]: string } = {
	purple = "violet",
	pink = "violet",
	teal = "blue",
	cyan = "blue",
	colorful = "rainbow",
	strong = "storm",
	arc = "calm",
}

local random = Random.new()
local eclipse = Spectacle.new("Eclipse", EclipseTimeline.STOP)
local aurora = Spectacle.new("Aurora", AuroraTimeline.STOP)

local function isNight(clock: number): boolean
	return clock > 18 or clock < 6
end

--- Returns what says whether a script of the game has just made it day or night, against a show for which it has to be the other
--- one. Commands say so themselves.
local function newWatch(wantsNight: boolean): () -> boolean
	local last = Lighting.ClockTime
	return function()
		local now = Lighting.ClockTime
		local by = math.abs((now - last + 12) % 24 - 12)
		last = now
		return by > JUMP and isNight(now) ~= wantsNight
	end
end

--- What to add to an answer when something hides the sky from whoever asked.
local function hiddenBy(player: Player): string
	for _, one in HIDDEN do
		if Effects.Has(player, one.Effect) then
			return ` {one.Words}`
		end
	end
	return ""
end

local function refuseIfOn(context: Context)
	if eclipse:IsOn() then
		context:Fail("There is an eclipse already. Wait until it is over, or use stopeclipse.", true)
	elseif aurora:IsOn() then
		context:Fail("There is an aurora already. Wait until it is over, or use stopaurora.", true)
	end
end

--- The way to the sun at a time of day, about as Roblox has it. Good enough to look there.
local function sunAt(clock: number): Vector3
	local angle = (clock - 6) / 12 * math.pi
	return Vector3.new(math.cos(angle), math.max(math.sin(angle), 0.1), 0.2).Unit
end

Spectacle.ClockSet:Connect(function(clock)
	if isNight(clock) then
		eclipse:Stop()
	else
		aurora:Stop()
	end
end)

return Registry.AllowUnattended({
	{
		Name = "eclipse",
		Aliases = { "solareclipse" },
		Category = "Fun",
		Description = "Lets the moon cover the sun. It gets dark, stars come out, and then it is day again. At night the sun comes up for it.",
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "seconds",
				Type = "number",
				Description = "How long the sun stays covered",
				Default = EclipseTimeline.USUAL,
				Min = EclipseTimeline.SHORTEST,
				Max = EclipseTimeline.LONGEST,
			},
		},
		Undo = { States = { "Eclipse" }, ForEveryone = true },
		Run = function(context: Context, seconds: number)
			refuseIfOn(context)
			-- What is left of one that was stopped would hold the light as well.
			aurora:Finish()
			local real = Lighting.ClockTime
			local clock = EclipseTimeline.clock(real, Lighting:GetSunDirection().Y)
			local _, second, third, _, over = EclipseTimeline.times(seconds)
			local isTurned = newWatch(false)
			local way = sunAt(clock)
			eclipse:Start(
				{
					Seconds = seconds,
					Clock = clock,
					Seed = random:NextInteger(1, 1000000),
				},
				over,
				{
					Every = EVERY,
					Step = function(t)
						if isTurned() then
							eclipse:Stop()
						elseif t > second - 6 and t < third + 2 and eclipse:IsOn() then
							Wonders.Show("Eclipse", way, 2 * EVERY + 0.5, 1)
						end
					end,
					Done = function()
						Wonders.Forget("Eclipse")
					end,
				}
			)
			local rise = if isNight(real) then "The sun comes up. " else ""
			return `{rise}The moon covers the sun in {math.round(second)} seconds, for {math.round(seconds)} seconds.{hiddenBy(
				context.Executor
			)}`
		end,
	},
	{
		Name = "stopeclipse",
		Aliases = { "uneclipse" },
		Category = "Fun",
		Description = "Ends an eclipse and gives everyone the light back.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not eclipse:Stop() then
				context:Nothing("There is no eclipse to stop.")
			end
			return "The sun comes back."
		end,
	},
	{
		Name = "aurora",
		Aliases = { "northernlights" },
		Category = "Fun",
		Description = "Lights up the northern sky with an aurora. By day it gets night for it, and day again afterwards.",
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "style",
				Type = "option",
				Options = AuroraTimeline.STYLES,
				Also = STYLE_SPELLINGS,
				Words = STYLE_WORDS,
				Default = AuroraTimeline.STYLES[1],
			},
			{
				Name = "seconds",
				Type = "number",
				Description = "How long it is there",
				Default = AuroraTimeline.USUAL,
				Min = AuroraTimeline.SHORTEST,
				Max = AuroraTimeline.LONGEST,
			},
		},
		Undo = { States = { "Aurora" }, ForEveryone = true },
		Run = function(context: Context, style: string, seconds: number)
			refuseIfOn(context)
			eclipse:Finish()
			local real = Lighting.ClockTime
			local clock = AuroraTimeline.clock(real)
			local isTurned = newWatch(true)
			local gone = AuroraTimeline.DUSK + seconds - AuroraTimeline.GOES
			local way = Vector3.new(0, math.sin(AURORA_HEIGHT), -math.cos(AURORA_HEIGHT))
			aurora:Start(
				{
					Style = style,
					Seconds = seconds,
					Clock = clock,
					Seed = random:NextInteger(1, 1000000),
				},
				AuroraTimeline.over(seconds),
				{
					Every = EVERY,
					Step = function(t)
						if isTurned() then
							aurora:Stop()
						elseif t > AuroraTimeline.DUSK + 2 and t < gone and aurora:IsOn() then
							Wonders.Show("Aurora", way, 2 * EVERY + 0.5, AURORA_SHARE)
						end
					end,
					Done = function()
						Wonders.Forget("Aurora")
					end,
				}
			)
			local dusk = if clock ~= real then "It gets night. " else ""
			return `{dusk}Look north: an aurora comes up, for {math.round(seconds)} seconds.{hiddenBy(
				context.Executor
			)}`
		end,
	},
	{
		Name = "stopaurora",
		Aliases = { "unaurora" },
		Category = "Fun",
		Description = "Lets an aurora fade, and gives everyone the time of day back.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not aurora:Stop() then
				context:Nothing("There is no aurora to stop.")
			end
			return "The aurora fades."
		end,
	},
} :: { Registry.Definition })
