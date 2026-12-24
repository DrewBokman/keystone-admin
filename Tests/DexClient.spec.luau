--[[
	Dex's windows with Keystone's server: what is done in them happens there, and nothing else.
]]

local DexServer = require("./DexServer")
local DexWindows = require("./DexWindows")
local Harness = require("./Harness")
local test = Harness.test
local Enum = Harness.types.Enum

local newServer, join, NAMES = DexServer.newServer, DexServer.join, DexServer.NAMES
local refused, run, make, expectLog = DexServer.refused, DexServer.run, DexServer.make, DexServer.expectLog
local shown, press, opened = DexWindows.shown, DexWindows.press, DexWindows.opened
local parts, selectInstance, openApp = DexWindows.parts, DexWindows.selectInstance, DexWindows.openApp

test("the client opens below Keystone and closes completely", function()
	local world, client, owner = opened()
	for _, child in client:gui():GetChildren() do
		if child:IsA("ScreenGui") and not string.find(child.Name, "^Keystone") then
			assert(child.DisplayOrder < 1000, `{child.Name} covers Keystone`)
		end
	end
	world:await(function()
		owner:LoadCharacter()
	end)
	world:run(1)
	assert(shown(client, "Explorer"), "it stays open when respawning")

	assert(run(world, owner, "undex"))
	world:run(2)
	assert(#parts(client) == 0, `left behind: {table.concat(parts(client), ", ")}`)

	assert(run(world, owner, "dex"))
	world:run(2)
	assert(run(world, owner, "dex"))
	world:run(2)
	assert(shown(client, "Explorer"), "opening it twice leaves one")
	local seen = {}
	for _, name in parts(client) do
		assert(not seen[name], `two of {name}`)
		seen[name] = true
	end

	press(client, "Dex")
	world:run(0.5)
	press(client, "Unload Dex")
	world:run(0.5)
	assert(shown(client, "Unload Dex?"), "it doesn't ask first")
	press(client, "Unload")
	world:run(0.5)
	assert(not shown(client, "Explorer"))
	world:run(5)
	assert(not client:gui():FindFirstChild("Dex_Client"))
	assert(#parts(client) == 0)
	refused(world, owner, "Dex isn't open", "GetServerLogHistory")
	world:assertNoErrors()
end)

test("the console shows each server message once", function()
	local world, client = opened()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local modules = dexGui.main_NewDex
	local Scope = client:require(modules.Core.Scope)
	local Logs = client:require(modules.Stores.Logs)
	world:env().print("first")
	-- The history is requested while "second" is still waiting to be sent
	world:env().print("second")
	local logs = client:run(function()
		return Logs.new(Scope.new())
	end)
	world:run(1)
	world:env().print("second")
	world:run(1)
	local texts = {}
	for _, entry in logs.Server:get() do
		table.insert(texts, entry.Text)
	end
	assert(table.concat(texts, " "):find("first second second$"), table.concat(texts, " "))
	world:assertNoErrors()
end)

test("losing the role closes the client's windows", function()
	local world = newServer()
	local owner = join(world, "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	local client = world:bootClient(guest)
	world:run(1)
	assert(run(world, owner, "setrole Guest builder"))
	world:run(1)
	assert(run(world, guest, "dex"))
	world:run(2)
	assert(shown(client, "Explorer"))
	assert(run(world, owner, "removerole Guest"))
	world:run(2)
	assert(#parts(client) == 0 and guest.Parent)
	world:assertNoErrors()
end)

--- The box with the value of a property that is on the screen.
local function valueBox(client, property)
	local label = assert(shown(client, property), `{property} is not listed`)
	for _, descendant in client:gui():GetDescendants() do
		if
			descendant:IsA("TextBox")
			and client:isVisible(descendant)
			and descendant.AbsolutePosition.Y == label.AbsolutePosition.Y
		then
			return descendant
		end
	end
	return error(`{property} has no box`)
end

test("selecting, editing and deleting in the client's windows", function()
	local world, client = opened()
	local part = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")

	client:type(shown(client, "Search properties"), "Transparency")
	world:run(0.5)
	client:type(valueBox(client, "Transparency"), ".5\n")
	world:run(0.5)
	assert(part.Transparency == 0.5, `Transparency is {part.Transparency}`)
	expectLog(world, "dex: set Workspace.Lamp.Transparency to 0.5")

	press(client, "Lamp")
	client:tapKey(Enum.KeyCode.Delete)
	world:run(0.5)
	assert(part.Parent == nil, "deleted on the server")
	world:assertNoErrors()
end)

test("what the server refuses doesn't happen on the client either", function()
	local world, client, owner = opened()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local Instances = client:require(dexGui.main_NewDex.Actions.Instances)
	local folder = world:service("ReplicatedStorage").Keystone
	local selection = {
		Items = {
			get = function()
				return { folder.Request }
			end,
		},
		Set = function(self, items)
			self.Kept = items
		end,
	}
	local actions = Instances.new(selection, {}, {}, {}, false)
	local problems = {}
	client:run(function()
		actions.Problem:Connect(function(text)
			table.insert(problems, text)
		end)
		actions:SetProperty(folder.Request, "Name", "Broken")
		actions:Delete({ folder.Request })
	end)
	assert(client:run(function()
		return folder:FindFirstChild("Request") ~= nil
	end))
	assert(selection.Kept == nil, "what wasn't deleted stays selected")
	assert(string.find(table.concat(problems, " "), "part of Keystone", 1, true), "nobody was told why")
	-- Dex warns about it as well, which is meant to be read in its console
	world:clearErrors()

	-- An instance that only this client has can still be changed
	local own = client:run(function()
		local created = client:env().Instance.new("Folder")
		created.Parent = client:env().workspace
		actions:SetProperty(created, "Name", "Mine")
		return created
	end)
	assert(client:run(function()
		return own.Name
	end) == "Mine")
	client:run(function()
		actions:Delete({ own })
	end)
	assert(client:run(function()
		return own.Parent
	end) == nil)
	assert(owner.Parent)
	world:assertNoErrors()
end)

test("a big selection isn't cut short by the allowance", function()
	local world, client = opened()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local Instances = client:require(dexGui.main_NewDex.Actions.Instances)
	local folder = make(world, "Folder", world:service("Workspace"))
	for _ = 1, 400 do
		make(world, "Part", folder)
	end
	world:run(1)
	local selection = {
		Items = {
			get = function()
				return {}
			end,
		},
		Set = function() end,
	}
	client:run(function()
		Instances.new(selection, {}, {}, {}, false):Delete(folder:GetChildren())
	end)
	assert(#folder:GetChildren() == 0, `{#folder:GetChildren()} left`)
	world:assertNoErrors()
end)

test("extensions are loaded from the Extensions folder", function()
	local world = newServer()
	local template = world:service("ServerScriptService").Keystone.Server.Dex.Dex_Client
	assert(template.main_NewDex.Extensions.ClassName == "Folder")
	local extensions = template.main_NewDex.Extensions:GetChildren()
	assert(#extensions == 1 and extensions[1].Name == "RemoteSpy")
end)

test("the Remote Spy shows what players send, to those with its permission", function()
	local world, client = opened()
	local buy = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Buy" })
	buy.OnServerEvent:Connect(function() end)
	local other = join(world, "helper")
	openApp(world, client, "Remote Spy")
	-- Keystone's own calls are in Tests/DexOwnTraffic.spec.luau
	press(client, "Keystone")
	world:run(0.5)
	press(client, "Clear")
	world:run(0.5)
	assert(shown(client, "No calls yet"), "it records once it's open")
	world:fireRemote(other, buy, "Sword")
	world:run(0.5)
	assert(
		shown(client, "Buy") and shown(client, NAMES.helper) and shown(client, '"Sword"'),
		"the call isn't there"
	)
	assert(shown(client, "1 of 1 calls"), "Keystone's own calls are listed as well")
	world:assertNoErrors()

	local builderWorld, builder = opened("builder")
	press(builder, "Dex")
	builderWorld:run(0.5)
	assert(shown(builder, "Console") and not shown(builder, "Remote Spy"), "offered without the permission")
	builderWorld:assertNoErrors()
end)

test("the settings only offer what this copy of Dex has", function()
	for _, runsCode in { false, true } do
		local world, client = opened("owner", {
			configure = function(config)
				config.CodeExecution.Enabled = runsCode
			end,
		})
		openApp(world, client, "Settings")
		local titles = {}
		for _, label in client:gui():GetDescendants() do
			if label:IsA("TextLabel") then
				titles[string.upper(label.Text)] = true
			end
		end
		assert(titles.EXPLORER, "the settings aren't open")
		assert((titles["SCRIPT EDITOR"] == true) == runsCode, `code: {runsCode}`)
		world:assertNoErrors()
	end
end)

Harness.finish()
