--!strict
--[[
	Commands that can be used on someone, as buttons. One that asks for more opens a form right
	below them, the others run at once.

		ActionGroup(scope, {
			Name = "156 main",
			Commands = commands,       -- a state
			Target = target,           -- a state of Actions.Target
			OnRan = reload,
			Parent = section,
			Order = 2,
		})
]]

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local Choices = require(Client.Components.Choices)
local FormPicker = require(script.Parent.FormPicker)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

type Command = Types.CatalogCommand

export type Options = {
	--- Tells it apart from other groups.
	Name: string,
	Commands: State.State<{ Command }>,
	--- Shows what commands are called rather than what they do, for long lists. Off by default.
	ByName: boolean?,
	--- Whether these are hard to undo, which their colour says. Off by default.
	Danger: boolean?,
	--- A last button that doesn't run anything, such as for showing more of them. Not there while the label is "".
	Extra: { Label: State.State<string>, OnPressed: () -> () }?,
	--- See Components/Choices.luau.
	Even: boolean?,
	Target: State.State<Actions.Target>,
	--- Something was run, so what is known about the target may have changed.
	OnRan: () -> (),
	Parent: Instance,
	Order: number,
}

--- In front of the label of the Extra, as its ID. No command starts like this.
local EXTRA = "extra "

return function(scope: Scope.Scope, options: Options): Frame
	local text = State.computed(scope, { options.Target }, function(target: Actions.Target)
		return target.Text
	end)
	local extra = options.Extra
	local extraLabel: State.State<string> = if extra then extra.Label else State.value("")
	return FormPicker(scope, {
		Name = options.Name,
		Items = State.computed(
			scope,
			{ options.Commands, extraLabel },
			function(commands, last): { Choices.Item }
				local items: { Choices.Item } = {}
				for _, command: Command in commands do
					table.insert(items, {
						Id = command.Name,
						Label = if options.ByName then command.Name else Actions.Verb(command),
						Danger = options.Danger,
					})
				end
				if last ~= "" then
					table.insert(items, { Id = EXTRA .. last, Label = last })
				end
				return items
			end
		),
		Even = options.Even,
		Form = function(name)
			local command = Session.FindCommand(name)
			return if command and Actions.AsksForMore(command)
				then { Command = command, Fixed = { [1] = text } }
				else nil
		end,
		OnPressed = function(name, from)
			if extra and string.sub(name, 1, #EXTRA) == EXTRA then
				extra.OnPressed()
				return
			end
			local command = Session.FindCommand(name)
			if not command then
				return
			end
			task.spawn(function()
				if Runner.Run(Actions.Compose(command, { text:get() }), from) then
					options.OnRan()
				end
			end)
		end,
		OnDone = options.OnRan,
		Parent = options.Parent,
		Order = options.Order,
	})
end
