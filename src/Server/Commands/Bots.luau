--!strict
--- Bots that look like players and walk around by themselves, and those that fight each other.

local Teams = game:GetService("Teams")

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Army = require(Server.Services.Army)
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
local Targets = require(Server.Targets)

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
		local key = `{bot.UserId} {bot.Name} {bot.Maker} {bot.Doing}`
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

--- The fewest on each side that make a battle.
local FEWEST = 2

-- One side of a battle: a team of the experience by its name, or a color. Gives an Army.Side, whose name is empty for a color without one.
Arguments.Define("army", {
	Parse = function(executor, text, spec)
		local lowered = string.lower(text)
		local team = Targets.FindTeam(text)
		local color = assert(Arguments.Get("color"), "there are no colors")
		local isColor, value = color.Parse(executor, text, spec)
		-- "red" is the color unless there is a team with just that name.
		if team and (string.lower(team.Name) == lowered or not isColor) then
			return true, { Name = team.Name, Color = team.TeamColor.Color } :: Army.Side
		elseif isColor then
			local name = if string.match(lowered, "^%a+$")
				then string.gsub(lowered, "^%l", string.upper)
				else ""
			return true, { Name = name, Color = value } :: Army.Side
		end
		return false, `{spec.Name} needs a color such as red or #3366FF, or the name of a team, not "{text}".`
	end,
	List = function()
		local color = assert(Arguments.Get("color"), "there are no colors")
		local names = if color.List then color.List(nil :: any) else {}
		for _, team in Teams:GetTeams() do
			if not table.find(names, string.lower(team.Name)) then
				table.insert(names, team.Name)
			end
		end
		return names
	end,
})

for _, signal in { Teams.ChildAdded, Teams.ChildRemoved } do
	signal:Connect(function()
		Arguments.ListChanged:Fire("army")
	end)
end

--- How different two colors are, from 0 to about 1.7.
local function differenceOf(a: Color3, b: Color3): number
	return Vector3.new(a.R - b.R, a.G - b.G, a.B - b.B).Magnitude
end

local function sendArmies(
	context: Context,
	first: Army.Side,
	second: Army.Side,
	count: number,
	target: Player
): string
	if differenceOf(first.Color, second.Color) < 0.2 then
		context:Fail("Nobody could tell the armies apart. Choose two different colors.")
	end
	local most = Settings.Limits.Bots // 2
	if count > most then
		context:Fail(
			`Each army can have {Format.Count(most, "soldier")} at most, because soldiers are bots and there is a limit for those.`
		)
	end
	local room = Bots.Room() // 2
	if room < FEWEST and not Army.IsOn() then
		context:Fail("There are too many bots in this server for a battle. Make room with clearbots.")
	end
	CharacterActions.OnlyVisible(context, { target })
	local executor = context.Executor
	local sides = table.clone({ first, second })
	for index, name in { "The first army", "The second army" } do
		if sides[index].Name == "" then
			sides[index] = { Name = name, Color = sides[index].Color }
		end
	end
	local problem, given = Army.Start({
		Sides = sides,
		Count = math.min(count, room),
		Target = target,
		MakerId = executor.UserId,
		Maker = executor.DisplayName,
		Level = Permissions.GetRole(executor).Level,
	})
	if problem or not given then
		context:Fail(problem or "The armies couldn't line up. Try again in a moment.")
	end
	local each = given :: number
	if each < count then
		context:Reply(
			`There is only room for {Format.Count(each, "soldier")} on each side here, not {count}.`,
			"warning"
		)
	end
	local names = `{sides[1].Name} and {sides[2].Name}`
	return `{names} fight next to {target.DisplayName}, {Format.Count(each, "soldier")} on each side.`
end

local definitions: { Registry.Definition } = {
	{
		Name = "army",
		Aliases = { "battle", "armies" },
		Category = "Fun",
		Description = "Lets two armies of bots charge at each other while everybody watches. They hurt no player.",
		Args = {
			{
				Name = "first",
				Type = "army",
				Description = "The color of one army, or a team",
			},
			{
				Name = "second",
				Type = "army",
				Description = "The color of the other one",
			},
			{
				Name = "count",
				Type = "integer",
				Description = "Soldiers on each side. They count as bots",
				Default = "50",
				Min = FEWEST,
				Max = Bots.AT_ONCE // 2,
			},
			{
				Name = "target",
				Type = "player",
				Description = "Next to whom they fight, on the side that they look at",
				Default = "me",
			},
		},
		Undo = { "Army" },
		Run = sendArmies,
	},
	{
		Name = "stoparmy",
		Aliases = { "stoparmies", "stopbattle", "unarmy" },
		Category = "Fun",
		Description = "Takes both armies away, whoever is winning.",
		Undo = { Never = "A battle that was ended can't go on." },
		Run = function(context: Context)
			local count, isKept = Army.Stop(context.Executor)
			if not count then
				context:Nothing("No armies are fighting.")
			elseif isKept then
				context:Fail("The armies stay, because whoever sent them ranks above you.")
			end
			return "The armies are gone."
		end,
	},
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
