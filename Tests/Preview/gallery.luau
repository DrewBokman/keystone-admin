--[[
	Writes a snapshot that exercises every painter feature:

		lune run Tests/Preview/gallery.luau gallery.json && node Tests/Preview/render.mjs gallery.json

	Look at the PNG after changing the painter. Each cell is labelled with the Roblox feature it shows.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Harness = require("../Harness")
local Stage = require("./stage")

local types = Harness.types
local Color3, ColorSequence, NumberSequence = types.Color3, types.ColorSequence, types.NumberSequence
local ColorSequenceKeypoint = types.ColorSequenceKeypoint
local Enum, Font = types.Enum, types.Font
local UDim, UDim2, Vector2 = types.UDim, types.UDim2, types.Vector2

local stage = Stage(Vector2.new(1280, 720))
local rgb = Color3.fromRGB

local function font(weight: string, family: string?): any
	return Font.new(
		`rbxasset://fonts/families/{family or "BuilderSans"}.json`,
		(Enum.FontWeight :: any)[weight],
		Enum.FontStyle.Normal
	)
end

local make = stage.make

local function frame(props: { [string]: any }, children: { any }?): any
	props.BorderSizePixel = props.BorderSizePixel or 0
	return make("Frame", props, children)
end

local function label(text: string, props: { [string]: any }?, children: { any }?): any
	local merged: { [string]: any } = {
		Text = text,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		TextColor3 = rgb(236, 238, 244),
		FontFace = font("Medium"),
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for name, value in props or {} do
		merged[name] = value
	end
	return make("TextLabel", merged, children)
end

local function corner(radius: number): any
	return make("UICorner", { CornerRadius = UDim.new(0, radius) })
end

local function list(horizontal: boolean, gap: number, props: { [string]: any }?): any
	local merged: { [string]: any } = {
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}
	for name, value in props or {} do
		merged[name] = value
	end
	return make("UIListLayout", merged)
end

local function pad(x: number, y: number): any
	return make("UIPadding", {
		PaddingLeft = UDim.new(0, x),
		PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y),
		PaddingBottom = UDim.new(0, y),
	})
end

local function fade(from: any, to: any, rotation: number?, alphaFrom: number?, alphaTo: number?): any
	return make("UIGradient", {
		Color = ColorSequence.new(from, to),
		Transparency = NumberSequence.new(alphaFrom or 0, alphaTo or 0),
		Rotation = rotation or 0,
	})
end

local BLUE, PINK = rgb(74, 124, 255), rgb(255, 92, 170)

local function cell(title: string, content: { any }): any
	local children = {
		corner(10),
		label(title, {
			Size = UDim2.new(1, -16, 0, 12),
			Position = UDim2.fromOffset(8, 6),
			TextSize = 12,
			TextColor3 = rgb(150, 156, 172),
		}),
		frame({
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -24, 1, -36),
		}, content),
	}
	return frame({ BackgroundColor3 = rgb(24, 26, 33), BackgroundTransparency = 0.12 }, children)
end

local function swatch(x: number, props: { [string]: any }?, children: { any }?): any
	local merged: { [string]: any } = {
		Size = UDim2.fromOffset(52, 44),
		Position = UDim2.fromOffset(x, 8),
		BackgroundColor3 = BLUE,
	}
	for name, value in props or {} do
		merged[name] = value
	end
	return frame(merged, children)
end

local function stroke(position: string, props: { [string]: any }?): any
	local merged: { [string]: any } = {
		Color = rgb(255, 255, 255),
		Thickness = 4,
		Transparency = 0.4,
		BorderStrokePosition = (Enum.BorderStrokePosition :: any)[position],
	}
	for name, value in props or {} do
		merged[name] = value
	end
	return make("UIStroke", merged)
end

local rows = {}
for index = 1, 9 do
	table.insert(
		rows,
		label(`Row {index}`, {
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = index,
			BackgroundTransparency = if index % 2 == 0 then 1 else 0.85,
			BackgroundColor3 = rgb(255, 255, 255),
		})
	)
end

local cells = {
	cell("UICorner: 8, pill, single corners, border", {
		swatch(0, nil, { corner(8) }),
		swatch(
			62,
			{ Size = UDim2.fromOffset(52, 24) },
			{ make("UICorner", { CornerRadius = UDim.new(0.5, 0) }) }
		),
		swatch(124, nil, {
			make("UICorner", {
				TopLeftRadius = UDim.new(0, 0),
				TopRightRadius = UDim.new(0, 20),
				BottomRightRadius = UDim.new(0, 0),
				BottomLeftRadius = UDim.new(0, 20),
			}),
		}),
		swatch(186, { BorderSizePixel = 3, BorderColor3 = PINK }),
	}),
	cell("UIStroke: outer, centre, inner, square, gradient", {
		swatch(4, nil, { corner(8), stroke("Outer") }),
		swatch(66, nil, { corner(8), stroke("Center") }),
		swatch(128, nil, { corner(8), stroke("Inner") }),
		swatch(190, { Size = UDim2.fromOffset(34, 44) }, {
			stroke("Outer", { LineJoinMode = Enum.LineJoinMode.Miter }),
		}),
		swatch(238, { BackgroundTransparency = 1, Size = UDim2.fromOffset(34, 44) }, {
			corner(8),
			make("UIStroke", { Color = rgb(255, 255, 255), Thickness = 2 }, { fade(BLUE, PINK, 90) }),
		}),
	}),
	cell("UIGradient: 0, 45, alpha, offset, radial", {
		swatch(0, { BackgroundColor3 = rgb(255, 255, 255) }, { fade(BLUE, PINK) }),
		swatch(58, { BackgroundColor3 = rgb(255, 255, 255) }, { fade(BLUE, PINK, 45) }),
		swatch(116, { BackgroundColor3 = rgb(255, 255, 255) }, { fade(BLUE, PINK, 90, 0, 1) }),
		swatch(174, { BackgroundColor3 = rgb(255, 255, 255) }, {
			make("UIGradient", { Color = ColorSequence.new(BLUE, PINK), Offset = Vector2.new(0.4, 0) }),
		}),
		swatch(232, { BackgroundColor3 = rgb(255, 255, 255), Size = UDim2.fromOffset(44, 44) }, {
			make("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, PINK),
					ColorSequenceKeypoint.new(0.6, BLUE),
					ColorSequenceKeypoint.new(1, rgb(20, 20, 40)),
				}),
				Type = (Enum :: any).GradientType.Radial,
			}),
		}),
	}),
	cell("UIShadow: soft, offset, inset, text", {
		swatch(8, { BackgroundColor3 = rgb(60, 66, 84) }, {
			corner(10),
			make(
				"UIShadow",
				{ BlurRadius = UDim.new(0, 18), Transparency = 0.2, Offset = UDim2.fromOffset(0, 6) }
			),
		}),
		swatch(78, { BackgroundTransparency = 0.6 }, {
			corner(10),
			make("UIShadow", {
				BlurRadius = UDim.new(0, 6),
				Color = PINK,
				Spread = UDim2.fromOffset(3, 3),
				ShowBehindParent = false,
			}),
		}),
		swatch(148, { BackgroundColor3 = rgb(200, 204, 214) }, {
			corner(10),
			make("UIShadow", { BlurRadius = UDim.new(0, 12), Inset = true, Transparency = 0.2 }),
		}),
		label(
			"Glow",
			{ Position = UDim2.fromOffset(214, 8), Size = UDim2.fromOffset(70, 44), TextSize = 24 },
			{
				make("UIShadow", {
					Mode = (Enum :: any).ApplyShadowMode.Text,
					BlurRadius = UDim.new(0, 10),
					Color = BLUE,
				}),
			}
		),
	}),
	cell("Text: weights and mono", {
		list(false, 2),
		label("Regular 0123 Medium", { AutomaticSize = Enum.AutomaticSize.XY, FontFace = font("Regular") }),
		label("Bold  AVAwaTo.", { AutomaticSize = Enum.AutomaticSize.XY, FontFace = font("Bold") }),
		label(
			":ban all 1d \u{2014} mono",
			{ AutomaticSize = Enum.AutomaticSize.XY, FontFace = font("Regular", "RobotoMono") }
		),
	}),
	cell("RichText", {
		label(
			'<b>Bold</b> <i>it</i> <u>under</u> <s>strike</s> <font color="#ff5caa">pink</font> <mark color="#4a7cff" transparency="0.4">mark</mark>'
				.. ' <stroke color="rgb(0,0,0)" thickness="2">stroke</stroke> <font size="22">big</font> <sc>Small</sc> 5 &lt; 6',
			{ Size = UDim2.fromScale(1, 1), RichText = true, TextWrapped = true, LineHeight = 1.1 }
		),
	}),
	cell("Alignment, truncation, gradient, stroke", {
		list(false, 3),
		label("A long line that is cut at the end of a word", {
			Size = UDim2.new(0.7, 0, 0, 18),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}),
		label("Right", { Size = UDim2.new(1, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Right }),
		label("GRADIENT TEXT", {
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 22),
			TextSize = 22,
			TextColor3 = rgb(255, 255, 255),
			FontFace = font("ExtraBold"),
		}, { fade(BLUE, PINK), make("UIStroke", { Thickness = 1.5, Color = rgb(0, 0, 0) }) }),
	}),
	cell("Images: thumbnail, missing asset", {
		make("ImageLabel", {
			Image = "rbxthumb://type=AvatarHeadShot&id=261&w=48&h=48",
			Size = UDim2.fromOffset(48, 48),
			BackgroundColor3 = rgb(50, 54, 68),
			BorderSizePixel = 0,
		}, { make("UICorner", { CornerRadius = UDim.new(1, 0) }) }),
		make("ImageLabel", {
			Image = "rbxassetid://123456789",
			Size = UDim2.fromOffset(60, 40),
			Position = UDim2.fromOffset(64, 4),
			BackgroundTransparency = 1,
		}),
		make("ImageLabel", {
			Image = "rbxassetid://5",
			Size = UDim2.fromOffset(16, 16),
			Position = UDim2.fromOffset(140, 16),
			BackgroundTransparency = 1,
		}),
	}),
	cell("CanvasGroup 50 %, rotation, clipping", {
		make("CanvasGroup", {
			Size = UDim2.fromOffset(70, 48),
			BackgroundColor3 = BLUE,
			GroupTransparency = 0.5,
		}, { corner(12), frame({ Size = UDim2.fromOffset(40, 60), BackgroundColor3 = PINK }) }),
		frame({
			Size = UDim2.fromOffset(44, 30),
			Position = UDim2.fromOffset(98, 10),
			Rotation = 20,
			BackgroundColor3 = BLUE,
		}, {
			label("20\u{b0}", { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center }),
		}),
		frame({
			Size = UDim2.fromOffset(60, 44),
			Position = UDim2.fromOffset(170, 4),
			BackgroundColor3 = rgb(60, 66, 84),
			ClipsDescendants = true,
		}, {
			frame({
				Size = UDim2.fromOffset(60, 60),
				Position = UDim2.fromOffset(30, 20),
				BackgroundColor3 = PINK,
			}, {
				corner(30),
			}),
		}),
	}),
	cell("ScrollingFrame, ZIndex -1 / 1 / 2", {
		make("ScrollingFrame", {
			Size = UDim2.new(0.5, 0, 1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasPosition = Vector2.new(0, 34),
			ScrollBarThickness = 4,
			ScrollBarImageColor3 = rgb(200, 205, 220),
			VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		}, { list(false, 2), table.unpack(rows) }),
		swatch(170, { ZIndex = 2 }, {
			swatch(-14, { ZIndex = -1, BackgroundColor3 = PINK, Position = UDim2.fromOffset(-14, -6) }),
		}),
		swatch(
			200,
			{ ZIndex = 1, BackgroundColor3 = rgb(110, 220, 160), Position = UDim2.fromOffset(200, 18) }
		),
	}),
	cell("TextBox: placeholder, caret", {
		list(false, 6),
		make("TextBox", {
			Text = "",
			PlaceholderText = "Search commands\u{2026}",
			PlaceholderColor3 = rgb(130, 136, 152),
			Size = UDim2.new(1, 0, 0, 24),
			FontFace = font("Regular"),
			TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundColor3 = rgb(40, 43, 54),
			BorderSizePixel = 0,
		}, { corner(6), pad(8, 0) }),
		make("TextBox", {
			Text = "kick Builder",
			CursorPosition = 5,
			Size = UDim2.new(1, 0, 0, 24),
			FontFace = font("Regular", "RobotoMono"),
			TextSize = 16,
			TextColor3 = rgb(236, 238, 244),
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundColor3 = rgb(40, 43, 54),
			BorderSizePixel = 0,
		}, {
			corner(6),
			pad(8, 0),
			stroke("Outer", {
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				Color = BLUE,
				Thickness = 1.5,
				Transparency = 0,
			}),
		}),
	}),
	cell("Flex row, chips, UIScale", {
		frame({ Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1 }, {
			list(true, 6),
			frame({ Size = UDim2.fromOffset(22, 22), BackgroundColor3 = PINK }, { corner(6) }),
			frame({ Size = UDim2.fromOffset(0, 22), BackgroundColor3 = rgb(60, 66, 84) }, {
				corner(6),
				make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }),
			}),
			label("Kick", {
				Size = UDim2.fromOffset(0, 22),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundTransparency = 0,
				BackgroundColor3 = BLUE,
			}, { corner(6), pad(10, 0) }),
		}),
		label("Scale 1.5", {
			Position = UDim2.fromOffset(0, 28),
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 0.3,
			BackgroundColor3 = BLUE,
			TextSize = 14,
		}, { corner(4), pad(6, 2), make("UIScale", { Scale = 1.5 }) }),
	}),
}
for index, item in cells do
	item.LayoutOrder = index
end

local gui = make("ScreenGui", { Name = "Gallery", ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, {
	frame({ Name = "Grid", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, {
		pad(20, 10),
		make("UIGridLayout", {
			CellSize = UDim2.fromOffset(303, 116),
			CellPadding = UDim2.fromOffset(9, 9),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
		table.unpack(cells),
	}),
})
stage.show(gui)

local output = process.args[1] or "gallery.json"
fs.writeFile(output, serde.encode("json", stage.client:snapshotGui()))
print(output)
