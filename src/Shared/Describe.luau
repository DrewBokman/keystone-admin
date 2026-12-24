--!strict
--- Explains the arguments of commands in words, for the help command and the panel.

local Duration = require(script.Parent.Duration)
local Types = require(script.Parent.Types)

--- What to type for each argument type. Types added by other scripts simply have no hint.
local HINTS: { [string]: string } = {
	players = "Players, such as bob, all, others or %red",
	player = "One player",
	user = "A username or user ID, even if they are not here",
	number = "A number",
	integer = "A whole number",
	string = "A word, or several in quotes",
	text = "Any text",
	boolean = "on or off",
	duration = "A length of time, such as 30m, 12h, 7d or perm",
	team = "A team",
	role = "A role",
	color = "A colour name, #RRGGBB or 255,128,0",
	warp = "A warp. Use warps to see them",
	tool = "A tool. Use tools to see them",
	theme = "A theme",
}

local Describe = {}

--- A number without needless decimals, e.g. "16" or "2.5".
function Describe.Number(value: number): string
	return (string.gsub(string.gsub(string.format("%.2f", value), "0+$", ""), "%.$", ""))
end

--- "From 1 to 5", or nil when any value is fine.
function Describe.Range(arg: Types.ArgSpec): string?
	local show = if arg.Type == "duration" then Duration.Format else Describe.Number
	if arg.Min and arg.Max then
		return `From {show(arg.Min)} to {show(arg.Max)}`
	elseif arg.Min then
		return `At least {show(arg.Min)}`
	elseif arg.Max then
		return `At most {show(arg.Max)}`
	end
	return nil
end

--- Everything worth knowing about one argument, in a line. The values are those of its type, if
--- they are known and few enough to list.
function Describe.Argument(arg: Types.ArgSpec, values: { string }?): string
	local parts: { string } = {}
	local hint = arg.Description or HINTS[arg.Type]
	if arg.Options then
		hint = `One of: {table.concat(arg.Options, ", ")}`
	elseif values and hint then
		hint = `{hint}: {table.concat(values, ", ")}`
	end
	if hint then
		table.insert(parts, hint)
	end
	local range = Describe.Range(arg)
	if range then
		table.insert(parts, range)
	end
	if arg.Default then
		table.insert(parts, `{arg.Default} if left out`)
	elseif arg.Optional then
		table.insert(parts, "Can be left out")
	end
	return if #parts > 0 then `{table.concat(parts, ". ")}.` else ""
end

return Describe
