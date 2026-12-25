--!strict
--[[
	Fun that moves people around or is for everyone, small games of chance, and polls.

	Whatever carries characters is in Services/Lift and Services/Conga. Nothing here harms anyone,
	and people keep control of their character or get it back within seconds.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Conga = require(Server.Services.Conga)
local Disguise = require(Server.Parent.Shared.Disguise)
local Duration = require(Server.Parent.Shared.Duration)
local Effects = require(Server.Effects)
local Filter = require(Server.Filter)
local Format = require(Server.Format)
local Lift = require(Server.Services.Lift)
local Moderation = require(Server.Services.Moderation)
local Network = require(Server.Network)
local Party = require(Server.Services.Party)
local Pieces = require(Server.Parent.Shared.Pieces)
local Poll = require(Server.Services.Poll)
local Registry = require(Server.Registry)
local Sounds = require(Server.Services.Sounds)
local Targets = require(Server.Targets)
local Travel = require(Server.Services.Travel)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context

--- Studs per second on the way up. Higher launches are faster.
local MIN_LAUNCH_SPEED = 60
local MAX_LAUNCH_SPEED = 150
local ROCKET_HEIGHT = 150
local ROCKET_SPEED = 60

--- Seconds between uses for what everyone may do, because others see it.
local GAME_COOLDOWN = 5
local MAX_GAME_TEXT = 150
local MAX_CHOICES = 20
local ANSWERS = {
	"Yes.",
	"Without a doubt.",
	"It looks good.",
	"Probably.",
	"I would count on it.",
	"Hard to say.",
	"Ask me again later.",
	"Only if you help a little.",
	"It could go either way.",
	"Better not.",
	"I don't think so.",
	"No.",
	"Not today.",
}

local POLL_SECONDS = 60
local MIN_OPTIONS = 2
--- As many as fit on a phone.
local MAX_OPTIONS = 6
local MAX_QUESTION = 120
local MAX_OPTION = 40
--- What the interface asks for one after the other.
local POLL_PIECES: { Types.ArgSpec } = {
	{
		Name = "question",
		Type = "text",
		Description = "What to ask. Alone it's a yes or no question",
		MaxLength = MAX_QUESTION,
	},
}
for index = 1, MAX_OPTIONS do
	table.insert(POLL_PIECES, {
		Name = `option {index}`,
		Type = "text",
		Description = `Something to vote for. A poll has {MIN_OPTIONS} to {MAX_OPTIONS} of them`,
		Optional = true,
		MaxLength = MAX_OPTION,
	})
end

local RANDOM = "random"
local random = Random.new()

--- What the anti-cheat allows people who slide or stumble, and for how long after it.
local STUMBLES: Effects.Allows = { Limits = { Speed = 40, FreeAir = true }, Tail = 5 }

--- The latest start of dizziness for each player, so that an older one doesn't end it.
local dizziness: { [Player]: {} } = {}

--- Leaves out players who are held or carried by something else. Fails when that is everyone.
local function onlyFree(context: Context, players: { Player }): { Player }
	local free: { Player } = {}
	local held: { Player } = {}
	for _, player in players do
		table.insert(if Lift.IsFree(player) then free else held, player)
	end
	if #held > 0 then
		local verb = if #held == 1 then "is" else "are"
		local note = `{Format.Players(held)} {verb} frozen, stunned, jailed, flying or in the air already.`
		if #free == 0 then
			context:Fail(note)
		end
		context:Reply(note, "warning")
	end
	return free
end

--- Launches players with a sound and gives the reply. The verb goes before their names.
local function launch(
	context: Context,
	players: { Player },
	verb: string,
	sound: string,
	options: Lift.Launch
): string
	local launched: { Player } = {}
	local covered: { Player } = {}
	CharacterActions.Each(context, onlyFree(context, players), function(player)
		if Lift.Launch(player, options) then
			table.insert(launched, player)
			Sounds.On(sound, player)
		else
			table.insert(covered, player)
		end
	end)
	if #covered > 0 then
		local note = `There is a ceiling right above {Format.Players(covered)}.`
		if #launched == 0 then
			context:Fail(note)
		end
		context:Reply(note, "warning")
	end
	return `{verb} {Format.Players(launched)}.`
end

local function removal(
	name: string,
	effect: string,
	noun: string,
	description: string,
	undo: Registry.Undo?
): Registry.Definition
	return CharacterActions.Removal({
		Name = name,
		Category = "Fun",
		Description = description,
		Effect = effect,
		Noun = noun,
		Undo = undo,
	})
end

--- Lets stars circle above someone's head.
local function applyStars(parts: Characters.Parts): () -> ()
	local head = parts.Character:FindFirstChild("Head")
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneDizzy")
	attachment.Position = Vector3.new(0, 1.2, 0)
	local stars = Instance.new("ParticleEmitter")
	stars.Color = ColorSequence.new(Color3.fromRGB(245, 215, 90))
	stars.LightEmission = 0.4
	stars.Rate = 5
	stars.Lifetime = NumberRange.new(1.2)
	stars.Speed = NumberRange.new(1, 1.5)
	stars.SpreadAngle = Vector2.new(80, 80)
	stars.RotSpeed = NumberRange.new(-60, 60)
	stars.Size = NumberSequence.new(0.4)
	stars.LockedToPart = true
	stars.Parent = attachment
	attachment.Parent = if head and head:IsA("BasePart") then head else parts.Root
	return function()
		attachment:Destroy()
	end
end

local function makeDizzy(player: Player, seconds: number)
	local token = {}
	dizziness[player] = token
	Effects.StartOnBoth(player, "Dizzy", applyStars, { Seconds = seconds }, STUMBLES)
	task.delay(seconds, function()
		if dizziness[player] == token then
			dizziness[player] = nil
			Effects.Stop(player, "Dizzy")
		end
	end)
end

--- Everyone here with a living character, the executor first.
local function everyoneAlive(context: Context): { Player }
	local alive: { Player } = {}
	for _, player in Players:GetPlayers() do
		if not Characters.Get(player) then
			continue
		elseif player == context.Executor then
			table.insert(alive, 1, player)
		else
			table.insert(alive, player)
		end
	end
	if #alive == 0 then
		context:Fail("Nobody has a living character right now.")
	end
	return alive
end

--- Those of the players whom the executor may make dance, and who aren't busy.
local function findDancers(context: Context, players: { Player }): { Player }
	local allowed = Targets.Resolve(context.Executor, "all", "manage")
	local dancers: { Player } = {}
	for _, player in if allowed then allowed.Players else {} do
		local parts = Characters.Get(player)
		if table.find(players, player) and parts and not parts.Humanoid.SeatPart and Lift.IsFree(player) then
			table.insert(dancers, player)
		end
	end
	return dancers
end

--- The pieces of a text between separators, without space around them and without empty ones.
local function split(text: string, separator: string): { string }
	local pieces: { string } = {}
	for _, piece in string.split(text, separator) do
		local trimmed = string.match(piece, "^%s*(.-)%s*$") :: string
		if trimmed ~= "" then
			table.insert(pieces, trimmed)
		end
	end
	return pieces
end

local definitions: { Registry.Definition } = {
	{
		Name = "launch",
		Category = "Fun",
		Description = "Shoots players into the air. They come down gently.",
		Args = {
			{ Name = "players", Type = "players" },
			{
				Name = "height",
				Type = "number",
				Description = "Studs",
				Default = "100",
				Min = 10,
				Max = 500,
			},
		},
		Undo = { "Effects", "Body" },
		Run = function(context: Context, players: { Player }, height: number)
			return launch(context, players, "Launched", "Launch", {
				Height = height,
				Speed = math.clamp(height, MIN_LAUNCH_SPEED, MAX_LAUNCH_SPEED),
			})
		end,
	},
	{
		Name = "rocket",
		Category = "Fun",
		Description = "Takes players for a short ride on a rocket. They come down gently.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects", "Body" },
		Run = function(context: Context, players: { Player })
			return launch(context, players, "Started a rocket with", "Rocket", {
				Height = ROCKET_HEIGHT,
				Speed = ROCKET_SPEED,
				Dress = Party.DressRocket,
				OnTop = Party.StopRocket,
				OnEnd = Party.SilenceRocket,
			})
		end,
	},
	{
		Name = "bounce",
		Category = "Fun",
		Description = "Makes players bounce whenever they touch the ground.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			return `Made {CharacterActions.Each(context, players, Lift.Bounce)} bounce.`
		end,
	},
	removal("unbounce", "Bounce", "bounce", "Stops players from bouncing."),
	{
		Name = "moongravity",
		Category = "Fun",
		Description = "Gives players the gravity of the moon. It stays normal for everyone else.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			return `Gave {CharacterActions.Each(context, players, Lift.MoonGravity)} moon gravity.`
		end,
	},
	removal("unmoongravity", "MoonGravity", "moon gravity", "Gives players normal gravity again."),
	{
		Name = "slippery",
		Category = "Fun",
		Description = "Makes players slide as if they walked on ice.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.StartOnClient(player, "Slippery", nil, nil, STUMBLES)
			end)
			return `Made the ground slippery for {names}.`
		end,
	},
	removal("unslippery", "Slippery", "slippery ground", "Lets players walk normally again."),
	{
		Name = "swap",
		Category = "Fun",
		Description = "Makes two players trade places.",
		Args = {
			{ Name = "first", Type = "player" },
			{ Name = "second", Type = "player", Default = "me" },
		},
		Undo = { "Body" },
		Run = function(context: Context, first: Player, second: Player)
			if first == second then
				context:Fail("Choose two different players.")
			end
			local function refuseJailed()
				for _, player in { first, second } do
					if Moderation.IsJailed(player) then
						context:Fail(`{player.DisplayName} is in jail.`)
					end
				end
			end
			refuseJailed()
			local missing = Travel.Swap(first, second, refuseJailed)
			if #missing > 0 then
				local verb = if #missing == 1 then "doesn't" else "don't"
				context:Fail(`{Format.Players(missing)} {verb} have a living character right now.`)
			end
			return `{first.DisplayName} and {second.DisplayName} traded places.`
		end,
	},
	{
		Name = "conga",
		Category = "Fun",
		Description = "Makes players walk behind a leader in a line. Jumping gets them out.",
		Args = {
			{ Name = "leader", Type = "player" },
			{ Name = "players", Type = "players", Default = "others" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, leader: Player, players: { Player })
			local front = Characters.Get(leader)
			if not front then
				context:Fail(`{leader.DisplayName} doesn't have a living character right now.`)
			end
			local members = table.clone(players)
			local place = table.find(members, leader)
			if place then
				table.remove(members, place)
			end
			if #members == 0 then
				context:Fail("Choose someone else to follow the leader.")
			end
			members = onlyFree(context, members)

			local ready: { Player } = {}
			local distant: { Player } = {}
			CharacterActions.Each(context, members, function(player, parts)
				Characters.LeaveSeat(parts)
				local distance = (parts.Root.Position - (front :: Characters.Parts).Root.Position).Magnitude
				table.insert(if distance > Conga.REACH then distant else ready, player)
			end)
			if #distant > 0 then
				local outcome = Travel.Send(distant, function()
					local parts = Characters.Get(leader)
					return if parts then parts.Root.CFrame else nil
				end, true)
				for _, player in if outcome then outcome.Moved else {} do
					table.insert(ready, player)
				end
			end
			-- Getting there can take a moment.
			if #ready == 0 or not Characters.Get(leader) then
				context:Fail(`{leader.DisplayName} can't lead a line right now.`)
			end
			Conga.Start(leader, ready)
			for _, player in ready do
				Network.Toast(player, `You are in {leader.DisplayName}'s conga line. Jump to leave it.`)
			end
			return `{Format.Players(ready)} now {if #ready == 1 then "follows" else "follow"} {leader.DisplayName}.`
		end,
	},
	{
		Name = "unconga",
		Category = "Fun",
		Description = "Takes players out of a conga line, or ends the line behind a leader.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { Never = "Start a new one with conga." },
		Run = function(context: Context, players: { Player })
			local released = 0
			for _, player in players do
				local members = Conga.End(player)
				released += if members then #members else 0
				released += if Conga.Leave(player) then 1 else 0
			end
			if released == 0 then
				context:Nothing(`There is no conga line with {Format.Players(players)}.`)
			end
			return `Released {Format.Count(released, "player")} from the conga line.`
		end,
	},
	{
		Name = "dance",
		Category = "Fun",
		Description = "Makes players dance until they walk.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "dance", Type = "option", Options = { RANDOM, "1", "2", "3" }, Default = RANDOM },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, choice: string)
			local names = CharacterActions.Each(context, players, function(player)
				Party.Dance(player, tonumber(choice) or random:NextInteger(1, Party.DANCES))
			end)
			return `Made {names} dance.`
		end,
	},
	removal("undance", "Emote", "dance", "Stops players from dancing."),
	{
		Name = "dizzy",
		Category = "Fun",
		Description = "Makes players see the world sway for a moment, unless they asked for less motion.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "seconds", Type = "number", Default = "8", Min = 2, Max = 20 },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, seconds: number)
			local names = CharacterActions.Each(context, players, function(player)
				makeDizzy(player, seconds)
			end)
			return `Made {names} dizzy.`
		end,
	},
	removal(
		"undizzy",
		"Dizzy",
		"dizziness",
		"Ends dizziness early.",
		{ Never = "Use dizzy to make them dizzy again." }
	),
	{
		Name = "disco",
		Category = "Fun",
		Description = "Puts up moving lights in many colors where people are.",
		Args = {
			{ Name = "seconds", Type = "number", Default = "30", Min = 5, Max = 120 },
		},
		Undo = { "Party", "Effects" },
		Run = function(context: Context, seconds: number)
			Party.StartShow(everyoneAlive(context), seconds, false, {})
			return `Started a disco of {Duration.Format(math.round(seconds))}.`
		end,
	},
	{
		Name = "party",
		Category = "Fun",
		Description = "Starts a short party with disco lights, confetti and dancing.",
		Args = {
			{ Name = "seconds", Type = "number", Default = "20", Min = 5, Max = 60 },
		},
		Undo = { "Party", "Effects" },
		Run = function(context: Context, seconds: number)
			local present = everyoneAlive(context)
			Party.StartShow(present, seconds, true, findDancers(context, present))
			return `Started a party of {Duration.Format(math.round(seconds))}.`
		end,
	},
	{
		Name = "unparty",
		Aliases = { "undisco" },
		Category = "Fun",
		Description = "Ends the party or disco early.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not Party.StopShow() then
				context:Nothing("There is no party or disco.")
			end
			return "The party is over."
		end,
	},
	{
		Name = "roll",
		Category = "General",
		Description = "Rolls a die. People near you see the result.",
		Cooldown = GAME_COOLDOWN,
		Args = {
			{ Name = "sides", Type = "integer", Default = "6", Min = 2, Max = 1000 },
		},
		Undo = "nothing",
		Run = function(context: Context, sides: number)
			local result = `Rolled {random:NextInteger(1, sides)} out of {sides}.`
			Party.ShowWords(context.Executor, result)
			return result
		end,
	},
	{
		Name = "coinflip",
		Aliases = { "flipcoin" },
		Category = "General",
		Description = "Flips a coin. People near you see the result.",
		Cooldown = GAME_COOLDOWN,
		Undo = "nothing",
		Run = function(context: Context)
			local result = `Flipped a coin: {if random:NextInteger(1, 2) == 1 then "heads" else "tails"}.`
			Party.ShowWords(context.Executor, result)
			return result
		end,
	},
	{
		Name = "choose",
		Category = "General",
		Description = "Picks one of the things you list and tells you. People near you see which number it was.",
		Cooldown = GAME_COOLDOWN,
		Args = {
			{
				Name = "options",
				Type = "text",
				Description = "Separated by commas, such as pizza, pasta, salad",
				MaxLength = MAX_GAME_TEXT,
			},
		},
		Undo = "nothing",
		Run = function(context: Context, text: string)
			local options = split(text, if string.find(text, "|", 1, true) then "|" else ",")
			if #options < 2 or #options > MAX_CHOICES then
				context:Fail(`List 2 to {MAX_CHOICES} things with commas between them.`)
			end
			local index = random:NextInteger(1, #options)
			-- Others only see words of Keystone. Typed ones would make this a second chat.
			Party.ShowWords(context.Executor, `Picked number {index} of {#options}.`)
			return `Picked: {options[index]}`
		end,
	},
	{
		Name = "eightball",
		Aliases = { "8ball" },
		Category = "General",
		Description = "Answers a question by chance. People near you see the answer, but not the question.",
		Cooldown = GAME_COOLDOWN,
		Args = {
			{ Name = "question", Type = "text", MaxLength = MAX_GAME_TEXT },
		},
		Undo = "nothing",
		Run = function(context: Context, text: string)
			if not string.find(text, "%S") then
				context:Fail("Ask a question first.")
			end
			local answer = ANSWERS[random:NextInteger(1, #ANSWERS)]
			Party.ShowWords(context.Executor, `Magic ball: {answer}`)
			return answer
		end,
	},
	{
		Name = "poll",
		Category = "Server",
		WritesText = true,
		Description = "Lets everyone vote for a minute, by pressing a button. Shows everyone the result.",
		Args = {
			{
				Name = "question",
				Type = "text",
				Description = "A question and its options, such as Which map? | Desert | Forest."
					.. " Without options it is yes or no",
				MaxLength = 400,
				Pieces = POLL_PIECES,
				LeastPieces = MIN_OPTIONS + 1,
			},
		},
		Undo = { "Poll" },
		Run = function(context: Context, text: string)
			if Poll.IsRunning() then
				context:Fail("There is a poll already. Use endpoll to end it.")
			end
			local pieces = Pieces.Split(text)
			if #pieces == 0 then
				context:Fail("Write a question first.")
			elseif #pieces > 1 and (#pieces <= MIN_OPTIONS or #pieces > MAX_OPTIONS + 1) then
				context:Fail(`A poll needs {MIN_OPTIONS} to {MAX_OPTIONS} options, with | between them.`)
			end
			for index, piece in pieces do
				local what, limit = "An option", MAX_OPTION
				if index == 1 then
					what, limit = "The question", MAX_QUESTION
				end
				if (utf8.len(piece) or math.huge) > limit then
					context:Fail(`{what} can be at most {limit} characters long.`)
				end
			end

			local filtered, problem = Filter.Submit(context.Executor, table.concat(pieces, " | "))
			if not filtered then
				context:Fail(problem :: string)
			end
			local options = split(filtered :: string, "|")
			-- The filter can take a separator away with the words around it.
			if #options ~= #pieces then
				Filter.TakeBack(context.Executor)
				context:Fail("The text filter doesn't allow that.")
			end
			local question = table.remove(options, 1) :: string
			if #options == 0 then
				options = { "Yes", "No" }
			end
			-- Someone else may have been faster while the text was being checked.
			if
				not Poll.Start(
					Format.Sender(context.Executor),
					question,
					options,
					POLL_SECONDS,
					context.Executor
				)
			then
				Filter.TakeBack(context.Executor)
				context:Fail("There is a poll already. Use endpoll to end it.")
			end
			return `Started a poll of {Duration.Format(POLL_SECONDS)}. You see the votes as they come in.`
		end,
	},
	{
		Name = "endpoll",
		Category = "Server",
		Description = "Ends the poll early and shows everyone the result.",
		Undo = { Never = "Everybody has seen the result already." },
		Run = function(context: Context)
			local outcome = Poll.Finish()
			if not outcome then
				context:Nothing("There is no poll running.")
			end
			return `The poll is over, with {Format.Count((outcome :: Poll.Outcome).Total, "vote")}.`
		end,
	},
	{
		Name = "vote",
		Category = "General",
		Description = "Votes in the poll that is running. Voting again changes your vote.",
		Args = {
			{
				Name = "option",
				Type = "integer",
				Description = "The number of the option, counted from the top",
				Min = 1,
				Max = MAX_OPTIONS,
			},
		},
		Undo = { Never = "Vote again to change your answer." },
		Run = function(context: Context, option: number)
			local text, problem = Poll.Vote(context.Executor, option)
			if not text then
				context:Fail(problem :: string)
			end
			return `You voted for {text}.`
		end,
	},
}

return Registry.AllowUnattended(definitions, { "roll", "coinflip", "choose", "eightball", "vote" })
