--!strict
--[[
	Shows a cape of the smooth style: moves the bones of a mesh, or the strips while there is no mesh.

	Animations may put joints and bones back in any frame, also those that they don't move. So a view remembers
	what it wrote, and Cloth.Keep writes it again when it is gone. Joints are taken over right after PreSimulation
	and bones are read when the picture is drawn. That makes PreSimulation the time to write a view without a
	mesh, and PreRender for one with a mesh.
]]

local Body = require(script.Parent.Body)
local Shape = require(script.Parent.Parent.Parent.Shared.CapeShape)
local Solver = require(script.Parent.Solver)

export type View = {
	Body: Body.Body,
	--- Nothing while the strips are shown.
	Mesh: MeshPart?,
	--- The bones in the middle by row, and those at the sides, left and right in turn.
	Middles: { Bone },
	Outers: { Bone },
	--- What was last written to the strips' joints or the bones in the middle, and to the bones at the sides.
	Poses: { CFrame },
	OuterPoses: { CFrame },
	--- Whether the bones at the sides aren't where they belong by themselves.
	IsSpread: boolean,
	Connections: { RBXScriptConnection },
}

local ROWS, COLUMNS, MIDDLE = Shape.Rows, Shape.Columns, Shape.Middle

local Cloth = {}

local function toVector3(value: vector): Vector3
	return Vector3.new(value.x, value.y, value.z)
end

--- Copies a property of a strip now and whenever it changes, such as when its wearer turns invisible.
local function follow(view: View, from: BasePart, mesh: MeshPart, property: string)
	local function copy()
		(mesh :: any)[property] = (from :: any)[property]
	end
	copy()
	table.insert(view.Connections, from:GetPropertyChangedSignal(property :: any):Connect(copy))
end

--- Gives a mesh the bones that move it. Roblox makes none for a mesh that a script loads, and they stay where they
--- are when a part changes its size, so each cape gets its own in the right place.
local function makeBones(view: View, mesh: MeshPart, size: Vector3)
	local bones = Shape.Bones()
	local made: { Bone } = {}
	for index, bone in bones do
		local instance = Instance.new("Bone")
		instance.Name = bone.Name
		local parent = bone.Parent and bones[bone.Parent]
		instance.Position = size
			* toVector3(if parent then bone.Position - parent.Position else bone.Position)
		instance.Parent = if bone.Parent then made[bone.Parent] else mesh
		made[index] = instance
	end
	for row = 1, ROWS do
		for column = 1, COLUMNS do
			table.insert(
				if column == MIDDLE then view.Middles else view.Outers,
				made[Shape.BoneIndex(row, column)]
			)
		end
	end
end

--- Shows a cape with a copy of the mesh, or with its strips. Cloth.Write comes right after.
function Cloth.New(body: Body.Body, template: MeshPart?): View
	local view: View = {
		Body = body,
		Middles = {},
		Outers = {},
		Poses = {},
		OuterPoses = {},
		IsSpread = false,
		Connections = {},
	}
	if not template then
		return view
	end
	local mesh = template:Clone()
	local size = Vector3.new(body.Scale * body.Widen, body.Scale, body.Scale)
	mesh.Size = template.Size * size
	makeBones(view, mesh, size)
	local top = body.Strips[1]
	for _, property in { "Color", "Material", "Transparency", "Reflectance" } do
		follow(view, top, mesh, property)
	end
	local weld = Instance.new("Weld")
	weld.Name = "CapeWeld"
	weld.Part0 = body.Torso
	weld.Part1 = mesh
	weld.C0 = body.Offset * CFrame.new(0, -Shape.Height / 2 * body.Scale, 0)
	weld.Parent = mesh
	mesh.CFrame = body.Torso.CFrame * weld.C0
	-- The camera script fades the player's own cape. It hears of the mesh later.
	mesh.LocalTransparencyModifier = top.LocalTransparencyModifier
	-- Inside the cape, so that it goes when the server takes that away.
	mesh.Parent = top.Parent
	view.Mesh = mesh
	Cloth.HideStrips(view)
	return view
end

--- Keeps the strips out of sight when there is a mesh. The camera script shows the player's own again, and so
--- does streaming when it brings them back.
function Cloth.HideStrips(view: View)
	if view.Mesh then
		for _, strip in view.Body.Strips do
			if strip.LocalTransparencyModifier ~= 1 then
				strip.LocalTransparencyModifier = 1
			end
		end
	end
end

--- Whether no part has gone. With streaming, parts leave while the folder they were in stays. What this device
--- made or changed may be lost then.
function Cloth.IsWhole(view: View): boolean
	local strips = view.Body.Strips
	local folder = strips[1].Parent
	if not folder or not view.Body.Torso.Parent or view.Mesh and view.Mesh.Parent ~= folder then
		return false
	end
	return strips[2].Parent == folder and strips[3].Parent == folder
end

--- Moves the bones to where the cape is. Solver.Pose comes first.
local function writeBones(view: View, cloth: Solver.Cloth)
	local isSpread = cloth.Wide or Solver.IsBlending(cloth)
	for row = 1, ROWS do
		local middle = cloth.Middles[row]
		local pose = CFrame.fromMatrix(
			Vector3.new(middle.x, middle.y + cloth.Length * row, middle.z),
			toVector3(cloth.Rights[row]),
			toVector3(cloth.Ups[row])
		)
		view.Middles[row].Transform = pose
		view.Poses[row] = pose
		if isSpread or view.IsSpread then
			for place = 0, 1 do
				local column = if place == 0 then MIDDLE - 1 else MIDDLE + 1
				local outer = Solver.Outer(cloth, row, column)
				local rest = cloth.Aside[(row - 1) * COLUMNS + column]
				local at = row * 2 - 1 + place
				local moved = CFrame.new(outer.x - rest, outer.y, outer.z)
				view.Outers[at].Transform = moved
				view.OuterPoses[at] = moved
			end
		end
	end
	view.IsSpread = isSpread
end

--- The turns of the strips' joints that put their ends on the middle column of the cape. Solver.Pose comes first.
function Cloth.GetTurns(view: View, cloth: Solver.Cloth): { CFrame }
	local turns: { CFrame } = if view.Mesh then {} else view.Poses
	local joints = view.Body.Joints
	local each = ROWS / #joints
	local above, turned = vector.zero, CFrame.identity
	for index, joint in joints do
		local at = each * index
		local row = math.min(math.floor(at), ROWS - 1)
		local from = if row > 0 then cloth.Middles[row] else vector.zero
		local below = from + (cloth.Middles[row + 1] - from) * (at - row)
		local up = vector.normalize(above - below)
		local side = cloth.Rights[math.min(row + 1, ROWS)]
		local right = vector.normalize(side - up * vector.dot(side, up))
		local turn = CFrame.fromMatrix(Vector3.zero, toVector3(right), toVector3(up))
		turns[index] = joint.C0.Rotation:Inverse() * turned:Inverse() * turn
		above, turned = below, turn
	end
	return turns
end

--- Shows the cape as it is now.
function Cloth.Write(view: View, cloth: Solver.Cloth)
	Solver.Pose(cloth)
	if view.Mesh then
		writeBones(view, cloth)
	else
		for index, turn in Cloth.GetTurns(view, cloth) do
			view.Body.Joints[index].Transform = turn
		end
	end
end

--- Writes the same again if something else has changed it. For frames in which the cape isn't written, of capes
--- that can be seen. Costs one look when nothing has: whatever puts one of the joints or bones back does so
--- with all.
function Cloth.Keep(view: View)
	local moved: { Bone | Motor6D } = if view.Mesh then view.Middles :: any else view.Body.Joints :: any
	if moved[1].Transform == view.Poses[1] then
		return
	end
	for index, pose in view.Poses do
		moved[index].Transform = pose
	end
	-- Otherwise they are where they belong by themselves.
	if view.IsSpread then
		for index, pose in view.OuterPoses do
			view.Outers[index].Transform = pose
		end
	end
end

--- Takes everything back, so that the cape is as the server made it.
function Cloth.Remove(view: View)
	for _, connection in view.Connections do
		connection:Disconnect()
	end
	if view.Mesh then
		for _, strip in view.Body.Strips do
			strip.LocalTransparencyModifier = view.Mesh.LocalTransparencyModifier
		end
		view.Mesh:Destroy()
	end
	for _, joint in view.Body.Joints do
		joint.Transform = CFrame.identity
	end
end

return Cloth
