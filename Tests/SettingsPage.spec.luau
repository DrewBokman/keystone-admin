--[[
	The page for the settings of the experience: who sees it, that every setting is on it with a control, and what each
	says and changes. SettingsPageSaving has what becomes of the changes.
]]

local Harness = require("./Harness")
local SettingsClient = require("./SettingsClient")
local SettingsServer = require("./SettingsServer")

local Enum = Harness.types.Enum
local test = Harness.test
local expect = SettingsClient.expect
local start = SettingsClient.start
local find = SettingsClient.find
local says = SettingsClient.says
local button = SettingsClient.button
local press = SettingsClient.press
local open = SettingsClient.open
local show = SettingsClient.show
local row = SettingsClient.row
local countDrafts = SettingsClient.countDrafts
local has = SettingsClient.has

------------------------------------------------------------------------------------------------ who

test("only who may set up the experience has more than what is just for them", function()
	local world, client, get, _, store = start({ as = { Name = "Adam", UserId = 2 } })
	open(world, client, get)
	assert(says(client, "Animations"), "the page of everyone is not there")
	assert(
		not says(client, "This experience") and not says(client, "Just for you"),
		"it shows more than that"
	)
	expect(store.View:get(), nil, "what the client knows")
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	expect(countDrafts(store), 0, "changes")
	world:assertNoErrors()
end)

test("the creator has both, and what was read goes away with the right to see it", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	assert(says(client, "Just for you") and says(client, "This experience") and says(client, "Animations"))
	client:run(function()
		store.Set("Interface.Prefix", "!")
	end)
	world:run(0.5)
	client:run(function()
		local Session = get("Stores/Session")
		local catalog = table.clone(Session.Catalog:get())
		catalog.CanConfigure = nil
		Session.Catalog:set(catalog)
	end)
	world:run(1)
	assert(not says(client, "This experience") and says(client, "Animations"), "the page is still there")
	expect(store.View:get(), nil, "what the client still knows")
	expect(countDrafts(store), 0, "changes")
	world:assertNoErrors()
end)

test("an answer that doesn't come says so and can be asked for again", function()
	local world, client, get, _, store = start()
	local Net = get("Stores/Net")
	local ask = Net.Settings
	Net.Settings = function()
		return false, "The server didn't answer. Try again."
	end
	open(world, client, get)
	assert(says(client, "Couldn't load the rest"), "nothing is said")
	Net.Settings = ask
	press(world, client, "Try again")
	world:run(4)
	assert(says(client, "This experience"), "asking again did nothing")
	assert(store.View:get())
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------- every setting

test(
	"every setting has a row on the page of its group, with a control or the reason why it is locked",
	function()
		local world, client, get, _, store = start()
		open(world, client, get)
		local Controls = get("Apps/Panel/GameSettings/Controls")
		local view = store.View:get()
		local locked = 0
		for _, group in view.Outline.Groups do
			show(world, client, store, group.Id)
			for _, option in view.Outline.Options do
				if option.Group ~= group.Id or option.Rule.Kind == "positions" then
					continue
				end
				local found = row(client, option.Path)
				local control = found:FindFirstChild("Control", true)
				local texts = {}
				for _, object in found:GetDescendants() do
					if object:IsA("TextLabel") then
						table.insert(texts, object.Text)
					end
				end
				local said = table.concat(texts, "\n")
				assert(string.find(said, option.Label, 1, true), `{option.Path} has no name`)
				assert(string.find(said, option.Explain, 1, true), `{option.Path} isn't explained`)
				assert(
					string.find(said, "Config.luau", 1, true)
						or string.find(said, "Keystone's default", 1, true),
					`{option.Path} doesn't say where its value comes from`
				)
				if option.Lock then
					locked += 1
					assert(not control, `{option.Path} is locked and has a control`)
					assert(
						string.find(said, option.Lock, 1, true),
						`{option.Path} doesn't say why it is locked`
					)
				elseif not option.OnlyOff then
					assert(
						Controls.Has(option.Rule.Kind),
						`there is no control for the kind {option.Rule.Kind}`
					)
					assert(control, `{option.Path} has no control`)
				end
			end
		end
		assert(locked > 3, "nothing is locked")
		assert(says(client, "Only in Config.luau"))
		world:assertNoErrors()
	end
)

test("fields of roles and commands have a control as well", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local view = store.View:get()
	show(world, client, store, "roles/helper")
	for _, option in view.Outline.RoleFields do
		if option.Path == "Exists" then
			continue
		end
		local found = row(client, `Roles.helper.{option.Path}`)
		if option.Path ~= "Permissions" then
			assert(found:FindFirstChild("Control", true), `{option.Path} has no control`)
		end
	end
	assert(find(client, "Ticks"), "there is nothing to tick")
	show(world, client, store, "commands/kick")
	for _, field in { "Disabled", "Cooldown" } do
		assert(row(client, `Commands.kick.{field}`):FindFirstChild("Control", true), `{field} has no control`)
	end
	world:assertNoErrors()
end)

test("it says what counts and where that comes from, for each level", function()
	local world, client, get, grace, store = start()
	SettingsServer.save(world, grace, { { "Moderation.WarningDays", 180 } }, "all")
	SettingsServer.save(world, grace, { { "Moderation.WarningsBeforeKick", 5 } }, "all")
	SettingsServer.save(world, grace, { { "Moderation.WarningsBeforeKick", 7 } }, "place")
	open(world, client, get)
	show(world, client, store, "moderation")
	local days = row(client, "Moderation.WarningDays")
	assert(has(days, "Saved for all places. Config.luau: 365 days"), "the level of all places is not named")
	local count = row(client, "Moderation.WarningsBeforeKick")
	assert(has(count, "7 warnings"), "what counts is not shown")
	assert(has(count, "Saved for this place. All places: 5 warnings"), "what is below is not named")
	assert(has(days, "Put back") and has(count, "Put back"))
	assert(has(row(client, "Moderation.BanAltAccounts"), "From Config.luau"))
	world:assertNoErrors()
end)

test("what can only be turned off has a switch only while it is on", function()
	local world, client, get, _, store = start({
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	open(world, client, get)
	show(world, client, store, "code")
	assert(row(client, "CodeExecution.Enabled"):FindFirstChild("Control", true), "it can't be turned off")
	world:assertNoErrors()

	world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "code")
	assert(not row(client, "CodeExecution.Enabled"):FindFirstChild("Control", true), "it can be turned on")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------ controls

test(
	"a switch, a number, a choice and a text change what isn't saved yet, and changing back takes that away",
	function()
		local world, client, get, _, store = start()
		open(world, client, get)
		show(world, client, store, "moderation")
		local function draft(path)
			local entry = store.Drafts:get()[path]
			return if entry then entry.Value else nil
		end
		local switch = row(client, "Moderation.BanAltAccounts"):FindFirstChild("Control", true)
		client:click(switch)
		world:run(0.5)
		expect(draft("Moderation.BanAltAccounts"), false, "switch")
		assert(has(row(client, "Moderation.BanAltAccounts"), "Not saved yet. Was On."), "it isn't said")
		client:click(switch)
		world:run(0.5)
		expect(countDrafts(store), 0, "changes after switching back")

		local number = row(client, "Moderation.WarningsBeforeKick")
		client:click(number:FindFirstChild("More", true))
		world:run(0.3)
		expect(draft("Moderation.WarningsBeforeKick"), 4, "number")
		press(world, client, "Undo", number)
		expect(countDrafts(store), 0, "changes after undoing")

		show(world, client, store, "moderation", "Moderation.AppealText")
		world:run(1)
		client:type(
			row(client, "Moderation.AppealText"):FindFirstChildWhichIsA("TextBox", true),
			"Ask in our group."
		)
		world:run(0.5)
		expect(draft("Moderation.AppealText"), "Ask in our group.", "text")

		show(world, client, store, "interface")
		client:click(row(client, "Interface.Theme"):FindFirstChild("Control", true))
		world:run(0.6)
		press(world, client, "Paper")
		expect(draft("Interface.Theme"), "Paper", "choice")
		expect(get("Theme").Current:get(), "Graphite", "theme before saving")
		world:assertNoErrors()
	end
)

test("a key is taken from the keyboard, without doing what it does", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "interface", "Interface.PanelKey")
	world:run(1)
	local field = row(client, "Interface.PanelKey")
	client:click(field:FindFirstChildWhichIsA("TextButton", true))
	world:run(0.3)
	assert(says(client, "Press a key", field), "it doesn't wait for a key")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(says(client, "Interface") and not says(client, "Press a key"), "Escape did more than stop that")
	expect(countDrafts(store), 0, "changes")
	client:click(field:FindFirstChildWhichIsA("TextButton", true))
	world:run(0.3)
	client:tapKey(Enum.KeyCode.F4)
	world:run(0.5)
	assert(says(client, "Interface"), "the panel's own key closed it")
	client:click(field:FindFirstChildWhichIsA("TextButton", true))
	world:run(0.3)
	client:tapKey(Enum.KeyCode.F6)
	world:run(0.5)
	expect(store.Drafts:get()["Interface.PanelKey"].Value, "F6", "key")
	world:assertNoErrors()
end)

test("a colour can be typed, and one that isn't one can't be saved", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "roles/helper")
	SettingsClient.type(world, client, "Roles.helper.Color", "#12345")
	assert(store.Wrong:get()["Roles.helper.Color"], "it is taken for a colour")
	assert(says(client, "One can't be saved as it is"), "the bar doesn't say so")
	assert(button(client, "Show") and not button(client, "Review and save"), "it can be reviewed")
	SettingsClient.type(world, client, "Roles.helper.Color", "#123456")
	expect(store.Drafts:get()["Roles.helper.Color"].Value, "#123456", "colour")
	expect(next(store.Wrong:get()), nil, "wrong")
	world:assertNoErrors()
end)

test("people are found by name and shown with it", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "roles/admin", "Roles.admin.Members.Users")
	world:run(2)
	local field = row(client, "Roles.admin.Members.Users")
	assert(says(client, "Adam", field), "the one who is there has no name")
	SettingsClient.type(world, client, "Roles.admin.Members.Users", "Cleo")
	press(world, client, "Add", field)
	world:run(3)
	local draft = store.Drafts:get()["Roles.admin.Members.Users"]
	expect(table.concat(draft.Value, " "), "2 11", "people")
	assert(says(client, "Cleo", field), "the new one has no name")
	SettingsClient.type(world, client, "Roles.admin.Members.Users", "Nobody_like_this")
	press(world, client, "Add", field)
	world:run(3)
	expect(#store.Drafts:get()["Roles.admin.Members.Users"].Value, 2, "people")
	world:assertNoErrors()
end)

test("a sound can be given as a link, whatever its name is", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "media", "NukeSiren")
	world:run(1)
	for link, id in
		{
			["https://create.roblox.com/store/asset/9113073741/A-siren-with-a-name-that-goes-on-for-a-while"] = 9113073741,
			["https://www.roblox.com/library/?id=9113073743"] = 9113073743,
			["rbxassetid://117023139832275"] = 117023139832275,
		}
	do
		SettingsClient.type(world, client, "NukeSiren", link)
		expect(store.Drafts:get().NukeSiren.Value, id, link)
	end
	-- One that has a usual sound can be without any, and get that back.
	local path = "Sounds.Replace.Explode"
	show(world, client, store, "media", path)
	world:run(1)
	for _, step in { { "77", 77 }, { "None", 0 }, { "", nil } } do
		SettingsClient.type(world, client, path, step[1])
		local draft = store.Drafts:get()[path]
		expect(if draft then draft.Value else nil, step[2], `what "{step[1]}" means`)
	end
	world:assertNoErrors()
end)

test("a role with a name that is taken is pointed out, and sentences of a list are kept apart", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "roles")
	press(world, client, "New role")
	local box = find(client, "New"):FindFirstChildWhichIsA("TextBox", true)
	client:type(box, "helper")
	world:run(0.5)
	assert(
		says(client, "There is a role with this name already. Both would be hard to tell apart."),
		"nothing is said"
	)
	local Say = get("Apps/Panel/GameSettings/Say")
	local shown = client:run(function()
		return Say.Value(store.View:get(), "Rules", { "Be kind.", "No spam, please." })
	end)
	expect(shown, '"Be kind.", "No spam, please."', "sentences")
	world:assertNoErrors()
end)

test("checks are explained once, sorted by what they are about, and say when they only learn", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "anticheat")
	world:run(1)
	local count, labels = 0, {}
	for _, object in find(client, "DetailPane"):GetDescendants() do
		count += if object.Name == "Intro" and object:IsA("TextLabel") then 1 else 0
	end
	expect(count, 1, "explanations of the modes")
	local section = nil
	for _, option in store.View:get().Outline.Options do
		if string.find(option.Path, "^AntiCheat%.Checks%.") then
			if option.Section ~= section then
				section, labels = option.Section, {}
			end
			assert(not labels[1] or labels[1] < option.Label, `{option.Label} is not sorted`)
			labels[1] = option.Label
			assert(string.find(option.Section, "^Checks: "), option.Section)
		end
	end
	local hint = store.View:get().Snapshot.Values["AntiCheat.Checks.Speed"].Hint
	assert(
		hint and has(row(client, "AntiCheat.Checks.Speed"), hint),
		"it doesn't say that a check only learns"
	)
	world:assertNoErrors()
end)

Harness.finish()
