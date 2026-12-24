--!strict
--[[
	A show of fireworks for everyone in the server.

	The server only decides where it is, when it starts and its seed. Each device makes the same show of that by the
	shared clock, from Shared/FireworksShow and Client/Effects/Fireworks. So one message is enough, and whoever
	joins in the middle sees the rest. There is never more than one, because the flashes of two would add up to more
	than is safe for people with photosensitive epilepsy. Nobody is moved or hurt.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local Show = require(Server.Parent.Shared.FireworksShow)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context

local EFFECT = "Fireworks"
--- Studs in front of someone at which the mortars stand. From there the highest shell bursts about 30 degrees
--- above the horizon.
local AHEAD = 260
--- Ground this far above or below someone's feet still counts. Otherwise the mortars stand at their height, and so
--- they do where there is no ground.
local UNEVEN = 60

--- Height of the sun from which on it is day.
local DAWN = 0.08

local params: { [string]: any }? = nil
local ending: thread? = nil

--- Where the mortars stand for someone, and the angle of the way there.
local function placeFor(parts: Characters.Parts): (Vector3, number)
	local position = parts.Root.Position
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local place = position + look * AHEAD
	local hit = Workspace:Raycast(
		place + Vector3.new(0, UNEVEN, 0),
		Vector3.new(0, -2 * UNEVEN, 0),
		Readings.SolidParams()
	)
	return if hit then hit.Position else place - Vector3.new(0, 3, 0), math.atan2(look.X, look.Z)
end

local function show(player: Player, current: { [string]: any })
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, current, true)
end

--- Ends it for everyone at once.
local function finish()
	params = nil
	local waiting = ending
	ending = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	if waiting and waiting ~= coroutine.running() then
		task.cancel(waiting)
	end
end

Players.PlayerAdded:Connect(function(player)
	if params then
		show(player, params)
	end
end)

local random = Random.new()

return Registry.AllowUnattended({
	{
		Name = "fireworks",
		Category = "Fun",
		Description = "Shows fireworks in the sky, for everyone to see.",
		Args = {
			{
				Name = "target",
				Type = "player",
				Description = "In front of whom. Nobody means in front of you",
				Optional = true,
			},
			{
				Name = "length",
				Type = "option",
				Options = Show.LENGTH_NAMES,
				Description = "About 35, 60 or 95 seconds",
				Default = "medium",
			},
			{
				Name = "style",
				Type = "option",
				Options = Show.STYLES,
				Description = "What bursts: a mix, or only one kind",
				Default = "classic",
			},
		},
		Run = function(context: Context, target: Player?, length: string, style: string)
			if params then
				context:Fail(
					"There are fireworks already. Wait until they are over, or use stopfireworks.",
					true
				)
			end
			local viewer = target or Viewer.Of(context.Executor)
			local isOther = viewer ~= context.Executor
			-- They would show everybody where to look. Only those who may find them get this far, since a target has to
			-- be below the role of whoever runs this.
			if isOther and Effects.Has(viewer, "Invisible") then
				context:Fail(`{viewer.DisplayName} is invisible.`, true)
			end
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(context.Executor, viewer), true)
			end
			local position, heading = placeFor(parts :: Characters.Parts)
			local current = {
				Position = position,
				Heading = heading,
				At = Workspace:GetServerTimeNow() + Show.LEAD,
				Seed = random:NextInteger(1, 1000000),
				Length = length,
				Style = style,
			}
			params = current
			local seconds = Show.LEAD + Show.duration(Show.compose(current.Seed, length, style))
			ending = task.delay(seconds, finish)
			for _, player in Players:GetPlayers() do
				show(player, current)
			end
			local answer = `Fireworks start in front of {if isOther then viewer.DisplayName else "you"}.`
			answer ..= ` They last about {math.round(seconds / 5) * 5} seconds.`
			return if Lighting:GetSunDirection().Y > DAWN
				then `{answer} They look best at night, which "time 0" makes it.`
				else answer
		end,
	},
	{
		Name = "stopfireworks",
		Aliases = { "unfireworks" },
		Category = "Fun",
		Description = "Ends the fireworks, which fade within a moment.",
		Run = function(context: Context)
			if not params then
				context:Nothing("There are no fireworks to stop.")
			end
			finish()
			return "Stopped the fireworks."
		end,
	},
} :: { Registry.Definition })
