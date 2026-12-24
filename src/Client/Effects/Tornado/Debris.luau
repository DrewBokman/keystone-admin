--!strict
--[[
	Loose things that fly around the foot. They are only drawn: nobody can be hit by one, and none of them is a part of
	the map. Each is picked up at the edge, carried up and around, and let go again.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local TAU = 2 * math.pi
local LEVEL = Vector3.new(1, 0, 1)
--- How many there are for each strength, before the share of the tier.
local COUNTS = { 10, 20, 30, 40, 50 }
--- One in how many is large.
local LARGE = 3
--- None is this close to the camera, where it would fill the picture, and with less motion none for some way.
local ASIDE, CALM_ASIDE = 12, 25
--- Pieces grow and shrink at the ends of their flight, in so many steps, since every change costs something.
local STEPS = 5

type Piece = {
	Angle: number,
	Out: number,
	--- Seconds that one flight takes, and how far it was when all began.
	Life: number,
	Start: number,
	--- Highest place, in heights of the dust.
	Top: number,
	Axis: Vector3,
	Roll: number,
	Size: Vector3,
	--- How much of it is there, from 0 to STEPS.
	Step: number,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind = stage.Kind
	local count = math.ceil(COUNTS[stage.Strength] * stage.Tier.Debris * if stage.Reduced then 0.5 else 1)
	local random = Random.new(stage.Seed + 5)
	local parts: { BasePart }, frames: { CFrame }, pieces: { Piece } = {}, {}, {}
	for index = 1, count do
		local sorts = if index % LARGE == 0 then Look.BOARDS else Look.BITS
		local sort = sorts[random:NextInteger(1, #sorts)]
		local size = sort.Size * random:NextNumber(0.7, 1.3) * (0.8 + 0.08 * stage.Strength)
		parts[index] = Stage.part(scope, "Debris", {
			Size = size,
			Color = sort.Color,
			Material = sort.Material,
			Parent = stage.Base,
		})
		frames[index] = CFrame.new(stage.Origin)
		pieces[index] = {
			Angle = random:NextNumber(0, TAU),
			Out = random:NextNumber(0.75, 1.9),
			Life = random:NextNumber(5, 9),
			Start = random:NextNumber(0, 9),
			Top = random:NextNumber(0.3, 1.9),
			Axis = random:NextUnitVector(),
			Roll = random:NextNumber(2, 6),
			Size = size,
			Step = 0,
		}
	end
	return function(camera)
		local t = stage.T
		local power = Timeline.power(kind, t)
		local turned = stage.Turned
		local aside = if stage.Reduced then CALM_ASIDE else ASIDE
		local most = if stage.Strained then count / 2 else count
		for index, piece in pieces do
			local place = ((t + piece.Start) % piece.Life) / piece.Life
			local arch = math.sin(math.pi * place)
			local high = piece.Top * kind.DustHeight * arch ^ 1.3
			local v = high / kind.Height
			local out = (Stage.radius(stage, v) + 0.35 * kind.Dust) * piece.Out * (1.25 - 0.5 * arch) + 2
			local angle = piece.Angle - kind.Spin * 0.75 / piece.Out ^ 0.7 * turned
			local spot = Stage.axis(stage, v) * LEVEL
				+ Vector3.new(math.cos(angle) * out, stage.Foot.Y + high + 0.6, math.sin(angle) * out)
			frames[index] = CFrame.new(spot) * CFrame.fromAxisAngle(piece.Axis, piece.Roll * turned)
			-- It comes and goes at the ends of its flight. The first ones fly before the wind is at its strongest.
			local solid = math.clamp(math.min(place, 1 - place) * 12, 0, 1)
				* math.clamp(power * 3 - 2 * index / count, 0, 1)
			if index > most or (spot - camera.CFrame.Position).Magnitude < aside then
				solid = 0
			end
			local step = math.round(solid * STEPS)
			if step ~= piece.Step then
				local part = parts[index]
				if (step == 0) ~= (piece.Step == 0) then
					part.Transparency = if step == 0 then 1 else 0
				end
				if step > 0 then
					part.Size = piece.Size * step / STEPS
				end
				piece.Step = step
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
