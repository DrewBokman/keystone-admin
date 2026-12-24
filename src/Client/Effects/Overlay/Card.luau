--!strict
--[[
	A small card at the side of the screen that belongs to an effect. Its close button runs the
	command that ends the effect, so that the server knows.

		local card = Card(scope, { Name = "KeystoneInspect", Title = "Bob", Side = "Right", Command = "uninspect" })
		New(scope, "Frame", { ..., Parent = card.Content })
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Avatar = require(Client.Components.Avatar)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local Marks = require(script.Parent.Marks)
local New = require(Client.Core.New)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

export type Options = {
	--- Name of the layer.
	Name: string,
	Title: string,
	Detail: string,
	--- Shows a headshot.
	UserId: number?,
	Side: "Left" | "Right",
	--- What the close button runs.
	Command: string,
}

--- Content is a column.
export type Card = { Content: Frame }

local WIDTH = 236
local MARGIN = 12
local AVATAR = 28
local CLOSE = 28

return function(scope: Scope.Scope, options: Options): Card
	local onRight = options.Side == "Right"
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = options.Name,
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local height = State.value(0)
	local surface = Surface(scope, {
		Props = {
			Name = "Card",
			AnchorPoint = Vector2.new(if onRight then 1 else 0, 0.5),
			Position = UDim2.new(if onRight then 1 else 0, if onRight then -MARGIN else MARGIN, 0.5, 0),
			Size = State.computed(scope, { height, Theme.Scale }, function(pixels, scale)
				return UDim2.fromOffset(math.round(WIDTH * scale), pixels)
			end),
			Parent = layer,
		},
	})

	scope:Add(Marks.Avoid(surface.Root))

	local text = New(scope, "Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
		Shape.column(scope, 0),
		Shape.fill(scope),
		Label(scope, {
			Text = options.Title,
			Font = "Medium",
			Props = { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = options.Detail,
			Size = "Tiny",
			Color = "Secondary",
			Props = { Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 2 },
		}),
	})
	local close: TextButton
	close = IconButton(scope, {
		Icon = "Close",
		Label = "Close",
		OnActivated = function()
			Runner.Run(options.Command)
		end,
		Props = { LayoutOrder = 3, Size = UDim2.fromOffset(CLOSE, CLOSE) },
	})
	local header: Frame = New(scope, "Frame", {
		Name = "Header",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
	}, { Shape.row(scope, 2), text, close :: Instance })
	if options.UserId then
		Avatar(scope, {
			UserId = options.UserId,
			Name = options.Title,
			Side = AVATAR,
			Props = { LayoutOrder = 1, Parent = header },
		})
	end

	local content: Frame
	content = New(scope, "Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Changed = {
			AbsoluteSize = function()
				height:set(content.AbsoluteSize.Y)
			end,
		},
		Parent = surface.Body,
	}, {
		Shape.padding(scope, 2.5, 3, 3, 3),
		Shape.column(scope, 1),
		header,
	})
	height:set(content.AbsoluteSize.Y)
	return { Content = content }
end
