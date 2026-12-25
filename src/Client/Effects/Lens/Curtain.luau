--!strict
--[[
	Takes everything that isn't the picture off the screen of this device, and puts it back exactly.

		local curtain = Curtain(scope)
		curtain.Keep(layer)                 -- a ScreenGui that stays
		curtain.Set("all")                  -- Keystone's own, those of the experience, and Roblox's
		curtain.Set("screens")              -- the same without Roblox's
		curtain.Set("own")                  -- only Keystone's own
		curtain.Set("theirs")               -- only those of the experience
		curtain.Set("none")
		curtain.SetNames(false)             -- names and signs above people

	What the experience shows meanwhile counts once everything is back. What it hides counts if it was hidden here only
	later: for a screen that is hidden already, nothing says that it is hidden again. Nothing says when Roblox's own things
	change either, so each of them is as it was before.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Keep = require(script.Parent.Keep)
local Scope = require(Client.Core.Scope)
local Unseen = require(script.Parent.Unseen)

export type What = "none" | "own" | "theirs" | "screens" | "all"

export type Curtain = {
	Keep: (layer: LayerCollector) -> (),
	Set: (what: What) -> (),
	SetNames: (areShown: boolean) -> (),
}

--- What Keystone's own windows have, see Core/New.
local MARK = Disguise.Get("KeystoneMark")
--- All that Roblox lets scripts turn off one by one.
local ROBLOX: { Enum.CoreGuiType } = {
	Enum.CoreGuiType.PlayerList,
	Enum.CoreGuiType.Health,
	Enum.CoreGuiType.Backpack,
	Enum.CoreGuiType.Chat,
	Enum.CoreGuiType.EmotesMenu,
	Enum.CoreGuiType.SelfView,
}

return function(scope: Scope.Scope): Curtain
	local playerGui = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")
	local kept: { [Instance]: boolean } = {}
	local screens = Keep.new(scope)
	local names = scope:Child()
	local current: What = "none"

	local function cover(item: Instance)
		if not item:IsA("ScreenGui") or kept[item] then
			return
		end
		local isOwn = item:GetAttribute(MARK) == true
		if current == "all" or current == "screens" or current == (if isOwn then "own" else "theirs") then
			screens.Hold(item, "Enabled", false)
		else
			screens.Release(item, "Enabled")
		end
	end
	-- Those of an experience can be in folders.
	scope:Connect(playerGui.DescendantAdded, function(item: Instance)
		if not item:IsA("ScreenGui") then
			return
		end
		-- What it is may only be said right after.
		task.defer(function()
			if not scope:IsDestroyed() then
				cover(item)
			end
		end)
	end)

	--- Roblox's own things. Any of them can be missing on a device.
	local roblox = scope:Child()
	local function coverRoblox()
		local function try(change: () -> ()): boolean
			return (pcall(change))
		end
		for _, kind in ROBLOX do
			local ok, isOn = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, kind)
			if ok and isOn and try(function()
				StarterGui:SetCoreGuiEnabled(kind, false)
			end) then
				roblox:Add(function()
					try(function()
						StarterGui:SetCoreGuiEnabled(kind, true)
					end)
				end)
			end
		end
		local ok, isOn = pcall(StarterGui.GetCore, StarterGui, "TopbarEnabled")
		-- When that can't be asked yet, it is as usual.
		local isUsual = not ok or isOn ~= false
		if isUsual and try(function()
			StarterGui:SetCore("TopbarEnabled", false)
		end) then
			roblox:Add(function()
				try(function()
					StarterGui:SetCore("TopbarEnabled", true)
				end)
			end)
		end
		local keep = Keep.new(roblox)
		try(function()
			keep.Hold(GuiService, "TouchControlsEnabled", false)
		end)
		keep.Hold(UserInputService, "MouseIconEnabled", false)
	end

	return {
		Keep = function(layer)
			kept[layer] = true
			screens.Release(layer, "Enabled")
		end,
		Set = function(what)
			if what == current then
				return
			end
			current = what
			for _, item in playerGui:GetDescendants() do
				cover(item)
			end
			roblox:Clear()
			if what == "all" then
				coverRoblox()
			end
		end,
		SetNames = function(areShown)
			names:Clear()
			if areShown then
				return
			end
			local keep = Keep.new(names)
			local function hide(item: Instance)
				if item:IsA("Humanoid") then
					local none = Enum.HumanoidDisplayDistanceType.None
					keep.Hold(
						item,
						"DisplayDistanceType",
						none,
						Unseen.Settle(item, "DisplayDistanceType", none)
					)
				elseif item:IsA("BillboardGui") then
					keep.Hold(item, "Enabled", false, Unseen.Settle(item, "Enabled", false))
				end
			end
			-- Some experiences keep the signs of people among their screens.
			local function hideAfar(item: Instance)
				if item:IsA("BillboardGui") and item.Adornee and Unseen.GetPlayer(item.Adornee) then
					keep.Hold(item, "Enabled", false)
				end
			end
			local function onCharacter(character: Model)
				for _, item in character:GetDescendants() do
					hide(item)
				end
				names:Connect(character.DescendantAdded, hide)
			end
			local function onPlayer(player: Player)
				if player.Character then
					onCharacter(player.Character)
				end
				names:Connect(player.CharacterAdded, onCharacter)
			end
			for _, player in Players:GetPlayers() do
				onPlayer(player)
			end
			names:Connect(Players.PlayerAdded, onPlayer)
			for _, item in playerGui:GetDescendants() do
				hideAfar(item)
			end
			names:Connect(playerGui.DescendantAdded, function(item: Instance)
				if item:IsA("BillboardGui") then
					-- Whom it is on may only be said right after.
					names:Add(task.defer(hideAfar, item))
				end
			end)
			local bubbles = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
			if bubbles then
				keep.Hold(bubbles, "Enabled", false)
			end
		end,
	}
end
