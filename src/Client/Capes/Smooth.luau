--!strict
--[[
	The smooth way to show capes: a mesh with bones that moves like cloth and stays out of the body.

	Until this device has the mesh, and for good when it can't get it, the strips that the server made move like
	cloth instead. They are hidden while a mesh is shown.

	Everything runs in two connections, and only while there are capes: PreRender for those with a mesh and
	PreSimulation for those of strips, see Cloth. Ten times a second each cape gets a level, see Levels, from the
	detail that this device can have then, see Detail.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require(script.Parent.Body)
local Cloth = require(script.Parent.Cloth)
local Detail = require(script.Parent.Detail)
local Device = require(script.Parent.Parent.Core.Device)
local Levels = require(script.Parent.Levels)
local Mesh = require(script.Parent.Mesh)
local Solver = require(script.Parent.Solver)

type Cape = {
	Level: number,
	Height: number,
	IsOwn: boolean,
	Rate: number,
	--- Whether it is on the screen, also when it is too far away to move or everything has to hang still.
	IsSeen: boolean,
	Body: Body.Body,
	Cloth: Solver.Cloth,
	View: Cloth.View,
	--- Seconds since the last update, how many there have to be for the next, and where the cape hung then.
	Elapsed: number,
	Due: number,
	Last: CFrame,
	--- The level before the last choice, and whether it is about to move again after hanging still.
	Before: number,
	Starts: boolean,
	--- Whether it has come to rest since it was last moved. Otherwise it sinks down once its level is 0, but
	--- only while it is seen: out of sight it stays as it is.
	Hangs: boolean,
	--- Whether it has to stay clear of the legs.
	HasLegs: boolean,
	--- Number that makes its gusts different from those of the others.
	Phase: number,
}

--- Seconds between two choices of levels.
local CHOICE = 0.1
--- A cape that moves may be this much farther away than the range before it stops.
local BEYOND = 1.1
--- Share of the screen by which a cape may be outside and still move.
local EDGE = 0.15
--- A move in one update that is longer than this, and than what the speed of the body explains, is a teleport.
local JUMP = 12
--- How far a body has to move or turn to wake a sleeping cape, in studs and as a cosine.
local WAKE, WAKE_TURN = 0.06, math.cos(math.rad(2))
--- Updates per second while sinking down.
local SETTLE_RATE = 30

local Smooth = {}

--- Capes that aren't complete, capes that move, and the same as a list in order of importance.
local waiting: { [Instance]: boolean } = {}
local capes: { [Instance]: Cape } = {}
local order: { Cape } = {}

local load = Levels.NewLoad()
local details = Detail.Get()
local wind = vector.zero
local sinceChoice = math.huge
local connections: { RBXScriptConnection } = {}
--- Seconds that the capes of strips took since the last picture.
local spentOnStrips = 0

--- The mesh, once capes are shown with it.
local template: MeshPart? = nil

local function toVector(value: Vector3): vector
	return vector.create(value.X, value.Y, value.Z)
end

--- Share of the screen's height that a cape takes up, or 0 when nobody can see it.
local function measure(cape: Cape, camera: Camera): number
	local body = cape.Body
	local position = body.Torso.Position
	local distance = (position - camera.CFrame.Position).Magnitude
	if body.Strips[1].Transparency >= 1 or cape.IsOwn and body.Torso.LocalTransparencyModifier >= 1 then
		return 0
	end
	local size = 3.2 * body.Scale
	if distance > 2 * size then
		local view = camera.ViewportSize
		local at = camera:WorldToViewportPoint(position)
		if
			at.Z <= 0
			or math.abs(at.X / view.X - 0.5) > 0.5 + EDGE
			or math.abs(at.Y / view.Y - 0.5) > 0.5 + EDGE
		then
			return 0
		end
	end
	return size / (2 * math.max(distance, 1) * math.tan(math.rad(camera.FieldOfView) / 2))
end

--- Starts to move a cape if all of it is here. Returns whether it is. Turns are those of the strips' joints.
local function take(folder: Instance, turns: { CFrame }?): boolean
	local body = Body.Find(folder)
	if not body then
		return false
	end
	local phase = math.random() * 100
	local cape: Cape = {
		Level = 0,
		Height = 0,
		IsOwn = false,
		Rate = 0,
		IsSeen = false,
		Body = body,
		Cloth = Solver.New(body.Scale, body.Widen, phase, Body.GetLine(body, turns)),
		View = Cloth.New(body, template),
		Elapsed = 0,
		Due = 0,
		Last = CFrame.identity,
		Before = 0,
		Starts = false,
		Hangs = false,
		HasLegs = false,
		Phase = phase,
	}
	capes[folder] = cape
	table.insert(order, cape)
	Cloth.Write(cape.View, cape.Cloth)
	return true
end

local function release(folder: Instance, cape: Cape)
	capes[folder] = nil
	table.remove(order, table.find(order, cape))
	Cloth.Remove(cape.View)
end

--- Shows every cape with the mesh as soon as there is one, and starts over with capes of which parts have come
--- or gone.
local function tidy()
	if not template then
		template = Mesh.Get()
		for _, cape in if template then order else {} do
			Cloth.Remove(cape.View)
			cape.View = Cloth.New(cape.Body, template)
			Cloth.Write(cape.View, cape.Cloth)
		end
	end
	for folder, cape in capes do
		if not Cloth.IsWhole(cape.View) then
			release(folder, cape)
			waiting[folder] = true
		end
	end
	for folder in waiting do
		if take(folder) then
			waiting[folder] = nil
		end
	end
end

--- Gives every cape its level.
local function choose()
	local camera = Workspace.CurrentCamera
	local wanted = Detail.Get()
	if wanted ~= details then
		Levels.Change(load, details, wanted)
		details = wanted
	end
	wind = toVector(Workspace.GlobalWind)
	local isStill = Device.ReducedMotion:get()
	local own = Players.LocalPlayer.Character
	for _, cape in order do
		cape.IsOwn = cape.Body.Character == own
		local height = if camera then measure(cape, camera) else 0
		cape.IsSeen = height > 0
		local range = details.Range * if cape.Level > 0 then BEYOND else 1
		-- The player can't get away from their own cape.
		local isFar = camera
			and not cape.IsOwn
			and (cape.Body.Torso.Position - camera.CFrame.Position).Magnitude > range
		cape.Height = if isStill or isFar then 0 else height
		cape.Before = cape.Level
	end
	-- Levels only knows a part of what a cape is.
	Levels.Assign(order :: { any }, details, load.Share)
	for _, cape in order do
		if cape.Level > 0 then
			cape.Hangs = false
			-- Strips can't bend sideways, so the outer columns would only twist them apart.
			Solver.SetWide(cape.Cloth, cape.Level == 3 and cape.View.Mesh ~= nil)
			cape.Starts = cape.Starts or cape.Before == 0
			-- The player's own cape is the closest, so there they always count.
			cape.HasLegs = cape.IsOwn or cape.Level >= details.Legs
			if cape.HasLegs then
				Body.FindLegs(cape.Body)
			end
		end
	end
end

--- Moves one cape on, if it is its turn. Returns whether it was written.
local function move(cape: Cape, delta: number, now: number): boolean
	local cloth, body = cape.Cloth, cape.Body
	if cape.Level == 0 and (cape.Hangs or not cape.IsSeen) then
		return false
	end
	local rate = if cape.Level > 0 then cape.Rate else SETTLE_RATE
	if cape.Starts and cape.Level > 0 then
		-- Goes on from how it looks. What the body did meanwhile is forgotten. Capes take turns.
		cape.Starts, cloth.Starts = false, true
		cape.Last = body.Torso.CFrame * body.Offset
		cape.Elapsed, cape.Due = 0, math.random() / rate
		return false
	end
	cape.Elapsed += delta
	if cape.Elapsed < math.min(cape.Due, 1 / rate) - 0.002 then
		return false
	end
	local elapsed = cape.Elapsed
	cape.Elapsed, cape.Due = 0, 1 / rate
	if cape.Level == 0 then
		cape.Hangs = Solver.Settle(cloth, elapsed)
		Cloth.Write(cape.View, cloth)
		return true
	end
	local frame = body.Torso.CFrame * body.Offset

	-- What stood still in the world was there in the space of the cape, and is here now.
	local moved = frame:ToObjectSpace(cape.Last)
	local x, y, z, xx, xy, xz, yx, yy, yz, zx, zy, zz = moved:GetComponents()
	local far = math.sqrt(x * x + y * y + z * z)
	local cosine = (xx + yy + zz - 1) / 2
	if Solver.IsAsleep(cloth) and wind == vector.zero then
		if far < WAKE * body.Scale and cosine > WAKE_TURN then
			return false
		end
		cloth.Quiet = 0
	end
	cape.Last = frame

	local shift, turn = vector.create(x, y, z), vector.zero
	if far > JUMP and far > 2 * body.Torso.AssemblyLinearVelocity.Magnitude * elapsed + JUMP / 2 then
		shift = vector.zero
	else
		local axis = vector.create(zy - yz, xz - zx, yx - xy)
		local length = vector.magnitude(axis)
		if length > 1e-6 then
			turn = axis * (math.atan2(length / 2, cosine) / length)
		end
	end
	local right, up, back = frame.RightVector, frame.UpVector, -frame.LookVector
	local air = vector.zero
	if wind ~= vector.zero then
		local gust = wind
			* (1 + 0.45 * math.sin(now * 0.9 + cape.Phase) + 0.2 * math.sin(now * 2.3 + cape.Phase * 2))
		air = vector.create(
			gust.x * right.X + gust.y * right.Y + gust.z * right.Z,
			gust.x * up.X + gust.y * up.Y + gust.z * up.Z,
			gust.x * back.X + gust.y * back.Y + gust.z * back.Z
		)
	end
	if cape.HasLegs then
		if cloth.LegCount == 0 then
			cloth.LegShare = 0
		end
		Body.ReadLegs(body, frame, cloth)
	else
		cloth.LegCount = 0
	end
	Solver.Advance(cloth, elapsed, shift, turn, air, vector.create(right.Y, up.Y, back.Y))
	Cloth.Write(cape.View, cloth)
	return true
end

--- Moves the capes with a mesh, or those without, and keeps up the others that can be seen.
local function update(hasMesh: boolean, delta: number, now: number)
	for _, cape in order do
		if (cape.View.Mesh ~= nil) == hasMesh then
			Cloth.HideStrips(cape.View)
			if not move(cape, delta, now) and cape.IsSeen then
				Cloth.Keep(cape.View)
			end
		end
	end
end

local function beforePicture(delta: number)
	local began = os.clock()
	Detail.Note(delta)
	sinceChoice += delta
	if sinceChoice >= CHOICE then
		sinceChoice = 0
		tidy()
		choose()
	end
	update(true, delta, began)
	Levels.Measure(load, details, os.clock() - began + spentOnStrips, delta)
	spentOnStrips = 0
end

local function beforePhysics(delta: number)
	local began = os.clock()
	update(false, delta, began)
	spentOnStrips += os.clock() - began
end

--- Moves a cape from now on. Turns are those of its joints, or nil for how the server made it.
function Smooth.Add(folder: Instance, turns: { CFrame }?)
	if not take(folder, turns) then
		waiting[folder] = true
	end
	sinceChoice = math.huge
	if #connections == 0 then
		table.insert(connections, RunService.PreRender:Connect(beforePicture))
		table.insert(connections, RunService.PreSimulation:Connect(beforePhysics))
	end
end

--- Leaves a cape as the server made it. Returns the turns that show it as it was, unless it wasn't complete.
function Smooth.Remove(folder: Instance): { CFrame }?
	local cape = capes[folder]
	local turns = if cape then Cloth.GetTurns(cape.View, cape.Cloth) else nil
	waiting[folder] = nil
	if cape then
		release(folder, cape)
	end
	if #order == 0 and not next(waiting) then
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
	end
	return turns
end

return Smooth
