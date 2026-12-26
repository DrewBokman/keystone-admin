--!nocheck
-- Parts, models, the camera and spatial queries. There is no physics: parts stay where they are put.
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector3, Vector2, CFrame = Datatypes.Vector3, Datatypes.Vector2, Datatypes.CFrame
local throw = Context.throw
local read, store = Instances.read, Instances.store

------------------------------------------------------------------------------------------- BasePart

local function degrees(x, y, z)
	return Vector3.new(math.deg(x), math.deg(y), math.deg(z))
end
local function partsOf(record)
	local parts = {}
	Instances.descend(record, function(child)
		if Api.isA(child.class, "BasePart") then
			table.insert(parts, child)
		end
	end)
	return parts
end

--- Rounding makes rotations a little too long or short. Without this, moving a model doubles that every time, until its
--- position isn't a number any more. Roblox keeps them clean as well.
local function straight(frame)
	return if math.abs(frame.RightVector.Magnitude - 1) > 1e-6 then frame:Orthonormalize() else frame
end

local function setCFrame(record, value)
	local old = read(record, "CFrame")
	store(record, "CFrame", value)
	-- The limbs are jointed to the root, so they come along.
	local parent = record.parent
	if
		parent
		and read(record, "Name") == "HumanoidRootPart"
		and Instances.childOfClass(parent, "Humanoid")
	then
		local delta = value * old:Inverse()
		for _, part in partsOf(parent) do
			if part ~= record then
				store(part, "CFrame", straight(delta * read(part, "CFrame")))
			end
		end
	end
end
Instances.define("setters", "BasePart", {
	CFrame = setCFrame,
	Position = function(record, value)
		setCFrame(record, read(record, "CFrame").Rotation + value)
	end,
	Orientation = function(record, value)
		setCFrame(
			record,
			CFrame.new(read(record, "CFrame").Position)
				* CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
		)
	end,
	Rotation = function(record, value)
		setCFrame(
			record,
			CFrame.new(read(record, "CFrame").Position)
				* CFrame.Angles(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
		)
	end,
	BrickColor = function(record, value)
		store(record, "Color", value.Color)
	end,
	Velocity = function(record, value)
		store(record, "AssemblyLinearVelocity", value)
	end,
	RotVelocity = function(record, value)
		store(record, "AssemblyAngularVelocity", value)
	end,
	Size = function(record, value)
		store(
			record,
			"Size",
			Vector3.new(
				math.clamp(value.X, 0.001, 2048),
				math.clamp(value.Y, 0.001, 2048),
				math.clamp(value.Z, 0.001, 2048)
			)
		)
	end,
})

local function mass(record)
	local size = read(record, "Size")
	if read(record, "Massless") then
		return 0
	end
	return size.X * size.Y * size.Z * 0.7
end
local function assemblyRoot(record)
	local parent = record.parent
	if parent and Instances.childOfClass(parent, "Humanoid") then
		return Instances.childNamed(parent, "HumanoidRootPart") or record
	end
	return record
end
Instances.define("getters", "BasePart", {
	Position = function(record)
		return read(record, "CFrame").Position
	end,
	Orientation = function(record)
		return degrees(read(record, "CFrame"):ToOrientation())
	end,
	Rotation = function(record)
		return degrees(read(record, "CFrame"):ToEulerAnglesXYZ())
	end,
	BrickColor = function(record)
		return Datatypes.BrickColor.new(read(record, "Color"))
	end,
	Velocity = function(record)
		return Instances.get(record, "AssemblyLinearVelocity")
	end,
	RotVelocity = function(record)
		return Instances.get(record, "AssemblyAngularVelocity")
	end,
	Mass = mass,
	AssemblyMass = function(record)
		local root = assemblyRoot(record)
		if root ~= record or root.props.Name == "HumanoidRootPart" then
			local total = 0
			for _, part in partsOf(root.parent) do
				total += mass(part)
			end
			return total
		end
		return mass(record)
	end,
	AssemblyRootPart = function(record)
		return assemblyRoot(record).proxy
	end,
	AssemblyCenterOfMass = function(record)
		return read(assemblyRoot(record), "CFrame").Position
	end,
})
Instances.define("changed", "BasePart", {
	-- Moving a part also announces the properties derived from its CFrame.
	CFrame = function(record, value, old, _, audience)
		for _, derived in { "Position", "Orientation", "Rotation" } do
			if derived ~= "Position" or value.Position ~= old.Position then
				Instances.notify(record, derived, Instances.get(record, derived), nil, audience)
			end
		end
	end,
	Color = function(record, value)
		Instances.notify(record, "BrickColor", value, nil)
	end,
})

local function breakJoints(record)
	local joints = {}
	Instances.descend(record, function(child)
		if Api.isA(child.class, "JointInstance") or Api.isA(child.class, "WeldConstraint") then
			table.insert(joints, child)
		end
	end)
	for _, joint in joints do
		Instances.destroy(joint)
	end
	if Instances.childOfClass(record, "Humanoid") then
		Instances.set(Instances.childOfClass(record, "Humanoid"), "Health", 0)
	end
end

local function isAnchored(record)
	return read(assemblyRoot(record), "Anchored") or read(record, "Anchored")
end
local function checkOwnership(record)
	if not Instances.isServerView(Context.side) then
		throw("Network Ownership API can only be called from the Server")
	elseif isAnchored(record) then
		throw("Network Ownership API cannot be called on Anchored parts or parts welded to Anchored parts.")
	elseif not record.world:inGame(record) then
		throw("Can only call Network Ownership API on a part that is descendent of Workspace")
	end
end

Instances.define("methods", "BasePart", {
	SetNetworkOwner = function(record, _, player)
		checkOwnership(record)
		local root = assemblyRoot(record)
		-- Without a player it is the server's, and stays so.
		root.networkOwner, root.isOwnerFixed = player, true
	end,
	SetNetworkOwnershipAuto = function(record)
		checkOwnership(record)
		local root = assemblyRoot(record)
		root.networkOwner, root.isOwnerFixed = nil, nil
	end,
	GetNetworkOwner = function(record, world)
		checkOwnership(record)
		local root = assemblyRoot(record)
		return root.networkOwner or (if root.isOwnerFixed then nil else world:playerOfCharacter(root.parent))
	end,
	GetNetworkOwnershipAuto = function(record)
		return not assemblyRoot(record).isOwnerFixed
	end,
	CanSetNetworkOwnership = function(record)
		return not isAnchored(record), if isAnchored(record) then "Anchored" else nil
	end,
	GetMass = mass,
	GetTouchingParts = function(record, world)
		return world:partsNear(function(part)
			return part ~= record and world:boxesOverlap(record, part)
		end)
	end,
	--- Those of a character hang together. Others by welds, wherever these are, also with a character.
	GetConnectedParts = function(record)
		local welds, top = {}, record
		while top.parent do
			top = top.parent
		end
		Instances.descend(top, function(child)
			if Api.isA(child.class, "Weld") or Api.isA(child.class, "WeldConstraint") then
				local one, other = child.props.Part0, child.props.Part1
				if one and other and child.props.Enabled ~= false then
					table.insert(welds, { Instances.record(one), Instances.record(other) })
				end
			end
		end)
		local list, isIn = {}, {}
		local function add(part)
			if isIn[part] then
				return
			end
			isIn[part] = true
			table.insert(list, part.proxy)
			local root = assemblyRoot(part)
			if root.props.Name == "HumanoidRootPart" then
				for _, other in partsOf(root.parent) do
					add(other)
				end
			end
			for _, weld in welds do
				if weld[1] == part or weld[2] == part then
					add(if weld[1] == part then weld[2] else weld[1])
				end
			end
		end
		add(record)
		return list
	end,
	GetJoints = function(record)
		local joints = {}
		Instances.descend(record.parent or record, function(child)
			-- What a device made for itself is there for nobody else.
			if not Instances.visible(child, Context.side) then
				return
			end
			if Api.isA(child.class, "JointInstance") then
				if child.props.Part0 == record.proxy or child.props.Part1 == record.proxy then
					table.insert(joints, child.proxy)
				end
			elseif Api.isA(child.class, "Constraint") then
				for _, name in { "Attachment0", "Attachment1" } do
					local attachment = Instances.record(child.props[name])
					if attachment and attachment.parent == record then
						table.insert(joints, child.proxy)
						break
					end
				end
			end
		end)
		return joints
	end,
	-- As many as there are anywhere in the world, since they needn't be near the part.
	GetNoCollisionConstraints = function(record)
		local constraints, top = {}, record
		while top.parent do
			top = top.parent
		end
		Instances.descend(top, function(child)
			if Api.isA(child.class, "NoCollisionConstraint") then
				if child.props.Part0 == record.proxy or child.props.Part1 == record.proxy then
					table.insert(constraints, child.proxy)
				end
			end
		end)
		return constraints
	end,
	IsGrounded = isAnchored,
	BreakJoints = breakJoints,
	MakeJoints = function() end,
	ApplyImpulse = function(record, _, impulse)
		local root = assemblyRoot(record)
		local velocity = Instances.get(root, "AssemblyLinearVelocity")
		store(
			root,
			"AssemblyLinearVelocity",
			velocity + impulse / math.max(0.001, Instances.get(root, "AssemblyMass"))
		)
	end,
	ApplyAngularImpulse = function(record, _, impulse)
		local root = assemblyRoot(record)
		local velocity = Instances.get(root, "AssemblyAngularVelocity")
		store(
			root,
			"AssemblyAngularVelocity",
			velocity + impulse / math.max(0.001, Instances.get(root, "AssemblyMass"))
		)
	end,
	GetVelocityAtPosition = function(record)
		return Instances.get(assemblyRoot(record), "AssemblyLinearVelocity")
	end,
})
Instances.fires("BasePart.Touched BasePart.TouchEnded")

---------------------------------------------------------------------------------------------- Model

--- Center and size of the axis-aligned box around some parts.
local function bounds(parts)
	local low, high
	for _, part in parts do
		local cframe, size = read(part, "CFrame"), read(part, "Size")
		local reach = cframe.XVector:Abs() * size.X
			+ cframe.YVector:Abs() * size.Y
			+ cframe.ZVector:Abs() * size.Z
		local center = cframe.Position
		low = if low then low:Min(center - reach / 2) else center - reach / 2
		high = if high then high:Max(center + reach / 2) else center + reach / 2
	end
	if not low then
		return Vector3.zero, Vector3.zero
	end
	return (low + high) / 2, high - low
end

local function primaryPart(record)
	local part = read(record, "PrimaryPart")
	return if part then Instances.record(part) else nil
end

local function pivotOf(record)
	if Api.isA(record.class, "BasePart") then
		return read(record, "CFrame") * read(record, "PivotOffset")
	end
	local primary = primaryPart(record)
	if primary then
		return read(primary, "CFrame") * read(primary, "PivotOffset")
	elseif record.props.WorldPivot then
		return record.props.WorldPivot
	end
	return CFrame.new((bounds(partsOf(record))))
end

local function pivotTo(record, target)
	-- Otherwise tiny errors double with every call.
	local delta = (target * pivotOf(record):Inverse()):Orthonormalize()
	if Api.isA(record.class, "BasePart") then
		store(record, "CFrame", straight(delta * read(record, "CFrame")))
		return
	end
	for _, part in partsOf(record) do
		store(part, "CFrame", straight(delta * read(part, "CFrame")))
	end
	if not primaryPart(record) then
		store(record, "WorldPivot", target)
	end
end
Instances.define("methods", "PVInstance", {
	GetPivot = pivotOf,
	PivotTo = function(record, _, target)
		pivotTo(record, target)
	end,
})

Instances.define("methods", "Model", {
	GetBoundingBox = function(record)
		local center, size = bounds(partsOf(record))
		return CFrame.new(center), size
	end,
	GetExtentsSize = function(record)
		return select(2, bounds(partsOf(record)))
	end,
	MoveTo = function(record, _, position)
		pivotTo(record, pivotOf(record).Rotation + position)
	end,
	TranslateBy = function(record, _, offset)
		pivotTo(record, pivotOf(record) + offset)
	end,
	SetPrimaryPartCFrame = function(record, _, target)
		if not primaryPart(record) then
			throw(
				"Model:SetPrimaryPartCFrame() failed because no PrimaryPart has been set, or the PrimaryPart no longer exists."
			)
		end
		pivotTo(record, target)
	end,
	GetPrimaryPartCFrame = function(record)
		return read(primaryPart(record), "CFrame")
	end,
	BreakJoints = breakJoints,
	MakeJoints = function() end,
	GetScale = function(record)
		return record.scale or 1
	end,
	ScaleTo = function(record, _, scale)
		if scale <= 0 then
			throw("Scale must be greater than 0")
		end
		local pivot, factor = pivotOf(record), scale / (record.scale or 1)
		record.scale = scale
		for _, part in partsOf(record) do
			local offset = pivot:ToObjectSpace(read(part, "CFrame"))
			store(part, "Size", read(part, "Size") * factor)
			store(part, "CFrame", pivot * (offset.Rotation + offset.Position * factor))
		end
		-- What holds it together grows with it.
		Instances.descend(record, function(child)
			local class = child.class.name
			if class == "Motor6D" or class == "Weld" then
				for _, name in { "C0", "C1" } do
					local frame = read(child, name)
					store(child, name, frame.Rotation + frame.Position * factor)
				end
			elseif class == "Attachment" and child.parent and child.parent.class.name ~= "Terrain" then
				local frame = read(child, "CFrame")
				store(child, "CFrame", frame.Rotation + frame.Position * factor)
			elseif class == "SpecialMesh" then
				-- Other shapes are as large as their part. A file has a size of its own.
				if read(child, "MeshType") == Enum.MeshType.FileMesh then
					Instances.set(child, "Scale", read(child, "Scale") * factor)
				end
				Instances.set(child, "Offset", read(child, "Offset") * factor)
			end
		end)
		-- Scaling a character keeps it standing at the right height.
		local humanoid = Instances.childOfClass(record, "Humanoid")
		if humanoid then
			Instances.set(humanoid, "HipHeight", read(humanoid, "HipHeight") * factor)
		end
	end,
	GetPersistentPlayers = function()
		return {}
	end,
})
Instances.define("getters", "Model", {
	Scale = function(record)
		return record.scale or 1
	end,
	WorldPivot = function(record)
		return pivotOf(record)
	end,
})
Instances.define("setters", "Model", {
	PrimaryPart = function(record, value)
		if value ~= nil and not Instances.isDescendantOf(Instances.record(value), record) then
			-- The engine drops it silently at the end of the frame.
			value = nil
		end
		store(record, "PrimaryPart", value)
	end,
})

Instances.define("getters", "Attachment", {
	Position = function(record)
		return read(record, "CFrame").Position
	end,
	WorldCFrame = function(record)
		local parent = record.parent
		return (
			if parent and Api.isA(parent.class, "BasePart") then read(parent, "CFrame") else CFrame.identity
		) * read(record, "CFrame")
	end,
	WorldPosition = function(record)
		return Instances.get(record, "WorldCFrame").Position
	end,
})
Instances.define("methods", "Attachment", {
	--- Every constraint that this is an end of, wherever that is in the world.
	GetConstraints = function(record)
		local constraints, top = {}, record
		while top.parent do
			top = top.parent
		end
		Instances.descend(top, function(child)
			if
				Api.isA(child.class, "Constraint")
				and (child.props.Attachment0 == record.proxy or child.props.Attachment1 == record.proxy)
			then
				table.insert(constraints, child.proxy)
			end
		end)
		return constraints
	end,
})
Instances.define("setters", "Attachment", {
	Position = function(record, value)
		store(record, "CFrame", read(record, "CFrame").Rotation + value)
	end,
	WorldPosition = function(record, value)
		local parent = record.parent
		store(record, "CFrame", CFrame.new(read(parent, "CFrame"):PointToObjectSpace(value)))
	end,
})

---------------------------------------------------------------------------------------------- queries

local function considered(params, part)
	if not read(part, if params and params.RespectCanCollide then "CanCollide" else "CanQuery") then
		return false
	elseif not params then
		return true
	end
	local matches = false
	for _, instance in params.FilterDescendantsInstances do
		local root = Instances.record(instance)
		if part == root or Instances.isDescendantOf(part, root) then
			matches = true
			break
		end
	end
	return matches == (params.FilterType == Enum.RaycastFilterType.Include)
end

--- The parts in the workspace that the side of now sees. The server asks for them all the time, so its list is kept until
--- something is added, moved to another parent or removed.
local function partsInWorkspace(world)
	local isServer = Context.side ~= nil and Instances.isServerView(Context.side)
	local kept = world.partsOfServer
	if isServer and kept and kept.version == world.treeVersion then
		return kept
	end
	local parts = { version = world.treeVersion }
	Instances.descend(world:serviceRecord("Workspace"), function(record)
		if Api.isA(record.class, "BasePart") and record.class.name ~= "Terrain" then
			table.insert(parts, record)
		end
	end, Context.side)
	if isServer then
		world.partsOfServer = parts
	end
	return parts
end

--- Whether a query in a collision group passes through a part because of the group that the part is in.
local function passesByGroup(world, params, part): boolean
	return next(world.uncollidable) ~= nil
		and params ~= nil
		and world.uncollidable[`{params.CollisionGroup}|{read(part, "CollisionGroup")}`] == true
end

--- Parts in the workspace that pass a predicate, as instances.
function World:partsNear(predicate, params)
	local result = {}
	local limit = if params and params.MaxParts > 0 then params.MaxParts else math.huge
	for _, record in ipairs(partsInWorkspace(self)) do
		if
			#result < limit
			and considered(params, record)
			and not passesByGroup(self, params, record)
			and predicate(record)
		then
			table.insert(result, record.proxy)
		end
	end
	return result
end

--- Whether the axis-aligned boxes around two parts overlap.
function World:boxesOverlap(a, b): boolean
	local centerA, sizeA = bounds({ a })
	local centerB, sizeB = bounds({ b })
	local gap = (centerA - centerB):Abs() - (sizeA + sizeB) / 2
	return gap.X < 0 and gap.Y < 0 and gap.Z < 0
end

--- Where a part is, roughly: its middle and how far any corner is from it. Kept until it moves.
local function around(part)
	local cframe, size = read(part, "CFrame"), read(part, "Size")
	local kept = part.around
	if not kept or not rawequal(kept.cframe, cframe) or not rawequal(kept.size, size) then
		local center = cframe.Position
		kept = {
			cframe = cframe,
			size = size,
			x = center.X,
			y = center.Y,
			z = center.Z,
			reach = size.Magnitude / 2,
		}
		part.around = kept
	end
	return kept
end

--- Returns a function that says whether a part is anywhere near a line, which is much quicker than looking where that hits it.
local function nearLine(origin, direction)
	local x, y, z = origin.X + direction.X / 2, origin.Y + direction.Y / 2, origin.Z + direction.Z / 2
	local alongX, alongY, alongZ =
		math.abs(direction.X / 2), math.abs(direction.Y / 2), math.abs(direction.Z / 2)
	return function(part): boolean
		local box = around(part)
		return math.abs(box.x - x) <= alongX + box.reach
			and math.abs(box.y - y) <= alongY + box.reach
			and math.abs(box.z - z) <= alongZ + box.reach
	end
end

--- Where a ray enters an oriented box: distance and normal, or nothing.
local function hitBox(origin, direction, part)
	local cframe, half = read(part, "CFrame"), read(part, "Size") / 2
	local o, d = cframe:PointToObjectSpace(origin), cframe:VectorToObjectSpace(direction)
	local near, far, normal = 0, 1, nil
	for _, axis in { "X", "Y", "Z" } do
		if math.abs(d[axis]) < 1e-9 then
			if math.abs(o[axis]) > half[axis] then
				return nil
			end
		else
			local first, second = (-half[axis] - o[axis]) / d[axis], (half[axis] - o[axis]) / d[axis]
			local sign = -1
			if first > second then
				first, second, sign = second, first, 1
			end
			if first > near then
				near = first
				normal = Vector3[axis:lower() .. "Axis"] * sign
			end
			far = math.min(far, second)
			if near > far then
				return nil
			end
		end
	end
	-- A ray that starts inside a part does not hit it.
	if not normal then
		return nil
	end
	return near, cframe:VectorToWorldSpace(normal)
end

--- When a sphere that travels along a unit direction first touches an oriented box: the distance, the normal
--- and the point of contact. Nothing if it never does within the length, or if it overlaps the box already.
local function sweepSphere(origin, radius, unit, length, part)
	local cframe, half = read(part, "CFrame"), read(part, "Size") / 2
	local o, d = cframe:PointToObjectSpace(origin), cframe:VectorToObjectSpace(unit)
	local function closest(point)
		return point:Max(-half):Min(half)
	end
	if (o - closest(o)).Magnitude < radius - 1e-4 then
		return nil
	end

	-- The centre runs into the box grown by the radius, whose surface is made of six faces, twelve quarter
	-- cylinders and eight ball corners. A contact counts when it is where the box is closest.
	local best = math.huge
	local function try(distance)
		if distance and distance >= -1e-4 and distance <= length and distance < best then
			local point = o + d * distance
			local offset = point - closest(point)
			if math.abs(offset.Magnitude - radius) < 1e-3 + radius * 1e-4 and offset:Dot(d) < 0 then
				best = math.max(distance, 0)
			end
		end
	end
	--- Where the path enters the set of points at the radius from the origin of some axes.
	local function enter(a, b, c)
		local root = b * b - a * c
		if a > 1e-12 and root >= 0 then
			try((-b - math.sqrt(root)) / a)
		end
	end
	local axes = { "X", "Y", "Z" }
	for index, axis in axes do
		local u, v = axes[index % 3 + 1], axes[(index + 1) % 3 + 1]
		for _, side in { -1, 1 } do
			if math.abs(d[axis]) > 1e-9 then
				try((side * (half[axis] + radius) - o[axis]) / d[axis])
			end
			for _, other in { -1, 1 } do
				local x, y = o[u] - side * half[u], o[v] - other * half[v]
				enter(d[u] ^ 2 + d[v] ^ 2, d[u] * x + d[v] * y, x * x + y * y - radius * radius)
			end
		end
	end
	for _, x in { -half.X, half.X } do
		for _, y in { -half.Y, half.Y } do
			for _, z in { -half.Z, half.Z } do
				local offset = o - Vector3.new(x, y, z)
				enter(1, d:Dot(offset), offset:Dot(offset) - radius * radius)
			end
		end
	end
	if best == math.huge then
		return nil
	end
	local centre = o + d * best
	local contact = closest(centre)
	return best, cframe:VectorToWorldSpace((centre - contact).Unit), cframe:PointToWorldSpace(contact)
end

-- There is no terrain, so nothing is in it, however large the region.
Instances.define("methods", "Terrain", {
	ReadVoxelChannels = function(_, _, _, _, channels)
		local result = { Size = Vector3.one }
		for _, channel in channels do
			result[channel] = { { { 0 } }, Size = Vector3.one }
		end
		return result
	end,
})

Instances.define("methods", "WorldRoot", {
	BulkMoveTo = function(_, _, parts, frames, _mode)
		if #parts ~= #frames then
			throw("BulkMoveTo needs as many CFrames as parts")
		end
		for index, part in parts do
			part.CFrame = frames[index]
		end
	end,
	Spherecast = function(_, world, position, radius, direction, params)
		local length = direction.Magnitude
		if not (radius > 0 and radius <= 256) then
			throw(`Spherecast radius must be between 0 and 256, got {radius}`)
		elseif not (length <= 1024) then
			throw(`Spherecast direction can be at most 1024 studs long, got {length}`)
		elseif length == 0 then
			return nil
		end
		local best, bestNormal, bestPoint, bestPart = math.huge, nil, nil, nil
		world:partsNear(
			function(part)
				local distance, normal, point =
					sweepSphere(position, radius, direction / length, length, part)
				if distance and distance < best then
					best, bestNormal, bestPoint, bestPart = distance, normal, point, part
				end
				return false
			end,
			if params
				then {
					MaxParts = 0,
					FilterDescendantsInstances = params.FilterDescendantsInstances,
					FilterType = params.FilterType,
					RespectCanCollide = params.RespectCanCollide,
					CollisionGroup = params.CollisionGroup,
				}
				else nil
		)
		if not bestPart then
			return nil
		end
		local material = read(bestPart, "Material")
		return Datatypes.newRaycastResult(bestPart.proxy, bestPoint, bestNormal, material, best)
	end,
	Raycast = function(_, world, origin, direction, params)
		if direction.Magnitude > 15000 then
			direction = direction.Unit * 15000
		end
		local best, bestNormal, bestPart = math.huge, nil, nil
		local isNear = nearLine(origin, direction)
		world:partsNear(
			function(part)
				if not isNear(part) then
					return false
				end
				local distance, normal = hitBox(origin, direction, part)
				if distance and distance < best then
					best, bestNormal, bestPart = distance, normal, part
				end
				return false
			end,
			if params
				then {
					MaxParts = 0,
					FilterDescendantsInstances = params.FilterDescendantsInstances,
					FilterType = params.FilterType,
					RespectCanCollide = params.RespectCanCollide,
					CollisionGroup = params.CollisionGroup,
				}
				else nil
		)
		if not bestPart then
			return nil
		end
		return Datatypes.newRaycastResult(
			bestPart.proxy,
			origin + direction * best,
			bestNormal,
			read(bestPart, "Material"),
			direction.Magnitude * best
		)
	end,
	GetPartBoundsInRadius = function(_, world, position, radius, params)
		return world:partsNear(function(part)
			local cframe, half = read(part, "CFrame"), read(part, "Size") / 2
			local offset = cframe:PointToObjectSpace(position)
			local closest = offset:Max(-half):Min(half)
			return (offset - closest).Magnitude <= radius
		end, params)
	end,
	GetPartBoundsInBox = function(_, world, cframe, size, params)
		local box = Instances.create(world, "Part")
		box.props.CFrame, box.props.Size = cframe, size
		return world:partsNear(function(part)
			return world:boxesOverlap(box, part)
		end, params)
	end,
	GetPartsInPart = function(_, world, target, params)
		local record = Instances.record(target)
		return world:partsNear(function(part)
			return part ~= record and world:boxesOverlap(record, part)
		end, params)
	end,
})

--------------------------------------------------------------------------------- Workspace, Camera

Instances.define("methods", "Workspace", {
	GetServerTimeNow = function(_, world)
		return world.epoch + world.scheduler.now
	end,
	GetRealPhysicsFPS = function()
		return 60
	end,
	GetNumAwakeParts = function()
		return 0
	end,
	BreakJoints = function(_, _, parts)
		for _, part in parts do
			breakJoints(Instances.record(part))
		end
	end,
	MakeJoints = function() end,
})
Instances.define("getters", "Workspace", {
	CurrentCamera = function(_, world)
		local side = Context.side
		local owner = if side.kind == "client" then side else world.server
		if not owner.camera then
			owner.camera = Instances.build(
				world,
				"Camera",
				{ CameraType = Enum.CameraType.Custom },
				world:serviceRecord("Workspace"),
				if side.kind == "client" then side else nil
			)
		end
		return owner.camera.proxy
	end,
	DistributedGameTime = function(_, world)
		return world.scheduler.now
	end,
	Terrain = function(record, world)
		return (Instances.childOfClass(record, "Terrain") or Instances.build(
			world,
			"Terrain",
			{ Anchored = true, CanQuery = false },
			record
		)).proxy
	end,
})
Instances.define("setters", "Workspace", {
	CurrentCamera = function(_, world, value)
		local side = Context.side
		local owner = if side.kind == "client" then side else world.server
		owner.camera = Instances.record(value)
	end,
})

local function viewportOf(record, world)
	return if record.side and record.side.viewport then record.side.viewport else world.viewport
end

local function project(record, world, point)
	local view = viewportOf(record, world)
	local offset = read(record, "CFrame"):PointToObjectSpace(point)
	local depth = -offset.Z
	local scale = view.Y / 2 / math.tan(math.rad(read(record, "FieldOfView")) / 2)
	local x = view.X / 2 + offset.X / math.max(depth, 1e-6) * scale
	local y = view.Y / 2 - offset.Y / math.max(depth, 1e-6) * scale
	local visible = depth > 0 and x >= 0 and y >= 0 and x <= view.X and y <= view.Y
	return x, y, depth, visible
end
local function unproject(record, world, x, y, depth)
	local view, cframe = viewportOf(record, world), read(record, "CFrame")
	local scale = view.Y / 2 / math.tan(math.rad(read(record, "FieldOfView")) / 2)
	local direction = Vector3.new((x - view.X / 2) / scale, (view.Y / 2 - y) / scale, -1).Unit
	local world3 = cframe:VectorToWorldSpace(direction)
	return Datatypes.Ray.new(cframe.Position + world3 * (depth or 0), world3)
end

Instances.define("getters", "Camera", {
	ViewportSize = viewportOf,
	CoordinateFrame = function(record)
		return read(record, "CFrame")
	end,
	NearPlaneZ = function()
		return -0.5
	end,
})
Instances.define("methods", "Camera", {
	WorldToViewportPoint = function(record, world, point)
		local x, y, depth, visible = project(record, world, point)
		return Vector3.new(x, y, depth), visible
	end,
	WorldToScreenPoint = function(record, world, point)
		local x, y, depth, visible = project(record, world, point)
		return Vector3.new(x, y - world.topbar, depth), visible
	end,
	ViewportPointToRay = function(record, world, x, y, depth)
		return unproject(record, world, x, y, depth)
	end,
	ScreenPointToRay = function(record, world, x, y, depth)
		return unproject(record, world, x, y + world.topbar, depth)
	end,
	GetRenderCFrame = function(record)
		return read(record, "CFrame")
	end,
	GetPartsObscuringTarget = function()
		return {}
	end,
})

--------------------------------------------------------------------------------------------- adornments

-- What was drawn is kept in `record.lines`: { from, to, color }, which tests read through Instances.record.
local function addLine(record, from, to)
	record.lines = record.lines or {}
	table.insert(record.lines, { from = from, to = to, color = read(record, "Color3") })
end

Instances.define("methods", "WireframeHandleAdornment", {
	AddLine = function(record, _, from, to)
		addLine(record, from, to)
	end,
	AddLines = function(record, _, points)
		if #points % 2 ~= 0 then
			throw("AddLines: expected an even number of points")
		end
		for index = 1, #points, 2 do
			addLine(record, points[index], points[index + 1])
		end
	end,
	AddPath = function(record, _, points, loop)
		for index = 2, #points do
			addLine(record, points[index - 1], points[index])
		end
		if loop and #points > 2 then
			addLine(record, points[#points], points[1])
		end
	end,
	Clear = function(record)
		record.lines = {}
	end,
})

-------------------------------------------------------------------------------------- sound, lighting

local SOUND_LENGTH = 2

--- Whether a sound has content that loads. world.missingContent[id] = true simulates one that doesn't.
local function hasLoaded(record)
	local id = read(record, "SoundId")
	return id ~= "" and not record.world.missingContent[id]
end

--- world.soundLengths[id] can make one longer or shorter.
local function lengthOf(record)
	return if hasLoaded(record) then record.world.soundLengths[read(record, "SoundId")] or SOUND_LENGTH else 0
end

Instances.define("methods", "Sound", {
	Play = function(record, world)
		store(record, "Playing", true)
		Instances.fire(record, "Played", nil, read(record, "SoundId"))
		record.playId = (record.playId or 0) + 1
		local id = record.playId
		if not read(record, "Looped") then
			local side = Context.side
			local length = math.max(0, lengthOf(record) - read(record, "TimePosition"))
				/ math.max(0.01, read(record, "PlaybackSpeed"))
			world.scheduler:delay(side, length, function()
				if record.playId == id and read(record, "Playing") then
					store(record, "Playing", false)
					store(record, "TimePosition", 0)
					Instances.fire(record, "Ended", nil, read(record, "SoundId"))
				end
			end)
		end
	end,
	Stop = function(record)
		if read(record, "Playing") then
			store(record, "Playing", false)
			store(record, "TimePosition", 0)
			Instances.fire(record, "Stopped", nil, read(record, "SoundId"))
		end
	end,
	Pause = function(record)
		store(record, "Playing", false)
		Instances.fire(record, "Paused", nil, read(record, "SoundId"))
	end,
	Resume = function(record)
		store(record, "Playing", true)
		Instances.fire(record, "Resumed", nil, read(record, "SoundId"))
	end,
})
Instances.define("getters", "Sound", {
	IsPlaying = function(record)
		return read(record, "Playing") and record.world:inGame(record)
	end,
	IsLoaded = hasLoaded,
	IsPaused = function(record)
		return not read(record, "Playing")
	end,
	TimeLength = lengthOf,
	PlaybackLoudness = function()
		return 0
	end,
})
Instances.fires("Sound.Played Sound.Ended Sound.Stopped Sound.Paused Sound.Resumed")
Instances.define("methods", "SoundService", {
	PlayLocalSound = function() end,
	SetListener = function(record, _, kind, listener)
		record.listener = { kind, listener }
	end,
	GetListener = function(record)
		if record.listener then
			return record.listener[1], record.listener[2]
		end
		return Enum.ListenerType.Camera, nil
	end,
})

local function timeOfDay(hours)
	local seconds = math.round(hours * 3600) % 86400
	return string.format("%02d:%02d:%02d", seconds // 3600, seconds // 60 % 60, seconds % 60)
end
Instances.define("getters", "Lighting", {
	TimeOfDay = function(record)
		return timeOfDay(read(record, "ClockTime"))
	end,
})
Instances.define("setters", "Lighting", {
	TimeOfDay = function(record, value)
		local hours, minutes, seconds = value:match("^(%d+):?(%d*):?(%d*)")
		if not hours then
			throw("Unable to cast string to time_duration")
		end
		store(
			record,
			"ClockTime",
			(tonumber(hours) + (tonumber(minutes) or 0) / 60 + (tonumber(seconds) or 0) / 3600) % 24
		)
	end,
	ClockTime = function(record, value)
		store(record, "ClockTime", value % 24)
	end,
})
local function sunDirection(record)
	local angle = read(record, "ClockTime") / 24 * 2 * math.pi
	local tilt = math.rad(read(record, "GeographicLatitude")) / 2
	local height = -math.cos(angle)
	return Vector3.new(math.sin(angle), height * math.cos(tilt), height * math.sin(tilt)).Unit
end
Instances.define("methods", "Lighting", {
	GetMinutesAfterMidnight = function(record)
		return read(record, "ClockTime") * 60
	end,
	SetMinutesAfterMidnight = function(record, _, minutes)
		store(record, "ClockTime", minutes / 60 % 24)
	end,
	-- Roughly: rises in the east at 6, is highest at noon and leans with the latitude.
	GetSunDirection = function(record)
		return sunDirection(record)
	end,
	GetMoonDirection = function(record)
		return -sunDirection(record)
	end,
})

Instances.define("methods", "Trail", {
	Clear = function() end,
})

-- Nothing can read it in Roblox. Specs find it in the record.
Instances.define("methods", "Beam", {
	SetTextureOffset = function(record, _, offset)
		record.textureOffset = offset or 0
	end,
})

-- Bursts leave nothing that a script could read. Specs find their sum in the record.
Instances.define("methods", "ParticleEmitter", {
	Emit = function(record, _, count)
		record.emitted = (record.emitted or 0) + (count or 16)
	end,
	Clear = function() end,
})

World.extend({
	setup = function(world)
		world.viewport = world.options.viewport or Vector2.new(1280, 720)
		-- The corner of the workspace that default.project.json builds.
		local workspace = world:serviceRecord("Workspace")
		Instances.build(world, "Part", {
			Name = "Baseplate",
			Anchored = true,
			Locked = true,
			Size = Vector3.new(512, 16, 512),
			CFrame = CFrame.new(0, -8, 0),
		}, workspace)
		Instances.build(world, "SpawnLocation", {
			Anchored = true,
			Size = Vector3.new(12, 1, 12),
			CFrame = CFrame.new(0, 0.5, 0),
		}, workspace)
	end,
})

--- Moves a player's character the way their own device does, honest or not: the server sees the new position
--- without being told. Takes a CFrame for the root, or a position that keeps its rotation.
function World:moveCharacter(player, target)
	local record = Instances.record(player)
	local side = assert(self:clientOf(record), "moveCharacter: the player is not in the game")
	local character = assert(Instances.record(read(record, "Character")), "moveCharacter: no character")
	local root = assert(Instances.childNamed(character, "HumanoidRootPart"), "moveCharacter: no root")
	if Datatypes.typeof(target) == "Vector3" then
		target = read(root, "CFrame").Rotation + target
	end
	Context.with(side, setCFrame, root, target)
	return self
end

--- Fires Touched on both parts, as if they had collided.
function World:touch(first, second)
	local a, b = Instances.record(first), Instances.record(second)
	Instances.fire(a, "Touched", nil, second)
	Instances.fire(b, "Touched", nil, first)
	return self
end

return nil
