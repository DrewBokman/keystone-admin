--[[
	Dex, opened with its command: the client's view, a part's properties, the server's view, its menu and
	the console. Its icons are Roblox assets, see README.md for those.
]]
local session = require("../session")

--- The first visible label, button or empty box with this text, optionally only left of a position.
local function withText(client, text: string, left: number?): any
	for _, descendant in client:gui():GetDescendants() do
		local shown
		if descendant:IsA("TextBox") then
			shown = descendant.PlaceholderText
		elseif descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
			shown = descendant.Text
		end
		if
			shown == text
			and client:isVisible(descendant)
			and descendant.AbsolutePosition.X < (left or math.huge)
		then
			return descendant
		end
	end
	return error(`nothing on the screen says "{text}"`)
end

return {
	name = "dex",
	run = function(Harness, capture)
		local Vector2 = Harness.types.Vector2
		local world, client, players = session(Harness, { guessDefaults = true })
		local folder = world:service("ReplicatedStorage"):WaitForChild("Keystone")
		local env = world:env()
		local function position(text, left)
			return withText(client, text, left).AbsolutePosition + Vector2.new(4, 6)
		end

		local map = env.Instance.new("Model", env.workspace)
		map.Name = "Map"
		local part = env.Instance.new("Part", map)
		part.Name = "Lamp"
		part.Color = Harness.types.Color3.fromRGB(255, 176, 0)
		part:SetAttribute("Brightness", 4)
		part:AddTag("Light")

		world:invokeRemote(players.Builderman, folder.Request, "run", "dex")
		world:run(3)
		capture(client, "open")

		client:type(withText(client, "Search instances"), "Lamp")
		world:run(1)
		client:click(position("Lamp"))
		world:run(0.5)
		capture(client, "properties")

		client:click(position("Server"))
		world:run(1.5)
		capture(client, "server")

		env.print("Round 3 started")
		env.print("The lamp is lit")
		client:click(position("Dex"))
		world:run(0.5)
		capture(client, "menu")
		client:click(position("Console"))
		client:click(position("Dex"))
		world:run(0.5)
		client:click(position("Server", 900))
		world:run(0.5)
		capture(client, "console")
	end,
}
