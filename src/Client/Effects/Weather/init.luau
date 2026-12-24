--!strict
--[[
	Draws rain or snow around the camera, for this device only. The server says which of Kinds.luau.

		Kind    string, "Rain", "Snow" or "Storm"

	The air around the camera, and more of it ahead, is divided into cells. Each has emitters of its own
	and is switched off under a roof, so it stays dry in a room while it still rains outside the window.
	From outside, a cell that a house reaches into from one side is halved. Some drops can still be seen inside:
	near the corners of the house, and those of the far layer, which only looks for roofs from indoors.
	Cells follow the camera several times a second, which is enough as what falls doesn't move with them.

	A layer over the picture makes it a little darker and greyer, and one large soft beam above the camera
	is the clouds, so no property that lighting commands or the experience use is touched. The glow of
	a storm takes seconds to come and go, and is left out for players who asked for less motion.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Kinds = require(script.Kinds)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

--- Width of a cell in studs, and how far it reaches above the camera and at most below.
local CELL = 14
local ABOVE = 12
local BELOW = 26
--- From the middle of a cell to where it looks for roofs, in half cells.
local STEPS = { { 0, 0 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }
--- Studs that the cells are moved ahead of the camera, as a part of their whole width.
local AHEAD = 0.3
--- The larger drops and flakes further off: how much space they fill, and how far ahead.
local FAR_SIZE = Vector3.new(110, 34, 46)
local FAR_AHEAD = 50
--- Studs above the camera in which a roof keeps it dry.
local ROOF_HEIGHT = 200
--- Seconds between looks at the camera, and between looks for roofs while it stands still.
local INTERVAL = 0.1
local ROOF_INTERVAL = 0.4
--- The clouds: studs above the camera, and across.
local CLOUD_HEIGHT = 180
local CLOUD_SIZE = 10000
local CLOUD_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"
--- Seconds in which the picture changes, and in which lightning comes and goes.
local FADE_SECONDS = 2
local GLOW_IN = 0.8
local GLOW_OUT = 1.8

--- How much a device draws. Rates are for one emitter, and Roblox makes no more than 400 per second, or 100 on
--- phones, so those need two emitters for what is far. The space around the weakest is smaller, which leaves
--- it as dense with far fewer drops.
type Detail = { Cells: number, Near: number, Far: number, FarEmitters: number, Ground: number }
local FULL: Detail = { Cells = 3, Near = 1, Far = 1, FarEmitters = 1, Ground = 1 }
local PHONE: Detail = { Cells = 3, Near = 0.43, Far = 0.25, FarEmitters = 2, Ground = 0.4 }
local LOW: Detail = { Cells = 2, Near = 0.43, Far = 0.2, FarEmitters = 1, Ground = 0 }

type Cell = {
	--- Half cells from the first corner to the middle.
	X: number,
	Z: number,
	Air: Part,
	Ground: Part,
	AirEmitters: { ParticleEmitter },
	GroundEmitters: { ParticleEmitter },
	--- What each of them makes when the whole cell is open.
	Rates: { [ParticleEmitter]: number },
	--- Whether only a half of it is in use.
	IsHalf: boolean,
}

local function fade(instance: Instance, seconds: number, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, TweenInfo.new(seconds, Enum.EasingStyle.Sine), goal)
	tween:Play()
	return tween
end

local function getDetail(): Detail
	if Device.LowQuality:get() then
		return LOW
	end
	return if Device.Compact:get() or Device.Input:get() == "touch" then PHONE else FULL
end

return function(params: { [string]: any }): () -> ()
	local kind = Kinds[params.Kind]
	local detail = getDetail()
	local scope = Scope.new()
	--- Fades out after everything else has ended.
	local remains = Scope.new()

	local layer: ColorCorrectionEffect = New(remains, "ColorCorrectionEffect", {
		Name = "KeystoneWeather",
		Parent = Lighting,
	})
	fade(layer, FADE_SECONDS, {
		Brightness = kind.Brightness,
		Saturation = kind.Saturation,
		TintColor = kind.Tint,
	})

	local folder: Folder = New(remains, "Folder", { Name = "KeystoneWeather" })
	local function newPart(name: string, size: Vector3): Part
		return New(remains, "Part", {
			Name = name,
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Transparency = 1,
			Size = size,
			Parent = folder,
		})
	end
	local function newEmitter(
		parent: Part,
		look: Kinds.Look,
		rate: number,
		from: Enum.NormalId
	): ParticleEmitter
		return New(remains, "ParticleEmitter", {
			Rate = rate,
			EmissionDirection = from,
			Enabled = false,
			Parent = parent,
		}, nil, look)
	end

	local all: { ParticleEmitter } = {}
	local cells: { Cell } = {}
	for x = 1, 2 * detail.Cells, 2 do
		for z = 1, 2 * detail.Cells, 2 do
			local cell: Cell = {
				X = x,
				Z = z,
				Air = newPart("Air", Vector3.one * CELL),
				Ground = newPart("Ground", Vector3.new(CELL, 0.05, CELL)),
				AirEmitters = {},
				GroundEmitters = {},
				Rates = {},
				IsHalf = false,
			}
			for _, near in kind.Near do
				local emitter = newEmitter(cell.Air, near.Look, near.Rate * detail.Near, Enum.NormalId.Bottom)
				table.insert(cell.AirEmitters, emitter)
				cell.Rates[emitter] = emitter.Rate
				table.insert(all, emitter)
			end
			for _, ground in if detail.Ground > 0 then kind.Ground else {} do
				local emitter =
					newEmitter(cell.Ground, ground.Look, ground.Rate * detail.Ground, Enum.NormalId.Top)
				table.insert(cell.GroundEmitters, emitter)
				cell.Rates[emitter] = emitter.Rate
				table.insert(all, emitter)
			end
			table.insert(cells, cell)
		end
	end
	local far = newPart("Far", FAR_SIZE)
	local farEmitters: { ParticleEmitter } = {}
	for index = 1, detail.FarEmitters do
		local emitter = newEmitter(far, kind.Far.Look, kind.Far.Rate * detail.Far, Enum.NormalId.Bottom)
		farEmitters[index] = emitter
		table.insert(all, emitter)
	end

	local sky = newPart("Sky", Vector3.one)
	local clouds: Beam = New(remains, "Beam", {
		Texture = CLOUD_TEXTURE,
		TextureMode = Enum.TextureMode.Stretch,
		TextureLength = 1,
		TextureSpeed = 0,
		Color = ColorSequence.new(kind.Cloud),
		Transparency = NumberSequence.new(1),
		LightInfluence = 1,
		FaceCamera = true,
		-- Light and haze may be worked out only where segments meet, and most of it is far away.
		Segments = 20,
		Width0 = CLOUD_SIZE,
		Width1 = CLOUD_SIZE,
		Attachment0 = New(remains, "Attachment", {
			Position = Vector3.new(-CLOUD_SIZE / 2, 0, 0),
			Parent = sky,
		}),
		Attachment1 = New(remains, "Attachment", {
			Position = Vector3.new(CLOUD_SIZE / 2, 0, 0),
			Parent = sky,
		}),
		Parent = sky,
	})
	--- From 0 to 1, since sequences can't be tweened.
	local cover: NumberValue = New(remains, "NumberValue", { Value = 0 })
	remains:Connect(cover.Changed, function(value: number)
		clouds.Transparency = NumberSequence.new(1 - value * (1 - kind.CloudTransparency))
	end)
	fade(cover, FADE_SECONDS, { Value = 1 })

	local rayParams = RaycastParams.new()
	rayParams.RespectCanCollide = true
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local tilt = CFrame.Angles(0, 0, math.rad(kind.Wind))
	local upwards = tilt.UpVector * ROOF_HEIGHT

	local function hasRoof(position: Vector3): boolean
		return Workspace:Raycast(position, upwards, rayParams) ~= nil
	end

	--- Looks for roofs above the middles and corners of all cells, by how many half cells they are from the
	--- first corner in both directions. Neighbours share corners.
	local function findRoofs(corner: Vector3): { [number]: { [number]: boolean } }
		local roofs: { [number]: { [number]: boolean } } = {}
		for x = 0, 2 * detail.Cells do
			roofs[x] = {}
			for z = x % 2, 2 * detail.Cells, 2 do
				roofs[x][z] = hasRoof(corner + Vector3.new(x, 0, z) * CELL / 2)
			end
		end
		return roofs
	end

	--- The direction to the open half of a cell when a roof covers the two corners on one side and no more.
	local function findOpenSide(cell: Cell, roofs: { [number]: { [number]: boolean } }): Vector3?
		local low, high = roofs[cell.X - 1], roofs[cell.X + 1]
		local a, b, c, d = low[cell.Z - 1], low[cell.Z + 1], high[cell.Z - 1], high[cell.Z + 1]
		if roofs[cell.X][cell.Z] then
			return nil
		elseif a == b and c == d and a ~= c then
			return if a then Vector3.xAxis else -Vector3.xAxis
		elseif a == c and b == d and a ~= b then
			return if a then Vector3.zAxis else -Vector3.zAxis
		end
		return nil
	end

	--- Moves a cell and switches it on or off. Indoors one roof above any corner is enough to keep it dry.
	--- Outdoors a tree or a lamp shouldn't leave a hole in the rain.
	local function placeCell(
		cell: Cell,
		corner: Vector3,
		roofs: { [number]: { [number]: boolean } },
		isIndoors: boolean
	)
		local position = corner + Vector3.new(cell.X, 0, cell.Z) * CELL / 2
		local covered = 0
		for _, step in STEPS do
			covered += if roofs[cell.X + step[1]][cell.Z + step[2]] then 1 else 0
		end
		local isOpen = covered < (if isIndoors then 1 else 3)
		local width, depth = CELL, CELL
		local side = if isOpen then findOpenSide(cell, roofs) else nil
		if side then
			position += side * CELL / 4
			width -= math.abs(side.X) * CELL / 2
			depth -= math.abs(side.Z) * CELL / 2
		end
		if isOpen and cell.IsHalf ~= (side ~= nil) then
			cell.IsHalf = side ~= nil
			for emitter, rate in cell.Rates do
				emitter.Rate = if cell.IsHalf then rate / 2 else rate
			end
		end
		local landing = if isOpen
			then Workspace:Raycast(position + Vector3.yAxis, -Vector3.yAxis * BELOW, rayParams)
			else nil
		local bottom = if landing then landing.Position.Y else position.Y - BELOW
		local height = position.Y + ABOVE - bottom
		-- Rounded, because changing the size costs more than moving.
		height = math.ceil(height / 4) * 4
		local size = Vector3.new(width, height, depth)
		if cell.Air.Size ~= size then
			cell.Air.Size = size
			cell.Ground.Size = Vector3.new(width, cell.Ground.Size.Y, depth)
		end
		cell.Air.CFrame = CFrame.new(position + Vector3.yAxis * (ABOVE - height / 2)) * tilt
		if landing then
			local normal = landing.Normal
			local along = if math.abs(normal.Y) > 0.99
				then Vector3.xAxis
				else normal:Cross(Vector3.yAxis).Unit
			cell.Ground.CFrame = CFrame.fromMatrix(landing.Position + normal * 0.08, along, normal)
		end
		for _, emitter in cell.AirEmitters do
			emitter.Enabled = isOpen
		end
		for _, emitter in cell.GroundEmitters do
			emitter.Enabled = landing ~= nil
		end
	end

	local lastPosition, lastLook, lastTime = Vector3.one * math.huge, Vector3.zero, -math.huge
	local function follow()
		local camera = Workspace.CurrentCamera
		-- Fullbright promises to show everything.
		layer.Enabled = Players.LocalPlayer:GetAttribute("Keystone_Fullbright") ~= true
		clouds.Enabled = layer.Enabled
		if not camera then
			return
		end
		local position, look = camera.CFrame.Position, camera.CFrame.LookVector
		local hasMoved = (position - lastPosition).Magnitude > 1 or look:Dot(lastLook) < 0.97
		if not hasMoved and os.clock() - lastTime < ROOF_INTERVAL then
			return
		end
		lastPosition, lastLook, lastTime = position, look, os.clock()
		rayParams.FilterDescendantsInstances = { Players.LocalPlayer.Character :: any }

		-- Looking straight down, everything is around the camera instead of ahead.
		local ahead = look * Vector3.new(1, 0, 1)
		local isIndoors = hasRoof(position)
		local width = CELL * detail.Cells
		local corner = position + ahead * width * AHEAD - Vector3.new(width, 0, width) / 2
		local roofs = findRoofs(corner)
		for _, cell in cells do
			placeCell(cell, corner, roofs, isIndoors)
		end
		local turn = if ahead.Magnitude > 0.05 then CFrame.lookAlong(Vector3.zero, ahead) else CFrame.identity
		far.CFrame = CFrame.new(position + turn.LookVector * FAR_AHEAD * math.min(1, ahead.Magnitude * 2))
			* tilt
			* turn
		-- From a room it can be seen through a window, but only when it is all in front of the house.
		local isFarOpen = not isIndoors
		if isIndoors and ahead.Magnitude > 0.5 then
			local near = position + turn.LookVector * (FAR_AHEAD - FAR_SIZE.Z / 2)
			isFarOpen = not hasRoof(near)
				and not hasRoof(near + turn.RightVector * FAR_SIZE.X / 4)
				and not hasRoof(near - turn.RightVector * FAR_SIZE.X / 4)
		end
		for _, emitter in farEmitters do
			emitter.Enabled = isFarOpen
		end
		sky.CFrame = CFrame.new(position + Vector3.yAxis * CLOUD_HEIGHT)
	end
	follow()
	folder.Parent = Workspace
	scope:Add(task.spawn(function()
		while true do
			task.wait(INTERVAL)
			follow()
		end
	end))

	if kind.Glow and kind.GlowPause then
		local pause: NumberRange, glow: number = kind.GlowPause, kind.Glow
		local random = Random.new()
		scope:Add(task.spawn(function()
			while true do
				task.wait(random:NextNumber(pause.Min, pause.Max))
				if not Motion.Reduced:get() then
					fade(layer, GLOW_IN, { Brightness = kind.Brightness + glow })
					task.wait(GLOW_IN)
					fade(layer, GLOW_OUT, { Brightness = kind.Brightness })
				end
			end
		end))
	end

	return function()
		scope:Destroy()
		-- What is in the air still comes down.
		for _, emitter in all do
			emitter.Enabled = false
		end
		fade(layer, FADE_SECONDS, { Brightness = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) })
		fade(cover, FADE_SECONDS, { Value = 0 })
		remains:Delay(FADE_SECONDS + 1, function()
			remains:Destroy()
		end)
	end
end
