--!strict
--[[
	The checkpoints of a course: two posts with a bar across, a ring on the ground between them, and a number. The start line
	and the finish have a checkered bar.

		local gates = Gates.new(scope, points, isCircuit)
		gates.Show({ [2] = "next", [3] = "later" })

	A gate that isn't shown any more jumps up a little and is gone, which is what passing one looks like.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Label = require(Client.Components.Label)
local Make = require(Client.Effects.Wield.Make)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Gates = {
	--- Which are there, by number: "next" stands out, "later" is faint, and "plain" is for looking at a course.
	Show: (wanted: { [number]: string }) -> (),
}

type Gate = {
	Scope: Scope.Scope,
	How: State.State<string>,
	Shown: Motion.Spring<number>,
	Opacity: Motion.Spring<number>,
}

--- Studs from the middle of a checkpoint to the ground, where the feet of whoever set it were.
local FEET = 3
local HEIGHT, POST, BAR = 13, 0.7, 2.2
--- Squares in a row of the checkered bar.
local SQUARES = 10
--- Seconds that one takes to go.
local LEAVES = 0.35
local CLEAR: { [string]: number } = { next = 0.05, plain = 0.25, later = 0.72 }

local FLAT = Vector3.new(1, 0, 1)

local Gates = {}

--- Which way people come through a checkpoint: between the way that leads there and the one that goes on.
local function headingOf(points: { Vector3 }, index: number, isCircuit: boolean): Vector3
	local count = #points
	local before = points[index - 1] or (if isCircuit then points[count] else nil)
	local after = points[index + 1] or (if isCircuit then points[1] else nil)
	local here, way = points[index], Vector3.zero
	for _, piece in
		{ if before then here - before else Vector3.zero, if after then after - here else Vector3.zero }
	do
		local flat = piece * FLAT
		if flat.Magnitude > 0.1 then
			way += flat.Unit
		end
	end
	return if way.Magnitude > 0.1 then way.Unit else -Vector3.zAxis
end

function Gates.new(scope: Scope.Scope, points: { Vector3 }, isCircuit: boolean): Gates
	local folder = New(scope, "Folder", { Name = "KeystoneGates", Parent = Workspace })
	local gates: { [number]: Gate } = {}
	local last = if isCircuit then 1 else #points

	local function build(index: number, how: string): Gate
		local own = scope:Child()
		local shown, opacity = Motion.spring(own, 0, Motion.Open), Motion.fade(own, 0)
		local state = State.value(how)
		local at =
			CFrame.lookAlong(points[index] - Vector3.new(0, FEET, 0), headingOf(points, index, isCircuit))
		local color = Motion.follow(
			own,
			State.computed(
				own,
				{ state, Theme.color("Accent"), Theme.color("Text") },
				function(now, accent, plain)
					return if now == "later" then plain else accent
				end
			),
			Motion.Hover
		)
		local clear = State.computed(own, {
			Motion.follow(
				own,
				State.computed(own, { state }, function(now)
					return CLEAR[now]
				end),
				Motion.Hover
			),
			opacity.Value,
		}, function(rest: number, value)
			return 1 - (1 - rest) * math.clamp(value, 0, 1)
		end)
		--- A piece of it that comes out of the ground.
		local function piece(size: Vector3, place: Vector3, properties: { [string]: any })
			return Make.Part(own, {
				Name = "Gate",
				Material = properties.Material or Enum.Material.Neon,
				Color = properties.Color or color,
				Size = size,
				Shape = properties.Shape,
				Transparency = clear,
				CFrame = State.computed(own, { shown.Value }, function(value)
					return at
						* CFrame.new(place.X, place.Y + (value - 1) * 4, place.Z)
						* (properties.Turn or CFrame.identity)
				end),
				Parent = folder,
			})
		end
		local half = GameTypes.GATE
		for _, side in { -1, 1 } do
			piece(
				Vector3.new(POST, HEIGHT, POST),
				Vector3.new(side * half, HEIGHT / 2, 0),
				{ Shape = Enum.PartType.Block }
			)
		end
		if index == 1 or index == last then
			local smooth = Enum.Material.SmoothPlastic
			local width = 2 * half / SQUARES
			for row = 0, 1 do
				for column = 1, SQUARES do
					piece(
						Vector3.new(width, BAR / 2, POST * 0.8),
						Vector3.new((column - 0.5) * width - half, HEIGHT - BAR / 2 * (row + 0.5), 0),
						{
							Material = smooth,
							Shape = Enum.PartType.Block,
							Color = Theme.color(if (row + column) % 2 == 0 then "Text" else "Base"),
						}
					)
				end
			end
		else
			piece(
				Vector3.new(2 * half, POST, POST),
				Vector3.new(0, HEIGHT - POST / 2, 0),
				{ Shape = Enum.PartType.Block }
			)
		end
		-- A line on the ground, for where exactly it is.
		piece(Vector3.new(2 * half, 0.12, 0.6), Vector3.new(0, 0.1, 0), { Shape = Enum.PartType.Block })

		local base = Make.Base(own, "Number", folder)
		base.CFrame = at * CFrame.new(0, HEIGHT + 2.4, 0)
		New(own, "BillboardGui", {
			Name = "KeystoneNumber",
			Adornee = base,
			Size = UDim2.fromOffset(120, 34),
			MaxDistance = 600,
			Parent = base,
		}, {
			Label(own, {
				Text = if index == last and not isCircuit
					then "Finish"
					elseif index == 1 then "Start"
					else tostring(index - 1),
				Size = "Title",
				Font = "SemiBold",
				Props = {
					Size = UDim2.fromScale(1, 1),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextTransparency = clear,
				},
			}) :: Instance,
		})
		shown:To(1)
		opacity:To(1)
		return { Scope = own, How = state, Shown = shown, Opacity = opacity }
	end

	return {
		Show = function(wanted)
			for index, gate in table.clone(gates) do
				if not wanted[index] then
					gates[index] = nil
					gate.Shown:To(1.5, Motion.Close)
					gate.Opacity:To(0, { Speed = 14, Bounce = 0 })
					gate.Scope:Delay(LEAVES, function()
						gate.Scope:Destroy()
					end)
				end
			end
			for index, how in wanted do
				local gate = gates[index]
				if gate then
					gate.How:set(how)
				elseif points[index] then
					gates[index] = build(index, how)
				end
			end
		end,
	}
end

return Gates
