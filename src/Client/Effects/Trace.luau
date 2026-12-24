--!strict
--[[
	Draws the path that someone takes, seen through walls. The colour tells how they got from each
	point to the next, and a card explains the colours.

	Params: UserId, and Seconds that a piece of the path stays. The server sends new points, with
	what it made of them: see Server/Services/Paths.luau.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Card = require(script.Parent.Overlay.Card)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Theme = require(Client.Theme)

type Point = { Position: Vector3, Kind: string, Until: number }

--- Kinds of points in the order they are explained. The last ones are drawn over the others.
local KINDS: { { Kind: string, Color: string, Label: string } } = {
	{ Kind = "g", Color = "Success", Label = "On the ground" },
	{ Kind = "a", Color = "SyntaxPlayer", Label = "In the air" },
	{ Kind = "f", Color = "Warning", Label = "Much faster than walking" },
	{ Kind = "w", Color = "Danger", Label = "Through something solid" },
}

--- Pixels.
local THICKNESS = 3
local SWATCH = Vector2.new(16, 3)

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local player = Players:GetPlayerByUserId(params.UserId)
	local card = Card(scope, {
		Name = "KeystoneTrace",
		Title = if player then `{player.DisplayName}'s path` else "Path",
		Detail = `The last {params.Seconds} seconds`,
		Side = "Left",
		Command = "untrace",
	})
	for index, kind in KINDS do
		New(scope, "Frame", {
			Name = kind.Label,
			AutomaticSize = Enum.AutomaticSize.XY,
			LayoutOrder = index + 1,
			Parent = card.Content,
		}, {
			Shape.row(scope, 2),
			New(scope, "Frame", {
				Size = UDim2.fromOffset(SWATCH.X, SWATCH.Y),
				BackgroundColor3 = Theme.color(kind.Color),
				BackgroundTransparency = 0,
				LayoutOrder = 1,
			}, { Shape.corner(scope, "Round") }) :: Instance,
			Label(scope, { Text = kind.Label, Size = "Small", Props = { LayoutOrder = 2 } }),
		})
	end

	local lines: WireframeHandleAdornment = New(scope, "WireframeHandleAdornment", {
		Name = "KeystoneTrace",
		-- Terrain is always there and in the middle of the world, so points need no conversion.
		Adornee = Workspace.Terrain,
		AlwaysOnTop = true,
		AdornCullingMode = Enum.AdornCullingMode.Never,
		Thickness = THICKNESS,
		Parent = Workspace,
	})

	local points: { Point } = {}

	local function draw()
		lines:Clear()
		for _, kind in KINDS do
			local ends: { Vector3 } = {}
			for index = 2, #points do
				if points[index].Kind == kind.Kind then
					table.insert(ends, points[index - 1].Position)
					table.insert(ends, points[index].Position)
				end
			end
			if #ends > 0 then
				lines.Color3 = Theme.color(kind.Color):get()
				lines:AddLines(ends)
			end
		end
	end

	return function()
		scope:Destroy()
	end, function(data: { Positions: { Vector3 }, Ages: { number }, Kinds: string })
		local now = os.clock()
		for index, position in data.Positions do
			table.insert(points, {
				Position = position,
				Kind = string.sub(data.Kinds, index, index),
				Until = now + params.Seconds - data.Ages[index],
			})
		end
		local old = 0
		while points[old + 1] and points[old + 1].Until <= now do
			old += 1
		end
		if old > 0 then
			points = table.move(points, old + 1, #points, 1, {})
		end
		if old > 0 or #data.Positions > 0 then
			draw()
		end
	end
end
