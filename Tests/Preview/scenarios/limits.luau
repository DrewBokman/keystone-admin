--[[
	The limits on the Code page and the menu of their fields: on a computer and on a phone, opened downwards and
	upwards, with something that can't be used, in other themes, with large text, and for someone who may only look.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local function start(harness, options)
	options = options or {}
	options.guessDefaults = true
	options.configure = function(config)
		config.CodeExecution.Enabled = true
		config.Interface.Theme = options.theme or config.Interface.Theme
		config.Interface.Blur = true
		config.CodeExecution.Maximum.Timeout = options.timeout or 0
		-- May run code on devices, but not change what new code gets.
		table.insert(config.Roles, {
			Id = "viewer",
			Name = "Viewer",
			Level = 900,
			Color = "#FFFFFF",
			Permissions = { "developer.runclient", "panel.open" },
			Members = { Users = { 7 } },
		})
	end
	local world, client, players = session(harness, options)
	local request = world:service("ReplicatedStorage"):WaitForChild("Keystone").Request
	local function run(line)
		world:run(1)
		world:invokeRemote(players.Builderman, request, "run", line)
	end
	local function part(name, where)
		for _, object in (where or client:gui().KeystonePanel):GetDescendants() do
			if object.Name == name and object:IsA("GuiObject") and client:isVisible(object) then
				return object
			end
		end
		return error(`there is no visible "{name}"`)
	end
	local function press(name, where)
		client:click(part(name, where))
		world:run(1)
	end
	run("scripts")
	world:run(3)
	return world, client, part, press, run, players
end

--- Opens the page with the limits for new code.
local function openLimits(harness, options)
	local world, client, part, press, run = start(harness, options)
	press("Limits", part("Footer"))
	return world, client, part, press, run
end

--- Scrolls the form so that a field is this far below the top of its column.
local function scrollTo(world, field, below)
	local scroller = field:FindFirstAncestorWhichIsA("ScrollingFrame")
	local top = field.AbsolutePosition.Y - scroller.AbsolutePosition.Y + scroller.CanvasPosition.Y
	scroller.CanvasPosition = Vector2.new(0, top - below)
	world:run(1)
end

local function look(name, theme)
	return {
		name = name,
		run = function(harness, capture)
			local world, client, part, press = openLimits(harness, { theme = theme })
			capture(client, "closed")
			press("Choose", part("Timeout"))
			client:tapKey(Enum.KeyCode.Down)
			world:run(1)
			capture(client, "open")
			client:tapKey(Enum.KeyCode.Escape)
			world:run(1)
			scrollTo(world, client:gui().KeystonePanel:FindFirstChild("CheckEvery", true), 440)
			press("Choose", part("CheckEvery"))
			capture(client, "upwards")
		end,
	}
end

return {
	look("limits-dark"),
	look("limits-paper", "Paper"),
	look("limits-terminal", "Terminal"),
	{
		name = "limits-typing",
		run = function(harness, capture)
			local world, client, part, press = openLimits(harness, { timeout = 1800 })
			client:type(part("Input", part("Busy")), "9")
			world:run(1)
			capture(client, "error")
			client:type(part("Input", part("Busy")), "\n")
			press("Choose", part("Timeout"))
			capture(client, "cut")
			client:tapKey(Enum.KeyCode.Escape)
			world:run(1)
			scrollTo(world, client:gui().KeystonePanel:FindFirstChild("CheckEvery", true), 200)
			capture(client, "end")
		end,
	},
	{
		name = "limits-large-text",
		run = function(harness, capture)
			local world, client, part, press = openLimits(harness)
			client:set(world:service("GuiService"), "PreferredTextSize", Enum.PreferredTextSize.Largest)
			world:run(1)
			press("Choose", part("Busy"))
			capture(client, "open")
		end,
	},
	{
		name = "limits-viewer",
		run = function(harness, capture)
			local world, _, _, _, _, players = start(harness)
			local client = world:bootClient(players.Ada_Lovelace)
			world:run(1)
			world:invokeRemote(
				players.Ada_Lovelace,
				world:service("ReplicatedStorage").Keystone.Request,
				"run",
				"scripts"
			)
			world:run(3)
			client:click(
				client:gui().KeystonePanel:FindFirstChild("Footer", true):FindFirstChild("Limits", true)
			)
			world:run(1)
			capture(client, "closed")
		end,
	},
	{
		name = "limits-run",
		run = function(harness, capture)
			local world, client, part, press, run = start(harness)
			run("runwith long while true do task.wait(0.5) print('tick') end")
			run("code")
			world:run(3)
			press("Row", part("ListPane"))
			client:click(part("Change"):FindFirstChildWhichIsA("TextButton"))
			world:run(1.5)
			scrollTo(world, part("Change"), 40)
			capture(client, "change")
		end,
	},
	{
		name = "limits-phone",
		viewport = Vector2.new(390, 844),
		platform = "touch",
		run = function(harness, capture)
			local world, client, part, press = openLimits(harness)
			world:run(4)
			capture(client, "closed")
			press("Choose", part("Timeout"))
			capture(client, "open")
			client:click(part("Title", part("Busy")).AbsolutePosition + Vector2.new(4, 4))
			world:run(1)
			client:type(part("Input", part("Steps")), "20 millon")
			world:run(1)
			capture(client, "error")
			-- A tap next to it. Return would be a key, which phones don't have.
			client:click(part("Title", part("Busy")).AbsolutePosition + Vector2.new(4, 4))
			world:run(1)
			scrollTo(world, part("Memory"), 420)
			press("Choose", part("Memory"))
			capture(client, "upwards")
		end,
	},
	{
		name = "limits-sideways",
		viewport = Vector2.new(844, 390),
		platform = "touch",
		run = function(harness, capture)
			local _, client, part, press = openLimits(harness)
			press("Choose", part("Busy"))
			capture(client, "open")
		end,
	},
	{
		name = "limits-motion",
		run = function(harness, _, film)
			local world, client, part = openLimits(harness)
			client:click(part("Choose", part("Timeout")))
			film(client, "opening", { seconds = 0.35, crop = "Panel" })
			world:run(1)
			client:tapKey(Enum.KeyCode.Escape)
			film(client, "closing", { seconds = 0.2, crop = "Panel" })
		end,
	},
}
