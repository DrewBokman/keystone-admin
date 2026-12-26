--[[
	Running code: the toggle, who may do it, what code can reach, what comes back, its limits, how it is
	stopped, what a device may say about it, and saved scripts. Tests/CodePage.spec.luau has the page in
	the panel and the editor in Dex.
]]

local Harness = require("./Harness")
local test = Harness.test

local OWNER, SECOND, BUILDER, ADMIN = 1, 2, 3, 4
local PEOPLE = {
	{ Name = "Olive", UserId = OWNER },
	{ Name = "Adam", UserId = ADMIN },
	{ Name = "Bea", UserId = BUILDER },
	{ Name = "Bob", UserId = 10 },
	{ Name = "Cleo", UserId = 11 },
}

--- A server where code execution is on unless options.off is set. Olive owns it, Bea may run code too but
--- ranks lower, and Adam is an admin.
local function newServer(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.CodeExecution.Enabled = not options.off
		table.insert(config.Roles, {
			Id = "builder",
			Name = "Builder",
			Level = 900,
			Color = "#FFFFFF",
			Inherits = "admin",
			Permissions = options.permissions or { "developer.run", "developer.runclient", "developer.code" },
			Members = { Users = { BUILDER } },
		})
		for _, role in config.Roles do
			if role.Id == "owner" then
				role.Members.Users = { OWNER, SECOND }
			elseif role.Id == "admin" then
				role.Members.Users = { ADMIN }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	if options.before then
		options.before(world)
	end
	world:bootServer()
	world:run(0.1)
	local players = {}
	for _, person in PEOPLE do
		players[person.Name] = world:addPlayer(table.clone(person))
	end
	world:run(1)
	return world, players
end

local function server(world)
	return world.game.ServerScriptService.Keystone.Server
end

local function request(world, player, ...)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, ...)
end

--- Runs a line. Returns whether it worked, the message and the whole result.
local function run(world, player, line)
	world:run(0.5)
	local response = request(world, player, "run", line)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message or "", last
end

local function expect(world, player, line, expected)
	local ok, message, result = run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	if expected then
		assert(message == expected, `"{line}" gave "{message}", not "{expected}"`)
	end
	return result, message
end

local function refuse(world, player, line, fragment)
	local ok, message, result = run(world, player, line)
	assert(
		not ok and string.find(message, fragment, 1, true),
		`"{line}" gave {if ok then "" else "the error "}"{message}", not "{fragment}"`
	)
	return result
end

local function query(world, player, name, params)
	world:run(0.5)
	return request(world, player, "query", { Name = name, Params = params or {} })
end

--- A run as the page gets it, with its code and output.
local function read(world, player, id)
	local answer = query(world, player, "coderun", { Id = id })
	assert(answer.Ok, answer.Message)
	return assert(answer.Data.Run, `there is no run #{id}`)
end

local function texts(lines)
	local result = {}
	for _, line in lines do
		table.insert(result, line.Text)
	end
	return table.concat(result, "|")
end

-- ---------------------------------------------------------------- Results

test("an expression answers with its value, and other code with what it returns or prints", function()
	local world, players = newServer()
	expect(world, players.Olive, "run 1 + 1", "2")
	expect(world, players.Olive, "s return 'a', nil, {1, x = true}", '"a"\nnil\n{ 1, x = true }')
	expect(world, players.Olive, "script print('hi', 5)", "hi 5")
	expect(world, players.Olive, "run local x = 3", "Done.")
	expect(world, players.Olive, "run workspace", "Workspace")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("a loop without a pause is stopped by each limit", function()
	local world, players = newServer()
	world:require(Harness.find(world.root.proxy, "Server", "Code.Runs")).Clock = os.clock
	refuse(world, players.Olive, "runwith normal,busy=0.1 while true do end", "0.1 s without a pause")
	refuse(world, players.Olive, "runwith normal,steps=10k while true do end", "more than 10k steps")
	world:shutdown()
end)

-- ---------------------------------------------------------------- The toggle

local COMMANDS = {
	"code",
	"coderuns",
	"stopcode",
	"limitcode",
	"run",
	"s",
	"script",
	"runwith",
	"runclient",
	"cs",
	"ls",
	"runclientwith",
	"scripts",
	"runscript",
	"rs",
	"savescript",
	"updatescript",
	"renamescript",
	"copyscript",
	"describescript",
	"placescript",
	"limitscript",
	"delscript",
	"deletescript",
	"codelimits",
	"restartcode",
	"forgetauthor",
}

local function lumenModules(world)
	local count = 0
	for record in world.server.modules do
		if record.parent and record.parent.props.Name == "Lumen" then
			count += 1
		end
	end
	return count
end

--- Nothing about code can be told from the outside, and Lumen was never loaded.
local function assertAbsent(world, players)
	local catalog = request(world, players.Olive, "hello").Catalog
	for name in catalog.Queries do
		assert(not string.find(name, "^code"), `the query {name} is offered`)
	end
	for _, command in catalog.Commands do
		assert(not table.find(COMMANDS, command.Name), `the command {command.Name} is offered`)
	end
	assert(catalog.Lists.script == nil and catalog.Interface.MaxCodeLength == nil)
	for _, name in COMMANDS do
		refuse(world, players.Olive, `{name} x`, `There is no command "{name}"`)
	end
	for _, action in { "ready", "report", "x" } do
		assert(request(world, players.Olive, "code", action, {}).Message == "Not available.")
	end
	local answer = query(world, players.Olive, "code")
	assert(not answer.Ok and answer.Message == query(world, players.Olive, "nothing").Message)
	assert(lumenModules(world) == 0, "Lumen was loaded")
end

test("nothing of it exists while the toggle is off, which it is by default", function()
	local world, players = newServer({ off = true })
	assertAbsent(world, players)
	world:assertNoErrors()
	world:shutdown()
end)

test("the toggle is read once, so nothing at runtime turns it on", function()
	local world, players = newServer({ off = true })
	world:require(world.game.ServerScriptService.Keystone.Config).CodeExecution.Enabled = true
	world:require(server(world).Settings).CodeExecution.Enabled = true
	world:run(1)
	assertAbsent(world, players)
	world:shutdown()
end)

test("a copy without Lumen says so once and stays off", function()
	local world, players = newServer({
		before = function(world)
			server(world).Lumen:Destroy()
		end,
	})
	local warnings = 0
	for _, entry in world.errors do
		warnings += if string.find(entry.message, "comes without Lumen", 1, true) then 1 else 0
	end
	assert(warnings == 1 and #world.errors == 1, `{#world.errors} problems`)
	assertAbsent(world, players)
	expect(world, players.Olive, "speed me 20")
	world:shutdown()
end)

test("Server and Clients can be turned off on their own", function()
	local world, players = newServer({
		configure = function(config)
			config.CodeExecution.Clients = false
		end,
	})
	expect(world, players.Olive, "run 1", "1")
	refuse(world, players.Olive, "runclient 1", "There is no command")
	expect(world, players.Olive, "savescript a return 7")
	refuse(world, players.Olive, "runscript a me", "You can't run code there.")
	world:shutdown()

	world, players = newServer({
		configure = function(config)
			config.CodeExecution.Server = false
		end,
	})
	refuse(world, players.Olive, "run 1", "There is no command")
	expect(world, players.Olive, "savescript a return 7")
	refuse(world, players.Olive, "runscript a server", "You can't run code there.")
	world:shutdown()
end)

-- ---------------------------------------------------------------- Rights

test("only roles that were given the permissions by name can run code", function()
	local world, players = newServer({ permissions = { "developer.*" } })
	for _, player in { players.Adam, players.Bob, players.Bea } do
		for _, name in COMMANDS do
			refuse(world, player, `{name} x`, `There is no command "{name}"`)
		end
		for _, name in { "code", "coderun", "codescripts", "codescript", "codecheck" } do
			assert(not query(world, player, name).Ok, name)
		end
		local lists = request(world, player, "hello").Catalog.Lists
		assert(lists.script == nil or #lists.script == 0)
	end
	expect(world, players.Olive, "run 1", "1")
	world:shutdown()
end)

test("a permission in Config.Commands can't open code to anyone else", function()
	local world, players = newServer({
		configure = function(config)
			config.Commands = config.Commands or {}
			config.Commands.run = { Permission = "moderation.kick" }
		end,
	})
	refuse(world, players.Adam, "run 1", "You can't run code there.")
	world:shutdown()
end)

test("code runs on devices of lower roles only", function()
	local world, players = newServer()
	refuse(world, players.Bea, "runclient @Olive 1", "Olive")
	local _, message = expect(world, players.Bea, "runclient others 1")
	assert(string.find(message, "Left out 1", 1, true), message)
	expect(world, players.Bea, "savescript a return 1")
	refuse(world, players.Bea, "runscript a @Olive", "Olive")
	world:bootClient(players.Bob)
	expect(world, players.Bea, "runclient @Bob 1 + 2", "From Bob's device: 3")
	world:shutdown()
end)

-- ---------------------------------------------------------------- The code itself

test("code arrives exactly as it was typed", function()
	local world, players = newServer()
	for _, source in
		{
			[[return "a && b", 'c;kick bob', "%d %s %%", `{1 + 1}`]],
			"local t = {\n\t'x',\n}\nreturn #t -- ;run 2 && kick all",
			'return [==[ ]] "" ]==]   ',
			"return 'ä€😀'",
		}
	do
		local result = expect(world, players.Olive, `run {source}`)
		assert(read(world, players.Olive, result.Runs[1]).Source == source, source)
	end
	expect(world, players.Olive, [[run "a && b"]], [["a && b"]])
	expect(world, players.Olive, "speed me 20 && run ';kick bob && ' .. 1", [[";kick bob && 1"]])
	assert(players.Bob.Parent, "part of the code ran as a command")

	-- Only code may be longer than other commands.
	local limit = world:require(server(world).Settings).CodeExecution.MaxCodeLength
	expect(world, players.Olive, `run return #"{string.rep("x", limit - 10)}"`, tostring(limit - 10))
	refuse(world, players.Olive, `run return #"{string.rep("x", limit)}"`, "")
	refuse(world, players.Olive, `run 1 {string.rep(" ", 700)}&& kick {string.rep("x", limit)}`, "")
	refuse(world, players.Olive, `kick {string.rep("x", 700)}`, "too long")
	world:shutdown()
end)

test("mistakes and errors come back with their line", function()
	local world, players = newServer()
	refuse(world, players.Olive, "run local a = 1\nlocal b = = 2", "Line 2: ")
	refuse(world, players.Olive, "run print('x')\n\nerror('oh no')", "Line 3: oh no")
	refuse(world, players.Olive, "run local t = nil\nreturn t.x", "Line 2: ")
	refuse(world, players.Olive, "run error({})", "")
	local result =
		expect(world, players.Olive, "run task.delay(2, function()\nerror('later') end) task.wait(5)")
	world:run(4)
	local lines = read(world, players.Olive, result.Runs[1]).Lines
	assert(lines[1].Kind == "error" and lines[1].Line == 2 and lines[1].Text == "later")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("output is capped, and what is left out is counted", function()
	local world, players = newServer()
	local result = expect(world, players.Olive, "run for i = 1, 5000 do print(i) end")
	local seen = read(world, players.Olive, result.Runs[1])
	assert(#seen.Lines <= 300 and #seen.Lines + seen.Omitted == 5000, `{#seen.Lines} and {seen.Omitted}`)
	result = expect(world, players.Olive, "run print(string.rep('x', 1e6))")
	assert(#read(world, players.Olive, result.Runs[1]).Lines[1].Text <= 1010)
	-- Only to the one who ran it.
	for _, player in { players.Bea, players.Bob } do
		for _, sent in world.traffic do
			assert(sent.direction ~= "client" or sent.player ~= player.Name or sent.arguments[1] ~= "code")
		end
	end
	world:shutdown()
end)

test("code can't reach Keystone's modules or environment", function()
	local world, players = newServer()
	expect(world, players.Olive, "run player.Name, typeof(character), script", '"Olive"\n"Instance"\nnil')
	local keystone = world.game.ServerScriptService.Keystone
	local runs = Harness.find(keystone, "Server", "Code.Runs")
	for _, module in { keystone.Server.Settings, keystone.Config, runs, keystone.Server.Lumen.LumenLuau } do
		refuse(
			world,
			players.Olive,
			`run require(game.{module:GetFullName()})`,
			"Code can't use Keystone's modules"
		)
	end
	-- A path would be read from where Keystone's own module is, which knows what "@Server" means.
	for _, path in
		{
			"@Server/Permissions",
			"@Features/Code/Server/Code/Rights",
			"@Server/../API",
			"./Rights",
			"../../../../Server/Permissions",
			"@self/Child",
			"@game/ServerScriptService/Keystone/Server/Permissions",
		}
	do
		refuse(world, players.Olive, `run require("{path}")`, "Code can't require a path")
	end
	expect(world, players.Olive, "run type(require(game.ServerScriptService.Keystone.API))", '"table"')
	-- Whatever level is asked for, the environment is the one of the code.
	expect(
		world,
		players.Olive,
		"run local mine = getfenv(1) for level = 0, 8 do local ok, env = pcall(getfenv, level) "
			.. "if ok and env ~= mine then return level end end",
		"Done."
	)
	expect(world, players.Olive, "run marker = 5 setfenv(1, { print = print }) ", "Done.")
	expect(world, players.Olive, "run marker", "nil")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

-- ---------------------------------------------------------------- Limits

local function useRealClock(world)
	world:require(Harness.find(world.root.proxy, "Server", "Code.Runs")).Clock = os.clock
end

local function stateOf(world, player, id)
	local seen = read(world, player, id)
	return seen.State, seen.Reason or "", seen
end

test("every limit stops what goes above it, and says which it was", function()
	local world, players = newServer()
	local olive = players.Olive
	refuse(world, olive, "runwith timeout=0.5 task.wait(20)", "It took longer than 0.5 s.")
	refuse(
		world,
		olive,
		"runwith none,steps=5k while true do task.wait() for i = 1, 999 do end end",
		"more than 5k steps"
	)
	refuse(
		world,
		olive,
		"runwith none,rate=1000 while true do task.wait() for i = 1, 999 do end end",
		"more than 1k steps per second"
	)
	refuse(
		world,
		olive,
		"runwith none,memory=1 local t = {} while true do table.insert(t, table.create(1e4, 1)) end",
		"Memory grew by more than 1 MB"
	)
	useRealClock(world)
	refuse(world, olive, "runwith none,busy=0.05 while true do end", "0.05 s without a pause")
	-- pcall can't hold on to it.
	refuse(
		world,
		olive,
		"runwith none,busy=0.05 while true do pcall(function() while true do end end) end",
		"without a pause"
	)
	world:shutdown()
end)

test("each preset does what it says", function()
	local world, players = newServer()
	local olive = players.Olive
	local ids = {}
	for _, preset in { "quick", "normal", "long", "none" } do
		local result =
			expect(world, olive, `runwith {preset} while true do task.wait(1) for i = 1, 2000 do end end`)
		ids[preset] = result.Runs[1]
	end
	world:run(6, 0.1)
	assert(stateOf(world, olive, ids.quick) == "stopped")
	assert(stateOf(world, olive, ids.normal) ~= "stopped")
	world:run(310, 0.25)
	assert(stateOf(world, olive, ids.normal) == "stopped")
	-- Meant to go on: more steps than any total would allow, but never many at once.
	for _, preset in { "long", "none" } do
		local state, reason = stateOf(world, olive, ids[preset])
		assert(state == "running" or state == "waiting", `{preset}: {state} {reason}`)
	end
	refuse(
		world,
		olive,
		"runwith long while true do task.wait() for i = 1, 5000 do end end",
		"50k steps per second"
	)
	world:shutdown()
end)

test("limits change while code runs, except how often they are checked", function()
	local world, players = newServer()
	local olive = players.Olive
	local result = expect(world, olive, "runwith quick while true do task.wait(1) end")
	local id = result.Runs[1]
	expect(world, olive, `limitcode {id} long`)
	world:run(20, 0.1)
	local state, _, seen = stateOf(world, olive, id)
	assert(state ~= "stopped" and seen.Limits.Timeout == 0)
	local _, message = expect(world, olive, `limitcode {id} every=1`)
	assert(string.find(message, "Restart", 1, true), message)
	expect(world, olive, `limitcode {id} timeout=1`)
	world:run(1)
	assert(stateOf(world, olive, id) == "stopped")
	refuse(world, olive, `limitcode {id} long`, "already ended")
	refuse(world, olive, "limitcode 999 long", "Nothing that you can see")
	world:shutdown()
end)

test("nobody gets above the maximum in the config", function()
	local world, players = newServer({
		configure = function(config)
			config.CodeExecution.Maximum = { Busy = 0.5, Timeout = 60, Steps = 1e6, Rate = 0, Memory = 100 }
		end,
	})
	local result = expect(world, players.Olive, "runwith none,timeout=9999 task.wait(100)")
	local limits = read(world, players.Olive, result.Runs[1]).Limits
	assert(limits.Busy == 0.5 and limits.Timeout == 60 and limits.Steps == 1e6 and limits.Memory == 100)
	expect(world, players.Olive, `limitcode {result.Runs[1]} timeout=0`)
	assert(read(world, players.Olive, result.Runs[1]).Limits.Timeout == 60)
	expect(world, players.Olive, "codelimits none")
	assert(query(world, players.Olive, "code").Data.Defaults.Timeout == 60)
	world:shutdown()
end)

test("limits that make no sense are refused", function()
	local world, players = newServer()
	for _, text in
		{ "fast", "steps=-1", "steps=nan", "steps=inf", "steps=1e999", "busy=0", "x=1", "normal,", "=" }
	do
		local ok, message = run(world, players.Olive, `runwith {text} 1`)
		assert(not ok, `{text} was accepted: {message}`)
	end
	world:shutdown()
end)

test("the defaults for new code are kept for every server", function()
	local world, players = newServer()
	expect(world, players.Olive, "codelimits long")
	local other, others = newServer({ datastores = world.datastores })
	other:run(1)
	assert(query(other, others.Olive, "code").Data.Defaults.Rate == 5e4)
	refuse(world, players.Bob, "codelimits none", "There is no command")
	world:shutdown()
	other:shutdown()
end)

test("a server that missed the messages gets the scripts and the defaults all the same", function()
	local world, players = newServer()
	local other, others = newServer({ datastores = world.datastores, bus = world.bus })
	other:run(1)
	other.loseMessages = true
	expect(world, players.Olive, "codelimits long")
	expect(world, players.Olive, "savescript a return 1")
	other:run(5)
	assert(#query(other, others.Olive, "codescripts").Data.Scripts == 0)
	other:run(400, 1)
	assert(query(other, others.Olive, "code").Data.Defaults.Rate == 5e4)
	assert(#query(other, others.Olive, "codescripts").Data.Scripts == 1)
	expect(world, players.Olive, "delscript a")
	other:run(400, 1)
	assert(#query(other, others.Olive, "codescripts").Data.Scripts == 0)
	world:shutdown()
	other:shutdown()
end)

test("limits that only count in this server stay when it reads again", function()
	local world, players = newServer()
	world.failDataStores = true
	expect(world, players.Olive, "codelimits long")
	world.failDataStores = false
	world:run(800, 1)
	assert(query(world, players.Olive, "code").Data.Defaults.Rate == 5e4)
	world:shutdown()
end)

-- ---------------------------------------------------------------- Stopping

test("stopcode ends loops, waits and connections", function()
	local world, players = newServer()
	local olive = players.Olive
	local part =
		world:execute("local p = Instance.new('Part') p.Name = 'Counter' p.Parent = workspace return p")
	local loop = expect(
		world,
		olive,
		"run while true do task.wait(0.1) workspace.Counter:SetAttribute('Loop', os.clock()) end"
	).Runs[1]
	local event = expect(
		world,
		olive,
		"run connect(workspace.ChildAdded, function(c) workspace.Counter:SetAttribute('Event', c.Name) end) "
			.. "own(Instance.new('Folder', workspace)).Name = 'Mine'"
	).Runs[1]
	assert(stateOf(world, olive, event) == "connected")
	world:execute("Instance.new('Folder', workspace).Name = 'One'")
	world:run(0.5)
	assert(part:GetAttribute("Event") == "One" and part:GetAttribute("Loop"))

	expect(world, olive, `stopcode {loop}`, `Stopped #{loop}.`)
	expect(world, olive, `stopcode #{event}`)
	assert(not world.game.Workspace:FindFirstChild("Mine"), "what it owned is still there")
	local last = part:GetAttribute("Loop")
	world:execute("Instance.new('Folder', workspace).Name = 'Two'")
	world:run(1)
	assert(part:GetAttribute("Event") == "One" and part:GetAttribute("Loop") == last)
	assert(select(2, stateOf(world, olive, loop)) == "Stopped by Olive.")
	refuse(world, olive, "stopcode", "Nothing you started is running.")

	expect(world, olive, "run task.wait(100)")
	expect(world, olive, "run task.wait(100)")
	expect(world, olive, "stopcode all", "Stopped 2 runs.")
	refuse(world, olive, "stopcode x", "is not the number of a run")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("who may see and stop code follows rank", function()
	local world, players = newServer()
	local first = expect(world, players.Olive, "run task.wait(100)").Runs[1]
	local second = expect(world, players.Bea, "run task.wait(100)").Runs[1]
	local seen = query(world, players.Bea, "code").Data
	assert(#seen.Runs == 1 and seen.Runs[1].Id == second and seen.Hidden == 1)
	assert(query(world, players.Bea, "coderun", { Id = first }).Data.Run == nil)
	refuse(world, players.Bea, `stopcode {first}`, "Nothing that you can see")
	refuse(world, players.Bea, `limitcode {first} none`, "Nothing that you can see")
	assert(#query(world, players.Olive, "code").Data.Runs == 2)
	expect(world, players.Olive, `stopcode {second}`)
	assert(select(2, stateOf(world, players.Bea, second)) == "Stopped by Olive.")
	world:shutdown()
end)

test("code ends when its starter leaves or loses the role, and when the server shuts down", function()
	local world, players = newServer()
	local execute = "while true do task.wait(0.1) workspace:SetAttribute('%s', os.clock()) end"
	local function ticks(name)
		local before = world.game.Workspace:GetAttribute(name)
		world:run(1)
		return world.game.Workspace:GetAttribute(name) ~= before
	end
	expect(world, players.Olive, "setrole @Cleo builder")
	expect(world, players.Cleo, `run {string.format(execute, "Role")}`)
	expect(world, players.Bea, `run {string.format(execute, "Left")}`)
	expect(world, players.Olive, `runwith long {string.format(execute, "Shut")}`)
	assert(ticks("Role") and ticks("Left") and ticks("Shut"))
	expect(world, players.Olive, "removerole @Cleo")
	assert(not ticks("Role"), "it went on after the role was taken away")
	world:removePlayer(players.Bea)
	assert(not ticks("Left"), "it went on after its starter left")
	local reasons = {}
	for _, entry in query(world, players.Olive, "code").Data.Runs do
		table.insert(reasons, entry.Reason or "")
	end
	assert(string.find(table.concat(reasons, "|"), "Bea left.", 1, true), table.concat(reasons, "|"))
	assert(ticks("Shut"))
	world:shutdown()
	assert(not ticks("Shut"))
end)

-- ---------------------------------------------------------------- Devices

--- What has LumenVM.
local function package(player)
	return player.PlayerGui:FindFirstChild("KeystoneCode")
end

--- One for each run on a device.
local function packages(player)
	local result = {}
	for _, object in player.PlayerGui:GetChildren() do
		if object.Name == "KeystoneRun" then
			table.insert(result, object)
		end
	end
	return result
end

--- Takes the code of the newest run in place of the device, as a changed client could. Returns the key.
local function claim(world, player)
	local all = packages(player)
	local answer = request(world, player, "code", "ready", all[#all]:GetAttribute("Session"))
	assert(answer.Ok, answer.Message)
	return answer.Key, answer.Order
end

test("only a device that code runs on gets LumenVM, once, and it survives a respawn", function()
	local world, players = newServer()
	world:bootClient(players.Bob)
	world:bootClient(players.Cleo)
	world:run(1)
	assert(not package(players.Bob))
	expect(world, players.Olive, "runclient @Bob return player.Name", [[From Bob's device: "Bob"]])
	local first = assert(package(players.Bob), "there is no package")
	assert(first:FindFirstChild("LumenVM") and not first:FindFirstChild("LumenLuau"))
	assert(first:FindFirstChild("Licence"))
	assert(not package(players.Cleo) and not package(players.Olive))
	local id = expect(world, players.Olive, "runclient @Bob while true do task.wait(1) end").Runs[1]
	world:await(function()
		players.Bob:LoadCharacterAsync()
	end)
	world:run(2)
	assert(package(players.Bob) == first)
	assert(stateOf(world, players.Olive, id) ~= "stopped")
	expect(world, players.Olive, "runclient @Bob character == player.Character", "From Bob's device: true")
	refuse(world, players.Olive, "runclient @Bob local x\nerror('there')", "From Bob's device: Line 2: there")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("runclient without a target is for yourself, and knows code from names", function()
	local world, players = newServer()
	world:bootClient(players.Olive)
	world:bootClient(players.Bob)
	expect(world, players.Olive, "cs player.Name", '"Olive"')
	expect(world, players.Olive, "ls local bob = 2 return bob", "2")
	expect(world, players.Olive, "runclient bob player.Name", [[From Bob's device: "Bob"]])
	expect(world, players.Olive, "runclient me,bob print(1)")
	world:shutdown()
end)

test("code on a device is stopped from the server, with and without its help", function()
	local world, players = newServer()
	local client = world:bootClient(players.Bob)
	local first = expect(world, players.Olive, "runclient @Bob while true do task.wait(0.1) end").Runs[1]
	expect(world, players.Olive, `stopcode {first}`, `Asked Bob's device to stop #{first}.`)
	world:run(1)
	assert(stateOf(world, players.Olive, first) == "stopped" and #packages(players.Bob) == 0)

	-- A device that no longer answers, like one that an exploiter changed.
	local second = expect(world, players.Olive, "runclient @Bob while true do task.wait(0.1) end").Runs[1]
	local third = expect(world, players.Olive, "runclient @Bob while true do task.wait(0.1) end").Runs[1]
	world:closeClientSide(client.side)
	expect(world, players.Olive, `stopcode {second}`)
	world:run(4)
	local state, reason = stateOf(world, players.Olive, second)
	assert(state == "stopped" and string.find(reason, "didn't confirm", 1, true), reason)
	-- Only that one is taken away.
	assert(stateOf(world, players.Olive, third) ~= "stopped" and #packages(players.Bob) == 1)
	world:shutdown()
end)

test("a device can only say things about its own runs, and only as text", function()
	local world, players = newServer()
	assert(request(world, players.Bob, "code", "report", "x", {}).Message == "Not available.")
	local first = expect(world, players.Olive, "runclient @Bob task.wait(100)").Runs[1]
	local firstKey, order = claim(world, players.Bob)
	assert(order.Id == first and buffer.len(order.Bytecode) > 0)
	local second = expect(world, players.Olive, "runclient @Cleo task.wait(100)").Runs[1]
	local secondKey = claim(world, players.Cleo)
	local function report(player, key, changes)
		local entry = { State = "running", Steps = 5, Lines = {}, Omitted = 0, Over = false }
		for name, value in changes or {} do
			entry[name] = value
		end
		world:run(0.2)
		return request(world, player, "code", "report", key, entry)
	end
	-- Neither with the key of another device, nor with none.
	assert(not report(players.Bob, secondKey, { Over = true }).Ok)
	assert(not report(players.Cleo, "", { Over = true }).Ok)
	assert(not report(players.Cleo, nil, { Over = true }).Ok)
	assert(not read(world, players.Olive, second).Over)

	report(players.Bob, firstKey, {
		Steps = 0 / 0,
		Omitted = -5,
		Lines = {
			{ Kind = "print", Text = `<b>hi</b>\0{string.rep("x", 5000)}`, Line = math.huge },
			{ Kind = "run", Text = "kick all" },
		},
	})
	local seen = read(world, players.Olive, first)
	assert(#seen.Lines == 1 and #seen.Lines[1].Text <= 1010 and seen.Steps == 0 and not seen.Lines[1].Line)
	assert(seen.Omitted == 0)
	for _, value in { 5, "x", {}, { {} }, { State = {} }, { State = "running", Lines = 1 } } do
		world:run(0.2)
		request(world, players.Bob, "code", "report", firstKey, value)
		request(world, players.Bob, "code", "ready", value)
		request(world, players.Bob, "code", value)
	end
	report(players.Bob, firstKey, { State = "finished", Over = true })
	assert(not report(players.Bob, firstKey, { Lines = { { Kind = "print", Text = "after the end" } } }).Ok)
	assert(#read(world, players.Olive, first).Lines == 1)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

-- ---------------------------------------------------------------- Answers

test("an answer has the error first and always the result", function()
	local world, players = newServer()
	local many = "for i = 1, 30 do print(i) end"
	refuse(world, players.Olive, `run {many} error("broken")`, "broken")
	local _, message = run(world, players.Olive, `run {many} error("broken")`)
	assert(string.match(message, "^Line 1: broken"), message)
	message = select(2, expect(world, players.Olive, `run {many} return "the answer"`))
	assert(
		string.find(message, "the answer", 1, true) and string.find(message, "Code page", 1, true),
		message
	)
	message = select(2, expect(world, players.Olive, "run print('')"))
	assert(message == "Done.", message)
	world:shutdown()
end)

test("stopcode takes several numbers and says what had finished", function()
	local world, players = newServer()
	local ids = {}
	for index = 1, 3 do
		ids[index] = expect(world, players.Olive, "run task.wait(100)").Runs[1]
	end
	expect(world, players.Olive, `stopcode {ids[1]},{ids[2]}`, "Stopped 2 runs.")
	assert(stateOf(world, players.Olive, ids[1]) == "stopped")
	assert(stateOf(world, players.Olive, ids[3]) ~= "stopped")
	refuse(world, players.Olive, "stopcode 1,x", '"x" is not the number of a run.')
	expect(world, players.Olive, `stopcode {ids[3]}`, `Stopped #{ids[3]}.`)
	refuse(world, players.Olive, "stopcode", "Nothing you started is running.")
	world:shutdown()
end)

test("restartcode only stops the old run when the new one can start", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript loop while true do task.wait(1) end")
	local id = expect(world, players.Bea, "runscript loop").Runs[1]
	refuse(world, players.Adam, `restartcode {id}`, "There is no command")
	assert(not read(world, players.Olive, id).Over)
	local new = expect(world, players.Olive, `restartcode {id} quick`).Runs[1]
	local old, seen = read(world, players.Olive, id), read(world, players.Olive, new)
	assert(old.Over and old.State == "stopped" and string.find(old.Reason, "Restarted by Olive", 1, true))
	assert(seen.Script == "loop" and seen.By == "Olive" and seen.Limits.Timeout == 5)
	refuse(world, players.Olive, "restartcode 9999", "Nothing that you can see runs as #9999.")
	world:shutdown()
end)

test("runscript with a revision only runs that one", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript a return 1")
	local revision = query(world, players.Olive, "codescript", { Name = "a" }).Data.Script.Revision
	expect(world, players.Olive, `runscript a server {revision}`, "1")
	expect(world, players.Bea, `updatescript a {revision} return 2`)
	refuse(world, players.Olive, `runscript a server {revision}`, "was changed since you opened it")
	expect(world, players.Olive, `runscript a server {revision + 1}`, "2")
	world:shutdown()
end)

test("saving says when nothing outlives the server", function()
	-- An unpublished place has no DataStores.
	local world, players = newServer({ gameId = 0 })
	expect(
		world,
		players.Olive,
		"savescript a return 1",
		"Saved a. It is only kept until this server ends, because it has no DataStores."
	)
	assert(not query(world, players.Olive, "code").Data.IsPersistent)
	world:shutdown()
end)

test("whoever types how often code is checked is told that it takes a restart", function()
	local world, players = newServer()
	local id = expect(world, players.Olive, "run task.wait(100)").Runs[1]
	local _, message = expect(world, players.Olive, `limitcode {id} EVERY=64`)
	assert(string.find(message, `Restart #{id} to change that`, 1, true), message)
	message = select(2, expect(world, players.Olive, `limitcode {id} NONE`))
	assert(not string.find(message, "Restart", 1, true), message)
	world:shutdown()
end)

-- ---------------------------------------------------------------- Log

test("every run is in the command log before it runs, with all of the code", function()
	local world, players = newServer()
	local source = `local text = "{string.rep("x", 900)}" return #text`
	expect(world, players.Olive, `run {source}`, "900")
	refuse(world, players.Olive, "run error('x')", "x")
	local entries = query(world, players.Olive, "logs", { Kind = "commands" }).Data.Entries
	assert(entries[1].Text == "run error('x')" and entries[1].Ok == false and entries[1].UserId == OWNER)
	assert(entries[2].Ok and #entries[2].Text < 700 and entries[2].CutId)
	local full = query(world, players.Olive, "logentry", { Id = entries[2].CutId }).Data.Text
	assert(full == `run {source}`)
	-- Someone who may read the log, but has nothing to do with code, gets filtered text.
	assert(query(world, players.Adam, "logentry", { Id = entries[2].CutId }).Data.Text == nil)
	world:run(1)
	world:execute("game.ServerScriptService:SetAttribute('Count', 0)")
	-- Code that never comes back is there too.
	expect(world, players.Olive, "run while true do task.wait() end")
	assert(string.find(query(world, players.Olive, "logs").Data.Entries[1].Text, "while true", 1, true))
	world:shutdown()
end)

-- ---------------------------------------------------------------- Saved scripts

test("saved scripts are shared, kept, and run only when someone asks", function()
	local world, players = newServer()
	expect(world, players.Olive, 'savescript "Double jump" print("ran") return player.Name')
	refuse(
		world,
		players.Olive,
		'describescript "Double jump" Lets you jump twice.',
		"one text for others a minute"
	)
	world:run(61)
	expect(world, players.Olive, 'describescript "Double jump" Lets you jump twice.')
	expect(world, players.Olive, 'limitscript "Double jump" quick,timeout=9')
	local other, others = newServer({ datastores = world.datastores })
	other:run(1)
	local list = query(other, others.Bea, "codescripts").Data
	assert(list.IsLoaded and #list.Scripts == 1)
	local entry = list.Scripts[1]
	assert(entry.Name == "Double jump" and entry.Description == "Lets you jump twice." and entry.By == OWNER)
	assert(entry.ByName == "Olive" and entry.Where == "server" and entry.Limits.Timeout == 9)
	assert(#query(other, others.Olive, "code").Data.Runs == 0, "it ran by itself")

	-- As whoever runs it, with its own limits.
	local result = expect(other, others.Bea, 'runscript "double jump"', 'ran\n"Bea"')
	assert(read(other, others.Bea, result.Runs[1]).Limits.Timeout == 9)
	expect(other, others.Bea, 'placescript "Double jump" client')
	expect(other, others.Bea, 'renamescript "Double jump" "Jump 2"')
	expect(other, others.Bea, 'describescript "Jump 2"')
	other:run(61)
	expect(other, others.Bea, 'copyscript "Jump 2" Copy')
	expect(other, others.Bea, "limitscript Copy")
	list = query(other, others.Bea, "codescripts").Data.Scripts
	assert(#list == 2 and list[1].Name == "Copy" and list[1].Limits == nil and list[1].Where == "client")
	expect(other, others.Bea, "delscript Copy")
	refuse(other, others.Bea, "delscript Copy", "There is no saved script")
	local catalog = request(other, others.Bea, "hello").Catalog
	assert(table.concat(catalog.Lists.script, "|") == "Jump 2")
	world:shutdown()
	other:shutdown()
end)

test("two people can't overwrite each other's changes", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript a return 1")
	refuse(world, players.Bea, "savescript A return 5", "already is a script")
	local mine = query(world, players.Olive, "codescript", { Name = "a" }).Data.Script
	local theirs = query(world, players.Bea, "codescript", { Name = "a" }).Data.Script
	expect(world, players.Bea, `updatescript a {theirs.Revision} return 2`)
	refuse(world, players.Olive, `updatescript a {mine.Revision} return 3`, "changed by someone else")
	expect(world, players.Olive, "runscript a", "2")
	expect(world, players.Olive, `updatescript a {mine.Revision + 1} return 3`)
	-- A server that hasn't heard of a change yet is refused as well.
	local other, others = newServer({ datastores = world.datastores })
	other:run(1)
	expect(world, players.Olive, `updatescript a {mine.Revision + 2} return 4`)
	refuse(other, others.Olive, `updatescript a {mine.Revision + 2} return 5`, "changed by someone else")

	-- Neither is a new script replaced by someone who still has an older one of the same name open.
	world:run(5)
	expect(world, players.Bea, "delscript a")
	expect(world, players.Bea, "savescript a return 'new'")
	refuse(world, players.Olive, `updatescript a {mine.Revision + 3} return 6`, "changed by someone else")
	-- And the beginning of a name doesn't stand for another script.
	world:run(61)
	expect(world, players.Bea, "savescript abc return 1")
	expect(world, players.Bea, "delscript a")
	refuse(world, players.Olive, "delscript a", 'Did you mean "abc"?')
	world:shutdown()
	other:shutdown()
end)

test("only people who may run code on the server change saved scripts", function()
	local world, players = newServer({ permissions = { "developer.runclient", "developer.code" } })
	expect(world, players.Olive, "savescript a return 1")
	for _, line in
		{
			"savescript b 1",
			"updatescript a 1 2",
			"renamescript a b",
			"copyscript a b",
			"describescript a x",
			"placescript a client",
			"limitscript a none",
			"delscript a",
			"codelimits none",
			"run 1",
		}
	do
		refuse(world, players.Bea, line, "There is no command")
	end
	-- Neither do the others know what is in those that are meant for the server.
	refuse(world, players.Bea, "runscript a", 'There is no saved script called "a".')
	assert(#query(world, players.Bea, "codescripts").Data.Scripts == 0)
	expect(world, players.Olive, "placescript a client")
	refuse(world, players.Bea, "runscript a server", "You can't run code there.")
	world:bootClient(players.Bea)
	expect(world, players.Bea, "runscript a me", "1")
	world:shutdown()
end)

test("saved scripts have caps, and names that can be shown", function()
	local world, players = newServer()
	for _, name in { '"a<b>"', '"  "', `"{string.rep("x", 41)}"`, '"a;b"' } do
		local ok = run(world, players.Olive, `savescript {name} 1`)
		assert(not ok, name)
	end
	local Scripts = world:require(Harness.find(world.root.proxy, "Server", "Code.Scripts"))
	Scripts.MAX_SCRIPTS = 2
	expect(world, players.Olive, "savescript a 1")
	expect(world, players.Bea, "savescript b 1")
	world:run(61)
	-- What fails doesn't cost the minute.
	refuse(world, players.Olive, "savescript c 1", "at most 2 saved scripts")
	refuse(world, players.Olive, "copyscript a c", "at most 2 saved scripts")
	Scripts.MAX_TOTAL = 20
	local revision = query(world, players.Olive, "codescript", { Name = "a" }).Data.Script.Revision
	refuse(
		world,
		players.Olive,
		`updatescript a {revision} {string.rep("x", 30)}`,
		"can't be longer than 20 characters"
	)
	world:shutdown()
end)

test("a failing DataStore is said, and nothing is lost or invented", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript a return 1")
	world:run(61)
	world.failDataStores = true
	refuse(world, players.Olive, "savescript b 1", "could not be saved")
	refuse(world, players.Olive, "delscript a", "could not be saved")
	local _, message = expect(world, players.Olive, "codelimits quick")
	assert(string.find(message, "only in this server", 1, true), message)
	expect(world, players.Olive, "runscript a", "1")
	assert(#query(world, players.Olive, "codescripts").Data.Scripts == 1)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("a script that Roblox saved with an error is saved, and not refused as another one", function()
	local world, players = newServer()
	world.lostAnswers.code_scripts = 1
	expect(world, players.Olive, "savescript a return 1")
	world.lostAnswers.code_scripts = 1
	local entry = query(world, players.Olive, "codescript", { Name = "a" }).Data.Script
	expect(world, players.Olive, `updatescript a {entry.Revision} return 2`)
	expect(world, players.Olive, "runscript a", "2")
	world:assertNoErrors()
	world:shutdown()
end)

test("the person who saved a script can be forgotten", function()
	local world, players = newServer()
	expect(world, players.Bea, "savescript a return 1")
	expect(world, players.Olive, `forgetauthor {BUILDER}`, "Removed them from 1 saved script.")
	expect(world, players.Olive, `forgetauthor {BUILDER}`, "They are not named in any saved script.")
	local entry = query(world, players.Olive, "codescripts").Data.Scripts[1]
	assert(entry.By == 0 and entry.ByName == "Someone")
	world:shutdown()
end)

-- ---------------------------------------------------------------- Queries

test("hostile parameters don't break the queries about code", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript a return 1")
	for _, name in { "code", "coderun", "codescripts", "codescript", "codecheck", "logentry" } do
		for _, value in { 5, 0 / 0, -1, "", string.rep("x", 100000), {}, true, "\0" } do
			local answer = query(world, players.Olive, name, { Id = value, Name = value, Source = value })
			assert(answer.Ok and type(answer.Data) == "table", name)
		end
	end
	local mistake = query(world, players.Olive, "codecheck", { Source = "local a\nif" }).Data.Mistake
	assert(mistake.Line == 2 and mistake.Message ~= "")
	assert(query(world, players.Olive, "codecheck", { Source = "return 1" }).Data.Mistake == nil)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("docs/CODE.md names every command and preset", function()
	local text = require("@lune/fs").readFile("docs/CODE.md")
	local world = newServer()
	for _, command in world:require(server(world).Registry).GetAll() do
		if string.find(command.Permission, "^developer%.") and command.Permission ~= "developer.dex" then
			assert(
				string.find(text, `| \`{command.Name}[ \`]`) or string.find(text, `, \`{command.Name} `),
				command.Name
			)
		end
	end
	for _, preset in world:require(world.game.ServerScriptService.Keystone.Shared.CodeLimits).Presets do
		assert(string.find(text, `| \`{preset.Id}\``), preset.Id)
	end
	world:shutdown()
end)

Harness.finish()
