--!strict
--- What the arguments of a request have to be. Knows nothing about players or places.

export type Condition = {
	--- "string", "number", "integer", "boolean", "Vector3", "CFrame" or "Instance".
	Type: string,
	--- For numbers.
	Min: number?,
	Max: number?,
	--- For text, in bytes.
	MaxLength: number?,
	--- For instances: their class, and what they have to be inside of.
	IsA: string?,
	Under: Instance?,
	Optional: boolean?,
	OneOf: { any }?,
}

--- What one argument has to be: the name of a type, or a table with more conditions.
export type ArgRule = string | Condition

--- "type" is what no unchanged client sends unless the experience has a bug. "value" can happen to anyone.
export type Mistake = "type" | "value"

local Rules = {}

--- What typeof gives for each type that a rule can name.
local TYPES: { [string]: string } = {
	string = "string",
	number = "number",
	integer = "number",
	boolean = "boolean",
	Vector3 = "Vector3",
	CFrame = "CFrame",
	Instance = "Instance",
}

--- Which types each condition makes sense for. Those that aren't listed go with every type.
local CONDITIONS: { [string]: { string } } = {
	Min = { "number", "integer" },
	Max = { "number", "integer" },
	MaxLength = { "string" },
	IsA = { "Instance" },
	Under = { "Instance" },
}
local KNOWN = { "Type", "Min", "Max", "MaxLength", "IsA", "Under", "Optional", "OneOf" }

--- Beyond these, a value that a rule allows is still one that no button or character sends.
--- Asset IDs and times in milliseconds are ordinary, so the limit is where whole numbers stop being exact.
local ODD_NUMBER = 2 ^ 53
local ODD_POSITION = 1e6
local ODD_LENGTH = 1000

local function isFinite(number: number): boolean
	return number == number and math.abs(number) ~= math.huge
end

local function isVectorFinite(vector: Vector3): boolean
	return isFinite(vector.X) and isFinite(vector.Y) and isFinite(vector.Z)
end

local function toCondition(rule: ArgRule): Condition
	return if type(rule) == "string" then { Type = rule } else rule :: any
end

--- What is wrong with a rule itself, for the developer who wrote it. Nil when nothing is.
function Rules.FindMistake(rule: ArgRule): string?
	if type(rule) ~= "string" and type(rule) ~= "table" then
		return "must be the name of a type or a table"
	end
	local condition = toCondition(rule)
	if not TYPES[condition.Type] then
		return `"{tostring(condition.Type)}" isn't a type that Guard knows`
	end
	for name in condition :: any do
		if not table.find(KNOWN, name) then
			return `there is no condition "{tostring(name)}"`
		end
		local types = CONDITIONS[name]
		if types and not table.find(types, condition.Type) then
			return `{name} doesn't go with "{condition.Type}"`
		end
	end
	return nil
end

--- Whether an argument follows a rule, and if not, what kind of mistake it is.
function Rules.Check(rule: ArgRule, value: unknown): Mistake?
	local condition = toCondition(rule)
	if value == nil then
		if condition.Optional then
			return nil
		end
		-- An instance that was destroyed meanwhile, or that the server never had, arrives as nil.
		return if condition.Type == "Instance" then "value" else "type"
	end
	if typeof(value) ~= TYPES[condition.Type] then
		return "type"
	end

	local options = condition.OneOf
	if options and not table.find(options, value) then
		return "value"
	end
	if type(value) == "number" then
		if
			not isFinite(value)
			or (condition.Type == "integer" and value % 1 ~= 0)
			or (condition.Min and value < condition.Min)
			or (condition.Max and value > condition.Max)
		then
			return "value"
		end
	elseif type(value) == "string" then
		if condition.MaxLength and #value > condition.MaxLength then
			return "value"
		end
	elseif typeof(value) == "Vector3" then
		if not isVectorFinite(value) then
			return "value"
		end
	elseif typeof(value) == "CFrame" then
		for _, component in { value:GetComponents() } do
			if not isFinite(component) then
				return "value"
			end
		end
	elseif typeof(value) == "Instance" then
		if
			(condition.IsA and not value:IsA(condition.IsA))
			or (condition.Under and not value:IsDescendantOf(condition.Under))
		then
			return "value"
		end
	end
	return nil
end

--- Whether a value that follows its rule is still unlike anything that an ordinary interface sends.
function Rules.IsOdd(value: unknown): boolean
	if type(value) == "number" then
		return math.abs(value) > ODD_NUMBER
	elseif type(value) == "string" then
		return #value > ODD_LENGTH or string.find(value, "%z") ~= nil or utf8.len(value) == nil
	elseif typeof(value) == "Vector3" then
		return value.Magnitude > ODD_POSITION
	elseif typeof(value) == "CFrame" then
		return value.Position.Magnitude > ODD_POSITION
	end
	return false
end

return Rules
