--!strict
--[[
	How this player does in the fight: their health in it, how often they can still get up by themselves, and what to do while they are
	down. It says that this is health of the fight, since that of the experience isn't touched.

	With a mouse it is above the bar with the tools. On a small screen it would cover the player and the marks around them there, so
	it is at the top: below the health of the giant, or beside that when the screen is low.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Stage = require(script.Parent.Stage)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)
local Top = require(script.Parent.Parent.Overlay.Top)

--- Pixels: how wide and high it is, and how high above the bottom.
local WIDTH, HEIGHT, OVER = 264, 50, 88
--- At the top: how far down below the giant's, and how wide it is beside that, with the same height as that, and from the edges.
local BELOW, BESIDE, BESIDE_HEIGHT, EDGE, TOP = 60, 130, 46, 10, 8
--- Pixels that it moves to be gone.
local AWAY = 170
--- Health of somebody who has lost nothing, below which it is worrying, and below which it is bad.
local FULL, FEW, LEAST = 100, 55, 28
--- Tries that somebody has at the start.
local TRIES = 3

local FOLLOWS: Motion.Preset = { Speed = 16, Bounce = 0 }

--- Where it is.
type Spot = "bottom" | "below" | "beside"

local function words(row: Stage.Row, spot: Spot): string
	if spot == "beside" then
		-- There is only room for the shortest. What to do is on the screen when they go down.
		return if row.State == "down"
			then (if row.Helped > 0 then "Getting up" else "Down")
			elseif row.State == "out" then "Out"
			else "Health"
	elseif row.State == "down" then
		return if row.Helped > 0
			then "Somebody is helping you up"
			elseif row.Tries > 0 then "You're down. Wait or get help"
			else "You're down. Only others can help"
	elseif row.State == "out" then
		return "You're out. Cheer for the others"
	end
	return "Fight health"
end

return function(
	scope: Scope.Scope,
	layer: Instance,
	mine: State.State<Stage.Row?>,
	shown: State.State<number>
)
	local row =
		State.value({ UserId = 0, State = "away", Health = FULL, Tries = TRIES, Helped = 0 } :: Stage.Row)
	local isThere = Motion.spring(scope, 0, Motion.Open)
	local hurts = Motion.spring(scope, 0, Motion.Pop)
	local before = FULL
	scope:Add(mine:observe(function(now: Stage.Row?)
		if now and now.State ~= "away" then
			if now.Health < before - 1 and not Motion.Reduced:get() then
				hurts:Push(110)
			end
			before = now.Health
			row:set(now)
			isThere:To(1)
		else
			isThere:To(0, Motion.Close)
		end
	end))
	local there = State.computed(scope, { isThere.Value, shown }, function(value, all)
		return value * all
	end)
	local spot = State.computed(scope, { Device.Viewport, Device.Input }, function(size: Vector2, input): any
		return if size.Y < 480 then "beside" elseif input == "touch" then "below" else "bottom"
	end) :: State.State<Spot>
	Top.Take(
		scope,
		State.computed(scope, { there, spot }, function(value, where): number
			return if where == "below" and value > 0.02 then BELOW + HEIGHT + 6 else 0
		end)
	)
	local card = Surface(scope, {
		Props = {
			Name = "Own",
			AnchorPoint = State.computed(scope, { spot }, function(where)
				return Vector2.new(if where == "beside" then 0 else 0.5, if where == "bottom" then 1 else 0)
			end),
			Position = State.computed(scope, { there, spot, hurts.Value }, function(value, where, moved)
				local gone = (1 - value) * AWAY
				if where == "beside" then
					return UDim2.fromOffset(math.round(EDGE + moved), math.round(TOP - gone))
				elseif where == "below" then
					return UDim2.new(0.5, math.round(moved), 0, math.round(BELOW - gone))
				end
				return UDim2.new(0.5, math.round(moved), 1, math.round(gone - OVER))
			end),
			Size = State.computed(scope, { spot }, function(where)
				return if where == "beside"
					then UDim2.fromOffset(BESIDE, BESIDE_HEIGHT)
					else UDim2.fromOffset(WIDTH, HEIGHT)
			end),
			Visible = State.computed(scope, { there }, function(value)
				return value > 0.02
			end),
			Parent = layer,
		},
	})
	Label(scope, {
		Text = State.computed(scope, { row, spot }, words),
		Size = "Small",
		Font = "Medium",
		Color = State.computed(
			scope,
			{ row, Theme.color("Text"), Theme.color("Warning") },
			function(now: Stage.Row, usual, warning)
				return if now.State == "down" then warning else usual
			end
		),
		Props = {
			Name = "Text",
			Position = State.computed(scope, { spot }, function(where)
				return UDim2.fromOffset(12, if where == "beside" then 4 else 6)
			end),
			Size = UDim2.new(1, -66, 0, 20),
			Parent = card.Body,
		},
	})
	-- Tries are shapes that are full or empty, since colors alone say nothing to some people.
	local pips = New(scope, "Frame", {
		Name = "Tries",
		AnchorPoint = Vector2.new(1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Position = State.computed(scope, { spot }, function(where)
			return UDim2.new(1, -12, 0, if where == "beside" then 4 else 6)
		end),
		Size = UDim2.fromOffset(0, 20),
		Parent = card.Body,
	}, { Shape.row(scope, 1) })
	for index = 1, TRIES do
		New(scope, "Frame", {
			Name = "Try",
			LayoutOrder = index,
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = Theme.color("Success"),
			BackgroundTransparency = Motion.follow(
				scope,
				State.computed(scope, { row }, function(now: Stage.Row)
					return if now.Tries >= index and now.State ~= "out" then 0 else 1
				end),
				Motion.Fade
			),
			Parent = pips,
		}, { Shape.corner(scope, "Round"), Shape.stroke(scope, Theme.color("Secondary")) })
	end
	local share = Motion.follow(
		scope,
		State.computed(scope, { row }, function(now: Stage.Row)
			return if now.State == "down"
				then now.Helped
				elseif now.State == "out" then 0
				else math.clamp(now.Health / FULL, 0, 1)
		end),
		FOLLOWS
	)
	local color = Motion.follow(
		scope,
		State.computed(scope, {
			row,
			Theme.color("Success"),
			Theme.color("Warning"),
			Theme.color("Danger"),
			Theme.color("Accent"),
		}, function(now: Stage.Row, good, few, bad, help)
			return if now.State == "down"
				then help
				elseif now.Health <= LEAST then bad
				elseif now.Health <= FEW then few
				else good
		end),
		Motion.Hover
	)
	New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -10),
		Size = UDim2.new(1, -24, 0, 10),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.color("Line"),
		ClipsDescendants = true,
		Parent = card.Body,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "Frame", {
			Name = "Health",
			BackgroundTransparency = 0,
			BackgroundColor3 = color,
			Size = State.computed(scope, { share }, function(value)
				return UDim2.fromScale(math.clamp(value, 0, 1), 1)
			end),
		}, { Shape.corner(scope, "Round") }),
	})
end
