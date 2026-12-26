--!strict
--[[
	Keystone. Put the folder containing this script in ServerScriptService and set up your
	staff in Config.luau.

	Players only get copies of modules in Shared, Client and Themes, and in those folders of each feature. With
	Config.Hidden they only get what they need, see Server/Delivery. Config, Server, API and Server of each feature stay here.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

-- It would run in Workspace too, where every player gets a copy of all of this. Nothing works then, so that the owner
-- notices before anybody else is there.
if not script:IsDescendantOf(game:GetService("ServerScriptService")) then
	error(
		"[Keystone] Move the folder Keystone into ServerScriptService. Where it is now, players could read your Config, "
			.. "so it did not start."
	)
end

local Keystone = script.Parent

-- Without .config, "@Server" below would mean whatever it does in the rest of the game, or nothing. Then the errors say
-- nothing about the reason, which mostly is a sync that hasn't come to its end.
local missing = {}
for _, name in { ".config", "API", "Client", "Config", "Features", "Fragments", "Server", "Shared", "Themes" } do
	if not Keystone:FindFirstChild(name) then
		table.insert(missing, name)
	end
end
if #missing > 0 then
	local names = table.concat(missing, ", ")
	error(
		`[Keystone] The folder Keystone isn't complete, so it did not start. Missing: {names}. With Rojo, connect again and `
			.. "wait until everything has arrived. Otherwise replace the folder with a new copy, and keep your Config."
	)
end

local Delivery = require("@Server/Delivery")
local Disguise = require("@Shared/Disguise")
local Main = require("@Server/Main")

--- Says that Keystone runs here, where only the server can read it.
local RUNNING = "KeystoneIsRunning"
if ReplicatedStorage:FindFirstChild("Keystone") then
	error("[Keystone] ReplicatedStorage already has something called Keystone. Is it installed twice?")
elseif ServerStorage:GetAttribute(RUNNING) then
	error("[Keystone] Keystone already runs in this server. Is it installed twice?")
end
ServerStorage:SetAttribute(RUNNING, true)

local replicated = Instance.new("Folder")
replicated.Name = Disguise.Get("Keystone")

Main.Start(replicated)

Delivery.Fill(replicated)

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
