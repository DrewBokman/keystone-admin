--!strict
--[[
	Keystone. Put the folder containing this script in ServerScriptService and set up your
	staff in Config.luau.

	Only copies of Shared, Client and Themes are replicated. Config, Server and API stay here.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Keystone = script.Parent
local Main = require(Keystone.Server.Main)

if ReplicatedStorage:FindFirstChild("Keystone") then
	error("[Keystone] ReplicatedStorage already has something called Keystone. Is it installed twice?")
end

local replicated = Instance.new("Folder")
replicated.Name = "Keystone"

Main.Start(replicated)

for _, tree in { Keystone.Shared, Keystone.Themes, Keystone.Client } :: { Instance } do
	local copy = tree:Clone()
	-- Lets the client wait until all of it has arrived, see Client/Main.client.luau.
	copy:SetAttribute("Size", #copy:GetDescendants())
	copy.Parent = replicated
end

-- Add-ons are ModuleScripts in a folder called Addons. There are none unless someone puts them there.
-- Each may add to what players get. One that fails or waits doesn't keep the rest from them. See
-- docs/ARCHITECTURE.md.
for _, folder in Keystone:GetChildren() do
	for _, addon in if folder.Name == "Addons" then folder:GetChildren() else {} do
		if addon.Name == "SmartCape" then
			warn(
				"[Keystone] The add-on SmartCape is part of Keystone now and isn't started. Delete it from Addons."
			)
			continue
		end
		local hasEnded = false
		task.spawn(function()
			local ok, problem = pcall(function()
				(require :: any)(addon).Start(replicated)
			end)
			hasEnded = true
			if not ok then
				warn(`[Keystone] The add-on {addon.Name} did not start: {problem}`)
			end
		end)
		if not hasEnded then
			warn(`[Keystone] The add-on {addon.Name} waits in Start. Keystone goes on without it.`)
		end
	end
end

-- Nothing is run from anywhere else, which would otherwise look like an add-on that does nothing.
for _, place in { Keystone.Server, Keystone.Parent } :: { Instance } do
	local folder = place:FindFirstChild("Addons")
	if folder then
		local advice = `Move it into the folder {Keystone.Name}, next to Config.`
		if folder:FindFirstChild("SmartCape") then
			advice =
				`Delete SmartCape in it, which is part of Keystone now. If anything else is left: {advice}`
		end
		warn(`[Keystone] The folder Addons is in {place.Name}. {advice}`)
	end
end

-- Parented last, so clients never see it half built.
replicated.Parent = ReplicatedStorage
