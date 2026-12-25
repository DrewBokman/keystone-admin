--!strict
--[[
	What commands share that put several bodies into the world which look like somebody, such as ;clone: how few places are
	divided, who may take them away again, and how those are named that look like somebody who has left.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Format = require(Server.Format)
local Groups = require(Server.Parent.Shared.Groups)
local Permissions = require(Server.Permissions)
local Targets = require(Server.Targets)

--- Somebody whom bodies look like. They may not be here any more.
export type Person = { UserId: number, Name: string, DisplayName: string }
--- Some of them, as an argument.
export type People = { ById: { [number]: boolean }, Label: string }

local Crowd = {}

--- Divides room among players who each get so many, one after another, so that everybody has one before somebody has two.
--- Returns how many each gets and all together.
function Crowd.Share(players: { Player }, count: number, room: number): ({ [Player]: number }, number)
	local shares: { [Player]: number } = {}
	local given = math.min(#players * count, math.max(room, 0))
	for index, player in players do
		shares[player] = given // #players + if index <= given % #players then 1 else 0
	end
	return shares, given
end

--- Whether somebody may take away what was made by a user whose role had a level then. Nobody may when that ranked above
--- them, unless it was made by themselves.
function Crowd.MayClear(executor: Player, makerId: number, level: number): boolean
	return executor.UserId == makerId or Permissions.GetRole(executor).Level >= level
end

--- Says that some stay because of that.
function Crowd.DescribeKept(count: number, noun: string): string
	local stay, them = if count == 1 then "stays" else "stay", if count == 1 then "it" else "them"
	return `{Format.Count(count, noun)} {stay}, because whoever made {them} ranks above you.`
end

--- Those who fit one entry of a list: one of these people by their name or a beginning of it that fits nobody else of
--- them, or else players who are here. The whole name of somebody who is here is always theirs.
local function resolve(executor: Player, entry: string, people: { Person }): ({ Person }?, string?)
	local lowered = string.lower((string.gsub(entry, "^@", "")))
	if lowered == "all" then
		return people, nil
	end
	-- A word such as "me" isn't the beginning of a name.
	local isWord = Groups.IsWord(entry)
	local starting: { Person } = {}
	for _, person in people do
		local name, display = string.lower(person.Name), string.lower(person.DisplayName)
		if isWord then
			continue
		elseif name == lowered then
			return { person }, nil
		elseif string.sub(name, 1, #lowered) == lowered or string.sub(display, 1, #lowered) == lowered then
			table.insert(starting, person)
		end
	end
	for _, player in Players:GetPlayers() do
		if not isWord and string.lower(player.Name) == lowered then
			return { { UserId = player.UserId, Name = player.Name, DisplayName = player.DisplayName } }, nil
		end
	end
	if #starting == 1 then
		return starting, nil
	elseif #starting > 1 then
		return nil, `"{entry}" could be @{starting[1].Name} or @{starting[2].Name}. Type more of the name.`
	end
	local found, problem = Targets.Resolve(executor, entry, "any")
	local here: { Person } = {}
	for _, player in if found then found.Players else {} do
		table.insert(here, { UserId = player.UserId, Name = player.Name, DisplayName = player.DisplayName })
	end
	return if found then here else nil, problem
end

--[[
	Adds an argument type for those whom bodies look like, called as one of these bodies, such as "clone". It takes what an
	argument for players takes, and also the names of people who have left. "all" is all bodies. GetPeople has everybody there
	is a body of. Fire Arguments.ListChanged with the name when that changes. The value is a People.
]]
function Crowd.DefinePeople(name: string, getPeople: () -> { Person })
	Arguments.Define(name, {
		Parse = function(executor, text)
			local people = getPeople()
			local included: { Person }, excluded: { [number]: boolean } = {}, {}
			local isAll = true
			for _, piece in string.split(text, ",") do
				local entry = string.match(piece, "^%s*(.-)%s*$") :: string
				if entry == "" then
					continue
				end
				local isExcluding = string.sub(entry, 1, 1) == "-"
				local found, problem =
					resolve(executor, if isExcluding then string.sub(entry, 2) else entry, people)
				if not found then
					return false, problem
				end
				isAll = isAll and isExcluding
				for _, person in found do
					if isExcluding then
						excluded[person.UserId] = true
					else
						table.insert(included, person)
					end
				end
			end
			-- "-bob" alone means everybody but Bob.
			local chosen: People = { ById = {}, Label = "" }
			local names: { string } = {}
			for _, person in if isAll then people else included do
				if not excluded[person.UserId] and not chosen.ById[person.UserId] then
					chosen.ById[person.UserId] = true
					table.insert(names, person.DisplayName)
				end
			end
			if #names == 0 then
				return false, `There is no {name} of anybody who matches "{text}".`
			end
			chosen.Label = if #names <= 2 then table.concat(names, " and ") else `{#names} players`
			return true, chosen
		end,
		List = function()
			local names: { string } = {}
			for _, person in getPeople() do
				table.insert(names, person.Name)
			end
			table.sort(names)
			return names
		end,
	})
end

return Crowd
