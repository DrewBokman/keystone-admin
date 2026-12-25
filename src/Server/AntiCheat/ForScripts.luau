--!strict
--[[
	What the experience's own server scripts can tell the anti-cheat and learn from it, as API.AntiCheat.

	Expect and Pause switch checks off for a player. Call them when your server decides that something happens, such
	as a dash that it has allowed. NEVER call them because a player's device asked for it: a cheat would ask first.

	Mistakes in what is passed raise an error, so that they show up while testing.
]]

local Server = script.Parent.Parent
local Actions = require(script.Parent.Actions)
local Calibration = require(script.Parent.Calibration)
local Characters = require(Server.Characters)
local Movement = require(script.Parent.Movement)
local Score = require(script.Parent.Score)
local Signal = require(Server.Parent.Shared.Signal)
local Types = require(script.Parent.Types)

local MAX_EXPECT = 30
local MAX_PAUSE = 60
local MAX_POINTS = 30
local MAX_NAME = 80
local MAX_NUMBERS = 5
--- Kinds of values that limits can have.
local LIMITS: { [string]: string } =
	{ Speed = "number", Rise = "number", FreeAir = "boolean", Walls = "boolean", Any = "boolean" }

local ForScripts = {}

--- Fires when a check that may act here finds something: the player, the name of the check and its points.
ForScripts.Detected = Signal.new() :: Signal.Signal<Player, string, number>

Score.Noted:Connect(function(incident, points)
	ForScripts.Detected:Fire(incident.Player, incident.Check, points)
end)

local function needPlayer(player: unknown)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		error("The first argument has to be a player.", 3)
	end
end

--- Raises unless something is a number that isn't negative, NaN or infinite.
local function needNumber(value: unknown, name: string)
	if type(value) ~= "number" or not (value >= 0 and value < math.huge) then
		error(`{name} has to be a number of 0 or more.`, 3)
	end
end

local function needText(value: unknown, name: string): string
	-- They end up in lists that staff see.
	local text = if type(value) == "string" then string.gsub(value, "%c+", " ") else ""
	if not string.find(text, "%S") or not utf8.len(text) then
		error(`{name} has to be a text.`, 3)
	end
	if #text <= MAX_NAME then
		return text
	end
	-- Up to where the character starts that doesn't fit any more.
	return string.sub(text, 1, (utf8.offset(text, 0, MAX_NAME + 1) or 1) - 1)
end

--- Moves a player's character and lets the anti-cheat know. Takes them out of their seat and cancels their momentum.
--- Returns false when they have no living character.
function ForScripts.Teleport(player: Player, destination: CFrame): boolean
	return Characters.Teleport(player, destination, "other")
end

--- Lets a player move beyond the usual for some seconds, at most 30: for a dash, a launch or a grappling hook. Call
--- it right before. What the limits leave out stays as strict as before.
function ForScripts.Expect(player: Player, seconds: number, limits: Types.Limits)
	needPlayer(player)
	needNumber(seconds, "The number of seconds")
	if type(limits) ~= "table" or not next(limits :: any) then
		error("The limits have to be a table such as { Speed = 60 }.", 2)
	end
	local names: { string } = {}
	for name, value in limits :: { [string]: any } do
		local kind = LIMITS[name]
		if not kind then
			error(`There is no limit "{tostring(name)}". There are Speed, Rise, FreeAir, Walls and Any.`, 2)
		elseif kind == "number" then
			needNumber(value, name)
		elseif type(value) ~= "boolean" then
			error(`{name} has to be true or false.`, 2)
		end
		table.insert(names, `{name}={value}`)
	end
	table.sort(names)
	-- By the limits, so that different ones hold side by side and the same ones are only there once.
	Movement.Allow(
		player,
		`expect {table.concat(names, " ")}`,
		limits,
		"A script of the game",
		math.min(seconds, MAX_EXPECT)
	)
end

--- Switches the movement checks off for a player for some seconds, at most 60, for a scene or a ride. The reason is
--- shown to staff. Paused again, the later end holds.
function ForScripts.Pause(player: Player, seconds: number, reason: string)
	needPlayer(player)
	needNumber(seconds, "The number of seconds")
	Movement.Allow(
		player,
		"pause",
		{ Any = true },
		`A script of the game ({needText(reason, "The reason")})`,
		math.min(seconds, MAX_PAUSE)
	)
end

--- Tells what is normal here, such as the top speed of a sprint script that runs on players' devices. Speed is in
--- studs per second and JumpHeight in studs. It holds for everyone, and replaces what was set before.
function ForScripts.SetNormal(normal: Calibration.Normal)
	if type(normal) ~= "table" then
		error("SetNormal needs a table such as { Speed = 24 }.", 2)
	end
	for name, value in normal :: { [string]: any } do
		if name ~= "Speed" and name ~= "JumpHeight" then
			error(`There is no "{tostring(name)}" to set. There are Speed and JumpHeight.`, 2)
		end
		needNumber(value, name)
	end
	Calibration.SetNormal(normal)
end

--- Reports something that your own scripts found. Staff see the name, such as "sold an item twice", and the numbers.
--- It counts for as many points as you give, at most 30, and less when it comes again soon. Returns whether it
--- counted, which it doesn't for those who are exempt or while the check "Report" is off or on watch.
function ForScripts.Report(player: Player, name: string, points: number, numbers: { number }?): boolean
	needPlayer(player)
	needNumber(points, "The number of points")
	local shown: { number } = {}
	for index, number in numbers or {} do
		if type(number) ~= "number" then
			error("The numbers have to be a list of numbers.", 2)
		elseif index <= MAX_NUMBERS then
			table.insert(shown, number)
		end
	end
	return Score.Add({
		Player = player,
		Check = "Report",
		Strength = 1,
		Points = math.min(points, MAX_POINTS),
		Numbers = shown,
		At = os.clock(),
		Label = needText(name, "The name"),
	})
end

--- A player's points now: all of them, and by the kind of sign, such as "Movement".
function ForScripts.GetScore(player: Player): (number, { [string]: number })
	needPlayer(player)
	local summary = Score.Get(player)
	return summary.Total, summary.Families :: any
end

--- Asks a function before anyone is removed. It gets the player, "kick" or "ban", and what they did. Returning false
--- stops it for a minute. When it fails or takes longer than a second, Keystone goes ahead. Nil takes it away.
function ForScripts.SetDecider(decider: Actions.Decider?)
	if decider ~= nil and type(decider) ~= "function" then
		error("The decider has to be a function.", 2)
	end
	Actions.SetDecider(decider)
end

return ForScripts
