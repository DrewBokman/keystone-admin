--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local root = script.Parent.Parent
local Limits = require(root.Shared.Limits)
local post, posted = root:WaitForChild("Post") :: RemoteFunction, root:WaitForChild("Posted") :: RemoteEvent

local INK, DIM = Color3.fromRGB(236, 239, 244), Color3.fromRGB(150, 158, 172)

local function make(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className)
	for name, value in props do
		if name ~= "Parent" then
			(instance :: any)[name] = value
		end
	end
	for _, child in children or {} :: { Instance } do
		child.Parent = instance
	end
	instance.Parent = props.Parent
	return instance
end

local function corner(radius: number): UICorner
	return make("UICorner", { CornerRadius = UDim.new(0, radius) })
end

local function padding(x: number, y: number): UIPadding
	return make("UIPadding", {
		PaddingLeft = UDim.new(0, x),
		PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y),
		PaddingBottom = UDim.new(0, y),
	})
end

local function label(props: { [string]: any }): TextLabel
	props.BackgroundTransparency = 1
	props.FontFace = props.FontFace or Font.fromEnum(Enum.Font.BuilderSans)
	props.TextColor3 = props.TextColor3 or INK
	props.TextSize = props.TextSize or 16
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	return make("TextLabel", props)
end

local list = make("ScrollingFrame", {
	Name = "List",
	Position = UDim2.fromOffset(0, 64),
	Size = UDim2.new(1, 0, 1, -128),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 6,
}, {
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	padding(16, 8),
})

local spinner = make("Frame", {
	Name = "Spinner",
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -20, 0.5, 0),
	Size = UDim2.fromOffset(20, 20),
	BackgroundTransparency = 1,
}, {
	corner(10),
	make("UIStroke", { Thickness = 3, Color = INK }, {
		make("UIGradient", { Transparency = NumberSequence.new(0, 1) }),
	}),
})

local header = make(
	"Frame",
	{ Name = "Header", Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = Color3.new(1, 1, 1) },
	{
		corner(14),
		make(
			"UIGradient",
			{ Color = ColorSequence.new(Color3.fromHex("#4f6bed"), Color3.fromHex("#9b5de5")) }
		),
		label({
			Name = "Title",
			Size = UDim2.new(1, -60, 1, 0),
			Position = UDim2.fromOffset(20, 0),
			RichText = true,
			Text = '<b>Notes</b> <font color="#d7dcff">for everyone</font>',
			TextSize = 22,
		}),
		spinner,
	}
)

local input = make("TextBox", {
	Name = "Input",
	Size = UDim2.new(1, -108, 0, 40),
	Position = UDim2.new(0, 16, 1, -56),
	BackgroundColor3 = Color3.fromRGB(20, 22, 28),
	ClearTextOnFocus = false,
	FontFace = Font.fromEnum(Enum.Font.BuilderSans),
	PlaceholderText = "Write a note",
	PlaceholderColor3 = DIM,
	Text = "",
	TextColor3 = INK,
	TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Left,
	ClipsDescendants = true,
}, { corner(8), padding(12, 0) })
local outline = make("UIStroke", {
	Color = DIM,
	Transparency = 0.6,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = input,
})

local send = make("TextButton", {
	Name = "Send",
	Size = UDim2.fromOffset(68, 40),
	Position = UDim2.new(1, -84, 1, -56),
	BackgroundColor3 = Color3.fromHex("#4f6bed"),
	AutoButtonColor = false,
	FontFace = Font.fromEnum(Enum.Font.BuilderSansBold),
	Text = "Post",
	TextColor3 = INK,
	TextSize = 16,
}, { corner(8) })

local meter = make("Frame", {
	Name = "Meter",
	Position = UDim2.new(0, 16, 1, -10),
	Size = UDim2.fromOffset(0, 3),
	BackgroundColor3 = Color3.fromHex("#4f6bed"),
	BorderSizePixel = 0,
})

local window = make("CanvasGroup", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(420, 460),
	BackgroundColor3 = Color3.fromRGB(32, 35, 43),
	GroupTransparency = 1,
}, { corner(14), header, list, input, send, meter })

make("ScreenGui", {
	Name = "Board",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
}, { window })
TweenService:Create(window, TweenInfo.new(0.3), { GroupTransparency = 0 }):Play()

local count = 0
posted.OnClientEvent:Connect(function(note)
	count += 1
	local row = make("Frame", {
		Name = "Note",
		LayoutOrder = count,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(44, 48, 58),
	}, {
		corner(10),
		padding(12, 10),
		make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }),
		label({
			Name = "Text",
			LayoutOrder = 2,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			Text = note.Text,
		}),
	})
	if note.From then
		label({
			Name = "From",
			LayoutOrder = 1,
			AutomaticSize = Enum.AutomaticSize.XY,
			FontFace = Font.fromEnum(Enum.Font.BuilderSansBold),
			Text = note.From.DisplayName,
			TextColor3 = note.Color,
			TextSize = 14,
			Parent = row,
		})
	end
	row.Parent = list
	task.wait()
	list.CanvasPosition = Vector2.new(0, list.AbsoluteCanvasSize.Y)
end)

local function submit()
	local answer = post:InvokeServer(input.Text)
	outline.Color = if answer.Ok then DIM else Color3.fromHex("#ff6b6b")
	outline.Transparency = if answer.Ok then 0.6 else 0
	if answer.Ok then
		input.Text = ""
	end
end
send.Activated:Connect(submit)
input.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		submit()
	end
end)
input:GetPropertyChangedSignal("Text"):Connect(function()
	TweenService:Create(meter, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.new(math.min(#input.Text / Limits.Length, 1), -32, 0, 3),
	}):Play()
end)

RunService.PreRender:Connect(function(delta)
	spinner.Rotation = (spinner.Rotation + delta * 360) % 360
end)
