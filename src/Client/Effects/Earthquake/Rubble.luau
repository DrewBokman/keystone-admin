--!strict
--[[
	Small stones of an earthquake. Those on the ground around the camera tremble before anything else does, and hop with
	every jolt. Others break off walls and roofs when a jolt gets there, fall, bounce once or twice and stay there.

	All of them are only drawn, with a simple fall and bounce of their own. In the end they sink into the ground.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Dust = require(script.Parent.Dust)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Survey = require(script.Parent.Survey)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

type Stone = {
	Part: BasePart,
	Place: Vector3,
	Speed: Vector3,
	--- Height of the ground there.
	Floor: number,
	Size: number,
	Turn: CFrame,
	Axis: Vector3,
	Spin: number,
	--- 0 to 1: how far it is out of the ground, and whether it should be.
	Out: number,
	IsOut: boolean,
	--- Whether it lies still.
	Rests: boolean,
	--- When one that broke off sinks in.
	Goes: number,
	Next: number,
}

--- Studs around the camera with stones that hop, and per second squared that they fall. Things that are small in the picture
--- must not float.
local NEAR, GRAVITY = 34, 90
--- What is left of a speed after a bounce, and studs per second below which it lies still.
local BOUNCE, STILL = 0.34, 2.4
--- Studs per second of a hop at a jolt of full power.
local HOP = 17
--- Hops per second while it only trembles, and how fast those are.
local TREMBLES, SHIVER = 7, 4.2
--- Seconds that one takes to come out of the ground and to sink in.
local COMES = 0.25
--- Nothing breaks off closer to the camera than that, in studs to the side, since it would fall through the picture as a large
--- block.
local CLOSE = 7
--- Hidden ones wait below the map's ground at the middle.
local AWAY = Vector3.new(0, -40, 0)

return function(scope: Scope.Scope, stage: Stage.Stage, dust: Dust.Dust): (t: number, camera: Camera) -> ()
	local tier, origin = stage.Tier, stage.Origin
	local random = Random.new(stage.Seed + 91)
	local calm = if stage.Reduced then 0.45 else 1

	local function stone(name: string, shadow: boolean): Stone
		return {
			Part = Kit.part(scope, if random:NextNumber() < 0.45 then "WedgePart" else "Part", {
				Name = name,
				Transparency = 1,
				Size = Vector3.one,
				Position = origin + AWAY,
				CastShadow = shadow,
				Parent = stage.Base,
			}),
			Place = origin + AWAY,
			Speed = Vector3.zero,
			Floor = origin.Y,
			Size = 0.3,
			Turn = CFrame.identity,
			Axis = Vector3.xAxis,
			Spin = 0,
			Out = 0,
			IsOut = false,
			Rests = true,
			Goes = math.huge,
			Next = 1,
		}
	end
	local pebbles: { Stone }, chips: { Stone } = {}, {}
	for index = 1, tier.Pebbles do
		pebbles[index] = stone("Pebble", false)
	end
	for index = 1, tier.Chips do
		chips[index] = stone("Chip", tier.Shadows)
	end

	local function dress(one: Stone, color: Color3, material: Enum.Material, size: number)
		one.Size = size
		one.Part.Size = size * Vector3.new(1, random:NextNumber(0.4, 0.75), random:NextNumber(0.65, 1.3))
		one.Part.Color = Kit.scale(color, random:NextNumber(0.68, 1.12))
		one.Part.Material = material
		one.Turn = CFrame.Angles(
			random:NextNumber(-0.4, 0.4),
			random:NextNumber(0, 6.28),
			random:NextNumber(-0.4, 0.4)
		)
	end

	local function kick(one: Stone, speed: Vector3)
		one.Speed += speed
		one.Rests = false
		one.Axis = random:NextUnitVector()
		one.Spin = random:NextNumber(0.4, 1) * math.min(speed.Magnitude, 24)
	end

	local nextChip = 0
	dust.OnJolt = function(spot: Dust.Spot, power: number, way: Vector3, t: number)
		if spot.Kind == "Ground" or power < 0.2 or stage.Left < 1 then
			return
		end
		local isCeiling = spot.Kind == "Ceiling"
		local camera = Workspace.CurrentCamera
		if camera and ((spot.Place - camera.CFrame.Position) * Kit.LEVEL).Magnitude < CLOSE then
			return
		end
		local count =
			math.floor(power * (if isCeiling then 1.6 else 3.2) * (tier.Chips / 40) + random:NextNumber())
		local along = if isCeiling then Vector3.xAxis else spot.Normal:Cross(Vector3.yAxis)
		for _ = 1, count do
			nextChip = nextChip % #chips + 1
			local chip = chips[nextChip]
			dress(
				chip,
				spot.Color,
				spot.Material,
				random:NextNumber(0.16, 0.5)
					+ (if isCeiling then 0.35 else 0.75) * power * random:NextNumber() ^ 3
			)
			chip.Place = spot.Place
				+ along * random:NextNumber(-4, 4)
				+ (if isCeiling then Vector3.zero else spot.Normal * random:NextNumber(0.2, 0.9))
			chip.Floor = spot.Place.Y - spot.Drop
			chip.Speed = Vector3.zero
			chip.Out, chip.IsOut = 1, true
			chip.Goes = t + random:NextNumber(9, 16)
			chip.Part.Transparency = 0
			kick(
				chip,
				(
					if isCeiling
						then Vector3.zero
						else spot.Normal * Kit.LEVEL * random:NextNumber(0.5, 4 + 4 * power)
				) + way * 2 * power
			)
		end
	end

	--- Puts one that hops somewhere on the ground around the camera.
	local function settle(one: Stone, eye: Vector3, ahead: Vector3, height: number)
		local angle, away = random:NextNumber(0, 2 * math.pi), NEAR * random:NextNumber(0.1, 1) ^ 0.6
		local place = eye
			+ (Vector3.new(math.cos(angle), 0, math.sin(angle)) * away + ahead * 0.6 * NEAR) * 0.8
		local ground = Survey.ground(Vector3.new(place.X, height, place.Z), math.min(5, eye.Y - height), 12)
		if not ground then
			return
		end
		dress(
			one,
			ground.Color:Lerp(
				if stage.IsInside then Look.PLASTER else Look.EARTH,
				random:NextNumber(0.1, 0.7)
			),
			Enum.Material.Slate,
			random:NextNumber(0.1, 0.34)
		)
		one.Place, one.Floor = ground.Place, ground.Place.Y
		one.Speed, one.Rests = Vector3.zero, true
		one.Out, one.IsOut = 0, false
		one.Next = 1
	end

	local last = -1
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	--- Moves one on, and notes where it has to be drawn.
	local function step(one: Stone, dt: number)
		local wanted = if one.IsOut then 1 else 0
		if one.Rests and one.Out == wanted then
			return
		end
		one.Out += math.clamp(wanted - one.Out, -dt / (4 * COMES), dt / COMES)
		if not one.Rests then
			one.Speed -= Vector3.new(0, GRAVITY * dt, 0)
			one.Place += one.Speed * dt
			one.Turn = CFrame.fromAxisAngle(one.Axis, one.Spin * dt) * one.Turn
			if one.Place.Y <= one.Floor and one.Speed.Y < 0 then
				one.Place = Vector3.new(one.Place.X, one.Floor, one.Place.Z)
				one.Speed = Vector3.new(one.Speed.X * 0.5, -BOUNCE * one.Speed.Y, one.Speed.Z * 0.5)
				one.Spin *= 0.5
				if one.Speed.Y < STILL then
					one.Speed, one.Rests = Vector3.zero, true
				end
			end
		end
		local isHidden = one.Out <= 0
		one.Part.Transparency = if isHidden then 1 else 0
		table.insert(parts, one.Part)
		table.insert(
			frames,
			if isHidden
				then CFrame.new(origin + AWAY)
				else CFrame.new(one.Place + Vector3.new(0, one.Size * (one.Out - 0.78), 0)) * one.Turn
		)
	end

	local turn = 0
	return function(t, camera)
		local dt = if last < 0 then 0 else math.clamp(t - last, 0, 0.05)
		last = t
		local eye = camera.CFrame.Position
		local isOver = t > stage.Closes or stage.Left < 1
		if not isOver and eye.Magnitude < 1e5 then
			local below = Survey.cast(eye, Vector3.new(0, -60, 0), true)
			local ahead = camera.CFrame.LookVector * Kit.LEVEL
			if below then
				-- One of them in each frame is looked after, all at first.
				for _ = 1, if turn == 0 then #pebbles else 2 do
					turn = turn % #pebbles + 1
					local one = pebbles[turn]
					if
						((one.Place - eye) * Kit.LEVEL).Magnitude > 1.7 * NEAR
						or math.abs(one.Place.Y - below.Position.Y) > 30
					then
						settle(one, eye, ahead, below.Position.Y)
					end
				end
			end
		end
		table.clear(parts)
		table.clear(frames)
		local shivers = stage.Tremble * TREMBLES * dt
		local away = ((eye - origin) * Kit.LEVEL).Magnitude
		local delay = Timeline.delay(away)
		local felt = Timeline.felt(stage.Kind, away)
		for _, one in pebbles do
			if isOver then
				one.IsOut = false
			elseif one.Place.Y > origin.Y + AWAY.Y then
				if shivers > 0 and one.Rests and random:NextNumber() < shivers then
					one.IsOut = true
					kick(
						one,
						Vector3.new(0, SHIVER * calm * (0.4 + stage.Tremble) * random:NextNumber(0.5, 1), 0)
					)
				end
				-- Each a moment earlier or later than the others.
				local jolt = stage.Jolts[one.Next]
				while jolt and t > jolt.At + delay + 0.12 * (one.Size * 10 % 1) do
					one.Next += 1
					if t - jolt.At - delay < 0.4 and jolt.Power * felt > 0.12 then
						local power = jolt.Power * felt * calm
						one.IsOut = true
						kick(
							one,
							Vector3.new(0, HOP * power * random:NextNumber(0.35, 1), 0)
								+ jolt.Way * 3.5 * power * random:NextNumber(0.2, 1)
						)
					end
					jolt = stage.Jolts[one.Next]
				end
			end
			step(one, dt)
		end
		for _, one in chips do
			if one.IsOut and (isOver or t > one.Goes) then
				one.IsOut = false
			end
			step(one, dt)
		end
		if #parts > 0 then
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end
end
