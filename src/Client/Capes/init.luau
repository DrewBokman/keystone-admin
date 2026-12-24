--!strict
--[[
	Shows the capes of the cape command on this device.

	The server makes each cape as a folder with the tag KeystoneCape in a character. In it are the strips Cape,
	Cape2 and Cape3, each with a Motor6D called CapeJoint that hangs it on the one above, or on the torso. The
	server never moves them. How they move here, and whether a mesh is shown in their place, is up to one of
	two modules, which Stores/CapeStyle chooses:

		Smooth.luau   a mesh with bones that moves like cloth
		Simple.luau   the strips sway a little, for a fraction of the work

	Only that one knows the capes, so the other costs nothing. How much detail either shows follows the graphics
	quality, see Detail.luau.

	Both have Add(folder, turns) and Remove(folder), which returns the turns: the Transform of the three joints that
	shows the cape as it is. It therefore goes on from there when the style changes. Joints and bones don't replicate,
	so nothing here is sent.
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

--- Capes that are handed to the other style in one frame. Making the mesh of many at once would be felt.
local AT_ONCE = 6
--- Seconds that the graphics quality has to stay the same before the style follows it, so that moving the slider past
--- the lowest doesn't change all capes there and back.
local SETTLED = 0.3

--- Every cape and the style that has it, which for a few frames is still the one before.
local folders: { [Instance]: Style } = {}
local current: Style = Smooth
local handing: RBXScriptConnection? = nil
local changes = 0

local function add(folder: Instance)
	if not folders[folder] then
		folders[folder] = current
		current.Add(folder)
	end
end

local function remove(folder: Instance)
	local style = folders[folder]
	if style then
		folders[folder] = nil
		style.Remove(folder)
	end
end

--- Hands some capes to the style that is wanted now, until it has all of them.
local function handOver()
	local left = AT_ONCE
	for folder, style in folders do
		if style ~= current then
			if left == 0 then
				return
			end
			left -= 1
			folders[folder] = current
			current.Add(folder, style.Remove(folder))
		end
	end
	if handing then
		handing:Disconnect()
		handing = nil
	end
end

--- Starts to change the style if another one is wanted.
local function change()
	local wanted = STYLES[CapeStyle.Current:get()]
	if wanted ~= current then
		current = wanted
		if next(folders) and not handing then
			-- Joints take over what is written to them right after this, so no picture shows a cape in between.
			handing = RunService.PreSimulation:Connect(handOver)
		end
	end
end

--- Starts looking for capes. Costs next to nothing while there are none.
function Capes.Start()
	change()
	CapeStyle.Current:onChange(function()
		changes += 1
		local this = changes
		if CapeStyle.IsChosen:get() then
			change()
			return
		end
		task.delay(SETTLED, function()
			if this == changes then
				change()
			end
		end)
	end)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, folder in CollectionService:GetTagged(TAG) do
		add(folder)
	end
end

return Capes
