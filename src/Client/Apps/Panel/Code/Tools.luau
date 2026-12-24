--!strict
--- What can be done to all of the code at once, below the editor.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Code = require(Client.Stores.Code)
local Format = require(Client.Parent.Shared.Luau.Format)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Toasts = require(Client.Stores.Toasts)

--- Editor is what Shared/CodeEditor returned.
return function(scope: Scope.Scope, parent: Instance, editor: any)
	--- Undo and redo have buttons for those who have no keyboard with Ctrl.
	local function step(label: string, order: number, possible: State.State<boolean>, run: () -> ()): Instance
		return Button(scope, {
			Label = label,
			OnActivated = run,
			Disabled = State.computed(scope, { possible }, function(isPossible)
				return not isPossible
			end),
			Props = { LayoutOrder = order },
		}) :: Instance
	end
	--- Lays the code out in another way. Code with a string or comment that doesn't end stays as it is.
	local function tool(
		label: string,
		order: number,
		change: (source: string) -> (string?, string?)
	): Instance
		local button: TextButton
		button = Button(scope, {
			Label = label,
			OnActivated = function()
				local changed, problem = change(Code.Text:get())
				if changed then
					editor.Replace(changed)
				else
					Toasts.Show({ Kind = "error", Text = `{problem}.` }, Measure.center(button))
				end
			end,
			Props = { LayoutOrder = order },
		}) :: TextButton
		return button
	end
	New(scope, "Frame", {
		Name = "Tools",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.row(scope, 2, { Wraps = true }),
		Shape.padding(scope, 1, 0, 1),
		step("Undo", 1, editor.CanUndo, editor.Undo),
		step("Redo", 2, editor.CanRedo, editor.Redo),
		tool("Beautify", 3, Format.beautify),
		tool("Minify", 4, function(source)
			return Format.minify(source)
		end),
		Button(scope, {
			Label = "Editor settings",
			Variant = "ghost",
			OnActivated = function()
				Code.View:set("details")
			end,
			Props = { LayoutOrder = 5 },
		}) :: Instance,
	})
end
