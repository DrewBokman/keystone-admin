--!strict
--- Dancing clones of players, which stay until somebody takes them away.

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Clones = require(Server.Services.Clones)
local Crowd = require(Server.Services.Crowd)
local Duration = require(Server.Parent.Shared.Duration)
local Format = require(Server.Format)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)

type Context = Registry.Context

--- The shortest time that clones can be asked to stay, in seconds.
local LEAST_SECONDS = 5
--- For whoever types a time where the number of clones goes.
local ADVICE = "For a time, write it after how many, as in clone bob 1 5m."

local function makeClones(context: Context, players: { Player }, count: number, seconds: number): string
	local most = Settings.Limits.Clones
	if count > most then
		context:Fail(`There can be at most {Format.Count(most, "clone")} in this server. {ADVICE}`)
	end
	local hosts: { Player } = {}
	CharacterActions.Each(context, CharacterActions.OnlyVisible(context, players), function(player)
		table.insert(hosts, player)
	end)
	local wanted = #hosts * count
	local shares, given = Crowd.Share(hosts, count, Clones.Room())
	if given == 0 then
		local now = Clones.Count()
		local there =
			`There {if now == 1 then "is" else "are"} {Format.Count(now, "clone")} in this server already`
		context:Fail(`{there}, which is the most. Make room with clearclones.`)
	end

	local options: Clones.Options = {
		Seconds = if seconds < math.huge then seconds else nil,
		Level = Permissions.GetRole(context.Executor).Level,
		MakerId = context.Executor.UserId,
	}
	local got: { Player } = {}
	local made, pending = 0, 0
	local without: { [string]: { Player } } = { avatar = {}, ground = {}, cleared = {}, removed = {} }
	for _, player in hosts do
		if shares[player] == 0 then
			continue
		end
		pending += 1
		task.spawn(function()
			local more, problem = Clones.Make(player, shares[player], options)
			made += more
			if more > 0 then
				table.insert(got, player)
			end
			if problem then
				table.insert(without[problem], player)
			end
			pending -= 1
		end)
	end
	while pending > 0 do
		task.wait()
	end

	local problems: { string } = {}
	if #without.avatar > 0 then
		table.insert(
			problems,
			`The avatar of {Format.Players(without.avatar)} could not be copied. Try again in a moment.`
		)
	end
	if #without.ground > 0 then
		local room = if made > 0 then "no more room" else "no room"
		table.insert(
			problems,
			`There is {room} on the ground near {Format.Players(without.ground)}. Try it somewhere else.`
		)
	end
	if #without.cleared > 0 then
		table.insert(problems, "Somebody took clones away while they were being made.")
	end
	if #without.removed > 0 then
		table.insert(
			problems,
			`Something in this game takes clones of {Format.Players(without.removed)} away. Its scripts may remove unknown characters.`
		)
	end
	if made == 0 then
		context:Fail(table.concat(problems, " "))
	end
	if given < wanted then
		local room = `There is only room for {Format.Count(most, "clone")} in this server`
		table.insert(problems, 1, `{room}, so it is {given} instead of {wanted}. Make room with clearclones.`)
	end
	for _, problem in problems do
		context:Reply(problem, "warning")
	end

	local what = if made == 1 then "a dancing clone" else `{made} dancing clones`
	local ends = if options.Seconds
		then ` for {Duration.Format(seconds)}.`
		else `. {if made == 1 then "It stays" else "They stay"} until you use clearclones.`
	return `Made {what} of {Format.Players(got)}{ends}`
end

local function clearClones(context: Context, people: Crowd.People?): string
	local gone, kept = Clones.Clear(context.Executor, if people then people.ById else nil)
	local stay = Crowd.DescribeKept(kept, "clone")
	if gone == 0 then
		if kept > 0 then
			context:Fail(stay)
		end
		context:Nothing(if people then `There is no clone of {people.Label}.` else "There are no clones.")
	end
	if kept > 0 then
		context:Reply(stay, "warning")
	end
	return `Took away {Format.Count(gone, "clone")}{if people then ` of {people.Label}` else ""}.`
end

local definitions: { Registry.Definition } = {
	{
		Name = "clone",
		Category = "Fun",
		Description = "Makes dancing clones of players that stay. Tools such as the gravity gun and the rocket launcher work on them.",
		Args = {
			{
				Name = "players",
				Type = "players",
				Description = "Whom they look like, and next to whom they appear",
				Default = "me",
			},
			{
				Name = "count",
				Type = "integer",
				Description = "How many for each player",
				Default = "1",
				Min = 1,
				Max = Clones.AT_ONCE,
				Advice = ADVICE,
			},
			{
				Name = "duration",
				Type = "duration",
				Description = "Such as 10m or 2h, or perm until clearclones",
				Default = "perm",
				Min = LEAST_SECONDS,
			},
		},
		Undo = { "Clones" },
		Run = makeClones,
	},
	{
		Name = "clearclones",
		Aliases = { "unclone" },
		Category = "Fun",
		Description = "Takes dancing clones away: those of some players, also of people who have left, or all.",
		Args = {
			{
				Name = "players",
				Type = Clones.PEOPLE,
				Description = "Whom they look like. Nobody means all clones",
				Optional = true,
			},
		},
		Undo = { Never = "Use clone to make new ones." },
		Run = clearClones,
	},
}

return Registry.AllowUnattended(definitions)
