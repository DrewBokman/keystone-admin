--!strict
--[[
	The way that somebody took in a replay, drawn in the world: faintly all of it, brightly what they just did, with a
	short stroke wherever a sample arrived. Even strokes mean a good connection. Where nothing arrived, or where they
	were at once somewhere else, the line has another colour, see Look.

	A small ball marks every event. The text of the one that is near the moment being shown stands above it.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Label = require(Client.Components.Label)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local ReplayTrack = require(Client.Parent.Shared.ReplayTrack)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Track: ReplayTrack.Track,
	Events: { ReplayTrack.Event },
	--- The one that is near the moment being shown, or nil.
	Current: State.State<ReplayTrack.Event?>,
	--- Studs from the middle of the body to the soles.
	Hip: number,
	Parent: Instance,
}

export type Path = {
	--- Draws what comes right before a moment. Cheap when nothing changed since the last call.
	Show: (at: number) -> (),
}

--- Seconds that are drawn brightly.
local RECENT = 3
--- Pixels.
local FAINT_LINE, BRIGHT_LINE = 2, 5
--- Studs of the stroke for a sample, and from the soles to the line.
local STROKE = 0.45
local LIFT = 0.25
--- Studs of the ball of an event.
local BALL = 0.9
--- Pixels that a text may be wide before it goes on in another line.
local TEXT_WIDTH = 260

return function(scope: Scope.Scope, options: Options): Path
	local pieces = ReplayTrack.GetPieces(options.Track)
	local down = Vector3.new(0, LIFT - options.Hip, 0)

	local function lines(name: string, thickness: number, transparency: number): WireframeHandleAdornment
		return New(scope, "WireframeHandleAdornment", {
			Name = name,
			-- Terrain is always there and in the middle of the world, so points need no conversion.
			Adornee = Workspace.Terrain,
			AlwaysOnTop = true,
			AdornCullingMode = Enum.AdornCullingMode.Never,
			Thickness = thickness,
			Transparency = transparency,
			Parent = options.Parent,
		})
	end
	local faint = lines("KeystoneReplayPath", FAINT_LINE, 0.55)
	local bright = lines("KeystoneReplayRecent", BRIGHT_LINE, 0)

	--- Draws some pieces, by colour, since each change of the colour is for all that follows.
	local function draw(into: WireframeHandleAdornment, first: number, last: number, hasStrokes: boolean)
		into:Clear()
		for kind, look in Look.Kinds do
			local ends: { Vector3 } = {}
			for index = first, last do
				local piece = pieces[index]
				if piece.Kind == kind then
					local to = piece.To + down
					table.insert(ends, piece.From + down)
					table.insert(ends, to)
					if hasStrokes then
						table.insert(ends, to)
						table.insert(ends, to + Vector3.new(0, STROKE, 0))
					end
				end
			end
			if #ends > 0 then
				into.Color3 = Theme.color(look.Color):get()
				into:AddLines(ends)
			end
		end
	end
	draw(faint, 1, #pieces, true)

	local current = options.Current
	--- Where each event was: where it says, or where the player was then.
	local balls: { [ReplayTrack.Event]: BasePart } = {}
	for _, event in options.Events do
		local place = event.Position
		if not place then
			local moment = ReplayTrack.At(options.Track, event.At)
			place = if moment and moment.IsAlive then moment.Frame.Position else nil
		end
		if place then
			balls[event] = New(scope, "Part", {
				Name = "Event",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * BALL,
				Position = place,
				Anchored = true,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
				Material = Enum.Material.Neon,
				Color = Theme.color(Look.Kinds[event.Kind].Color),
				Transparency = State.computed(scope, { current }, function(now)
					return if now == event then 0 else 0.55
				end),
				Parent = options.Parent,
			})
		end
	end

	--- Stays while the text goes away.
	local shown: ReplayTrack.Event? = nil
	local last = State.computed(scope, { current }, function(event: ReplayTrack.Event?): ReplayTrack.Event?
		shown = event or shown
		return shown
	end)
	local text = Label(scope, {
		Text = State.computed(scope, { last }, function(event: ReplayTrack.Event?)
			return if event then table.concat(event.Texts, "\n") else ""
		end),
		Size = "Small",
		Font = "Medium",
		Props = {
			Size = UDim2.new(),
			AutomaticSize = Enum.AutomaticSize.XY,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
		},
	}) :: TextLabel
	New(scope, "UISizeConstraint", { MaxSize = Vector2.new(TEXT_WIDTH, math.huge), Parent = text })
	New(scope, "BillboardGui", {
		Name = "Text",
		Adornee = State.computed(scope, { last }, function(event)
			return if event then balls[event] else nil
		end),
		Enabled = State.computed(scope, { current }, function(event)
			return event ~= nil and balls[event] ~= nil
		end),
		Size = UDim2.fromOffset(TEXT_WIDTH + 20, 96),
		SizeOffset = Vector2.new(0, 0.5),
		StudsOffsetWorldSpace = Vector3.new(0, options.Hip + 3.4, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Parent = options.Parent,
	}, {
		New(scope, "Frame", {
			Name = "Plate",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundColor3 = Theme.color("Base"),
			BackgroundTransparency = 0.08,
		}, {
			Shape.corner(scope, "Chip"),
			Shape.padding(scope, 1, 2),
			Shape.stroke(
				scope,
				State.computed(
					scope,
					{ last, Theme.color("Line") },
					function(event: ReplayTrack.Event?, rest): Color3
						return if event then Theme.color(Look.Kinds[event.Kind].Color):get() else rest
					end
				)
			),
			text,
		}),
	})

	local shownFirst, shownLast = 0, 0
	return {
		Show = function(at)
			-- The pieces are in order, and there are few of them.
			local first, final = #pieces + 1, 0
			for index, piece in pieces do
				if piece.At > at then
					break
				elseif piece.At >= at - RECENT then
					first = math.min(first, index)
					final = index
				end
			end
			if first ~= shownFirst or final ~= shownLast then
				shownFirst, shownLast = first, final
				draw(bright, first, final, false)
			end
		end,
	}
end
