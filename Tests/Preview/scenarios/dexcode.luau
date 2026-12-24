-- The script editor and the console's line for code in Dex, with code execution turned on.
local session = require("../session")

local SOURCE = [[
-- Counts the parts of the map
local count = 0
for _, object in workspace:GetDescendants() do
	if object:IsA("BasePart") then
		count += 1
	end
end
print(`There are {count} parts`, player.Name)
local unused = nil + 1
return count
]]

local function withText(client, text: string, where: string?): any
	for _, object in client:gui():GetDescendants() do
		local isText = object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox")
		if isText and client:isVisible(object) then
			local shown = if object:IsA("TextBox") then object.PlaceholderText else object.Text
			if shown == text and (not where or object:FindFirstAncestor(where)) then
				return object
			end
		end
	end
	return error(`nothing on the screen says "{text}"`)
end

return {
	name = "dexcode",
	run = function(Harness, capture)
		local Vector2 = Harness.types.Vector2
		local world, client, players = session(Harness, {
			guessDefaults = true,
			configure = function(config)
				config.CodeExecution.Enabled = true
			end,
		})
		local request = world:service("ReplicatedStorage"):WaitForChild("Keystone").Request
		local Filter = world:require(world:service("ServerScriptService").Keystone.Server.Filter)
		local function run(line)
			world:run(1)
			Filter.TakeBack(players.Builderman) -- Names need a minute between them
			local answer = world:invokeRemote(players.Builderman, request, "run", line)
			local result = answer.Results[#answer.Results]
			assert(result.Ok, result.Message)
		end
		run(`savescript "Count parts" {SOURCE}`)
		run("savescript Greeting print('Hello')")
		run("dex")
		world:run(3)
		local function press(text)
			client:click(withText(client, text).AbsolutePosition + Vector2.new(4, 6))
			world:run(1)
		end
		press("Dex")
		press("Script Editor")
		press("Count parts")
		world:run(1)
		capture(client, "editor")
		press("Greeting")
		press("▶ Run")
		capture(client, "confirm")
		press("Run")
		world:run(1)
		capture(client, "console")
		world:assertNoErrors({ allowWarnings = true })
	end,
}
