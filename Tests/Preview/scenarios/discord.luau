-- Posting to Discord, on the page for the settings. Discord is played by the handler for HTTP requests.
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)

local ADDRESS = "https://discord.com/api/webhooks/123456789012345678/preview-preview-preview-preview"

--- What Discord answers in each state.
local ANSWERS = {
	good = {
		StatusCode = 200,
		Body = '{"type":1,"id":"123456789012345678","token":"preview-preview-preview-preview"}',
	},
	wrong = { StatusCode = 404, Body = "{}" },
	refused = { StatusCode = 403, Body = "{}" },
	limited = { StatusCode = 429, Headers = { ["Retry-After"] = "42" } },
}

local function start(harness, options, more)
	local world, client = session(harness, {
		placeId = 100,
		secrets = more.secrets,
		httpEnabled = more.httpEnabled,
		configure = function(config)
			config.Interface.Theme = options.theme or config.Interface.Theme
			if more.webhook then
				config.Discord.Webhook = more.webhook
			end
		end,
	})
	world.httpHandler = function()
		return table.clone(ANSWERS[more.answer or "good"])
	end
	local modules = world.game.ReplicatedStorage.Keystone.Client
	client:run(function()
		client:require(modules.Stores.Windows).OpenPanel({ Page = "settings" })
	end)
	world:run(4)
	client:run(function()
		client
			:require(world.game.ReplicatedStorage.Keystone.Features.Settings.Client.Stores.GameSettings)
			.Show("discord")
	end)
	world:run(2)
	return world, client
end

local function press(client, text)
	for _, object in client.player.PlayerGui:GetDescendants() do
		if
			object:IsA("TextLabel")
			and (object.Text == text or object.Text == `[ {text} ]`)
			and client:isVisible(object)
		then
			local button = object:FindFirstAncestorWhichIsA("TextButton")
			if button then
				client:click(button)
				return
			end
		end
	end
	error(`There is no button that says "{text}"`)
end

local function states(options)
	return function(harness, capture, film)
		local _, client = start(harness, options, {})
		capture(client, "missing")
		local world
		world, client = start(harness, options, { secrets = { DiscordWebhook = ADDRESS } })
		capture(client, "untried")
		press(client, "Send a test")
		if options.films then
			film(client, "testing", { seconds = 0.8, every = 0.05, crop = "Card" })
		end
		world:run(2)
		capture(client, "works")
		for _, answer in if options.isShort then { "wrong" } else { "wrong", "limited", "refused" } do
			world, client =
				start(harness, options, { secrets = { DiscordWebhook = ADDRESS }, answer = answer })
			press(client, "Send a test")
			world:run(2)
			capture(client, answer)
		end
		-- The rest of the page.
		client:scroll(Vector2.new(options.x, 300), -8)
		world:run(1)
		capture(client, "choices")
		if not options.isShort then
			world, client = start(harness, options, { webhook = ADDRESS })
			-- It warns about that, as it should.
			table.clear(world.errors)
			capture(client, "in-file")
			_, client =
				start(harness, options, { secrets = { DiscordWebhook = ADDRESS }, httpEnabled = false })
			capture(client, "off")
		end
	end
end

return {
	{ name = "discord", viewport = DESKTOP, run = states({ films = true, x = 840 }) },
	{
		name = "discord-light",
		viewport = DESKTOP,
		run = states({ theme = "Paper", isShort = true, x = 840 }),
	},
	{
		name = "discord-phone",
		viewport = PORTRAIT,
		platform = "touch",
		run = states({ isShort = true, x = 195 }),
	},
	{
		name = "discord-landscape",
		viewport = LANDSCAPE,
		platform = "touch",
		run = states({ isShort = true, x = 460 }),
	},
}
