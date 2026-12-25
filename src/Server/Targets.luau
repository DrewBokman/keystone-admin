--!strict
--[[
	Turns a player argument such as "bob,%red,-me" into players.

	Selectors are matched first, then exact usernames, exact display names, and unique
	beginnings of either. A beginning that fits several players is an error rather than a
	guess, so ;kick jo never removes the wrong Jo.
]]

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")

local Permissions = require(script.Parent.Permissions)
local Visibility = require(script.Parent.Services.Visibility)

local Targets = {}

--- Beginning of the answer when a group is empty, and the one when nobody in it is below whoever asks.
local NOBODY = "Nobody matches "
local ALL_ABOVE = "Everyone that matches has the same role as you or a higher one."

type Resolver = (executor: Player) -> { Player }

--- How far a character is from the one of whoever asks. Nil when either is missing, and for staff who are hidden from
--- them, since any answer would help to find those.
local function distanceTo(executor: Player, player: Player): number?
	if not Visibility.CanFind(executor, player) then
		return nil
	end
	local first = executor.Character and executor.Character.PrimaryPart
	local second = player.Character and player.Character.PrimaryPart
	return if first and second then (first.Position - second.Position).Magnitude else nil
end

local function filter(predicate: (player: Player) -> boolean): { Player }
	local matches = {}
	for _, player in Players:GetPlayers() do
		if predicate(player) then
			table.insert(matches, player)
		end
	end
	return matches
end

local function byDistance(executor: Player, better: (a: number, b: number) -> boolean): { Player }
	local best: Player?, bestDistance: number? = nil, nil
	for _, player in Players:GetPlayers() do
		local distance = if player ~= executor then distanceTo(executor, player) else nil
		if distance and (not bestDistance or better(distance, bestDistance)) then
			best, bestDistance = player, distance
		end
	end
	return if best then { best } else {}
end

local function isAlive(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function isStaff(player: Player): boolean
	return Permissions.GetRole(player).Level > 0
end

--- Up to count random players, without repeats.
local function pickRandom(pool: { Player }, count: number): { Player }
	local remaining = table.clone(pool)
	local picked = {}
	while #picked < count and #remaining > 0 do
		table.insert(picked, table.remove(remaining, math.random(#remaining)) :: Player)
	end
	return picked
end

local WORDS: { [string]: Resolver } = {
	me = function(executor)
		return { executor }
	end,
	all = function()
		return Players:GetPlayers()
	end,
	others = function(executor)
		return filter(function(player)
			return player ~= executor
		end)
	end,
	random = function()
		return pickRandom(Players:GetPlayers(), 1)
	end,
	nearest = function(executor)
		return byDistance(executor, function(a, b)
			return a < b
		end)
	end,
	farthest = function(executor)
		return byDistance(executor, function(a, b)
			return a > b
		end)
	end,
	team = function(executor)
		return filter(function(player)
			return player.Team == executor.Team
		end)
	end,
	enemies = function(executor)
		return filter(function(player)
			return player.Team ~= executor.Team
		end)
	end,
	staff = function()
		return filter(isStaff)
	end,
	nonstaff = function()
		return filter(function(player)
			return not isStaff(player)
		end)
	end,
	friends = function(executor)
		return filter(function(player)
			if player == executor then
				return false
			end
			local ok, friends = pcall(function()
				return executor:IsFriendsWithAsync(player.UserId)
			end)
			return ok and friends
		end)
	end,
	alive = function()
		return filter(isAlive)
	end,
	dead = function()
		return filter(function(player)
			return not isAlive(player)
		end)
	end,
}

--- A name with the given beginning, preferring an exact match. Returns an error for ties.
local function matchByName<T>(entries: { T }, text: string, nameOf: (entry: T) -> string): (T?, string?)
	local lowered = string.lower(text)
	local found: { T } = {}
	for _, entry in entries do
		local name = string.lower(nameOf(entry))
		if name == lowered then
			return entry, nil
		end
		if lowered ~= "" and string.sub(name, 1, #lowered) == lowered then
			table.insert(found, entry)
		end
	end
	if #found > 1 then
		local names = {}
		for index = 1, math.min(#found, 4) do
			table.insert(names, nameOf(found[index]))
		end
		return nil, `"{text}" could be {table.concat(names, ", ")}. Type more of the name.`
	end
	return found[1], nil
end

--- Finds one team by its name or a unique beginning of it.
function Targets.FindTeam(text: string): (Team?, string?)
	local team, problem = matchByName(Teams:GetTeams(), text, function(candidate)
		return candidate.Name
	end)
	if team then
		return team, nil
	end
	return nil, problem or `No team starts with "{text}".`
end

--- Finds one player by name.
function Targets.FindPlayer(text: string): (Player?, string?)
	local lowered = string.lower(text)
	local everyone = Players:GetPlayers()

	for _, player in everyone do
		if string.lower(player.Name) == lowered then
			return player, nil
		end
	end

	local exact: { Player } = {}
	local partial: { Player } = {}
	for _, player in everyone do
		local name, display = string.lower(player.Name), string.lower(player.DisplayName)
		if display == lowered then
			table.insert(exact, player)
		elseif
			lowered ~= ""
			and (string.sub(name, 1, #lowered) == lowered or string.sub(display, 1, #lowered) == lowered)
		then
			table.insert(partial, player)
		end
	end

	local found = if #exact > 0 then exact else partial
	if #found == 1 then
		return found[1], nil
	elseif #found > 1 then
		local names = {}
		for index = 1, math.min(#found, 4) do
			table.insert(names, `@{found[index].Name}`)
		end
		return nil, `"{text}" could be {table.concat(names, ", ")}. Type more of the name.`
	end
	return nil, `No player here is called "{text}".`
end

--- Resolves one entry of the list. The last result is true for a player named directly.
local function resolveEntry(executor: Player, entry: string): ({ Player }?, string?, boolean)
	local lowered = string.lower(entry)
	local word = WORDS[lowered]
	if word and (Permissions.CanSeeRoles(executor) or (lowered ~= "staff" and lowered ~= "nonstaff")) then
		return word(executor), nil, lowered == "me"
	end

	local first = string.sub(entry, 1, 1)
	local rest = string.sub(entry, 2)

	if first == "@" then
		for _, player in Players:GetPlayers() do
			if string.lower(player.Name) == string.lower(rest) then
				return { player }, nil, true
			end
		end
		return nil, `No player here has the username "{rest}".`, true
	elseif first == "%" then
		local team, problem = Targets.FindTeam(rest)
		if not team then
			return nil, problem, false
		end
		return team:GetPlayers(), nil, false
	elseif first == "#" then
		local count = tonumber(rest)
		if not count or count < 1 or count % 1 ~= 0 then
			return nil, `"{entry}" needs a whole number, like #3.`, false
		end
		return pickRandom(Players:GetPlayers(), count), nil, false
	end

	local key, value = string.match(lowered, "^(%a+):(.*)$")
	if key == "radius" or key == "newer" then
		local amount = tonumber(value)
		if not amount or amount ~= amount or amount < 0 then
			return nil, `"{entry}" needs a number, like {key}:30.`, false
		end
		if key == "newer" then
			return filter(function(player)
				return player.AccountAge < amount
			end), nil, false
		end
		return filter(function(player)
			local distance = distanceTo(executor, player)
			return player ~= executor and distance ~= nil and distance <= amount
		end),
			nil,
			false
	elseif key == "role" and Permissions.CanSeeRoles(executor) then
		local role = Permissions.FindRole(value or "")
		if not role then
			return nil, `There is no role called "{value}".`, false
		end
		return filter(function(player)
			return Permissions.GetRole(player) == role
		end), nil, false
	end

	local player, problem = Targets.FindPlayer(entry)
	return if player then { player } else nil, problem, true
end

export type Resolution = {
	Players: { Player },
	--- How many players a group selector matched that the executor may not act on. 0 for those who may not know
	--- that there are any.
	Skipped: number,
}

--- Whether a problem that Resolve gave only means that a group is empty at the moment.
function Targets.IsNobody(problem: string): boolean
	return string.sub(problem, 1, #NOBODY) == NOBODY or problem == ALL_ABOVE
end

--- Resolves a comma separated list. With the "manage" scope, naming someone you can't act
--- on is an error, while selectors such as "all" quietly leave them out.
function Targets.Resolve(executor: Player, text: string, scope: "manage" | "any"): (Resolution?, string?)
	local included: { Player } = {}
	local isIncluded: { [Player]: boolean } = {}
	local excluded: { [Player]: boolean } = {}
	local named: { [Player]: boolean } = {}
	local onlyExclusions = true

	for _, piece in string.split(text, ",") do
		local entry = string.match(piece, "^%s*(.-)%s*$") :: string
		if entry == "" then
			continue
		end
		local excluding = string.sub(entry, 1, 1) == "-"
		if excluding then
			entry = string.sub(entry, 2)
		else
			onlyExclusions = false
		end

		local found, problem, direct = resolveEntry(executor, entry)
		if not found then
			return nil, problem
		end
		for _, player in found do
			if excluding then
				excluded[player] = true
			else
				if direct then
					named[player] = true
				end
				if not isIncluded[player] then
					isIncluded[player] = true
					table.insert(included, player)
				end
			end
		end
	end

	-- "-bob" alone means everyone but Bob.
	if onlyExclusions and next(excluded) then
		included = Players:GetPlayers()
	end

	local resolution: Resolution = { Players = {}, Skipped = 0 }
	for _, player in included do
		if excluded[player] or player.Parent ~= Players then
			continue
		end
		if scope == "manage" and not Permissions.CanManage(executor, player) then
			if named[player] then
				if not Permissions.CanSeeRoles(executor) then
					return nil, `You can't do that to {player.DisplayName}.`
				end
				local role = Permissions.GetRole(player)
				return nil, `You can't do that to {player.DisplayName}: {role.Name} is not below your role.`
			end
			resolution.Skipped += 1
			continue
		end
		table.insert(resolution.Players, player)
	end

	if #resolution.Players == 0 then
		if resolution.Skipped > 0 and Permissions.CanSeeRoles(executor) then
			return nil, ALL_ABOVE
		end
		return nil, `{NOBODY}"{text}".`
	end
	if not Permissions.CanSeeRoles(executor) then
		resolution.Skipped = 0
	end
	return resolution, nil
end

return Targets
