--[[
	Hand-computed checks of the layout engine against documented Roblox behaviour.

	Text uses RobotoMono, whose glyphs all advance 1229 / 2701 of the TextSize: 9.1004 px at TextSize 20.
]]

local FontMetrics = require("./Harness/FontMetrics")
local Harness = require("./Harness")
local Layout = require("./Harness/Layout")
local Stage = require("./Preview/stage")

local types = Harness.types
local Enum, Font = types.Enum, types.Font
local UDim, UDim2, Vector2 = types.UDim, types.UDim2, types.Vector2
local test = Harness.test

-- 1000 x 600 below the topbar
local stage = Stage(Vector2.new(1000, 658))
local make = stage.make

local mono =
	Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)
local sans =
	Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

--- Lays `children` out inside a 400 x 300 frame at the origin of a default ScreenGui and returns the frame.
local function host(children: { any }, props: { [string]: any }?): any
	local merged: { [string]: any } = { Size = UDim2.fromOffset(400, 300) }
	for name, value in props or {} do
		merged[name] = value
	end
	local frame = make("Frame", merged, children)
	stage.show(make("ScreenGui", nil, { frame }))
	return frame
end

local function box(w: number, h: number, props: { [string]: any }?, children: { any }?): any
	local merged: { [string]: any } = { Size = UDim2.fromOffset(w, h) }
	for name, value in props or {} do
		merged[name] = value
	end
	return make("Frame", merged, children)
end

local function label(text: string, props: { [string]: any }?, children: { any }?): any
	local merged: { [string]: any } = { Text = text, FontFace = mono, TextSize = 20 }
	for name, value in props or {} do
		merged[name] = value
	end
	return make("TextLabel", merged, children)
end

local function near(actual: number, expected: number, what: string)
	if math.abs(actual - expected) > 0.02 then
		error(`{what}: expected {expected}, got {actual}`, 3)
	end
end

local function rect(inst: any, x: number, y: number, w: number, h: number)
	local position, size = inst.AbsolutePosition, inst.AbsoluteSize
	local actual = `({position.X}, {position.Y}, {size.X}, {size.Y})`
	if
		math.abs(position.X - x) > 0.02
		or math.abs(position.Y - y) > 0.02
		or math.abs(size.X - w) > 0.02
		or math.abs(size.Y - h) > 0.02
	then
		error(`expected ({x}, {y}, {w}, {h}), got {actual}`, 2)
	end
end

local function layout(props: { [string]: any }?): any
	local merged: { [string]: any } = { SortOrder = Enum.SortOrder.LayoutOrder }
	for name, value in props or {} do
		merged[name] = value
	end
	return make("UIListLayout", merged)
end

-- Screen insets and plain UDim2 ---------------------------------------------------------------------------------

test("ScreenGui insets", function()
	local safe, full =
		make("ScreenGui"), make("ScreenGui", { ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets })
	local legacy = make("ScreenGui", { IgnoreGuiInset = true })
	stage.show(safe, full, legacy)
	rect(safe, 0, 0, 1000, 600)
	rect(full, 0, -58, 1000, 658)
	rect(legacy, 0, -58, 1000, 658)
end)

test("scale, offset and anchor point", function()
	local child = make("Frame", {
		Size = UDim2.new(0.5, 10, 0, 40),
		Position = UDim2.new(1, -5, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
	})
	host({ child })
	rect(child, 185, 130, 210, 40)
end)

test("SizeConstraint RelativeYY makes both axes relative to the height", function()
	local child =
		make("Frame", { Size = UDim2.fromScale(0.5, 0.5), SizeConstraint = Enum.SizeConstraint.RelativeYY })
	host({ child })
	rect(child, 0, 0, 150, 150)
end)

test("UIPadding shrinks the area children are scaled and positioned in", function()
	local child = make("Frame", { Size = UDim2.fromScale(1, 1) })
	local corner = box(10, 10, { Position = UDim2.fromScale(1, 1), AnchorPoint = Vector2.new(1, 1) })
	host({
		make("UIPadding", {
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 20),
			PaddingTop = UDim.new(0.1, 0),
			PaddingBottom = UDim.new(0, 5),
		}),
		child,
		corner,
	})
	rect(child, 10, 30, 370, 265)
	rect(corner, 370, 285, 10, 10)
end)

test("Folders are transparent to positioning and invisible to layouts", function()
	local nested = make("Frame", { Size = UDim2.fromScale(1, 0.5) })
	local listed = box(50, 50)
	host({ layout(), make("Folder", nil, { nested }), listed })
	rect(nested, 0, 0, 400, 150)
	rect(listed, 0, 0, 50, 50)
end)

-- UIListLayout --------------------------------------------------------------------------------------------------

test("list: order, padding, hidden items, AbsoluteContentSize", function()
	local a, b, c =
		box(30, 20, { LayoutOrder = 2 }), box(40, 20, { LayoutOrder = 1 }), box(50, 20, { LayoutOrder = 1 })
	local hidden = box(10, 100, { Visible = false })
	local list = layout({ Padding = UDim.new(0, 5) })
	host({ list, a, hidden, b, c })
	rect(b, 0, 0, 40, 20)
	rect(c, 0, 25, 50, 20)
	rect(a, 0, 50, 30, 20)
	near(list.AbsoluteContentSize.X, 50, "content width")
	near(list.AbsoluteContentSize.Y, 70, "content height")
end)

test("list: SortOrder.Name is the default", function()
	local a, b = box(10, 10, { Name = "B" }), box(10, 10, { Name = "A" })
	host({ make("UIListLayout"), a, b })
	rect(b, 0, 0, 10, 10)
	rect(a, 0, 10, 10, 10)
end)

test("list: alignment ignores Position and AnchorPoint", function()
	local a = box(100, 20, { Position = UDim2.fromOffset(99, 99), AnchorPoint = Vector2.new(1, 1) })
	local b = box(50, 40)
	host({
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 10),
		}),
		a,
		b,
	})
	rect(a, 240, 140, 100, 20)
	rect(b, 350, 130, 50, 40)
end)

test("list: overflowing centred content spills over both sides", function()
	local a = box(500, 10)
	host({ layout({ HorizontalAlignment = Enum.HorizontalAlignment.Center }), a })
	rect(a, -50, 0, 500, 10)
end)

test("list: wrapping", function()
	local a, b, c = box(180, 20), box(180, 30), box(180, 10)
	host({
		layout({ FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 10) }),
		a,
		b,
		c,
	})
	rect(a, 0, 0, 180, 20)
	rect(b, 190, 0, 180, 30)
	rect(c, 0, 40, 180, 10)
end)

test("flex: Fill grows equally, SpaceBetween spreads", function()
	local a, b = box(100, 10), box(50, 10)
	host({
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalFlex = Enum.UIFlexAlignment.Fill,
			Padding = UDim.new(0, 10),
		}),
		a,
		b,
	})
	rect(a, 0, 0, 220, 10)
	rect(b, 230, 0, 170, 10)

	local c, d, e = box(50, 10), box(50, 10), box(50, 10)
	host({
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalFlex = Enum.UIFlexAlignment.SpaceBetween,
		}),
		c,
		d,
		e,
	})
	rect(d, 175, 0, 50, 10)
	rect(e, 350, 0, 50, 10)
end)

test("flex: UIFlexItem Fill takes the rest of the row, a clamped sibling gives its share back", function()
	local fixed = box(60, 10)
	local fill = box(0, 10, nil, { make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }) })
	local capped = box(0, 10, nil, {
		make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }),
		make("UISizeConstraint", { MaxSize = Vector2.new(40, 100) }),
	})
	host({
		layout({ FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10) }),
		fixed,
		fill,
		capped,
	})
	rect(fill, 70, 0, 280, 10)
	rect(capped, 360, 0, 40, 10)
end)

test("flex: Shrink is weighted by size", function()
	local a = box(400, 10, nil, { make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Shrink }) })
	local b = box(200, 10, nil, { make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Shrink }) })
	host({ layout({ FillDirection = Enum.FillDirection.Horizontal }), a, b })
	rect(a, 0, 0, 266.67, 10)
	rect(b, 266.67, 0, 133.33, 10)
end)

test("flex: cross axis Fill stretches a vertical list, wrapped text reflows at the new width", function()
	-- 30 characters are 273.01 px on one line, so they need two lines in 200 px.
	local text =
		label("aaaaaaaaaaaaaa bbbbbbbbbbbbbbb", { TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })
	local after = box(10, 10)
	host(
		{ layout({ HorizontalFlex = Enum.UIFlexAlignment.Fill }), text, after },
		{ Size = UDim2.fromOffset(200, 300) }
	)
	rect(text, 0, 0, 200, 40)
	rect(after, 0, 40, 200, 10)
end)

test("ItemLineAlignment.Stretch matches the tallest item of the line", function()
	local tall, short = box(10, 80), box(10, 10)
	host({
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			ItemLineAlignment = Enum.ItemLineAlignment.Stretch,
		}),
		tall,
		short,
	})
	rect(short, 10, 0, 10, 80)
end)

test("any cross axis flex makes Automatic alignment stretch", function()
	local tall, short = box(10, 80), box(10, 10)
	host({
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalFlex = Enum.UIFlexAlignment.SpaceEvenly,
		}),
		tall,
		short,
	})
	rect(tall, 0, 110, 10, 80)
	rect(short, 10, 110, 10, 80)
end)

test("constraints on an item override its layout", function()
	local square = box(0, 0, nil, { make("UIAspectRatioConstraint", { AspectRatio = 1 }) })
	host({ make("UIGridLayout", { CellSize = UDim2.fromOffset(100, 50) }), square })
	rect(square, 0, 0, 50, 50)
end)

-- Other layouts and constraints ---------------------------------------------------------------------------------

test("grid: cells per row, partial last row, centred", function()
	local cells = {}
	for index = 1, 5 do
		cells[index] = box(1, 1, { LayoutOrder = index })
	end
	local grid = make("UIGridLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		CellSize = UDim2.fromOffset(100, 50),
		CellPadding = UDim2.fromOffset(10, 5),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	})
	host({ grid, table.unpack(cells) })
	-- 3 * 100 + 2 * 10 = 320 fits into 400, a fourth cell does not.
	rect(cells[1], 40, 0, 100, 50)
	rect(cells[3], 260, 0, 100, 50)
	rect(cells[4], 40, 55, 100, 50)
	near(grid.AbsoluteContentSize.X, 320, "content width")
	near(grid.AbsoluteContentSize.Y, 105, "content height")
end)

test("page layout shows the current page and lines the others up beside it", function()
	local a, b =
		make("Frame", { Size = UDim2.fromScale(1, 1) }), make("Frame", { Size = UDim2.fromScale(1, 1) })
	host({ make("UIPageLayout", { Padding = UDim.new(0, 20), SortOrder = Enum.SortOrder.LayoutOrder }), a, b })
	rect(a, 0, 0, 400, 300)
	rect(b, 420, 0, 400, 300)
end)

test("UIAspectRatioConstraint fits inside the size", function()
	local wide = box(200, 200, nil, { make("UIAspectRatioConstraint", { AspectRatio = 2 }) })
	local tall = box(200, 200, nil, { make("UIAspectRatioConstraint", { AspectRatio = 0.5 }) })
	host({ wide, tall })
	rect(wide, 0, 0, 200, 100)
	rect(tall, 0, 0, 100, 200)
end)

test("UISizeConstraint clamps before the anchor point applies", function()
	local child = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
	}, { make("UISizeConstraint", { MaxSize = Vector2.new(100, 80) }) })
	host({ child })
	rect(child, 150, 110, 100, 80)
end)

test("UIScale scales size and contents around the anchor, not the position", function()
	local inner = box(20, 10, { Position = UDim2.fromOffset(10, 10) })
	local full = make("Frame", { Size = UDim2.fromScale(1, 1) })
	local scaled = box(
		100,
		50,
		{ Position = UDim2.fromOffset(200, 100), AnchorPoint = Vector2.new(0.5, 0.5) },
		{
			make("UIScale", { Scale = 2 }),
			inner,
			full,
		}
	)
	host({ scaled })
	rect(scaled, 100, 50, 200, 100)
	rect(inner, 120, 70, 40, 20)
	rect(full, 100, 50, 200, 100)
end)

test("UIScale in a list takes up the scaled size", function()
	local a, b = box(100, 40, nil, { make("UIScale", { Scale = 0.5 }) }), box(10, 10)
	host({ layout(), a, b })
	rect(a, 0, 0, 50, 20)
	rect(b, 0, 20, 10, 10)
end)

test("UIScale below a ScreenGui scales offsets only", function()
	local offset, full = box(100, 100), make("Frame", { Size = UDim2.fromScale(1, 1) })
	local gui = make("ScreenGui", nil, { make("UIScale", { Scale = 1.5 }), offset, full })
	stage.show(gui)
	rect(gui, 0, 0, 1000, 600)
	rect(offset, 0, 0, 150, 150)
	rect(full, 0, 0, 1000, 600)
end)

test("rotation accumulates and does not move AbsolutePosition", function()
	local inner = box(10, 10, { Rotation = 15, Position = UDim2.fromOffset(5, 5) })
	local outer = box(100, 100, { Rotation = 30 }, { inner })
	host({ outer })
	rect(inner, 5, 5, 10, 10)
	near(inner.AbsoluteRotation, 45, "AbsoluteRotation")
end)

-- AutomaticSize -------------------------------------------------------------------------------------------------

test("automatic size: Size is the minimum, padding is added", function()
	local child = box(50, 20)
	local auto = box(80, 0, { AutomaticSize = Enum.AutomaticSize.XY }, {
		make(
			"UIPadding",
			{ PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6) }
		),
		child,
	})
	host({ auto })
	rect(auto, 0, 0, 80, 26)
	rect(child, 8, 6, 50, 20)
end)

test("automatic size: scale-sized children follow the result without contributing", function()
	local wide = box(120, 20)
	local bar = make("Frame", { Size = UDim2.new(1, 0, 0, 4) })
	local auto = box(0, 0, { AutomaticSize = Enum.AutomaticSize.XY }, { layout(), wide, bar })
	host({ auto })
	rect(auto, 0, 0, 120, 24)
	rect(bar, 0, 20, 120, 4)
end)

test("automatic size: nested lists and text", function()
	-- Row: 5 characters = 45.50 -> 46 px, plus 10 gap, plus 16 icon.
	local text = label("abcde", { AutomaticSize = Enum.AutomaticSize.XY })
	local icon = box(16, 16)
	local row = box(0, 0, { AutomaticSize = Enum.AutomaticSize.XY }, {
		layout({
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 10),
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}),
		text,
		icon,
	})
	local below = box(30, 30)
	local column = box(0, 0, { AutomaticSize = Enum.AutomaticSize.XY }, {
		layout({ Padding = UDim.new(0, 4) }),
		row,
		below,
	})
	host({ column })
	rect(text, 0, 0, 46, 20)
	rect(icon, 56, 2, 16, 16)
	rect(row, 0, 0, 72, 20)
	rect(below, 0, 24, 30, 30)
	rect(column, 0, 0, 72, 54)
end)

test("automatic height of wrapped text at a scale width inside an automatic parent", function()
	-- 380 px hold 41 characters. 30 + space + 30 therefore needs two lines.
	local text = label(string.rep("a", 30) .. " " .. string.rep("b", 30), {
		Size = UDim2.fromScale(1, 0),
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		LineHeight = 1.2,
	})
	local parent = make("Frame", { Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y }, {
		make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
		text,
	})
	host({ parent })
	rect(text, 10, 0, 380, 48)
	rect(parent, 0, 0, 400, 48)
end)

test("automatic text width wraps at UISizeConstraint.MaxSize", function()
	-- 100 px hold 10 characters.
	local text = label("aaaaa bbbbb", { TextWrapped = true, AutomaticSize = Enum.AutomaticSize.XY }, {
		make("UISizeConstraint", { MaxSize = Vector2.new(100, math.huge) }),
	})
	host({ text })
	rect(text, 0, 0, 46, 40)
end)

test("text padding insets the text and adds to its automatic size", function()
	local text = label("abc", { AutomaticSize = Enum.AutomaticSize.XY }, {
		make(
			"UIPadding",
			{ PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), PaddingTop = UDim.new(0, 2) }
		),
	})
	host({ text })
	rect(text, 0, 0, 38, 22)
	near(text.TextBounds.X, 28, "TextBounds.X")
end)

-- ScrollingFrame ------------------------------------------------------------------------------------------------

test("scrolling frame: automatic canvas, inset bar, clamped CanvasPosition", function()
	local rows = {}
	for index = 1, 10 do
		rows[index] = make("Frame", { Size = UDim2.new(1, 0, 0, 50), LayoutOrder = index })
	end
	local scroll = make("ScrollingFrame", {
		Size = UDim2.fromOffset(200, 300),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		CanvasPosition = Vector2.new(0, 1000),
	}, { layout(), table.unpack(rows) })
	host({ scroll })
	near(scroll.AbsoluteWindowSize.X, 194, "window width")
	near(scroll.AbsoluteCanvasSize.Y, 500, "canvas height")
	near(scroll.CanvasPosition.Y, 200, "clamped position")
	rect(rows[1], 0, -200, 194, 50)
end)

test("scrolling frame: no inset while everything fits, scale uses the window", function()
	local child = make("Frame", { Size = UDim2.fromScale(1, 1) })
	local scroll = make("ScrollingFrame", {
		Size = UDim2.fromOffset(200, 300),
		CanvasSize = UDim2.new(),
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
	}, { child })
	host({ scroll })
	rect(child, 0, 0, 200, 300)
end)

-- Text ----------------------------------------------------------------------------------------------------------

local function spec(text: string, props: { [string]: any }?): any
	local merged: any = { text = text, family = "RobotoMono", weight = 400, style = "Normal", size = 20 }
	for name, value in props or {} do
		merged[name] = value
	end
	return merged
end

local function linesOf(result: any): string
	local lines = {}
	for _, line in result.lines do
		local text = ""
		for _, run in line.runs do
			text ..= run.text
		end
		table.insert(lines, text)
	end
	return table.concat(lines, "|")
end

test("TextSize is the line height; bounds are rounded up", function()
	local bounds = Layout.measureText("hello", mono, 20, nil, false, 1)
	near(bounds.X, 46, "width")
	near(bounds.Y, 20, "height")
	near(Layout.measureText("a\nbb", mono, 20, nil, false, 1.5).Y, 60, "two lines at LineHeight 1.5")
	near(FontMetrics.fromFont(sans).emPerSize, 1000 / 1200, "em per TextSize")
end)

test("a weight the family lacks resolves the way Roblox does", function()
	near(FontMetrics.resolve("BuilderSans", 600, "Normal").weight, 600, "SemiBold")
	near(FontMetrics.resolve("BuilderSans", 200, "Normal").weight, 100, "ExtraLight")
	near(FontMetrics.resolve("BuilderSans", 900, "Normal").weight, 800, "Heavy")
	near(FontMetrics.resolve("RobotoMono", 800, "Normal").weight, 700, "RobotoMono ExtraBold")
end)

test("wrapping breaks at spaces, then inside words", function()
	assert(linesOf(Layout.layoutText(spec("aaa bbb ccc", { wrapWidth = 70 }))) == "aaa bbb|ccc")
	local split = Layout.layoutText(spec("aa bbbbbbbbb", { wrapWidth = 50 }))
	assert(linesOf(split) == "aa|bbbbb|bbbb", linesOf(split))
	assert(split.fits == false)
end)

test("wrapped lines that do not fit vertically are not drawn", function()
	local result = Layout.layoutText(spec("aaa bbb ccc", { wrapWidth = 30, boxWidth = 30, boxHeight = 45 }))
	assert(linesOf(result) == "aaa|bbb", linesOf(result))
	assert(result.fits == false)
end)

test("rich text: tags do not count, entities decode, sizes apply", function()
	near(Layout.measureText("<b>ab</b>c &lt;", mono, 20, nil, true, 1).X, 46, "width")
	near(Layout.measureText('a<font size="40">b</font>', mono, 20, nil, true, 1).Y, 40, "height")
	near(Layout.measureText("a<br/>b", mono, 20, nil, true, 1).Y, 40, "br")
end)

test("rich text: malformed markup is shown raw", function()
	assert(Layout.parseRichText("a < b") == nil)
	assert(Layout.parseRichText("<b>a</i>") == nil)
	assert(Layout.parseRichText("<b>a") == nil)
	assert(Layout.parseRichText("<blink>a</blink>") == nil)
	near(Layout.measureText("<b>ab", mono, 20, nil, true, 1).X, 46, "raw width")
end)

test("truncation leaves room for the ellipsis", function()
	local result =
		Layout.layoutText(spec("aaaaaaaaaaaa", { boxWidth = 50, boxHeight = 20, truncate = "AtEnd" }))
	assert(linesOf(result) == "aaaa…", linesOf(result))
	local words = spec("aaa bbbbbbb", { boxWidth = 70, boxHeight = 20, truncate = "AtEnd" })
	assert(linesOf(Layout.layoutText(words)) == "aaa…")
	words.truncate = "SplitWord"
	assert(linesOf(Layout.layoutText(words)) == "aaa bb…")
end)

test("TextScaled picks the largest size that fits, capped at 100 and by UITextSizeConstraint", function()
	-- 10 characters in 200 px: 200 / 10 / 0.45502 = 43.9.
	near(
		Layout.layoutText(spec("aaaaaaaaaa", { scaled = true, boxWidth = 200, boxHeight = 60 })).size,
		43,
		"width"
	)
	near(Layout.layoutText(spec("a", { scaled = true, boxWidth = 900, boxHeight = 30 })).size, 30, "height")
	near(Layout.layoutText(spec("a", { scaled = true, boxWidth = 900, boxHeight = 900 })).size, 100, "cap")
	near(
		Layout.layoutText(spec("a", { scaled = true, boxWidth = 900, boxHeight = 900, maxSize = 18 })).size,
		18,
		"constraint"
	)
end)

test("an empty TextBox measures its placeholder", function()
	local input = make("TextBox", {
		Text = "",
		PlaceholderText = "abcde",
		FontFace = mono,
		TextSize = 20,
		AutomaticSize = Enum.AutomaticSize.XY,
	})
	host({ input })
	rect(input, 0, 0, 46, 20)
end)

Harness.finish()
