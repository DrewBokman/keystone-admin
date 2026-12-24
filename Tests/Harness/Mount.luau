--!nocheck
--[[
	Turns a source folder into instances by Rojo's rules, as configured in this repository
	(emitLegacyScripts = false): *.server.luau and *.client.luau become Scripts with the matching
	RunContext, *.luau becomes a ModuleScript, and init files turn their folder into a script.
]]
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Datatypes = require("./Datatypes")
local Instances = require("./Instances")

local Enum = Datatypes.Enum

local Mount = {}

local function scriptKind(fileName)
	local base = fileName:match("^(.*)%.server%.luau?$")
	if base then
		return base, "Script", "Server"
	end
	base = fileName:match("^(.*)%.client%.luau?$")
	if base then
		return base, "Script", "Client"
	end
	base = fileName:match("^(.*)%.local%.luau?$")
	if base then
		return base, "LocalScript", nil
	end
	base = fileName:match("^(.*)%.luau?$")
	if base then
		return base, "ModuleScript", nil
	end
	return nil
end

local function makeScript(world, name, className, context, path, relative)
	local record = Instances.create(world, className)
	record.props.Name = name
	if context then
		record.props.RunContext = Enum.RunContext[context]
	end
	record.source = {
		path = path,
		-- Read here, because Lune's file functions cannot be called from the harness's own threads.
		text = fs.readFile(path),
		relative = relative,
		isConfig = relative == "Config.luau",
	}
	return record
end

local function toSource(value, indent)
	if type(value) == "table" then
		local parts = {}
		for key, entry in value do
			table.insert(parts, `[{toSource(key)}] = {toSource(entry)}`)
		end
		return "{ " .. table.concat(parts, ", ") .. " }"
	elseif type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

local function applyMeta(record, path)
	if not fs.isFile(path) then
		return
	end
	local meta = serde.decode("json", fs.readFile(path))
	for name, value in meta.properties or {} do
		record.proxy[name] = value
	end
	for name, value in meta.attributes or {} do
		Instances.setAttribute(record, name, value)
	end
end

--- What a folder without an init script becomes: a Folder, unless its meta file names a class.
local function folderClass(metaPath)
	local meta = if fs.isFile(metaPath) then serde.decode("json", fs.readFile(metaPath)) else {}
	return meta.className or "Folder"
end

local mountFolder

local function fromJsonModel(world, model, fallbackName)
	local record = Instances.create(world, model.ClassName or model.className)
	record.props.Name = model.Name or model.name or fallbackName
	for name, value in model.Properties or model.properties or {} do
		record.proxy[name] = value
	end
	for _, child in model.Children or model.children or {} do
		Instances.setParent(fromJsonModel(world, child, child.ClassName or child.className), record)
	end
	return record
end

local function mountFile(world, path, relative, fileName)
	local name, className, context = scriptKind(fileName)
	if name then
		local record = makeScript(world, name, className, context, path, relative)
		applyMeta(record, `{path:gsub("[^/]+$", "")}{name}.meta.json`)
		return record
	elseif fileName:find("%.meta%.json$") or fileName:sub(1, 1) == "." or fileName:find("%.md$") then
		return nil
	elseif fileName:find("%.model%.json$") then
		return fromJsonModel(
			world,
			serde.decode("json", fs.readFile(path)),
			(fileName:gsub("%.model%.json$", ""))
		)
	end
	local extension = fileName:match("%.(%w+)$")
	local base = fileName:gsub("%.%w+$", "")
	if extension == "json" or extension == "toml" then
		local record = makeScript(world, base, "ModuleScript", nil, path, relative)
		record.source.text = "return " .. toSource(serde.decode(extension, fs.readFile(path)))
		return record
	elseif extension == "txt" then
		local record = Instances.create(world, "StringValue")
		record.props.Name = base
		record.props.Value = fs.readFile(path)
		return record
	end
	return error(`Harness: mounting {path} not implemented`)
end

function mountFolder(world, path, relative, name)
	local record
	local entries = fs.readDir(path)
	table.sort(entries)
	for _, entry in entries do
		local base, className, context = scriptKind(entry)
		if base == "init" then
			assert(not record, `{path} has more than one init script`)
			record = makeScript(world, name, className, context, `{path}/{entry}`, `{relative}{entry}`)
		end
	end
	record = record or Instances.create(world, folderClass(`{path}/init.meta.json`))
	record.props.Name = name
	applyMeta(record, `{path}/init.meta.json`)
	for _, entry in entries do
		local child
		if fs.isDir(`{path}/{entry}`) then
			child = mountFolder(world, `{path}/{entry}`, `{relative}{entry}/`, entry)
		elseif not entry:find("^init[%.]") then
			child = mountFile(world, `{path}/{entry}`, `{relative}{entry}`, entry)
		end
		if child then
			Instances.setParent(child, record)
		end
	end
	return record
end

--- Mounts a folder (or init module) and returns its record, not yet parented.
function Mount.mount(world, path, name)
	return mountFolder(world, path, "", name)
end

return Mount
