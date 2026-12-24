--!strict
-- Lays out a small app the way Keystone does, so the harness is tested on the same structure.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Root = script.Parent
local App = Instance.new("Folder")
App.Name = "App"
Root.Shared:Clone().Parent = App
Root.Client:Clone().Parent = App

local Push = Instance.new("RemoteEvent")
Push.Name = "Push"
Push.Parent = App
local Request = Instance.new("RemoteFunction")
Request.Name = "Request"
Request.Parent = App
local Unreliable = Instance.new("UnreliableRemoteEvent")
Unreliable.Name = "Unreliable"
Unreliable.Parent = App

App.Parent = ReplicatedStorage
require(Root.Server.Main).start(App)
