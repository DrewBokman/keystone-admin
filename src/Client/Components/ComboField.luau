--!strict
--[[
	A field to type in that also offers common values. The arrow at its end opens them as a Menu.

		local text = State.value("5 minutes")
		ComboField(scope, {
			Text = text,
			Placeholder = "No limit",
			Items = { { Id = "300", Label = "5 minutes" }, { Id = "0", Label = "No limit" } },
			Selected = chosen,                      -- a state with the ID that is ticked, if any
			OnSelected = function(id) ... end,      -- sets what goes with it, the text too
			OnLeft = function() ... end,            -- done typing: time to write it more nicely
			Invalid = isWrong,
		})

	What is typed is only text to it. Whoever uses it reads that, and says next to it what is wrong. Typing
	closes the menu. Up and Down open it from the keyboard.
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local IconButton = require(script.Parent.IconButton)
local Menu = require(script.Parent.Menu)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local TextField = require(script.Parent.TextField)
local Theme = require(Client.Theme)

export type Options = {
	Text: State.State<string>,
	Placeholder: string,
	--- Bytes allowed. Longer text is cut.
	MaxLength: number?,
	--- What was typed can't be used, which the outline shows.
	Invalid: State.State<boolean>?,
	--- The values to choose from, and the ID of the one that is ticked. See Menu.
	Items: State.Can<{ Menu.Item }>,
	Selected: State.State<string>,
	OnSelected: (id: string) -> (),
	--- Said below the values, e.g. why some are missing.
	Note: State.Can<string>?,
	--- The field lost the focus.
	OnLeft: (() -> ())?,
	Props: New.Properties?,
}

export type ComboField = {
	Root: GuiObject,
	--- For focus and the cursor position.
	Box: TextBox,
}

--- Fills the width it is given unless Props has a Size.
return Theme.component("ComboField", function(scope: Scope.Scope, options: Options): ComboField
	local isOpen = State.value(false)
	local turned = State.computed(scope, { isOpen }, function(open)
		return if open then 180 else 0
	end)
	local field: TextField.TextField
	local arrow = IconButton(scope, {
		Icon = "ChevronDown",
		IconSize = 12,
		Label = "Choose",
		Radius = "Chip",
		Turn = Motion.follow(scope, turned, Motion.Glide),
		OnActivated = function()
			if isOpen:get() then
				isOpen:set(false)
				return
			end
			-- With a mouse there is a keyboard, for which the field needs the focus. On a phone that would cover
			-- half of the screen.
			if Device.Input:get() == "mouse" then
				field.Box:CaptureFocus()
			end
			isOpen:set(true)
		end,
	})
	field = TextField(scope, {
		Text = options.Text,
		Placeholder = options.Placeholder,
		MaxLength = options.MaxLength,
		Invalid = options.Invalid,
		End = arrow,
		Props = options.Props,
	})
	local box = field.Box
	scope:Connect(box.Focused, function()
		-- Whoever goes to it usually wants another value, and not to add to this one.
		box.SelectionStart = 1
		box.CursorPosition = #box.Text + 1
	end)
	scope:Connect(box.FocusLost, function()
		if options.OnLeft then
			options.OnLeft()
		end
	end)
	scope:Connect(box:GetPropertyChangedSignal("Text"), function()
		if box:IsFocused() then
			isOpen:set(false)
		end
	end)
	Menu(scope, {
		Open = isOpen,
		Anchor = field.Root,
		Opener = arrow,
		Box = box,
		Items = options.Items,
		Selected = options.Selected,
		OnSelected = options.OnSelected,
		Note = options.Note,
	})
	return { Root = field.Root, Box = box }
end, { "Root", "Box" })
