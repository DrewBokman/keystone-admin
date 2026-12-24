--[[
	Copies what the scripts in src/Fragments share into each of them, between lines like "-- <beat>" and "-- </beat>".
	Every one has to work without the others and without any module, so they can't require it.

		lune run scripts/fragments.luau          writes the scripts
		lune run scripts/fragments.luau check    fails when one of them is out of date
]]

local fs = require("@lune/fs")
local process = require("@lune/process")

local SCRIPTS = {
	"src/Fragments/Link.local.luau",
	"src/Fragments/Body.local.luau",
	"src/Fragments/Engine/Engine.local.luau",
	"src/Fragments/Face.local.luau",
}
local BLOCKS = { beat = "scripts/blocks/Beat.luau", functions = "scripts/blocks/Functions.luau" }

local isCheck = process.args[1] == "check"
local isStale = false
for _, path in SCRIPTS do
	local source = fs.readFile(path)
	local result = source
	for name, from in BLOCKS do
		local first, last = `-- <{name}>\n`, `-- </{name}>\n`
		local _, start = string.find(result, first, 1, true)
		local finish = string.find(result, last, 1, true)
		if start and finish then
			local note = `-- From {from}. Change it there and run scripts/fragments.luau.\n`
			result = string.sub(result, 1, start) .. note .. fs.readFile(from) .. string.sub(result, finish)
		end
	end
	if result ~= source then
		isStale = true
		if not isCheck then
			fs.writeFile(path, result)
			print(`Wrote {path}`)
		end
	end
end

if isCheck and isStale then
	print("src/Fragments is out of date. Run: lune run scripts/fragments.luau")
	process.exit(1)
end
