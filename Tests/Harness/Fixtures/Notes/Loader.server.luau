--!strict
-- A notice board: clients send notes, the server checks them and tells everyone. Exercises the harness and the
-- painter together, see Tests/Preview/scenarios/notes.luau.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local root = script.Parent
assert(root, "The loader has no parent")

local shared = Instance.new("Folder")
shared.Name = "Notes"
for _, name in { "Shared", "Client" } do
	local part = root:FindFirstChild(name)
	assert(part, `{name} is missing`)
	part:Clone().Parent = shared
end

local post = Instance.new("RemoteFunction")
post.Name = "Post"
post.Parent = shared
local posted = Instance.new("RemoteEvent")
posted.Name = "Posted"
posted.Parent = shared
shared.Parent = ReplicatedStorage

local Limits = require(root.Shared.Limits)

post.OnServerInvoke = function(player: Player, text: unknown)
	if typeof(text) ~= "string" or #text == 0 or #text > Limits.Length then
		return { Ok = false, Message = `Notes need 1 to {Limits.Length} characters.` }
	end
	posted:FireAllClients({
		From = player,
		Text = text,
		Color = Color3.fromHSV(player.UserId % 10 / 10, 0.5, 0.95),
	})
	return { Ok = true }
end

Players.PlayerAdded:Connect(function(player)
	posted:FireClient(player, { Text = "Welcome to the board, " .. player.DisplayName })
end)
