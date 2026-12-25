--!strict
--- Bots that look like players and walk around by themselves.

local Server = script.Parent.Parent
local Bots = require(Server.Services.Bots)
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Crowd = require(Server.Services.Crowd)
local Duration = require(Server.Parent.Shared.Duration)
local Format = require(Server.Format)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)

type Context = Registry.Context

--- The shortest time that bots can be asked to stay, in seconds.
local LEAST_SECONDS = 10
--- With more bots than this the list has one line for all that are the same.
local LISTED = 100
--- For whoever types a time where the number of bots goes.
local ADVICE = "For a time, write it after how many and what they do, as in bot bob 1 wander 5m."

local function makeBots(
	context: Context,
	players: { Player },
	count: number,
	behavior: any,
	seconds: number
): string
	local most = Settings.Limits.Bots
	if count > most then
		context:Fail(`There can be at most {Format.Count(most, "bot")} in this server. {ADVICE}`)
	end
	local hosts = CharacterActions.OnlyVisible(context, players)
	local wanted = #hosts * count
	local shares, given = Crowd.Share(hosts, count, Bots.Room())
	if given == 0 then
		local now = Bots.Count()
		local there =
			`There {if now == 1 then "is" else "are"} {Format.Count(now, "bot")} in this server already`
		context:Fail(`{there}, which is the most. Make room with clearbots.`)
	end
	local executor = context.Executor
	local made, pending = 0, 0
	local got: { Player } = {}
	local problems: { string } = {}
	for _, player in hosts do
		if shares[player] == 0 then
			continue
		end
		pending += 1
		task.spawn(function()
			local more, problem = Bots.Make(player, {
				Count = shares[player],
				Behavior = behavior,
				Seconds = if seconds < math.huge then seconds else nil,
				Level = Permissions.GetRole(executor).Level,
				MakerId = executor.UserId,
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
	if given < wanted then
		local room = `There is only room for {Format.Count(most, "bot")} in this server`
		table.insert(problems, 1, `{room}, so it is {given} instead of {wanted}. Make room with clearbots.`)
	end
	for _, problem in problems do
		context:Reply(problem, "warning")
	end
	local what = if made == 1 then "a bot that looks" else `{made} bots that look`
	local doing = if behavior == "follow"
		then `, and {if made == 1 then "follows" else "follow"} them`
		elseif behavior == "stay" then `, and {if made == 1 then "stays" else "stay"} there`
		else ""
	local ends = if seconds < math.huge
		then ` for {Duration.Format(seconds)}.`
		else ". Take them away with clearbots."
	return `Made {what} like {Format.Players(got)}{doing}{ends}`
end

local function clearBots(context: Context, people: Crowd.People?): string
	local gone, kept = Bots.Clear(context.Executor, if people then people.ById else nil)
	local stay = Crowd.DescribeKept(kept, "bot")
	if gone == 0 then
		if kept > 0 then
			context:Fail(stay)
		end
		context:Nothing(
			if people then `There is no bot that looks like {people.Label}.` else "There are no bots."
		)
	end
	if kept > 0 then
		context:Reply(stay, "warning")
	end
	return `Took away {Format.Count(gone, "bot")}.`
end

type Row = { Label: string, Detail: string? }

--- One line for each bot.
local function listEach(context: Context, bots: { Bots.Report }): { Row }
	local own = Characters.Get(context.Executor)
	local now = os.clock()
	local rows: { Row } = {}
	for _, bot in bots do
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
	return rows
end

--- One line for all that look the same, do the same and were made by the same person.
local function listTogether(bots: { Bots.Report }): { Row }
	type Group = { Count: number, Bot: Bots.Report }
	local groups: { Group }, byKey: { [string]: Group } = {}, {}
	for _, bot in bots do
		local key = `{bot.UserId} {bot.Maker} {bot.Doing}`
		local group = byKey[key]
		if not group then
			group = { Count = 0, Bot = bot }
			byKey[key] = group
			table.insert(groups, group)
		end
		(group :: Group).Count += 1
	end
	table.sort(groups, function(a: Group, b: Group)
		return a.Count > b.Count
	end)
	local rows: { Row } = {}
	for _, group in groups do
		table.insert(rows, {
			Label = if group.Count == 1 then group.Bot.Name else `{group.Bot.Name}, {group.Count} of them`,
			Detail = `{group.Bot.Doing}, made by {group.Bot.Maker}`,
		})
	end
	return rows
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
				Max = Bots.AT_ONCE,
				Advice = ADVICE,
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
				Description = "Such as 10m or 2h, or perm until clearbots",
				Default = "perm",
				Min = LEAST_SECONDS,
			},
		},
		Undo = { "Bots" },
		Run = makeBots,
	},
	{
		Name = "clearbots",
		Aliases = { "unbot", "nobots" },
		Category = "Fun",
		Description = "Takes bots away: those that look like some players, also people who have left, or all.",
		Args = {
			{
				Name = "players",
				Type = Bots.PEOPLE,
				Description = "Whose look they have. Nobody means all bots",
				Optional = true,
			},
		},
		Undo = { Never = "Use bot to make new ones." },
		Run = clearBots,
	},
	{
		Name = "bots",
		Category = "Fun",
		Description = "Lists the bots in this server and what they are doing.",
		Undo = "nothing",
		Run = function(context: Context)
			local bots = Bots.GetAll()
			Network.ShowList(context.Executor, {
				Title = if #bots > LISTED then `Bots: {#bots}` else "Bots",
				Rows = if #bots > LISTED then listTogether(bots) else listEach(context, bots),
				Empty = "There are no bots. Make one with the command bot.",
			})
			return nil
		end,
	},
}

return Registry.AllowUnattended(definitions)
