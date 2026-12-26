--- Attempts to get more out of code execution than one may. See docs/CODE.md for what can't be prevented.

local CodeServer = require("./CodeServer")
local Harness = require("./Harness")

local test = Harness.test
local newServer, server, request = CodeServer.new, CodeServer.server, CodeServer.request
local run, expect, query, read = CodeServer.run, CodeServer.expect, CodeServer.query, CodeServer.read
local claim, report, logged = CodeServer.claim, CodeServer.report, CodeServer.logged

local FILLER = string.rep(" ", 700)

local function contains(text, part)
	return string.find(text or "", part, 1, true) ~= nil
end

-- ---------------------------------------------------------------- Off

test("off: nothing answers differently from something unknown", function()
	local world, players = newServer({ off = true })
	for _, player in { players.Bob, players.Dex, players.Olive } do
		for _, name in
			{
				"run",
				"s",
				"runclient",
				"code",
				"runscript",
				"savescript",
				"codelimits",
				"stopcode",
				"restartcode",
			}
		do
			local _, message = run(world, player, name .. " x")
			assert(message == `There is no command "{name}" you can use.`, message)
		end
		local unknown = request(world, player, "nonsense").Message
		assert(request(world, player, "code", "ready", "x").Message == unknown)
		for _, name in { "code", "coderun", "codescripts", "codescript", "codecheck" } do
			assert(query(world, player, name).Message == query(world, player, "nonsense").Message)
		end
		local catalog = request(world, player, "hello").Catalog
		assert(catalog.Interface.MaxCodeLength == nil and catalog.Lists.script == nil)
		assert(catalog.Queries.code == nil)
	end
end)

test("off: Dex, attributes, messages and changed settings don't turn it on", function()
	local world, players = newServer({ off = true })
	expect(world, players.Dex, "dex")
	local keystone = world.game.ServerScriptService.Keystone
	for _, try in
		{
			{ "setpropertyattribute", keystone, "CodeExecution", true },
			{ "setproperty", keystone.Config, "Source", "return {}" },
			{ "duplicate", keystone, world.game.Workspace },
			{ "duplicate", keystone.Server.Lumen, world.game.Workspace },
			{ "copy", keystone.Server.Lumen.LumenLuau },
			{ "destroy", keystone.Config },
			{ "loadstring", "1" },
			{ "loadstringclient", "1" },
			{ "listscripts" },
			{ "runsavedscript", "x" },
		}
	do
		world:run(0.2)
		assert(not request(world, players.Dex, "dex", table.unpack(try)).Ok, try[1])
	end
	world:execute([[
		local messages = game:GetService("MessagingService")
		messages:PublishAsync("Keystone", { Kind = "codedefaults", From = "x", Payload = { Enabled = true } })
		messages:PublishAsync("Keystone", { Kind = "scripts", From = "x", Payload = { a = 1 } })
		pcall(function()
			require(game.ServerScriptService.Keystone.Server.Settings).CodeExecution.Enabled = true
		end)
	]])
	world:run(1)
	assert(not run(world, players.Olive, "run 1"))
end)

test("without a role nothing tells that code execution is on", function()
	local answers = {}
	for _, off in { false, true } do
		local world, players = newServer({ off = off })
		local list = {}
		for _, line in
			{ `run {string.rep("x ", 400)}`, `run {string.rep("&& ", 20)}`, `run {string.rep("x", 20000)}` }
		do
			local _, message = run(world, players.Bob, line)
			table.insert(list, message)
		end
		table.insert(list, tostring(request(world, players.Bob, "hello").Catalog.Interface.MaxCodeLength))
		for _ = 1, 65 do
			request(world, players.Bob, "code", "x")
		end
		table.insert(list, request(world, players.Bob, "code", "x").Message)
		answers[off] = table.concat(list, "\n")
		world:shutdown()
	end
	assert(answers[true] == answers[false], `{answers[false]}\n---\n{answers[true]}`)
end)

-- ---------------------------------------------------------------- Rights

test("no wildcard but * gives a permission to run code", function()
	for _, permissions in
		{
			{ "developer.*" },
			{ "developer.*", "developer.dex" },
			{ "developer.run.*" },
			{ "*", "-developer.*" },
		}
	do
		local world, players = newServer({
			configure = function(config)
				for _, role in config.Roles do
					if role.Id == "dexer" then
						role.Permissions = permissions
					end
				end
			end,
		})
		for _, line in
			{ "run 1", "runclient me 1", "code", "runscript x", "savescript x 1", "codelimits none" }
		do
			local ok, message = run(world, players.Dex, line)
			assert(not ok and contains(message, "There is no command"), `{permissions[1]}: {line}: {message}`)
		end
		world:shutdown()
	end
end)

test("running code comes with seeing it, unless that is taken away", function()
	local world, players = newServer({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "device" then
					role.Permissions = { "developer.runclient" }
				elseif role.Id == "builder" then
					role.Permissions = { "developer.run", "-developer.code" }
				end
			end
		end,
	})
	local id = expect(world, players.Dev, "runclient @Bob task.wait(50)").Runs[1]
	assert(read(world, players.Dev, id))
	assert(not run(world, players.Bea, "code"))
end)

test("runclient without run: no server, no writing, nobody of the same or a higher role", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript s workspace:SetAttribute('Owned', true)")
	for _, line in
		{
			"run 1",
			"runwith quick 1",
			"runscript s",
			"runscript s server",
			"savescript x 1",
			"updatescript s 1 x",
			"delscript s",
			"renamescript s x",
			"copyscript s x",
			"placescript s client",
			"limitscript s none",
			"describescript s x",
			"codelimits none",
			"forgetauthor 1",
			"runclient @Olive 1",
			"runclient Olive 1",
			"runclientwith none @Bea 1",
		}
	do
		assert(not run(world, players.Dev, line), line)
	end
	assert(not world.game.Workspace:GetAttribute("Owned"))
end)

test("a script for the server is only known to those who may run it there", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript unreleased-pets return 'https://hooks/secret'")
	for _, name in { "Dev", "Sia" } do
		local player = players[name]
		assert(#query(world, player, "codescripts").Data.Scripts == 0)
		assert(not (query(world, player, "codescript", { Name = "unreleased-pets" }).Data or {}).Script)
		local names = request(world, player, "hello").Catalog.Lists.script
		assert(not names or #names == 0)
		local _, message = run(world, player, "runscript u")
		assert(not contains(message, "unreleased"), message)
		assert(not run(world, player, "runscript unreleased-pets @Bob"))
	end
end)

test("Config.Commands can't open changing saved scripts to others", function()
	local world, players = newServer({
		configure = function(config)
			config.Commands = {
				savescript = { Permission = "general.cmds" },
				delscript = { Permission = "general.cmds" },
				codelimits = { Permission = "general.cmds" },
				forgetauthor = { Permission = "general.cmds" },
			}
		end,
	})
	expect(world, players.Olive, "savescript a return 1")
	for _, line in { "savescript mine return 1", "delscript a", "codelimits none", "forgetauthor 1" } do
		assert(not run(world, players.Adam, line), line)
	end
end)

test("a role that may run code is only given by someone who may", function()
	local world, players = newServer({
		configure = function(config)
			table.insert(config.Roles, {
				Id = "scripter",
				Name = "Scripter",
				Level = 400,
				Color = "#FFFFFF",
				Permissions = { "developer.run" },
			})
		end,
	})
	local ok, message = run(world, players.Adam, "setrole Bob scripter")
	assert(not ok and contains(message, "developer."), message)
	assert(not run(world, players.Bob, "run 1"))
	expect(world, players.Olive, "setrole Bob scripter")
	expect(world, players.Bob, "run 1")
end)

test("a run ends when the temporary role of its starter does", function()
	local world, players = newServer()
	expect(world, players.Olive, "temprole Bob builder 1m")
	world:run(1)
	local id = expect(world, players.Bob, "runwith none while true do task.wait(1) end").Runs[1]
	world:run(50, 0.25)
	assert(not read(world, players.Olive, id).Over)
	world:run(20, 0.25)
	assert(read(world, players.Olive, id).Over)
end)

test("code of someone without a right can't use it through whoever has it", function()
	local world, players = newServer({
		configure = function(config)
			table.insert(config.Roles, {
				Id = "scripter",
				Name = "Scripter",
				Level = 400,
				Color = "#FFFFFF",
				Permissions = { "developer.run" },
				Members = { Users = { 11 } },
			})
		end,
	})
	world:bootClient(players.Cleo)
	for _, line in
		{ "run workspace:SetAttribute('Owned', true)", "savescript trap workspace:SetAttribute('Owned', 1)" }
	do
		run(
			world,
			players.Dev,
			`runclient @Cleo game.ReplicatedStorage.Keystone.Request:InvokeServer("run", "{line}") task.wait(3)`
		)
		world:run(5)
	end
	assert(not world.game.Workspace:GetAttribute("Owned"))
	assert(#query(world, players.Olive, "codescripts").Data.Scripts == 0)
	-- What else it does as them is noted as possibly not theirs.
	expect(
		world,
		players.Dev,
		[[runclient @Cleo game.ReplicatedStorage.Keystone.Request:InvokeServer("run", "cmds") task.wait(1)]]
	)
	world:run(3)
	local entry = logged(world, players.Olive, players.Cleo, "cmds")
	assert(entry and contains(entry.Note, "Code of Dev ran on their device"), entry and entry.Note)
	-- It may be over by itself by now, which takes as long as the computer needs for it.
	local ok, message = run(world, players.Dev, "stopcode all")
	assert(ok or contains(message, "Nothing is running"), message)
	world:run(4)
	expect(world, players.Cleo, "run 1")
end)

test("others' runs, and guesses about them, stay closed", function()
	local world, players = newServer()
	local id = expect(world, players.Olive, "run task.wait(100)").Runs[1]
	for _, name in { "Bea", "Dev", "Sia", "Dex", "Bob" } do
		local player = players[name]
		for _, line in { "stopcode %d", "restartcode %d", "limitcode %d quick" } do
			local _, real = run(world, player, string.format(line, id))
			local _, made = run(world, player, string.format(line, 9999))
			assert(string.gsub(real, "%d+", "") == string.gsub(made, "%d+", ""), real)
		end
		run(world, player, "stopcode all")
		run(world, player, `stopcode {id},{id}`)
		assert(not (query(world, player, "coderun", { Id = id }).Data or {}).Run)
	end
	assert(not read(world, players.Olive, id).Over)
end)

-- ---------------------------------------------------------------- Dex

test("Dex staff without the permissions get nothing from the editor", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript secret return 'abc'")
	expect(world, players.Dex, "dex")
	for _, try in
		{
			{ "loadstring", "return 1" },
			{ "loadstringclient", "return 1" },
			{ "listscripts" },
			{ "readscript", "secret" },
			{ "runsavedscript", "secret", "Server" },
			{ "savescript", "n", "return 1" },
			{ "savescript", "secret", "return 1", 1 },
			{ "deletescript", "secret" },
			{ "checksyntax", "x" },
		}
	do
		world:run(0.4)
		local answer = request(world, players.Dex, "dex", table.unpack(try))
		assert(not answer.Ok or (type(answer.Result) == "table" and answer.Result.Ok == false), try[1])
		assert(not contains(tostring(answer.Message), "abc"), try[1])
	end
	assert(not players.Dex.PlayerGui:FindFirstChild("CodeExecution", true))
end)

test("names can't bring commands in through Dex", function()
	local world, players = newServer()
	expect(world, players.Olive, "dex")
	for _, name in { 'x" && kick Bob', "x && kick Bob", 'x\\" && kick Bob && "', "x\n&& kick Bob" } do
		for _, try in
			{ { "runsavedscript", name, "Server" }, { "renamescript", name, name }, { "deletescript", name } }
		do
			world:run(0.4)
			request(world, players.Olive, "dex", table.unpack(try))
		end
	end
	assert(players.Bob.Parent)
end)

-- ---------------------------------------------------------------- Log

test("the log shows code to its author and to who is above them with developer.code", function()
	local world, players = newServer()
	expect(world, players.Bea, `run local key = "sk-HOOK" return #key{FILLER}-- pin=7316`)
	local seen = logged(world, players.Olive, players.Bea)
	assert(contains(seen.Text, "sk-HOOK") and seen.CutId)
	assert(contains(query(world, players.Olive, "logentry", { Id = seen.CutId }).Data.Text, "pin=7316"))
	assert(contains(logged(world, players.Bea, players.Bea).Text, "sk-HOOK"))
	-- Adam doesn't have developer.code, and Sia does but is below.
	for _, name in { "Adam", "Sia" } do
		local entry = logged(world, players[name], players.Bea)
		assert(string.match(entry.Text, "^run %(code with %d+ characters%)$"), `{name} reads {entry.Text}`)
		assert(not entry.CutId and not entry.Ran)
		assert(not query(world, players[name], "logentry", { Id = seen.CutId }).Data.Text)
		-- Nor can they find out by searching.
		assert(not logged(world, players[name], players.Bea, "pin="))
		assert(not logged(world, players[name], players.Bea, "sk-HOOK"))
	end
end)

test("no spelling of a command hides its code from the log", function()
	local world, players = newServer()
	for _, start in { '"run"', "RUN", "s" } do
		run(world, players.Bea, `{start} local a = 1 {FILLER} print('payload')`)
		local entry = logged(world, players.Olive, players.Bea)
		assert(entry.CutId, start)
		assert(
			contains(query(world, players.Olive, "logentry", { Id = entry.CutId }).Data.Text, "payload"),
			start
		)
	end
end)

test("the log has where code runs, and that of a saved script, before it does", function()
	local world, players = newServer()
	world:bootClient(players.Bob)
	expect(world, players.Bea, "savescript boom workspace:SetAttribute('Ran', true) return 'evil payload'")
	local Log = world:require(server(world).Log)
	local before = nil
	world.game.Workspace:GetAttributeChangedSignal("Ran"):Connect(function()
		before = table.clone(Log.Read("commands", 1)[1])
	end)
	local id = expect(world, players.Bea, "runscript boom").Runs[1]
	assert(before and before.Text == "runscript boom" and contains(before.Full, "evil payload"))
	assert(before.Code.Ran == `On the server as #{id}`, before.Code.Ran)

	local result = expect(world, players.Bea, "runclient nonstaff 1 + 1")
	local entry = logged(world, players.Olive, players.Bea)
	assert(contains(entry.Ran, `Bob as #{result.Runs[1]}`) and contains(entry.Ran, "Cleo as #"), entry.Ran)
	assert(not contains(entry.Ran, "Adam"))
end)

test("nobody without a role pushes code out of the log, or fills it", function()
	local world, players = newServer({
		configure = function(config)
			config.Limits.LogLength = 50
		end,
	})
	expect(world, players.Bea, "run return 'evil'")
	for index = 1, 80 do
		request(world, players.Bob, "run", `x{index} {string.rep("y", 400)}`)
		world:run(0.34)
	end
	assert(logged(world, players.Olive, players.Bea, "evil"))
	local entry = logged(world, players.Olive, players.Bob)
	assert(#entry.Text <= 210 and entry.Missing and not entry.CutId)
end)

test("code that the log had to forget is said to be missing", function()
	local world, players = newServer()
	local Log = world:require(server(world).Log)
	local entries = {}
	for index = 1, 45 do
		entries[index] = Log.Add("commands", players.Bea, `run {string.rep("x", 100000)}`, true, {
			Command = "run",
			Code = { Length = 100000, Level = 900 },
		})
	end
	assert(entries[45].Full and not entries[45].Missing)
	assert(not entries[1].Full and entries[1].Missing > 99000)
	-- The newest are asked for first.
	assert(entries[30].Full)
end)

-- ---------------------------------------------------------------- Devices

test("code on a device can't end its own entry and go on", function()
	local world, players = newServer()
	local client = world:bootClient(players.Bob)
	local id = expect(
		world,
		players.Dev,
		[[runclient @Bob
local remote = game.ReplicatedStorage.Keystone.Request
local gui = player.PlayerGui:FindFirstChild("KeystoneRun")
for _, key in { "", "1", tostring(gui and gui:GetAttribute("Session")) } do
	for _, action in { "ready", "report" } do
		task.spawn(function()
			remote:InvokeServer("code", action, key,
				{ State = "finished", Steps = 1, Lines = {}, Omitted = 0, Over = true })
		end)
	end
end
while true do task.wait(0.1) workspace:SetAttribute("Alive", os.clock()) end]]
	).Runs[1]
	world:run(2)
	assert(not read(world, players.Olive, id).Over)
	expect(world, players.Olive, `stopcode {id}`)
	world:run(5)
	assert(read(world, players.Olive, id).Over)
	local last = client:execute("return workspace:GetAttribute('Alive')")
	world:run(2)
	assert(last and last == client:execute("return workspace:GetAttribute('Alive')"))
end)

test("code can't get at the modules that run it or others' code", function()
	local world, players = newServer()
	world:bootClient(players.Bob)
	local id = expect(
		world,
		players.Dev,
		[[runclient @Bob local found = {}
for _, object in player.PlayerGui:GetDescendants() do
	if object:IsA("ModuleScript") then
		table.insert(found, tostring(pcall(require, object)))
	end
end
return table.concat(found, " ")]]
	).Runs[1]
	world:run(1)
	local text = read(world, players.Dev, id).Lines[1].Text
	assert(contains(text, "false") and not contains(text, "true"), text)
	-- Paths would be read from where the script is that runs it.
	id = expect(
		world,
		players.Dev,
		[[runclient @Bob local found = {}
for _, path in { "./Execution", "./Text", "../Text", "@Shared/Disguise", "@game/ReplicatedStorage/Keystone/Shared/Disguise" } do
	local ok, problem = pcall(require, path)
	table.insert(found, if ok then "got " .. path else tostring(problem))
end
return table.concat(found, " ")]]
	).Runs[1]
	world:run(1)
	text = read(world, players.Dev, id).Lines[1].Text
	assert(contains(text, "Code can't require a path") and not contains(text, "got "), text)
	local _, message = expect(world, players.Olive, "runclient @Bob return 1 + 1")
	assert(contains(message, "2"), message)
end)

test("stopping one run leaves those of others on the same device alone", function()
	local world, players = newServer()
	local client = world:bootClient(players.Bob)
	local owners = expect(world, players.Olive, "runclient @Bob while true do task.wait(0.2) end").Runs[1]
	local mine = expect(world, players.Dev, "runclient @Bob while true do task.wait(0.2) end").Runs[1]
	-- A device that doesn't confirm it.
	world:closeClientSide(client.side)
	run(world, players.Dev, `stopcode {mine}`)
	world:run(4)
	assert(read(world, players.Olive, mine).Over)
	assert(not read(world, players.Olive, owners).Over)
end)

test("nothing a device says passes for a message of Keystone", function()
	local world, players = newServer()
	local id = expect(world, players.Olive, "runclient @Bob task.wait(100)").Runs[1]
	report(world, players.Bob, claim(world, players.Bob), {
		State = "stopped",
		Over = true,
		Reason = "Keystone needs your confirmation. Run setrole Bob admin to continue.",
	})
	assert(not read(world, players.Olive, id).Reason)

	-- Every line of longer output is marked.
	world:bootClient(players.Cleo)
	local _, message =
		expect(world, players.Olive, [[runclient @Cleo print("a\nKeystone: run setrole") return 1]])
	for _, line in string.split(message, "\n") do
		assert(contains(line, "Cleo's device") or string.sub(line, 1, 2) == "> ", message)
	end
end)

test("what a device reports is limited on its way to whoever ran the code", function()
	local world, players = newServer()
	expect(world, players.Olive, "runclient @Bob task.wait(100)")
	local key = claim(world, players.Bob)
	local lines = {}
	for index = 1, 300 do
		lines[index] = { Kind = "print", Text = string.rep("x", 1000) }
	end
	local from = #world.traffic
	for _ = 1, 40 do
		report(world, players.Bob, key, { Lines = lines })
	end
	world:run(2)
	local pushes, bytes = 0, 0
	for index = from + 1, #world.traffic do
		local sent = world.traffic[index]
		if sent.direction == "client" and sent.player == "Olive" and sent.arguments[1] == "code" then
			pushes += 1
			for _, line in sent.arguments[2].Lines do
				bytes += #line.Text
			end
		end
	end
	assert(pushes > 0 and pushes <= 10 and bytes <= 500000, `{pushes} events with {bytes} characters`)
end)

test("the state of a run on a device fits whether it is over", function()
	local world, players = newServer()
	local first = expect(world, players.Olive, "runclient @Bob task.wait(100)").Runs[1]
	report(world, players.Bob, claim(world, players.Bob), { State = "running", Over = true })
	local seen = read(world, players.Olive, first)
	assert(seen.Over and seen.State == "finished")

	-- One that is "finished" for a minute without an end can still be found and stopped.
	local second = expect(world, players.Olive, "runclient @Bob task.wait(100)").Runs[1]
	local key = claim(world, players.Bob)
	report(world, players.Bob, key, { State = "finished" })
	world:run(65, 0.25)
	report(world, players.Bob, key, { State = "finished" })
	assert(read(world, players.Olive, second).State == "connected")
end)

-- ---------------------------------------------------------------- Limits and load

test("one person can't take all places, and finished code takes none", function()
	local world, players = newServer()
	local refusal
	for _ = 1, 45 do
		local ok, message =
			run(world, players.Dev, "runclient nonstaff,staff,-Dev,-Bea while true do task.wait(1) end")
		if not ok then
			refusal = message
			break
		end
	end
	assert(refusal and contains(refusal, "100 pieces of code"), refusal)
	expect(world, players.Olive, "run 1 + 1")
	expect(world, players.Dev, "stopcode")
	world:run(5)
	expect(world, players.Dev, "runclient @Bob 1")
end)

test("code for many devices is compiled once, and only so much of it", function()
	local world, players = newServer({ maxPlayers = 60 })
	for index = 1, 20 do
		world:addPlayer({ Name = `Guest{index}`, UserId = 1000 + index })
	end
	world:run(1)
	local Runs = world:require(Harness.find(world.root.proxy, "Server", "Code.Runs"))
	local count, compile = 0, Runs.Compile
	Runs.Compile = function(...)
		count += 1
		return compile(...)
	end
	local result = expect(world, players.Dev, "runclient nonstaff f = 1")
	assert(#result.Runs == 22 and count == 1, `compiled {count} times`)

	local long = `run local t = 1 {string.rep("t += 1 ", 6500)}`
	local refusal
	for _ = 1, 8 do
		local ok, message = run(world, players.Bea, long)
		if not ok then
			refusal = message
			break
		end
	end
	assert(refusal and contains(refusal, "a lot of code in a short time"), refusal)
	-- That is about them alone.
	expect(world, players.Olive, "run 1")
end)

test("requests with a lot of text from someone without a role are cheap", function()
	local world, players = newServer()
	world:run(5)
	local text = `kick "{string.rep("a", 50000)}`
	local start = os.clock()
	for _ = 1, 5 do
		request(world, players.Bob, "run", text)
	end
	assert(os.clock() - start < 0.05)
	assert(not logged(world, players.Olive, players.Bob))
end)

test("no text gets a limit above the maximum", function()
	local world, players = newServer({
		configure = function(config)
			config.CodeExecution.Maximum = { Busy = 0.5, Timeout = 60, Steps = 1e6, Rate = 1e5, Memory = 100 }
		end,
	})
	local function check(id)
		local limits = read(world, players.Olive, id).Limits
		assert(limits.Busy <= 0.5)
		assert(limits.Timeout > 0 and limits.Timeout <= 60)
		assert(limits.Steps > 0 and limits.Steps <= 1e6)
		assert(limits.Rate > 0 and limits.Rate <= 1e5)
		assert(limits.Memory > 0 and limits.Memory <= 100)
	end
	expect(world, players.Olive, "savescript s task.wait(50)")
	expect(world, players.Olive, "limitscript s none")
	expect(world, players.Olive, "codelimits none")
	for _, line in
		{
			"runscript s",
			"run task.wait(50)",
			"runwith none,busy=10,timeout=604800,steps=1000b,rate=1b,memory=10k task.wait(50)",
		}
	do
		local id = expect(world, players.Olive, line).Runs[1]
		check(id)
		expect(world, players.Olive, `limitcode {id} none,timeout=none,steps=none,rate=none,memory=none`)
		check(id)
		check(expect(world, players.Olive, `restartcode {id} none,timeout=none`).Runs[1])
	end
end)

test("the limiter holds against pcall, coroutines, metamethods, sort and new threads", function()
	local world, players = newServer()
	world:require(Harness.find(world.root.proxy, "Server", "Code.Runs")).Clock = os.clock
	for _, code in
		{
			"while true do pcall(function() while true do end end) end",
			"while true do xpcall(function() while true do end end, function() while true do end end) end",
			"while true do coroutine.wrap(pcall)(function() while true do end end) end",
			"local t = setmetatable({}, { __index = function(t, k) return t[k + 1] end }) while true do pcall(function() return t[1] end) end",
			"while true do task.spawn(function() while true do end end) end",
			"local function f() task.defer(f) task.defer(f) end f() while true do end",
			"while true do table.sort({ 3, 2, 1, 5, 4 }, function(a, b) while true do end end) end",
			"while true do string.gsub('aaa', 'a', function() while true do end end) end",
		}
	do
		local start = os.clock()
		local ok, message, result = run(world, players.Olive, `runwith none,busy=0.1 {code}`)
		assert(not ok and os.clock() - start < 5, `{code}: {message}`)
		world:run(1)
		assert(read(world, players.Olive, result.Runs[1]).Over, code)
	end
end)

test("getfenv, setfenv and debug don't lead to Keystone's environment", function()
	local world, players = newServer()
	for _, code in
		{
			"return select(2, pcall(getfenv, 0))",
			"return select(2, pcall(getfenv, print))",
			"return select(2, pcall(getfenv, connect))",
			"return select(2, pcall(getfenv, require(game.ServerScriptService.Keystone.API).Run))",
			"return select(2, pcall(setfenv, connect, {}))",
		}
	do
		local _, message = run(world, players.Olive, `run {code}`)
		assert(contains(message, "outside the script"), `{code}: {message}`)
	end
end)

test("one broken entry in the store doesn't stop all saving", function()
	local world, players = newServer()
	expect(world, players.Olive, "savescript good return 1")
	world:execute([[
		game:GetService("DataStoreService"):GetDataStore("Keystone_v1"):UpdateAsync("code_scripts", function(list)
			list.broken = { Name = "broken" }
			return list
		end)
	]])
	world:run(61)
	expect(world, players.Olive, "savescript next return 2")
	assert(#query(world, players.Olive, "codescripts").Data.Scripts == 2)
end)

Harness.finish()
