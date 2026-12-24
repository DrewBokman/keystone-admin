--!nocheck
--[[
	client:snapshotGui(): the ScreenGuis of a client as plain data for the preview painter
	(Tests/Preview/render.mjs).

	{
		Viewport = { 1280, 720 },
		Roots = { Node, ... },            -- every ScreenGui in the PlayerGui, disabled ones included
		SceneBlur = 0,                    -- Size of all BlurEffects that this client sees
		Keyboard = 0,                     -- height of the on-screen keyboard, 0 while it isn't up
	}
	Node = {
		ClassName = "TextLabel",
		Name = "Title",
		Properties = { [name] = value },  -- properties that affect painting, see PAINTED
		Children = { Node, ... },         -- GuiObjects, UI modifiers (UICorner, UIStroke, ...) and folders,
		                                  -- in the order of GetChildren
	}

	AbsolutePosition and AbsoluteSize are part of Properties. Their origin is the corner below the topbar
	inset: a ScreenGui that ignores the inset starts at (0, -58).

	Values
		Color3          { r, g, b } from 0 to 1
		Vector2         { x, y }
		UDim            { s = scale, o = offset }
		UDim2           { x = UDim, y = UDim }
		EnumItem        its name
		Font            { family, weight = 100..900, style = "Normal" | "Italic" }
		ColorSequence   { { t = time, v = { r, g, b } }, ... }
		NumberSequence  { { t = time, v = number }, ... }
		Rect            { minX, minY, maxX, maxY }
		others          number, string or boolean
	Properties that are nil are left out.
]]
local Api = require("./Api")
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Instances = require("./Instances")

local Snapshot = {}

local GUI = "AbsolutePosition AbsoluteSize AbsoluteRotation BackgroundColor3 BackgroundTransparency BorderColor3 "
	.. "BorderMode BorderSizePixel ClipsDescendants LayoutOrder Rotation Visible ZIndex"
local TEXT = " ContentText FontFace LineHeight MaxVisibleGraphemes RichText Text TextBounds TextColor3 TextFits TextScaled "
	.. "TextSize TextStrokeColor3 TextStrokeTransparency TextTransparency TextTruncate TextWrapped "
	.. "TextXAlignment TextYAlignment"
local IMAGE =
	" Image ImageColor3 ImageRectOffset ImageRectSize ImageTransparency ScaleType SliceCenter SliceScale TileSize"
local LAYER = "AbsolutePosition AbsoluteSize DisplayOrder Enabled ZIndexBehavior"

local PAINTED = {
	ScreenGui = LAYER .. " IgnoreGuiInset ScreenInsets",
	BillboardGui = LAYER,
	SurfaceGui = LAYER,
	Frame = GUI,
	CanvasGroup = GUI .. " GroupColor3 GroupTransparency",
	ScrollingFrame = GUI
		.. " AbsoluteCanvasSize AbsoluteWindowSize CanvasPosition ScrollBarImageColor3 ScrollBarImageTransparency "
		.. "ScrollBarThickness ScrollingDirection ScrollingEnabled TopImage VerticalScrollBarPosition",
	TextLabel = GUI .. TEXT,
	TextButton = GUI .. TEXT .. " AutoButtonColor GuiState",
	TextBox = GUI .. TEXT .. " CursorPosition PlaceholderColor3 PlaceholderText SelectionStart",
	ImageLabel = GUI .. IMAGE,
	ImageButton = GUI .. IMAGE .. " AutoButtonColor GuiState",
	ViewportFrame = GUI .. " Ambient ImageColor3 ImageTransparency LightColor",
	VideoFrame = GUI,
	UIBlur = "Color Enabled Strength Transparency",
	UICorner = "CornerRadius TopLeftRadius TopRightRadius BottomRightRadius BottomLeftRadius",
	UIStroke = "ApplyStrokeMode BorderOffset BorderStrokePosition Color Enabled LineJoinMode StrokeSizingMode "
		.. "Thickness Transparency ZIndex",
	UIGradient = "Color Enabled Offset Rotation Scale TileMode Transparency Type",
	UIShadow = "BlurRadius Color Enabled Inset Mode Offset ShowBehindParent Spread Transparency ZIndex",
	UIPadding = "PaddingBottom PaddingLeft PaddingRight PaddingTop",
	UIScale = "Scale",
	UITextSizeConstraint = "MaxTextSize MinTextSize",
	Folder = "",
	Configuration = "",
}

local function encode(value)
	local kind = Datatypes.typeof(value)
	if kind == "Color3" then
		return { value.R, value.G, value.B }
	elseif kind == "Vector2" then
		return { value.X, value.Y }
	elseif kind == "UDim" then
		return { s = value.Scale, o = value.Offset }
	elseif kind == "UDim2" then
		return { x = encode(value.X), y = encode(value.Y) }
	elseif kind == "Rect" then
		return { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
	elseif kind == "EnumItem" then
		return value.Name
	elseif kind == "Font" then
		return { family = value.Family, weight = value.Weight.Value, style = value.Style.Name }
	elseif kind == "ColorSequence" or kind == "NumberSequence" then
		local points = {}
		for index, point in value.Keypoints do
			points[index] = { t = point.Time, v = encode(point.Value) }
		end
		return points
	end
	return value
end

local function capture(record)
	local className = record.class.name
	local names = PAINTED[className]
	if not names then
		if not Api.isA(record.class, "GuiObject") then
			return nil
		end
		return Instances.unsupported(record.world, `painting {className}`)
	end
	local properties = {}
	for name in names:gmatch("%S+") do
		if record.class.members[name] then
			properties[name] = encode(record.proxy[name])
		end
	end
	local children = {}
	for _, child in record.children do
		if Instances.visibleHere(child, Context.side) then
			table.insert(children, capture(child))
		end
	end
	return {
		ClassName = className,
		Name = Instances.read(record, "Name"),
		Properties = properties,
		Children = children,
	}
end

--- What the BlurEffects under the camera and Lighting add up to.
local function sceneBlur(world)
	local total = 0
	for _, parent in { world.game.Workspace.CurrentCamera, world.game:GetService("Lighting") } do
		for _, child in parent:GetChildren() do
			if child:IsA("BlurEffect") and child.Enabled then
				total += child.Size
			end
		end
	end
	return total
end

--- Captures the screen of a client side.
function Snapshot.capture(world, side)
	local roots = {}
	local blur, keyboard = 0, 0
	Context.with(side, function()
		blur = sceneBlur(world)
		local input = world.game:GetService("UserInputService")
		keyboard = if input.OnScreenKeyboardVisible then input.OnScreenKeyboardSize.Y else 0
		Instances.descend(side.playerGui, function(child)
			if child.class.name == "ScreenGui" then
				world:ensureLayout(child)
				table.insert(roots, capture(child))
			end
		end, side)
	end)
	return { Viewport = encode(side.viewport), Roots = roots, SceneBlur = blur, Keyboard = keyboard }
end

return Snapshot
