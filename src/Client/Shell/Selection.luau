--!strict
--[[
	What is selected with a gamepad, while the contents of a window change.

		Selection.Keep(scope, window.Root, open)
		Selection.Enter(page)

	Roblox selects nothing any more when what was selected goes away, and then no button does anything until the player
	finds out how to select something. Keep selects what is nearest to it instead. Whoever stops selecting themselves
	is left alone.
]]

local GuiService = game:GetService("GuiService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

local Selection = {}

--- Whether something is in an object, can be seen and reacts.
local function isThere(object: GuiObject, root: GuiObject): boolean
	local current: Instance? = object
	while current and current ~= root do
		if current:IsA("GuiObject") and not (current.Visible and current.Interactable) then
			return false
		end
		current = current.Parent
	end
	return current == root
end

local function getMiddle(object: GuiObject): Vector2
	return object.AbsolutePosition + object.AbsoluteSize / 2
end

--- What can be selected in an object, nearest to a point of the screen. Nil when there is nothing.
local function findNearest(parent: GuiObject, point: Vector2): GuiObject?
	local nearest: GuiObject? = nil
	local least = math.huge
	for _, object in parent:GetDescendants() do
		if
			not (object:IsA("GuiButton") or object:IsA("TextBox"))
			or not object.Selectable
			or object.AbsoluteSize.X * object.AbsoluteSize.Y <= 0
		then
			continue
		end
		local distance = (getMiddle(object) - point).Magnitude
		if distance < least and isThere(object, parent) then
			nearest, least = object, distance
		end
	end
	return nearest
end

--- Selects the first thing in an object.
function Selection.Enter(parent: GuiObject)
	local first = findNearest(parent, parent.AbsolutePosition)
	if first then
		GuiService.SelectedObject = first
	end
end

function Selection.Keep(scope: Scope.Scope, root: GuiObject, open: State.State<boolean>)
	--- What was selected last in the window, and everything around it up to the window.
	local chain: { GuiObject } = {}
	local at = Vector2.zero
	local watching = scope:Child()

	local function restore()
		local last = chain[1]
		if not last or not open:get() or Device.Input:get() ~= "gamepad" or isThere(last, root) then
			return
		end
		local selected = GuiService.SelectedObject
		if selected and selected ~= last then
			return
		end
		for index = 2, #chain do
			local around = chain[index]
			local nearest = if around == root or isThere(around, root) then findNearest(around, at) else nil
			if nearest then
				GuiService.SelectedObject = nearest
				return
			end
		end
	end
	--- Later, as whatever takes its place may not be there yet.
	local function restoreSoon()
		scope:Delay(0, restore)
	end

	scope:Connect(GuiService:GetPropertyChangedSignal("SelectedObject"), function()
		local selected = GuiService.SelectedObject
		if not selected then
			restoreSoon()
			return
		end
		watching:Clear()
		table.clear(chain)
		if not selected:IsDescendantOf(root) then
			return
		end
		at = getMiddle(selected)
		local current: Instance? = selected
		while current do
			if current:IsA("GuiObject") then
				table.insert(chain, current)
			end
			if current == root then
				break
			elseif current:IsA("GuiObject") then
				watching:Connect(current:GetPropertyChangedSignal("Visible"), restoreSoon)
				watching:Connect(current:GetPropertyChangedSignal("Interactable"), restoreSoon)
			end
			current = current.Parent
		end
		watching:Connect(selected.AncestryChanged, restoreSoon)
	end)
end

return Selection
