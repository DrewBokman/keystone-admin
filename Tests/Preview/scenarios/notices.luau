--[[
	Everything that comes up by itself, toasts, announcements, polls and the countdown, over what is in
	use at that moment on small screens. Nothing should cover a control or something else that came up.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local PORTRAIT, SIDEWAYS, TABLET = Vector2.new(390, 844), Vector2.new(844, 390), Vector2.new(1024, 768)

local TOASTS = {
	{ Kind = "success", Text = "Muted Alan for 1 hour." },
	{ Kind = "error", Text = 'There is no player called "bobb". Did you mean Bob?' },
}

local function find(client, name)
	return client:gui().KeystonePanel:FindFirstChild(name, true)
end

local function play(harness, capture, theme: string?)
	local world, client = session(harness, {
		configure = function(config)
			config.Interface.Blur = theme ~= "Terminal"
			config.Interface.Theme = theme or config.Interface.Theme
		end,
	})
	local Client = world.game.ReplicatedStorage.Keystone.Client
	local Toasts = client:require(Client.Stores.Toasts)
	local Announcements = client:require(
		world.game.ReplicatedStorage.Keystone.Features.Announcements.Client.Stores.Announcements
	)
	local Windows = client:require(Client.Stores.Windows)
	local request = world.game.ReplicatedStorage.Keystone.Request

	local function show(toasts: { any })
		client:run(function()
			for _, toast in toasts do
				Toasts.Show(toast)
			end
		end)
	end
	local function announce()
		client:run(function()
			Announcements.Show({
				Title = "Server restart",
				Text = "This server restarts in five minutes. Finish what you are doing.",
				From = "Builderman",
				Duration = 6,
			})
		end)
	end

	client:run(Windows.OpenPanel)
	world:run(1)
	for _, object in find(client, "ListPane"):GetDescendants() do
		if object:IsA("TextLabel") and object.Text == "Alan" then
			client:click(object:FindFirstAncestorWhichIsA("TextButton"))
			break
		end
	end
	world:run(1)
	show(TOASTS)
	world:run(0.8)
	capture(client, "panel-toasts")
	announce()
	world:run(1)
	capture(client, "panel-announcement")
	world:run(12)
	local Panel = client:require(Client.Stores.Panel)
	client:run(function()
		Panel.ShowPerson(nil)
		Panel.Picking:set(true)
		Panel.Picked:set({ [7] = true })
	end)
	world:run(1)
	show(TOASTS)
	world:run(0.8)
	capture(client, "picking-toasts")
	world:run(8)
	client:run(Panel.Picking.set, Panel.Picking, false)
	client:run(Windows.ClosePanel)

	client:run(Windows.OpenBar, "kick a")
	world:run(0.6)
	show(TOASTS)
	world:run(0.8)
	capture(client, "bar-toasts")
	announce()
	world:run(1)
	capture(client, "bar-announcement")
	world:run(12)
	client:run(Windows.CloseBar)
	world:run(1)

	client:run(function()
		request:InvokeServer("run", "countdown 95")
		request:InvokeServer("run", "poll Which map comes next? | Desert | Big forest | Sea")
	end)
	world:run(1)
	announce()
	show(TOASTS)
	world:run(1)
	capture(client, "everything")
end

local function states(harness, capture)
	play(harness, capture)
end

local function theme(name)
	return {
		name = `notices-{string.lower(name)}`,
		viewport = PORTRAIT,
		platform = "touch",
		run = function(harness, capture)
			play(harness, capture, name)
		end,
	}
end

return {
	{ name = "notices-phone", viewport = PORTRAIT, platform = "touch", run = states },
	{ name = "notices-sideways", viewport = SIDEWAYS, platform = "touch", run = states },
	{ name = "notices-tablet", viewport = TABLET, platform = "touch", run = states },
	theme("Paper"),
	theme("Terminal"),
}
