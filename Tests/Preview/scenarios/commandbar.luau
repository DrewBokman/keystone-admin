--[[
	The command bar in the states a person sees while using it, on the screens it has to fit, and
	films of what moves.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local PHONE, SIDEWAYS = Vector2.new(390, 844), Vector2.new(844, 390)
local TABLET, LARGE = Vector2.new(1024, 768), Vector2.new(1920, 1080)

--- Boots with the blur that Config only allows in Studio by default.
local function start(harness: any, theme: string?)
	return session(harness, {
		configure = function(config)
			config.Interface.Blur = true
			config.Interface.Theme = theme or "Graphite"
		end,
	})
end

local function press(client: any, name: string)
	client:tapKey((Enum.KeyCode :: any)[name])
end

--- Opens the bar the way it is done on the device: with a key, or the button on a touch screen.
local function open(world: any, client: any, seconds: number?)
	if client.side.platform == "touch" then
		client:click(client:gui().KeystoneLauncher:FindFirstChild("Commands", true))
	else
		press(client, "Semicolon")
	end
	world:run(seconds or 0.7)
end

local function write(world: any, client: any, text: string, seconds: number?)
	client:type(assert(client:focused(), "The command bar did not take focus"), text)
	world:run(seconds or 0.5)
end

local function clear(world: any, client: any)
	client:set(client:focused(), "Text", "")
	world:run(0.4)
end

--- The stages of writing a command, each from an empty line.
local LINES = {
	{ "command", "ki" },
	{ "people", "kick a" },
	{ "text", "kick ada being rude to new players" },
	{ "list", "speed me,ada,alan,grace,some 32" },
	{ "value", "ban ada 7d" },
	{ "wrong", "kikc ada" },
	{ "chain", "speed me 32 && jump ada" },
	{ "poll", "poll Which map? | Desert | " },
	{ "poll-next", "poll Which map? | Desert" },
}

local function states(harness, capture)
	local world, client = start(harness)
	open(world, client)
	capture(client, "empty")
	for _, line in LINES do
		clear(world, client)
		write(world, client, line[2])
		capture(client, line[1])
	end
end

local function run(client: any)
	if client.side.platform == "touch" then
		client:click(client:gui().KeystoneCommandBar:FindFirstChild("QuickKeys", true).Run)
	else
		press(client, "Return")
	end
end

local function errors(harness, capture)
	local world, client = start(harness)
	open(world, client)
	write(world, client, "kick ")
	run(client)
	world:run(0.5)
	capture(client, "missing")
	clear(world, client)
	write(world, client, "speed me 40 && kick ada spam && unban 5551234")
	run(client)
	world:run(1)
	capture(client, "answer")
	clear(world, client)
	write(world, client, "ban alan")
	run(client)
	world:run(0.6)
	capture(client, "question")
end

local function films(harness, _capture, film)
	local world, client = start(harness)
	press(client, "Semicolon")
	film(client, "opening", { seconds = 0.4, every = 1 / 30, columns = 4, crop = "CommandBar" })
	write(world, client, "speed a", 0)
	film(client, "typing", { seconds = 0.4, every = 1 / 30, columns = 4, crop = "CommandBar" })
	press(client, "Down")
	film(client, "choosing", { seconds = 0.2, every = 1 / 30, columns = 3, crop = "CommandBar" })
	press(client, "Tab")
	film(client, "accepting", { seconds = 0.4, every = 1 / 30, columns = 4, crop = "CommandBar" })
	write(world, client, "32")
	press(client, "Return")
	film(client, "running", { seconds = 0.35, every = 1 / 30, columns = 4 })
	world:run(1)
	open(world, client)
	write(world, client, "speed ada,alan", 0)
	film(client, "people", { seconds = 0.3, every = 1 / 30, columns = 4, crop = "CommandBar" })
	clear(world, client)
	write(world, client, "unban 5551234")
	press(client, "Return")
	film(client, "refused", { seconds = 0.4, every = 1 / 30, columns = 4, crop = "CommandBar" })
	press(client, "Escape")
	film(client, "closing", { seconds = 0.25, every = 1 / 30, columns = 3 })
end

--- The same with the other themes, without blur, and with a gamepad.
local function looks(harness, capture)
	for _, theme in { "Paper", "Terminal" } do
		local world, client = start(harness, theme)
		open(world, client)
		write(world, client, "kick a")
		capture(client, `{theme}-people`)
		clear(world, client)
		write(world, client, "speed me,ada 32")
		capture(client, `{theme}-ready`)
	end
	local world, client = session(harness)
	open(world, client)
	write(world, client, "tp")
	capture(client, "solid")
end

local function gamepad(harness, capture)
	local world, client = start(harness)
	client:run(client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows).OpenBar)
	world:run(0.7)
	capture(client, "open")
end

return {
	{ name = "command", run = states },
	{ name = "command-phone", viewport = PHONE, platform = "touch", run = states },
	{ name = "command-sideways", viewport = SIDEWAYS, platform = "touch", run = states },
	{ name = "command-tablet", viewport = TABLET, platform = "touch", run = states },
	{ name = "command-large", viewport = LARGE, run = states },
	{ name = "command-errors", run = errors },
	{ name = "command-errors-phone", viewport = PHONE, platform = "touch", run = errors },
	{ name = "command-looks", run = looks },
	{ name = "command-gamepad", platform = "gamepad", run = gamepad },
	{ name = "command-films", run = films },
}
