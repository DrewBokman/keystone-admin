-- The parts of the interface on their own, and its shared windows: for judging looks and movement.
local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local PHONE = Vector2.new(390, 844)

--- Boots Keystone, blurred unless told otherwise. Returns a way to require client modules by path.
local function start(harness, theme, solid)
	local world, client, players = session(harness, {
		configure = function(config)
			config.Interface.Blur = not solid
			config.Interface.Theme = theme or "Graphite"
		end,
	})
	local function get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	return world, client, get, players
end

local LISTING = { Title = "Warnings for Grace", Rows = {} }
for index, reason in
	{
		"Spamming the chat",
		"Blocking the spawn with parts",
		"Arguing with staff after being asked to stop",
		"Using an exploit to walk through walls",
		"Spam",
		"Language",
		"Leaving during a round",
		"Selling accounts",
		"Spam",
		"Flying outside the map",
		"Harassing Bob",
		"Impersonating staff",
	}
do
	table.insert(LISTING.Rows, { Label = `{index} December, by Ada`, Detail = reason })
end

--- Every component on two floating sheets.
local function components(harness, capture, theme, shot)
	local world, client, get = start(harness, theme)
	client:run(function()
		local New, Scope, State = get("Core/New"), get("Core/Scope"), get("Core/State")
		local Theme, Shape = get("Theme"), get("Components/Shape")
		local env = client:env()
		local Color3, UDim2 = env.Color3, env.UDim2
		local scope = Scope.new()
		local layer = client:gui().KeystonePanel
		local function component(name, options)
			return get(`Components/{name}`)(scope, options)
		end
		local function sheet(x, width, children)
			local surface = component("Surface", {
				Props = {
					Position = UDim2.fromOffset(x, 40),
					Size = UDim2.fromOffset(width, 560),
					Parent = layer,
				},
			})
			local column = New(scope, "Frame", { Size = UDim2.fromScale(1, 1), Parent = surface.Body }, {
				Shape.padding(scope, 5, 5),
				Shape.column(scope, 4),
			})
			for index, child in children do
				child.LayoutOrder = index
				child.Parent = column
			end
		end
		local function row(children)
			return New(
				scope,
				"Frame",
				{ Size = UDim2.fromScale(1, 0), AutomaticSize = env.Enum.AutomaticSize.Y },
				{ Shape.row(scope, 2), table.unpack(children) }
			)
		end
		local function press() end
		local textColor = Theme.color("Text")
		local tab = State.value("staff")
		sheet(60, 480, {
			component("Label", { Text = "Display 28", Size = "Display", Font = "SemiBold" }),
			component("Label", { Text = "Title 20, semibold", Size = "Title", Font = "SemiBold" }),
			component("Label", { Text = "Body 16. Kicks a player from this server." }),
			component("Label", { Text = "Small 14, secondary", Size = "Small", Color = "Secondary" }),
			component("Label", { Text = ";kick bob being rude", Font = "Mono", Color = "Accent" }),
			row({
				component("Button", { Label = "Ban", Variant = "danger", OnActivated = press }),
				component("Button", { Label = "Save", Variant = "primary", OnActivated = press }),
				component("Button", { Label = "Cancel", OnActivated = press }),
				component("Button", { Label = "Refresh", Variant = "ghost", OnActivated = press }),
			}),
			row({
				component("Button", { Label = "Add role", Icon = "Plus", OnActivated = press }),
				component(
					"Button",
					{ Label = "Save", Variant = "primary", Disabled = true, OnActivated = press }
				),
				component("IconButton", { Icon = "Close", Label = "Close", OnActivated = press }),
				component("IconButton", { Icon = "Gear", Label = "Settings", OnActivated = press }),
			}),
			component("TextField", {
				Text = State.value(""),
				Placeholder = "Search players",
				Icon = "Search",
			}).Root,
			component("Tabs", {
				Items = {
					{ Id = "all", Label = "Everyone" },
					{ Id = "staff", Label = "Staff" },
					{ Id = "banned", Label = "Banned" },
				},
				Selected = tab,
				OnSelected = function(id)
					tab:set(id)
				end,
			}),
		})
		local icons = {}
		for _, name in
			{
				"Search",
				"Check",
				"Info",
				"Warning",
				"Error",
				"Person",
				"People",
				"List",
				"Clock",
				"Ban",
				"Key",
				"Server",
				"Prompt",
				"Panel",
				"Gear",
				"Plus",
				"More",
				"ChevronLeft",
				"ChevronRight",
				"ChevronDown",
			}
		do
			table.insert(icons, component("Icon", { Name = name, Size = 16, Color = textColor }))
		end
		local people = {}
		for index, name in { "Ada", "Alan", "Grace", "Somebody Longname", "Bob", "Eve" } do
			table.insert(people, { Key = index, Label = name, UserId = index })
		end
		sheet(580, 640, {
			row(icons),
			row({
				component("Chip", { Label = "Moderator", Dot = Color3.fromHex("#6CC788") }),
				component("Chip", { Label = "Ada Lovelace", UserId = 7 }),
				component("Chip", { Label = "30 minutes" }),
			}),
			component("ChipRow", { Items = State.value(people), Max = 4 }),
			row({
				component("KeyHint", { Key = "Tab", Label = "Complete" }),
				component("KeyHint", { Key = "Enter", Label = "Run" }),
				component("Spinner", {}),
				component("Counter", { Text = State.value("1:05"), Font = "SemiBold" }),
			}),
			component("Skeleton", { Props = { Size = UDim2.new(0.7, 0, 0, 14) } }),
			component("Skeleton", { Props = { Size = UDim2.new(0.4, 0, 0, 14) } }),
			component("EmptyState", {
				Icon = "Warning",
				Title = "Couldn't load the ban list",
				Text = "The server didn't answer.",
				Action = { Label = "Try again", OnActivated = press },
				Props = { Size = UDim2.new(1, 0, 0, 180) },
			}),
			component(
				"EmptyState",
				{ Loading = true, Title = "Loading bans", Props = { Size = UDim2.new(1, 0, 0, 100) } }
			),
		})
	end)
	world:run(1)
	capture(client, shot or "all")
end

--- The windows that belong to the shell, one after another.
local function shell(harness, capture, theme, solid)
	local world, client, get = start(harness, theme, solid)
	local Toasts, Windows = get("Stores/Toasts"), get("Stores/Windows")
	local Announcements, Questions = get("Stores/Announcements"), get("Stores/Questions")
	client:run(Windows.ShowListing, LISTING)
	client:run(function()
		Toasts.Show({ Kind = "info", Text = "Ada joined as Moderator." })
		Toasts.Show({
			Kind = "warning",
			Title = "Saving is slow",
			Text = "Changes to roles may take a minute.",
		})
		Toasts.Show({ Kind = "error", Text = 'There is no player called "bobb". Did you mean Bob?' })
		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })
		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })
	end)
	world:run(1)
	capture(client, "listing")
	client:run(Windows.CloseListing)
	client:run(Announcements.Show, {
		Title = "Server restart in five minutes",
		Text = "Finish your round and spend your coins. Everything is saved, and you can join again right after.",
		From = "Ada",
		Duration = 10,
	})
	world:run(1)
	capture(client, "announcement")
	client:run(Announcements.Dismiss)
	client:run(function()
		client:env().task.spawn(Questions.Ask, {
			Title = "Run ban?",
			Text = "Bans a player from every server until the ban ends or is lifted.",
			Command = ";ban grace 7d harassing people after two warnings",
			ConfirmLabel = "Run ban",
			Danger = true,
		})
	end)
	world:run(1.5)
	capture(client, "confirm")
end

--- How things move, as film strips.
local function motion(harness, _, film)
	local world, client, get = start(harness)
	local Toasts, Windows = get("Stores/Toasts"), get("Stores/Windows")
	local Questions = get("Stores/Questions")
	local launcher = client:gui().KeystoneLauncher.Launcher

	client:tapKey(Enum.KeyCode.Semicolon)
	film(client, "bar-open", { seconds = 0.35, crop = "320,60,640,120" })
	client:type(client:focused(), "speed me 32\n")
	film(client, "bar-run", { seconds = 0.8, every = 1 / 20 })
	world:run(5)
	client:click(launcher:FindFirstChild("Panel"))
	film(client, "panel-open", { seconds = 0.4 })
	client:click(launcher:FindFirstChild("Panel"))
	film(client, "panel-close", { seconds = 0.25 })
	client:run(Windows.ShowListing, LISTING)
	film(client, "listing", { seconds = 0.6, every = 1 / 20, crop = "Listing" })
	client:run(Windows.CloseListing)
	world:run(0.5)
	client:run(function()
		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })
	end)
	world:run(0.5)
	client:run(function()
		Toasts.Show({ Kind = "error", Text = 'There is no player called "bobb". Did you mean Bob?' })
	end)
	film(client, "toasts", { seconds = 0.6, crop = "860,520,420,200" })
	client:run(function()
		client:env().task.spawn(Questions.Ask, {
			Title = "Run ban?",
			Text = "Bans a player from every server until the ban ends or is lifted.",
			Command = ";ban grace 7d",
			ConfirmLabel = "Run ban",
			Danger = true,
		})
	end)
	film(client, "confirm", { seconds = 0.6, every = 1 / 20, crop = "400,220,480,320" })
end

local function shellScenario(name, look)
	look = look or {}
	return {
		name = name,
		viewport = look.viewport,
		platform = look.platform,
		run = function(harness, capture)
			shell(harness, capture, look.theme, look.solid)
		end,
	}
end

--- Small parts that answer the player: tabs, a button, chips, a counter and an icon being drawn.
local function motionParts(harness, _, film)
	local world, client, get = start(harness)
	local New, State = get("Core/New"), get("Core/State")
	local scope, UDim2 = get("Core/Scope").new(), client:env().UDim2
	local tab, count = State.value("all"), State.value("9")
	local people =
		State.value({ { Key = 1, Label = "Ada", UserId = 1 }, { Key = 2, Label = "Grace", UserId = 2 } })
	local button
	client:run(function()
		local function component(name, options)
			return get(`Components/{name}`)(scope, options)
		end
		button = component("Button", { Label = "Kick", Variant = "primary", OnActivated = function() end })
		local parts = {
			component("Tabs", {
				Items = {
					{ Id = "all", Label = "Everyone" },
					{ Id = "staff", Label = "Staff" },
					{ Id = "banned", Label = "Banned" },
				},
				Selected = tab,
				OnSelected = function() end,
			}),
			button,
			component("ChipRow", { Items = people }),
			component("Counter", { Text = count, Size = "Title" }),
		}
		local surface = component("Surface", {
			Props = {
				Position = UDim2.fromOffset(60, 60),
				Size = UDim2.fromOffset(300, 200),
				Parent = client:gui().KeystonePanel,
			},
		})
		New(scope, "Frame", { Size = UDim2.fromScale(1, 1), Parent = surface.Body }, {
			get("Components/Shape").padding(scope, 4, 4),
			get("Components/Shape").column(scope, 3),
			table.unpack(parts),
		})
		for index, part in parts do
			part.LayoutOrder = index
		end
	end)
	world:run(1)
	local crop = "60,118,300,200"
	client:hover(button)
	world:inputPress(client.side, "Left")
	client:run(function()
		tab:set("banned")
		count:set("12")
		people:set({
			{ Key = 1, Label = "Ada", UserId = 1 },
			{ Key = 3, Label = "Alan", UserId = 3 },
			{ Key = 2, Label = "Grace", UserId = 2 },
		})
	end)
	film(client, "change", { seconds = 0.4, crop = crop })
	world:inputRelease(client.side, "Left")
	client:run(function()
		people:set({ { Key = 2, Label = "Grace", UserId = 2 } })
	end)
	film(client, "release", { seconds = 0.3, crop = crop })
end

--- The same on a phone: a sheet, its drag, and toasts from the top.
local function motionPhone(harness, _, film)
	local world, client, get = start(harness)
	local Toasts, Windows = get("Stores/Toasts"), get("Stores/Windows")
	client:run(Windows.ShowListing, LISTING)
	film(client, "sheet-open", { seconds = 0.4, columns = 7 })
	client:run(Windows.CloseListing)
	film(client, "sheet-close", { seconds = 0.3, columns = 7 })
	client:run(function()
		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })
	end)
	film(client, "toast", { seconds = 0.4, crop = "0,0,390,200" })
end

return {
	{ name = "motion", run = motion },
	{ name = "motion-parts", run = motionParts },
	{ name = "motion-phone", viewport = PHONE, platform = "touch", run = motionPhone },
	{
		name = "gallery",
		run = function(harness, capture)
			components(harness, capture)
			components(harness, capture, "Paper", "paper")
			components(harness, capture, "Terminal", "terminal")
		end,
	},
	shellScenario("shell"),
	shellScenario("shell-solid", { solid = true }),
	shellScenario("shell-paper", { theme = "Paper" }),
	shellScenario("shell-terminal", { theme = "Terminal" }),
	shellScenario("shell-phone", { viewport = PHONE, platform = "touch" }),
	shellScenario("shell-sideways", { viewport = Vector2.new(844, 390), platform = "touch" }),
	shellScenario("shell-tablet", { viewport = Vector2.new(1024, 768), platform = "touch" }),
	shellScenario("shell-large", { viewport = Vector2.new(1920, 1080), platform = "gamepad" }),
}
