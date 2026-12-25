--!strict
--[[
	Dirt that bots with a gait of their own throw up: the undead when they dig themselves out of the ground, and whoever storms ahead.
	Only for those near the camera, out of a few emitters that all of them share, so a thousand cost no more than twenty.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Disaster = require(Client.Effects.Disaster.Kit)
local Ground = require(script.Parent.Ground)
local Scope = require(Client.Core.Scope)
local Stock = require(script.Parent.Stock)
local Wire = require(Client.Parent.Shared.HordeWire)

--- Emitters for each kind, seconds between two looks at who needs one, and how many puffs there are at most each time.
local EMITTERS, LOOKS, MOST = 6, 0.1, 6
--- Seconds for which one that rises throws up dirt, and how often one that runs does at each look.
local DIGS, RUNS = 1.5, 0.16
--- Seconds without dust after which the color of the ground is looked at again. What still hangs in the air would change with it.
local SETTLED = 3
--- What all ground looks a bit like once it is in the air, and how much.
local EARTH, EARTHY = Color3.fromRGB(122, 104, 80), 0.6

return function(
	scope: Scope.Scope,
	folder: Instance
): (lists: { { Book.Entry } }, looks: any, now: number) -> ()
	local clouds: { { Holder: Attachment, Emitter: ParticleEmitter } } = {}
	local clods: { { Holder: Attachment, Emitter: ParticleEmitter } } = {}
	local base: Part? = nil
	local random = Random.new()
	local lookedAt, emittedAt, next = 0, -math.huge, 0

	local function build()
		local part = Disaster.part(scope, "Part", {
			Name = "Dust",
			Transparency = 1,
			Size = Vector3.one,
			Parent = folder,
		})
		base = part
		for index = 1, EMITTERS do
			local cloud, clod = Instance.new("Attachment"), Instance.new("Attachment")
			cloud.Parent, clod.Parent = part, part
			clouds[index] = {
				Holder = cloud,
				Emitter = Disaster.emitter(scope, {
					Texture = Disaster.SMOKE,
					Lifetime = NumberRange.new(0.8, 1.5),
					Speed = NumberRange.new(1, 4),
					SpreadAngle = Vector2.new(70, 70),
					Drag = 2,
					Acceleration = Vector3.new(0, 0.6, 0),
					Rotation = NumberRange.new(0, 360),
					RotSpeed = NumberRange.new(-30, 30),
					Size = Disaster.numbers({ 0, 1, 1, 3.4 }, 1, 0.25),
					Transparency = Disaster.fade({ 0, 0, 0.12, 0.42, 0.5, 0.26, 1, 0 }),
					Parent = cloud,
				}),
			}
			clods[index] = {
				Holder = clod,
				Emitter = Disaster.emitter(scope, {
					Texture = Disaster.PUFF,
					Lifetime = NumberRange.new(0.4, 0.8),
					Speed = NumberRange.new(6, 13),
					SpreadAngle = Vector2.new(35, 35),
					Acceleration = Vector3.new(0, -40, 0),
					Rotation = NumberRange.new(0, 360),
					Size = Disaster.numbers({ 0, 0.32, 1, 0.2 }, 1, 0.4),
					Transparency = Disaster.fade({ 0, 1, 0.8, 1, 1, 0 }),
					Parent = clod,
				}),
			}
		end
	end

	--- Takes the color of the ground at a place for all of them.
	local function dye(place: Vector3)
		local hit = Workspace:Raycast(place + Vector3.new(0, 2, 0), Vector3.new(0, -5, 0), Ground.Rays)
		local color = EARTH
		if hit then
			local own = if hit.Instance:IsA("Terrain")
				then Workspace.Terrain:GetMaterialColor(hit.Material)
				elseif hit.Instance:IsA("BasePart") then hit.Instance.Color
				else EARTH
			color = own:Lerp(EARTH, EARTHY)
		end
		for index, cloud in clouds do
			cloud.Emitter.Color = Disaster.color(color)
			clods[index].Emitter.Color = Disaster.color(Disaster.scale(color, 0.55))
		end
	end

	--- Lets some of the bots in these lists raise dust. Looks is what a Stock knows of them.
	return function(lists, looks: { [number]: Stock.Known }, now)
		if now - lookedAt < LOOKS then
			return
		end
		lookedAt = now
		local left = MOST
		for _, list in lists do
			for _, entry in list do
				local known = looks[entry.Look]
				local gait = known and known.Look.Gait
				if not gait or not entry.IsSeen or entry.IsReal then
					continue
				end
				local digs = gait == "undead"
					and entry.Pose == Wire.Pose.cheer
					and now - entry.PoseSince < DIGS
				local runs = not digs and entry.Act == "run" and random:NextNumber() < RUNS
				if not digs and not runs then
					continue
				end
				if not base then
					build()
				end
				local place = Vector3.new(entry.X, entry.Y + entry.Ground + 0.2, entry.Z)
				if now - emittedAt > SETTLED then
					dye(place)
				end
				emittedAt = now
				next = next % EMITTERS + 1
				clouds[next].Holder.WorldPosition = place
				clouds[next].Emitter:Emit(if digs then 3 else 1)
				if digs then
					clods[next].Holder.WorldPosition = place
					clods[next].Emitter:Emit(4)
				end
				left -= 1
				if left <= 0 then
					return
				end
			end
		end
	end
end
