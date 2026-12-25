--[[
	Proves the harness itself, using the small app in Harness/Fixtures/App.
	Script text runs in the same sandbox as real scripts, so it sees what they would see.
]]
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local test, types = Harness.test, Harness.types
local Enum, Vector2, Vector3, CFrame = types.Enum, types.Vector2, types.Vector3, types.CFrame

local APP = "Tests/Harness/Fixtures/App"

-- fails("text", callback): the callback has to raise an error that contains the text.
local PRELUDE = [==[
local function fails(text, callback)
	local ok, problem = pcall(callback)
	assert(not ok, `nothing failed, expected "{text}"`)
	assert(string.find(tostring(problem), text, 1, true), `expected "{text}", got "{problem}"`)
end
local function same(actual, expected)
	assert(actual == expected, `got {actual}, expected {expected}`)
end
]==]

local function new(options)
	options = options or {}
	options.src = APP
	options.name = options.name or "Fixture"
	return Harness.new(options)
end

local function same(actual, expected)
	assert(actual == expected, `got {tostring(actual)}, expected {tostring(expected)}`)
end

--- Boots a server with one player and her client.
local function start(options)
	local world = new(options):bootServer()
	local ada = world:addPlayer({ Name = "Ada", UserId = 11 })
	local client = world:bootClient(ada)
	world:run(0.5)
	return world, ada, client
end

--- A test whose body runs as a server script. The world must report no errors.
local function serverTest(name, source, options)
	test(name, function()
		local world = new(options)
		world.server.running = {}
		world:execute(PRELUDE .. source)
		world:assertNoErrors()
	end)
end

--- A test whose body runs as a client script.
local function clientTest(name, source, options)
	test(name, function()
		local world = new(options)
		local client = world:bootClient(world:addPlayer({ Name = "Ada", UserId = 11 }))
		client:execute(PRELUDE .. source)
		world:assertNoErrors()
	end)
end

------------------------------------------------------------------------------------------- the app

test("app boots, and clients talk to the server", function()
	local world, ada, client = start()
	same(ada:GetAttribute("Visits"), 1)
	local menu = client:gui().Menu.Panel
	same(menu.Result.Text, "welcome 3")
	client:click(menu.Greet)
	world:run(0.1)
	same(menu.Result.Text, "Hello, Ada")
	world:assertNoErrors()
end)

test("configure changes Config before scripts read it", function()
	local world, _, client = start({
		configure = function(config)
			config.Greeting = "Welcome"
		end,
	})
	client:click(client:gui().Menu.Panel.Greet)
	world:run(0.1)
	same(client:gui().Menu.Panel.Result.Text, "Welcome, Ada")
end)

test("clients have their own modules, GUI and input", function()
	local world, ada, first = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 12 })
	local second = world:bootClient(bob)
	world:run(0.5)

	local module = world.game.ReplicatedStorage.App.Shared.Counter
	same(first:require(module).Value, 100)
	first:require(module).add(5)
	same(second:require(module).Value, 100)
	same(world:require(world.game.ServerScriptService.Fixture.Shared.Counter).Value, 0)

	first:type(first:gui().Menu.Panel.Input, "only here")
	same(second:gui().Menu.Panel.Input.Text, "")
	same(first:focused(), first:gui().Menu.Panel.Input)
	same(second:focused(), nil)
	-- Neither client sees the other's PlayerGui or server code.
	assert(first:run(function()
		return bob:FindFirstChild("PlayerGui") == nil and ada:FindFirstChild("PlayerGui") ~= nil
	end))
	assert(first:run(function()
		return #world:service("ServerScriptService"):GetChildren() == 0
	end))
	world:assertNoErrors()
end)

test("uncaught errors keep their message, side and traceback", function()
	local world, ada, client = start()
	local request = world.game.ReplicatedStorage.App.Request
	local ok, problem = pcall(client.run, client, function()
		return request:InvokeServer("fail")
	end)
	assert(not ok and tostring(problem):find("this action always fails"), tostring(problem))
	ok, problem = pcall(world.invokeRemote, world, ada, request, "fail")
	assert(not ok and tostring(problem):find("this action always fails"), tostring(problem))

	world:clearErrors()
	world:env().task.spawn(function()
		error("lost")
	end)
	same(#world.errors, 1)
	assert(world.errors[1].message:find("lost"))
	assert(world.errors[1].traceback ~= "")
	assert(not pcall(world.assertNoErrors, world))
end)

----------------------------------------------------------------------------------- language and tasks

serverTest(
	"virtual clock drives every time source",
	[==[
	local clock, unix, now, server = os.clock(), os.time(), time(), workspace:GetServerTimeNow()
	local waited = task.wait(5)
	assert(waited >= 5 and waited < 5.05, waited)
	assert(math.abs(os.clock() - clock - waited) < 1e-6)
	assert(math.abs(time() - now - waited) < 1e-6)
	assert(math.abs(workspace:GetServerTimeNow() - server - waited) < 1e-6)
	assert(os.time() - unix >= 5 and os.time() - unix <= 6)
	same(DateTime.now().UnixTimestamp, os.time())
	same(math.floor(tick()), os.time())
	same(os.date("!%Y-%m-%d", os.time()), DateTime.now():FormatUniversalTime("YYYY-MM-DD", "en-us"))
]==]
)

serverTest(
	"task library order, cancel and errors",
	[==[
	local order = {}
	local function mark(name) table.insert(order, name) end
	task.defer(mark, "defer")
	task.spawn(mark, "spawn")
	mark("inline")
	local thread = task.delay(0.1, mark, "never")
	task.cancel(thread)
	task.delay(0.2, mark, "delay")
	task.wait(0.3)
	same(table.concat(order, " "), "spawn inline defer delay")

	local co = coroutine.create(function(...) return select("#", ...), coroutine.yield() end)
	same(select(2, coroutine.resume(coroutine.create(function(...) return select("#", ...) end), nil, nil)), 2)
	assert(coroutine.resume(co))
	local ok, problem = coroutine.resume(coroutine.create(function() error({ code = 7 }) end))
	assert(not ok and problem.code == 7)
	fails("invalid argument #1", function() task.wait("soon") end)
]==]
)

serverTest(
	"typeof and value types",
	[==[
	same(typeof(game), "Instance")
	same(typeof(Vector3.new()), "Vector3")
	same(typeof(Enum.KeyCode.A), "EnumItem")
	same(typeof(Enum.KeyCode), "Enum")
	same(typeof(CFrame.new()), "CFrame")
	same(typeof(game.Changed), "RBXScriptSignal")
	same(typeof(game.ChildAdded:Connect(function() end)), "RBXScriptConnection")
	same(typeof(TweenInfo.new()), "TweenInfo")
	same(typeof(DateTime.now()), "DateTime")
	same(typeof(1), "number")
	same(type(game), "userdata")
	same(UDim2.new(0.5, 10, 0, 4) + UDim2.fromOffset(1, 1), UDim2.new(0.5, 11, 0, 5))
	same(Color3.fromRGB(255, 0, 128):ToHex(), "ff0080")
	same(Color3.fromHex("#00ff00"), Color3.new(0, 1, 0))
	local frame = CFrame.new(1, 2, 3) * CFrame.Angles(0, math.rad(90), 0)
	assert((frame * CFrame.new(0, 0, -1)).Position:FuzzyEq(Vector3.new(0, 2, 3), 1e-4))
	assert((frame:Inverse() * frame).Position:FuzzyEq(Vector3.zero, 1e-4))
	fails("not a valid member", function() return (Vector3.new() :: any).W end)
	fails("", function() (Vector3.new() :: any).X = 4 end)
	same(Enum.KeyCode:FromName("Tab"), Enum.KeyCode.Tab)
	assert(TweenInfo.new(1).EasingStyle == Enum.EasingStyle.Quad)
]==]
)

------------------------------------------------------------------------------------------- instances

serverTest(
	"unknown members and wrong types raise",
	[==[
	local part = Instance.new("Part")
	fails('Bogus is not a valid member of Part "Part"', function() return part.Bogus end)
	fails("Bogus is not a valid member", function() part.Bogus = 1 end)
	fails("Unable to assign property Transparency", function() part.Transparency = {} end)
	fails("Unable to assign property Size", function() part.Size = 4 end)
	fails("Unable to assign property Name", function() part.Name = nil end)
	fails("", function() part.ClassName = "Frame" end)
	fails("Unable to create an Instance", function() Instance.new("Players") end)
	fails("Unable to create an Instance", function() Instance.new("Nothing") end)
	fails("not a valid Service name", function() game:GetService("NothingService") end)
	part.Material = "Neon"
	same(part.Material, Enum.Material.Neon)
	part.Transparency = 0.5
	part.Name = 5
	same(part.Name, "5")
	fails("Expected ':' not '.'", function() (part.Destroy :: any)() end)
	fails("lacking capability", function() return (Instance.new("ModuleScript") :: any).Source end)
	same(game:FindService("Players"), game.Players)
]==]
)

serverTest(
	"tree, clone, destroy and parent lock",
	[==[
	local model = Instance.new("Model")
	local part = Instance.new("Part", model)
	part.Name = "A"
	part:SetAttribute("Kind", "wall")
	part:AddTag("Solid")
	local value = Instance.new("ObjectValue", model)
	value.Value = part
	model.Parent = workspace
	same(part:GetFullName(), "Workspace.Model.A")
	assert(part:IsDescendantOf(workspace) and model:IsAncestorOf(part))
	same(model:FindFirstChildOfClass("Part"), part)
	same(model:FindFirstChildWhichIsA("BasePart"), part)
	same(part:FindFirstAncestorOfClass("Workspace"), workspace)

	local copy = model:Clone()
	same(copy.Parent, nil)
	same(copy:FindFirstChild("Value").Value, copy.A) -- references inside the clone point at the clone
	same(copy.A:GetAttribute("Kind"), "wall")
	assert(copy.A:HasTag("Solid"))
	model.Archivable = false
	same(model:Clone(), nil)

	local destroying = 0
	part.Destroying:Connect(function() destroying += 1 end)
	local connection = part.Changed:Connect(function() end)
	model:Destroy()
	task.wait()
	same(destroying, 1)
	same(connection.Connected, false)
	same(part.Parent, nil)
	fails("The Parent property of A is locked, current parent: NULL, new parent Workspace", function()
		part.Parent = workspace
	end)
	local a, b = Instance.new("Folder"), Instance.new("Folder")
	b.Parent = a
	fails("circular", function() a.Parent = b end)
	fails("", function() a.Parent = a end)
	fails("", function() a:SetAttribute("Bad", {}) end)
	fails("", function() a:SetAttribute("Bad name", 1) end)
]==]
)

serverTest(
	"signals are deferred and carry the right arguments",
	[==[
	local folder = Instance.new("Folder")
	local log = {}
	folder.ChildAdded:Connect(function(child) table.insert(log, "added " .. child.Name) end)
	folder.ChildRemoved:Connect(function(child) table.insert(log, "removed " .. child.Name) end)
	folder:GetPropertyChangedSignal("Name"):Connect(function(...) table.insert(log, "name " .. select("#", ...)) end)
	folder.Changed:Connect(function(name) table.insert(log, "changed " .. name) end)
	folder.AttributeChanged:Connect(function(name) table.insert(log, "attribute " .. name) end)
	folder:GetAttributeChangedSignal("X"):Connect(function() table.insert(log, "x") end)
	local child = Instance.new("Folder", folder)
	child.Name = "Child"
	same(#log, 0)
	task.wait()
	same(table.concat(log, ", "), "added Child")
	table.clear(log)
	folder.Name = "New"
	folder.Name = "New"
	folder:SetAttribute("X", 1)
	child.Parent = nil
	task.wait()
	table.sort(log)
	same(table.concat(log, ", "), "attribute X, changed Name, name 0, removed Child, x")

	local event = Instance.new("BindableEvent")
	local once, disconnected = 0, 0
	event.Event:Once(function() once += 1 end)
	local connection
	connection = event.Event:Connect(function() disconnected += 1 connection:Disconnect() end)
	event:Fire()
	event:Fire()
	task.defer(event.Fire, event, "payload", 2)
	local text, number = event.Event:Wait()
	same(text, "payload")
	same(number, 2)
	same(once, 1)
	same(disconnected, 1)
	fails("not a valid property name", function() folder:GetPropertyChangedSignal("Nope") end)
]==]
)

serverTest(
	"WaitForChild waits, times out and returns",
	[==[
	local folder = Instance.new("Folder")
	task.delay(1, function() Instance.new("Part", folder).Name = "Late" end)
	local start = time()
	same(folder:WaitForChild("Late").Name, "Late")
	assert(time() - start >= 1)
	same(folder:WaitForChild("Never", 0.5), nil)
]==]
)

test("WaitForChild without timeout warns after 5 seconds", function()
	local world = new()
	world:env().task.spawn(function()
		local _ = world.game.Workspace:WaitForChild("Never")
	end)
	world:run(6)
	same(#world.errors, 1)
	assert(world.errors[1].message:find("Infinite yield possible", 1, true), world.errors[1].message)
end)

test("members the harness lacks fail loudly", function()
	local world = new()
	world.server.running = {}
	local ok, problem = pcall(
		world.execute,
		world,
		'game:GetService("PathfindingService"):FindPathAsync(Vector3.zero, Vector3.one)'
	)
	assert(not ok and tostring(problem):find("not implemented"), tostring(problem))
	same(#world.errors, 1)
	same(world.errors[1].kind, "harness")
end)

--------------------------------------------------------------------------------------------- remotes

test("remotes copy values the way the engine serializes them", function()
	local world, ada, client = start()
	local remote = world:execute([==[
		local remote = Instance.new("RemoteEvent")
		remote.Name = "Probe"
		remote.Parent = game.ReplicatedStorage
		return remote
	]==])
	local got
	world:env().task.spawn(function()
		remote.OnServerEvent:Connect(function(...)
			got = table.pack(...)
		end)
	end)
	local hidden = world:env().Instance.new("Folder")
	hidden.Name = "ServerOnly"
	client:run(function()
		remote:FireServer(
			{ 1, 2, 3 },
			{ name = "x", callback = print },
			setmetatable({ a = 1 }, { __index = { b = 2 } }),
			Vector3.new(1, 2, 3),
			world.game.Workspace,
			nil,
			"end"
		)
	end)
	assert(got == nil, "remote events arrive on the next frame")
	world:step()
	same(got[1], ada)
	same(#got[2], 3)
	same(got[3].name, "x")
	same(got[3].callback, nil)
	same(got[4].a, 1)
	same(getmetatable(got[4]), nil)
	same(got[5], Vector3.new(1, 2, 3))
	same(got[6], world.game.Workspace)
	same(got[7], nil)
	same(got[8], "end")

	local received
	client:run(function()
		remote.OnClientEvent:Connect(function(...)
			received = table.pack(...)
		end)
	end)
	remote:FireClient(ada, hidden, { [1] = "a", [3] = "c" })
	world:step()
	same(received[1], nil) -- the client does not have it
	same(received[2][1], "a")
	same(received[2][3], nil)
	world:assertNoErrors()
end)

test("remote events queue until someone listens", function()
	local world, ada, client = start()
	local remote = world:env().Instance.new("RemoteEvent", world.game.ReplicatedStorage)
	remote:FireClient(ada, 1)
	remote:FireClient(ada, 2)
	world:run(1)
	local got = {}
	client:run(function()
		remote.OnClientEvent:Connect(function(value)
			table.insert(got, value)
		end)
	end)
	world:step()
	same(table.concat(got, " "), "1 2")
end)

test("fireRemote and invokeRemote act as a client that sends anything", function()
	local world, ada = start()
	local app = world.game.ReplicatedStorage.App
	same(world:invokeRemote(ada, app.Request, "count", 2), 2)
	same(world:invokeRemote(ada, app.Request, "count", "2"), nil)
	local before = world.scheduler.now
	same(world:invokeRemote(ada, app.Request, "slow"), "done")
	assert(world.scheduler.now - before >= 0.5)
	local got
	world:env().task.spawn(function()
		app.Push.OnServerEvent:Connect(function(player, value)
			got = `{player.Name} {value}`
		end)
	end)
	world:fireRemote(ada, app.Push, "hi")
	same(got, "Ada hi")
end)

------------------------------------------------------------------------------------- run and tweening

clientTest(
	"frame events and render steps",
	[==[
	local RunService = game:GetService("RunService")
	assert(RunService:IsClient() and not RunService:IsServer() and not RunService:IsStudio())
	local order = {}
	local function mark(name) return function(delta) assert(delta == nil or delta > 0) table.insert(order, name) end end
	RunService.PreRender:Once(mark("render"))
	RunService.PostSimulation:Once(mark("simulated"))
	RunService.Heartbeat:Once(mark("heartbeat"))
	RunService:BindToRenderStep("first", Enum.RenderPriority.Camera.Value, mark("camera"))
	RunService.Heartbeat:Wait()
	RunService:UnbindFromRenderStep("first")
	same(table.concat(order, " "), "camera render simulated heartbeat")
]==]
)

serverTest(
	"tweens",
	[==[
	local TweenService = game:GetService("TweenService")
	local part = Instance.new("Part")
	local tween = TweenService:Create(part, TweenInfo.new(1, Enum.EasingStyle.Linear), { Transparency = 1 })
	tween:Play()
	task.wait(0.5)
	assert(math.abs(part.Transparency - 0.5) < 0.05, part.Transparency)
	same(tween.Completed:Wait(), Enum.PlaybackState.Completed)
	same(part.Transparency, 1)
	local first = TweenService:Create(part, TweenInfo.new(1), { Transparency = 0 })
	first:Play()
	task.wait(0.1)
	TweenService:Create(part, TweenInfo.new(0.1), { Transparency = 0.25 }):Play()
	task.wait(1.5)
	same(part.Transparency, 0.25)
	same(first.PlaybackState, Enum.PlaybackState.Cancelled)
	fails("", function() TweenService:Create(part, TweenInfo.new(1), { Name = "x" }) end)
	fails("", function() TweenService:Create(part, TweenInfo.new(1), { Nope = 1 }) end)
	assert(math.abs(TweenService:GetValue(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In) - 0.25) < 1e-6)
]==]
)

serverTest(
	"debris and collection service",
	[==[
	local CollectionService = game:GetService("CollectionService")
	local part = Instance.new("Part")
	local added = 0
	CollectionService:GetInstanceAddedSignal("Hot"):Connect(function(instance)
		assert(instance == part)
		added += 1
	end)
	CollectionService:AddTag(part, "Hot")
	task.wait()
	same(added, 0) -- only instances in the DataModel count
	same(#CollectionService:GetTagged("Hot"), 0)
	part.Parent = workspace
	task.wait()
	same(added, 1)
	same(CollectionService:GetTagged("Hot")[1], part)
	game:GetService("Debris"):AddItem(part, 1)
	task.wait(0.5)
	assert(part.Parent)
	task.wait(0.6)
	same(part.Parent, nil)
]==]
)

--------------------------------------------------------------------------------- players and characters

test("joining, spawning, respawning and leaving", function()
	local world = new():bootServer()
	local log = {}
	local Players = world.game.Players
	world:env().task.spawn(function()
		Players.PlayerAdded:Connect(function(player)
			table.insert(log, "added " .. player.Name)
			player.CharacterAdded:Connect(function(character)
				table.insert(log, "character " .. character.Humanoid.Health)
			end)
		end)
		Players.PlayerRemoving:Connect(function(player)
			table.insert(log, `removing {player.Name} {player.Parent ~= nil}`)
		end)
	end)
	local ada = world:addPlayer({ Name = "Ada", UserId = 11, AccountAge = 3, DisplayName = "Lady" })
	world:run(0.2)
	same(Players:GetPlayerByUserId(11), ada)
	same(Players:GetPlayerFromCharacter(ada.Character), ada)
	same(ada.DisplayName, "Lady")
	same(ada.AccountAge, 3)
	local old = ada.Character
	old.Humanoid.Health = 0
	world:run(Players.RespawnTime + 1)
	assert(ada.Character ~= old and ada.Character.Humanoid.Health == 100)
	world:removePlayer(ada)
	same(#Players:GetPlayers(), 0)
	same(table.concat(log, ", "), "added Ada, character 100, character 100, removing Ada true")
	world:assertNoErrors()
end)

test("respawning resets the GUIs that ask for it", function()
	local world = new():bootServer()
	world:execute([==[
		local gui = Instance.new("ScreenGui")
		gui.Name = "Starter"
		gui.Parent = game.StarterGui
	]==])
	local ada = world:addPlayer({ Name = "Ada", UserId = 11 })
	local client = world:bootClient(ada)
	world:run(0.5)
	local first = client:gui().Starter
	local menu = client:gui().Menu -- ResetOnSpawn is off
	assert(ada.Character:Clone() == nil, "characters are not Archivable")
	world:await(function()
		ada:LoadCharacterAsync()
	end)
	world:run(0.5)
	assert(first.Parent == nil and client:gui().Starter ~= first)
	same(client:gui().Menu, menu)
	world:assertNoErrors()
end)

test("kicks close the client", function()
	local world, ada, client = start()
	local ticks = 0
	client:run(function()
		client:env().game:GetService("RunService").Heartbeat:Connect(function()
			ticks += 1
		end)
	end)
	ada:Kick("Bye")
	world:step()
	same(world.kicks[1].message, "Bye")
	same(ada.Parent, nil)
	local before = ticks
	world:run(0.5)
	same(ticks, before)
	world:assertNoErrors()
end)

test("humanoids take damage, equip tools and sit", function()
	local world = new()
	local ada = world:addPlayer({ Name = "Ada", UserId = 11 })
	world.server.running = {}
	world:execute(PRELUDE .. [==[
		local player = ...
		local character = player.Character or player.CharacterAdded:Wait()
		local humanoid = character:WaitForChild("Humanoid") :: Humanoid
		humanoid:TakeDamage(30)
		same(humanoid.Health, 70)
		local field = Instance.new("ForceField", character)
		humanoid:TakeDamage(30)
		same(humanoid.Health, 70)
		field:Destroy()
		humanoid.Health = 500
		same(humanoid.Health, 100)

		local tool = Instance.new("Tool")
		Instance.new("Part", tool).Name = "Handle"
		tool.Parent = player.Backpack
		local equipped = 0
		tool.Equipped:Connect(function() equipped += 1 end)
		humanoid:EquipTool(tool)
		task.wait()
		same(tool.Parent, character)
		same(equipped, 1)
		humanoid:UnequipTools()
		same(tool.Parent, player.Backpack)

		character:PivotTo(CFrame.new(10, 20, 30))
		assert(character:GetPivot().Position:FuzzyEq(Vector3.new(10, 20, 30), 1e-3))
		assert(character.Head.Position.Y > 20)
		local died = false
		humanoid.Died:Connect(function() died = true end)
		character:BreakJoints()
		task.wait()
		assert(died)
	]==], ada)
	world:assertNoErrors()
end)

test("bans last, lapse and reach alternate lookups", function()
	local world = new():bootServer()
	local ada = world:addPlayer({ Name = "Ada", UserId = 11 })
	world:execute([==[
		game.Players:BanAsync({
			UserIds = { 11 }, Duration = 60, DisplayReason = "Be nice", PrivateReason = "spam", ApplyToUniverse = true,
		})
	]==])
	world:run(0.1)
	same(ada.Parent, nil)
	same(world:addPlayer({ Name = "Ada", UserId = 11 }), nil)
	world:execute(PRELUDE .. [==[
		local page = game.Players:GetBanHistoryAsync(11):GetCurrentPage()
		same(#page, 1)
		same(page[1].Ban, true)
		same(page[1].DisplayReason, "Be nice")
		same(game.Players:GetNameFromUserIdAsync(11), "Ada")
		same(game.Players:GetUserIdFromNameAsync("ada"), 11)
		fails("", function() game.Players:GetNameFromUserIdAsync(999) end)
		fails("", function() game.Players:BanAsync({ UserIds = { 11 } }) end)
	]==])
	world:run(60)
	assert(world:addPlayer({ Name = "Ada", UserId = 11 }), "the ban has lapsed")
	world:execute([==[
		game.Players:BanAsync({ UserIds = { 11 }, Duration = -1, DisplayReason = "a", PrivateReason = "b" })
		game.Players:UnbanAsync({ UserIds = { 11 }, ApplyToUniverse = true })
	]==])
	assert(world:addPlayer({ Name = "Ada", UserId = 11 }))
	world:assertNoErrors()
end)

test("groups, friends and passes", function()
	local world = new()
	world:addUser({ Name = "Friend", UserId = 77 })
	local ada = world:addPlayer({
		Name = "Ada",
		UserId = 11,
		groups = { [5] = 200 },
		friends = { 77 },
		gamepasses = { 900 },
	})
	world.server.running = {}
	world:execute(PRELUDE .. [==[
		local player = ...
		local passes = game:GetService("MarketplaceService")
		same(player:GetRankInGroupAsync(5), 200)
		same(player:GetRankInGroupAsync(6), 0)
		assert(player:IsInGroupAsync(5) and not player:IsInGroupAsync(6))
		assert(player:IsFriendsWithAsync(77) and not player:IsFriendsWithAsync(78))
		assert(passes:UserOwnsGamePassAsync(11, 900))
		assert(not passes:UserOwnsGamePassAsync(11, 901))
		local groups = game:GetService("GroupService"):GetGroupsAsync(11)
		same(groups[1].Id, 5)
		same(groups[1].Rank, 200)
	]==], ada)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------- data, messages and http

test("data stores persist between worlds and obey their rules", function()
	local first = start()
	first:execute(PRELUDE .. [==[
		local store = game:GetService("DataStoreService"):GetDataStore("Rules")
		store:SetAsync("a", { list = { 1, 2 }, name = "x" }, { 11 })
		local value, info = store:GetAsync("a")
		same(value.list[2], 2)
		value.name = "changed" -- what was read is a copy
		same(store:GetAsync("a").name, "x")
		same(info:GetUserIds()[1], 11)
		same(store:UpdateAsync("a", function(old) old.name = "y" return old end).name, "y")
		same(store:UpdateAsync("a", function() return nil end), nil)
		same(store:IncrementAsync("n", 5), 5)
		same(store:RemoveAsync("n"), 5)
		same(store:GetAsync("n"), nil)
		fails("", function() store:SetAsync("bad", Vector3.new()) end)
		store:SetAsync("mixed", { [1] = 1, x = 2 })
		same(store:GetAsync("mixed").x, nil) -- lists lose their named keys
		fails("", function() store:SetAsync(string.rep("k", 51), 1) end)
		fails("", function() store:UpdateAsync("a", function() task.wait() return 1 end) end)

		local board = game:GetService("DataStoreService"):GetOrderedDataStore("Board")
		for index = 1, 5 do board:SetAsync(`p{index}`, index * 10) end
		local pages = board:GetSortedAsync(false, 2)
		same(pages:GetCurrentPage()[1].key, "p5")
		pages:AdvanceToNextPageAsync()
		same(pages:GetCurrentPage()[1].value, 30)
		fails("", function() board:SetAsync("x", 1.5) end)
	]==])
	first:assertNoErrors()

	local second, ada = start({ datastores = first.datastores })
	same(ada:GetAttribute("Visits"), 2)
	second:execute(PRELUDE .. [==[
		same(game:GetService("DataStoreService"):GetDataStore("Rules"):GetAsync("a").name, "y")
	]==])

	local third = new({ datastores = first.datastores })
	third.failDataStores = true
	third:bootServer()
	local again = third:addPlayer({ Name = "Ada", UserId = 11 })
	third:run(1)
	same(again:GetAttribute("Visits"), -1)
end)

test("messages reach every server on the same bus", function()
	local first = new():bootServer()
	local second = new({ bus = first.bus }):bootServer()
	local listen = [==[
		_G.got = {}
		game:GetService("MessagingService"):SubscribeAsync("News", function(message)
			table.insert(_G.got, message.Data.text)
			assert(type(message.Sent) == "number")
		end)
		return _G.got
	]==]
	local a, b = first:execute(listen), second:execute(listen)
	first:execute('game:GetService("MessagingService"):PublishAsync("News", { text = "hello" })')
	first:run(1)
	second:run(1)
	same(a[1], "hello")
	same(b[1], "hello")
	first:execute(PRELUDE .. [==[
		fails("", function()
			game:GetService("MessagingService"):PublishAsync("News", string.rep("x", 2000))
		end)
	]==])
	first:assertNoErrors()
	second:assertNoErrors()
end)

test("http requests are captured and answered by the test", function()
	local world = new({ httpEnabled = true })
	world.server.running = {}
	world.httpHandler = function(request)
		same(request.Method, "POST")
		return { StatusCode = 201, Body = '{"ok":true}' }
	end
	world:execute(PRELUDE .. [==[
		local HttpService = game:GetService("HttpService")
		local response = HttpService:RequestAsync({ Url = "https://example.com", Method = "POST", Body = "hi" })
		same(response.StatusCode, 201)
		assert(response.Success)
		same(HttpService:JSONDecode(response.Body).ok, true)
		same(HttpService:JSONEncode({ 1, 2 }), "[1,2]")
		same(#HttpService:GenerateGUID(false), 36)
		fails("", function() HttpService:JSONDecode("{") end)
	]==])
	same(#world.http, 1)
	world:assertNoErrors()
end)

test("secrets can be used in an address but not read", function()
	local world = new({ secrets = { Hook = "https://example.com/abc" } })
	world.server.running = {}
	world:execute(PRELUDE .. [==[
		local HttpService = game:GetService("HttpService")
		local secret = HttpService:GetSecret("Hook")
		same(typeof(secret), "Secret")
		same(tostring(secret), "Secret(Hook)")
		same(tostring(secret:AddSuffix("?a=1")), "Secret(Hook)")
		fails("", function() return (secret :: any).Value end)
		fails("", function() return "x" .. (secret :: any) end)
		fails("Can't find secret", function() HttpService:GetSecret("Other") end)
		HttpService:RequestAsync({ Url = secret:AddSuffix("?a=1"), Method = "GET" })
		same(HttpService:JSONEncode({ a = { b = {} } }), '{"a":{"b":[]}}')
	]==])
	same(world.http[1].Url, "https://example.com/abc?a=1")
	world:assertNoErrors()
end)

test("memory stores", function()
	local world = new()
	world.server.running = {}
	world:execute(PRELUDE .. [==[
		local MemoryStoreService = game:GetService("MemoryStoreService")
		local map = MemoryStoreService:GetHashMap("m")
		map:SetAsync("a", 1, 10)
		same(map:GetAsync("a"), 1)
		same(map:UpdateAsync("a", function(old) return old + 1 end, 10), 2)
		task.wait(11)
		same(map:GetAsync("a"), nil)
		local sorted = MemoryStoreService:GetSortedMap("s")
		sorted:SetAsync("x", "one", 60, 2)
		sorted:SetAsync("y", "two", 60, 1)
		same(sorted:GetRangeAsync(Enum.SortDirection.Ascending, 10)[1].key, "y")
	]==])
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------- chat and other services

test("chat reaches everyone, filtered, and mutes work", function()
	local world, ada, client = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 12 })
	local other = world:bootClient(bob)
	local heard = {}
	world:env().task.spawn(function()
		ada.Chatted:Connect(function(text)
			table.insert(heard, text)
		end)
	end)
	world:chat(ada, "a badword here")
	same(heard[1], "a badword here")
	same(other.chat[1].text, "a ####### here")
	same(other.chat[1].prefix, "Ada:")

	world:execute([==[
		game.TextChatService.TextChannels.RBXGeneral.Ada.CanSend = false
	]==])
	local message = world:chat(ada, "muted")
	same(message.Status, Enum.TextChatMessageStatus.InvalidTextChannelPermissions)
	same(#other.chat, 1)
	same(#heard, 2)
	client:execute([==[
		game.TextChatService.TextChannels.RBXSystem:DisplaySystemMessage("notice")
	]==])
	same(client.chat[#client.chat].text, "notice")
	assert(client.chat[#client.chat].system)

	local ran
	local command = world:execute([==[
		local command = Instance.new("TextChatCommand")
		command.PrimaryAlias = "/hi"
		command.Parent = game.TextChatService
		return command
	]==])
	world:env().task.spawn(function()
		command.Triggered:Connect(function(source, text)
			ran = `{source.UserId} {text}`
		end)
	end)
	world:chat(bob, "/hi there")
	same(ran, "12 /hi there")
	same(#other.chat, 1)
	world:assertNoErrors()
end)

test("text filter, measuring, teleports and purchases", function()
	local world, ada = start()
	world:execute(PRELUDE .. [==[
		local player = ...
		local TextService = game:GetService("TextService")
		local result = TextService:FilterStringAsync("a badword", 11)
		same(result:GetNonChatStringForBroadcastAsync(), "a #######")
		local params = Instance.new("GetTextBoundsParams")
		params.Text, params.Size = "Hello", 20
		params.Font = Font.fromEnum(Enum.Font.BuilderSans)
		local bounds = TextService:GetTextBoundsAsync(params)
		assert(bounds.X > 30 and bounds.X < 60 and bounds.Y >= 20, tostring(bounds))
		params.Width = 30
		params.Text = "Hello Hello"
		assert(TextService:GetTextBoundsAsync(params).Y > bounds.Y)

		local TeleportService = game:GetService("TeleportService")
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({ from = "lobby" })
		TeleportService:TeleportAsync(123, { player }, options)
	]==], ada)
	same(world.teleports[1].placeId, 123)
	same(world.teleports[1].players[1], "Ada")
	same(world.teleports[1].data.from, "lobby")
	world:run(2)
	same(ada.Parent, nil)
	world:assertNoErrors()
end)

test("web calls can be made to fail one by one", function()
	local world, ada = start()
	world.failing["Players.BanAsync"] = true
	world:execute(PRELUDE .. [==[
		fails("", function()
			game.Players:BanAsync({ UserIds = { 11 }, Duration = -1, DisplayReason = "a", PrivateReason = "b" })
		end)
	]==])
	assert(ada.Parent ~= nil)
end)

serverTest(
	"workspace queries",
	[==[
	local floor = Instance.new("Part")
	floor.Anchored, floor.Size, floor.Position = true, Vector3.new(100, 1, 100), Vector3.new(0, 0, 0)
	floor.Parent = workspace
	local box = Instance.new("Part")
	box.Anchored, box.Size, box.Position = true, Vector3.new(4, 4, 4), Vector3.new(30, 10, 0)
	box.Parent = workspace
	local hit = workspace:Raycast(Vector3.new(30, 50, 0), Vector3.new(0, -100, 0))
	same(hit.Instance, box)
	assert(math.abs(hit.Position.Y - 12) < 1e-3)
	assert(hit.Normal:FuzzyEq(Vector3.yAxis, 1e-3))
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { box }
	same(workspace:Raycast(Vector3.new(30, 50, 0), Vector3.new(0, -100, 0), params).Instance, floor)
	same(workspace:Raycast(Vector3.new(30, 50, 0), Vector3.new(0, 10, 0)), nil)
	local near = workspace:GetPartBoundsInRadius(Vector3.new(30, 10, 0), 3)
	same(#near, 1)
	same(near[1], box)
]==]
)

------------------------------------------------------------------------------------------------- GUI

test("layout: positions, sizes and changed signals", function()
	local world, _, client = start()
	local panel = client:gui().Menu.Panel
	same(panel.AbsolutePosition, Vector2.new(490, 40))
	same(panel.AbsoluteSize, Vector2.new(300, 200))
	same(panel.Greet.AbsolutePosition, Vector2.new(490, 80))
	local seen = {}
	client:run(function()
		panel.Greet:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			table.insert(seen, panel.Greet.AbsoluteSize.X)
		end)
		panel.Size = types.UDim2.fromOffset(400, 200)
		same(panel.Greet.AbsoluteSize, Vector2.new(400, 30)) -- reading lays out right away
	end)
	world:step()
	same(table.concat(seen, " "), "400")
	same(panel.UIListLayout.AbsoluteContentSize.X, 400)

	client:resize(Vector2.new(800, 600))
	same(panel.AbsolutePosition, Vector2.new(200, 40))
	client:run(function()
		panel.Result.Text = string.rep("long text ", 40)
		assert(panel.Result.TextBounds.Y > 28)
		same(panel.Result.AbsoluteSize.Y, panel.Result.TextBounds.Y)
	end)
	world:assertNoErrors()
end)

test("mouse: hover, click, and what is in the way", function()
	local world, _, client = start()
	local menu = client:gui().Menu
	local button = menu.Panel.Greet
	client:hover(button)
	same(button.GuiState, Enum.GuiState.Hover)
	world:run(0.3)
	same(button.BackgroundTransparency, 0.5)

	local log = {}
	client:run(function()
		button.MouseButton1Down:Connect(function(x, y)
			table.insert(log, `down {x} {y}`)
		end)
		button.MouseButton1Up:Connect(function()
			table.insert(log, "up")
		end)
		button.MouseButton1Click:Connect(function()
			table.insert(log, "click")
		end)
		button.Activated:Connect(function(input, count)
			table.insert(log, `activated {input.UserInputType.Name} {count}`)
		end)
		button.MouseButton2Click:Connect(function()
			table.insert(log, "right")
		end)
		button.MouseLeave:Connect(function()
			table.insert(log, "leave")
		end)
	end)
	client:click(button)
	client:click(button, { button = "Right" })
	client:hover(nil)
	same(table.concat(log, ", "), "down 640 95, up, click, activated MouseButton1 1, right, leave")

	local cover = client:run(function()
		local cover = client:env().Instance.new("TextButton")
		cover.Name = "Cover"
		cover.Size = types.UDim2.fromScale(1, 1)
		cover.ZIndex = 5
		cover.Parent = menu
		return cover
	end)
	local ok, problem = pcall(client.click, client, button)
	assert(not ok and tostring(problem):find("would hit TextButton"), tostring(problem))
	client:run(function()
		cover.Visible = false
		menu.Panel.Visible = false
	end)
	ok, problem = pcall(client.click, client, button)
	assert(not ok and tostring(problem):find("not visible"), tostring(problem))
	assert(not client:isVisible(button))
	world:assertNoErrors()
end)

test("keyboard: typing, editing, submitting and shortcuts", function()
	local world, _, client = start()
	local menu = client:gui().Menu
	local input = menu.Panel.Input
	local changes = 0
	client:run(function()
		input:GetPropertyChangedSignal("Text"):Connect(function()
			changes += 1
		end)
	end)
	client:type(input, "hey")
	same(input.Text, "hey")
	same(input.CursorPosition, 4)
	same(changes, 3)
	client:tapKey(Enum.KeyCode.Left):tapKey(Enum.KeyCode.Backspace)
	same(input.Text, "hy")
	client:type(input, "o")
	same(input.Text, "hoy")
	client:tapKey(Enum.KeyCode.Tab)
	same(input.Text, "ho\ty")
	-- "M" toggles the menu, but not while typing.
	client:tapKey(Enum.KeyCode.M)
	same(menu.Enabled, true)
	client:tapKey(Enum.KeyCode.Return)
	same(menu.Panel.Result.Text, "submitted ho\tmy")
	same(client:focused(), nil)
	same(input.CursorPosition, -1)
	client:tapKey(Enum.KeyCode.M)
	same(menu.Enabled, false)
	client:pressKey(Enum.KeyCode.M, { gameProcessed = true })
	same(menu.Enabled, false)
	world:assertNoErrors()
end)

test("context actions take priority, sink and pass", function()
	local world, _, client = start()
	local log = {}
	client:run(function()
		local actions = client:env().game:GetService("ContextActionService")
		actions:BindActionAtPriority("low", function()
			table.insert(log, "low")
			return Enum.ContextActionResult.Sink
		end, false, 10, Enum.KeyCode.K)
		actions:BindActionAtPriority("high", function(name, state, input)
			table.insert(log, `{name} {state.Name} {input.KeyCode.Name}`)
			return Enum.ContextActionResult.Pass
		end, false, 20, Enum.KeyCode.K)
		client:env().game:GetService("UserInputService").InputBegan:Connect(function(_, processed)
			table.insert(log, `began {processed}`)
		end)
	end)
	client:pressKey(Enum.KeyCode.K)
	same(table.concat(log, ", "), "high Begin K, low, began true")
	table.clear(log)
	client:focus(client:gui().Menu.Panel.Input)
	table.clear(log)
	client:pressKey(Enum.KeyCode.K)
	same(table.concat(log, ", "), "began true")
	world:assertNoErrors()
end)

test("scrolling, dragging and touch", function()
	local world, ada = nil, nil
	world = new():bootServer()
	ada = world:addPlayer({ Name = "Ada", UserId = 11 })
	local client = world:bootClient(ada, { platform = "touch", viewport = Vector2.new(844, 390) })
	world:run(0.5)
	local scroller = client:execute([==[
		local screen = Instance.new("ScreenGui")
		screen.DisplayOrder = 10
		local scroller = Instance.new("ScrollingFrame")
		scroller.Size = UDim2.fromOffset(100, 100)
		scroller.CanvasSize = UDim2.fromOffset(0, 250)
		scroller.Parent = screen
		screen.Parent = game.Players.LocalPlayer.PlayerGui
		assert(game:GetService("UserInputService").TouchEnabled)
		assert(game:GetService("UserInputService").PreferredInput == Enum.PreferredInput.Touch)
		return scroller
	]==])
	client:scroll(scroller, -1)
	same(scroller.CanvasPosition, Vector2.new(0, 100))
	client:scroll(scroller, -5)
	same(scroller.CanvasPosition, Vector2.new(0, 150))
	client:run(function()
		scroller.CanvasPosition = Vector2.new(0, 9000)
	end)
	world:step()
	same(scroller.CanvasPosition, Vector2.new(0, 150))
	client:run(function()
		scroller.Parent.Enabled = false
	end)

	local taps = 0
	local button = client:gui().Menu.Panel.Greet
	client:run(function()
		button.Activated:Connect(function(input)
			same(input.UserInputType, Enum.UserInputType.Touch)
			taps += 1
		end)
	end)
	client:click(button)
	same(taps, 1)

	local path = {}
	client:run(function()
		client:env().game:GetService("UserInputService").InputChanged:Connect(function(input)
			table.insert(path, input.Position.X)
		end)
	end)
	client:drag(Vector2.new(0, 300), Vector2.new(80, 300), 4)
	same(path[#path], 80)
	world:assertNoErrors()
end)

clientTest(
	"core GUI, camera and preferences belong to the client",
	[==[
	local StarterGui = game:GetService("StarterGui")
	fails("has not been registered", function() StarterGui:SetCore("ResetButtonCallback", false) end)
	task.wait(1)
	StarterGui:SetCore("ResetButtonCallback", false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
	same(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat), false)
	same(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Health), true)
	same(workspace.CurrentCamera.ViewportSize, Vector2.new(1280, 720))
	same(game:GetService("GuiService"):GetGuiInset(), Vector2.new(0, 58))
	same(game.Players.LocalPlayer.Name, "Ada")
	local mouse = game.Players.LocalPlayer:GetMouse()
	same(mouse, game.Players.LocalPlayer:GetMouse())
	same(typeof(mouse.Hit), "CFrame")
]==]
)

test("client changes stay local, server changes replicate", function()
	local world, _, client = start()
	local part = world:execute([==[
		local part = Instance.new("Part")
		part.Name = "Shared"
		part.Parent = workspace
		return part
	]==])
	client:run(function()
		part.Transparency = 0.75
		client:env().Instance.new("Folder", world.game.Workspace).Name = "Mine"
	end)
	local function transparency()
		return part.Transparency
	end
	same(client:run(transparency), 0.75)
	same(world:awaitAs(world.server, transparency), 0)
	assert(world:awaitAs(world.server, function()
		return world.game.Workspace:FindFirstChild("Mine") == nil
	end))
	world:execute("workspace.Shared.Transparency = 0.25")
	same(client:run(transparency), 0.25)
	world:assertNoErrors()
end)

test("snapshot is plain data for the painter", function()
	local world, _, client = start()
	local snapshot = client:snapshotGui()
	same(snapshot.Viewport[1], 1280)
	same(snapshot.Keyboard, 0)
	same(#snapshot.Roots, 1)
	local menu = snapshot.Roots[1]
	same(menu.ClassName, "ScreenGui")
	local panel = menu.Children[1]
	same(panel.Properties.AbsolutePosition[1], 490)
	same(math.round(panel.Properties.BackgroundColor3[2] * 255), 30)
	same(panel.Children[1].Properties.PlaceholderText ~= nil, true)
	local function plain(value)
		if type(value) == "table" then
			for key, child in value do
				assert(type(key) == "string" or type(key) == "number")
				plain(child)
			end
		else
			assert(
				type(value) == "string" or type(value) == "number" or type(value) == "boolean",
				typeof(value)
			)
		end
	end
	plain(snapshot)
	assert(#require("@lune/serde").encode("json", snapshot) > 500)
	world:assertNoErrors()
end)

test("shutdown waits for BindToClose", function()
	local world = new():bootServer()
	local log = {}
	local env = world:env()
	world:awaitAs(world.server, function()
		world.game:BindToClose(function()
			env.task.wait(2)
			table.insert(log, "saved")
		end)
	end)
	assert(world:shutdown())
	same(log[1], "saved")
	world:assertNoErrors()
end)

test("server authority: simulation functions, shared input and who may move characters", function()
	local world =
		Harness.new({ src = "Tests/Harness/Fixtures/App", name = "Keystone", authorityMode = "Server" })
	local player = world:addPlayer({ Name = "Ada", UserId = 1 })
	local client = world:bootClient(player)
	world:run(0.5)
	local root = player.Character.HumanoidRootPart
	world:execute([[
		local player = game:GetService("Players"):GetPlayers()[1]
		local context = Instance.new("InputContext")
		context.Name = "Test"
		local action = Instance.new("InputAction")
		action.Name = "Up"
		local binding = Instance.new("InputBinding")
		binding.KeyCode = Enum.KeyCode.Space
		binding.Parent = action
		action.Parent = context
		context.Parent = player
		local root = player.Character.HumanoidRootPart
		game:GetService("RunService"):BindToSimulation(function(delta)
			root:SetAttribute("Steps", (root:GetAttribute("Steps") or 0) + 1)
			if action:GetState() then
				root.CFrame += Vector3.yAxis * delta
			end
		end)
	]])
	world:run(1)
	same(root:GetAttribute("Steps"), 60)
	-- Always at the same rate, whatever the frame rate
	world:run(1, 1 / 20)
	same(root:GetAttribute("Steps"), 120)

	local before = root.Position.Y
	client:pressKey(Enum.KeyCode.Space)
	world:run(1)
	client:releaseKey(Enum.KeyCode.Space)
	world:run(1)
	assert(math.abs(root.Position.Y - before - 1) < 0.05, `moved {root.Position.Y - before}`)
	client:run(function()
		root.CFrame = CFrame.new(0, 500, 0)
	end)
	world:step()
	assert(root.Position.Y < 100, "clients don't move characters with server authority")
	world:assertNoErrors()

	world:execute([[
		game:GetService("RunService"):BindToSimulation(function()
			local humanoid = game:GetService("Players"):GetPlayers()[1].Character:FindFirstChildOfClass("Humanoid")
		end)
	]])
	world:step()
	assert(world.errors[1].message:find("no simulation access", 1, true), world.errors[1].message)
end)

test("letting go of one binding while another is held isn't imitated", function()
	local world = Harness.new({ src = "Tests/Harness/Fixtures/App", name = "Keystone" })
	local player = world:addPlayer({ Name = "Ada", UserId = 1 })
	local client = world:bootClient(player)
	world:run(0.5)
	client:execute([[
		local context = Instance.new("InputContext")
		local action = Instance.new("InputAction")
		local key, button = Instance.new("InputBinding"), Instance.new("InputBinding")
		key.KeyCode = Enum.KeyCode.Space
		button.Type = Enum.InputBindingType.Scriptable
		key.Parent, button.Parent = action, action
		action.Parent = context
		context.Parent = game:GetService("Players").LocalPlayer
		button:Fire(false)
		game:GetService("UserInputService").InputBegan:Connect(function()
			task.wait()
			button:Fire(false)
		end)
	]])
	world:assertNoErrors()
	client:pressKey(Enum.KeyCode.Space)
	world:step()
	assert(world.errors[1].message:find("while another is held", 1, true), world.errors[1].message)
end)

test("a tag that a client changes is only changed for that client", function()
	local world, _, client = start()
	local part = world:env().Instance.new("Part")
	part:AddTag("A")
	part:AddTag("B")
	part.Parent = world.game.Workspace
	world:run(0.2)
	client:run(function()
		local service = world.game:GetService("CollectionService")
		local removed = 0
		service:GetInstanceRemovedSignal("A"):Connect(function()
			removed += 1
		end)
		part:RemoveTag("A")
		part:AddTag("C")
		world:run(0.1)
		same(table.concat(part:GetTags(), " "), "B C")
		same(#service:GetTagged("A"), 0)
		same(removed, 1)
	end)
	world:awaitAs(world.server, function()
		same(table.concat(part:GetTags(), " "), "A B")
		same(#world.game:GetService("CollectionService"):GetTagged("A"), 1)
	end)
end)

------------------------------------------------------------------------------ devices that aren't trusted

test("the server doesn't hear of movement that a client simulates, but its own writes fire", function()
	for _, all in { false, true } do
		local world, ada, client = start({ movementFiresSignals = all })
		world:execute([[
			local root = game:GetService("Players").Ada.Character.HumanoidRootPart
			_G.fired = { CFrame = 0, Position = 0 }
			for name in _G.fired do
				root:GetPropertyChangedSignal(name):Connect(function()
					_G.fired[name] += 1
				end)
			end
		]])
		client:execute([[
			_G.heard = 0
			game:GetService("Players").LocalPlayer.Character.HumanoidRootPart:GetPropertyChangedSignal("CFrame"):Connect(function()
				_G.heard += 1
			end)
		]])
		local fired, root = world:env()._G.fired, ada.Character.HumanoidRootPart
		world:moveCharacter(ada, Vector3.new(40, 3, 0)):step()
		same(root.Position, Vector3.new(40, 3, 0))
		same(ada.Character.Head.Position.X, 40)
		same(fired.CFrame, if all then 1 else 0)
		same(fired.Position, if all then 1 else 0)
		same(client:env()._G.heard, 1)
		world:execute([[
			game:GetService("Players").Ada.Character:PivotTo(CFrame.new(0, 3, 0))
		]])
		world:step()
		same(fired.CFrame, if all then 2 else 1)
		same(fired.Position, if all then 2 else 1)
		same(client:env()._G.heard, 2)
		world:assertNoErrors()
	end
end)

test("ping can be set for the world, for a player and while they play", function()
	local world = new({ ping = 0.2 })
	local ada = world:addPlayer({ Name = "Ada" })
	local bob = world:addPlayer({ Name = "Bob", ping = 0.4 })
	same(ada:GetNetworkPing(), 0.2)
	same(bob:GetNetworkPing(), 0.4)
	world:setPing(bob, 0.1)
	same(bob:GetNetworkPing(), 0.1)
	same(new():addPlayer({ Name = "Cy" }):GetNetworkPing(), 0.05)
end)

test("LocalScripts run from a PlayerGui, and those in an Actor have modules of their own", function()
	local world = Harness.new({ src = "Tests/Harness/Fixtures/Pieces", name = "Pieces" }):bootServer()
	local ada = world:addPlayer({ Name = "Ada" })
	local bob = world:addPlayer({ Name = "Bob" })
	local first, second = world:bootClient(ada), world:bootClient(bob)
	world:run(0.5)
	local tree = world.game.ServerScriptService.Pieces.Pieces
	same(tree.Body.ClassName, "LocalScript")
	same(tree.Engine.ClassName, "Actor")
	same(tree.Engine.Engine.ClassName, "LocalScript")

	-- Each script adds one to the counter that it required. Two share a VM, the third has its own.
	first:run(function()
		local pieces = first:gui().Pieces
		same(pieces.Link:GetAttribute("Actor"), "none")
		same(pieces.Engine.Engine:GetAttribute("Actor"), "Engine")
		same(pieces.Link:GetAttribute("Count") + pieces.Body:GetAttribute("Count"), 3)
		same(pieces.Engine.Engine:GetAttribute("Count"), 1)
	end)
	assert(second:run(function()
		return ada:FindFirstChild("PlayerGui") == nil
	end))
	world:assertNoErrors()
end)

test("the console tells which script an error is from, or that there is none", function()
	local world, _, client = start()
	client:execute([[
		_G.lines, _G.errors = {}, {}
		game:GetService("LogService").MessageOut:Connect(function(message, kind)
			table.insert(_G.lines, `{kind.Name}: {message}`)
		end)
		game:GetService("ScriptContext").Error:Connect(function(message, _, origin)
			table.insert(_G.errors, { Message = message, Script = origin })
		end)
	]])
	local seen = client:env()._G
	client:console("hello"):console("boom", "error")
	same(table.concat(seen.lines, ", "), "MessageOutput: hello, MessageError: boom")
	same(#seen.errors, 1)
	same(seen.errors[1].Message, "boom")
	same(seen.errors[1].Script, nil)
	world:assertNoErrors()

	local module = world.game.ReplicatedStorage.App.Shared.Counter
	client:env().task.spawn(client:require(module).add, {})
	world:flush()
	same(#seen.errors, 2)
	same(seen.errors[2].Script, module)
	world:clearErrors()
end)

test("ways lead around walls, over steps and up trusses, and fail like in Roblox", function()
	local world = new()
	local Workspace = world.game.Workspace
	local function part(position, size, className)
		local record = Instances.new(world, className or "Part")
		local proxy = record.proxy
		proxy.Anchored, proxy.Size, proxy.CFrame = true, size, CFrame.new(position)
		proxy.Parent = Workspace
		return proxy
	end
	for _, child in Workspace:GetChildren() do
		if child:IsA("BasePart") then
			child:Destroy()
		end
	end
	part(Vector3.new(0, -1, 0), Vector3.new(80, 2, 80))
	local wall = part(Vector3.new(-10, 5, 0), Vector3.new(60, 10, 1))
	part(Vector3.new(30, 6, -30), Vector3.new(12, 12, 12))
	part(Vector3.new(23, 7, -30), Vector3.new(2, 14, 2), "TrussPart")
	local service = world.game:GetService("PathfindingService")
	local function find(from, to, parameters)
		local path = service:CreatePath(parameters)
		same(path.Status, Enum.PathStatus.NoPath)
		world:await(function()
			path:ComputeAsync(from, to)
		end)
		return path.Status, path:GetWaypoints()
	end
	local north, south, roof = Vector3.new(-20, 0, -20), Vector3.new(-20, 0, 20), Vector3.new(30, 12, -30)

	local status, points = find(north, south)
	same(status, Enum.PathStatus.Success)
	same(points[#points].Position, south)
	local crossed = 0
	for index = 2, #points do
		local a, b = points[index - 1].Position, points[index].Position
		same((a - b).Magnitude < 4.5, true)
		if a.Z * b.Z <= 0 and a.Z ~= b.Z then
			crossed = math.max(a.X, b.X)
		end
	end
	assert(crossed > 21, `it went through the wall at {crossed}`)

	-- A closed door is no way, unless a modifier says that it opens.
	wall.Size, wall.CFrame = Vector3.new(80, 10, 1), CFrame.new(0, 5, 0)
	status, points = find(north, south)
	same(status, Enum.PathStatus.NoPath)
	same(#points, 0)
	local modifier = Instances.new(world, "PathfindingModifier").proxy
	modifier.PassThrough = true
	modifier.Parent = wall
	same(find(north, south), Enum.PathStatus.Success)

	-- Labels cost what the agent says, and trusses are only for those that climb.
	modifier.PassThrough, modifier.Label, wall.CanCollide = false, "Gate", false
	same(find(north, south, { Costs = { Gate = math.huge } }), Enum.PathStatus.NoPath)
	same(find(north, south, { Costs = { Gate = 2 } }), Enum.PathStatus.Success)
	same(find(north, roof), Enum.PathStatus.NoPath)
	status, points = find(north, roof, { AgentCanClimb = true })
	same(status, Enum.PathStatus.Success)
	local climbs = 0
	for _, point in points do
		climbs += if point.Label == "Climb" then 1 else 0
	end
	same(climbs, 2)

	world.failing["Path.ComputeAsync"] = true
	assert(not pcall(find, north, south), "it doesn't fail")
	same(#Workspace:QueryDescendants("PathfindingModifier"), 1)
	assert(not pcall(function()
		service:CreatePath({ Radius = 2 })
	end))
	world:assertNoErrors()
end)

test("remotes are found without naming where they are", function()
	local world, ada = start({ name = "App" })
	local remotes = Harness.remotes(world)
	same(remotes.Push.ClassName, "RemoteEvent")
	same(world:invokeRemote(ada, remotes.Request, "greet"), "Hello, Ada")
	assert(not pcall(Harness.remotes, new()))
end)

test("a missing layout or typo in a test helper is reported", function()
	local world, _, client = start()
	assert(not pcall(client.type, client, client:gui().Menu.Panel, "not a text box"))
	assert(not pcall(world.waitFor, world, function()
		return false
	end, 0.2))
end)

Harness.finish()
