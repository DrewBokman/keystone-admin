--!strict
--[[
	What makes the surface look like water: foam in torn ribbons and islands, clouds of dirt that well up, and the sun that
	glitters on the waves. All of it drifts with the current, tilts with the waves, and dissolves and forms again.

	A ribbon is not one long piece, which would look painted on, but many soft patches that lie over each other where a field
	of noise in the water is high.
]]

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
--- Studs from one ribbon to the next along the current and across, and seconds in which they become others.
local ALONG, ACROSS, TURNS = 52, 17, 11
--- Studs that one can be long, so that it still fits onto the waves.
local LONGEST = 24
--- Frames in which every patch has asked once how much foam there is.
local EACH = 4
--- Studs under water from which on nothing of it can be seen.
local HIDDEN = 1.5
--- Places that a patch chooses from, to be in a ribbon rather than between two.
local TRIES = 3
--- Studs across in which the small ones are.
local NEAR = 84
--- Studs around the camera in which the sun glitters, and seconds for one of these lights.
local GLITTERS, LASTS = 90, 0.3
local AWAY = CFrame.new(0, -5000, 0)

type Patch = {
	Part: BasePart,
	Decal: Decal,
	Key: number,
	X: number,
	Z: number,
	Turn: number,
	--- Half of its length along the current.
	Half: number,
	--- Studs over the water.
	Lift: number,
	IsDirt: boolean,
	IsRipple: boolean,
	--- How much foam there is where it is.
	Much: number,
	Opacity: number,
	Shown: number,
}

--- From about -0.7 to 0.7, how much foam there is at a place in the water.
local function field(x: number, z: number, t: number, seed: number): number
	-- They wind, as nothing in water is straight.
	z += 14 * math.noise(x / 44, z / 60, seed + 3.7)
	return math.noise(x / ALONG, z / ACROSS, seed + t / TURNS)
		+ 0.45 * math.noise(x / 15 + 7, z / 9, seed + 1.7 * t / TURNS)
end

--- How the patches of one kind lie: how many, studs across, how far ahead of the camera their middle is as a part of that,
--- which part of them is dirt, which part of the others only ripples, and how large they are, of the studs from one to the next.
type Layer = { Count: number, Spread: number, Ahead: number, Wells: number, Ripples: number, Size: NumberRange }

--- Lays patches of one kind on the water, and returns what moves them.
local function newLayer(scope: Scope.Scope, stage: Stage.Stage, layer: Layer): (camera: Camera) -> ()
	local Look = stage.Look
	local count = math.floor(math.sqrt(layer.Count))
	local spread = layer.Spread
	local cell = spread / count
	local patches: { Patch } = {}
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	for index = 1, count * count do
		local part: BasePart = Kit.part(scope, "Part", {
			Name = "Foam",
			Transparency = 1,
			Size = Vector3.new(10, 0.05, 10),
			CFrame = AWAY,
			Parent = stage.Base,
		})
		patches[index] = {
			Part = part,
			Decal = New(scope, "Decal", {
				Texture = Kit.SMOKE,
				Face = Enum.NormalId.Top,
				Color3 = Look.SCUM,
				Transparency = 1,
				Parent = part,
			}),
			Key = 0,
			X = 0,
			Z = 0,
			Turn = 0,
			Half = 0,
			Lift = 0,
			IsDirt = false,
			IsRipple = false,
			Much = 0,
			Opacity = 0,
			Shown = 1,
		}
		parts[index], frames[index] = part, AWAY
	end
	local frame = stage.Frame
	local X, Y, Z = frame.XVector, frame.YVector, frame.ZVector
	local origin = frame.Position

	local seed = stage.Surge.Seed % 1000 + 0.37
	--- Gives a patch the look of a place in the water.
	local function dress(patch: Patch, row: number, column: number)
		local random = Random.new(row * 7919 + column * 104729 + stage.Surge.Seed)
		local isDirt = random:NextNumber() < layer.Wells
		local best = -math.huge
		for _ = 1, if isDirt then 1 else TRIES do
			local x = (row + random:NextNumber(-0.2, 1.2)) * cell
			local z = (column + random:NextNumber(-0.2, 1.2)) * cell
			local much = field(x, z, stage.T // TURNS * TURNS, seed)
			if much > best then
				best, patch.X, patch.Z = much, x, z
			end
		end
		-- Mostly along the ribbon that it is in.
		patch.Turn = random:NextNumber(-0.7, 0.7) + (if random:NextNumber() < 0.5 then math.pi else 0)
		patch.IsDirt, patch.Lift = isDirt, if isDirt then 0.05 else random:NextNumber(0.08, 0.14)
		patch.IsRipple = not isDirt and random:NextNumber() < layer.Ripples
		local wide, long
		if isDirt then
			wide = random:NextNumber(13, 24)
			long = math.min(wide * random:NextNumber(1, 1.7), LONGEST)
			patch.Decal.Color3 = if random:NextNumber() < 0.6 then Look.DARK else Look.PALE
			patch.Opacity = random:NextNumber(0.3, 0.6)
		elseif patch.IsRipple then
			-- A small wave that the sky is seen in, across the current.
			wide = random:NextNumber(0.5, 1.5)
			long = random:NextNumber(3, 8)
			patch.Turn += math.pi / 2
			patch.Decal.Color3 = if random:NextNumber() < 0.6 then Look.RIPPLE else Look.DARK
			patch.Opacity = random:NextNumber(0.3, 0.65)
		else
			-- Of very different sizes, and the larger the fainter, so that nobody recognizes the picture in them.
			local size = random:NextNumber()
			wide = (layer.Size.Min + (layer.Size.Max - layer.Size.Min) * size * size) * cell
			long = math.min(wide * random:NextNumber(1, 2.2), LONGEST)
			patch.Decal.Color3 = Look.SCUM:Lerp(Look.PALE, random:NextNumber(0, 0.5))
			patch.Opacity = random:NextNumber(0.55, 1) * (1 - 0.6 * size)
		end
		patch.Part.Size = Vector3.new(long, 0.05, wide)
		patch.Half = 0.4 * (math.abs(math.cos(patch.Turn)) * long + math.abs(math.sin(patch.Turn)) * wide)
	end

	local turn, wasHidden = 0, false
	return function(camera)
		local isHidden = stage.Under > HIDDEN
		if isHidden and wasHidden then
			return
		end
		wasHidden = isHidden
		local drift = stage.Drift
		-- Most of it lies where the camera looks.
		local look = frame:VectorToObjectSpace(camera.CFrame.LookVector) * Kit.LEVEL
		local middle = stage.Eye + look * layer.Ahead * spread
		local firstRow = math.floor((middle.X - drift) / cell - count / 2)
		local firstColumn = math.floor(middle.Z / cell - count / 2)
		-- How much foam there is changes slowly, so each patch only asks for it every few frames.
		turn = (turn + 1) % EACH
		for row = firstRow, firstRow + count - 1 do
			for column = firstColumn, firstColumn + count - 1 do
				local index = (row % count) * count + column % count + 1
				local patch = patches[index]
				local key = row * 100003 + column
				local isNew = patch.Key ~= key
				if isNew then
					patch.Key = key
					dress(patch, row, column)
				end
				local x, z = patch.X + drift, patch.Z
				local y, _, since = stage.Drawn(x, z)
				local out = math.max(math.abs(x - middle.X), math.abs(z - middle.Z))
				local opacity = patch.Opacity * (1 - smooth(0.36 * spread, 0.485 * spread, out))
				if patch.IsRipple then
					-- They come and go.
					opacity *= smooth(-0.3, 0.3, math.noise(index * 7.7, 0.6 * stage.T))
				elseif not patch.IsDirt then
					-- The rush is white nearly everywhere, and only ribbons and islands are left when it is over.
					local fresh = math.exp(-math.max(since, 0) / 7)
					if isNew or index % EACH == turn then
						patch.Much = field(patch.X, z, stage.T, seed)
					end
					opacity *= smooth(0.1 - 0.75 * fresh, 0.6 - 0.75 * fresh, patch.Much)
				end
				if since < 0.2 or opacity < 0.02 or isHidden then
					frames[index] = AWAY
					continue
				end
				local shown = math.round((1 - opacity) * 40) / 40
				if shown ~= patch.Shown then
					patch.Shown = shown
					patch.Decal.Transparency = shown
				end
				-- It lies on the pieces of water at both of its ends, and goes over what is higher between them.
				local before, after = stage.Drawn(x - patch.Half, z), stage.Drawn(x + patch.Half, z)
				if before < -100 or after < -100 then
					before, after = y, y
				end
				local slope = (after - before) / (2 * patch.Half)
				local between = (before + after) / 2
				local up = (Y - X * slope).Unit
				local along = X * math.cos(patch.Turn) + Z * math.sin(patch.Turn)
				along = (along - up * along:Dot(up)).Unit
				frames[index] = CFrame.fromMatrix(
					origin + X * x + Y * (math.max(between, y) + patch.Lift) + Z * z,
					along,
					up
				)
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local frame, Look = stage.Frame, stage.Look
	local layers = {
		newLayer(scope, stage, {
			Count = stage.Tier.Foam,
			Spread = stage.Tier.Spread,
			Ahead = 0.3,
			Wells = 0.2,
			Ripples = 0,
			Size = NumberRange.new(0.35, 1.4),
		}),
		newLayer(scope, stage, {
			Count = stage.Tier.Flecks,
			Spread = NEAR,
			Ahead = 0.25,
			Wells = 0,
			Ripples = 0.45,
			Size = NumberRange.new(0.15, 1.3),
		}),
	}
	local spot: Attachment = New(scope, "Attachment", { Parent = stage.Base })
	local glints = Kit.emitter(scope, {
		Name = "Glints",
		Texture = Kit.SPARK,
		Color = Look.GLINT,
		LightEmission = 1,
		LightInfluence = 0,
		Lifetime = NumberRange.new(0.6 * LASTS, 1.4 * LASTS),
		Speed = NumberRange.new(0),
		Rotation = NumberRange.new(0, 20),
		Size = Kit.numbers({ 0, 0, 0.5, 0.8, 1, 0 }, 1, 0.5),
		Transparency = Kit.fade({ 0, 0, 0.5, 0.9, 1, 0 }),
		ZOffset = 0.3,
		Parent = spot,
	})
	local random = Random.new(stage.Surge.Seed + 8)
	local owed = 0
	--- Lets the sun glitter on the slopes of waves that lie between it and the camera.
	local function glitter(dt: number)
		local sun = frame:VectorToObjectSpace(Lighting:GetSunDirection())
		local flat = sun * Kit.LEVEL
		if stage.Under > 0 or stage.Since < 0 or sun.Y < 0.03 or flat.Magnitude < 0.05 then
			return
		end
		local low = 1 - 0.6 * smooth(0.3, 0.95, sun.Y)
		owed = math.min(owed + stage.Tier.Glints * low * stage.Strain * stage.Left * dt, 4)
		while owed >= 1 do
			owed -= 1
			local away = GLITTERS * random:NextNumber(0.05, 1) ^ 0.7
			local aside = random:NextNumber(-0.5, 0.5) * random:NextNumber() * away
			local place = stage.Eye + flat.Unit * away + Vector3.new(-flat.Z, 0, flat.X).Unit * aside
			local y, slope, since = stage.Drawn(place.X, place.Z)
			if since > 1 and slope * flat.X > -0.02 then
				spot.Position = Vector3.new(place.X, y + 0.1, place.Z)
				glints:Emit(1)
			end
		end
	end

	return function(camera, dt)
		glitter(dt)
		for _, layer in layers do
			layer(camera)
		end
	end
end
