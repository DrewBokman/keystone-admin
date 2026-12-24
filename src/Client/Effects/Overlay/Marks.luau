--!strict
--[[
	Marks players on the screen: a label, an outline through walls, a box, a line, and a pointer at
	the edge of the screen to people out of view.

		local marks = Marks.Add({ UserIds = { 1, 2 }, Label = true, Outline = true })
		marks.Remove()

	Everything that is added shares one layer. Someone who is marked twice gets one label with all
	that was asked for, and no label covers another.

	Places follow every frame. Texts, colours and health take turns, a few people per frame.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Icon = require(Client.Components.Icon)
local New = require(Client.Core.New)
local People = require(Client.Stores.People)
local Placement = require(script.Parent.Placement)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Request = {
	--- Who, or nil for everyone else, also those who join later.
	UserIds: { number }?,
	--- Who to leave out nevertheless.
	Hidden: { number }?,
	Label: boolean?,
	Outline: boolean?,
	--- A box around them, and a line to it from the bottom of the screen.
	Box: boolean?,
	Line: boolean?,
	--- Health and the tool they hold, in the label.
	Condition: boolean?,
	--- Keeps the label at the edge of the screen while they are out of view.
	Pointer: boolean?,
	--- Text for some people, by user ID. They get a label for it.
	Notes: { [number]: string }?,
}

export type Handle = {
	--- Changes the text for someone, or removes it.
	SetNote: (userId: number, text: string?) -> (),
	--- Changes who is left out.
	SetHidden: (userIds: { number }) -> (),
	Remove: () -> (),
}

type Mark = {
	Player: Player,
	Scope: Scope.Scope,
	--- What is shown, from every request about them.
	Wants: Request,
	Note: string?,
	Color: State.State<Color3>,

	-- Read when it is their turn.
	Root: BasePart?,
	Humanoid: Humanoid?,
	--- Studs from the root part to the feet and to the top of the head, and the width.
	Down: number,
	Up: number,
	Width: number,
	Distance: number,
	--- Where they roughly were, from the server, and when that arrived.
	Rough: Vector3?,
	RoughAt: number,

	Chip: Frame?,
	Dot: Frame?,
	Arrow: Instance?,
	Name: TextLabel?,
	Range: TextLabel?,
	Detail: TextLabel?,
	NoteLabel: TextLabel?,
	Bar: Frame?,
	Fill: Frame?,
	Box: Frame?,
	Line: Frame?,
	Highlight: Highlight?,
	--- Ends with the outline, which comes and goes.
	HighlightScope: Scope.Scope,

	ChipSize: Vector2,
	--- How far the label is from where it would be alone. Glides there.
	Shift: number,
	--- Hidden labels that this one stands for.
	More: number,
	--- Position among everyone, from the nearest.
	Rank: number,
	WasShown: boolean,
	--- What Placement is told about the label. Used again every frame.
	Item: Placement.Item,

	-- What the pieces were last set to, so that only what changes is written. Nothing else may set it.
	BoxShown: boolean,
	BoxX: number?,
	BoxTop: number?,
	BoxWidth: number?,
	BoxHeight: number?,
	LineShown: boolean,
	LineTo: Vector2?,
	LineView: Vector2?,
	ChipShown: boolean,
	ChipX: number?,
	ChipY: number?,
	--- Whether the label has its arrow instead of its dot.
	Points: boolean,
}

--- Seconds in which everyone's texts are brought up to date once.
local INTERVAL = 0.2
--- Seconds that a rough position is used.
local ROUGH_SECONDS = 4
--- People whose label has a second line, on a large and on a small screen. The others only get
--- their name and no line from the bottom, so that a full server stays readable.
local DETAILED, DETAILED_COMPACT = 10, 4
--- Outlines at a time. Roblox stops drawing them at 255, and the game may have its own.
local MAX_OUTLINES = 60
--- Pixels between a label and what it is about, and to the edges of the screen.
local LABEL_GAP = 4
local EDGE = 8
--- How fast labels make room, higher is faster.
local GLIDE = 16
local ARROW_SIZE = 12

type Layer = {
	Scope: Scope.Scope,
	Gui: ScreenGui,
	Folder: Folder,
	Marks: { [number]: Mark },
	--- From the nearest to the farthest.
	Order: { Mark },
	Turn: number,
	Due: number,
	Top: number,
}

local Marks = {}

--- What pointers at the edge of the screen keep off.
local obstacles: { [GuiObject]: boolean } = {}
local requests: { [Request]: boolean } = {}
local layer: Layer? = nil

local function isAbout(request: Request, userId: number): boolean
	if request.Hidden and table.find(request.Hidden, userId) then
		return false
	end
	return request.UserIds == nil or table.find(request.UserIds :: { number }, userId) ~= nil
end

--- Everything that is asked for someone, or nil when nothing is.
local function merge(userId: number): (Request?, string?)
	local wants: Request = {}
	local note: string? = nil
	local any = false
	for request in requests do
		if not isAbout(request, userId) then
			continue
		end
		local own = request.Notes and request.Notes[userId]
		if own then
			note = if note then `{note}\n{own}` else own
			wants.Label = true
			any = true
		end
		for _, key in { "Label", "Outline", "Box", "Line", "Condition", "Pointer" } do
			if (request :: any)[key] then
				(wants :: any)[key] = true
				any = true
			end
		end
	end
	return if any then wants else nil, note
end

--------------------------------------------------------------------------------------------- building

local function buildLabel(mark: Mark, gui: ScreenGui)
	local scope = mark.Scope
	local function text(size: string, color: string, order: number, font: string?): TextLabel
		return New(scope, "TextLabel", {
			AutomaticSize = Enum.AutomaticSize.XY,
			LayoutOrder = order,
			TextColor3 = Theme.color(color),
			FontFace = Theme.font(font or "Regular"),
			TextSize = Theme.textSize(size),
		})
	end

	local name = text("Small", "Text", 2, "Medium")
	local range = text("Tiny", "Secondary", 3)
	local detail = text("Tiny", "Secondary", 2)
	local note = text("Tiny", "Warning", 3)
	local dot: Frame = New(scope, "Frame", {
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = mark.Color,
		BackgroundTransparency = 0,
		LayoutOrder = 1,
	}, { Shape.corner(scope, "Round") })
	local arrow = Icon(scope, {
		Name = "ChevronRight",
		Size = ARROW_SIZE,
		Color = mark.Color,
		Props = { LayoutOrder = 1, Visible = false },
	})
	local fill: Frame = New(scope, "Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
	}, { Shape.corner(scope, "Round") })
	local bar: Frame = New(scope, "Frame", {
		Name = "Health",
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Theme.color("Pressed"),
		BackgroundTransparency = 0,
		LayoutOrder = 4,
		Visible = false,
	}, { Shape.corner(scope, "Round"), fill })

	local chip: Frame
	chip = New(scope, "Frame", {
		Name = "Label",
		AnchorPoint = Vector2.new(0.5, 1),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = Theme.color("Base"),
		BackgroundTransparency = 0.15,
		Visible = false,
		ZIndex = 3,
		Changed = {
			AbsoluteSize = function()
				mark.ChipSize = chip.AbsoluteSize
			end,
		},
		Parent = gui,
	}, {
		Shape.corner(scope, "Chip"),
		Shape.padding(scope, 0.5, 1.5, 0.75, 1.5),
		Shape.column(scope, 0),
		New(scope, "Frame", { Name = "Title", AutomaticSize = Enum.AutomaticSize.XY, LayoutOrder = 1 }, {
			Shape.row(scope, 1),
			dot,
			arrow :: Instance,
			name,
			range,
		}),
		detail,
		note,
		bar,
	})
	name.Name, range.Name, detail.Name, note.Name, dot.Name = "Name", "Range", "Detail", "Note", "Dot"
	mark.ChipSize = chip.AbsoluteSize
	mark.Chip, mark.Dot, mark.Arrow = chip, dot, arrow
	mark.Name, mark.Range, mark.Detail, mark.NoteLabel = name, range, detail, note
	mark.Bar, mark.Fill = bar, fill
end

local function build(mark: Mark, gui: ScreenGui)
	local scope, wants = mark.Scope, mark.Wants
	if wants.Line then
		mark.Line = New(scope, "Frame", {
			Name = "Line",
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = mark.Color,
			BackgroundTransparency = 0.5,
			Visible = false,
			ZIndex = 1,
			Parent = gui,
		})
	end
	if wants.Box then
		mark.Box = New(scope, "Frame", {
			Name = "Box",
			AnchorPoint = Vector2.new(0.5, 0),
			Visible = false,
			ZIndex = 2,
			Parent = gui,
		}, { Shape.stroke(scope, mark.Color) })
	end
	if wants.Label then
		buildLabel(mark, gui)
	end
end

local function remove(own: Layer, userId: number)
	local mark = own.Marks[userId]
	if mark then
		own.Marks[userId] = nil
		table.remove(own.Order, table.find(own.Order, mark))
		mark.Scope:Destroy()
	end
end

---------------------------------------------------------------------------------------------- reading

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") and root:IsDescendantOf(Workspace) then root else nil
end

--- Staff have the colour of their role and others that of their team.
local function colorOf(player: Player): Color3
	local person = People.Find(player.UserId)
	for _, role in Session.Catalog:get().Roles do
		if person and role.Id == person.Role and role.Level > 0 then
			return Theme.hex(role.Color) or Theme.color("Role"):get()
		end
	end
	return if player.Team then player.TeamColor.Color else Theme.color("Text"):get()
end

--- Where someone is, and whether that is only what the server said a moment ago.
local function locate(mark: Mark): (Vector3?, boolean)
	local root = mark.Root
	if root and root.Parent then
		return root.Position, false
	end
	local isRecent = os.clock() - mark.RoughAt < ROUGH_SECONDS
	return if isRecent then mark.Rough else nil, true
end

local function setText(label: TextLabel?, text: string)
	if label then
		label.Text = text
		label.Visible = text ~= ""
	end
end

local function readBody(mark: Mark)
	local root = rootOf(mark.Player)
	mark.Root = root
	mark.Humanoid = if root then (root.Parent :: Instance):FindFirstChildOfClass("Humanoid") else nil
	if root then
		local humanoid = mark.Humanoid
		mark.Width = root.Size.X * 2
		mark.Up = root.Size.Y * 1.25
		mark.Down = root.Size.Y / 2 + if humanoid then humanoid.HipHeight else 0
		if humanoid and humanoid.RigType == Enum.HumanoidRigType.R6 then
			-- They stand on their legs, which are as long as the root part is high.
			mark.Down += root.Size.Y
		end
	end
end

local function updateCondition(mark: Mark, detailed: boolean): string?
	local bar, fill, humanoid = mark.Bar, mark.Fill, mark.Humanoid
	if not bar or not fill then
		return nil
	end
	local shows = mark.Wants.Condition == true and humanoid ~= nil
	bar.Visible = shows
	if not shows or not humanoid then
		return nil
	end
	local health = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 0.01), 0, 1)
	fill.Size = UDim2.fromScale(health, 1)
	local kind = if health > 0.6 then "Success" elseif health > 0.25 then "Warning" else "Danger"
	fill.BackgroundColor3 = Theme.color(kind):get()
	local tool = if detailed then (humanoid.Parent :: Instance):FindFirstChildOfClass("Tool") else nil
	return if tool then tool.Name else nil
end

local function updateOutline(mark: Mark, folder: Folder)
	local character = if mark.Root then mark.Player.Character else nil
	if not mark.Wants.Outline or not character or mark.Rank > MAX_OUTLINES then
		if mark.Highlight then
			mark.HighlightScope:Clear()
			mark.Highlight = nil
		end
		return
	end
	local highlight = mark.Highlight
	if not highlight then
		highlight = New(mark.HighlightScope, "Highlight", {
			DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			FillTransparency = 1,
			OutlineTransparency = 0.25,
			OutlineColor = mark.Color,
			Parent = folder,
		}) :: Highlight
		mark.Highlight = highlight
	end
	(highlight :: Highlight).Adornee = character
end

--- Reads one person again: their character, texts, colours and outline.
local function refresh(mark: Mark, own: Layer)
	local player = mark.Player
	readBody(mark)
	mark.Color:set(colorOf(player))
	updateOutline(mark, own.Folder)

	local position, isRough = locate(mark)
	if not position or not mark.Chip then
		return
	end
	local ownRoot = rootOf(Players.LocalPlayer)
	local from = if ownRoot then ownRoot.Position else Workspace.CurrentCamera.CFrame.Position
	mark.Distance = (position - from).Magnitude

	local detailed = mark.Rank <= if Device.Compact:get() then DETAILED_COMPACT else DETAILED
	local distance = `{if isRough then "~" else ""}{math.round(mark.Distance)}`
	setText(mark.Name, player.DisplayName)
	setText(
		mark.Range,
		`{distance}{if detailed then " studs" else ""}{if mark.More > 0 then `  +{mark.More}` else ""}`
	)
	local tool = updateCondition(mark, detailed)
	local details: { string } = {}
	if detailed and player.Name ~= player.DisplayName then
		table.insert(details, `@{player.Name}`)
	end
	if tool then
		table.insert(details, tool)
	end
	setText(mark.Detail, table.concat(details, "  "))
	setText(mark.NoteLabel, mark.Note or "")
end

--- Refreshes as many people as it takes to get around in time, the nearest first.
local function takeTurns(own: Layer, delta: number)
	local count = #own.Order
	if count == 0 then
		return
	end
	own.Due = math.min(own.Due + count * delta / INTERVAL, count)
	while own.Due >= 1 do
		own.Due -= 1
		own.Turn += 1
		if own.Turn > #own.Order then
			own.Turn = 1
			own.Top = GuiService:GetGuiInset().Y
			table.sort(own.Order, function(a: Mark, b: Mark)
				if a.Distance ~= b.Distance then
					return a.Distance < b.Distance
				end
				return a.Player.UserId < b.Player.UserId
			end)
			for rank, mark in own.Order do
				mark.Rank = rank
			end
		end
		refresh(own.Order[own.Turn], own)
	end
end

---------------------------------------------------------------------------------------------- drawing

local function showBox(mark: Mark, isShown: boolean)
	if mark.Box and mark.BoxShown ~= isShown then
		mark.BoxShown = isShown
		mark.Box.Visible = isShown
	end
end

local function showLine(mark: Mark, isShown: boolean)
	if mark.Line and mark.LineShown ~= isShown then
		mark.LineShown = isShown
		mark.Line.Visible = isShown
	end
end

local function showChip(mark: Mark, isShown: boolean)
	if mark.Chip and mark.ChipShown ~= isShown then
		mark.ChipShown = isShown
		mark.Chip.Visible = isShown
	end
end

local function hide(mark: Mark)
	showBox(mark, false)
	showLine(mark, false)
	showChip(mark, false)
	mark.WasShown = false
end

--- Numbers with the same result are the same pixel as an offset, which is a whole number however it is rounded.
local function toHalf(value: number): number
	return math.floor(value * 2)
end

--- Where on the edge of the screen to point to a place that is out of view, and the angle.
local function findEdge(camera: Camera, position: Vector3, view: Vector2): (Vector2, number)
	local offset = camera.CFrame:PointToObjectSpace(position)
	-- What is behind counts as below, where people expect it.
	local x, y = offset.X, -offset.Y + math.max(offset.Z, 0)
	if math.abs(x) < 0.01 and math.abs(y) < 0.01 then
		y = 1
	end
	local reach = math.min(view.X / 2 / math.max(math.abs(x), 1e-6), view.Y / 2 / math.max(math.abs(y), 1e-6))
	return view / 2 + Vector2.new(x, y) * reach, math.deg(math.atan2(y, x))
end

local function drawBox(mark: Mark, x: number, top: number, bottom: number, width: number, view: Vector2)
	local box, line = mark.Box, mark.Line
	if box then
		showBox(mark, true)
		local boxX, boxTop = toHalf(x), toHalf(top)
		if boxX ~= mark.BoxX or boxTop ~= mark.BoxTop then
			mark.BoxX, mark.BoxTop = boxX, boxTop
			box.Position = UDim2.fromOffset(x, top)
		end
		local boxWidth, boxHeight = toHalf(width), toHalf(bottom - top)
		if boxWidth ~= mark.BoxWidth or boxHeight ~= mark.BoxHeight then
			mark.BoxWidth, mark.BoxHeight = boxWidth, boxHeight
			box.Size = UDim2.fromOffset(width, bottom - top)
		end
	end
	if line and mark.Rank > DETAILED then
		showLine(mark, false)
	elseif line then
		showLine(mark, true)
		local to = Vector2.new(x, bottom)
		if to ~= mark.LineTo or view ~= mark.LineView then
			mark.LineTo, mark.LineView = to, view
			local start = Vector2.new(view.X / 2, view.Y)
			local along = to - start
			line.Position = UDim2.fromOffset(start.X + along.X / 2, start.Y + along.Y / 2)
			line.Size = UDim2.fromOffset(along.Magnitude, 1)
			line.Rotation = math.deg(math.atan2(along.Y, along.X))
		end
	end
end

--- Where the obstacles are, from the corner of the screen.
local function listObstacles(): { Placement.Area }
	local list: { Placement.Area } = {}
	for object in obstacles do
		-- AbsolutePosition starts below the top bar.
		local from = object.AbsolutePosition + GuiService:GetGuiInset()
		local to = from + object.AbsoluteSize
		table.insert(list, { Left = from.X, Top = from.Y, Right = to.X, Bottom = to.Y })
	end
	return list
end

local function draw(own: Layer, delta: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local view = camera.ViewportSize
	--- Pixels that a stud has at a distance of one stud.
	local focal = view.Y / 2 / math.tan(math.rad(camera.FieldOfView) / 2)
	local items: { Placement.Item } = {}
	local labelled: { Mark } = {}

	for _, mark in own.Order do
		local position = locate(mark)
		if not position then
			hide(mark)
			continue
		end
		local point = camera:WorldToViewportPoint(position)
		local isInView = point.Z > 0
			and point.X >= 0
			and point.X <= view.X
			and point.Y >= 0
			and point.Y <= view.Y
		if not isInView and not mark.Wants.Pointer then
			hide(mark)
			continue
		end

		local x, y = point.X, point.Y
		if isInView then
			local scale = focal / point.Z
			local top, bottom = y - mark.Up * scale, y + mark.Down * scale
			drawBox(mark, x, top, bottom, mark.Width * scale, view)
			y = top - LABEL_GAP
		else
			local edge, angle = findEdge(camera, position, view)
			x, y = edge.X, edge.Y + mark.ChipSize.Y / 2
			showBox(mark, false)
			showLine(mark, false)
			if mark.Arrow then
				(mark.Arrow :: any).Rotation = angle
			end
		end
		if mark.Chip then
			if mark.Points == isInView then
				mark.Points = not isInView;
				(mark.Arrow :: any).Visible = not isInView;
				(mark.Dot :: Frame).Visible = isInView
			end
			local item = mark.Item
			item.X, item.Y, item.AtEdge = x, y, not isInView
			item.Width, item.Height = mark.ChipSize.X, mark.ChipSize.Y
			table.insert(labelled, mark)
			table.insert(items, item)
		end
	end

	local places = Placement.solve(items, {
		Left = EDGE,
		Top = own.Top + EDGE,
		Right = view.X - EDGE,
		Bottom = view.Y - EDGE,
	}, listObstacles())
	local glide = if Device.ReducedMotion:get() then 1 else 1 - math.exp(-GLIDE * delta)
	for index, mark in labelled do
		local place, chip = places[index], mark.Chip :: Frame
		local shift = place.Y - items[index].Y
		mark.Shift = if mark.WasShown then mark.Shift + (shift - mark.Shift) * glide else shift
		mark.WasShown = not place.Hidden
		mark.More = place.More
		showChip(mark, not place.Hidden)
		local x, y = math.round(place.X), math.round(items[index].Y + mark.Shift)
		if x ~= mark.ChipX or y ~= mark.ChipY then
			mark.ChipX, mark.ChipY = x, y
			chip.Position = UDim2.fromOffset(x, y)
		end
	end
end

--------------------------------------------------------------------------------------------- requests

--- Makes marks match the requests for someone.
local function update(own: Layer, player: Player)
	if player == Players.LocalPlayer then
		return
	end
	local wants, note = merge(player.UserId)
	local mark = own.Marks[player.UserId]
	if not wants then
		remove(own, player.UserId)
		return
	end
	if mark then
		local same = true
		for _, key in { "Label", "Outline", "Box", "Line", "Condition", "Pointer" } do
			same = same and (mark.Wants :: any)[key] == (wants :: any)[key]
		end
		if same then
			mark.Note = note
			setText(mark.NoteLabel, note or "")
			return
		end
	end
	local rough, roughAt = if mark then mark.Rough else nil, if mark then mark.RoughAt else 0
	remove(own, player.UserId)

	local scope = own.Scope:Child()
	local new: Mark = {
		Player = player,
		Scope = scope,
		HighlightScope = scope:Child(),
		Wants = wants,
		Note = note,
		Color = State.value(colorOf(player)),
		Down = 3,
		Up = 2.5,
		Width = 4,
		Distance = math.huge,
		Rough = rough,
		RoughAt = roughAt,
		ChipSize = Vector2.zero,
		Shift = 0,
		More = 0,
		Rank = #own.Order + 1,
		WasShown = false,
		Item = { X = 0, Y = 0, Width = 0, Height = 0, AtEdge = false },
		-- As they are built.
		BoxShown = false,
		LineShown = false,
		ChipShown = false,
		Points = false,
	}
	build(new, own.Gui)
	own.Marks[player.UserId] = new
	table.insert(own.Order, new)
	refresh(new, own)
end

local function open(): Layer
	local scope = Scope.new()
	local own: Layer = {
		Scope = scope,
		Gui = New(scope, "ScreenGui", {
			Name = "KeystoneMarks",
			DisplayOrder = -1,
			-- The whole screen, which is what cameras go by.
			ScreenInsets = Enum.ScreenInsets.None,
			Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		}),
		Folder = New(scope, "Folder", { Name = "KeystoneMarks", Parent = Workspace }),
		Marks = {},
		Order = {},
		Turn = 0,
		Due = 0,
		Top = GuiService:GetGuiInset().Y,
	}
	scope:Connect(Players.PlayerAdded, function(player: Player)
		update(own, player)
	end)
	scope:Connect(Players.PlayerRemoving, function(player: Player)
		remove(own, player.UserId)
	end)
	scope:Connect(RunService.PreRender, function(delta: number)
		takeTurns(own, delta)
		draw(own, delta)
	end)
	return own
end

local function updateEveryone()
	if next(requests) == nil then
		if layer then
			layer.Scope:Destroy()
			layer = nil
		end
		return
	end
	local own = layer or open()
	layer = own
	for _, player in Players:GetPlayers() do
		update(own, player)
	end
end

--- Marks people until the returned handle is removed.
function Marks.Add(request: Request): Handle
	request = table.clone(request)
	requests[request] = true
	updateEveryone()
	return {
		SetNote = function(userId: number, text: string?)
			local notes = request.Notes or {}
			request.Notes = notes
			local player = Players:GetPlayerByUserId(userId)
			if notes[userId] ~= text then
				notes[userId] = text :: any
				local own = layer
				if own and player and requests[request] then
					update(own, player)
				end
			end
		end,
		SetHidden = function(userIds: { number })
			request.Hidden = userIds
			updateEveryone()
		end,
		Remove = function()
			requests[request] = nil
			updateEveryone()
		end,
	}
end

--- Keeps pointers off something on the screen. Returns a function that ends it.
function Marks.Avoid(object: GuiObject): () -> ()
	obstacles[object] = true
	return function()
		obstacles[object] = nil
	end
end

--- Takes in where people roughly are, as the server sends it for those who may not be loaded.
function Marks.SetPositions(positions: { { UserId: number, Position: Vector3 } })
	local own = layer
	for _, entry in positions do
		local mark = if own then own.Marks[entry.UserId] else nil
		if mark then
			mark.Rough, mark.RoughAt = entry.Position, os.clock()
		end
	end
end

return Marks
