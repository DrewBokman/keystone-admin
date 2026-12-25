--[[
	Writes docs/COMMANDS.md from the commands that a real server registers.

		lune run scripts/commands.luau          writes the file
		lune run scripts/commands.luau check    fails when the file is out of date
]]

local fs = require("@lune/fs")
local process = require("@lune/process")

local Harness = require("../Tests/Harness")

local PATH = "docs/COMMANDS.md"
--- Order of the categories. Others follow by name.
local CATEGORIES = {
	"General",
	"Moderation",
	"Anti-cheat",
	"Roles",
	"Logs",
	"Character",
	"Movement",
	"Teleport",
	"Camera",
	"World",
	"Tools",
	"Fun",
	"Server",
	"Data",
	"Developer",
}

local INTRO = [[
# Commands

<!-- Written by scripts/commands.luau. Change the commands and run it again instead of editing this file. -->

`<name>` has to be filled in and `[name]` can be left out. If you leave out the players, a command is for you. These
are different: `;esp`, `;hitboxes` and `;conga` take everyone else, `;clearclones` and `;clearbots` take all clones or bots,
and `;hideandseek`, `;tag` and `;race` ask everyone. Disasters and fireworks without a target come in front of you.
"Asks first" means that the command bar and the panel ask for confirmation, and "for a group" that they
only do so for words such as `all`.

"Who" is the lowest role that has the command with the roles that `src/Config.luau` comes with. To change
that, give the permission to a role, or its whole category, as in `"moderation.*"`. `Config.Commands` can
also turn a command off, move it to another permission or give it a cooldown.

One permission belongs to no command alone: `roles.view` lets someone see who has which role, also in the panel. Without it
people only learn their own, and `staff`, `nonstaff` and `role:` stand for nobody.

`;help <command>` shows what each argument takes.
]]

local world = Harness.new()
world:bootServer()
local keystone = world.game.ServerScriptService.Keystone
local Parser = world:require(keystone.Shared.Parser)
local Permissions = world:require(keystone.Server.Permissions)
local Registry = world:require(keystone.Server.Registry)
local Selectors = world:require(keystone.Shared.Selectors)
world:assertNoErrors()

local lines = { INTRO }

local function add(...)
	table.insert(lines, table.concat({ ... }))
end

local function code(text: string): string
	return `\`{text}\``
end

--- The lowest role with a permission. Roles are sorted from highest to lowest.
local function lowestRole(permission: string): string
	local lowest = "Nobody"
	for _, role in Permissions.GetRoles() do
		if Permissions.RoleHas(role, permission) then
			lowest = role.Name
		end
	end
	return lowest
end

local byCategory = {}
local order = table.clone(CATEGORIES)
for _, command in Registry.GetAll() do
	if not byCategory[command.Category] then
		byCategory[command.Category] = {}
		if not table.find(order, command.Category) then
			table.insert(order, command.Category)
		end
	end
	table.insert(byCategory[command.Category], command)
end

for _, category in order do
	add(`## {category}\n`)
	add("| Command | What it does | Other names | Permission | Who |")
	add("| --- | --- | --- | --- | --- |")
	for _, command in byCategory[category] or {} do
		local aliases = {}
		for _, alias in command.Aliases do
			table.insert(aliases, code(alias))
		end
		local asks = if command.Dangerous
			then " Asks first."
			elseif command.AsksForGroups then " Asks first for a group."
			else ""
		add(
			`| {code(";" .. string.gsub(Parser.Usage(command.Name, command.Args), "|", "\\|"))} `,
			`| {command.Description}{asks} `,
			`| {table.concat(aliases, ", ")} `,
			`| {code(command.Permission)} | {lowestRole(command.Permission)} |`
		)
	end
	add("")
end

add([[
## Choosing players

Arguments for players take names, beginnings of names, and these words. Join several with commas, as in
`;heal bob,%red,-ada`. People with the same role as you or a higher one are always left out, except for
commands that only look at them or go to them.

| Write | To choose |
| --- | --- |]])
--- What stands for the value in the table.
local EXAMPLES = { number = "10", team = "red", role = "admin", player = "bob", list = "bob" }
for _, selector in Selectors do
	add(
		`| {code(selector.Text .. (if selector.Takes then EXAMPLES[selector.Takes] else ""))} `,
		`| {selector.Description} |`
	)
end

local text = table.concat(lines, "\n") .. "\n"
if process.args[1] ~= "check" then
	fs.writeFile(PATH, text)
elseif not fs.isFile(PATH) or fs.readFile(PATH) ~= text then
	print(`{PATH} is out of date. Run "lune run scripts/commands.luau".`)
	process.exit(1)
end
