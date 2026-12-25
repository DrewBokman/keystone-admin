--!strict
--[[
	What the value of a setting may be. The same rules count for Config.luau, for what is saved in the game, and
	on the Settings page while somebody types.

	A rule is plain data, so the server can send it to the page. Values have the form of Config.luau.
]]

local Keys = require(script.Parent.Keys)

export type Choice = { Value: any, Label: string }

export type Rule = {
	Kind: "boolean"
		| "number"
		| "asset"
		| "text"
		| "appeal"
		| "prefix"
		| "key"
		| "color"
		| "choice"
		| "list"
		| "user"
		| "group"
		| "pass"
		| "role"
		| "permission"
		| "positions",

	--- number: the smallest and largest value. text and list: how many characters or entries there can be.
	Min: number?,
	Max: number?,
	--- number: without a fraction.
	IsWhole: boolean?,
	--- number: a value that is too small becomes the smallest one, and not only one that is too large the largest.
	Clamps: boolean?,
	--- number: such as "seconds". "s" is a length of time in seconds, for which the page has buttons.
	Unit: string?,
	--- text: what a path can't begin with, whatever the case of its letters.
	Except: { string }?,
	--- text: the name of a secret. What looks like the secret itself is refused, since names are shown.
	IsSecretName: boolean?,
	--- number, asset: what 0 means, which is then allowed whatever Min says.
	Zero: string?,

	--- asset: what kind of thing the ID has to be of.
	Asset: ("sound" | "mesh")?,
	--- key: the one that flight uses, which has keys of its own.
	IsFlight: boolean?,
	--- choice: in order.
	Choices: { Choice }?,
	--- choice: values that go further than the last choice, and can't be chosen. They count as that one.
	Beyond: { any }?,
	--- choice: going further only has to be tried in Roblox first.
	IsForNow: boolean?,
	--- list: the rule for each entry.
	Of: Rule?,
}

local OptionRules = {}

--- Largest whole number that is exact. No ID gets close.
local MAX_ID = 2 ^ 53
local MAX_PREFIX = 3
local MAX_PERMISSION = 100
--- Longer than anybody names a secret, and shorter than most keys.
local MAX_SECRET_NAME = 60
--- Leaves room for a reason in the 400 characters that Roblox allows for a ban.
local MAX_APPEAL_BYTES = 200
--- What can't be in a prefix: "&&" joins commands, and quotes hold words together.
local PREFIX = "^[!#%$%%%(%)%*%+,%-%./:;<=>%?@%[\\%]%^_{|}~]+$"
local GROUP_FIELDS: { [string]: boolean } = { Id = true, Rank = true, MinRank = true }

type Reader = (rule: Rule, value: any) -> (any, { string })

local function show(value: any): string
	return if type(value) == "string" then `"{value}"` else tostring(value)
end

--- Whether a text can be the name of a secret, and not an address, a key or another part of what is in it.
function OptionRules.IsSecretName(value: unknown): boolean
	return type(value) == "string"
		and #value <= MAX_SECRET_NAME
		and string.find(value, "%S") ~= nil
		and string.find(value, "[/:%c]") == nil
end

local function isWhole(value: any, min: number, max: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= min and value <= max
end

--- The type that a kind has in Config.luau.
local TYPES: { [string]: string } = {
	boolean = "boolean",
	number = "number",
	text = "string",
	appeal = "string",
	prefix = "string",
	key = "string",
	color = "string",
	list = "table",
	positions = "table",
}

--- What tells an entry of a list apart from the others. Entries are of one kind, so only groups are tables.
local function getKey(entry: any): any
	return if type(entry) == "table" then `{entry.Id} {entry.Rank} {entry.MinRank}` else entry
end

--- The first entries of a list that is too long, in order. What is taken away from a role comes before the rest, so that
--- nobody can do more because of what is left out.
local function shorten(rule: Rule, entries: { any }, max: number): { any }
	local function isDenial(entry: any): boolean
		return rule.Kind == "permission" and type(entry) == "string" and string.sub(entry, 1, 1) == "-"
	end
	local denials = 0
	for _, entry in entries do
		denials += if isDenial(entry) then 1 else 0
	end
	if denials > max then
		return { "-*" }
	end
	local room = max - denials
	local short: { any } = {}
	for _, entry in entries do
		if isDenial(entry) then
			table.insert(short, entry)
		elseif room > 0 then
			room -= 1
			table.insert(short, entry)
		end
	end
	return short
end

--- Entries of a list in order, and whether it is one without gaps and other keys.
local function getEntries(value: { [any]: any }): ({ any }, boolean)
	local positions: { number } = {}
	local isList = true
	for key in value do
		if type(key) == "number" then
			table.insert(positions, key)
		else
			isList = false
		end
	end
	table.sort(positions)
	local entries: { any } = {}
	for index, position in positions do
		isList = isList and index == position
		entries[index] = value[position]
	end
	return entries, isList
end

--- A permission that is taken away has to stay away when it can't be read, so this takes more instead.
local function widen(entry: string): string
	local word = string.match(string.lower(entry), "^%-%s*([%w_]+)")
	return if word then `-{word}.*` else "-*"
end

local READERS: { [string]: Reader } = {
	boolean = function(_, value)
		return value, {}
	end,

	number = function(rule, value)
		if value ~= value then
			return nil, { "must be a number" }
		elseif rule.Zero and value == 0 then
			return 0, {}
		end
		local min, max = rule.Min or -math.huge, rule.Max or math.huge
		if value < min or value > max then
			local problem = if rule.Clamps
				then `must be from {min} to {max}`
				elseif value < min then `must be at least {min}`
				else `can be at most {max}`
			-- Too much is close to what was meant, but too little is often a mistake.
			return if rule.Clamps or value > max then math.clamp(value, min, max) else nil, { problem }
		elseif rule.IsWhole and value % 1 ~= 0 then
			return nil, { "must be a whole number" }
		end
		return value, {}
	end,

	asset = function(_, value)
		-- As Roblox writes them, and nothing for none.
		if value == "" then
			value = 0
		elseif type(value) == "string" then
			value = tonumber(string.match(value, "^rbxassetid://(%d+)$") or string.match(value, "^%d+$"))
				or value
		end
		if not isWhole(value, 0, MAX_ID) then
			return nil, { `needs an ID, which is a number, or 0 for none, not {show(value)}` }
		end
		return value, {}
	end,

	text = function(rule, value)
		local length = utf8.len(value)
		if not length or string.find(value, "%c") then
			return nil, { "contains characters that can't be used" }
		elseif length > (rule.Max or math.huge) then
			return nil, { `can be at most {rule.Max} characters long` }
		elseif (rule.Min or 0) > 0 and not string.find(value, "%S") then
			return nil, { "can't be empty" }
		elseif length < (rule.Min or 0) then
			return nil, { `needs at least {rule.Min} characters` }
		end
		if rule.IsSecretName and not OptionRules.IsSecretName(value) then
			return nil, { "must be the name of a secret, and not what is in it" }
		end
		local first = string.lower(string.match(value, "^%s*([^%.]*)") :: string)
		for _, name in rule.Except or {} do
			if string.lower(name) == first then
				return nil, { `can't be in {name}` }
			end
		end
		return value, {}
	end,

	appeal = function(_, value)
		if #value > MAX_APPEAL_BYTES or not utf8.len(value) or string.find(value, "%c") then
			return nil, { `can be at most {MAX_APPEAL_BYTES} characters long, in one line` }
		end
		local lowered = string.lower(value)
		for _, pattern in { "://", "www%.", "%w%.%a%a+/", "%w%.com", "%w%.gg", "@" } do
			if string.find(lowered, pattern) then
				return nil, { "must not contain links or usernames, which Roblox doesn't allow there" }
			end
		end
		return value, {}
	end,

	prefix = function(_, value)
		if #value > MAX_PREFIX or not string.match(value, PREFIX) then
			return nil, { `must be punctuation, 1 to {MAX_PREFIX} characters, but not & or quotes` }
		end
		return value, {}
	end,

	key = function(rule, value)
		local problem = Keys.WhyNot(value, rule.IsFlight)
		if problem then
			return nil, { problem }
		end
		return value, {}
	end,

	color = function(_, value)
		if not string.match(value, "^#%x%x%x%x%x%x$") then
			return nil, { `"{value}" is not a color like "#5EC2B7"` }
		end
		return value, {}
	end,

	choice = function(rule, value)
		local choices = rule.Choices or {}
		local names: { string } = {}
		for index, choice in choices do
			if choice.Value == value then
				return value, {}
			end
			names[index] = show(choice.Value)
		end
		local last = choices[#choices]
		if last and rule.Beyond and table.find(rule.Beyond, value) then
			if rule.IsForNow then
				-- Kept as it is, since a later version may allow it. Whoever uses it stops at the last choice.
				return value,
					{ `stays at {show(last.Value)} for now, because more hasn't been tried in Roblox yet` }
			end
			return last.Value, { `can be {show(last.Value)} at most` }
		end
		return nil, { `must be one of {table.concat(names, ", ")}` }
	end,

	list = function(rule, value)
		local problems: { string } = {}
		local entries, isList = getEntries(value)
		if not isList then
			table.insert(problems, "must be a list without gaps")
		end
		local of = rule.Of :: Rule
		-- Before anything is read, as somebody can send or save far more than this.
		if rule.Max and #entries > rule.Max then
			table.insert(problems, `can have at most {rule.Max} entries`)
			entries = shorten(of, entries, rule.Max)
		end
		local usable: { any } = {}
		local known: { [any]: boolean } = {}
		for _, entry in entries do
			local read, found = OptionRules.Read(of, entry)
			table.move(found, 1, #found, #problems + 1, problems)
			local key = if read == nil then nil else getKey(read)
			if key ~= nil and not known[key] then
				known[key] = true
				table.insert(usable, read)
			end
		end
		return usable, problems
	end,

	user = function(_, value)
		-- Test players in Studio have IDs below 0.
		if value == 0 or not isWhole(value, -MAX_ID, MAX_ID) then
			return nil,
				{ `{tostring(value)} is not a user ID. Names are not accepted because they can change` }
		end
		return value, {}
	end,

	group = function(_, value)
		local rule = if type(value) == "table" then value else {}
		local hasRank = rule.Rank ~= nil or rule.MinRank ~= nil
		if
			not isWhole(rule.Id, 1, MAX_ID)
			or not hasRank
			or not (rule.Rank == nil or isWhole(rule.Rank, 1, 255))
			or not (rule.MinRank == nil or isWhole(rule.MinRank, 1, 255))
		then
			return nil, { "each entry needs an Id and either a Rank or a MinRank, from 1 to 255" }
		end
		local problems: { string } = {}
		for name in rule do
			if not GROUP_FIELDS[name] then
				table.insert(problems, `{tostring(name)} isn't something that an entry can have`)
			end
		end
		return { Id = rule.Id, Rank = rule.Rank, MinRank = rule.MinRank }, problems
	end,

	pass = function(_, value)
		if not isWhole(value, 1, MAX_ID) then
			return nil, { `{tostring(value)} is not the ID of a game pass` }
		end
		return value, {}
	end,

	role = function(_, value)
		if
			type(value) ~= "string"
			or #value > OptionRules.MAX_ROLE_ID
			or not string.match(value, "^[%w_]+$")
		then
			return nil, { `{show(value)} is not the Id of a role` }
		end
		return string.lower(value), {}
	end,

	permission = function(_, value)
		if type(value) ~= "string" then
			return nil, { `{tostring(value)} is not a permission` }
		elseif #value <= MAX_PERMISSION and string.match(value, "^%-?[%w_%.%*]+$") then
			return string.lower(value), {}
		elseif string.sub(value, 1, 1) == "-" then
			local wider = widen(value)
			return wider, { `{value} is not a permission, so "{wider}" is taken away instead` }
		end
		return nil, { `{value} is not a permission` }
	end,

	positions = function(_, value)
		local usable: { [string]: Vector3 } = {}
		local problems: { string } = {}
		for name, position in value do
			if type(name) == "string" and typeof(position) == "Vector3" then
				usable[name] = position
			else
				table.insert(problems, `{tostring(name)} must be a Vector3`)
			end
		end
		return usable, problems
	end,
}

--- Characters of the Id of a role.
OptionRules.MAX_ROLE_ID = 40

--- What can be used of a value, and what is wrong with it. Without a problem, that is the value itself, written
--- in the usual way. Otherwise it is what is left of it, or nil. Problems are the end of a sentence that starts
--- with the setting. Never raises, whatever the value is.
function OptionRules.Read(rule: Rule, value: any): (any, { string })
	local expected = TYPES[rule.Kind]
	if expected and typeof(value) ~= expected then
		return nil, { `expected {expected}, got {typeof(value)}` }
	end
	return READERS[rule.Kind](rule, value)
end

--- Whether two values are the same setting.
function OptionRules.Same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not OptionRules.Same(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

--- A number with every digit that it needs, but without those that only come from how computers count. IDs have more
--- digits than a number is usually shown with.
function OptionRules.WriteNumber(value: number): string
	local short = string.format("%.14g", value)
	return if tonumber(short) == value or value ~= value then short else string.format("%.17g", value)
end

--- Which people of a group an entry is about, e.g. "rank 200 and above". It can name two kinds of ranks.
function OptionRules.ShowRank(entry: { Rank: number?, MinRank: number? }): string
	local parts: { string } = {}
	if entry.Rank then
		table.insert(parts, `rank {entry.Rank}`)
	end
	if entry.MinRank then
		table.insert(parts, `rank {entry.MinRank} and above`)
	end
	return table.concat(parts, " or ")
end

--- A value in words, in a few of them when it is long.
function OptionRules.Show(rule: Rule, value: any): string
	if value == nil then
		return "None"
	elseif rule.Zero and value == 0 then
		return rule.Zero
	elseif rule.Kind == "boolean" then
		return if value then "On" else "Off"
	elseif rule.Kind == "choice" then
		for _, choice in rule.Choices or {} do
			if choice.Value == value then
				return choice.Label
			end
		end
	elseif rule.Kind == "list" and type(value) == "table" then
		local of = rule.Of :: Rule
		if #value == 0 then
			return "None"
		elseif #value > 3 then
			return `{#value} entries`
		end
		local parts: { string } = {}
		for index, entry in value do
			local shown = OptionRules.Show(of, entry)
			-- Sentences have stops and commas of their own.
			parts[index] = if of.Kind == "text" then `"{shown}"` else shown
		end
		return table.concat(parts, ", ")
	elseif rule.Kind == "group" and type(value) == "table" then
		return `group {value.Id}, {OptionRules.ShowRank(value)}`
	elseif rule.Kind == "number" and rule.Unit then
		return `{OptionRules.WriteNumber(value)} {rule.Unit}`
	elseif type(value) == "number" then
		return OptionRules.WriteNumber(value)
	elseif type(value) == "table" then
		return "Several"
	end
	return tostring(value)
end

--- A problem as a sentence of its own.
function OptionRules.Sentence(problem: string): string
	local stop = if string.sub(problem, -1) == "." then "" else "."
	return `{string.upper(string.sub(problem, 1, 1))}{string.sub(problem, 2)}{stop}`
end

return OptionRules
