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

Keystone.Shared:Clone().Parent = replicated
Keystone.Themes:Clone().Parent = replicated
Keystone.Client:Clone().Parent = replicated
-- Parented last, so clients never see it half built.
replicated.Parent = ReplicatedStorage
