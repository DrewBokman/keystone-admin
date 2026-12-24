--!strict
--- What the kinds of events in a replay look like, on the path and on the timeline, and the colours of ghosts.

export type Look = {
	--- Colour token.
	Color: string,
	--- For the explanation of the colours. Kinds without one speak for themselves.
	Label: string?,
	--- Whether it is a stretch of the path rather than a point.
	IsLine: boolean?,
}

local Look = {}

Look.Kinds = {
	way = { Color = "Accent", Label = "Path", IsLine = true },
	check = { Color = "Danger", Label = "Found" },
	unsure = { Color = "Secondary" },
	gap = { Color = "Warning", Label = "Nothing arrived", IsLine = true },
	jump = { Color = "Series6", Label = "At once", IsLine = true },
	back = { Color = "Success", Label = "Put back" },
	moved = { Color = "Secondary" },
} :: { [string]: Look }

--- The ones that are explained, in order.
Look.Order = { "way", "check", "gap", "jump", "back" }

--- What ghosts are paler with, and their eyes, whatever the theme is: nobody's body has a colour of it.
Look.Pale = Color3.new(1, 1, 1)
Look.Eyes = Color3.fromRGB(24, 26, 34)

return Look
