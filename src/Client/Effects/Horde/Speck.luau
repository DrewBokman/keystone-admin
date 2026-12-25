--!strict
--[[
	A bot far away: a block for the body with its arms, one for the legs and one for the head, in the colours of the avatar. Also
	gray, for one whose look hasn't arrived yet. None of them moves against another one, so nothing has to be joined.
]]

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Figure = require(script.Parent.Figure)
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- What it is made of, the size of each, and where that is from the root, for a body whose root is Figure.FOOT studs over the
--- ground.
type Block = { Name: string, Size: Vector3, At: Vector3 }
local BLOCKS: { Block } = {
	{ Name = "Torso", Size = Vector3.new(3.7, 2, 1), At = Vector3.zero },
	{ Name = "Legs", Size = Vector3.new(2, 2, 1), At = Vector3.new(0, -2, 0) },
	{ Name = "Head", Size = Vector3.new(1.2, 1.2, 1.2), At = Vector3.new(0, 1.6, 0) },
}

local Speck = {}

--- Makes what all specks of a look are copied from, or the gray one without a model.
function Speck.Prepare(model: Model?, look: Wire.Look?): Model
	local copy = Instance.new("Model")
	copy.Name = Kit.Name()
	local scale = if look then look.Foot / Figure.FOOT else 1
	local colors: { [string]: Color3 } = if model then Figure.Colors(model, false) :: any else {}
	for _, block in BLOCKS do
		local part = Kit.Part(block.Name, block.Size * scale, colors[block.Name] or Look.UNKNOWN)
		part.Anchored = true
		part.Parent = copy
	end
	return copy
end

function Speck.new(template: Model, look: Wire.Look?, parent: Instance): Body
	local model = template:Clone()
	local away = Kit.Away()
	local scale = if look then look.Foot / Figure.FOOT else 1
	local parts: { BasePart }, offsets: { CFrame } = {}, {}
	for index, block in BLOCKS do
		local part = model:FindFirstChild(block.Name) :: BasePart
		part.CFrame = away
		parts[index], offsets[index] = part, CFrame.new(block.At * scale)
	end
	model.Parent = parent
	return {
		Level = 1,
		Look = look,
		Instance = model,
		Parts = parts,
		Offsets = offsets,
		Away = away,
		ShownAt = 0,
		Flush = 0,
		First = 0,
		Own = nil,
	}
end

--- It only moves as a whole. Nobody sees from there where a head without a face looks.
function Speck.Show(body: Body, _entry: Book.Entry, now: number, _isAtOnce: boolean): boolean
	body.ShownAt = now
	return false
end

function Speck.Rest(_body: Body) end

return Speck
