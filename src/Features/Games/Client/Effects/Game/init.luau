--!strict
--[[
	Everything that somebody sees who plays hide and seek, tag, a race or zombies: the time and the scoreboard, large words, who is what,
	the edge of the field or the course, and the winner.

	Params are a View, see Shared/GameTypes, and the server sends Updates of it. Nothing here decides anything.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Bar = require("@self/Bar")
local Blind = require("@self/Blind")
local Board = require("@self/Board")
local Call = require("@self/Call")
local Danger = require("@self/Danger")
local Device = require("@Client/Core/Device")
local Field = require("@self/Field")
local Finish = require("@self/Finish")
local GameTypes = require("@Features/Games/Shared/GameTypes")
local Marks = require("@self/Marks")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Racing = require("@self/Racing")
local Scope = require("@Client/Core/Scope")
local Seeking = require("@self/Seeking")
local Sounds = require("@Client/Sounds")
local State = require("@Client/Core/State")
local Toasts = require("@Client/Stores/Toasts")

type View = GameTypes.View
type Row = GameTypes.Row

--- Seconds between two looks at the clock, and in which everything leaves in the end.
local TICK, LEAVES = 0.1, 0.25
--- Seconds before the start that are counted aloud.
local COUNTED = 3

--- The view with what changed. The old one stays as it is.
local function apply(view: View, update: GameTypes.Update): View
	local new = table.clone(view) :: any
	for field, value in update.Set or {} do
		new[field] = value
	end
	if update.Rows or update.Gone then
		local rows: { Row } = {}
		local changed: { [number]: Row } = {}
		for _, row in update.Rows or {} do
			changed[row.UserId] = row
		end
		for _, row in new.Rows :: { Row } do
			if not (update.Gone and table.find(update.Gone, row.UserId)) then
				table.insert(rows, changed[row.UserId] or row)
			end
			changed[row.UserId] = nil
		end
		for _, row in changed do
			table.insert(rows, row)
		end
		new.Rows = rows
	end
	return new
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local player = Players.LocalPlayer :: Player
	local userId = player.UserId
	local first = (params :: any) :: View
	local view = State.value(first)
	local mine = State.computed(scope, { view }, function(now: View): Row?
		for _, row in now.Rows do
			if row.UserId == userId then
				return row
			end
		end
		return nil
	end)
	local clock = State.value(Workspace:GetServerTimeNow())
	local left = State.computed(scope, { clock, view }, function(now: number, current: View)
		return math.max(math.ceil(current.Ends - now - 0.05), 0)
	end)
	local since = State.computed(scope, { clock, view }, function(now: number, current: View)
		return math.max(math.floor(now - current.At + 0.05), 0)
	end)
	local phase = State.computed(scope, { view }, function(now: View): string
		return now.Phase
	end)
	local role = State.computed(scope, { mine }, function(row: Row?): string
		return if row then row.Role else ""
	end)

	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneGame",
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local shown = Motion.spring(scope, 0, Motion.Open)
	shown:To(1)
	-- In the end the card with the winner says everything.
	local isGoing = Motion.follow(
		scope,
		State.computed(scope, { phase }, function(now)
			return if now == "over" then 0 else 1
		end),
		Motion.Size
	)
	local barShown = State.computed(scope, { shown.Value, isGoing }, function(value, going)
		return value * going
	end)
	local isOpen = State.value(not Device.Compact:get())
	local outside = State.value(nil :: number?)
	local bar = Bar(scope, {
		Layer = layer,
		View = view,
		Mine = mine,
		Left = left,
		Since = since,
		IsOpen = isOpen,
		Outside = outside,
		Shown = barShown,
	})
	Board(scope, {
		Layer = layer,
		View = view,
		Now = clock,
		UserId = userId,
		IsOpen = isOpen,
		Shown = shown.Value,
		OnLeave = function()
			local results = Net.Run("leavegame")
			if results and results[1] and not results[1].Ok then
				Toasts.Report(results)
			end
		end,
	})
	local call = Call(scope, layer)
	Marks(scope, view, userId)
	if first.Radius > 0 then
		Field(scope, first.Middle, first.Radius, outside)
	end
	local giveHints: ((places: { Vector3 }) -> ())? = nil
	local setDanger: ((danger: number) -> ())? = nil
	if first.Kind == "race" then
		Racing(scope, layer, view, mine, call)
	elseif first.Kind == "zombies" then
		setDanger = Danger(
			scope,
			State.computed(scope, { phase, role }, function(now, own)
				return now == "play" and own == "alive"
			end)
		)
	elseif first.Kind == "hideandseek" then
		Blind(
			scope,
			State.computed(scope, { phase, role }, function(now, own)
				return now == "ready" and own == "seeker"
			end),
			left
		)
		giveHints = Seeking(
			scope,
			State.computed(scope, { phase, role }, function(now, own)
				return now == "play" and own == "seeker"
			end)
		)
	end

	scope:Add(left:onChange(function(seconds)
		if seconds < 1 or seconds > COUNTED or phase:get() == "over" then
			return
		end
		Sounds.Play("CountdownTick")
		if phase:get() == "ready" and first.Kind == "race" then
			call({ Text = tostring(seconds), Tone = "plain" }, 0.7)
		end
	end))
	local function celebrate()
		isOpen:set(false)
		call(nil)
		Finish(scope, layer, view:get(), userId, shown.Value)
		Sounds.Play("CountdownEnd")
	end
	scope:Add(phase:onChange(function(now)
		if now == "play" then
			Sounds.Play("CountdownEnd")
			if first.Kind == "race" then
				call({ Text = "Go!", Tone = "good" }, 1)
			end
		elseif now == "over" then
			celebrate()
		end
	end))
	if first.Phase == "over" and first.Result then
		celebrate()
	end
	scope:Add(task.spawn(function()
		while true do
			task.wait(TICK)
			clock:set(Workspace:GetServerTimeNow())
		end
	end))

	return function()
		shown:To(0, Motion.Close)
		scope:Delay(LEAVES, function()
			scope:Destroy()
		end)
	end, function(data)
		local update: GameTypes.Update = data
		if update.Set or update.Rows or update.Gone then
			view:set(apply(view:get(), update))
		end
		if update.Call then
			call(update.Call)
		end
		if update.Note then
			bar.Note(update.Note)
		end
		if update.Hints and giveHints then
			giveHints(update.Hints)
		end
		if update.Danger and setDanger then
			setDanger(update.Danger)
		end
	end
end
