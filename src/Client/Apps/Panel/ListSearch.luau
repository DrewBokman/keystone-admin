--!strict
--- The search field above a list. Ctrl+F goes to it, and the arrow keys go through the list
--- while typing.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Context = require(script.Parent.Context)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)

export type Options = {
	Text: State.State<string>,
	Placeholder: string,
	--- Moves the selection by one row: 1 for down and -1 for up.
	OnMove: (step: number) -> (),
	--- Enter was pressed.
	OnSubmit: (() -> ())?,
	Props: New.Properties?,
}

--- Longer than any name or reason that is worth searching for.
local MAX_LENGTH = 100

local STEPS = { [Enum.KeyCode.Down] = 1, [Enum.KeyCode.Up] = -1 }

return function(scope: Scope.Scope, context: Context.Context, options: Options): GuiObject
	local field = TextField(scope, {
		Text = options.Text,
		Placeholder = options.Placeholder,
		Icon = "Search",
		MaxLength = MAX_LENGTH,
		OnSubmit = function()
			if options.OnSubmit then
				options.OnSubmit()
			end
		end,
		Props = options.Props,
	})
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		local step = STEPS[input.KeyCode]
		if step and field.Box:IsFocused() then
			options.OnMove(step)
		end
	end)
	context.Search:set(field.Box)
	scope:Add(function()
		if context.Search:get() == field.Box then
			context.Search:set(nil)
		end
	end)
	return field.Root
end
