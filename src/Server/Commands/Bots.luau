--!strict
--- Bots that look like players and walk around by themselves.

local Server = script.Parent.Parent
local Bots = require(Server.Services.Bots)
local Characters = require(Server.Characters)
local Duration = require(Server.Parent.Shared.Duration)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)

type Context = Registry.Context

--- The shortest time that bots can be asked to stay, in seconds.
local LEAST_SECONDS = 10

--- Leaves out invisible players, whose bots would show where they are.
local function onlyVisible(context: Context, players: { Player }): { Player }
	local visible: { Player }, hidden: { Player } = {}, {}
	for _, player in players do
		table.insert(if Effects.Has(player, "Invisible") then hidden else visible, player)
	end
	if #hidden > 0 then
		local verb = if #hidden == 1 then "is" else "are"
		local reason = `{Format.Players(hidden)} {verb} invisible, and this would show where.`
		if #visible == 0 then
			context:Fail(reason)
		end
		context:Reply(reason, "warning")
	end
	return visible
end

local function makeBots(
	context: Context,
	players: { Player },
	count: number,
	behavior: any,
	seconds: number
): string
	local wanted = #players * count
	local visible = onlyVisible(context, players)
	if Bots.Room() <= 0 then
		context:Fail(
			`There are {Bots.MOST} bots in this server already, which is the most. Take some away with unbot.`
		)
	end
	local executor = context.Executor
	local made, pending = 0, #visible
	local got: { Player } = {}
	local problems: { string } = {}
	for _, player in visible do
		task.spawn(function()
			local more, problem = Bots.Add(player, {
				Count = count,
				Behavior = behavior,
				Seconds = if seconds < math.huge then seconds else nil,
				Level = Permissions.GetRole(executor).Level,
				Maker = executor.DisplayName,
			})
			made += more
			if more > 0 then
				table.insert(got, player)
			end
			if problem and not table.find(problems, problem) then
				table.insert(problems, problem)
			end
			pending -= 1
		end)
	end
	while pending > 0 do
		task.wait()
	end
	if made == 0 then
		context:Fail(problems[1] or "No bot could be made. Try again in a moment.")
	end
	if problems[1] then
		context:Reply(problems[1], "warning")
	elseif made < #visible * count and made < wanted then
		context:Reply(`There is only room for {Bots.MOST} bots in a server, so there are fewer.`, "warning")
	end
	local what = if made == 1 then "a bot that looks" else `{made} bots that look`
	local doing = if behavior == "follow"
		then `, and {if made == 1 then "follows" else "follow"} them`
		elseif behavior == "stay" then `, and {if made == 1 then "stays" else "stay"} there`
		else ""
	local ends = if seconds < math.huge
		then ` for {Duration.Format(seconds)}.`
		else ". Take them away with unbot."
	return `Made {what} like {Format.Players(got)}{doing}{ends}`
end

local definitions: { Registry.Definition } = {
	{
		Name = "bot",
		Category = "Fun",
		Description = "Makes bots that look like players and walk around by themselves, with a tag that says so.",
		Args = {
			{
				Name = "players",
				Type = "players",
				Description = "Whose look they get, and next to whom they appear",
				Default = "me",
			},
			{
				Name = "count",
				Type = "integer",
				Description = "How many for each player",
				Default = "1",
				Min = 1,
				Max = Bots.MOST,
			},
			{
				Name = "behavior",
				Type = "option",
				Options = { "wander", "follow", "stay" },
				Words = {
					wander = "Walk around and do what people do",
					follow = "Keep next to the player they look like",
					stay = "Stay where they are and look at people",
				},
				Default = "wander",
			},
			{
				Name = "duration",
				Type = "duration",
				Description = "Such as 10m or 2h, or perm until unbot",
				Default = "perm",
				Min = LEAST_SECONDS,
			},
		},
		Run = makeBots,
	},
	{
		Name = "unbot",
		Aliases = { "nobots" },
		Category = "Fun",
		Description = "Takes bots away: those that look like some players, or all. Not those that higher roles made.",
		Args = {
			{
				Name = "players",
				Type = "players",
				Description = "Whose look they have. Nobody means all bots",
				Optional = true,
				Scope = "any",
			},
		},
		Run = function(context: Context, players: { Player }?)
			local count, spared = Bots.Remove(players, Permissions.GetRole(context.Executor).Level)
			if spared > 0 then
				local verb, them = "were", "them"
				if spared == 1 then
					verb, them = "was", "it"
				end
				local reason =
					`{Format.Count(spared, "bot")} {verb} made by somebody who ranks above you. Ask them to take {them} away.`
				if count == 0 then
					context:Fail(reason)
				end
				context:Reply(reason, "warning")
			elseif count == 0 then
				context:Nothing(
					if players
						then `There is no bot that looks like {Format.Players(players)}.`
						else "There are no bots."
				)
			end
			return `Took away {Format.Count(count, "bot")}.`
		end,
	},
	{
		Name = "bots",
		Category = "Fun",
		Description = "Lists the bots in this server and what they are doing.",
		Run = function(context: Context)
			local own = Characters.Get(context.Executor)
			local now = os.clock()
			local rows = {}
			for _, bot in Bots.GetAll() do
				local details = { bot.Doing }
				if own and bot.Place then
					local studs = math.round((bot.Place - own.Root.Position).Magnitude)
					table.insert(details, `{Format.Count(studs, "stud")} from you`)
				end
				table.insert(details, `made by {bot.Maker}`)
				if bot.EndsAt < math.huge then
					local left = math.max(math.ceil(bot.EndsAt - now), 1)
					table.insert(details, `{Duration.Format(left)} left`)
				end
				table.insert(rows, { Label = bot.Name, Detail = table.concat(details, ", ") })
			end
			Network.ShowList(context.Executor, {
				Title = "Bots",
				Rows = rows,
				Empty = "There are no bots. Make one with the command bot.",
			})
			return nil
		end,
	},
}

return Registry.AllowUnattended(definitions)
