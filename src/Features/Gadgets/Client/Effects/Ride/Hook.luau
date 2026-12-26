--!strict
--- The hook of a grapple hook on its way: three claws that open where it holds on, and dust and sparks there.

local Look = require("@Client/Effects/Wield/Look")
local Colors = require("./Look")
local Make = require("@Client/Effects/Wield/Make")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")

export type Hook = {
	--- Puts it somewhere with its tip pointing along a way. With a normal it holds on to a surface there.
	Set: (place: Vector3, way: Vector3, normal: Vector3?) -> (),
	--- Shows once that it has bitten into something.
	Hit: (normal: Vector3?) -> (),
}

--- Studs that the hook is away from what it holds on to.
local OUT = 0.25
local STEEL, CLAW = Colors.STEEL, Colors.CLAW

return function(scope: Scope.Scope, parent: Instance): Hook
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local pieces: { { Part: Part, At: (open: number) -> CFrame } } = {}
	local function add(size: Vector3, color: Color3, shape: Enum.PartType, at: (open: number) -> CFrame)
		table.insert(pieces, {
			At = at,
			Part = Make.Part(scope, {
				Name = "Hook",
				Shape = shape,
				Size = size,
				Color = color,
				Material = Enum.Material.Metal,
				Parent = parent,
			}),
		})
	end
	add(Vector3.new(0.9, 0.24, 0.24), STEEL, Enum.PartType.Cylinder, function()
		return CFrame.new(0, 0, 0.45) * along
	end)
	for index = 1, 3 do
		local turn = CFrame.Angles(0, 0, index * 2 * math.pi / 3)
		add(Vector3.new(0.16, 0.7, 0.16), STEEL, Enum.PartType.Block, function(open)
			return turn * CFrame.Angles(0.5 - open * 0.5, 0, 0) * CFrame.new(0, 0.3, 0)
		end)
		add(Vector3.new(0.14, 0.44, 0.14), CLAW, Enum.PartType.Block, function(open)
			return turn
				* CFrame.Angles(0.5 - open * 0.5, 0, 0)
				* CFrame.new(0, 0.6, -0.12)
				* CFrame.Angles(-1.1, 0, 0)
		end)
	end
	local puff = Make.Base(scope, "KeystoneHookPuff", parent)
	local dust: ParticleEmitter = New(scope, "ParticleEmitter", { Parent = puff }, nil, Look.DUST)
	local sparks: ParticleEmitter = New(scope, "ParticleEmitter", { Parent = puff }, nil, Look.SPARKS)
	dust.Size, dust.Speed = NumberSequence.new(0.8, 2.6), NumberRange.new(4, 9)
	sparks.Size, sparks.Speed = NumberSequence.new(0.3, 0.05), NumberRange.new(12, 26)

	local last = Vector3.zero
	return {
		Set = function(place, way, normal)
			last = place
			local into = if normal then -normal else way
			local at = place - into * (if normal then OUT else 0)
			local up = if math.abs(into.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
			local frame = CFrame.lookAt(at, at + into, up)
			local open = if normal then 1 else 0
			for _, piece in pieces do
				piece.Part.CFrame = frame * piece.At(open)
			end
		end,
		Hit = function(normal)
			puff.CFrame = Make.Upon(last, normal or Vector3.yAxis)
			dust:Emit(5)
			sparks:Emit(7)
		end,
	}
end
