--!strict
--[[
	Draws rain or snow around the camera, for this device only. The server says which of Kinds.luau.

		Kind         string, "Rain", "Snow" or "Storm"
		Wind         number?, how much of the wind of that kind there is, in percent. All of it without one
		CloudHeight  number?, studs from the camera up to the clouds

	There are three layers of tiles, see Layer.luau: small drops nearby, larger ones further off, and what lies
	or splashes on the ground. All of them are where the camera looks, which includes the air between it and
	a character far below. They lean with the wind.

	A tile under a roof isn't used, see Roofs.luau, so it stays dry in a room while it still rains outside the window.
	From outside, a small tile that a house reaches into from one side is halved. Some drops can still be seen
	inside: near the corners of the house, and in one that is lower than the camera.

	A layer over the picture makes it a little darker and greyer, and one large soft beam above the camera
	is the clouds, so no property that lighting commands or the experience use is touched. The lightning of a storm is
	an effect of its own, see Lightning.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Device = require("@Client/Core/Device")
local EffectRunner = require("@Client/EffectRunner")
local Kinds = require("@self/Kinds")
local Layer = require("@self/Layer")
local New = require("@Client/Core/New")
local Picture = require("@Client/Effects/Lightning/Picture")
local Roofs = require("@self/Roofs")
local Scope = require("@Client/Core/Scope")
local Sound = require("@self/Sound")

--- Tiles nearby: studs across and high, and from the camera to the middle of the furthest.
local NEAR_SIZE = 2 * Roofs.STEP
local NEAR_HEIGHT = 14
local NEAR_TO = 32
--- Those further off, and where they begin.
local FAR_SIZE = 4 * Roofs.STEP
local FAR_HEIGHT = 20
local FAR_FROM = 24
local FAR_TO = 72
--- How far away splashes are drawn, and how far below and above the camera.
local GROUND_TO = 32
local GROUND_BELOW = 26
local GROUND_ABOVE = 12
--- Splashes stop at what is so many studs higher.
local GROUND_STEP = 4
--- Seconds between looks at the roofs above what is near, and what is far, while nothing moves.
local INTERVAL = 0.4
local FAR_INTERVAL = 1.5
--- How far the camera moves, in studs, turns, as a part of its axes, and zooms, in degrees, before tiles are given
--- out anew.
local MOVED = 1.5
local TURNED = 0.03
local ZOOMED = 1
--- Studs ahead of the camera where tiles wait that aren't needed.
local WAIT_AHEAD = 16
--- What is on the ground stays there when that moves by fewer studs.
local SMALLEST = 0.5
--- Flakes that fill a tile at once begin with at least as many seconds.
local SHORTEST = 0.05
--- The clouds: studs above the camera, unless the server says how many, and across.
local CLOUD_HEIGHT = 180
local CLOUD_SIZE = 10000
local CLOUD_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"
--- How solid the texture is from its edge to its middle, as parts of that way and of the middle. It is the same
--- in both directions, so one can be drawn by the texture and the other by Transparency.
local CLOUD_PROFILE = {
	{ 0, 0 },
	{ 0.3, 0.015 },
	{ 0.4, 0.05 },
	{ 0.5, 0.13 },
	{ 0.6, 0.28 },
	{ 0.7, 0.52 },
	{ 0.8, 0.77 },
	{ 0.9, 0.94 },
	{ 1, 1 },
}
--- Seconds in which the picture changes.
local FADE_SECONDS = 2
local RENDER_STEP = "KeystoneWeather"

--- Corners of a tile, in halves of it from the middle.
local CORNERS = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
local EDGES = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
--- States of a tile of which only one half is used, by the side that is open.
local HALVES = {
	[2] = Vector3.xAxis,
	[3] = -Vector3.xAxis,
	[4] = Vector3.zAxis,
	[5] = -Vector3.zAxis,
}

--- What Roblox makes at most from one emitter per second, on phones and elsewhere.
local MOST_PHONE = 100
local MOST = 400

--- How much a device draws: tiles, and which part of the rate in Kinds.luau each emitter has. The weakest see
--- less far, which leaves it as dense with far fewer drops.
type Detail = {
	Near: number,
	NearRate: number,
	Far: number,
	FarRate: number,
	Ground: number,
	GroundRate: number,
}
local FULL: Detail = { Near = 12, NearRate = 1, Far = 16, FarRate = 1, Ground = 9, GroundRate = 1 }
local PHONE: Detail = { Near = 10, NearRate = 0.5, Far = 12, FarRate = 0.6, Ground = 9, GroundRate = 0.4 }
local LOW: Detail = { Near = 6, NearRate = 0.42, Far = 6, FarRate = 0.38, Ground = 0, GroundRate = 0 }

--- How many are running, since one that ends goes on while the next begins.
local started = 0

local function fade(instance: Instance, seconds: number, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, TweenInfo.new(seconds, Enum.EasingStyle.Sine), goal)
	tween:Play()
	return tween
end

local function isPhone(): boolean
	return Device.Compact:get() or Device.Input:get() == "touch"
end

local function getDetail(): Detail
	if Device.LowQuality:get() then
		return LOW
	end
	return if isPhone() then PHONE else FULL
end

return function(params: { [string]: any }): () -> ()
	local kind = Kinds[params.Kind]
	local detail = getDetail()
	local most = if isPhone() then MOST_PHONE else MOST
	local scope = Scope.new()
	--- Fades out after everything else has ended.
	local remains = Scope.new()
	local sound = Sound(scope, params.Kind)

	local layer: ColorCorrectionEffect = New(remains, "ColorCorrectionEffect", {
		Name = "KeystoneWeather",
		Parent = Lighting,
	})
	fade(layer, FADE_SECONDS, {
		Brightness = kind.Brightness,
		Saturation = kind.Saturation,
		TintColor = kind.Tint,
	})
	if params.Kind == "Storm" then
		scope:Delay(FADE_SECONDS + 0.1, function()
			Picture.Lend(layer, kind.Tint)
			scope:Add(function()
				Picture.TakeBack(layer)
			end)
		end)
	end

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
		isOnGround: boolean
	): ParticleEmitter
		return New(remains, "ParticleEmitter", {
			Rate = math.min(rate, most),
			EmissionDirection = if isOnGround then Enum.NormalId.Top else Enum.NormalId.Bottom,
			-- Tiles in the air take their flakes along. Roblox turns what lies flat (VelocityPerpendicular) the wrong
			-- way when it is locked, and tiles on the ground are turned with it, so those are filled again.
			LockedToPart = not isOnGround,
			LocalTransparencyModifier = 1,
			Enabled = false,
			Parent = parent,
		}, nil, look)
	end

	local all: { ParticleEmitter } = {}
	local function newTiles(
		name: string,
		count: number,
		size: Vector3,
		looks: { { Rate: number, Look: Kinds.Look } },
		rate: number,
		isOnGround: boolean
	): { Layer.Tile }
		local tiles: { Layer.Tile } = {}
		for index = 1, count do
			local tile: Layer.Tile = {
				State = Layer.WHOLE,
				Part = newPart(name, size),
				Emitters = {},
				Rates = {},
				Seen = 0,
				Goal = 0,
				Set = 0,
				Update = 0,
				Left = 0,
			}
			for number, entry in looks do
				local emitter = newEmitter(tile.Part, entry.Look, entry.Rate * rate, isOnGround)
				tile.Emitters[number], tile.Rates[number] = emitter, emitter.Rate
				table.insert(all, emitter)
			end
			tiles[index] = tile
		end
		return tiles
	end

	local sky = newPart("Sky", Vector3.one)
	local function newCloud(from: number, to: number, extra: New.Properties?): Beam
		return New(remains, "Beam", {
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
				Position = Vector3.new(from * CLOUD_SIZE, 0, 0),
				Parent = sky,
			}),
			Attachment1 = New(remains, "Attachment", {
				Position = Vector3.new(to * CLOUD_SIZE, 0, 0),
				Parent = sky,
			}),
			Parent = sky,
		}, nil, extra)
	end
	local clouds: { Beam } = {}
	if kind.IsSplit then
		for index, side in { -0.5, 0.5 } do
			-- All along it shows the middle of the texture, and Transparency does the rest.
			clouds[index] = newCloud(side, 0, { TextureLength = 0.001, Segments = 10 })
			clouds[index]:SetTextureOffset(0.5)
		end
	else
		clouds[1] = newCloud(-0.5, 0.5)
	end
	local function coverSky(share: number)
		local solid = share * (1 - kind.CloudTransparency)
		local transparency = NumberSequence.new(1 - solid)
		if kind.IsSplit then
			local points: { NumberSequenceKeypoint } = {}
			for index, point in CLOUD_PROFILE do
				points[index] = NumberSequenceKeypoint.new(point[1], 1 - solid * point[2])
			end
			transparency = NumberSequence.new(points)
		end
		for _, cloud in clouds do
			cloud.Transparency = transparency
		end
	end
	--- From 0 to 1, since sequences can't be tweened.
	local cover: NumberValue = New(remains, "NumberValue", { Value = 0 })
	remains:Connect(cover.Changed, coverSky)
	fade(cover, FADE_SECONDS, { Value = 1 })

	local lean = CFrame.Angles(0, 0, math.rad(kind.Wind * (params.Wind or 100) / 100))
	local cloudHeight: number = params.CloudHeight or CLOUD_HEIGHT
	local roofs = Roofs.new(lean)
	local isIndoors = false
	local hasEnded = false

	--- Whether something in a column keeps a box of air dry. Below the camera, everything does that
	--- the box hardly rises above. A roof above the camera does when anything could be seen below it.
	local function isCovered(column: Roofs.Column, middle: number, height: number, fall: number): boolean
		if column.Top > column.Here and column.IsRoof then
			return middle - (height + fall) / 2 < column.Top
		end
		return column.Top > middle + height * 0.4
	end

	--- What a tile is like whose middle is in this column. Indoors one roof above any part of it is enough to
	--- keep it dry. Outdoors a tree or a lamp shouldn't leave a hole in the rain.
	local function judge(
		x: number,
		z: number,
		reach: number,
		middle: number,
		height: number,
		fall: number,
		seconds: number,
		canHalve: boolean
	): Layer.State
		local center = roofs:Look(x, z, seconds)
		if not center then
			return nil
		end
		local isCenterCovered = isCovered(center, middle, height, fall)
		if isIndoors and isCenterCovered then
			return Layer.CLOSED
		end
		-- The middle counts twice: with a corner as well, about half of the tile would be in the house.
		local covered = if isCenterCovered then 2 else 0
		local bits = 0
		for index, corner in CORNERS do
			local column = roofs:Look(x + corner[1] * reach, z + corner[2] * reach, seconds)
			if not column then
				return nil
			end
			if isCovered(column, middle, height, fall) then
				covered += 1
				bits += 2 ^ (index - 1)
				if isIndoors or covered >= 3 then
					return Layer.CLOSED
				end
			end
		end
		if isIndoors and reach > 1 then
			-- Corners this far apart can miss a wall between them.
			for _, edge in EDGES do
				local column = roofs:Look(x + edge[1] * reach, z + edge[2] * reach, seconds)
				if not column then
					return nil
				elseif isCovered(column, middle, height, fall) then
					return Layer.CLOSED
				end
			end
		end
		if canHalve and not isCenterCovered then
			-- The bits are those of the two corners on one side.
			return if bits == 3
				then 2
				elseif bits == 12 then 3
				elseif bits == 5 then 4
				elseif bits == 10 then 5
				else Layer.WHOLE
		end
		return Layer.WHOLE
	end

	--- The lifetimes of emitters that were filled in the last frame. They are only set back in the next one, in case
	--- Roblox makes the flakes a little later than it is told to.
	local lifetimes: { [ParticleEmitter]: NumberRange } = {}

	--- Fills a tile that doesn't fit its flakes any more. As many appear as it has in the long run. The
	--- time that those have left is spread evenly, so this and the rate together are as dense as ever. With low graphics
	--- quality Roblox may lower rates but not these, so tiles in the air are moved without them.
	local function refill(tile: Layer.Tile)
		for _, emitter in tile.Emitters do
			emitter:Clear()
			if hasEnded then
				continue
			end
			local lifetime = lifetimes[emitter] or emitter.Lifetime
			local count = emitter.Rate * (lifetime.Min + lifetime.Max) / 2
			lifetimes[emitter] = lifetime
			emitter.Lifetime = NumberRange.new(math.min(SHORTEST, lifetime.Max), lifetime.Max)
			emitter:Emit(math.round(count))
		end
	end

	--- Halves a tile or makes it whole. Returns how far its middle is from that of the slot, and whether it has
	--- to be filled after it was moved.
	local function setShape(tile: Layer.Tile, size: number, height: number, state: number): (Vector3, boolean)
		local side = HALVES[state]
		local width = size - (if side then math.abs(side.X) * size / 2 else 0)
		local depth = size - (if side then math.abs(side.Z) * size / 2 else 0)
		local part = tile.Part
		local isDifferent = part.Size.X ~= width or part.Size.Z ~= depth
		if isDifferent then
			part.Size = Vector3.new(width, height, depth)
			for index, emitter in tile.Emitters do
				emitter.Rate = if side then tile.Rates[index] / 2 else tile.Rates[index]
			end
		end
		return if side then side * size / 4 else Vector3.zero, isDifferent
	end

	--- How far something falls on average. Flakes appear all over a tile, so what they fill lies half of that lower.
	local function getFall(look: Kinds.Look): number
		local speed: NumberRange, lifetime: NumberRange = look.Speed, look.Lifetime
		return (speed.Min + speed.Max) / 2 * (lifetime.Min + lifetime.Max) / 2
	end

	local nearFall, farFall = getFall(kind.Near[1].Look), getFall(kind.Far.Look)
	local near = Layer.new({
		Size = NEAR_SIZE,
		Height = NEAR_HEIGHT,
		Middle = 0,
		Extent = (NEAR_HEIGHT + nearFall) / 2,
		From = 0,
		To = NEAR_TO,
		Tiles = newTiles(
			"Air",
			detail.Near,
			Vector3.new(NEAR_SIZE, NEAR_HEIGHT, NEAR_SIZE),
			kind.Near,
			detail.NearRate,
			false
		),
		Judge = function(x, y, z)
			local middle = (y + 0.5) * NEAR_HEIGHT
			return judge(2 * x + 1, 2 * z + 1, 1, middle, NEAR_HEIGHT, nearFall, INTERVAL, true)
		end,
		Place = function(tile, x, y, z, state)
			local middle = Vector3.new(
				(x + 0.5) * NEAR_SIZE,
				(y + 0.5) * NEAR_HEIGHT + nearFall / 2,
				(z + 0.5) * NEAR_SIZE
			)
			local side, isDifferent = setShape(tile, NEAR_SIZE, NEAR_HEIGHT, state)
			tile.Part.CFrame = lean * CFrame.new(middle + side)
			if isDifferent then
				refill(tile)
			end
		end,
	})
	local far = Layer.new({
		Size = FAR_SIZE,
		Height = FAR_HEIGHT,
		Middle = 0,
		Extent = (FAR_HEIGHT + farFall) / 2,
		From = FAR_FROM,
		To = FAR_TO,
		Tiles = newTiles(
			"Far",
			detail.Far,
			Vector3.new(FAR_SIZE, FAR_HEIGHT, FAR_SIZE),
			{ kind.Far },
			detail.FarRate,
			false
		),
		Judge = function(x, y, z)
			local middle = (y + 0.5) * FAR_HEIGHT
			return judge(4 * x + 2, 4 * z + 2, 2, middle, FAR_HEIGHT, farFall, FAR_INTERVAL, false)
		end,
		Place = function(tile, x, y, z)
			local height = (y + 0.5) * FAR_HEIGHT + farFall / 2
			tile.Part.CFrame = lean * CFrame.new((x + 0.5) * FAR_SIZE, height, (z + 0.5) * FAR_SIZE)
		end,
	})
	local layers = { near, far }
	if detail.Ground > 0 then
		local ground = Layer.new({
			Size = NEAR_SIZE,
			Height = 0,
			Middle = (GROUND_ABOVE - GROUND_BELOW) / 2,
			Extent = (GROUND_ABOVE + GROUND_BELOW) / 2,
			From = 0,
			To = GROUND_TO,
			Tiles = newTiles(
				"Ground",
				detail.Ground,
				Vector3.new(NEAR_SIZE, 0.05, NEAR_SIZE),
				kind.Ground,
				detail.GroundRate,
				true
			),
			Judge = function(x, _, z, view)
				local column = roofs:Look(2 * x + 1, 2 * z + 1, INTERVAL)
				if not column then
					return nil
				elseif
					column.Top < column.Here - GROUND_BELOW
					or column.Top > column.Here + GROUND_ABOVE
					or (column.Top > column.Here and column.IsRoof)
				then
					return Layer.CLOSED
				end
				local middle = Vector3.new((x + 0.5) * NEAR_SIZE, column.Top, (z + 0.5) * NEAR_SIZE)
				if not Layer.isSeen(view, middle, NEAR_SIZE / 2, 0) then
					return nil
				end
				return judge(2 * x + 1, 2 * z + 1, 1, column.Top + GROUND_STEP, 0, 0, INTERVAL, true)
			end,
			Place = function(tile, x, _, z, state)
				local column = roofs:Look(2 * x + 1, 2 * z + 1, INTERVAL) :: Roofs.Column
				local position = lean * Vector3.new((x + 0.5) * NEAR_SIZE, column.Top, (z + 0.5) * NEAR_SIZE)
				local side, isDifferent = setShape(tile, NEAR_SIZE, 0.05, state)
				local normal = column.Normal
				local along = if math.abs(normal.Y) > 0.99
					then Vector3.xAxis
					else normal:Cross(Vector3.yAxis).Unit
				position += side - normal * side:Dot(normal) + normal * 0.08
				local hasMoved = (tile.Part.Position - position).Magnitude > SMALLEST
				tile.Part.CFrame = CFrame.fromMatrix(position, along, normal)
				if isDifferent or hasMoved then
					refill(tile)
				end
			end,
		})
		table.insert(layers, ground)
	end

	local player = Players.LocalPlayer
	--- The camera when tiles were given out, where it was a frame ago, and when roofs were looked at.
	local lastFrame, lastTime = CFrame.new(Vector3.one * math.huge), -math.huge
	local lastPosition = Vector3.zero
	--- The field of view, and the size of the picture.
	local lastZoom = Vector3.zero
	--- Whether something couldn't be done in the last frame, although the camera may stand still in the next.
	local isUnfinished = false

	--- What the camera sees, in the space that leans.
	local function getView(camera: Camera, frame: CFrame): Layer.View
		local up = math.tan(math.rad(camera.FieldOfView / 2))
		local right = up * camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y)
		local inside = lean:Inverse() * frame
		local planes = { inside.LookVector }
		for index, plane in
			{
				inside.LookVector * right + inside.RightVector,
				inside.LookVector * right - inside.RightVector,
				inside.LookVector * up + inside.UpVector,
				inside.LookVector * up - inside.UpVector,
			}
		do
			planes[index + 1] = plane.Unit
		end
		return { Position = inside.Position, Planes = planes }
	end

	local function follow(delta: number)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		for emitter, lifetime in lifetimes do
			emitter.Lifetime = lifetime
			lifetimes[emitter] = nil
		end
		local frame, size = camera.CFrame, camera.ViewportSize
		if not ((frame.Position + frame.LookVector).Magnitude < math.huge) then
			-- Other scripts can put it nowhere for a moment.
			return
		end
		local zoom = Vector3.new(camera.FieldOfView, size.X, size.Y)
		local hasMoved = not ((frame.Position - lastFrame.Position).Magnitude < MOVED)
			or (frame.LookVector - lastFrame.LookVector).Magnitude > TURNED
			or (frame.UpVector - lastFrame.UpVector).Magnitude > TURNED
			or (zoom - lastZoom).Magnitude > ZOOMED
		local isLate = os.clock() - lastTime > INTERVAL
		if hasMoved or isLate or isUnfinished then
			local view = getView(camera, frame)
			roofs:Begin(frame.Position.Y)
			local isDifferent = false
			if isLate then
				lastTime = os.clock()
				roofs:Ignore({ player.Character :: any })
				isDifferent = roofs:Renew() or roofs:IsBelowRoof(frame.Position) ~= isIndoors
				for _, group in layers do
					group:Wait(frame.Position + frame.LookVector * WAIT_AHEAD)
				end
			end
			if hasMoved or isDifferent or isUnfinished then
				isIndoors = roofs:IsBelowRoof(frame.Position)
				sound.SetIndoors(isIndoors)
				isUnfinished = false
				for _, group in layers do
					local isWaiting = group:Update(view, isDifferent)
					isUnfinished = isUnfinished or isWaiting
				end
				isUnfinished = isUnfinished or roofs.IsShort
				sky.CFrame = CFrame.new(frame.Position + Vector3.yAxis * cloudHeight)
				lastFrame, lastZoom = frame, zoom
			end
		end
		local moved = (frame.Position - lastPosition).Magnitude
		lastPosition = frame.Position
		for _, group in layers do
			group:Fade(delta, moved)
		end
	end
	for _, emitter in all do
		emitter.Enabled = true
	end
	follow(0)
	folder.Parent = Workspace
	-- After everything that moves the camera, so the picture never shows where it was a frame ago. Goes on
	-- for what is still in the air after the end.
	started += 1
	local binding = `{RENDER_STEP}{started}`
	RunService:BindToRenderStep(binding, Enum.RenderPriority.Last.Value, follow)
	remains:Add(function()
		RunService:UnbindFromRenderStep(binding)
	end)

	-- Fullbright promises to show everything.
	local function showLayer()
		layer.Enabled = not EffectRunner.Has("Fullbright")
		for _, cloud in clouds do
			cloud.Enabled = layer.Enabled
		end
	end
	remains:Connect(player:GetAttributeChangedSignal(EffectRunner.GetAttribute("Fullbright")), showLayer)
	showLayer()

	return function()
		scope:Destroy()
		hasEnded = true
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
