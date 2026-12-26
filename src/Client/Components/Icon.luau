--!strict
--[[
	The interface's icons, drawn from frames because Keystone ships no images.

		Icon(scope, { Name = "Search", Size = 20, Color = Theme.color("Text") })

	They are drawn on a grid of 16 and look best at 16, 20 or 24. Avoid the ones with slanted
	strokes inside scrolling lists: Roblox doesn't always clip rotated frames. Alert has none.

	Give Drawn a state from 0 to 1 to have the lines draw themselves, one after another.

	One with a Rotation in its Props has another frame inside that turns, because Roblox ignores the rotation of what a
	UIListLayout places.
]]

local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local State = require("@Client/Core/State")
local Theme = require("../Theme")

export type Name =
	"Search"
	| "Close"
	| "ChevronLeft"
	| "ChevronRight"
	| "ChevronDown"
	| "Check"
	| "Info"
	| "Warning"
	| "Error"
	| "Alert"
	| "Person"
	| "People"
	| "List"
	| "Clock"
	| "Ban"
	| "Key"
	| "Server"
	| "Prompt"
	| "Panel"
	| "Gear"
	| "Plus"
	| "Minus"
	| "More"
	| "Code"
	| "Play"
	| "Stop"
	| "Shield"
	| "Lock"
	| "Flag"
	| "Pause"
	| "Eye"
	| "Replay"
	| "Undo"
	| "SkipBack"
	| "SkipForward"
	| "Pin"
	| "Pinned"
	| "Chat"
	| "Bolt"
	| "Camera"
	| "Film"
	| "Orbit"
	| "Trash"
	| "Chart"

export type Options = {
	Name: Name,
	--- Width and height in pixels. Defaults to 16.
	Size: number?,
	--- Defaults to the secondary text colour.
	Color: State.Can<Color3>?,
	--- How much of the lines is drawn, from 0 to 1.
	Drawn: State.State<number>?,
	Props: New.Properties?,
}

--- Draws in units of the grid.
type Pen = {
	--- A line with rounded ends between two points.
	Line: (x1: number, y1: number, x2: number, y2: number) -> (),
	--- A filled box. The ends are round unless there is a radius.
	Fill: (x: number, y: number, width: number, height: number, radius: number?) -> (),
	--- The outline of a box, drawn inside it.
	Outline: (x: number, y: number, width: number, height: number, radius: number) -> (),
	--- Shoulders below a head: a rounded box cut off flat at the bottom.
	Shoulders: (x: number, width: number) -> (),
}

type Line = { From: Vector2, Along: Vector2, Frame: Frame }

local GRID = 16
local STROKE = 1.5

--- Where a line's frame goes to show the first part of it.
local function placeLine(line: Line, part: number)
	local along = line.Along * part
	local middle = line.From + along / 2
	-- Longer by one stroke, so that the round ends are centred on the points.
	line.Frame.Size = UDim2.fromScale((along.Magnitude + STROKE) / GRID, STROKE / GRID)
	line.Frame.Position = UDim2.fromScale(middle.X / GRID, middle.Y / GRID)
	line.Frame.Visible = part > 0
end

local function createPen(
	scope: Scope.Scope,
	canvas: Frame,
	unit: number,
	color: State.Can<Color3>,
	lines: { Line }
): Pen
	-- Everything is placed by scale, because offsets can't hold the fractions these shapes need.
	local function box(
		x: number,
		y: number,
		width: number,
		height: number,
		radius: number,
		extra: New.Properties
	): Frame
		return New(scope, "Frame", {
			Position = UDim2.fromScale(x / GRID, y / GRID),
			Size = UDim2.fromScale(width / GRID, height / GRID),
			Parent = canvas,
		}, {
			New(scope, "UICorner", { CornerRadius = UDim.new(radius / math.min(width, height), 0) }),
		}, extra)
	end

	local pen = {}

	function pen.Fill(x: number, y: number, width: number, height: number, radius: number?)
		box(x, y, width, height, radius or math.min(width, height) / 2, {
			BackgroundColor3 = color,
			BackgroundTransparency = 0,
		})
	end

	function pen.Line(x1: number, y1: number, x2: number, y2: number)
		local along = Vector2.new(x2 - x1, y2 - y1)
		local frame = box(0, 0, 1, 1, 0.5, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Rotation = math.deg(math.atan2(along.Y, along.X)),
			BackgroundColor3 = color,
			BackgroundTransparency = 0,
		})
		local line = { From = Vector2.new(x1, y1), Along = along, Frame = frame }
		placeLine(line, 1)
		table.insert(lines, line)
	end

	function pen.Outline(x: number, y: number, width: number, height: number, radius: number)
		local frame = box(x, y, width, height, radius, {})
		New(scope, "UIStroke", { Color = color, Thickness = STROKE * unit, Parent = frame })
	end

	function pen.Shoulders(x: number, width: number)
		New(scope, "Frame", {
			Position = UDim2.fromScale(x / GRID, 9 / GRID),
			Size = UDim2.fromScale(width / GRID, 5.5 / GRID),
			ClipsDescendants = true,
			Parent = canvas,
		}, {
			New(scope, "Frame", {
				Size = UDim2.fromScale(1, 2),
				BackgroundColor3 = color,
				BackgroundTransparency = 0,
			}, { New(scope, "UICorner", { CornerRadius = UDim.new(0.45, 0) }) }),
		})
	end

	return pen
end

local CENTER = Vector2.new(8, 8)

local DRAW: { [string]: (pen: Pen) -> () } = {
	Search = function(pen)
		pen.Outline(1.5, 1.5, 10.5, 10.5, 5.25)
		pen.Line(10.8, 10.8, 14, 14)
	end,
	Close = function(pen)
		pen.Line(3.75, 3.75, 12.25, 12.25)
		pen.Line(12.25, 3.75, 3.75, 12.25)
	end,
	ChevronLeft = function(pen)
		pen.Line(10, 3.75, 5.75, 8)
		pen.Line(5.75, 8, 10, 12.25)
	end,
	ChevronRight = function(pen)
		pen.Line(6, 3.75, 10.25, 8)
		pen.Line(10.25, 8, 6, 12.25)
	end,
	ChevronDown = function(pen)
		pen.Line(3.75, 6, 8, 10.25)
		pen.Line(8, 10.25, 12.25, 6)
	end,
	Check = function(pen)
		pen.Line(3, 8.5, 6.5, 12)
		pen.Line(6.5, 12, 13, 4.5)
	end,
	Info = function(pen)
		pen.Outline(1, 1, 14, 14, 7)
		pen.Fill(7.1, 4.2, 1.8, 1.8)
		pen.Fill(7.25, 7.25, 1.5, 4.5, 0.75)
	end,
	Warning = function(pen)
		pen.Line(8, 1.75, 15, 14)
		pen.Line(15, 14, 1, 14)
		pen.Line(1, 14, 8, 1.75)
		pen.Fill(7.25, 5.75, 1.5, 4, 0.75)
		pen.Fill(7.1, 10.6, 1.8, 1.8)
	end,
	Error = function(pen)
		pen.Outline(1, 1, 14, 14, 7)
		pen.Line(5.75, 5.75, 10.25, 10.25)
		pen.Line(10.25, 5.75, 5.75, 10.25)
	end,
	Alert = function(pen)
		pen.Outline(1, 1, 14, 14, 7)
		pen.Fill(7.25, 4.25, 1.5, 4.75, 0.75)
		pen.Fill(7.1, 10.25, 1.8, 1.8)
	end,
	Person = function(pen)
		pen.Fill(5, 1.5, 6, 6)
		pen.Shoulders(2.5, 11)
	end,
	People = function(pen)
		pen.Fill(2.25, 2, 5.5, 5.5)
		pen.Shoulders(0, 10)
		pen.Fill(10, 3, 4.5, 4.5)
		pen.Shoulders(11, 5)
	end,
	List = function(pen)
		for _, y in { 3.25, 7.25, 11.25 } do
			pen.Fill(1.5, y, 1.5, 1.5)
			pen.Fill(5, y, 9.5, 1.5)
		end
	end,
	Clock = function(pen)
		pen.Outline(1, 1, 14, 14, 7)
		pen.Line(8, 4.5, 8, 8)
		pen.Line(8, 8, 10.5, 9.5)
	end,
	Ban = function(pen)
		pen.Outline(1, 1, 14, 14, 7)
		pen.Line(3.8, 3.8, 12.2, 12.2)
	end,
	Key = function(pen)
		pen.Outline(1, 4, 8, 8, 4)
		pen.Line(9, 8, 14.25, 8)
		pen.Line(14.25, 8, 14.25, 11)
		pen.Line(11.25, 8, 11.25, 10.25)
	end,
	Server = function(pen)
		for _, y in { 2, 8.5 } do
			pen.Outline(1, y, 14, 5.5, 2)
			pen.Fill(3.75, y + 2, 1.5, 1.5)
		end
	end,
	Prompt = function(pen)
		pen.Line(2.5, 4, 6.5, 8)
		pen.Line(6.5, 8, 2.5, 12)
		pen.Fill(8, 11.5, 6, 1.5)
	end,
	Panel = function(pen)
		pen.Outline(1, 2, 14, 12, 3)
		pen.Fill(5.5, 2.75, 1.5, 10.5, 0)
	end,
	Gear = function(pen)
		pen.Outline(3.25, 3.25, 9.5, 9.5, 4.75)
		pen.Fill(6.75, 6.75, 2.5, 2.5)
		for turn = 0, 7 do
			local direction = Vector2.new(math.cos(turn * math.pi / 4), math.sin(turn * math.pi / 4))
			local from, to = direction * 5 + CENTER, direction * 6.5 + CENTER
			pen.Line(from.X, from.Y, to.X, to.Y)
		end
	end,
	Plus = function(pen)
		pen.Fill(2.5, 7.25, 11, 1.5)
		pen.Fill(7.25, 2.5, 1.5, 11, 0.75)
	end,
	Lock = function(pen)
		pen.Outline(4.75, 1.75, 6.5, 9, 3.25)
		pen.Fill(3, 7, 10, 7, 1.75)
	end,
	Minus = function(pen)
		pen.Fill(2.5, 7.25, 11, 1.5)
	end,
	Code = function(pen)
		pen.Line(5, 4, 1.5, 8)
		pen.Line(1.5, 8, 5, 12)
		pen.Line(11, 4, 14.5, 8)
		pen.Line(14.5, 8, 11, 12)
		pen.Line(9, 3.5, 7, 12.5)
	end,
	Play = function(pen)
		pen.Line(4.5, 3, 12.5, 8)
		pen.Line(12.5, 8, 4.5, 13)
		pen.Line(4.5, 13, 4.5, 3)
	end,
	Stop = function(pen)
		pen.Outline(3.5, 3.5, 9, 9, 2)
	end,
	SkipBack = function(pen)
		pen.Line(3.5, 3.5, 3.5, 12.5)
		pen.Line(12, 3.5, 6.5, 8)
		pen.Line(6.5, 8, 12, 12.5)
	end,
	SkipForward = function(pen)
		pen.Line(12.5, 3.5, 12.5, 12.5)
		pen.Line(4, 3.5, 9.5, 8)
		pen.Line(9.5, 8, 4, 12.5)
	end,
	Pause = function(pen)
		pen.Fill(4, 3, 2.5, 10, 1)
		pen.Fill(9.5, 3, 2.5, 10, 1)
	end,
	Flag = function(pen)
		pen.Line(3.75, 2, 3.75, 14)
		pen.Line(3.75, 2.75, 13, 2.75)
		pen.Line(13, 2.75, 10.75, 6)
		pen.Line(10.75, 6, 13, 9.25)
		pen.Line(13, 9.25, 3.75, 9.25)
	end,
	Eye = function(pen)
		pen.Line(1.5, 8, 4.5, 4.75)
		pen.Line(4.5, 4.75, 8, 3.75)
		pen.Line(8, 3.75, 11.5, 4.75)
		pen.Line(11.5, 4.75, 14.5, 8)
		pen.Line(14.5, 8, 11.5, 11.25)
		pen.Line(11.5, 11.25, 8, 12.25)
		pen.Line(8, 12.25, 4.5, 11.25)
		pen.Line(4.5, 11.25, 1.5, 8)
		pen.Fill(6, 6, 4, 4)
	end,
	Replay = function(pen)
		pen.Outline(2, 2.75, 12, 11.5, 5.75)
		pen.Line(6.75, 6, 10.25, 8.5)
		pen.Line(10.25, 8.5, 6.75, 11)
		pen.Line(6.75, 11, 6.75, 6)
	end,
	Undo = function(pen)
		pen.Line(5.25, 2.75, 2.25, 5.75)
		pen.Line(2.25, 5.75, 5.25, 8.75)
		pen.Line(2.25, 5.75, 9.75, 5.75)
		pen.Line(9.75, 5.75, 11.75, 6.55)
		pen.Line(11.75, 6.55, 13.2, 8.1)
		pen.Line(13.2, 8.1, 13.5, 10)
		pen.Line(13.5, 10, 12.5, 12)
		pen.Line(12.5, 12, 10.5, 13.1)
		pen.Line(10.5, 13.1, 7, 13.25)
	end,
	Pin = function(pen)
		pen.Outline(5, 1.5, 6, 6, 2)
		pen.Line(3.5, 9.5, 12.5, 9.5)
		pen.Line(5.5, 7.5, 3.5, 9.5)
		pen.Line(10.5, 7.5, 12.5, 9.5)
		pen.Line(8, 9.5, 8, 14.5)
	end,
	Pinned = function(pen)
		pen.Fill(5, 1.5, 6, 7, 1.5)
		pen.Fill(3, 8, 10, 2.5, 1.25)
		pen.Fill(7.25, 10, 1.5, 4.75, 0.75)
	end,
	Chat = function(pen)
		pen.Outline(1.5, 2, 13, 9.5, 3)
		pen.Line(4.5, 11.5, 4.5, 14.25)
		pen.Line(4.5, 14.25, 7.75, 11.5)
		pen.Fill(4.5, 6, 1.5, 1.5)
		pen.Fill(7.25, 6, 1.5, 1.5)
		pen.Fill(10, 6, 1.5, 1.5)
	end,
	Bolt = function(pen)
		pen.Line(9, 1.5, 3.5, 9)
		pen.Line(3.5, 9, 8, 9)
		pen.Line(8, 9, 7, 14.5)
		pen.Line(7, 14.5, 12.5, 7)
		pen.Line(12.5, 7, 8, 7)
		pen.Line(8, 7, 9, 1.5)
	end,
	Shield = function(pen)
		pen.Line(8, 1.75, 2.5, 3.75)
		pen.Line(2.5, 3.75, 2.5, 8)
		pen.Line(2.5, 8, 4, 11.5)
		pen.Line(4, 11.5, 8, 14.5)
		pen.Line(8, 14.5, 12, 11.5)
		pen.Line(12, 11.5, 13.5, 8)
		pen.Line(13.5, 8, 13.5, 3.75)
		pen.Line(13.5, 3.75, 8, 1.75)
	end,
	Camera = function(pen)
		pen.Outline(1, 4, 14, 10, 2)
		pen.Line(5.25, 4, 6.25, 2.25)
		pen.Line(6.25, 2.25, 9.75, 2.25)
		pen.Line(9.75, 2.25, 10.75, 4)
		pen.Outline(5, 6, 6, 6, 3)
	end,
	Film = function(pen)
		pen.Outline(1.5, 2, 13, 12, 2)
		pen.Line(4.75, 2.5, 4.75, 13.5)
		pen.Line(11.25, 2.5, 11.25, 13.5)
		pen.Line(4.75, 8, 11.25, 8)
		for _, y in { 5, 8, 11 } do
			pen.Line(2.5, y, 4.5, y)
			pen.Line(11.5, y, 13.5, y)
		end
	end,
	Orbit = function(pen)
		pen.Fill(6, 6, 4, 4)
		pen.Line(13.75, 8, 12.75, 4.5)
		pen.Line(12.75, 4.5, 9.5, 2.25)
		pen.Line(9.5, 2.25, 5.75, 2.5)
		pen.Line(5.75, 2.5, 2.75, 5)
		pen.Line(2.75, 5, 2.25, 8.75)
		pen.Line(2.25, 8.75, 4, 12)
		pen.Line(4, 12, 7.5, 13.75)
		pen.Line(7.5, 13.75, 11, 12.75)
		pen.Line(11, 12.75, 11, 10.25)
		pen.Line(11, 12.75, 8.75, 11.75)
	end,
	Chart = function(pen)
		pen.Fill(2, 8.5, 3, 5.5, 1)
		pen.Fill(6.5, 2, 3, 12, 1)
		pen.Fill(11, 5.5, 3, 8.5, 1)
	end,
	Trash = function(pen)
		pen.Line(2.5, 4, 13.5, 4)
		pen.Line(6, 4, 6, 2)
		pen.Line(6, 2, 10, 2)
		pen.Line(10, 2, 10, 4)
		pen.Line(3.75, 4, 4.5, 14)
		pen.Line(4.5, 14, 11.5, 14)
		pen.Line(11.5, 14, 12.25, 4)
		pen.Line(6.75, 7, 6.75, 11)
		pen.Line(9.25, 7, 9.25, 11)
	end,
	More = function(pen)
		for _, x in { 1.5, 6.75, 12 } do
			pen.Fill(x, 6.75, 2.5, 2.5)
		end
	end,
}

return Theme.component("Icon", function(scope: Scope.Scope, options: Options): Frame
	local size = options.Size or GRID
	local props = options.Props
	local turn = if props then props.Rotation else nil
	if props and turn ~= nil then
		props = table.clone(props)
		props.Rotation = nil
	end
	local root: Frame = New(scope, "Frame", {
		Name = `{options.Name}Icon`,
		Size = UDim2.fromOffset(size, size),
	}, nil, props)
	local canvas = root
	if turn ~= nil then
		canvas = New(scope, "Frame", {
			Name = "Turning",
			Size = UDim2.fromScale(1, 1),
			Rotation = turn,
			Parent = root,
		})
	end
	local lines: { Line } = {}
	DRAW[options.Name](
		createPen(scope, canvas, size / GRID, options.Color or Theme.color("Secondary"), lines)
	)

	local drawn = options.Drawn
	if drawn then
		local total = 0
		for _, line in lines do
			total += line.Along.Magnitude
		end
		scope:Add(drawn:observe(function(value)
			local left = math.clamp(value, 0, 1) * total
			for _, line in lines do
				local length = line.Along.Magnitude
				placeLine(line, math.clamp(left / length, 0, 1))
				left -= length
			end
		end))
	end

	return root
end)
