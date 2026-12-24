--!strict
--[[
	Shows the capes of the cape command on this device.

	The server makes each cape as a folder with the tag KeystoneCape in a character. In it are the strips Cape,
	Cape2 and Cape3, each with a Motor6D called CapeJoint that hangs it on the one above, or on the torso. The
	server never moves them. How they move here, and whether a mesh is shown in their place, is up to one of
	two modules, which Stores/CapeStyle chooses:

		Smooth.luau   a mesh with bones that moves like cloth
		Simple.luau   the strips sway a little, for a fraction of the work

	Only that one knows the capes, so the other costs nothing. Both have Add(folder, turns) and Remove(folder),
	which returns the turns: the Transform of the three joints that shows the cape as it is. It therefore goes on
	from there when the style changes. Joints and bones don't replicate, so nothing here is sent.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Client = script.Parent
local CapeStyle = require(Client.Stores.CapeStyle)
local Disguise = require(Client.Parent.Shared.Disguise)
local Simple = require(script.Simple)
local Smooth = require(script.Smooth)

type Style = {
	Add: (folder: Instance, turns: { CFrame }?) -> (),
	Remove: (folder: Instance) -> { CFrame }?,
}

local TAG = Disguise.Get("KeystoneCape")
local STYLES: { [string]: Style } = { smooth = Smooth, simple = Simple }

local Capes = {}

local folders: { [Instance]: boolean } = {}
local current: Style = Smooth

local function add(folder: Instance)
	if not folders[folder] then
		folders[folder] = true
		current.Add(folder)
	end
end

local function remove(folder: Instance)
	if folders[folder] then
		folders[folder] = nil
		current.Remove(folder)
	end
end

--- Hands every cape to the style that is wanted now.
local function change()
	local wanted = STYLES[CapeStyle.Current:get()]
	if wanted == current then
		return
	end
	local before = current
	current = wanted
	for folder in folders do
		wanted.Add(folder, before.Remove(folder))
	end
end

--- Starts looking for capes. Costs next to nothing while there are none.
function Capes.Start()
	change()
	CapeStyle.Current:onChange(function()
		-- Joints take over what is written to them right after this, so no picture shows a cape in between.
		RunService.PreSimulation:Once(change)
	end)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, folder in CollectionService:GetTagged(TAG) do
		add(folder)
	end
end

return Capes
