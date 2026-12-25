--!strict
--[[
	Pieces of the ground and of what stands on it that are torn off and fall into the black hole. They tremble, lift off, go
	around it ever faster, and in the end they are stretched into glowing threads, since their near side is pulled so much
	harder than their far one.

	They are only drawn: nobody can be hit by one, and what they seem to be torn off stays as it is. Each has the color and
	material of the place that it comes from.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Course = require(script.Parent.Course)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
--- Studs from below the middle where they come from, and seconds that they are on their way.
local AWAY, LIFE = NumberRange.new(12, 96), NumberRange.new(3.4, 6.2)
--- How far around they get, in radians, and how large they are, in studs. One in so many is larger.
local TURNS, SIZE, LARGE, LARGER = NumberRange.new(4.5, 8), NumberRange.new(0.4, 1.4), 7, 2.2
--- What broken ground looks like: mostly splinters, hardly any blocks.
local SHAPES = { "WedgePart", "CornerWedgePart", "WedgePart", "CornerWedgePart", "Part" }
--- The part of the way in which they come out of the ground, and from which on they are stretched and glow.
local OUT, STRETCHED = 0.07, 0.72
--- How much longer and thinner they are at the end.
local LONGER, THINNER = 7, 0.05
--- None is seen this close to the camera, where it would fill the picture, and with less motion none for some way.
local ASIDE, CALM_ASIDE = 15, 28
--- Studs above the middle's ground from which the ground is looked for, and how far down.
local HIGHER, LOWER = 34, 80

type Piece = {
	From: Vector3,
	Angle: number,
	Away: number,
	Turns: number,
	Began: number,
	Life: number,
	Size: Vector3,
	Color: Color3,
	Axis: Vector3,
	Roll: number,
	Glows: boolean,
	IsSeen: boolean,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local random = Random.new(stage.Seed + 71)
	local count = math.ceil(stage.Tier.Debris * if stage.Reduced then 0.5 else 1)
	local parts: { BasePart }, frames: { CFrame }, pieces: { Piece } = {}, {}, {}
	for index = 1, count do
		parts[index] = Kit.part(scope, SHAPES[random:NextInteger(1, #SHAPES)], {
			Name = "Debris",
			Transparency = 1,
			Size = Vector3.one,
			CFrame = CFrame.new(stage.Origin - Vector3.new(0, 30, 0)),
			CastShadow = stage.Tier.Shadows and index % 3 == 0,
			Parent = stage.Base,
		})
		frames[index] = parts[index].CFrame
		pieces[index] = {
			From = stage.Origin,
			Angle = 0,
			Away = 0,
			Turns = 0,
			-- The first ones leave one after another.
			Began = Timeline.PULLS + random:NextNumber(0, LIFE.Max),
			Life = 0,
			Size = Vector3.one,
			Color = Look.WHITE,
			Axis = Vector3.xAxis,
			Roll = 0,
			Glows = false,
			IsSeen = false,
		}
	end

	--- Sends one off from somewhere else.
	local function start(index: number, piece: Piece)
		piece.Angle = random:NextNumber(0, TAU)
		piece.Away = random:NextNumber(AWAY.Min, AWAY.Max) * stage.Scale
		piece.Turns = random:NextNumber(TURNS.Min, TURNS.Max)
		piece.Life = random:NextNumber(LIFE.Min, LIFE.Max)
		piece.Axis, piece.Roll = random:NextUnitVector(), random:NextNumber(1.5, 5)
		local out = Vector3.new(math.cos(piece.Angle), 0, math.sin(piece.Angle)) * piece.Away
		local above = stage.Origin + out + Vector3.new(0, HIGHER, 0)
		local hit = Workspace:Raycast(above, Vector3.new(0, -HIGHER - LOWER, 0))
		local place = if hit then hit.Position else stage.Origin + out
		local color, material = Kit.ground(place, if hit then hit.Normal else Vector3.yAxis)
		local size = random:NextNumber(SIZE.Min, SIZE.Max)
			* (if index % LARGE == 0 then LARGER else 1)
			* (0.6 + 0.4 * stage.Scale)
		piece.From = place - Vector3.new(0, size, 0)
		piece.Size = size * Vector3.new(1, random:NextNumber(0.2, 0.65), random:NextNumber(0.7, 1.9))
		piece.Color = Kit.scale(color, random:NextNumber(0.75, 1.1))
		piece.Glows = false
		local part = parts[index]
		part.Size, part.Color, part.Material = piece.Size, piece.Color, material
	end

	return function(camera)
		local t = stage.T
		local eye = camera.CFrame.Position
		local aside = if stage.Reduced then CALM_ASIDE else ASIDE
		local most = math.ceil(count * stage.Strain)
		local falls, flash = Timeline.times(stage.Seconds)
		-- In the moment of nothing there is nothing.
		local isOver = t > flash - Timeline.HUSH
		for index, piece in pieces do
			local share = if piece.Life > 0 then (t - piece.Began) / piece.Life else 1
			if share >= 1 and t >= piece.Began and stage.Pull > 0.1 and t < falls - 1.5 then
				-- Somebody who joins late doesn't see all of them begin at once.
				local isLate = t - piece.Began > 2 * LIFE.Max
				start(index, piece)
				piece.Began = if isLate then t - random:NextNumber(0, 0.6) * piece.Life else t
				share = (t - piece.Began) / piece.Life
			end
			local part = parts[index]
			local isSeen = share >= 0 and share < 1 and piece.Life > 0 and index <= most and not isOver
			if isSeen then
				local place = Course.spiral(stage, piece.From, piece.Angle, piece.Away, piece.Turns, share)
				local out = smooth(0, OUT, share)
				-- It shakes loose first.
				place += Vector3.new(0, (out - 1) * 0.5 * piece.Size.Y, 0)
				-- Large ones even farther away, where they still look like rock.
				isSeen = (place - eye).Magnitude > aside * if index % LARGE == 0 then LARGER else 1
				local after = Course.spiral(
					stage,
					piece.From,
					piece.Angle,
					piece.Away,
					piece.Turns,
					math.min(share + 0.004, 1)
				)
				local pulled = smooth(STRETCHED, 0.98, share)
				local tumble = CFrame.fromAxisAngle(piece.Axis, piece.Roll * (t - piece.Began))
				local way = after - place
				if pulled > 0 and way.Magnitude > 1e-3 then
					local along = CFrame.lookAlong(place, way.Unit)
					frames[index] = (CFrame.new(place) * tumble):Lerp(along, math.min(3 * pulled, 1))
					local thin = 1 + (THINNER - 1) * pulled ^ 0.5
					part.Size = piece.Size * Vector3.new(thin, thin, 1 + (LONGER - 1) * pulled ^ 1.5)
					part.Color = piece.Color:Lerp(Look.gas(0.35 + 0.5 * pulled, 1), math.min(1.6 * pulled, 1))
					if not piece.Glows and pulled > 0.35 then
						piece.Glows = true
						part.Material = Enum.Material.Neon
					end
				else
					frames[index] = CFrame.new(place) * tumble
				end
			end
			if isSeen ~= piece.IsSeen then
				piece.IsSeen = isSeen
				part.Transparency = if isSeen then 0 else 1
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
