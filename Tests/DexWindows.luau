--[[
	What the specs of Dex's windows share: a client with Dex open, and finding and pressing what is on its screen.
]]

local DexServer = require("./DexServer")
local Harness = require("./Harness")
local Vector2 = Harness.types.Vector2

local newServer, join, run = DexServer.newServer, DexServer.join, DexServer.run

--- The visible label, button or empty box with a text, or nil.
local function shown(client, text)
	for _, descendant in client:gui():GetDescendants() do
		local own
		if descendant:IsA("TextBox") then
			own = descendant.PlaceholderText
		elseif descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
			own = descendant.Text
		end
		if own == text and client:isVisible(descendant) then
			return descendant
		end
	end
	return nil
end

local function press(client, text)
	local found = assert(shown(client, text), `"{text}" is not on the screen`)
	client:click(found.AbsolutePosition + Vector2.new(4, 6))
end

local function opened(role, options)
	local world = newServer(options)
	local player = join(world, role or "owner")
	local client = world:bootClient(player)
	world:run(1)
	assert(run(world, player, "dex"))
	world:run(2)
	assert(shown(client, "Explorer") and shown(client, "Properties"), "Dex didn't open")
	return world, client, player
end

--- Names of what Dex has on a client's screen.
local function parts(client)
	local names = {}
	for _, child in client:gui():GetChildren() do
		if string.find(child.Name, "^Dex_") or string.find(child.Name, "^NewDex_") then
			table.insert(names, child.Name)
		end
	end
	return names
end

local function selectInstance(world, client, name)
	client:type(assert(shown(client, "Search instances")), name)
	world:run(1)
	press(client, name)
	world:run(0.3)
end

--- Opens an app of Dex from its button.
local function openApp(world, client, name)
	press(client, "Dex")
	world:run(0.5)
	press(client, name)
	world:run(0.7)
end

return {
	shown = shown,
	press = press,
	opened = opened,
	parts = parts,
	selectInstance = selectInstance,
	openApp = openApp,
}
