--!strict
--[[
	A row of buttons that each open a form right below them. One is open at a time.

		FormPicker(scope, {
			Name = "roles admin",            -- tells its forms apart from those of others
			Items = items,                   -- a state of Choices.Item
			Form = function(id) return { Command = ..., Fixed = ... } end,
			OnPressed = function(id, from) ... end,
			OnDone = reload,
			Parent = section,
			Order = 2,
		})

	A button for which Form returns nil calls OnPressed instead.
]]

local Client = script.Parent.Parent.Parent
local Choices = require(Client.Components.Choices)
local Each = require(Client.Core.Each)
local Form = require(script.Parent.Form)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Panel = require(Client.Stores.Panel)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

export type Contents = {
	Command: Types.CatalogCommand,
	Fixed: { [number]: State.State<string> },
}

export type Options = {
	Name: string,
	Items: State.State<{ Choices.Item }>,
	--- See Components/Choices.luau.
	Even: boolean?,
	Form: (id: string) -> Contents?,
	OnPressed: ((id: string, from: Vector2) -> ())?,
	--- A form was sent and it worked. It has closed by then.
	OnDone: () -> (),
	Parent: Instance,
	Order: number,
}

--- How long after a form opened it is kept on the screen.
local FOLLOW_SECONDS = 0.6
--- Space that stays between it and the edge.
local MARGIN = 12

return function(scope: Scope.Scope, options: Options): Frame
	local prefix = `{options.Name} `
	--- Id of the form that is open here, or "". Goes when its button does.
	local open = State.computed(scope, { Panel.Form, options.Items }, function(form, items)
		if form then
			for _, item: Choices.Item in items do
				if form.Place == prefix .. item.Id then
					return item.Id
				end
			end
		end
		return ""
	end)
	--- Stays while the form closes.
	local shown = State.value(if open:get() == "" then {} else { open:get() })
	scope:Add(open:onChange(function(id)
		if id ~= "" then
			shown:set({ id })
		end
	end))

	local root: Frame = New(scope, "Frame", {
		Name = "Actions",
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	}, { Shape.column(scope, 0) })
	Choices(scope, {
		Items = options.Items,
		Even = options.Even,
		Selected = open,
		OnSelected = function(id, from)
			if options.Form(id) then
				Panel.ToggleForm(prefix .. id)
			elseif options.OnPressed then
				options.OnPressed(id, from)
			end
		end,
		Props = { LayoutOrder = 1, Parent = root },
	})
	Reveal(scope, {
		Open = State.computed(scope, { open }, function(id)
			return id ~= ""
		end),
		Build = function(own, parent)
			Shape.padding(own, 2, 0, 0).Parent = parent
			Each(own, shown, function(id)
				return id
			end, function(entry)
				local id = entry.Item:get()
				local contents = options.Form(id)
				if contents then
					Form(entry.Scope, {
						Place = prefix .. id,
						Command = contents.Command,
						Fixed = contents.Fixed,
						OnDone = function()
							Panel.Form:set(nil)
							options.OnDone()
						end,
						Parent = parent,
					})
				end
				return nil
			end)
		end,
		Props = { LayoutOrder = 2, Parent = root },
	})

	--- A form that opens near the end of the screen is scrolled to while it grows. After that, where it is stays up to
	--- the player.
	local openedAt = -math.huge
	scope:Add(open:onChange(function(id)
		openedAt = if id ~= "" then os.clock() else -math.huge
	end))
	scope:Connect(root:GetPropertyChangedSignal("AbsoluteSize"), function()
		local column = root:FindFirstAncestorWhichIsA("ScrollingFrame")
		if not column or os.clock() - openedAt > FOLLOW_SECONDS then
			return
		end
		local above = root.AbsolutePosition.Y - column.AbsolutePosition.Y
		local below = above + root.AbsoluteSize.Y - column.AbsoluteWindowSize.Y
		local distance = math.min(above, below) - MARGIN * (if above < below then 1 else -1)
		if distance > 0 then
			column.CanvasPosition += Vector2.new(0, distance / Measure.scale(column))
		end
	end)
	return root
end
