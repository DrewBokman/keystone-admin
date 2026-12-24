--[[
	The Automation page and what goes with it: pinned lines and keys, custom commands, scheduled events, and pins in the
	command bar, on a computer and on a phone.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local function find(client, name, text)
	for _, object in client:gui():GetDescendants() do
		if
			object:IsA("GuiObject")
			and client:isVisible(object)
			and (name ~= "Back" or object:IsA("GuiButton"))
		then
			local isText = object:IsA("TextLabel") or object:IsA("TextButton")
			if (not name or object.Name == name) and (not text or (isText and object.Text == text)) then
				return object
			end
		end
	end
	return error(`there is no visible {name or "object"} that says "{text or "anything"}"`)
end

local LINES = {
	"pin night",
	"pin kick",
	"pin heal me && speed me 30",
	"pin announce Welcome to the party!",
	"bindkey K heal me",
	"bindkey Ctrl+Shift+F fly me",
	'savecommand new 0 bossfight "Starts the boss fight" announce The boss {player} is here! && wait 4 && night && storm && speed {players} 30',
	"savecommand new 0 cleanup - clearweather && day && stopmusic",
	"savecommand new 0 welcome - heal {player} && announce Say hi to {player}!",
	'saveevent new 0 "Evening fireworks" "at 18:00 fri,sat" no fireworks && wait 30 && announce Thanks for playing!',
	'saveevent new 0 "Restart" "at 04:00" yes announce This server restarts in one minute. && wait 60 && shutdown Daily restart',
	'saveevent new 0 "Storm" "every 60" no storm && wait 120 && clearweather',
	'saveevent new 0 "Broken" "every 30" no heal %purple',
	"pauseevent storm",
}

local function start(Harness, options)
	local world, client, players = session(Harness, options)
	for _, line in LINES do
		world:run(1)
		local answer =
			world:invokeRemote(players.Builderman, world.game.ReplicatedStorage.Keystone.Request, "run", line)
		local last = answer.Results[#answer.Results]
		if not last.Ok then
			print(line, last.Message)
		end
	end
	world:run(12)
	return world, client, players
end

local function openTab(world, client, tab)
	local Windows = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
	client:run(function()
		Windows.OpenPanel({ Page = "automation", Tab = tab })
	end)
	world:run(1.5)
end

local function press(world, client, name, text)
	client:click(find(client, name, text))
	world:run(1)
end

--- To the end of what an object is in.
local function scrollDown(client, target)
	local scroller = target:FindFirstAncestorWhichIsA("ScrollingFrame")
	client:set(scroller, "CanvasPosition", Vector2.new(0, 10000))
end

local function page(name, options)
	return {
		name = name,
		viewport = options.viewport,
		backdrop = "game",
		run = function(Harness, capture)
			local world, client, players = start(Harness, options)
			openTab(world, client, "shortcuts")
			capture(client, "shortcuts")
			press(world, client, nil, if options.isPhone then "kick" else "heal me")
			capture(client, "key")
			if not options.isPhone then
				press(world, client, nil, "Pin a line")
				world:run(0.5)
				capture(client, "pin-new")
			end
			if options.isPhone then
				press(world, client, "Back")
			end
			openTab(world, client, "commands")
			capture(client, "commands")
			press(world, client, nil, "bossfight")
			capture(client, "command")
			scrollDown(client, find(client, "What it does, step by step"))
			world:run(0.5)
			capture(client, "command-end")
			if options.isPhone then
				press(world, client, "Back")
			end
			press(world, client, "New")
			capture(client, "command-new")
			local box = find(client, "Step"):FindFirstChild("Input", true)
			client:focus(box)
			client:type(box, "ann")
			world:run(0.6)
			capture(client, "command-typing")
			client:tapKey(Harness.types.Enum.KeyCode.Tab)
			world:run(0.6)
			capture(client, "command-placeholders")
			client:run(function()
				box:ReleaseFocus()
			end)
			world:run(0.5)
			openTab(world, client, "events")
			capture(client, "events")
			press(world, client, nil, "Evening fireworks")
			capture(client, "event")
			if options.isPhone then
				press(world, client, "Back")
			end
			press(world, client, nil, "Restart")
			scrollDown(client, find(client, "Right now"))
			world:run(0.5)
			capture(client, "event-asks")
			-- After enough failures it pauses.
			for _ = 1, 3 do
				world:invokeRemote(
					players.Builderman,
					world.game.ReplicatedStorage.Keystone.Request,
					"run",
					"runevent broken"
				)
			end
			if options.isPhone then
				press(world, client, "Back")
			end
			press(world, client, nil, "Broken")
			world:run(8)
			capture(client, "event-paused")
		end,
	}
end

return {
	page("automation", { viewport = Vector2.new(1280, 720) }),
	page("automation-phone", { viewport = Vector2.new(844, 390), platform = "touch", isPhone = true }),
	page("automation-upright", { viewport = Vector2.new(390, 844), platform = "touch", isPhone = true }),
	{
		name = "automation-bar",
		viewport = Vector2.new(1280, 720),
		backdrop = "game",
		run = function(Harness, capture)
			local world, client = start(Harness)
			client:tapKey(Harness.types.Enum.KeyCode.Semicolon)
			world:run(1)
			capture(client, "pins")
			client:type(client:focused(), "heal me")
			world:run(0.5)
			capture(client, "pin")
		end,
	},
	{
		name = "automation-bar-phone",
		viewport = Vector2.new(844, 390),
		backdrop = "game",
		run = function(Harness, capture)
			local world, client = start(Harness, { platform = "touch", viewport = Vector2.new(844, 390) })
			client:click(find(client, "Commands"))
			world:run(1)
			capture(client, "pins")
			client:type(client:focused(), "heal me")
			world:run(0.5)
			capture(client, "pin")
		end,
	},
}
