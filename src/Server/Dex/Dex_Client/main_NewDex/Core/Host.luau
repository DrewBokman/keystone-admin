--!strict
--[[
	What Dex has to know of the Keystone around it: its remotes, and which windows are Keystone's.
	Not part of NewDex. Everything that depends on how Keystone names its parts is in here. Those names can differ in
	every server, so the server writes them on Dex's ScreenGui, see Network.Describe.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Keystone = {}

local dex = script:FindFirstAncestorOfClass("ScreenGui") :: any
local folder: Instance? = nil

local function getFolder(): Instance
	local found = folder or ReplicatedStorage:WaitForChild(dex:GetAttribute("Home") :: string)
	folder = found
	return found
end

--- "Request", which clients send to, or "Push", which the server sends through. Yields until it's there.
function Keystone.remote(name: string): Instance
	return getFolder():WaitForChild(dex:GetAttribute(name) :: string)
end

--- Whether a remote is Keystone's. The Remote Spy leaves those alone: listening to its own traffic would make more
--- of it, and some only exist to notice who calls them.
function Keystone.isOwnRemote(remote: Instance): boolean
	if remote:IsDescendantOf(getFolder()) then
		return true
	end
	-- Those of the anti-cheat's scripts leave their containers on this device. The server says what they are called.
	if remote.Parent == ReplicatedStorage then
		local names = dex:GetAttribute("Remotes")
		return type(names) == "string" and table.find(string.split(names, ","), remote.Name) ~= nil
	end
	-- What the server sent to this player alone also says where the folder is.
	local container = remote:FindFirstAncestorOfClass("ScreenGui")
	return container ~= nil and container:GetAttribute("Home") == getFolder().Name
end

--- Whether a ScreenGui is one of Keystone's windows
function Keystone.isWindow(gui: ScreenGui): boolean
	return gui:GetAttribute(dex:GetAttribute("Mark")) == true
end

--- Keystone's buttons in the top bar, if this player has them
function Keystone.launcher(): GuiObject?
	local player = Players.LocalPlayer
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
	for _, gui in if playerGui then playerGui:GetChildren() else {} do
		if gui:IsA("ScreenGui") and Keystone.isWindow(gui) then
			local launcher = gui:FindFirstChild("Launcher")
			if launcher and launcher:IsA("GuiObject") and launcher.Visible then
				return launcher
			end
		end
	end
	return nil
end

--- Calls a function when Keystone's buttons appear, go away, move or change size, until the scope is destroyed.
--- Dex can be there before them, and someone can become staff while they use it.
function Keystone.onLauncherChanged(scope: any, callback: () -> ())
	local player = Players.LocalPlayer
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	local function watchLauncher(launcher: Instance)
		if launcher.Name ~= "Launcher" or not launcher:IsA("GuiObject") then
			return
		end
		for _, property in { "Visible", "AbsolutePosition", "AbsoluteSize" } do
			scope:Connect(launcher:GetPropertyChangedSignal(property), callback)
		end
		callback()
	end
	local function watchGui(gui: Instance)
		if not gui:IsA("ScreenGui") or not Keystone.isWindow(gui) then
			return
		end
		scope:Connect(gui.ChildAdded, watchLauncher)
		scope:Connect(gui.ChildRemoved, function(child: Instance)
			if child.Name == "Launcher" then
				callback()
			end
		end)
		for _, child in gui:GetChildren() do
			watchLauncher(child)
		end
	end
	scope:Connect(playerGui.ChildAdded, watchGui)
	scope:Connect(playerGui.ChildRemoved, function(gui: Instance)
		if gui:IsA("ScreenGui") and Keystone.isWindow(gui) then
			callback()
		end
	end)
	for _, gui in playerGui:GetChildren() do
		watchGui(gui)
	end
end

return Keystone
