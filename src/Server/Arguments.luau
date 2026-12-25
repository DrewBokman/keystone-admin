--!strict
--[[
	Argument types. Each one turns typed text into a value, or explains why it can't.

	Nothing here trusts the client: text arrives as typed and every limit is applied on the
	server. A type with a List also feeds autocomplete with values only the server knows.
]]

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent
local Duration = require(Keystone.Shared.Duration)
local Permissions = require(script.Parent.Permissions)
local Signal = require(Keystone.Shared.Signal)
local Targets = require(script.Parent.Targets)
local Types = require(Keystone.Shared.Types)

export type ArgSpec = Types.ArgSpec

--- A user who may not be in this server.
export type User = {
	UserId: number,
	Name: string,
	Player: Player?,
	--- Nobody here has the name that was typed, and it didn't say "@", so it may have been meant for somebody else, such
	--- as one who just left.
	IsGuess: boolean?,
}

export type ArgType = {
	--- Returns true and the value, or false and a sentence for the user. May yield.
	--- The third result is an optional note about a successful value.
	Parse: (executor: Player, text: string, spec: ArgSpec) -> (boolean, any, string?),
	--- Current values to suggest to a player. Fire Arguments.ListChanged when they change.
	List: ((player: Player) -> { string })?,
}

local Arguments = {}

--- Fires with the name of a type whose List returns something new.
Arguments.ListChanged = Signal.new() :: Signal.Signal<string>

local types: { [string]: ArgType } = {}

--- Adds an argument type. Commands refer to it by name.
function Arguments.Define(name: string, argType: ArgType)
	assert(not types[name], `Argument type "{name}" already exists`)
	types[name] = argType
end

function Arguments.Get(name: string): ArgType?
	return types[name]
end

--- Reads a plain decimal number. Unlike tonumber this rejects nan, inf and hexadecimal.
local function readNumber(text: string): number?
	if not string.match(text, "^[%+%-]?%d*%.?%d*$") then
		return nil
	end
	local value = tonumber(text)
	-- Enough digits would still overflow to infinity.
	return if value and math.abs(value) < math.huge then value else nil
end

local function parseNumber(text: string, spec: ArgSpec): (boolean, any)
	local value = readNumber(text)
	local advice = if spec.Advice then ` {spec.Advice}` else ""
	if not value then
		return false, `{spec.Name} needs a number, not "{text}".{advice}`
	end
	if spec.Min and value < spec.Min then
		return false, `{spec.Name} can't be lower than {spec.Min}.`
	end
	if spec.Max and value > spec.Max then
		return false, `{spec.Name} can't be higher than {spec.Max}.{advice}`
	end
	return true, value
end

Arguments.Define("number", {
	Parse = function(_, text, spec)
		return parseNumber(text, spec)
	end,
})

Arguments.Define("integer", {
	Parse = function(_, text, spec)
		local ok, value = parseNumber(text, spec)
		if ok and value % 1 ~= 0 then
			return false, `{spec.Name} needs a whole number.`
		end
		return ok, value
	end,
})

local function parseString(_: Player, text: string, spec: ArgSpec): (boolean, any)
	local limit = spec.MaxLength or 200
	if (utf8.len(text) or math.huge) > limit then
		return false, `{spec.Name} can be at most {limit} characters long.`
	end
	return true, text
end

-- "text" takes the rest of the line, which the dispatcher handles.
Arguments.Define("string", { Parse = parseString })
Arguments.Define("text", { Parse = parseString })

local BOOLEANS: { [string]: boolean } = {
	on = true,
	yes = true,
	["true"] = true,
	off = false,
	no = false,
	["false"] = false,
}

Arguments.Define("boolean", {
	Parse = function(_, text, spec)
		local value = BOOLEANS[string.lower(text)]
		if value == nil then
			return false, `{spec.Name} needs to be on or off.`
		end
		return true, value
	end,
})

Arguments.Define("option", {
	Parse = function(_, text, spec)
		local options = spec.Options or {}
		local lowered = string.lower(text)
		if spec.Also and spec.Also[lowered] then
			return true, spec.Also[lowered]
		end
		local partial: { string } = {}
		for _, option in options do
			if string.lower(option) == lowered then
				return true, option
			end
			if string.sub(string.lower(option), 1, #lowered) == lowered then
				table.insert(partial, option)
			end
		end
		if #partial == 1 then
			return true, partial[1]
		end
		return false, `{spec.Name} needs to be one of: {table.concat(options, ", ")}.`
	end,
})

-- Gives seconds, or math.huge for a permanent duration. Min and Max are in seconds.
Arguments.Define("duration", {
	Parse = function(_, text, spec)
		local seconds = Duration.Parse(text)
		if not seconds then
			return false, `{spec.Name} needs a length of time such as 30m, 12h, 7d or perm.`
		end
		if spec.Min and seconds < spec.Min then
			return false, `{spec.Name} can't be shorter than {Duration.Format(spec.Min)}.`
		end
		if spec.Max and seconds > spec.Max then
			return false, `{spec.Name} can't be longer than {Duration.Format(spec.Max)}.`
		end
		return true, seconds
	end,
})

Arguments.Define("players", {
	Parse = function(executor, text, spec)
		local resolution, problem = Targets.Resolve(executor, text, spec.Scope or "manage")
		if not resolution then
			return false, problem
		end
		local note = if resolution.Skipped > 0
			then `Left out {resolution.Skipped} with your role or higher.`
			else nil
		return true, resolution.Players, note
	end,
})

-- With Options it can be one of those words instead, for a place that isn't a person. Then the value is the word. Only a whole word
-- counts, so somebody whose name begins like one is still found.
Arguments.Define("player", {
	Parse = function(executor, text, spec)
		for _, option in spec.Options or {} do
			if string.lower(option) == string.lower(text) then
				return true, option
			end
		end
		local resolution, problem = Targets.Resolve(executor, text, spec.Scope or "manage")
		if not resolution then
			return false, problem
		end
		if #resolution.Players > 1 then
			return false, `{spec.Name} takes one player, but "{text}" matches {#resolution.Players}.`
		end
		return true, resolution.Players[1]
	end,
})

--- Why a command that does lasting things to a user can't be sure who is meant, or nil. The command bar shows who it
--- is and asks, but chat doesn't.
function Arguments.WhyUnsure(user: User, fromChat: boolean): string?
	return if fromChat and user.IsGuess
		then `Nobody here is called "{user.Name}". For the account with that username type @{user.Name}, or use the command bar.`
		else nil
end

-- Someone who may be offline, by username or user ID. Gives a User. The name of a player who
-- is here can be shortened, but "@name" is always taken as a complete username.
-- With the "manage" scope their role is checked, even if they are not in the server.
Arguments.Define("user", {
	Parse = function(executor, text, spec)
		local user: User? = nil
		local name, isExact = string.gsub(text, "^@", "")
		local isId = isExact == 0 and string.match(name, "^%d+$") ~= nil

		local online: Player? = nil
		if isExact > 0 then
			for _, player in Players:GetPlayers() do
				if string.lower(player.Name) == string.lower(name) then
					online = player
				end
			end
		elseif string.lower(name) == "me" then
			online = executor
		elseif not isId then
			local problem: string? = nil
			online, problem = Targets.FindPlayer(name)
			if not online and problem and string.find(problem, "could be", 1, true) then
				return false, problem
			end
		end

		if online then
			user = { UserId = online.UserId, Name = online.Name, Player = online }
		else
			local userId = if isId then tonumber(name) else nil
			local ok, result
			if userId then
				ok, result = pcall(Players.GetNameFromUserIdAsync, Players, userId)
				if ok then
					user = { UserId = userId, Name = result, Player = Players:GetPlayerByUserId(userId) }
				end
			elseif string.match(name, "^[%w_]+$") and #name <= 20 then
				ok, result = pcall(Players.GetUserIdFromNameAsync, Players, name)
				if ok then
					user = { UserId = result, Name = name, IsGuess = isExact == 0 }
				end
			end
		end

		if not user then
			return false, `There is no user called "{text}".`
		end
		if (spec.Scope or "manage") == "manage" then
			local allowed, reason = Permissions.CanManageUser(executor, user.UserId)
			if not allowed then
				return false, reason
			end
		end
		return true, user
	end,
})

Arguments.Define("team", {
	Parse = function(_, text)
		local team, problem = Targets.FindTeam(text)
		return team ~= nil, team or problem
	end,
})

Arguments.Define("role", {
	Parse = function(_, text)
		local role = Permissions.FindRole(text)
		return role ~= nil, role or `There is no role called "{text}".`
	end,
	List = function()
		local ids = {}
		for _, role in Permissions.GetRoles() do
			table.insert(ids, role.Id)
		end
		return ids
	end,
})

local COLORS: { [string]: Color3 } = {
	red = Color3.fromRGB(226, 72, 72),
	orange = Color3.fromRGB(240, 140, 50),
	yellow = Color3.fromRGB(245, 205, 60),
	green = Color3.fromRGB(80, 185, 95),
	cyan = Color3.fromRGB(70, 200, 215),
	blue = Color3.fromRGB(65, 125, 235),
	purple = Color3.fromRGB(145, 90, 220),
	pink = Color3.fromRGB(240, 120, 180),
	brown = Color3.fromRGB(125, 85, 60),
	white = Color3.fromRGB(255, 255, 255),
	gray = Color3.fromRGB(128, 128, 128),
	black = Color3.fromRGB(17, 17, 17),
}

-- A colour name, "#RRGGBB" or "255,128,0".
Arguments.Define("color", {
	Parse = function(_, text, spec)
		local named = COLORS[string.lower(text)]
		if named then
			return true, named
		end
		if string.match(text, "^#?%x%x%x%x%x%x$") then
			return true, Color3.fromHex(text)
		end
		local r, g, b = string.match(text, "^(%d+)%s*,%s*(%d+)%s*,%s*(%d+)$")
		if r and g and b then
			local red, green, blue = tonumber(r) :: number, tonumber(g) :: number, tonumber(b) :: number
			if red <= 255 and green <= 255 and blue <= 255 then
				return true, Color3.fromRGB(red, green, blue)
			end
		end
		return false, `{spec.Name} needs a color name, #RRGGBB or 255,128,0.`
	end,
	List = function()
		local names = {}
		for name in COLORS do
			table.insert(names, name)
		end
		table.sort(names)
		return names
	end,
})

return Arguments
