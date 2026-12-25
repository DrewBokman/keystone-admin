--!nocheck
--[[
	Checks the pages in wiki/ and puts them together for GitHub's wiki. The README and docs/ are checked as well.

		lune run scripts/wiki.luau <folder>    checks, then writes the pages and images into the folder
		lune run scripts/wiki.luau check       only checks

	In the repository pages link to each other as Page-Name.md, and to pictures as images/name.svg. The wiki gets the whole
	address of both: its first page is at /wiki and all others are below that, so a short one can't fit everywhere.
	docs/COMMANDS.md becomes the page Command-List, and links to it lead there.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")

local HOME = "https://github.com/DrewBokman/keystone-admin"
local COMMANDS = "docs/COMMANDS.md"
--- Bytes that one picture may have, and all of them together.
local MAX_IMAGE = 1_800_000
local MAX_IMAGES = 15_000_000

local problems: { string } = {}

local function problem(path: string, text: string)
	table.insert(problems, `{path}: {text}`)
end

--- Calls a function with each line, and with whether it is in a block of code. What it returns takes the line's place.
local function eachLine(text: string, visit: (line: string, isCode: boolean) -> string?): string
	local lines = string.split(text, "\n")
	local fence: string? = nil
	for index, line in lines do
		local mark = string.match(line, "^%s*(```+)")
		local isCode = fence ~= nil or mark ~= nil
		if mark and not fence then
			fence = mark
		elseif mark and #mark >= #fence then
			fence = nil
		end
		lines[index] = visit(line, isCode) or line
	end
	return table.concat(lines, "\n")
end

--- Replaces the address of every link and picture in a text, but not in code.
local function replaceAddresses(text: string, replace: (address: string, isImage: boolean) -> string?): string
	return eachLine(text, function(line, isCode)
		if isCode then
			return nil
		end
		-- Code in a line is put away, so that nothing in it is taken for a link.
		local codes = {}
		line = string.gsub(line, "`[^`]+`", function(code)
			table.insert(codes, code)
			return `\0{#codes}\0`
		end)
		line = string.gsub(line, "(!?)(%b[])(%b())", function(mark, label, target)
			-- A picture can be what is clicked, so the label may have an address too.
			local address = string.sub(target, 2, -2)
			label = string.gsub(label, "(!%b[])(%b())", function(inner, source)
				local path = string.sub(source, 2, -2)
				return `{inner}({replace(path, true) or path})`
			end)
			return `{mark}{label}({replace(address, mark == "!") or address})`
		end)
		line = string.gsub(line, "(<%a+ [^>]*)", function(tag)
			return (
				string.gsub(tag, '(%a+)="([^"]*)"', function(name, value)
					if name == "src" or name == "srcset" or name == "href" then
						return `{name}="{replace(value, name ~= "href") or value}"`
					end
					return nil
				end)
			)
		end)
		return (string.gsub(line, "%z(%d+)%z", function(index)
			return codes[tonumber(index)]
		end))
	end)
end

--- The names that GitHub gives the headings of a page, for links with #.
local anchors: { [string]: { [string]: boolean } } = {}
local function getAnchors(path: string): { [string]: boolean }
	if not anchors[path] then
		local found, counts = {}, {}
		eachLine(fs.readFile(path), function(line, isCode)
			local heading = not isCode and string.match(line, "^#+%s+(.-)%s*$")
			if heading then
				heading = string.gsub(heading, "%[([^%]]*)%]%b()", "%1")
				local name =
					string.gsub(string.gsub(string.lower(heading), "[^%w%s_\128-\255-]", ""), "%s", "-")
				local count = counts[name] or 0
				counts[name] = count + 1
				found[if count == 0 then name else `{name}-{count}`] = true
			end
			return nil
		end)
		anchors[path] = found
	end
	return anchors[path]
end

--- Where a link leads, from the folder of the page it is in.
local function resolve(folder: string, target: string): string
	local parts = if folder == "" then {} else string.split(folder, "/")
	for _, part in string.split(target, "/") do
		if part == ".." then
			table.remove(parts)
		elseif part ~= "." and part ~= "" then
			table.insert(parts, part)
		end
	end
	return table.concat(parts, "/")
end

local function checkLink(path: string, folder: string, address: string)
	local target, anchor = string.match(address, "^([^#]*)#?(.*)$")
	local file: string
	if target == "" then
		file = path
	elseif string.find(target, "^%a+:") then
		-- Other sites aren't looked at, only what leads back to this repository.
		local inside = string.match(target, `^{string.gsub(HOME, "%p", "%%%0")}/%a+/main/(.+)$`)
		if not inside then
			return
		end
		file = inside
	else
		file = resolve(folder, target)
		if
			folder == "wiki"
			and not string.find(file, "^wiki/[^/]+%.md$")
			and not string.find(file, "^wiki/images/")
		then
			return problem(path, `{address} isn't in the wiki. Use the whole address, {HOME}/blob/main/...`)
		end
	end
	if not fs.isFile(file) and not fs.isDir(file) then
		problem(path, `{address} leads nowhere`)
	elseif anchor ~= "" and string.find(file, "%.md$") and not getAnchors(file)[anchor] then
		problem(path, `{file} has no heading for #{anchor}`)
	end
end

local function checkPage(path: string)
	local text = fs.readFile(path)
	local folder = string.match(path, "^(.*)/") or ""
	local addresses = {}
	replaceAddresses(text, function(address)
		table.insert(addresses, address)
		return nil
	end)
	for _, address in addresses do
		checkLink(path, folder, address)
	end
	eachLine(text, function(line, isCode)
		if isCode then
			return nil
		end
		line = string.gsub(line, "`[^`]+`", "")
		if string.find(line, "!%[%s*%]%(") then
			problem(path, `a picture without alt text: {line}`)
		end
		for tag in string.gmatch(line, "<img [^>]*>") do
			-- alt="" is for pictures that say nothing, such as a line or an icon beside a name.
			if not string.find(tag, 'alt="') then
				problem(path, `a picture without alt text: {tag}`)
			end
		end
		return nil
	end)
end

local function checkImages(names: { string })
	local total = 0
	for _, name in names do
		local size = fs.metadata(`wiki/images/{name}`).size or #fs.readFile(`wiki/images/{name}`)
		total += size
		if size > MAX_IMAGE then
			problem(`wiki/images/{name}`, `{size} bytes, and {MAX_IMAGE} is the most`)
		end
	end
	if total > MAX_IMAGES then
		problem("wiki/images", `{total} bytes together, and {MAX_IMAGES} is the most`)
	end
end

--- The page with all commands, from what scripts/commands.luau writes.
local function makeCommandList(): string
	local text = fs.readFile(COMMANDS)
	local body = string.match(text, "%-%->%s*(.*)$")
	assert(body, `{COMMANDS} doesn't begin as expected`)
	local contents = {}
	for heading in string.gmatch(body, "\n## ([^\n]+)") do
		table.insert(contents, `[{heading}](#{string.gsub(string.lower(heading), " ", "-")})`)
	end
	return table.concat({
		"![Command list](images/header-command-list.svg)",
		"This page has every command, what it needs, and who may use it.",
		table.concat(contents, " · "),
		body,
		"## See also",
		"[Command bar](Command-Bar.md) · [Choosing players](Choosing-Players.md) · [Roles and permissions](Roles-and-Permissions.md)",
	}, "\n\n") .. "\n"
end

--- A page as the wiki needs it.
local function convert(text: string, repository: string): string
	return replaceAddresses(text, function(address)
		local image = string.match(address, "^images/(.+)$")
		if image then
			return `https://raw.githubusercontent.com/wiki/{repository}/images/{image}`
		end
		local page, anchor = string.match(address, "^([%w-]+)%.md(.*)$")
		if not page and string.sub(address, 1, #HOME + #COMMANDS + 11) == `{HOME}/blob/main/{COMMANDS}` then
			page, anchor = "Command-List", string.sub(address, #HOME + #COMMANDS + 12)
		end
		return if page then `https://github.com/{repository}/wiki/{page}{anchor}` else nil
	end)
end

local pages, images = {}, {}
for _, name in fs.readDir("wiki") do
	if string.find(name, "%.md$") then
		table.insert(pages, name)
		checkPage(`wiki/{name}`)
	end
end
for _, name in fs.readDir("docs") do
	if string.find(name, "%.md$") then
		checkPage(`docs/{name}`)
	end
end
checkPage("README.md")
for _, name in fs.readDir("wiki/images") do
	table.insert(images, name)
end
checkImages(images)

if #problems > 0 then
	table.sort(problems)
	print(table.concat(problems, "\n"))
	process.exit(1)
end

local to = process.args[1]
if to == "check" then
	return
end
assert(to, "usage: lune run scripts/wiki.luau <folder>, or check")
local repository = process.env.GITHUB_REPOSITORY or string.match(HOME, "github%.com/(.+)$")
if not fs.isDir(`{to}/images`) then
	fs.writeDir(`{to}/images`)
end
for _, name in pages do
	fs.writeFile(`{to}/{name}`, convert(fs.readFile(`wiki/{name}`), repository))
end
fs.writeFile(`{to}/Command-List.md`, convert(makeCommandList(), repository))
for _, name in images do
	fs.writeFile(`{to}/images/{name}`, fs.readFile(`wiki/images/{name}`))
end
print(`Wrote {#pages + 1} pages and {#images} pictures to {to}.`)
