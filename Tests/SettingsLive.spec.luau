--[[
	What single settings do when they are saved while the server runs: they count at once, for everyone who is there.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")
local test = Harness.test
local Enum = Harness.types.Enum

local module, read, save, trySave, review, has, join, run =
	SettingsServer.module,
	SettingsServer.read,
	SettingsServer.save,
	SettingsServer.trySave,
	SettingsServer.review,
	SettingsServer.has,
	SettingsServer.join,
	SettingsServer.run

local function hello(world, player)
	return world:invokeRemote(player, Harness.remotes(world).Request, "hello").Catalog
end

--- The last catalog that somebody was sent, and how many there were since some point.
local function pushed(world, name, from)
	local catalog, count = nil, 0
	for index = (from or 0) + 1, #world.traffic do
		local entry = world.traffic[index]
		if entry.player == name and entry.arguments[1] == "catalog" then
			catalog, count = entry.arguments[2], count + 1
		end
	end
	return catalog, count
end

local function knows(catalog, name)
	for _, command in catalog.Commands do
		if command.Name == name then
			return command
		end
	end
	return nil
end

test("the prefix changes in chat, with what Roblox needs for it, and in the interface", function()
	local world, grace = SettingsServer.withCreator()
	hello(world, grace)
	local function prefixes()
		local found, count = {}, 0
		for _, object in world:service("TextChatService"):GetChildren() do
			if object:IsA("TextChatCommand") then
				found[string.sub(object.PrimaryAlias, 1, 1)] = true
				count += 1
			end
		end
		return found, count
	end
	local before, count = prefixes()
	assert(before[";"] and count > 50)
	local from = #world.traffic
	save(world, grace, { { "Interface.Prefix", "!" } })
	local after, same = prefixes()
	assert(after["!"] and not after[";"] and same == count, `{same} of {count}`)
	local catalog, pushes = pushed(world, "Grace", from)
	assert(catalog.Interface.Prefix == "!" and pushes == 1, `{pushes} catalogs`)

	save(world, grace, { { "ChatCommands", false } })
	assert(select(2, prefixes()) == 0)
	save(world, grace, { { "ChatCommands", Reset = true, In = "100" } })
	assert(select(2, prefixes()) == count)
	world:assertNoErrors()
end)

--- Whether somebody's role has a command. Players without a role aren't sent a list of them.
local function mayUse(world, player, name)
	local role = module(world, "Permissions").GetRole(player)
	for _, command in module(world, "Registry").GetAvailable(role) do
		if command.Name == name then
			return true
		end
	end
	return false
end

test("what is about the look reaches everyone, and choices of a theme come and go", function()
	local world, grace = SettingsServer.withCreator()
	local bob = join(world, "Bob", 10)
	hello(world, bob)
	assert(run(world, bob, "theme paper"))
	assert(pushed(world, "Bob").Interface.Theme == "Paper")
	save(world, grace, {
		{ "Interface.Accent", "#FF0000" },
		{ "Interface.PanelKey", "F6" },
		{ "Interface.CommandBarKey", "Quote" },
		{ "Interface.AllowThemeChoice", false },
	})
	local catalog = pushed(world, "Bob")
	assert(catalog.Interface.Accent == "#FF0000" and catalog.Interface.PanelKey == "F6")
	assert(catalog.Interface.CommandBarKey == "Quote" and catalog.Interface.Theme == "Graphite")
	assert(not mayUse(world, bob, "theme"))
	local ok, message = run(world, bob, "theme paper")
	assert(not ok and string.find(message, "There is no command", 1, true), message)
	save(world, grace, { { "Interface.AllowThemeChoice", true }, { "Interface.Accent", nil } })
	catalog = pushed(world, "Bob")
	assert(
		catalog.Interface.Theme == "Paper" and mayUse(world, bob, "theme") and catalog.Interface.Accent == nil
	)
end)

test("the key for flight changes in mid-flight", function()
	local world, grace = SettingsServer.withCreator()
	assert(run(world, grace, "fly me"))
	world:run(0.5)
	local function key()
		local context = grace:FindFirstChild("KeystoneFlight", true)
			or grace:FindFirstChildWhichIsA("InputContext", true)
		return context.Toggle.Keyboard.KeyCode
	end
	assert(key() == Enum.KeyCode.E)
	save(world, grace, { { "Interface.FlightKey", "G" } })
	assert(key() == Enum.KeyCode.G)
	local answer = trySave(world, grace, { { "Interface.FlightKey", "F4" } })
	assert(not answer.Saved and has(answer.Review.Problems, "already opens the panel"))
	-- Both at once is fine, as they fit together then.
	save(world, grace, { { "Interface.FlightKey", "F4" }, { "Interface.PanelKey", "F6" } })
	assert(key() == Enum.KeyCode.F4)
	world:assertNoErrors()
end)

test("sounds change for everyone at once, and without any nobody can choose how loud", function()
	local world, grace = SettingsServer.withCreator()
	local bob = join(world, "Bob", 10)
	hello(world, bob)
	assert(run(world, bob, "sounds quiet"))
	save(world, grace, { { "Sounds.Volume", 50 }, { "Sounds.Replace.Explode", 77 }, { "NukeSiren", 0 } })
	local catalog = pushed(world, "Bob")
	local sounds = catalog.Interface.Sounds
	assert(math.abs(sounds.Volume - 0.5 * 0.4) < 1e-6 and sounds.Level == "quiet", `{sounds.Volume}`)
	assert(sounds.Replace.Explode == 77 and sounds.Replace.NukeSiren == 0)
	save(world, grace, { { "Sounds.Volume", Reset = true, In = "100" } })
	for _, change in { { "Sounds.Enabled", false }, { "Sounds.Volume", 0 } } do
		save(world, grace, { change })
		catalog = pushed(world, "Bob")
		assert(catalog.Interface.Sounds.Volume == 0 and not mayUse(world, bob, "sounds"), change[1])
		save(world, grace, { { change[1], Reset = true, In = "100" } })
		catalog = pushed(world, "Bob")
		assert(catalog.Interface.Sounds.Level == "quiet" and mayUse(world, bob, "sounds"), change[1])
		assert(math.abs(catalog.Interface.Sounds.Volume - 0.4) < 1e-6, `{catalog.Interface.Sounds.Volume}`)
	end
	world:assertNoErrors()
end)

test("Dex goes by what is saved, also a Remote Spy that is open", function()
	local world, grace = SettingsServer.withCreator()
	assert(run(world, grace, "dex"))
	local spy = module(world, "Dex").Spy
	assert(next(spy._ignored) == nil)
	save(world, grace, {
		{ "Dex.IgnoredRemotes", { "Noise" } },
		{ "Dex.SoundVolume", 0.5 },
		{ "Dex.CustomSounds.Click", 0 },
		{ "Dex.CustomSounds.Open", 5 },
	})
	assert(spy._ignored.Noise)
	assert(run(world, grace, "dex"))
	-- The one before takes a moment to say goodbye.
	world:run(6)
	local copy = grace.PlayerGui.Dex_Client
	assert(copy:GetAttribute("SoundClick") == "" and copy:GetAttribute("SoundOpen") == 5)
	assert(copy:GetAttribute("SoundVolume") == 0.5)
	save(world, grace, { { "Dex.IgnoredRemotes", Reset = true, In = "100" } })
	assert(next(spy._ignored) == nil)
	world:assertNoErrors()
end)

test("a command that is turned off is gone, also with its aliases, and comes back", function()
	local world, grace = SettingsServer.withCreator()
	local adam = join(world, "Adam", 2)
	hello(world, adam)
	assert(knows(hello(world, adam), "kick"))
	save(world, grace, { { "Commands.kick.Disabled", true }, { "Commands.warn.Cooldown", 30 } }, "all")
	assert(not knows(pushed(world, "Adam"), "kick"))
	for _, player in { adam, grace } do
		local ok, message = run(world, player, "kick bob")
		assert(not ok and string.find(message, "There is no command", 1, true), message)
	end
	join(world, "Bob", 10)
	assert(run(world, adam, "warn bob once"))
	local ok, message = run(world, adam, "warn bob twice")
	assert(not ok and not string.find(message, "There is no", 1, true), message)
	save(world, grace, {
		{ "Commands.kick.Disabled", Reset = true, In = "all" },
		{ "Commands.warn.Cooldown", nil, In = "all" },
	})
	assert(knows(pushed(world, "Adam"), "kick"))
	ok, message = run(world, adam, "warn bob twice")
	assert(ok, message)
	ok, message = run(world, adam, "kick bob")
	assert(ok, message)
	world:assertNoErrors()
end)

test("another script can use the name of a command that is off, and keeps it", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Commands.kick.Disabled", true } })
	local Registry = module(world, "Registry")
	Registry.Register({
		Name = "kick",
		Category = "General",
		Description = "Kicks a ball.",
		Run = function()
			return "Kicked the ball."
		end,
	})
	assert(select(2, run(world, grace, "kick")) ~= "Kicked the ball.", "the change is about this one as well")
	save(world, grace, { { "Commands.kick.Disabled", Reset = true, In = "100" } })
	assert(#world.errors == 1 and string.find(world.errors[1].message, "kick stays off", 1, true))
end)

test("roles, their people and what they may do change at once", function()
	local world, grace = SettingsServer.withCreator()
	local adam, bob = join(world, "Adam", 2), join(world, "Bob", 10)
	local cleo = join(world, "Cleo", 11, { groups = { [7] = 50 }, gamepasses = { 99 } })
	for _, player in { adam, bob, cleo } do
		hello(world, player)
	end
	local Permissions = module(world, "Permissions")
	save(
		world,
		grace,
		{ { "Roles.helper.Members.Users", { 10 } }, { "Roles.admin.Members.Users", {} } },
		"all"
	)
	assert(Permissions.GetRole(bob).Id == "helper" and Permissions.GetRole(adam).Id == "player")
	assert(mayUse(world, bob, "warn") and not mayUse(world, adam, "warn"))

	-- What a role may do changes for those who keep it, also through what they inherit.
	save(world, grace, { { "Roles.player.Permissions", { "general.*", "movement.fly" } } }, "all")
	assert(mayUse(world, bob, "fly") and mayUse(world, adam, "fly"))
	save(world, grace, { { "Roles.helper.Permissions", { "-movement.*" } } }, "all")
	assert(not mayUse(world, bob, "fly") and not mayUse(world, bob, "warn"))

	-- What nobody asked Roblox about before takes a moment.
	save(world, grace, { { "Roles.moderator.Members.GamePasses", { 99 } } }, "all")
	world:run(6)
	assert(Permissions.GetRole(cleo).Id == "moderator")
	save(world, grace, { { "Roles.admin.Members.Groups", { { Id = 7, MinRank = 50 } } } }, "all")
	world:run(6)
	assert(Permissions.GetRole(cleo).Id == "admin")
	local _, message = run(world, grace, "removerole cleo")
	assert(string.find(message, "Settings page", 1, true), message)
	world:assertNoErrors()
end)

test("a change of roles doesn't take a role from anyone because Roblox doesn't answer", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.Roles[3].Members.Groups = { { Id = 7, Rank = 50 } }
		end,
	})
	local cleo = join(world, "Cleo", 11, { groups = { [7] = 50 } })
	local Permissions = module(world, "Permissions")
	assert(Permissions.GetRole(cleo).Id == "moderator")
	local service = world:service("GroupService")
	local real = service.GetGroupsAsync
	assert(real)
	world.users[11].groups = {}
	save(
		world,
		grace,
		{ { "Roles.moderator.Name", "Mod" }, { "Roles.helper.Members.GamePasses", { 99 } } },
		"all"
	)
	assert(Permissions.GetRole(cleo).Name == "Mod", "decided from what is known already")
	-- And once the rule is gone, they lose it at once.
	save(world, grace, { { "Roles.moderator.Members.Groups", {} } }, "all")
	assert(Permissions.GetRole(cleo).Id == "player")
end)

test("limits, rules, warnings and tools count from the next time on", function()
	local world, grace = SettingsServer.withCreator()
	local adam = join(world, "Adam", 2)
	join(world, "Bob", 10)
	save(world, grace, {
		{ "Rules", { "Be kind." } },
		{ "Moderation.WarningsBeforeKick", 1 },
		{ "Limits.MaxChain", 1 },
		{ "Limits.MaxInputLength", 60 },
	}, "all")
	local ok, message = run(world, adam, "role && role")
	assert(not ok, message)
	assert(
		not world:invokeRemote(adam, Harness.remotes(world).Request, "run", string.rep("x", 61)).Results[1].Ok
	)
	assert(run(world, adam, "warn bob rude"))
	world:run(1)
	assert(#world.kicks == 1, "one warning is enough now")

	local folder = world:execute([[
		local folder = Instance.new("Folder")
		folder.Name = "Items"
		local tool = Instance.new("Tool")
		tool.Name = "Hammer"
		tool.Parent = folder
		folder.Parent = game:GetService("ReplicatedFirst")
		return folder
	]])
	local Tools = module(world, "Services.Tools")
	local function hasHammer()
		return table.find(Tools.GetNames(), "Hammer") ~= nil
	end
	assert(not hasHammer())
	save(world, grace, { { "ToolFolders", { "ReplicatedFirst.Items" } } }, "all")
	assert(hasHammer())
	folder:Destroy()
	save(world, grace, { { "ToolFolders", Reset = true, In = "all" }, { "Rules", Reset = true, In = "all" } })
	assert(#module(world, "Settings").ToolFolders == 2 and #module(world, "Settings").Rules == 0)
	world:assertNoErrors()
end)

test("the anti-cheat can be turned off and on, and lets go of everyone", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.AntiCheat.Enabled = false
		end,
	})
	local bob = join(world, "Bob", 10)
	local Score = module(world, "AntiCheat.Score")
	local Calibration = module(world, "AntiCheat.Calibration")
	local function add()
		return Score.Add({ Player = bob, Check = "Reach", Strength = 1, Numbers = { 50, 10 }, At = 0 })
	end
	assert(not add() and Score.Find(10) == nil)
	local answer = trySave(world, grace, { { "AntiCheat.Enabled", true } }, "all")
	assert(answer.Saved, "turning it on is no risk")
	world:run(2)
	add()
	assert(#Score.Find(10).Entries == 1)
	answer = trySave(world, grace, { { "AntiCheat.Enabled", false } }, "all")
	assert(answer.Review.NeedsConfirm)
	save(world, grace, { { "AntiCheat.Enabled", false } }, "all")
	assert(Score.Get(bob).Total == 0 and not Calibration.Allows("Reach", "notice"))
	assert(not add())
	save(world, grace, { { "AntiCheat.Enabled", true }, { "AntiCheat.Exempt.Users", { 10 } } }, "all")
	assert(Score.IsExempt(bob) and not add())
	world:run(5)
	world:assertNoErrors()
end)

test("the mode of a check is the latest decision, whether by command or here", function()
	local world, grace = SettingsServer.withCreator()
	local Calibration = module(world, "AntiCheat.Calibration")
	assert(run(world, grace, "acmode speed watch"))
	local snapshot = read(world, grace)
	assert(snapshot.Values["AntiCheat.Checks.Speed"].Instead.V == "watch")
	snapshot = save(world, grace, { { "AntiCheat.Checks.Speed", "notice" } }, "all")
	assert(Calibration.GetMode("Speed") == "notice" and not snapshot.Values["AntiCheat.Checks.Speed"].Instead)
	assert(run(world, grace, "acmode speed off"))
	assert(Calibration.GetMode("Speed") == "off")
	world:assertNoErrors()
end)

test("code can be turned off in the game, which stops what runs, and never turned on", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	hello(world, grace)
	local Code, Runs = module(world, "Code"), module(world, "Code.Runs")
	assert(Code.IsOn() and pushed(world, "Grace") == nil and knows(hello(world, grace), "run"))
	assert(has(
		(function()
			local notes = {}
			for index, text in read(world, grace).Notes do
				notes[index] = { Text = text }
			end
			return notes
		end)(),
		"Whoever can run code on the server"
	))
	assert(run(world, grace, "runwith none while true do task.wait(1) end"))
	world:run(2)
	local function running()
		local count = 0
		for _, one in Runs.GetFor(grace) do
			count += if Runs.GoesOn(one) then 1 else 0
		end
		return count
	end
	assert(running() == 1, "nothing runs")
	save(world, grace, { { "CodeExecution.Server", false } }, "all")
	world:run(1)
	assert(running() == 0, "it still runs")
	local catalog = pushed(world, "Grace")
	assert(not knows(catalog, "run") and knows(catalog, "runclient"))
	save(world, grace, { { "CodeExecution.Enabled", false } }, "all")
	catalog = pushed(world, "Grace")
	assert(not Code.IsOn() and not knows(catalog, "runclient") and catalog.Interface.MaxCodeLength == nil)
	assert(not run(world, grace, "run 1"))

	-- A new server is off until it knows what was saved, and stays off then.
	local later = Harness.new({
		datastores = world.datastores,
		creatorId = 1,
		placeId = 100,
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	later.failDataStores = true
	later:bootServer()
	later:run(20)
	assert(module(later, "Code").IsAvailable() and not module(later, "Code").IsOn())
	later.failDataStores = false
	later:run(45)
	assert(not module(later, "Code").IsOn())

	-- Putting it back counts at once, but has to be confirmed.
	local values = {
		{ "CodeExecution.Enabled", Reset = true, In = "all" },
		{ "CodeExecution.Server", Reset = true, In = "all" },
	}
	assert(review(world, grace, values).NeedsConfirm)
	save(world, grace, values)
	assert(Code.IsOn() and run(world, grace, "run 1"))
	world:assertNoErrors()
end)

test("nobody can run code on the device of whoever may change settings", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.CodeExecution.Enabled = true
			config.CreatorIsOwner = false
			config.Roles[1].Members.Users = { 12 }
			config.InGameSettings.Users = { 11 }
		end,
	})
	local grace, eve = join(world, "Grace", 1), join(world, "Eve", 12)
	join(world, "Cleo", 11)
	join(world, "Bob", 10)
	for _, name in { "Grace", "Cleo" } do
		local ok, message = run(world, eve, `runclient @{name} return 1`)
		assert(not ok and string.find(message, "can change the settings", 1, true), message)
	end
	local ok, message = run(world, eve, "runclient @Bob return 1")
	assert(ok, message)
	ok, message = run(world, eve, "runclient me return 1")
	assert(ok, message)
	assert(module(world, "Creators").Get(grace) == "yes")
end)

test("every setting can be changed once and put back, and nothing is left of it", function()
	local world, grace = SettingsServer.withCreator()
	local adam = join(world, "Adam", 2)
	local serde = require("@lune/serde")
	local function picture()
		local text = ""
		for _, player in { grace, adam } do
			local catalog = hello(world, player)
			table.sort(catalog.Commands, function(a, b)
				return a.Name < b.Name
			end)
			for _, command in catalog.Commands do
				text ..= command.Name .. " "
			end
			text ..= serde.encode("json", catalog.Interface) .. serde.encode("json", catalog.Role)
		end
		return text
	end
	local function sorted(text)
		local parts = string.split(text, ",")
		table.sort(parts)
		return table.concat(parts, ",")
	end
	local Settings, Layers = module(world, "Settings"), module(world, "Settings.Layers")
	--- What scripts get, without what is the same table as before.
	local function getValues()
		local copy = {}
		for name, value in Settings do
			if type(value) == "table" and name ~= "Changed" and name ~= "Roles" and name ~= "Warps" then
				copy[name] = value
			end
		end
		return module(world, "Settings.Document").Copy(copy)
	end
	local OptionRules = world:require(world.game.ServerScriptService.Keystone.Shared.OptionRules)
	local first = getValues()
	local before = picture()
	local snapshot = read(world, grace)
	local OTHER = {
		["Interface.Accent"] = "#112233",
		["Interface.CommandBarKey"] = "Quote",
		["Interface.PanelKey"] = "F6",
		["Interface.FlightKey"] = "G",
		["Interface.Prefix"] = "!",
		["Moderation.AppealText"] = "Ask us.",
		["Rules"] = { "Be kind." },
		["ToolFolders"] = { "ServerStorage" },
		["Dex.IgnoredRemotes"] = { "Noise" },
		["AntiCheat.Exempt.Users"] = { 77 },
		["AntiCheat.ConsoleSignatures"] = { "some cheat's message" },
		["AntiCheat.Exempt.Roles"] = { "helper" },
	}
	local values = {}
	for _, option in snapshot.Outline.Options do
		if option.Lock or option.OnlyOff then
			continue
		end
		local current = Layers.Get(Settings.GetLayered(), option.Path)
		local rule, other = option.Rule, OTHER[option.Path]
		if rule.Kind == "boolean" then
			other = not current
		elseif rule.Kind == "choice" then
			other = rule.Choices[1].Value
			if other == current then
				other = rule.Choices[2].Value
			end
		elseif rule.Kind == "number" then
			other = if rule.Max and current >= rule.Max then current - 1 else current + 1
		elseif rule.Kind == "asset" then
			other = 5
		end
		assert(other ~= nil, `this test doesn't know how to change {option.Path}`)
		table.insert(values, { option.Path, other })
	end
	for _, to in { "place", "all" } do
		snapshot = save(world, grace, values, to)
		for _, entry in values do
			local value = snapshot.Values[entry[1]]
			local cell = if to == "place" then value.Place else value.All
			assert(cell and not cell.Unused, `{entry[1]}: {cell and cell.Unused}`)
		end
		world:run(3)
		local back = {}
		for _, entry in values do
			table.insert(back, { entry[1], Reset = true, In = if to == "place" then "100" else "all" })
		end
		save(world, grace, back)
		world:run(6)
		assert(sorted(picture()) == sorted(before), "the catalogs aren't what they were")
		assert(OptionRules.Same(getValues(), first), "scripts don't get what they got")
	end
	assert(next(SettingsServer.saved(world).All) == nil)
	world:assertNoErrors()
end)

Harness.finish()
