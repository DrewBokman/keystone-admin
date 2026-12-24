--!strict
--[[
	Lies over a list and says why there is nothing in it: still loading, empty, nothing found, no
	access, or what went wrong and how to try again. Nil shows the list.

		Status(scope, {
			Info = State.computed(scope, { ... }, function(...): Status.Info? ... end),
			RowHeight = 48,
			Parent = area,
		})
]]

local Client = script.Parent.Parent.Parent
local EmptyState = require(Client.Components.EmptyState)
local Icon = require(Client.Components.Icon)
local New = require(Client.Core.New)
local Query = require(Client.Stores.Query)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Skeleton = require(Client.Components.Skeleton)
local State = require(Client.Core.State)
local Swap = require(Client.Components.Swap)

export type Info = {
	--- Shows rows that are being filled instead of the rest.
	Loading: boolean?,
	Icon: Icon.Name?,
	Title: string,
	Text: string?,
	Action: { Label: string, OnActivated: () -> () }?,
}

export type Options = {
	Info: State.State<Info?>,
	--- Of the rows that are loading. Defaults to 48.
	RowHeight: number?,
	--- Whether those rows start with a headshot.
	Headshots: boolean?,
	Parent: Instance,
}

--- Widths of the lines in rows that are loading, so that they don't look like a table.
local WIDTHS = { 0.5, 0.36, 0.62, 0.44, 0.56, 0.3 }

local function loadingRows(scope: Scope.Scope, options: Options, parent: Frame)
	local height = options.RowHeight or 48
	local left = if options.Headshots then 60 else 16
	for index, width in WIDTHS do
		local top = (index - 1) * height
		if options.Headshots then
			Skeleton(scope, {
				Props = {
					Position = UDim2.fromOffset(16, top + (height - 32) / 2),
					Size = UDim2.fromOffset(32, 32),
					Parent = parent,
				},
			})
		end
		local middle = top + height / 2
		Skeleton(scope, {
			Props = {
				Position = UDim2.fromOffset(left, middle - 12),
				Size = UDim2.new(width, 0, 0, 10),
				Parent = parent,
			},
		})
		Skeleton(scope, {
			Props = {
				Position = UDim2.fromOffset(left, middle + 4),
				Size = UDim2.new(width * 0.7, 0, 0, 8),
				Parent = parent,
			},
		})
	end
end

local Status = {}

--- What to say about a query that hasn't answered: that it is loading, or what went wrong.
function Status.ofQuery(
	query: Query.Query,
	what: string,
	data: any?,
	problem: string?,
	isLoading: boolean
): Info?
	if problem then
		return {
			Icon = "Warning",
			Title = `Couldn't load {what}`,
			Text = problem,
			Action = {
				Label = if isLoading then "Trying again" else "Try again",
				OnActivated = function()
					query.Load()
				end,
			},
		}
	elseif not data then
		return { Loading = true, Title = `Loading {what}` }
	end
	return nil
end

function Status.Create(scope: Scope.Scope, options: Options): Frame
	local info = options.Info
	return Swap(scope, {
		Key = State.computed(scope, { info }, function(current: Info?)
			if not current then
				return ""
			end
			local action = if current.Action then current.Action.Label else ""
			return `{current.Title}\n{current.Text or ""}\n{action}`
		end),
		Distance = 8,
		Build = function(own, _, parent)
			local current = info:get()
			if not current then
				return
			elseif current.Loading then
				loadingRows(own, options, parent)
				return
			end
			New(own, "Frame", { Size = UDim2.fromScale(1, 1), Parent = parent }, {
				Shape.padding(own, 0, 2),
				EmptyState(own, {
					Icon = current.Icon,
					Title = current.Title,
					Text = current.Text,
					Action = current.Action,
				}) :: Instance,
			})
		end,
		Props = { Name = "Status", ZIndex = 3, Parent = options.Parent },
	})
end

return Status
