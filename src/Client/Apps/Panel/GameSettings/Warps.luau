--!strict
--- Places that the warp command goes to. They belong to this place and are saved at once, by the commands for them.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Button = require(Client.Components.Button)
local Each = require(Client.Core.Each)
local GameSettings = require(Client.Stores.GameSettings)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Parser = require(Client.Parent.Shared.Parser)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)

type Warp = { Name: string, IsInFile: boolean }

local MAX_NAME = 30
local SAVE_WIDTH = 168

return function(scope: Scope.Scope, parent: Instance, order: number)
	if not Session.CanUse("setwarp") or not Session.CanUse("removewarp") then
		return
	end
	local section = Blocks.Section(scope, parent, order, "Warps")
	Blocks.Prose(
		scope,
		section,
		1,
		"Places that the warp command goes to. They belong to this place and are saved right away.",
		{ Size = "Small" }
	)
	local warps = State.computed(
		scope,
		{ Session.Catalog, GameSettings.View },
		function(catalog, view): { Warp }
			local list: { Warp } = {}
			local entry = if view then view.Snapshot.Values.Warps else nil
			local inFile = if entry and type(entry.Config.V) == "table" then entry.Config.V else {}
			for _, name in catalog.Lists.warp or {} do
				table.insert(list, { Name = name, IsInFile = inFile[name] ~= nil })
			end
			return list
		end
	)
	local box: Frame = New(scope, "Frame", {
		Name = "Box",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { warps }, function(list)
			return #list > 0
		end),
		Parent = section,
	}, { Shape.corner(scope, "Control"), Shape.column(scope, 0) })
	Each(scope, warps, function(warp: Warp)
		return `{warp.Name} {warp.IsInFile}`
	end, function(entry)
		local own, warp = entry.Scope, entry.Item:get()
		local row: Frame = New(own, "Frame", {
			Name = warp.Name,
			LayoutOrder = entry.Index,
			Size = State.computed(own, { Theme.Control }, function(height)
				return UDim2.new(1, 0, 0, height)
			end),
			Parent = box,
		}, {
			Label(own, {
				Text = warp.Name,
				Font = "Medium",
				Props = { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -130, 1, 0) },
			}) :: Instance,
			Label(own, {
				Text = if warp.IsInFile then "Config.luau" else "Saved",
				Size = "Small",
				Color = "Secondary",
				Props = {
					Name = "From",
					AnchorPoint = Vector2.new(1, 0.5),
					Position = State.computed(own, { Theme.Control }, function(height)
						return UDim2.new(1, -height - 4, 0.5, 0)
					end),
				},
			}) :: Instance,
		})
		if not warp.IsInFile then
			local button: GuiObject
			button = IconButton(own, {
				Icon = "Close",
				IconSize = 12,
				Label = "Remove",
				OnActivated = function()
					task.spawn(
						Runner.Run,
						`removewarp {Parser.Quote(warp.Name)}`,
						Measure.center(button),
						nil
					)
				end,
				Props = {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(1, 0.5),
					Parent = row,
				},
			})
		end
		return nil
	end)

	local text = State.value("")
	local save: TextButton
	local function submit()
		local name = text:get()
		if string.find(name, "%S") then
			task.spawn(function()
				local results = Runner.Run(`setwarp {Parser.Quote(name)}`, Measure.center(save))
				if results and results[1] and results[1].Ok and text:get() == name then
					text:set("")
				end
			end)
		end
	end
	save = Button(scope, {
		Label = "Save where I stand",
		Disabled = State.computed(scope, { text }, function(typed)
			return not string.find(typed, "%S")
		end),
		OnActivated = submit,
		Props = {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0, SAVE_WIDTH, 1, 0),
		},
	})
	New(scope, "Frame", {
		Name = "Add",
		LayoutOrder = 3,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Parent = section,
	}, {
		TextField(scope, {
			Text = text,
			Placeholder = "Name of a new warp",
			MaxLength = MAX_NAME,
			OnSubmit = submit,
			Props = { Size = UDim2.new(1, -SAVE_WIDTH - 8, 1, 0) },
		}).Root,
		save :: Instance,
	})
end
