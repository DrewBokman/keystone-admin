--!strict
--[[
	Makes an instance that belongs to a scope.

		New(scope, "TextButton", {
			Text = label,                                   -- a value, or a State to follow
			On = { Activated = function() ... end },        -- events
			Changed = { AbsoluteSize = relayout },          -- called when a property changes
			Parent = frame,
		}, { New(scope, "UICorner") })

	A last argument has more properties, which win over the first ones. Components pass on what
	they were given as Props that way. Handlers in both On and Changed tables are all connected.

	Names that start with Keystone are what others could look for, so Shared/Disguise decides what they really are.

	Children are added first and Parent is set last. Frames start without a background or border,
	and buttons without Roblox's own press effect.
]]

local Disguise = require(script.Parent.Parent.Parent.Shared.Disguise)
local Scope = require(script.Parent.Scope)
local State = require(script.Parent.State)

export type Properties = { [string]: any }

local DEFAULTS: { [string]: Properties } = {
	Frame = { BorderSizePixel = 0, BackgroundTransparency = 1 },
	TextLabel = {
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
	},
	TextButton = { BorderSizePixel = 0, BackgroundTransparency = 1, Text = "", AutoButtonColor = false },
	TextBox = {
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
	},
	ImageLabel = { BorderSizePixel = 0, BackgroundTransparency = 1 },
	ScrollingFrame = {
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		ScrollBarThickness = 4,
		-- The middle piece on its own makes a plain bar without caps.
		TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		Selectable = false,
	},
	ScreenGui = { ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
	UIListLayout = { SortOrder = Enum.SortOrder.LayoutOrder },
	UIStroke = {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		BorderStrokePosition = Enum.BorderStrokePosition.Inner,
	},
}

--- What names that Shared/Disguise is asked for start with.
local OWN = "Keystone"
--- Attribute of what has such a name, for Dex, which runs on its own. See Network.Describe.
local MARK = Disguise.Get("KeystoneMark")

local function apply(scope: Scope.Scope, instance: any, properties: Properties)
	for property, value in properties do
		if property == "Parent" or property == "On" or property == "Changed" then
			continue
		elseif State.is(value) then
			scope:Add(value:observe(function(current)
				instance[property] = current
			end))
		elseif property == "Name" and string.sub(value, 1, #OWN) == OWN then
			instance.Name = Disguise.Get(value)
			instance:SetAttribute(MARK, true)
		else
			instance[property] = value
		end
	end
end

local function connect(scope: Scope.Scope, instance: any, properties: Properties)
	for event, handler in properties.On or {} do
		scope:Connect(instance[event], handler)
	end
	for property, handler in properties.Changed or {} do
		scope:Connect(instance:GetPropertyChangedSignal(property), handler)
	end
end

return function(
	scope: Scope.Scope,
	className: string,
	properties: Properties?,
	children: { Instance }?,
	extra: Properties?
): any
	local instance: any = scope:Add(Instance.new(className :: any))
	for property, value in DEFAULTS[className] or {} do
		instance[property] = value
	end

	local own: Properties = properties or {}
	local given: Properties = extra or {}
	if extra then
		-- A state bound first would keep writing over the value that wins.
		own = table.clone(own)
		for property in given do
			if property ~= "On" and property ~= "Changed" then
				own[property] = nil
			end
		end
	end
	apply(scope, instance, own)
	apply(scope, instance, given)
	for _, child in children or {} do
		child.Parent = instance
	end
	connect(scope, instance, own)
	connect(scope, instance, given)

	local parent = given.Parent or own.Parent
	if State.is(parent) then
		scope:Add(parent:observe(function(current)
			instance.Parent = current
		end))
	elseif parent then
		instance.Parent = parent
	end
	return instance
end
