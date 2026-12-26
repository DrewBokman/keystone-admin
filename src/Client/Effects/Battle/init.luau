--!strict
--[[
	Two armies fight, see Services/Army: how it stands, at the top of the screen of whoever is near the field, and in the end who has won.
	The banner itself is next door.

	Params have the Battle, see Shared/BlowsWire, or none when there isn't one. The server sends the same again when one begins, when it
	is won and when it is gone. How many are standing comes on the stream of bots.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Banner = require(script.Banner)
local Motion = require(Client.Theme.Motion)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Wire = require(Client.Parent.Shared.BlowsWire)

type Battle = Wire.Battle

--- The banner of a battle, what it follows, and what ends it.
type Own = {
	Scope: Scope.Scope,
	Battle: Battle,
	IsOver: State.State<boolean>,
	First: State.State<number>,
	Second: State.State<number>,
	--- Whether somebody is near enough to see it.
	IsNear: State.State<boolean>,
	--- When this device last heard how many are standing.
	HeardAt: number,
}

--- Seconds between two looks at how far away it is, and how much further away than it came the banner goes.
local LOOKS, KEEPS = 0.25, 1.15
--- Seconds without a word after which the numbers may be wrong. Usually they come at least once in one.
local SILENT = 4
--- Seconds until an old banner is out of sight.
local LEAVES = 0.4

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBattle",
		-- Below everything else of Keystone.
		DisplayOrder = 899,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local own: Own? = nil

	local function look()
		local camera, now = Workspace.CurrentCamera, own
		if not camera or not now then
			return
		end
		-- Whoever watches through a camera that is far from their character sees it as well.
		local middle, isNear = now.Battle.Middle, now.IsNear
		local reach = now.Battle.Reach * if isNear:get() then KEEPS else 1
		local function isWithin(place: Vector3): boolean
			return Vector2.new(place.X - middle.X, place.Z - middle.Z).Magnitude <= reach
		end
		-- Whoever has their character too far away gets no soldiers either, and no news of them.
		local isKnown = now.Battle.IsOver or os.clock() - now.HeardAt <= SILENT
		isNear:set(isKnown and (isWithin(camera.CFrame.Position) or isWithin(camera.Focus.Position)))
	end

	--- Takes the banner away.
	local function clear()
		local old = own
		own = nil
		if old then
			old.IsNear:set(false)
			scope:Delay(LEAVES, function()
				old.Scope:Destroy()
			end)
		end
	end

	--- Makes the banner of another battle.
	local function open(battle: Battle): Own
		local child = scope:Child()
		local new: Own = {
			Scope = child,
			Battle = battle,
			IsOver = State.value(battle.IsOver),
			First = State.value(battle.Sides[1].Up),
			Second = State.value(battle.Sides[2].Up),
			IsNear = State.value(false),
			HeardAt = os.clock(),
		}
		local shown = Motion.spring(child, 0, Motion.Open)
		child:Add(new.IsNear:onChange(function(near)
			shown:To(if near then 1 else 0, if near then Motion.Open else Motion.Close)
		end))
		Banner(child, {
			Layer = layer,
			Sides = battle.Sides,
			Up = { new.First, new.Second },
			IsOver = new.IsOver,
			Winner = function()
				return new.Battle.Winner
			end,
			Shown = shown.Value,
		})
		return new
	end

	local function show(battle: Battle?)
		if not battle then
			clear()
			return
		elseif not own or own.Battle.Id ~= battle.Id then
			clear()
			own = open(battle)
		end
		local now = own :: Own
		now.Battle = battle
		now.First:set(battle.Sides[1].Up)
		now.Second:set(battle.Sides[2].Up)
		now.IsOver:set(battle.IsOver)
		look()
	end

	show(params.Battle)
	scope:Add(Net.OnStream(function(packet)
		local id, first, second = Wire.ReadCounts(packet)
		if id and own and id == own.Battle.Id and not own.Battle.IsOver then
			own.HeardAt = os.clock()
			own.First:set(first)
			own.Second:set(second)
		end
	end))
	scope:Add(task.spawn(function()
		while true do
			task.wait(LOOKS)
			look()
		end
	end))
	return function()
		scope:Destroy()
	end, function(data)
		show(data.Battle)
	end
end
