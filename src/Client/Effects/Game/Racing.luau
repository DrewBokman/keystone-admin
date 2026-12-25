--!strict
--[[
	What somebody sees who races: the next two checkpoints, a pointer to the next one when it is out of view, and a hint when
	they go the wrong way.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Call = require(script.Parent.Call)
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Gates = require(script.Parent.Gates)
local Icon = require(Client.Components.Icon)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sounds = require(Client.Sounds)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Studs that somebody has to get further away from the checkpoint than they were already, and seconds between two hints.
local WRONG, HINT_EVERY = 30, 5
--- Pixels that the pointer keeps from the edges of the screen, and from the top, where the time and the line below it are.
local EDGE, TOP = 54, 120

return function(
	scope: Scope.Scope,
	layer: Instance,
	view: State.State<GameTypes.View>,
	mine: State.State<GameTypes.Row?>,
	call: Call.Show
)
	local first = view:get()
	local points = first.Points :: { Vector3 }
	local all = GameTypes.CountPasses(#points, first.Laps)
	local gates = Gates.new(scope, points, first.Laps > 1)
	--- The number of the checkpoint that is next, or nil after the finish.
	local nextPoint: number? = nil
	local closest, hintAt = math.huge, 0
	local passed = -1

	scope:Add(mine:observe(function(row)
		local score = if row then row.Score else 0
		if score == passed then
			return
		end
		if passed >= 0 then
			Sounds.Play("CountdownTick", { Speed = 1.25 })
		end
		passed, closest = score, math.huge
		local wanted: { [number]: string } = {}
		if score + 1 < all then
			wanted[GameTypes.NextPoint(score + 1, #points)] = "later"
		end
		nextPoint = if score < all then GameTypes.NextPoint(score, #points) else nil
		if nextPoint then
			wanted[nextPoint] = "next"
		end
		if score == 0 then
			wanted[1] = wanted[1] or "plain"
		end
		gates.Show(wanted)
	end))

	local distance = State.value(0)
	local pointer: Frame = New(scope, "Frame", {
		Name = "Pointer",
		AnchorPoint = Vector2.new(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 28),
		Visible = false,
		BackgroundTransparency = 0.1,
		BackgroundColor3 = Theme.color("Base"),
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.row(scope, 1.5),
		Shape.padding(scope, 0, 2.5),
		Label(scope, {
			Text = State.computed(scope, { distance }, function(studs)
				return `{studs} studs`
			end),
			Size = "Small",
			Font = "Medium",
			Props = { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1) },
		}) :: Instance,
	})
	local arrow: GuiObject = Icon(scope, {
		Name = "ChevronRight",
		Color = Theme.color("Accent"),
		Props = { LayoutOrder = 1, Parent = pointer },
	}) :: any

	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		local character = (Players.LocalPlayer :: Player).Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local target = if nextPoint then points[nextPoint] else nil
		if not camera or not target or not root or not root:IsA("BasePart") or view:get().Phase == "over" then
			pointer.Visible = false
			return
		end
		local away = (target - root.Position).Magnitude
		distance:set(math.round(away / 5) * 5)

		-- Which way to go, only while the checkpoint can't be seen.
		local place, isInView = camera:WorldToScreenPoint(target)
		pointer.Visible = not isInView
		if not isInView then
			local size = (layer :: ScreenGui).AbsoluteSize
			local middle = size / 2
			local way = Vector2.new(place.X, place.Y) - middle
			-- Behind the camera everything is mirrored.
			if place.Z < 0 then
				way = -way
			end
			way = if way.Magnitude > 1 then way.Unit else Vector2.yAxis
			local reach = middle - Vector2.new(EDGE + 20, if way.Y < 0 then TOP else EDGE)
			local scale = math.min(
				math.max(reach.X, 0) / math.max(math.abs(way.X), 1e-3),
				math.max(reach.Y, 0) / math.max(math.abs(way.Y), 1e-3)
			)
			local at = middle + way * scale
			pointer.Position = UDim2.fromOffset(math.round(at.X), math.round(at.Y))
			arrow.Rotation = math.deg(math.atan2(way.Y, way.X))
		end

		closest = math.min(closest, away)
		local now = os.clock()
		if view:get().Phase == "play" and away > closest + WRONG and now > hintAt then
			-- Counts again from here, so that a detour isn't nagged about all the way.
			closest, hintAt = away, now + HINT_EVERY
			call({ Text = "Wrong way", Detail = "Follow the arrow to the next checkpoint.", Tone = "bad" })
		end
	end)
end
