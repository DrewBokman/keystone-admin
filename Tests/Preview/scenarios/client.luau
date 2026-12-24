-- The main surfaces of the real client, driven the way a person would.
local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local PHONE = Vector2.new(844, 390)

local function typeCommand(client: any, world: any, text: string)
	client:tapKey(Enum.KeyCode.Semicolon)
	world:run(0.6)
	client:type(assert(client:focused(), "The command bar did not take focus"), text)
	world:run(0.6)
end

local function bar(harness, capture)
	local world, client = session(harness)
	capture(client, "closed")
	client:tapKey(Enum.KeyCode.Semicolon)
	world:run(0.6)
	capture(client, "empty")
	client:type(client:focused(), "kick a")
	world:run(0.6)
	capture(client, "typing")

	world, client = session(harness)
	typeCommand(client, world, "speed me 32")
	client:tapKey(Enum.KeyCode.Return)
	world:run(1)
	capture(client, "result")
end

local function panel(harness, capture)
	local world, client = session(harness)
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	capture(client, "open")
end

return {
	{ name = "bar", run = bar },
	{ name = "phone-bar", viewport = PHONE, platform = "touch", run = bar },
	{ name = "panel", run = panel },
	{ name = "phone-panel", viewport = PHONE, platform = "touch", run = panel },
}
