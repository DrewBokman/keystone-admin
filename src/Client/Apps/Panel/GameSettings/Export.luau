--!strict
--- The settings as text for Config.luau, for a copy of the game or to keep them there.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local ConfigText = require(script.Parent.ConfigText)
local Context = require(script.Parent.Parent.Context)
local Device = require(Client.Core.Device)
local Parts = require(script.Parent.Parent.Parts)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Tabs = require(Client.Components.Tabs)
local Values = require(Client.Stores.GameSettings.Values)

local NOTHING = "-- Everything is the way Config.luau has it."

return function(
	scope: Scope.Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	back: () -> ()
)
	local column = Blocks.Page(scope, context, parent, "Export", { Back = back })
	local which = State.value("changed")
	local section = Blocks.Section(scope, column, 1)
	section.Name = "About"
	Blocks.Prose(
		scope,
		section,
		1,
		'Paste this above "return Config" in Config.luau. Then put back what was saved here, or that keeps winning.'
	)
	Tabs(scope, {
		Items = { { Id = "changed", Label = "Only what was changed" }, { Id = "all", Label = "Everything" } },
		Selected = which,
		OnSelected = function(id)
			which:set(id)
		end,
		Props = { LayoutOrder = 2, Parent = section },
	})
	local text = Blocks.Section(scope, column, 2)
	text.Name = "Text"
	Parts.CopyBox(
		scope,
		text,
		1,
		State.computed(scope, { view, which }, function(current: Values.View, id)
			local written = ConfigText.Write(current, id == "changed")
			return if written == "" then NOTHING else written
		end),
		"Mono"
	)
	Blocks.Prose(
		scope,
		text,
		2,
		State.computed(scope, { Device.Input }, function(input)
			return if input == "touch"
				then "Hold the text to select and copy it."
				else "Click the text, select all with Ctrl+A and copy it with Ctrl+C."
		end),
		{ Size = "Small" }
	)
	Blocks.End(scope, column)
end
