-- Themes: the ones that come with Keystone, mistakes in others, choosing one, and blur.
local fs = require("@lune/fs")

local Harness = require("./Harness")
local Modules = require("../scripts/modules")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local Color3, Vector2 = Types.Color3, Types.Vector2
local test = Harness.test

--- A server with one client, and a function that requires client modules by their path.
local function start(options)
	options = options or {}
	local world = options.world
		or Harness.new({
			creatorId = 1,
			configure = options.configure,
			datastores = options.datastores,
			isStudio = options.isStudio,
		})
	if not options.world then
		world:bootServer()
	end
	local client = world:bootClient(world:addPlayer({ Name = "Ada", UserId = 1 }))
	world:run(1)
	return world,
		client,
		function(path)
			return client:require(Harness.find(world.game.ReplicatedStorage.Keystone, "Client", path))
		end
end

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what}: expected {expected}, got {value}`, 2)
	end
end

--- Everything the client has warned about since the last call, as one text.
local function warnings(world)
	local lines = {}
	for _, entry in world.errors do
		table.insert(lines, tostring(entry.message or entry.text or entry))
	end
	world:clearErrors()
	return table.concat(lines, "\n")
end

local function command(client, get, text)
	local results = client:run(function()
		return get("Stores/Runner").Run(text)
	end)
	return results[1]
end

---------------------------------------------------------------------------------------------- shipped

local function over(front, transparency, back)
	return front:Lerp(back, transparency)
end

test("text can be read in every theme, on any background and with or without blur", function()
	local world, client, get = start()
	local Theme, Library = get("Theme"), get("Theme/Library")
	local names = client:run(Library.list)
	assert(#names >= 3, `only {#names} themes`)
	for _, listed in names do
		local theme = client:run(Library.load, listed.Id)
		local colors, surface = theme.Tokens.Colors, theme.Tokens.Surface
		local backgrounds = {
			Raised = colors.Raised,
			Hover = colors.Hover,
			Selected = colors.Base:Lerp(colors.Accent, surface.Selected),
		}
		for _, look in { "Solid", "Blurred" } do
			if look == "Solid" or surface.Blur then
				backgrounds[`{look} over a dark scene`] =
					over(colors.Base, surface[look], Color3.new(0, 0, 0))
				backgrounds[`{look} over a bright scene`] =
					over(colors.Base, surface[look], Color3.new(1, 1, 1))
			end
		end
		local function check(name, background, least)
			local contrast = Theme.contrast(colors[name], backgrounds[background] or colors[background])
			assert(
				contrast >= least,
				string.format("%s: %s on %s is only %.2f", listed.Id, name, background, contrast)
			)
		end
		for background in backgrounds do
			check("Text", background, 4.5)
			check("Secondary", background, 4.5)
			if background ~= "Selected" then
				for _, name in { "Accent", "Success", "Warning", "Danger" } do
					check(name, background, 3)
				end
			end
		end
		for _, name in
			{ "Accent", "SyntaxPlayer", "SyntaxSelector", "SyntaxValue", "SyntaxText", "SyntaxInvalid" }
		do
			check(name, "Raised", 4.5)
		end
		check("SyntaxGhost", "Raised", 3)
		check("OnPrimary", "Primary", 4.5)
		check("OnDanger", "Danger", 4.5)
		check("OnLauncher", "Launcher", 4.5)
	end
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- mistakes

test("mistakes in a theme are reported by name, and the rest of it is used", function()
	local world, client, get = start()
	local Library, Defaults = get("Theme/Library"), get("Theme").Defaults
	local source = client:require(world.game.ReplicatedStorage.Keystone.Themes.Paper)
	source.Tokens = {
		Colors = { Base = "#102030", Text = "white", Txt = "#FFFFFF" },
		TextSizes = { Tiny = 8, Body = 18 },
		Surface = { BlurStrength = "Huge", Blurred = "a lot" },
		Colours = {},
	}
	source.Components = { Button = "red" }
	local theme = client:run(Library.load, "Paper")
	local said = warnings(world)
	for _, part in
		{
			'Theme "Paper": Tokens.Colors.Text has to be a color',
			"Tokens.Colors.Txt is not a token",
			"Tokens.TextSizes.Tiny has to be at least 12",
			"Tokens.Surface.BlurStrength has to be Light, Medium or Heavy",
			"Tokens.Surface.Blurred has to be a number, not a string",
			"Tokens.Colours is not a group of tokens",
			"Components.Button has to be a function",
		}
	do
		assert(string.find(said, part, 1, true), `nothing said "{part}":\n{said}`)
	end
	expect(theme.Tokens.Colors.Base, Color3.fromHex("#102030"), "Base")
	expect(theme.Tokens.TextSizes.Body, 18, "Body")
	expect(theme.Tokens.Colors.Text, Defaults.Colors.Text, "Text")
	expect(theme.Tokens.TextSizes.Tiny, Defaults.TextSizes.Tiny, "Tiny")
	expect(next(theme.Components), nil, "components")
end)

test("a theme that can't be used at all gives the default one", function()
	local world, client, get = start()
	local Library = get("Theme/Library")
	expect(client:run(Library.load, "Nope").Id, "Graphite", "a theme that doesn't exist")
	assert(string.find(warnings(world), 'Theme "Nope"', 1, true), "no warning")

	client:require(world.game.ReplicatedStorage.Keystone.Themes.Paper).Extends = "Paper"
	expect(client:run(Library.load, "Paper").Id, "Paper", "a theme that extends itself")
	assert(string.find(warnings(world), "it can't extend Paper", 1, true), "no warning")
end)

test("a component that breaks is replaced by the default one and reported once", function()
	local world, client, get = start()
	local Theme, Library = get("Theme"), get("Theme/Library")
	local source = client:require(world.game.ReplicatedStorage.Keystone.Themes.Paper)
	source.Components = {
		Button = function()
			error("oh no")
		end,
		Buton = function() end,
	}
	client:run(function()
		Theme.apply(Library.load("Paper"))
	end)
	-- The interface may use the component as it is built again, so this can have the report already.
	local early = warnings(world)
	assert(string.find(early, '"Buton", which doesn\'t exist', 1, true), "no warning about the name")
	local scope = get("Core/Scope").new()
	client:run(function()
		for _ = 1, 3 do
			local button = get("Components/Button")(scope, { Label = "Save", OnActivated = function() end })
			expect(button.Name, "Button", "name")
		end
	end)
	local said = early .. warnings(world)
	local _, times = string.gsub(said, "Button failed", "")
	expect(times, 1, "times reported")
	assert(string.find(said, "oh no", 1, true), said)
end)

test("the guide has examples that work and every token and component", function()
	local guide = fs.readFile("docs/THEMES.md")
	local _, _, get = start()
	for group, values in get("Theme").Defaults do
		assert(string.find(guide, group, 1, true), `{group} is missing`)
		for name in values do
			assert(string.find(guide, `\`{name}\``, 1, true), `{group}.{name} is missing`)
		end
	end
	local listed = string.match(guide, "These can be replaced:(.-)%.%s")
	local function look(folder)
		for _, file in fs.readDir(folder) do
			if fs.isDir(`{folder}/{file}`) then
				look(`{folder}/{file}`)
				continue
			end
			local name = string.match(fs.readFile(`{folder}/{file}`), '\n[^-\n]*Theme%.component%("(%w+)"')
			assert(not name or string.find(listed, name, 1, true), `{name} is missing`)
		end
	end
	for _, folder in Modules.getFolders("Client") do
		look(`src/{folder}`)
	end

	local count = 0
	for source in string.gmatch(guide, "```lua\n(.-)```") do
		count += 1
		local exampleWorld, example, need = start()
		-- Takes the place of a theme that this client hasn't looked at yet.
		local paper = exampleWorld.game.ReplicatedStorage.Keystone.Themes.Paper
		Instances.record(paper).source = { text = source, path = `docs/THEMES.md example {count}` }
		example:run(function()
			local theme = need("Theme/Library").load("Paper")
			expect(theme.Name, string.match(source, 'Name = "(%w+)"'), "name")
			need("Theme").apply(theme)
			local scope = need("Core/Scope").new()
			local button = need("Components/Button")(scope, { Label = "Save", OnActivated = function() end })
			local underlined = button:FindFirstChild("Underline") ~= nil
			expect(underlined, theme.Name == "Underline", "whether the button is underlined")
			scope:Destroy()
		end)
		exampleWorld:run(1)
		exampleWorld:assertNoErrors()
	end
	expect(count, 2, "examples")
end)

--------------------------------------------------------------------------------------------- choosing

test("the theme command changes the look for one player and is remembered", function()
	local datastores
	do
		local world, client, get = start()
		local Theme = get("Theme")
		local base = Theme.color("Base")
		local before = base:get()
		local result = command(client, get, "theme pap")
		expect(result.Ok, true, "ok")
		expect(result.Message, "Switched to Paper.", "message")
		world:run(0.05)
		local between = base:get()
		world:run(1)
		expect(base:get(), Color3.fromHex("#F6F7F7"), "background")
		assert(between ~= before and between ~= base:get(), "the colours didn't fade")
		expect(get("Theme/Motion").activeCount(), 0, "moving springs")

		result = command(client, get, "theme neon")
		expect(result.Ok, false, "ok")
		assert(string.find(result.Message, "Graphite, Paper, Terminal", 1, true), result.Message)
		datastores = world.datastores
		world:assertNoErrors()
		world:shutdown()
	end
	local world, _, get = start({ datastores = datastores })
	expect(get("Theme").Current:get(), "Paper", "theme after joining again")
	world:assertNoErrors()
end)

test("experiences can decide the look for everyone", function()
	local world, client, get = start({
		configure = function(config)
			config.Interface.Theme = "Paper"
			config.Interface.Accent = "#FFE680"
			config.Interface.AllowThemeChoice = false
		end,
	})
	expect(command(client, get, "theme Terminal").Ok, false, "ok")
	local Theme = get("Theme")
	expect(Theme.Current:get(), "Paper", "theme")
	local accent, base = Theme.color("Accent"):get(), Theme.color("Base"):get()
	assert(Theme.contrast(accent, base) >= 3, "a pale accent can't be seen on a light theme")
	world:assertNoErrors()
end)

test("both buttons of a question can be seen and used, whatever a theme draws around them", function()
	-- In Studio a button of a theme with light that reached past its edges grew until it was as wide as the row.
	local function growing(scope, options, original)
		local button = original(scope, options)
		if not (options.Props and options.Props.Size) then
			local size = button.Size
			button.AutomaticSize = Harness.types.Enum.AutomaticSize.None
			button.Size = Harness.types.UDim2.new(1, 0, 0, size.Y.Offset)
		end
		return button
	end
	for _, name in { "Graphite", "Paper", "Terminal", "growing" } do
		for _, words in { { "Run", "Run flood" }, { "OK", "Run it for everybody in here" } } do
			local world, client, get = start({ viewport = Vector2.new(1300, 900) })
			local id = if name == "growing" then "Paper" else name
			if name == "growing" then
				client:require(world.game.ReplicatedStorage.Keystone.Themes.Paper).Components =
					{ Button = growing }
			end
			client:run(function()
				get("Theme").apply(get("Theme/Library").load(id))
			end)
			world:run(1)
			for index, word in words do
				local answer = nil
				client:env().task.spawn(function()
					answer = get("Stores/Questions").Ask({
						Title = "Run flood?",
						Text = "Water rises over the whole map.",
						ConfirmLabel = word,
						Danger = index == 1,
					})
				end)
				world:run(1)
				local row = client:gui().KeystoneConfirm:FindFirstChild("Buttons", true)
				local left, right = row.AbsolutePosition.X, row.AbsolutePosition.X + row.AbsoluteSize.X
				local buttons = {}
				for _, child in row:GetChildren() do
					if child:IsA("TextButton") then
						table.insert(buttons, child)
						local text = child:FindFirstChildWhichIsA("TextLabel", true) or child
						local what = `{name}: the button "{text.Text}"`
						local from, wide = child.AbsolutePosition.X, child.AbsoluteSize.X
						expect(
							child.AutomaticSize.Name,
							"None",
							`{what} has its width from what is in it, that`
						)
						assert(from >= left - 0.5 and from + wide <= right + 0.5, `{what} is out of its row`)
						assert(
							wide >= text.TextBounds.X + 8,
							`{what} is {wide} wide, its text {text.TextBounds.X}`
						)
						assert(wide <= 0.7 * row.AbsoluteSize.X, `{what} takes the whole row, {wide}`)
					end
				end
				expect(#buttons, 2, "buttons")
				table.sort(buttons, function(a, b)
					return a.LayoutOrder < b.LayoutOrder
				end)
				local cancel, confirm = buttons[1], buttons[2]
				assert(
					cancel.AbsolutePosition.X + cancel.AbsoluteSize.X <= confirm.AbsolutePosition.X,
					`{name}: the buttons lie over each other`
				)
				client:click(if index == 1 then cancel else confirm)
				world:run(1)
				expect(answer, index == 2, `{name}: the answer`)
			end
			world:assertNoErrors({ allowWarnings = name == "growing" })
		end
	end
end)

test("a theme with components rebuilds the interface and keeps what is open", function()
	local world, client, get = start()
	local Windows, Toasts = get("Stores/Windows"), get("Stores/Toasts")
	client:run(Windows.OpenBar, "kick ")
	client:run(Windows.OpenPanel)
	client:run(Toasts.Show, { Kind = "success", Text = "Kicked Bob.", Duration = 60 })
	world:run(1)
	local gui = client:gui()
	local count = #gui:GetDescendants()
	local bar = gui.KeystoneCommandBar.CommandBar
	client:run(function()
		get("Theme").apply(get("Theme/Library").load("Terminal"))
	end)
	world:run(1)
	assert(bar.Parent == nil, "the bar wasn't built again")
	expect(gui.KeystoneCommandBar.CommandBar.Visible, true, "bar")
	expect(client:focused().Text, "kick ", "text in the bar")
	expect(gui.KeystonePanel.Panel.Visible, true, "panel")
	local mark = gui.KeystoneToasts:FindFirstChild("Mark", true)
	expect(mark.Text, "ok", "start of a toast")
	-- Its toast has the buttons as well, and takes the answer of one for undoing.
	Toasts.OnUndo = function()
		return { Ok = false, Message = "Nobody is left." }
	end
	client:run(Toasts.Show, { Kind = "success", Text = "Brought Bob.", Undo = 1, Duration = 60 })
	world:run(1)
	client:click(gui.KeystoneToasts:FindFirstChild("Undo", true))
	world:run(1)
	local said = {}
	for _, label in gui.KeystoneToasts:GetDescendants() do
		if label:IsA("TextLabel") then
			said[label.Text] = true
		end
	end
	assert(said["error"] and said["Nobody is left."], "it doesn't say what came of it")
	expect(gui.KeystoneToasts:FindFirstChild("Undo", true).Visible, false, "button")
	client:run(Toasts.Dismiss, Toasts.List:get()[2].Id)
	world:run(1)

	client:run(function()
		get("Theme").apply(get("Theme/Library").load("Graphite"))
	end)
	world:run(1)
	expect(#gui:GetDescendants(), count, "instances after going back")
	expect(get("Theme/Motion").activeCount(), 0, "moving springs")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------- blur

--- Visible surfaces that are blurred, by the name of their window.
local function blurred(client)
	local found = {}
	for _, object in client:gui():GetDescendants() do
		if object.ClassName == "UIBlur" and object.Enabled then
			table.insert(found, object.Parent)
		end
	end
	return found
end

test("blur follows the setting, the player's settings and what is open", function()
	for setting, expected in { [true] = 1, [false] = 0 } do
		local world, client, get = start({
			configure = function(config)
				config.Interface.Blur = setting
			end,
		})
		local Windows, Surface = get("Stores/Windows"), get("Theme").Defaults.Surface
		expect(#blurred(client), 0, "blurs while closed")
		client:run(Windows.OpenPanel)
		world:run(1)
		expect(#blurred(client), expected, `blurs with {setting}`)
		local panel = client:gui().KeystonePanel.Panel
		local designed = if setting then Surface.Blurred else Surface.Solid
		assert(
			math.abs(panel.BackgroundTransparency - designed) < 0.01,
			`transparency {panel.BackgroundTransparency}`
		)
		if setting then
			client:set(world:service("GuiService"), "PreferredTransparency", 0)
			world:run(1)
			expect(#blurred(client), 0, "blurs for someone who wants none")
			expect(panel.BackgroundTransparency, 0, "transparency for them")
			client:set(world:service("GuiService"), "PreferredTransparency", 1)
			world:run(1)
			expect(#blurred(client), 1, "blurs after changing back")
		end
		client:run(Windows.ClosePanel)
		world:run(1)
		expect(#blurred(client), 0, "blurs after closing")
		world:assertNoErrors()
	end
end)

test("by default, blur is for Studio only", function()
	for _, isStudio in { true, false } do
		local _, _, get = start({ isStudio = isStudio })
		expect(get("Theme").BlurAllowed:get(), isStudio, `blur with isStudio = {isStudio}`)
		expect(get("Theme").SceneBlurAllowed:get(), true, "blur of the scene")
	end
end)

test("only so much is blurred, and toasts give theirs up first", function()
	local world, client, get = start({
		configure = function(config)
			config.Interface.Blur = true
		end,
	})
	local Blur, New, State = get("Components/Blur"), get("Core/New"), get("Core/State")
	local scope = get("Core/Scope").new()
	local made = {}
	client:run(function()
		local UDim2 = client:env().UDim2
		for index = 1, 12 do
			local frame = New(scope, "Frame", {
				Size = UDim2.fromOffset(100, 100),
				Parent = client:gui().KeystonePanel,
			})
			made[index] =
				Blur(scope, frame, { Visible = State.value(true), Rank = if index <= 6 then 2 else 0 })
		end
	end)
	world:run(0.1)
	expect(#blurred(client), 8, "blurs")
	for index = 1, 6 do
		expect(made[index]:get(), true, `important surface {index}`)
	end
	client:run(function()
		local UDim2 = client:env().UDim2
		for index = 1, 2 do
			local frame = New(scope, "Frame", {
				Size = UDim2.fromScale(1, 1),
				Parent = client:gui().KeystonePanel,
			})
			Blur(scope, frame, { Rank = 2 + index })
		end
	end)
	world:run(0.1)
	local area = 0
	for _, object in blurred(client) do
		area += object.AbsoluteSize.X * object.AbsoluteSize.Y
	end
	assert(area <= 1280 * 720 * 1.5, `{area} square pixels are blurred`)
	scope:Destroy()
	expect(#blurred(client), 0, "blurs afterwards")
	world:assertNoErrors()
end)

test("the scene behind a dialog is blurred with one effect that leaves again", function()
	local world, client, get = start()
	local function effects()
		return client:run(function()
			local count = 0
			for _, child in client:env().workspace.CurrentCamera:GetChildren() do
				count += if child:IsA("BlurEffect") and child.Enabled and child.Size > 0 then 1 else 0
			end
			return count
		end)
	end
	client:resize(Vector2.new(390, 844))
	expect(effects(), 0, "effects before")
	client:run(get("Stores/Windows").OpenPanel)
	client:env().task.spawn(get("Stores/Questions").Ask, { Title = "Sure?", Text = "Really." })
	world:run(1)
	expect(effects(), 1, "effects with a sheet and a question")
	client:run(get("Stores/Questions").Answer, false)
	client:run(get("Stores/Windows").ClosePanel)
	world:run(1)
	expect(effects(), 0, "effects afterwards")
	world:assertNoErrors()
end)

Harness.finish()
