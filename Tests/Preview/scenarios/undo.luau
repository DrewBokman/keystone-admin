--[[
	Undoing: the button in the answer of a command, what the answer turns into, and the log, on a computer and on phones.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local function find(client, name, text)
	for _, object in client:gui():GetDescendants() do
		if object:IsA("GuiObject") and object.Name == name and client:isVisible(object) then
			if
				not text or ((object:IsA("TextLabel") or object:IsA("TextButton")) and object.Text == text)
			then
				return object
			end
		end
	end
	return error(`there is no visible {name}`)
end

--- Runs a line the way the command bar does, without what the bar looks like meanwhile.
local function run(world, client, line)
	local Runner = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Runner)
	client:run(function()
		client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Session)
		Runner.Run(line)
	end)
	world:run(1)
end

local function openLogs(world, client)
	local Windows = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
	client:run(function()
		Windows.OpenPanel({ Page = "logs" })
	end)
	world:run(1.5)
end

local function toast(name, options, line)
	return {
		name = name,
		viewport = options.viewport,
		platform = options.platform,
		backdrop = options.backdrop,
		run = function(harness, capture, film)
			local world, client = session(harness, {})
			run(world, client, line)
			capture(client, "ready")
			local button = find(client, "Undo")
			client:click(button)
			if not options.isStacked then
				film(client, "undoing", { seconds = 1, every = 1 / 12, columns = 4, crop = "Toast" })
			end
			world:run(1)
			capture(client, "done")
		end,
	}
end

return {
	toast("undo-toast", {}, "bring others"),
	toast(
		"undo-toast-long",
		{ isStacked = true },
		"speed others 40 && fire others && jump Ada 90 && sparkles me"
	),
	toast("undo-toast-phone", { viewport = Vector2.new(390, 844), platform = "touch" }, "bring others"),
	toast("undo-toast-sideways", { viewport = Vector2.new(844, 390), platform = "touch" }, "launch others"),
	{
		-- All of it, from the answer to the end, for a moving picture.
		name = "undo-film",
		viewport = Vector2.new(640, 360),
		run = function(harness, _, film)
			local world, client = session(harness, {})
			local Runner = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Runner)
			client:run(function()
				Runner.Run("launch others")
			end)
			film(client, "before", { seconds = 1.5, every = 1 / 12, columns = 6 })
			client:click(find(client, "Undo"))
			film(client, "after", { seconds = 2, every = 1 / 12, columns = 6 })
		end,
	},
	{
		name = "undo-log",
		run = function(harness, capture)
			local world, client = session(harness, {})
			for _, line in { "night", "speed others 40", "announce Hello!", "bring others", "launch Ada" } do
				run(world, client, line)
			end
			run(world, client, "undo")
			world:run(15)
			openLogs(world, client)
			capture(client, "list")
			client:click(find(client, "Undo"))
			world:run(1.5)
			capture(client, "after")
		end,
	},
	{
		name = "undo-log-phone",
		viewport = Vector2.new(390, 844),
		platform = "touch",
		run = function(harness, capture)
			local world, client = session(harness, {})
			for _, line in { "night", "speed others 40", "announce Hello!", "bring others", "launch Ada" } do
				run(world, client, line)
			end
			run(world, client, "undo")
			world:run(15)
			openLogs(world, client)
			capture(client, "list")
			client:click(find(client, "Undo"))
			world:run(1.5)
			capture(client, "after")
		end,
	},
}
