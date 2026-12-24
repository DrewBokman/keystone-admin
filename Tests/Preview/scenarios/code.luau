--[[
	The Code page: the editor, saved scripts, what is running, one run and the limits, on a computer, on a
	phone and in every theme.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Enum = Harness.types.Enum

local SCRIPTS = {
	{
		"Count parts",
		"Says how many parts the map has.",
		[[
-- Counts the parts of the map
local count = 0
for _, object in workspace:GetDescendants() do
	if object:IsA("BasePart") then
		count += 1
	end
end
print(`There are {count} parts`)
warn("Unanchored ones move")
return count]],
	},
	{ "Night", "Turns the clock to midnight for everyone.", "game:GetService('Lighting').ClockTime = 0" },
	{ "Round timer", "", "while true do\n\ttask.wait(1)\nend" },
	{ "Show my camera", "Prints where the camera is.", "return workspace.CurrentCamera.CFrame.Position" },
}
local BROKEN = [[
local Players = game:GetService("Players")

-- Greets everyone who joins from now on
connect(Players.PlayerAdded, function(joined)
	local name = joined.DisplayName
	for index = 1, 3 do
		print("Welcome " .. name, index
	end
end)
]]

local function find(client, name, text)
	for _, object in client:gui():GetDescendants() do
		if object:IsA("GuiObject") and client:isVisible(object) then
			local isText = object:IsA("TextLabel") or object:IsA("TextButton")
			if (not name or object.Name == name) and (not text or (isText and object.Text == text)) then
				return object
			end
		end
	end
	return error(`there is no visible {name or "object"} that says "{text or "anything"}"`)
end

local function start(Harness, options)
	options = options or {}
	options.guessDefaults = true
	options.configure = function(config)
		config.CodeExecution.Enabled = true
		config.Interface.Theme = options.theme or config.Interface.Theme
	end
	local world, client, players = session(Harness, options)
	local request = world:service("ReplicatedStorage"):WaitForChild("Keystone").Request
	local Filter = world:require(world:service("ServerScriptService").Keystone.Server.Filter)
	local function run(line)
		world:run(1)
		Filter.TakeBack(players.Builderman) -- Names need a minute between them
		local answer = world:invokeRemote(players.Builderman, request, "run", line)
		local result = answer.Results[#answer.Results]
		return result
	end
	for _, entry in if options.empty then {} else SCRIPTS do
		assert(run(`savescript "{entry[1]}" {entry[3]}`).Ok)
		if entry[2] ~= "" then
			assert(run(`describescript "{entry[1]}" {entry[2]}`).Ok)
		end
	end
	if not options.empty then
		run('placescript "Show my camera" client')
	end
	local function press(name, text)
		local object = find(client, name, text)
		if not object:IsA("GuiButton") then
			object = object:FindFirstAncestorWhichIsA("GuiButton")
		end
		client:click(object)
		world:run(1.2)
	end
	return world, client, players, run, press
end

local function open(world, client, run, line)
	run(line or "scripts")
	world:run(2)
	assert(client)
end

--- The button in the toolbar above the code, not the ones in the list.
local function toolbar(world, client, name)
	client:click(find(client, "Toolbar"):FindFirstChild(name, true))
	world:run(1)
end

local function editor(client)
	return find(client, "CodeEditor"):FindFirstChild("Code", true)
end

--- What has the most colours, in another theme.
local function theme(name)
	return {
		name = `code-{string.lower(name)}`,
		run = function(Harness, capture)
			local world, client, _, run, press = start(Harness, { theme = name })
			open(world, client, run)
			press(nil, "Count parts")
			run("runwith long while true do task.wait(1) end")
			run("run error('x')")
			run("runwith timeout=1 task.wait(9)")
			press("runs")
			toolbar(world, client, "Run")
			world:run(2)
			capture(client, "editor")
		end,
	}
end

--- Puts text in the editor at once. Typing it would have the editor indent and complete it.
local function paste(world, client, source)
	editor(client).Text = source
	world:run(2)
end

return {
	{
		name = "code",
		run = function(Harness, capture)
			local world, client, players, run, press = start(Harness)
			open(world, client, run)
			press(nil, "Count parts")
			world:run(1)
			toolbar(world, client, "Run")
			capture(client, "editor")

			press("details")
			press("Numbers")
			capture(client, "details")

			world:bootClient(players.Ada_Lovelace)
			run("runwith long while true do task.wait(0.5) print('tick', math.floor(os.clock())) end")
			run('runscript "Round timer"')
			run("runclient @Ada_Lovelace while true do task.wait(1) print(player.Name) end")
			run("run error('The lamp is missing')")
			run("runwith timeout=1 task.wait(30)")
			run("code")
			world:run(3)
			press(nil, "Ada_Lovelace's device")
			client:click(find(client, "Change"):FindFirstChildWhichIsA("TextButton"))
			world:run(1.5)
			capture(client, "run")
			local change = find(client, "Change")
			local scroller = change:FindFirstAncestorWhichIsA("ScrollingFrame")
			local top = change.AbsolutePosition.Y - scroller.AbsolutePosition.Y + scroller.CanvasPosition.Y
			scroller.CanvasPosition = Harness.types.Vector2.new(0, top - 160)
			world:run(1)
			press("long")
			capture(client, "relimit")
			press("Limits")
			capture(client, "limits")
		end,
	},
	{
		name = "code-players",
		run = function(Harness, capture)
			local world, client, players, run, press = start(Harness)
			world:bootClient(players.Ada_Lovelace)
			world:bootClient(players.GraceHopper)
			open(world, client, run)
			paste(
				world,
				client,
				'if character == nil then\n\terror("no character")\nend\nprint("Hello", player.Name)'
			)
			press("players")
			press("@Ada_Lovelace")
			press("@GraceHopper")
			toolbar(world, client, "Run")
			world:run(2)
			capture(client, "output")
		end,
	},
	{
		name = "code-command",
		run = function(Harness, capture)
			local world, client = start(Harness)
			client:tapKey(Enum.KeyCode.Semicolon)
			world:run(0.7)
			client:type(
				client:focused(),
				'run print("Players:", #game.Players:GetPlayers()) return workspace.Gravity'
			)
			world:run(0.5)
			client:tapKey(Enum.KeyCode.Return)
			world:run(1.2)
			capture(client, "answer")
		end,
	},
	theme("Paper"),
	theme("Terminal"),
	{
		name = "code-empty",
		run = function(Harness, capture)
			local world, client, _, run, press = start(Harness, { empty = true })
			open(world, client, run)
			capture(client, "saved")
			press("runs")
			capture(client, "running")
		end,
	},
	{
		name = "code-problems",
		run = function(Harness, capture)
			local world, client, _, run, press = start(Harness)
			open(world, client, run)
			paste(world, client, BROKEN)
			press("players")
			press("@Ada_Lovelace")
			toolbar(world, client, "Run")
			press("Save")
			capture(client, "broken")
		end,
	},
	{
		name = "code-phone",
		viewport = Harness.types.Vector2.new(390, 844),
		platform = "touch",
		run = function(Harness, capture)
			local world, client, _, run, press = start(Harness)
			open(world, client, run)
			world:run(4)
			capture(client, "list")
			press(nil, "Count parts")
			world:run(1)
			toolbar(world, client, "Run")
			capture(client, "editor")
			client:focus(editor(client))
			world:run(1)
			capture(client, "keyboard")
		end,
	},
	{
		name = "code-sideways",
		viewport = Harness.types.Vector2.new(844, 390),
		platform = "touch",
		run = function(Harness, capture)
			local world, client, _, run, press = start(Harness)
			open(world, client, run)
			press(nil, "Count parts")
			world:run(1)
			capture(client, "editor")
			toolbar(world, client, "Run")
			capture(client, "output")
		end,
	},
	{
		name = "code-motion",
		run = function(Harness, _, film)
			local world, client, _, run, press = start(Harness)
			open(world, client, run)
			press(nil, "Count parts")
			world:run(1)
			client:click(find(client, "Toolbar"):FindFirstChild("Run", true))
			film(client, "output", { seconds = 0.6 })
			world:run(1)
			client:click(find(client, "runs"))
			film(client, "tab", { seconds = 0.4 })
		end,
	},
}
