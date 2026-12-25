--!strict
--[[
	The film that somebody is making, drawn in the world for them alone: the way of the camera, and a small camera with
	its number at each point, which shows where it looks and how much it sees.

		local show = World(scope, folder)
		show({ Film = film, Selected = 2, Base = CFrame.identity })

	Everything hangs on one part that nobody sees. It is moved along when the film goes along with somebody, so nothing is
	drawn again for that.
]]

local Client = script.Parent.Parent.Parent
local FilmPath = require(Client.Parent.Shared.FilmPath)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Theme = require(Client.Theme)

export type Scene = {
	Film: FilmPath.Film,
	--- The point that is chosen, or 0.
	Selected: number,
}

export type World = {
	Show: (scene: Scene) -> (),
	Move: (base: CFrame) -> (),
	IsVisible: (isVisible: boolean) -> (),
}

--- Pixels.
local WAY, CAMERA, CHOSEN = 4, 2, 4
--- Lines between two points, and how many of them there are between two dots, which are closer where it is slower.
local STEPS = 16
--- Studs from a point to the picture that it is drawn with, and the highest that this gets.
local DEPTH, HIGHEST = 1.6, 1.8
--- Pixels of a number.
local PLATE = 22

return function(scope: Scope.Scope, parent: Instance): World
	local anchor: Part = New(scope, "Part", {
		Name = "Base",
		Size = Vector3.one,
		Transparency = 1,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CFrame = CFrame.identity,
		Parent = parent,
	})
	local function lines(name: string, color: string, thickness: number, transparency: number)
		return New(scope, "WireframeHandleAdornment", {
			Name = name,
			Adornee = anchor,
			AlwaysOnTop = true,
			AdornCullingMode = Enum.AdornCullingMode.Never,
			Color3 = Theme.color(color),
			Thickness = thickness,
			Transparency = transparency,
			Parent = anchor,
		}) :: WireframeHandleAdornment
	end
	local way = lines("KeystoneFilmWay", "Accent", WAY, 0.15)
	local cameras = lines("KeystoneFilmCameras", "Text", CAMERA, 0.1)
	local chosen = lines("KeystoneFilmChosen", "Accent", CHOSEN, 0)

	--- By number of the point.
	local plates: { { Spot: Attachment, Gui: BillboardGui, Plate: Frame } } = {}
	local function plate(index: number)
		local known = plates[index]
		if known then
			return known
		end
		local spot: Attachment = New(scope, "Attachment", { Name = "Point", Parent = anchor })
		local back: Frame = New(scope, "Frame", {
			Name = "Plate",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(PLATE, PLATE),
			BackgroundColor3 = Theme.color("Base"),
			BackgroundTransparency = 0.05,
		}, {
			Shape.corner(scope, "Round"),
			Shape.stroke(scope, Theme.color("Accent")),
			Label(scope, {
				Text = tostring(index),
				Size = "Small",
				Font = "SemiBold",
				Props = {
					Name = "Number",
					Size = UDim2.fromScale(1, 1),
					TextXAlignment = Enum.TextXAlignment.Center,
				},
			}) :: Instance,
		})
		local gui: BillboardGui = New(scope, "BillboardGui", {
			Name = "Number",
			Adornee = spot,
			Size = UDim2.fromOffset(PLATE + 8, PLATE + 8),
			StudsOffsetWorldSpace = Vector3.new(0, 1.3, 0),
			AlwaysOnTop = true,
			LightInfluence = 0,
			Parent = anchor,
		}, { back })
		local made = { Spot = spot, Gui = gui, Plate = back }
		plates[index] = made
		return made
	end

	--- The lines of a small camera: its picture, how much it sees, and which way is up.
	local function draw(into: WireframeHandleAdornment, point: FilmPath.Point)
		local frame = FilmPath.ToFrame(point)
		local high = math.min(math.tan(math.rad(point.Fov / 2)) * DEPTH, HIGHEST)
		local wide = high * 16 / 9
		local function corner(x: number, y: number): Vector3
			return frame * Vector3.new(x * wide, y * high, -DEPTH)
		end
		local a, b, c, d = corner(-1, 1), corner(1, 1), corner(1, -1), corner(-1, -1)
		local eye = frame.Position
		local tip = frame * Vector3.new(0, high * 1.5, -DEPTH)
		local left, right = corner(-0.35, 1.08), corner(0.35, 1.08)
		into:AddLines({
			eye,
			a,
			eye,
			b,
			eye,
			c,
			eye,
			d, --
			a,
			b,
			b,
			c,
			c,
			d,
			d,
			a, --
			left,
			tip,
			tip,
			right,
			right,
			left,
		})
	end

	return {
		Show = function(scene)
			local points = scene.Film.Points
			way:Clear()
			cameras:Clear()
			chosen:Clear()
			if #points > 1 then
				local ends: { Vector3 } = {}
				local trace = FilmPath.New(scene.Film).Trace(STEPS)
				for index = 1, #trace - 1 do
					table.insert(ends, trace[index])
					table.insert(ends, trace[index + 1])
				end
				way:AddLines(ends)
			end
			for index, point in points do
				local isChosen = index == scene.Selected
				draw(if isChosen then chosen else cameras, point)
				local own = plate(index)
				own.Spot.Position = Vector3.new(point.X, point.Y, point.Z)
				own.Gui.Enabled = true
				own.Plate.BackgroundColor3 = Theme.color(if isChosen then "Selected" else "Base"):get()
			end
			for index = #points + 1, #plates do
				plates[index].Gui.Enabled = false
			end
		end,
		Move = function(base)
			if anchor.CFrame ~= base then
				anchor.CFrame = base
			end
		end,
		IsVisible = function(isVisible)
			-- Taken out of the world as a whole, so that not even a frame of it gets into a film.
			anchor.Parent = if isVisible then parent else nil
		end,
	}
end
