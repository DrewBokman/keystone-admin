--[[
	The description of settings, and how a server makes values out of Config.luau and of what is saved. Without the page
	and without saving, which SettingsSaved.spec and SettingsAbuse.spec are about.
]]

local fs = require("@lune/fs")

local Harness = require("./Harness")
local Modules = require("../scripts/modules")
local SettingsServer = require("./SettingsServer")
local test = Harness.test

local module = SettingsServer.module

local function same(a, b, path)
	path = path or "value"
	if type(a) ~= "table" or type(b) ~= "table" then
		assert(a == b, `{path}: got {tostring(a)}, expected {tostring(b)}`)
		return
	end
	for key, value in a do
		same(value, b[key], `{path}.{tostring(key)}`)
	end
	for key in b do
		assert(a[key] ~= nil, `{path}.{tostring(key)} is missing`)
	end
end

--- Sources of the server, by path.
local function readSources(folder, sources)
	sources = sources or {}
	for _, name in fs.readDir(folder) do
		local path = `{folder}/{name}`
		if fs.isDir(path) then
			if name ~= "Lumen" and name ~= "Dex_Client" then
				readSources(path, sources)
			end
		elseif string.match(name, "%.luau$") then
			sources[path] = fs.readFile(path)
		end
	end
	return sources
end

--- All of the server's own modules, those of features included.
local function readServer()
	local sources = {}
	for _, folder in Modules.getFolders("Server") do
		readSources(`src/{folder}`, sources)
	end
	return sources
end

--- Server modules and what counts with some saved values: { [level] = { [path] = value } }.
local function use(world, levels, options)
	local Settings, Document = module(world, "Settings"), module(world, "Settings.Document")
	local document = Document.new()
	local rev = 0
	for level, values in levels do
		for path, value in values do
			rev += 1
			if level ~= "all" and not document.Places[level] then
				document.Places[level] = {}
			end
			Document.GetLevel(document, level)[path] = { V = value, R = rev, At = 0, By = 1 }
		end
	end
	Settings.Use(document, options and options.Blocked)
	return Settings
end

--- Goes through what Config.luau returns, and fails when something has no entry or another default.
local function compareWithSchema(world, config)
	local Schema = module(world, "Settings.Schema")
	local known, found = {}, {}
	for _, option in Schema.Options do
		known[option.Path] = option
	end
	local function walk(value, path)
		local option = known[path]
		if option then
			found[path] = true
			same(value, option.Default, path)
		elseif Schema.Maps[path] then
			for name in value do
				assert(
					known[`{path}.{name}`],
					`{path}.{name} has no entry in src/Server/Settings/Schema.luau`
				)
			end
		else
			assert(type(value) == "table", `{path} has no entry in src/Server/Settings/Schema.luau`)
			assert(next(value) ~= nil, `{path} has no entry in src/Server/Settings/Schema.luau`)
			for name, entry in value do
				walk(entry, `{path}.{name}`)
			end
		end
	end
	for name, value in config do
		if name ~= "Roles" and name ~= "Commands" then
			walk(value, name)
		end
	end

	local text = fs.readFile("src/Config.luau")
	for path, option in known do
		local map = string.match(path, "^(.*)%.[%w_]+$")
		if not found[path] and not (map and Schema.Maps[map]) then
			-- One that is left out has to be explained in a comment there at least.
			local name = string.match(path, "([%w_]+)$")
			assert(string.find(text, name, 1, true), `{path} isn't in Config.luau`)
		end
	end
	for _, role in config.Roles do
		for name, value in role do
			if name == "Members" then
				for part in value do
					assert(
						Schema.RoleFields[`Members.{part}`],
						`a role has Members.{part}, which has no entry`
					)
				end
			else
				assert(name == "Id" or Schema.RoleFields[name], `a role has {name}, which has no entry`)
			end
		end
	end
end

test("every setting of Config.luau has an entry with the same default, and the other way round", function()
	local world = SettingsServer.new({ hidden = true })
	compareWithSchema(world, world:require(world.game.ServerScriptService.Keystone.Config))
	world:assertNoErrors()
end)

test("a setting without an entry, or with another default, is noticed", function()
	local world = SettingsServer.new({ hidden = true })
	local config = world:require(world.game.ServerScriptService.Keystone.Config)
	local function complains(expected)
		local ok, problem = pcall(compareWithSchema, world, config)
		assert(not ok and string.find(tostring(problem), expected, 1, true), `{ok} {problem}`)
	end
	config.Moderation.NewThing = true
	complains("Moderation.NewThing has no entry")
	config.Moderation.NewThing = nil
	config.NewSection = { Enabled = true }
	complains("NewSection.Enabled has no entry")
	config.NewSection = nil
	config.Moderation.WarningDays = 30
	complains("Moderation.WarningDays: got 30, expected 365")
end)

test("every entry is complete, and its default passes its own rule", function()
	local world = SettingsServer.new()
	local Schema = module(world, "Settings.Schema")
	local OptionRules = world:require(world.game.ServerScriptService.Keystone.Shared.OptionRules)
	local groups, used = {}, {}
	for _, group in Schema.Groups do
		groups[group.Id] = true
		assert(group.Label ~= "" and group.Explain ~= "" and group.Icon ~= "")
	end
	local function check(option)
		assert(groups[option.Group], `{option.Path}: there is no group {option.Group}`)
		used[option.Group] = true
		assert(#option.Label > 0 and #option.Label <= 60, `{option.Path}: Label`)
		for _, name in { "Explain", "Lock", "OnlyOff", "When" } do
			local text = option[name]
			if text or name == "Explain" then
				assert(string.match(text, "^%u.*%.$"), `{option.Path}: {name} has to be a sentence: {text}`)
			end
		end
		if option.Default == nil then
			assert(
				option.None or option.Path == "Name" or option.Path == "Level",
				`{option.Path} has no default`
			)
		else
			local usable, problems = OptionRules.Read(option.Rule, option.Default)
			same(usable, option.Default, option.Path)
			assert(#problems == 0, `{option.Path}: {problems[1]}`)
		end
		if option.Rule.Kind == "choice" then
			assert(#option.Rule.Choices > 0, option.Path)
		end
	end
	for _, option in Schema.Options do
		check(option)
	end
	for _, fields in { Schema.RoleFields, Schema.CommandFields } do
		for _, option in fields do
			check(option)
		end
	end
	for id in groups do
		assert(used[id], `nothing is in the group {id}`)
	end
	-- What comes with Keystone is described as well: a permission that is asked for somewhere is one of a command, or
	-- has words of its own.
	local known = table.clone(Schema.Permissions)
	for _, command in module(world, "Registry").GetRegistered() do
		known[command.Permission] = true
	end
	for path, source in readServer() do
		for permission in string.gmatch(source, 'Permissions%.Has%([%w_%.]+, "([%w_%.]+)"%)') do
			assert(
				known[permission],
				`{path} asks for {permission}, which Schema.Permissions doesn't explain`
			)
		end
	end
end)

test("settings that are read exist, and no module keeps one from when it was loaded", function()
	local world = SettingsServer.new()
	local Settings, Schema = module(world, "Settings"), module(world, "Settings.Schema")
	local sections = {}
	for _, option in Schema.Options do
		local section, name = string.match(option.Path, "^(%w+)%.(%w+)")
		if section then
			sections[section] = sections[section] or {}
			sections[section][name] = true
		end
	end
	-- Made out of others.
	sections.Interface.Themes, sections.Interface.SceneBlur = true, true
	assert(Schema.Find("Warps").Option.Lock)
	--- What is only ever decided when a server starts, and by Config.luau alone.
	local MAY = {
		["src/Features/Code/Server/Code/init.luau"] = "CodeExecution",
		["src/Features/Code/Server/Commands.luau"] = "CodeExecution",
		["src/Server/Store.luau"] = "DataStoreName",
	}

	for path, source in readServer() do
		if string.find(path, "src/Server/Settings/", 1, true) then
			continue
		end
		for section, name in string.gmatch(source, "[^%w]Settings%.(%u%w+)%.(%w+)") do
			if sections[section] then
				assert(sections[section][name], `{path} reads Settings.{section}.{name}, which doesn't exist`)
			end
		end
		for line in string.gmatch(source, "[^\n]+") do
			-- A line that isn't indented runs when the module loads.
			local name = string.match(line, "^[%w_ ]*.-[^%w_%.]Settings%.(%u%w+)")
			local isCode = string.match(line, "^%a") and not string.match(line, "^function")
			if
				name
				and isCode
				and Settings[name] ~= nil
				and type(Settings[name]) ~= "function"
				and name ~= "Changed"
			then
				local isMade = MAY[path] == name
					-- Can't change in the game.
					or name == "Warps"
					-- Names of files.
					or string.find(line, "Settings.Interface.Themes", 1, true) ~= nil
					-- Follows them right below.
					or (name == "Roles" and string.match(path, "Permissions%.luau$") ~= nil)
				assert(isMade, `{path} keeps a setting from when it was loaded: {line}`)
			end
		end
	end
end)

test("the last level that has a usable value wins, setting by setting", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.Interface.Prefix = "!"
			config.Moderation.WarningsBeforeKick = 5
		end,
	})
	local Settings = use(world, {
		all = {
			["Interface.Prefix"] = "?",
			["Interface.Theme"] = "Paper",
			["Moderation.WarningsBeforeKick"] = "many",
			["Limits.MaxChain"] = 2,
		},
		["100"] = { ["Interface.Prefix"] = ">", ["Limits.MaxChain"] = -1, ["Limits.CommandBurst"] = 1e9 },
		["200"] = { ["Limits.LogLength"] = 50 },
	})
	local Layers = module(world, "Settings.Layers")
	same(Settings.Interface.Prefix, ">")
	same(Settings.Moderation.WarningsBeforeKick, 5)
	same(Settings.Limits.MaxChain, 2)
	same(Settings.Limits.LogLength, 500)
	-- Too much is as much as there can be.
	same(Settings.Limits.CommandBurst, 1000)
	local value = Settings.GetLayered().Values["Limits.MaxChain"]
	assert(value.Place.Unused and not value.All.Unused, "the page isn't told which one is wrong")
	same(value.Config.V, 8)
	same(Layers.Get(Settings.GetLayered(), "Interface.Prefix"), ">")
	Settings.Use(nil)
	same(Settings.Interface.Prefix, "!")
	-- What is saved wrongly is no mistake in Config.luau, so nobody is told about that one.
	world:assertNoErrors()
end)

test("Config.luau isn't held to how much something can be on the page", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.Limits.CommandBurst = 100000
			config.Moderation.WarningDays = 100000
			config.Rules = table.create(60, "Be kind.")
			for index in config.Rules do
				config.Rules[index] = `Rule {index}. {string.rep("x", 600)}`
			end
		end,
	})
	local Settings = module(world, "Settings")
	same(Settings.Limits.CommandBurst, 100000)
	same(Settings.Moderation.WarningDays, 100000)
	same(#Settings.Rules, 60)
	world:assertNoErrors()
end)

test("a safe start goes by Config.luau alone, but the page still shows what is saved", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.InGameSettings.IgnoreSaved = true
		end,
	})
	local Settings = use(world, { all = { ["Interface.Prefix"] = "?", ["Roles.admin.Exists"] = false } })
	same(Settings.Interface.Prefix, ";")
	assert(Settings.Roles[2].Id == "admin")
	same(Settings.GetLayered().Values["Interface.Prefix"].All.V, "?")
	assert(Settings.GetLayered().Values["Interface.Prefix"].All.Unused)
end)

test("nothing saved can change who may use the page, how to get out, or turn code on", function()
	local world = SettingsServer.new()
	local Schema = module(world, "Settings.Schema")
	local values = {
		["InGameSettings.Enabled"] = false,
		["InGameSettings.Users"] = { 12 },
		["InGameSettings.IgnoreSaved"] = true,
		["CreatorIsOwner"] = false,
		["StudioIsOwner"] = false,
		["DataStoreName"] = "Other",
		["CodeExecution.Enabled"] = true,
		["CodeExecution.MaxCodeLength"] = 5e5,
		["CodeExecution.Maximum.Busy"] = 0,
		["Roles.player.Level"] = 5000,
		["Roles.player.Members.Users"] = { 12 },
		["Roles.player.Exists"] = false,
		["Commands.kick.Permission"] = "general.help",
	}
	local before = module(world, "Settings").GetLayered()
	local Settings = use(world, { all = values, ["100"] = values })
	local Layers = module(world, "Settings.Layers")
	for path in values do
		same(Layers.Get(Settings.GetLayered(), path), Layers.Get(before, path), path)
	end
	assert(Settings.InGameSettings.Enabled and next(Settings.InGameSettings.Users) == nil)
	assert(not Settings.CodeExecution.Enabled and Settings.CreatorIsOwner)
	same(Settings.Roles[#Settings.Roles].Id, "player")
	-- All that is locked is explained.
	for _, option in Schema.Options do
		if option.Group == "file" then
			assert(option.Lock, option.Path)
		end
	end
	world:assertNoErrors()
end)

test("what doesn't fit together gives way, the newest first", function()
	local world = SettingsServer.new()
	local Settings = use(world, {
		all = { ["Interface.PanelKey"] = "Semicolon", ["AntiCheat.NoticeAt"] = 150 },
	})
	same(Settings.Interface.PanelKey, "F4")
	same(Settings.AntiCheat.NoticeAt, 30)
	local cell = Settings.GetLayered().Values["Interface.PanelKey"].All
	assert(cell.Unused == "Semicolon already opens the command bar.", cell.Unused)
	world:assertNoErrors()
end)

test("one bad entry doesn't cost the rest of a list, and what is taken away stays away", function()
	local world = SettingsServer.new()
	local Settings = use(world, {
		all = {
			["Roles.admin.Members.Users"] = { 2, "bob", 4.5, 2, 9 },
			["Roles.moderator.Permissions"] = { "moderation.*", "-moderation ban!", "x y" },
			["Roles.helper.Permissions"] = { "logs.*", "-" },
		},
	})
	local byId = {}
	for _, role in Settings.Roles do
		byId[role.Id] = role
	end
	same(byId.admin.Users, { [2] = true, [9] = true })
	same(byId.moderator.Permissions, { "moderation.*", "-moderation.*" })
	same(byId.helper.Permissions, { "logs.*", "-*" })
end)

test("anything at all can be in the data store without stopping the server", function()
	local world = SettingsServer.new()
	local Document, Settings = module(world, "Settings.Document"), module(world, "Settings")
	local Schema = module(world, "Settings.Schema")
	local paths =
		{ "", "Roles", "Roles.", "Roles.x.Exists", "Roles.__index.Level", "Commands.kick", "Nothing.Here" }
	for _, option in Schema.Options do
		table.insert(paths, option.Path)
	end
	for name in Schema.RoleFields do
		table.insert(paths, `Roles.admin.{name}`)
		table.insert(paths, `Roles.player.{name}`)
		table.insert(paths, `Roles.new.{name}`)
	end
	for name in Schema.CommandFields do
		table.insert(paths, `Commands.kick.{name}`)
	end
	local GARBAGE = {
		0,
		-1,
		0 / 0,
		math.huge,
		1.5,
		"",
		"\0\255",
		string.rep("x", 5000),
		true,
		false,
		{},
		{ {} },
		{ { {} } },
		{ [5] = 1 },
		{ a = 1, [1] = 2 },
		{ "*" },
		{ { Id = 7, MinRank = "x" } },
	}
	for _, garbage in GARBAGE do
		local level = {}
		for _, path in paths do
			level[path] = { V = garbage, R = 1, At = 1, By = 1 }
		end
		Settings.Use((Document.Read({ Version = 1, Rev = 1, All = level, Places = { ["100"] = level } })))
		assert(#Settings.Roles >= 2, "roles are gone")
		assert(#Settings.Interface.Prefix > 0 and Settings.Limits.CommandBurst >= 1)
	end
	for _, garbage in GARBAGE do
		local document = Document.Read(garbage)
		Settings.Use(document)
		for _, name in { "Version", "Rev", "Last", "Creator", "All", "Places", "Past" } do
			Settings.Use((Document.Read({ [name] = garbage })))
		end
		Settings.Use((Document.Read({
			All = { ["Interface.Prefix"] = garbage },
			Places = { [5] = garbage, a = garbage },
		})))
		Settings.Use((Document.Read({ Past = { garbage, { Id = "a", Items = { garbage } } } })))
	end
	same(Settings.Interface.Prefix, ";")
	for _, entry in world.errors do
		assert(string.find(entry.message, "ToolFolders", 1, true), entry.message)
	end
end)

test("a role stays the same table, and tables of settings too", function()
	local world = SettingsServer.new()
	local Settings = module(world, "Settings")
	local admin, interface = Settings.Roles[2], Settings.Interface
	use(world, { all = { ["Roles.admin.Name"] = "Chief", ["Interface.Prefix"] = "!" } })
	assert(admin == Settings.Roles[2] and admin.Name == "Chief")
	assert(interface == Settings.Interface and interface.Prefix == "!")
end)

test("only those who follow what changed are told", function()
	local world = SettingsServer.new()
	local Settings = module(world, "Settings")
	local told = {}
	Settings.Follow({ "Interface" }, function()
		table.insert(told, `prefix {Settings.Interface.Prefix}`)
	end)
	Settings.Follow({ "Inter", "Limits.MaxChain" }, function()
		table.insert(told, "wrong")
	end)
	local paths
	Settings.Changed:Connect(function(changed)
		paths = changed
	end)
	use(world, { all = { ["Interface.Prefix"] = "!", ["Interface.Theme"] = "Graphite" } })
	same(told, { "prefix !" })
	same(paths, { ["Interface.Prefix"] = true })
	use(world, { all = { ["Interface.Prefix"] = "!" } })
	same(told, { "prefix !" })
end)

test("settings that were renamed keep what was saved", function()
	local world = SettingsServer.new()
	local Schema, Document = module(world, "Settings.Schema"), module(world, "Settings.Document")
	table.insert(Schema.Renamed, { "^Interface%.OldPrefix$", "Interface.Prefix" })
	table.insert(Schema.Renamed, { "^Roles%.([%w_]+)%.Rank$", "Roles.%1.Level" })
	local function entry(value)
		return { V = value, R = 1, At = 1, By = 1 }
	end
	local document = Document.Read({
		All = { ["Interface.OldPrefix"] = entry("!"), ["Roles.admin.Rank"] = entry(501) },
		Places = { ["100"] = { ["Interface.OldPrefix"] = entry("?"), ["Interface.Prefix"] = entry(">") } },
	})
	same(document.All["Interface.Prefix"].V, "!")
	same(document.All["Roles.admin.Level"].V, 501)
	-- With both, the new name was saved later.
	same(document.Places["100"]["Interface.Prefix"].V, ">")
end)

test("a document of a newer version counts as far as it is understood, and isn't changed", function()
	local world = SettingsServer.new()
	local Document, Settings = module(world, "Settings.Document"), module(world, "Settings")
	local document, obstacle = Document.Read({
		Version = 99,
		Rev = 3,
		All = {
			["Interface.Prefix"] = { V = "!", R = 1, At = 1, By = 1 },
			["Future.Thing"] = { V = 1, R = 1, At = 1, By = 1 },
		},
	})
	assert(obstacle == Document.NEWER)
	Settings.Use(document)
	same(Settings.Interface.Prefix, "!")
	same(Settings.GetLayered().Unused[1].Path, "Future.Thing")
end)

test("the history stays small, and the newest change always stays in it", function()
	local world = SettingsServer.new()
	local Document = module(world, "Settings.Document")
	local document = Document.new()
	for index = 1, 50 do
		Document.Apply(
			document,
			{ { Path = "Interface.Prefix", In = "all", V = "!" } },
			{ Id = `change-{index}`, By = 1, At = index }
		)
	end
	same(#document.Past, 30)
	assert(Document.Has(document, "change-50") and not Document.Has(document, "change-1"))
	local wishes = {}
	for index = 1, 12 do
		local rules = table.create(6, string.rep("x", 400))
		table.insert(wishes, { Path = "Rules", In = tostring(index), V = rules })
	end
	Document.Apply(document, wishes, { Id = "large", By = 1, At = 60 })
	same(document.Past[1].Id, "large")
	same(#document.Past[1].Items, 12)
	assert(document.Past[1].Items[1].IsLong or document.Past[1].Items[12].IsLong)
end)

Harness.finish()
