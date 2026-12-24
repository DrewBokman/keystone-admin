--[[
	The code tools that the editors on the Code page and in Dex share: the lexer, the linter, the colours,
	the suggestions, Beautify and Minify. None of them needs Roblox.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Harness = require("./Harness")
local test = Harness.test

local modules = {}
--- The modules require each other through script.Parent.
local function load(name: string): any
	local path = `src/Shared/Luau/{name}.luau`
	modules[name] = luau.load(fs.readFile(path), {
		debugName = path,
		environment = {
			script = { Parent = modules },
			require = function(module)
				return module
			end,
		} :: any,
	})()
	return modules[name]
end
local Lexer = load("Lexer")
load("Globals")
local Linter = load("Linter")
local Completion = load("Completion")
local Highlighter = load("Highlighter")
local Format = load("Format")

-- Luau itself accepts the code, so the linter mustn't call it wrong
local function compiles(source: string): boolean
	return (pcall(luau.compile, source))
end

local function messages(source: string): { string }
	local result = {}
	for _, diagnostic in (Linter.lint(source)) do
		table.insert(result, `{diagnostic.Severity}: {diagnostic.Message}`)
	end
	return result
end
local function clean(source: string)
	assert(compiles(source), `{source}\ndoesn't compile`)
	local found = messages(source)
	assert(#found == 0, `{source}\nhas {table.concat(found, ", ")}`)
end
local function has(source: string, expected: string)
	local found = messages(source)
	for _, message in found do
		if string.find(message, expected, 1, true) then
			return
		end
	end
	error(`{source}\nlacks {expected}: {table.concat(found, ", ")}`)
end

local function check(name: string, got: string?, expected: string)
	assert(got == expected, `{name}:\n{got}\n---- expected ----\n{expected}`)
end

test("the lexer gives every character to one token", function()
	local SOURCES = {
		"",
		"local x = 1",
		"--[==[ a ]] b ]==] y",
		'"unfinished',
		"`a {b} c {`d {e}`} f`",
		"x //= 2 ..= 'a' ... ~= ::",
		"0x1F 1e-5 .5 1_000 0b101",
		"héllo ☃",
	}
	for _, source in SOURCES do
		local covered, last = {}, 0
		for _, token in Lexer.tokenize(source) do
			assert(token.Start > last and token.Finish >= token.Start, `tokens overlap in {source}`)
			assert(string.sub(source, token.Start, token.Finish) == token.Text, `wrong text in {source}`)
			for position = token.Start, token.Finish do
				covered[position] = true
			end
			last = token.Finish
		end
		for position = 1, #source do
			local character = string.sub(source, position, position)
			assert(
				covered[position] or string.find(character, "%s"),
				`lost {character} at {position} of {source}`
			)
		end
	end

	local tokens = Lexer.tokenize("a\n  b `x{c}y`")
	assert(tokens[2].Line == 2 and tokens[2].Column == 3, "positions")
	assert(tokens[3].Kind == "String" and tokens[3].OpensExpression, "interpolation opens an expression")
	assert(tokens[4].Text == "c" and tokens[4].Kind == "Name", "interpolated names are tokens")
	assert(tokens[5].Kind == "String" and not tokens[5].OpensExpression, "interpolation ends")
	assert(Lexer.tokenize("'a")[1].Unfinished, "unfinished string")

	for _, source in
		{
			"print('a\\z\n  b')",
			"print(`\\u{1F600}`)",
			"local t = {f = function() z = 1 end} print(z, t)",
			'type T = | "a" | Foo<number>',
		}
	do
		assert(#Linter.lint(source) == 0, `false positive in {source}`)
	end
	assert(#Lexer.tokenize("local x = é") == 4, "characters of several bytes are one token")
end)

test("the linter finds common mistakes and leaves good code alone", function()
	clean("local x = 1 print(x)")
	clean("for i = 1, 10 do print(i) end")
	clean("for _, v in ipairs({}) do print(v) end")
	clean("local function f(a, ...) return a, ... end f()")
	clean("local t = {} function t.a() end function t:b() return self end")
	clean("local x = if true then 1 else 2 print(x)")
	clean("local x = 1 print(`{if x then x else 2}`)")
	clean("repeat local done = true until done")
	clean("local x: { number }? = nil print(x)")
	clean("local function f<T>(a: T, b: (number) -> ()): T return a end f(1, print)")
	clean("type Point = { x: number, y: number } export type Other = Point local p = {} :: Point print(p)")
	clean("local t = { a = 1, [2] = 3, b = { c = 4 } } print(t)")
	clean("count = 0 local function add() count += 1 end add()")
	clean("local f f = function() return f end f()")
	clean("local _unused = 1")
	clean("local a = pcall(function() local b = 1 print(b) end) print(a)")
	clean("print(player, character, own, connect)")
	has("print(script)", "Unknown global 'script'")
	clean("print(game, workspace, Enum, Vector3.new(), task.wait, string.format('%d', 1))")
	clean("local s = 'a' --[[ comment ]] print(s) -- end")
	clean("local function f(a): string?\n\tif a then return a end\n\treturn nil\nend f()")
	clean("local function f(): Map<string>\n\tif true then end\nend f()")
	clean("local x: Instance?\nprint(x)")
	clean("local x = (nil :: any)\nif x then end")

	has("if x == 1 then", "'if' on line 1 is missing 'end'")
	has("print(1", "'(' isn't closed")
	has("print(1))", "Unexpected ')'")
	has("end", "'end' has nothing to close")
	has("local s = 'abc", "This string isn't closed")
	has("--[[ comment", "This comment isn't closed")
	has("if a != b then end", "Use '~=' for 'not equal'")
	has("if a = b then end", "Use '==' to compare")
	has("if a && b then end", "Use 'and'")
	has("local x = 1", "'x' is never used")
	has("print(undefinedThing)", "Unknown global 'undefinedThing'")
	has("wait(1)", "'wait' is deprecated")
	has("repeat end", "'repeat' is closed with 'until'")
	has("while true print(1) end", "'do' is missing")
	has("for i = 1, 2 print(i) end", "'do' is missing")
	has("else", "'else' without 'if'")
	has("local t = { [1] = (2 }", "doesn't close")
	assert(#messages("local x = 1 print(x)") == 0, "no false positives")
	local diagnostics = Linter.lint("local a = 1\nprint(b)")
	assert(diagnostics[2].Line == 2 and diagnostics[2].Column == 7, "diagnostics have positions")

	-- A large, ordinary script is linted quickly and without false errors
	local large = fs.readFile("src/Server/Dex/Dex_Client/main_NewDex/Stores/Properties.luau")
	for _, diagnostic in (Linter.lint(large)) do
		assert(
			diagnostic.Severity ~= "Error",
			`false error in Properties.luau: {diagnostic.Message} at {diagnostic.Line}`
		)
	end
end)

test("code that is easy to get wrong is read as Luau reads it", function()
	-- If-expressions inside if-expressions
	clean("local a, b = true, false\nlocal x = if a then 1 else if b then 2 else 3\nprint(x)")
	clean("local a, b = true, false\nlocal x = if a then if b then 1 else 2 else 3\nprint(x)")
	clean("local a = true\nlocal f = if a then function() return 1 end else nil\nprint(f)")
	-- The 'end' after them still closes the block around them
	clean(
		"local a, b = true, false\nif a then\n\tlocal x = if a then 1 else if b then 2 else 3\n\tprint(x)\nend"
	)
	has("local a = 1\nlocal x = if a then 1 else if a then 2 else 3\nend", "'end' has nothing to close")
	clean("local a, b = 1, 2\nlocal x, y\nif a then x = if b then 1 else 2 else y = 3 end\nprint(x, y)")
	clean("local a, b = 1, 2\nlocal x = if a then 1 elseif b then 2 else 3\nprint(x)")
	-- A local isn't visible in its own if-expression
	has("local x = if true then 1 else x\nprint(x)", "Unknown global 'x'")

	-- Only assignments make globals, not the names 'local', 'for' and 'type' declare
	has("do local ok, err = pcall(print) print(ok) end print(err)", "Unknown global 'err'")
	has("do local a: number, b: string = 1, 'b' print(a) end print(b)", "Unknown global 'b'")
	has("for i = 1, 3 do print(i) end print(i)", "Unknown global 'i'")
	has("for k, v in pairs({}) do print(k, v) end print(v)", "Unknown global 'v'")
	has("type Foo = string\nprint(Foo)", "Unknown global 'Foo'")
	has("type T<A = string> = { A }\nprint(A)", "Unknown global 'A'")
	has("local g: <T>(T) -> T = nil\nprint(g, T)", "Unknown global 'T'")
	clean("first, second = 1, 2\nprint(first, second)")
	clean("local function f() return total end\ntotal = 1\nprint(f())")

	-- Attributes
	clean("@native local function f() end\nf()")
	clean("@[native] local function f() end\nf()")
	clean("@[deprecated { use = 'g' }] local function f() end\nf()")

	-- Type packs and generic function types
	clean("local function f(): ...any return 1 end\nf()")
	clean("type F = () -> ...number\nlocal f: F = nil\nprint(f)")
	clean("local f = function(...): ...unknown return ... end\nprint(f)")
	clean("type F = <T>(T) -> T\nlocal f: F = nil\nprint(f)")
	clean("local f: <T, U...>(T, U...) -> (T, U...) = nil\nprint(f)")

	-- Interpolated strings end at a line break, like other strings
	do
		local source = "local s = `Hello \nprint(s)"
		assert(not compiles(source), "Luau doesn't allow line breaks in interpolated strings")
		local tokens = Lexer.tokenize(source)
		assert(tokens[4].Kind == "String" and tokens[4].Unfinished, "the string isn't finished")
		assert(tokens[4].Text == "`Hello ", "it ends at the line break")
		assert(tokens[5].Text == "print" and tokens[5].Line == 2, "the next line is code")
		has(source, "This string isn't closed")

		-- The code after it is still checked
		has("print(`Hello \nprint(undefinedThing)", "Unknown global 'undefinedThing'")
		local afterString =
			messages("local players = {}\nlocal s = `Hello \nprint(s)\nfor _, p in players do print(p) end")
		assert(
			#afterString == 1 and afterString[1] == "Error: This string isn't closed",
			table.concat(afterString, ", ")
		)
		-- Escaped line breaks don't end it
		clean("print(`a\\\nb`)")
		clean("print(`a\\z\n   b {1}`)")
		-- The rest of a string after the code in it can end at a line break too
		local after = Lexer.tokenize("print(`{1} b\nx")
		assert(after[5].Text == "} b" and after[5].Unfinished, "the part after the code isn't finished")
		assert(after[#after].Text == "x" and after[#after].Kind == "Name", "the next line is code")
	end
end)

test("colours follow the code, also in strings with code in them", function()
	-- Highlighter
	do
		local function kinds(source: string): { [string]: { string } }
			local result = {}
			local text = ""
			for _, token in Highlighter.tokenize(source) do
				text ..= token.Text
				result[token.Text] = result[token.Text] or {}
				table.insert(result[token.Text], token.Kind or "none")
			end
			assert(text == source, `lost part of {source}`)
			return result
		end

		-- A line break ends an interpolated string, so the code after it is colored as code
		local found = kinds("print(`Hello \nfor x in y do\nend")
		assert(found["for"] and found["for"][1] == "Keyword", "the next line is code")
		assert(found["`Hello \n"] and found["`Hello \n"][1] == "String", "the string ends at the line break")
		assert(kinds("print('Hello \nend')")["end"][1] == "Keyword", "quoted strings end at a line break too")

		-- The code in an interpolated string is colored as code
		found = kinds("print(`Hello {player.Name}!`)")
		assert(found["`Hello {"][1] == "String", "the text before the code")
		assert(found["player"][1] == "none" and found["Name"][1] == "none", "the code")
		assert(found["}!`"][1] == "String", "the text after the code")
		found = kinds("print(`{workspace} and {{1}}`)")
		assert(found["workspace"][1] == "Global", "globals in the code")
		assert(found["} and {"][1] == "String", "between two pieces of code")
		assert(found["}`"][1] == "String", "a table in the code doesn't end it")
		found = kinds("print(`a {`b {c}`} d`)")
		assert(
			found["`b {"][1] == "String" and found["c"][1] == "none",
			"interpolated strings inside interpolated strings"
		)
		assert(found["} d`"][1] == "String", "the outer string goes on after the inner one")
		assert(
			kinds("print(`\\u{1F600} {x}`)")["`\\u{1F600} {"][1] == "String",
			"escaped code points aren't code"
		)
		assert(kinds("print(`\\{x}`)")["`\\{x}`"][1] == "String", "escaped braces aren't code")

		-- Members aren't colored as globals, whatever their name
		found = kinds("part.CFrame = CFrame.new()")
		assert(
			found["CFrame"][1] == "none" and found["CFrame"][2] == "Global",
			"a property named like a global"
		)
		found = kinds("label.Font = Enum.Font.Gotham")
		assert(found["Font"][1] == "none" and found["Font"][2] == "none", "a property and an enum")
		assert(found["Enum"][1] == "Global", "the global itself")
		assert(kinds("x = result.Instance")["Instance"][1] == "none", "after a dot")
		-- After ':' it's a method, which is a call, or a type, which is colored the same everywhere
		found = kinds("local function f(cf: CFrame): CFrame return cf end\ntype F = (CFrame) -> CFrame")
		for index = 1, 4 do
			assert(found["CFrame"][index] == "Global", "types are colored the same after ':' and '->'")
		end
		assert(kinds("obj:Destroy()")["Destroy"][1] == "Call", "methods are calls")
		assert(kinds("x = 'a' .. Vector3")["Vector3"][1] == "Global", "after '..' it's a global")
		assert(kinds("x = y :: Instance")["Instance"][1] == "Global", "after '::' it's a global")
		assert(kinds("x = part. CFrame")["CFrame"][1] == "none", "with a space after the dot")
		assert(kinds("part.Destroy(part)")["Destroy"][1] == "Call", "calls are still colored")
	end
end)

test("suggestions know types, members, instances and strings", function()
	local PROVIDER = {
		Global = function(name)
			if name == "game" then
				return { Kind = "Instance", Class = "DataModel" }
			elseif name == "workspace" then
				return { Kind = "Instance", Class = "Workspace", Children = { "Baseplate", "Left Arm" } }
			end
			return nil
		end,
		Members = function(value)
			local result = {
				{ Name = "Name", Kind = "Property" },
				{ Name = "FindFirstChild", Kind = "Method" },
				{ Name = "GetChildren", Kind = "Method" },
			}
			if value.Class == "DataModel" then
				table.insert(result, { Name = "GetService", Kind = "Method" })
			elseif value.Class == "Players" then
				table.insert(result, { Name = "LocalPlayer", Kind = "Property" })
			end
			for _, child in value.Children or {} do
				table.insert(result, { Name = child, Kind = "Child" })
			end
			return result
		end,
		Index = function(value, name)
			if value.Class == "Workspace" and name == "Baseplate" then
				return { Kind = "Instance", Class = "Part" }
			end
			return nil
		end,
		Call = function(value, name, given)
			if name == "GetService" then
				return { Kind = "Instance", Class = given[1] }
			elseif name == "GetChildren" then
				return { Kind = "Array", Of = { Kind = "Instance", Class = "Instance" } }
			elseif value.Kind == "Library" and value.Name == "Instance" then
				return { Kind = "Instance", Class = given[1] }
			end
			return nil
		end,
		Strings = function(_, name)
			if name == "GetService" then
				return { "Players", "Lighting", "ReplicatedStorage" }
			elseif name == "new" then
				return { "Part", "Model" }
			end
			return nil
		end,
	}
	local function suggest(source, options)
		local cursor = string.find(source, "|", 1, true)
		local text = string.gsub(source, "|", "")
		return Completion.complete(text, cursor, PROVIDER, options)
	end
	local function labels(source, options)
		local result = suggest(source, options)
		local names = {}
		for _, item in if result then result.Items else {} do
			table.insert(names, item.Label)
		end
		return names, result
	end
	local function suggests(source, label)
		local names = labels(source)
		assert(table.find(names, label), `{source} doesn't suggest {label}: {table.concat(names, ", ")}`)
	end
	local function suggestsNothing(source)
		local names = labels(source)
		assert(#names == 0, `{source} suggests {table.concat(names, ", ")}`)
	end

	suggests("local player = 1 print(pl|)", "player")
	suggests("pri|", "print")
	suggests("loc|", "local")
	suggests("math.fl|", "floor")
	suggests("string.|", "format")
	suggests("local s = 'x' s:|", "upper")
	suggests("('x'):|", "upper")
	suggests("Vector3.|", "new")
	suggests("local v = Vector3.new(1, 2, 3) v.|", "Magnitude")
	suggests("local c = CFrame.new() c.Position.|", "Unit")
	suggests("game:|", "GetService")
	suggests("local p = game:GetService('Players') p.|", "LocalPlayer")
	suggests("workspace.|", "Baseplate")
	suggests("workspace.Baseplate.|", "Name")
	suggests("for _, child in workspace:GetChildren() do child:| end", "FindFirstChild")
	suggests("for _, child in ipairs(workspace:GetChildren()) do child.| end", "Name")
	suggests('game:GetService("|', "Players")
	suggests("game:GetService('Rep|", "ReplicatedStorage")
	suggests('Instance.new("|', "Part")
	suggests("local a = Instance.new('Part') a.|", "Name")
	suggests("task.w|", "wait")
	suggests("gtfv|", "getfenv") -- Typed letters in order
	suggestsNothing("local pla|")
	suggestsNothing("-- pri|")
	suggestsNothing("print('pri|')")
	suggestsNothing("local x = 1|")
	suggestsNothing("unknownThing.|")
	suggestsNothing("game:Name|")

	local names = labels("game:|")
	assert(not table.find(names, "Name"), "only methods after :")
	local first = labels("local function format() end form|")
	assert(first[1] == "format", "locals come first")
	local _, spaced = labels("workspace.|")
	for _, item in spaced.Items do
		if item.Label == "Left Arm" then
			assert(
				item.Insert == '["Left Arm"]' and item.From == 10,
				"names that aren't identifiers are indexed"
			)
		end
	end
	local _, typed = labels("math.fl|")
	assert(typed.From == 6, "replaces the typed word")
	assert(#labels("|", { Explicit = true }) > 0, "explicit completion of nothing")
	local scoped = labels("do local inner = 1 end inn|")
	assert(not table.find(scoped, "inner"), "locals out of scope aren't suggested")
end)

test("suggestions follow what is typed and what can be used there", function()
	local PROVIDER = {
		Global = function(name)
			if name == "game" then
				return { Kind = "Instance", Class = "DataModel" }
			elseif name == "workspace" then
				return { Kind = "Instance", Class = "Workspace" }
			end
			return nil
		end,
		Members = function()
			return {
				{ Name = "Name", Kind = "Property" },
				{ Name = "Character", Kind = "Property" },
				{ Name = "CharacterAdded", Kind = "Event" },
				{ Name = "Humanoid", Kind = "Child" },
				{ Name = "HumanoidRootPart", Kind = "Child" },
				{ Name = "GetService", Kind = "Method" },
			}
		end,
		Index = function()
			return { Kind = "Instance", Class = "Instance" }
		end,
		Call = function(_, name, given)
			if name == "GetService" then
				return { Kind = "Instance", Class = given[1] }
			end
			return nil
		end,
	}
	local function suggest(source: string, explicit: boolean?)
		local cursor = string.find(source, "|", 1, true)
		local text = string.gsub(source, "|", "")
		return Completion.complete(text, cursor, PROVIDER, { Explicit = explicit })
	end
	local function labels(source: string, explicit: boolean?): { string }
		local result = suggest(source, explicit)
		local names = {}
		for _, item in if result then result.Items else {} do
			table.insert(names, item.Label)
		end
		return names
	end
	local function suggests(source: string, label: string, explicit: boolean?)
		local names = labels(source, explicit)
		assert(table.find(names, label), `{source} doesn't suggest {label}: {table.concat(names, ", ")}`)
	end
	local function suggestsNothing(source: string, explicit: boolean?)
		local names = labels(source, explicit)
		assert(#names == 0, `{source} suggests {table.concat(names, ", ")}`)
	end

	-- A word that's already typed in full closes the suggestions, so Enter ends the line or runs the code
	suggestsNothing("for i = 1, 10 do|")
	suggestsNothing("if x then\nelse|")
	suggestsNothing("workspace.Part.Parent = nil|")
	suggestsNothing("local player = game:GetService('Players')\nlocal n = player.Name|")
	suggestsNothing("local c = workspace.Character|")
	suggestsNothing("local hum = workspace.Humanoid|")
	suggestsNothing("local f = math.floor|")
	-- They're back while the word goes on, and on request
	suggests("local hum = workspace.Humanoid|", "HumanoidRootPart", true)
	suggests("local hum = workspace.HumanoidR|", "HumanoidRootPart")
	suggests("local c = workspace.Character|", "CharacterAdded", true)
	suggests("for i = 1, 10 do|", "do", true)
	assert(labels("local c = workspace.Character|", true)[1] == "Character", "what's typed comes first")
	assert(labels("local done = 1\nwhile do|", true)[1] == "do", "what's typed comes first, before locals")
	suggests("local done = 1\nwhile do|", "done", true)
	suggests("local done = 1\nprint(don|)", "done")

	-- A local isn't visible in its own value
	do
		local names = labels("local enemies = workspace.Enemies\nlocal enemy = ene|")
		assert(names[1] == "enemies", `the local being declared isn't suggested: {table.concat(names, ", ")}`)
		assert(not table.find(names, "enemy"), "the local being declared isn't suggested")
	end
	suggestsNothing("local humanoid = hum|")
	suggests("local humanoid = 1\nhum|", "humanoid")
	suggests("local abc = 1\nab|", "abc")
	suggests("local abc = 1 ab|", "abc")
	suggests("local abc = 1\n|", "abc", true)
	suggests("local abc = 1; |", "abc", true)
	assert(not table.find(labels("local abc = |", true), "abc"), "not while its value is being written")
	assert(not table.find(labels("local abc = 1 + |", true), "abc"), "not while its value goes on")
	-- It can be used once its statement ends, even in the same line
	suggests("local x, y = 1, 2 print(x|)", "x", true)
	suggests("local x = if true then 1 else 2\nprint(|)", "x", true)
	assert(
		not table.find(labels("local x = if true then 1 else |", true), "x"),
		"not in its own if-expression"
	)
	-- Its type comes from the earlier local of the same name
	suggests("local gui = game\nlocal gui = gui.|", "GetService")
	suggests("local gui = game\nlocal gui2 = gui.|", "GetService")

	-- Locals that are out of scope aren't suggested as globals
	assert(
		not table.find(labels("do local ok, response = pcall(print) end\nresp|"), "response"),
		"a second local"
	)
	assert(not table.find(labels("for index = 1, 3 do end\ninde|"), "index"), "a loop variable")
	assert(not table.find(labels("type Foo = string\nFo|"), "Foo"), "a type")
	suggests("first, second = 1, 2\nsec|", "second")

	-- Globals assigned after the cursor can be given
	do
		local text = "pri|\nfunction helper() end"
		local cursor = string.find(text, "|", 1, true)
		local source = string.gsub(text, "|", "")
		local result = Completion.complete(source, cursor, PROVIDER, { Globals = { helper = true } })
		local found = false
		for _, item in result.Items do
			found = found or (item.Label == "helper" and item.Kind == "Global")
		end
		assert(not found, "helper doesn't match pri")
		result = Completion.complete("hel", 4, PROVIDER, { Globals = { helper = true } })
		assert(
			result and result.Items[1].Label == "helper" and result.Items[1].Kind == "Global",
			"given globals"
		)
	end

	-- Comments
	suggestsNothing("--[TODO] fix pri|")
	suggestsNothing("--[==[ a pri|")
	suggestsNothing("print(1) -- pri|")
	suggests("-- note\npri|", "print")
	suggests("-- note\n|", "print", true)
	suggests("print(1) -- note\n  |", "print", true)
	suggests("--[[ note ]] pri|", "print")
	suggests("--[==[ a ]==]\npri|", "print")
end)

test("Beautify lays out blocks, tables and code on one line", function()
	-- Beautify
	check(
		"blocks",
		Format.beautify(
			"local function f(x)\nif x then\nreturn 1\nelseif x == 2 then\nreturn 2\nelse\nreturn 3\nend\nend\n"
		),
		"local function f(x)\n    if x then\n        return 1\n    elseif x == 2 then\n        return 2\n    else\n        return 3\n    end\nend\n"
	)
	check(
		"a callback is one level",
		Format.beautify("task.spawn(function()\nprint(1)\nend)\n"),
		"task.spawn(function()\n    print(1)\nend)\n"
	)
	check(
		"tables and loops",
		Format.beautify(
			"local t = {\n1,\n{\n2,\n},\n}\nfor i = 1, 3 do\n  while true do\nbreak\n      end\nend\nrepeat\nx += 1\nuntil x > 3"
		),
		"local t = {\n    1,\n    {\n        2,\n    },\n}\nfor i = 1, 3 do\n    while true do\n        break\n    end\nend\nrepeat\n    x += 1\nuntil x > 3\n"
	)
	check(
		"strings and comments across lines stay as they are",
		Format.beautify("do\nlocal s = [[\n  keep\n    this]]\n--[[\n  and this\n]]\nend"),
		"do\n    local s = [[\n  keep\n    this]]\n    --[[\n  and this\n]]\nend\n"
	)
	check("blank lines and trailing spaces", Format.beautify("a()   \n\n\n\nb()\n\n"), "a()\n\nb()\n")
	assert(Format.beautify("local s = 'unfinished") == nil, "an unfinished string isn't beautified")

	-- If-expressions open no blocks: a statement after one isn't indented further
	local expressions = table.concat({
		"local a = if x then 1 else 2",
		"local b = f(if x then 1 elseif y then 2 else 3)",
		'print(`{if x then "a" else "b"}`)',
		"local c = if x then if y then 1 else 2 else 3",
		"return function()",
		"if x then",
		"y()",
		"end",
		"end",
		"",
	}, "\n")
	local expected = table.concat({
		"local a = if x then 1 else 2",
		"local b = f(if x then 1 elseif y then 2 else 3)",
		'print(`{if x then "a" else "b"}`)',
		"local c = if x then if y then 1 else 2 else 3",
		"return function()",
		"    if x then",
		"        y()",
		"    end",
		"end",
		"",
	}, "\n")
	local indented = Format.beautify(expressions)
	assert(indented == expected, `if-expressions:\n{indented}`)

	-- Code on one line, as minified, is laid out again: a statement per line, blocks indented
	local oneLine = "local function f(a,b) if a then return a+b elseif b then return-b else return nil end end "
		.. "for i=1,3 do print(f(i,2)) end local t={x=1,y={2,3}} while false do end"
	assert(Format.beautify(oneLine) == table.concat({
		"local function f(a, b)",
		"    if a then",
		"        return a + b",
		"    elseif b then",
		"        return -b",
		"    else",
		"        return nil",
		"    end",
		"end",
		"for i = 1, 3 do",
		"    print(f(i, 2))",
		"end",
		"local t = { x = 1, y = { 2, 3 } }",
		"while false do",
		"end",
		"",
	}, "\n"), `laid out again:\n{Format.beautify(oneLine)}`)
	-- Types, methods and empty functions keep their shape
	assert(
		Format.beautify(
			"local x:number?=nil function M:go(n:number):string return `{n}` end local f=function() end"
		)
			== "local x: number? = nil\nfunction M:go(n: number): string\n    return `{n}`\nend\nlocal f = function() end\n",
		Format.beautify(
			"local x:number?=nil function M:go(n:number):string return `{n}` end local f=function() end"
		)
	)
end)

test("Minified code means the same", function()
	-- Minify: the result runs the same
	local source = [==[
-- Adds numbers
local function add(a, b) --[[ two of them ]]
	return a + b
end
local t = { 1, 2, n = -(-3) }
local x = 1 .. "" .. 2
local y = 5 - -2
local s = `sum {add(t[1], t[2])} and {t.n}`
return add(x, 1), y, s, [[long]], #t
]==]
	local minified = Format.minify(source) :: string
	assert(
		not string.find(minified, "\n") and not string.find(minified, "Adds numbers"),
		`on one line, without comments: {minified}`
	)
	assert(#minified < #source * 0.75, `shorter ({#minified} of {#source})`)
	local function run(code: string)
		return table.pack(luau.load(code)())
	end
	local before, after = run(source), run(minified)
	for index = 1, before.n do
		assert(
			before[index] == after[index],
			`result {index} is the same: {before[index]} and {after[index]}\n{minified}`
		)
	end
	assert(Format.minify("print('x") == nil, "an unfinished string isn't minified")

	-- Minify gives locals short names, which compile to the same code as without
	local function bytecode(code: string)
		return luau.compile(code, { debugLevel = 0, optimizationLevel = 1 })
	end
	for _, code in
		{
			"local total = 0 for index, value in ipairs({1, 2}) do total += index * value end print(total)",
			"local self = {} function self:Get(key) return self[key] end print(self:Get('x'))", -- A method's own self
			"local resized\nresized, other = 1, 2 print(resized)", -- A local with no value, then a statement
			"local function f(...) local a, b = 1, ...\nif a then return b end end print(f(1))", -- if after ...
			"local x = 1 local t = { f = function() x = 2 end, x = x } print(t)", -- = in a function in a table
			"local function f(): number? if true then return nil end return 1 end print(f())", -- if after a type
			"local count = 1 repeat local step = count count += step until step > 4 print(count)",
			"local name = 'a' print(`{name}!`, { name = name }, name)",
		}
	do
		local short = assert(Format.minify(code))
		local plain = assert(Format.minify(code, { Rename = false }))
		assert(#short <= #plain, `names don't get longer: {short}`)
		assert(bytecode(short) == bytecode(plain), `the same code after renaming:\n{code}\n{short}`)
	end
	assert(Format.minify("print(game, workspace)") == "print(game,workspace)", "globals keep their names")
	assert(
		Format.minify("local value = 1 local other = 2 print(value + other)")
			== "local a=1 local b=2 print(a+b)",
		Format.minify("local value = 1 local other = 2 print(value + other)")
	)
	-- A global named like a short name stays clear of the locals
	assert(
		Format.minify("local value = 1 print(a, value)") == "local b=1 print(a,b)",
		Format.minify("local value = 1 print(a, value)")
	)
end)

test("suggestions that were picked come first", function()
	local function first(): string
		return Completion.complete("ta", 3, { Global = function() end }, {}).Items[1].Label
	end
	local before = first()
	local other = if before == "task" then "table" else "task"
	for _ = 1, 3 do
		Completion.remember(other)
	end
	assert(first() == other, `{first()} comes before {other}`)
end)

test("the rest of a word finds the same as asking for it anew", function()
	-- The code before a word is only read once, which must not change what is suggested
	local source = fs.readFile("src/Shared/Luau/Linter.luau")
	source = string.sub(source, 1, 9000)
	local function ask(cursor: number): string
		local result = Completion.complete(source, cursor, {})
		if not result then
			return "nothing"
		end
		local names = {}
		for _, item in result.Items do
			table.insert(names, `{item.Label} {item.Kind} {item.Detail}`)
		end
		return `{result.From} {table.concat(names, ", ")}`
	end
	local count = 0
	for start, word in string.gmatch(source, "()([%a_][%w_]+)") do
		count += 1
		if count % 17 == 0 then
			local typed = {}
			for index = 1, math.min(#word, 6) do
				typed[index] = ask(start + index)
			end
			for index, found in typed do
				Completion.complete("x", 2, {}) -- So that it is read again
				local expected = ask(start + index)
				assert(found == expected, `{string.sub(word, 1, index)}:\n{found}\n{expected}`)
			end
		end
	end
	assert(count > 500)
end)

test("Enter after script or plugin doesn't put another name there", function()
	for _, name in { "script", "plugin", "PluginManager" } do
		for _, source in { name, `print({name}` } do
			assert(Completion.complete(source, #source + 1, {}) == nil, source)
			assert(Completion.complete(source, #source + 1, {}, { Explicit = true }) == nil, source)
		end
	end
	assert(Completion.complete("scrip", 6, {}) == nil or #Completion.complete("scrip", 6, {}).Items > 0)
	local given = {
		Global = function()
			return { Kind = "Any" }
		end,
		Members = function()
			return { { Name = "scripted", Kind = "Property" } }
		end,
	}
	assert(Completion.complete("game.script", 12, given).Items[1].Label == "scripted", "members are others")
end)

test("what methods return is known also when it has no name in code", function()
	local path = "src/Shared/Luau/Classes.luau"
	local function capabilities()
		return {
			Contains = function()
				return true
			end,
		}
	end
	local methods = {
		{ Name = "GetPartsInPart", ReturnType = { EngineType = "Instances" } },
		{ Name = "GetTouchingParts", ReturnType = { EngineType = "Objects", ScriptType = "table" } },
		{ Name = "GetMass", ReturnType = { EngineType = "float", ScriptType = "number" } },
		{ Name = "GetName", ReturnType = { EngineType = "string", ScriptType = "string" } },
		{ Name = "Clear" },
	}
	local reflection = {
		GetClasses = function()
			return { { Name = "Workspace", Permits = {} } }
		end,
		GetMethodsOfClass = function()
			return methods
		end,
		GetPropertiesOfClass = function()
			return {}
		end,
		GetEventsOfClass = function()
			return {}
		end,
	}
	local api = luau.load(fs.readFile(path), {
		debugName = path,
		environment = {
			game = {
				GetService = function()
					return reflection
				end,
			},
			Enum = {
				SecurityCapability = {
					GetEnumItems = function()
						return {}
					end,
				},
			},
			SecurityCapabilities = { fromCurrent = capabilities, new = capabilities },
		} :: any,
	})()()
	local found = {}
	for _, method in api.Classes.Workspace.Functions do
		found[method.Name] = method.ReturnType or "nothing"
	end
	assert(found.GetPartsInPart == "Instances" and found.GetTouchingParts == "Objects")
	assert(found.GetMass == "float" and found.GetName == "string" and found.Clear == "nothing")
end)

test("the difference of two texts is what was edited", function()
	local Text = luau.load(fs.readFile("src/Shared/CodeEditor/Text.luau"), { debugName = "Text" })()
	local long = string.rep("0123456789", 300)
	for _, case in
		{
			{ "", "", "", "", 1 },
			{ "", "a", "", "a", 1 },
			{ "abc", "abxc", "", "x", 3 },
			{ "aa", "aaa", "", "a", 3 },
			{ long, long, "", "", #long + 1 },
			{ long, `x{long}`, "", "x", 1 },
			{ long, `{long}x`, "", "x", #long + 1 },
			{ `{long}ab{long}`, `{long}x{long}`, "ab", "x", #long + 1 },
			{ long .. long, long, long, "", #long + 1 },
		}
	do
		local removed, inserted, at = Text.difference(case[1], case[2])
		assert(removed == case[3] and inserted == case[4] and at == case[5], `{case[1]} to {case[2]}`)
	end
	assert(Text.positionOf("ab\ncde\n", 2, 2) == 5 and Text.positionOf("ab\ncde\n", 1, 9) == 3)
	assert(Text.positionOf("ab\ncde\n", 9, 1) == 8 and Text.positionOf("", 1, 1) == 1)
	assert(
		Text.isWordTyped("a") and Text.isWordTyped("work") and Text.isWordTyped(":") and Text.isWordTyped('"')
	)
	assert(not Text.isWordTyped("") and not Text.isWordTyped("a b") and not Text.isWordTyped("\n"))
end)

Harness.finish()
