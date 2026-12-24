--[[
	Shortcuts on the server: pinned lines and keys of each person, how they are saved, and what is refused.
	What the command bar and the keyboard do with them is in AutomationClient.spec.luau.
]]

local Harness = require("./Harness")
local Server = require("./AutomationServer")

local test = Harness.test
local start, succeed, refuse, query = Server.start, Server.succeed, Server.refuse, Server.query

local function equal(actual, expected, what)
	assert(actual == expected, `{what or "value"}: expected {expected}, got {actual}`)
end

local function pins(world, player)
	return table.concat(query(world, player, "shortcuts").Pins, " | ")
end

test("lines are pinned, moved and taken away", function()
	local world, people = start()
	local mia = people.mia
	succeed(world, mia, "pin ;heal me")
	succeed(world, mia, 'pin freeze bob && warn bob "Stay here"')
	succeed(world, mia, "pin kick ")
	equal(pins(world, mia), 'heal me | freeze bob && warn bob "Stay here" | kick')
	succeed(world, mia, "movepin 3 1")
	equal(pins(world, mia), 'kick | heal me | freeze bob && warn bob "Stay here"')
	succeed(world, mia, "movepin 1 8")
	succeed(world, mia, "unpin 1")
	equal(pins(world, mia), 'freeze bob && warn bob "Stay here" | kick')
	refuse(world, mia, "unpin 5", "no pin number 5")
	refuse(world, mia, "movepin 5 1", "no pin number 5")
	refuse(world, mia, "pin kick", "pinned already")
	local pushed = Server.pushes(world, mia, "shortcuts")
	equal(#pushed[#pushed].Pins, 2)
	equal(#Server.pushes(world, people.adam, "shortcuts"), 0)
	world:assertNoErrors()
end)

test("only lines that somebody could run are kept", function()
	local world, people = start({
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	refuse(world, people.mia, "pin night", 'There is no command "night" you can use.')
	refuse(world, people.mia, "pin heal me && night", 'There is no command "night" you can use.')
	refuse(world, people.mia, "pin nonsense", "no command")
	refuse(world, people.mia, "pin ;", "Write a command first")
	refuse(world, people.mia, "pin pin heal", "as a shortcut itself")
	refuse(world, people.mia, "pin kick bob " .. string.rep("a", 200), "at most 200")
	refuse(world, people.olga, "pin run print(1)", "Code can't be kept here")
	refuse(world, people.bob, "pin ping", "pin")
	for index = 1, 8 do
		succeed(world, people.mia, `pin speed me {index + 20}`)
	end
	refuse(world, people.mia, "pin heal", "at most 8")
	local answer = Server.request(world, people.bob, "query", { Name = "shortcuts" })
	assert(not answer.Ok)
end)

test("keys are read in any way and written in one", function()
	local world, people = start()
	local mia = people.mia
	succeed(world, mia, "bindkey k heal me")
	succeed(world, mia, "bindkey shift+ctrl+f6 freeze bob")
	succeed(world, mia, "bindkey K heal bob")
	local keys = query(world, mia, "shortcuts").Keys
	equal(#keys, 2)
	equal(`{keys[1].Key} {keys[1].Line}`, "K heal bob")
	equal(`{keys[2].Key} {keys[2].Line}`, "Ctrl+Shift+F6 freeze bob")
	for key, expected in
		{
			W = "moves the character",
			Space = "moves the character",
			Slash = "already does something in Roblox",
			Semicolon = "opens the command bar",
			F4 = "opens the panel",
			E = "flight",
			ButtonA = "every keyboard",
			LeftControl = "held together",
			["Hyper+K"] = "no key",
			["Ctrl+Ctrl+K"] = "no key",
			nothing = "no key",
			["+"] = "no key",
		}
	do
		refuse(world, mia, `bindkey {key} heal me`, expected)
	end
	-- What Keystone listens to works with Ctrl as well, so the key would do two things.
	refuse(world, mia, "bindkey ctrl+E heal me", "flight")
	refuse(world, mia, "bindkey ctrl+F4 heal me", "opens the panel")
	succeed(world, mia, "bindkey ctrl+G heal me")
	succeed(world, mia, "unbindkey ctrl+shift+f6")
	refuse(world, mia, "unbindkey F6", "doesn't run anything")
	equal(#query(world, mia, "shortcuts").Keys, 2)
end)

test("they are there again after a visit, and only for whom they belong to", function()
	local world, people = start()
	succeed(world, people.mia, "pin heal me")
	-- Right before leaving, while the last save is still recent.
	succeed(world, people.mia, "pin heal bob")
	succeed(world, people.mia, "bindkey K heal me")
	world:removePlayer(people.mia)
	world:run(1)
	local later, others = start({ datastores = world.datastores })
	equal(pins(later, others.mia), "heal me | heal bob")
	equal(query(later, others.mia, "shortcuts").Keys[1].Key, "K")
	equal(pins(later, others.adam), "")
	succeed(later, others.olga, "eraseuser 3")
	equal(pins(later, others.mia), "")
	assert(not later.datastores["Keystone_v1/global"]["shortcuts_3"], "still saved")
	later:assertNoErrors()
end)

test("a server that closes saves what was just changed", function()
	local world, people = start()
	succeed(world, people.mia, "pin heal me")
	world:run(1)
	succeed(world, people.mia, "pin heal bob")
	world:shutdown()
	local later, others = start({ datastores = world.datastores })
	equal(pins(later, others.mia), "heal me | heal bob")
end)

test("nothing is overwritten while it can't be loaded", function()
	local world, people = start()
	succeed(world, people.mia, "pin heal me")
	world:run(1)
	local later, others = start({ datastores = world.datastores })
	later.failDataStores = true
	refuse(later, others.mia, "pin heal bob", "couldn't be loaded")
	equal(query(later, others.mia, "shortcuts").Pins, nil)
	later.failDataStores = false
	succeed(later, others.mia, "pin heal bob")
	equal(pins(later, others.mia), "heal me | heal bob")
end)

test("nonsense in saved data is left out", function()
	local world, people = start({
		datastores = {
			["Keystone_v1/global"] = {
				shortcuts_3 = {
					value = {
						Pins = { "heal me", 5, "", string.rep("a", 300), "a\nb", { "x" } },
						Keys = {
							{ Key = "K", Line = "heal me" },
							{ Key = "Nope", Line = "heal" },
							{ Key = "J" },
							3,
						},
					},
					version = 1,
					userIds = {},
					metadata = {},
				},
			},
		},
	})
	equal(pins(world, people.mia), "heal me")
	equal(#query(world, people.mia, "shortcuts").Keys, 1)
	world:assertNoErrors()
end)

Harness.finish()
