--!strict
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Root = script.Parent.Parent
local Config = require(Root.Config)
local Counter = require(Root.Shared.Counter)

local Main = {}

function Main.start(app: Folder)
	local push = app:FindFirstChild("Push") :: RemoteEvent
	local request = app:FindFirstChild("Request") :: RemoteFunction
	local visits = DataStoreService:GetDataStore("Visits")

	request.OnServerInvoke = function(player: Player, action: unknown, argument: unknown): any
		if action == "greet" then
			return `{Config.Greeting}, {player.DisplayName}`
		elseif action == "count" and typeof(argument) == "number" then
			return Counter.add(argument)
		elseif action == "slow" then
			task.wait(0.5)
			return "done"
		elseif action == "fail" then
			error("this action always fails")
		end
		return nil
	end

	local function join(player: Player)
		local ok, count = pcall(function()
			return visits:UpdateAsync(tostring(player.UserId), function(old)
				return (old or 0) + 1
			end)
		end)
		player:SetAttribute("Visits", if ok then count else -1)
		push:FireClient(player, "welcome", { limit = Config.Limit })
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		task.spawn(join, player)
	end
end

return Main
