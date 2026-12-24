--!strict
--[[
	Moves the capes that this device sees.

	Keystone tags the folder of each cape with KeystoneCape and sways it cheaply. Taking the tag off here hands
	the cape over, see Client/Capes.luau in Keystone. It goes back on when the cape leaves the game, so that
	one that streams in again is found again.

	Everything runs in two connections, and only while there are capes: PreRender for those with a mesh and
	PreSimulation for those of strips, see Cloth. Ten times a second each cape gets a level, see Levels. Bones
	and joints don't replicate, so nothing here is sent to anyone.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- This starts as soon as it arrives, which can be before the modules do.
script.Parent.Parent:WaitForChild("Shape")
while #script.Parent:GetDescendants() < (script.Parent:GetAttribute("Size") :: number? or 0) do
	script.Parent.DescendantAdded:Wait()
end

local Body = require(script.Parent.Body)
local Cloth = require(script.Parent.Cloth)
local Levels = require(script.Parent.Levels)
local Solver = require(script.Parent.Solver)

type Cape = {
	Level: number,
	Height: number,
	IsOwn: boolean,
	--- Whether it is on the screen, also when it is too far away to move or everything has to hang still.
	IsSeen: boolean,
	Body: Body.Body,
	Cloth: Solver.Cloth,
	View: Cloth.View,
	--- Seconds since the last update, and where the cape hung then.
	Elapsed: number,
	Last: CFrame,
	--- The level before the last choice.
	Before: number,
	--- Whether it has come to rest since it was last moved. Otherwise it sinks down once its level is 0, but
	--- only while it is seen: out of sight it stays as it is.
	Hangs: boolean,
	--- Number that makes its gusts different from those of the others.
	Phase: number,
}

local TAG = "KeystoneCape"

--- Seconds between two choices of levels.
local CHOICE = 0.1
--- Capes farther away than this hang still, in studs.
local RANGE = 150
--- Share of the screen by which a cape may be outside and still move.
local EDGE = 0.15
--- A move in one update that is longer than this, and than what the speed of the body explains, is a teleport.
local JUMP = 12
--- How far a body has to move or turn to wake a sleeping cape, in studs and as a cosine.
local WAKE, WAKE_TURN = 0.06, math.cos(math.rad(2))
--- Updates per second while sinking down.
local SETTLE_RATE = 30

local folder = script.Parent.Parent
local collides = folder:GetAttribute("Collisions") ~= false
local most = folder:GetAttribute("MostCapes") or 40

--- Capes that arrived but aren't complete, capes that move, and the same as a list in order of importance.
local waiting: { [Instance]: boolean } = {}
local capes: { [Instance]: Cape } = {}
local order: { Cape } = {}

local load = Levels.NewLoad()
local device = Levels.Strong
local template: MeshPart? = nil
local wind = vector.zero
local sinceChoice = math.huge
local connections: { RBXScriptConnection } = {}
--- Seconds that the capes of strips took since the last picture.
local spentOnStrips = 0

local function toVector(value: Vector3): vector
	return vector.create(value.X, value.Y, value.Z)
end

--- What this device can take. Nothing tells the quality while Roblox chooses it, so the time that the capes
--- really need corrects this later.
local function readDevice(): Levels.Device
	local isLowest = false
	-- These settings aren't documented for scripts, so do without them if that ever fails.
	pcall(function()
		local settings = UserSettings():GetService("UserGameSettings")
		isLowest = settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel1
	end)
	if isLowest then
		return Levels.Weak
	end
	return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		then Levels.Touch
		else Levels.Strong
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

--- Takes a cape over once all of it is here. Returns whether it is.
local function take(tagged: Instance): boolean
	local body = Body.Find(tagged)
	if not body then
		return false
	end
	local phase = math.random() * 100
	local cape: Cape = {
		Level = 0,
		Height = 0,
		IsOwn = false,
		IsSeen = false,
		Before = 0,
		Body = body,
		Cloth = Solver.New(body.Scale, body.Widen, phase),
		View = Cloth.New(body, template),
		Elapsed = 0,
		Last = CFrame.identity,
		Hangs = true,
		Phase = phase,
	}
	capes[tagged] = cape
	table.insert(order, cape)
	Cloth.Write(cape.View, cape.Cloth)
	tagged:RemoveTag(TAG)
	return true
end

--- Takes over what has arrived and lets go of what has left, with its wearer or because the server took it away.
local function refresh()
	for tagged in waiting do
		if not tagged:IsDescendantOf(game) or take(tagged) then
			waiting[tagged] = nil
		end
	end
	for tagged, cape in capes do
		if not tagged:IsDescendantOf(game) then
			capes[tagged] = nil
			table.remove(order, table.find(order, cape))
			Cloth.Remove(cape.View)
			tagged:AddTag(TAG)
		end
	end
	if #order == 0 and not next(waiting) then
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
	end
end

--- Gives every cape its level.
local function choose()
	local camera = Workspace.CurrentCamera
	device = readDevice()
	wind = toVector(Workspace.GlobalWind)
	local isStill = GuiService.ReducedMotionEnabled
	local own = Players.LocalPlayer.Character
	for _, cape in order do
		cape.IsOwn = cape.Body.Character == own
		local height = if camera then measure(cape, camera) else 0
		cape.IsSeen = height > 0
		local isFar = camera and (cape.Body.Torso.Position - camera.CFrame.Position).Magnitude > RANGE
		cape.Height = if isStill or isFar then 0 else height
		cape.Before = cape.Level
	end
	-- Levels only knows a part of what a cape is.
	Levels.Assign(order :: { any }, device, load.Share, most :: number)
	for _, cape in order do
		if cape.Level > 0 then
			cape.Hangs = false
			-- Strips can't bend sideways, so the outer columns would only twist them apart.
			Solver.SetWide(cape.Cloth, cape.Level == 3 and cape.View.Mesh ~= nil)
			if cape.Before == 0 then
				-- Goes on from how it looks. What the body did meanwhile is forgotten. Capes take turns.
				cape.Last = cape.Body.Torso.CFrame * cape.Body.Offset
				cape.Elapsed = math.random() / Levels.Rates[cape.Level]
			end
			if collides then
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
	cape.Elapsed += delta
	local rate = if cape.Level > 0 then Levels.Rates[cape.Level] else SETTLE_RATE
	if cape.Elapsed < 1 / rate - 0.002 then
		return false
	end
	local elapsed = cape.Elapsed
	cape.Elapsed = 0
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
	-- The legs count at the full level, and always for the player's own cape, which is the closest.
	if collides and (cape.Level == 3 or cape.IsOwn) then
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
			if cape.IsOwn then
				Cloth.HideStrips(cape.View)
			end
			if not move(cape, delta, now) and cape.IsSeen then
				Cloth.Keep(cape.View)
			end
		end
	end
end

local function beforePicture(delta: number)
	local began = os.clock()
	sinceChoice += delta
	if sinceChoice >= CHOICE then
		sinceChoice = 0
		refresh()
		choose()
	end
	update(true, delta, began)
	Levels.Measure(load, device, os.clock() - began + spentOnStrips, delta)
	spentOnStrips = 0
end

local function beforePhysics(delta: number)
	local began = os.clock()
	update(false, delta, began)
	spentOnStrips += os.clock() - began
end

local function add(tagged: Instance)
	waiting[tagged] = true
	sinceChoice = math.huge
	if #connections == 0 then
		table.insert(connections, RunService.PreRender:Connect(beforePicture))
		table.insert(connections, RunService.PreSimulation:Connect(beforePhysics))
	end
end

--- Shows every cape with the mesh from now on. One that has lost its bones on the way here would be a stiff
--- board, so capes stay strips until it has them.
local function setTemplate(child: Instance)
	if not child:IsA("MeshPart") or template == child then
		return
	elseif not child.HasSkinnedMesh then
		child:GetPropertyChangedSignal("HasSkinnedMesh"):Once(function()
			setTemplate(child)
		end)
		return
	end
	template = child
	for _, cape in order do
		Cloth.Remove(cape.View)
		cape.View = Cloth.New(cape.Body, template)
		Cloth.Write(cape.View, cape.Cloth)
	end
end

folder.ChildAdded:Connect(setTemplate)
local arrived = folder:FindFirstChildWhichIsA("MeshPart")
if arrived then
	setTemplate(arrived)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
for _, tagged in CollectionService:GetTagged(TAG) do
	add(tagged)
end
