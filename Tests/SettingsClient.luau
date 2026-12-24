--[[
	The page for the settings of the experience on a real client, for the specs about that. The server and its people are
	those of SettingsServer.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")

local SettingsClient = {}

function SettingsClient.expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

--- A server with its creator, or with somebody else, and their client. Returns the world, the client, a function that
--- requires modules of the client by path, the player, and the store of the page.
function SettingsClient.start(options)
	options = options or {}
	local world, player = SettingsServer.withCreator(options)
	if options.as then
		player = SettingsServer.join(world, options.as.Name, options.as.UserId)
	end
	local client = world:bootClient(player, { platform = options.platform, viewport = options.viewport })
	world:run(1)
	local function get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	return world, client, get, player, get("Stores/GameSettings")
end

function SettingsClient.panel(client)
	return client:gui().KeystonePanel
end

function SettingsClient.find(client, name)
	return SettingsClient.panel(client):FindFirstChild(name, true)
end

--- The visible label with exactly this text.
function SettingsClient.says(client, text, within)
	for _, object in (within or client.player.PlayerGui):GetDescendants() do
		if object:IsA("TextLabel") and object.Text == text and client:isVisible(object) then
			return object
		end
	end
	return nil
end

--- The visible button with this text in it.
function SettingsClient.button(client, text, within)
	for _, object in (within or client.player.PlayerGui):GetDescendants() do
		if
			object:IsA("TextButton")
			and client:isVisible(object)
			and SettingsClient.says(client, text, object)
		then
			return object
		end
	end
	return nil
end

function SettingsClient.press(world, client, text, within)
	client:click(
		SettingsClient.button(client, text, within) or error(`There is no button that says "{text}"`, 2)
	)
	world:run(1)
end

--- Opens the panel on the settings and waits until they are there.
function SettingsClient.open(world, client, get)
	client:run(function()
		get("Stores/Windows").OpenPanel({ Page = "settings" })
	end)
	world:run(5)
end

function SettingsClient.show(world, client, store, page, path)
	client:run(function()
		store.Show(page, path)
	end)
	world:run(1)
end

--- What a person sees of a setting: the row that is named after its path.
function SettingsClient.row(client, path)
	return SettingsClient.find(client, path) or error(`There is no row for {path}`, 2)
end

function SettingsClient.countDrafts(store)
	local count = 0
	for _ in store.Drafts:get() do
		count += 1
	end
	return count
end

--- Whether a text is anywhere in an object, in sight or not.
function SettingsClient.has(object, text)
	for _, child in object:GetDescendants() do
		if (child:IsA("TextLabel") or child:IsA("TextBox")) and child.Text == text then
			return true
		end
	end
	return false
end

--- Types into the field of a setting instead of what is in it.
function SettingsClient.type(world, client, path, text)
	local box = SettingsClient.row(client, path):FindFirstChildWhichIsA("TextBox", true)
	client:focus(box)
	world:run(0.1)
	client:run(function()
		box.Text = ""
	end)
	client:type(box, text)
	world:run(0.5)
end

return SettingsClient
