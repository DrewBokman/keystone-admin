--!strict
--[[
	Shots of the blasters: short bolts that fly from the end of a blaster to where the server says that they hit, and sparks there. Those
	of this player leave at once, to where this device thinks they go. Nothing here decides anything.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Held = require(Client.Effects.Wield.Held)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local New = require(Client.Core.New)

type Bolt = {
	Part: BasePart,
	From: Vector3,
	To: Vector3,
	At: number,
	Lasts: number,
	Kind: string?,
	IsFlying: boolean,
}
type Gun = { End: BasePart? }

export type Shots = {
	Fire: (player: Player, to: Vector3, kind: string?) -> (),
	Update: () -> (),
}

--- Studs per second of a bolt, how long it is, and how many there are at a time.
local SPEED, LONG, MOST = 520, 6, 36
--- Studs from which on a shot isn't heard any more, and seconds between two sounds of hits.
local HEARD, TICKS = 110, 0.07
--- Seconds between two glows at the end of a blaster.
local LIT = 0.4

return function(scope: Scope.Scope, stage: Stage.Stage, onHit: (kind: string?) -> ()): Shots
	local guns: Held.Held<Gun> = Held.new(scope, "KeystoneBlaster", function(tool): Gun
		local piece = Held.Pieces(tool, "KeystoneBlaster")[1]
		return { End = if piece then piece.Part else nil }
	end, function() end)
	local bolts: { Bolt } = {}
	for index = 1, MOST do
		bolts[index] = {
			Part = Kit.part(scope, "Part", {
				Name = "Bolt",
				Material = Enum.Material.Neon,
				Color = Look.SHOT,
				Size = Vector3.new(0.3, 0.3, LONG),
				Transparency = 1,
				Parent = stage.Base,
			}),
			From = Vector3.zero,
			To = Vector3.zero,
			At = 0,
			Lasts = 0,
			Kind = nil,
			IsFlying = false,
		}
	end
	local function spray(name: string, color: Color3, size: number, speed: number): ParticleEmitter
		return Kit.emitter(scope, {
			Name = name,
			Texture = Kit.SPARK,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 2.5,
			Lifetime = NumberRange.new(0.18, 0.45),
			Speed = NumberRange.new(0.4 * speed, speed),
			SpreadAngle = Vector2.new(180, 180),
			Drag = 3,
			ZOffset = 3,
			Size = Kit.numbers({ 0, 1, 1, 0.1 }, size, 0.4),
			Color = Kit.color(color),
			Transparency = Kit.fade({ 0, 1, 0.6, 0.8, 1, 0 }),
			Parent = New(scope, "Attachment", { Name = "Hit", Parent = stage.Base }),
		})
	end
	local usual, weak = spray("Sparks", Look.SHOT, 0.9, 26), spray("Sparks", Look.WEAK_CORE, 1.8, 44)
	local muzzle = Kit.emitter(scope, {
		Name = "Muzzle",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Lifetime = NumberRange.new(0.09),
		Speed = NumberRange.new(0),
		Size = Kit.numbers({ 0, 1.1, 1, 0.3 }),
		Color = Kit.color(Look.SHOT),
		Transparency = Kit.fade({ 0, 0.8, 1, 0 }),
		ZOffset = 0.5,
		Parent = New(scope, "Attachment", { Name = "Muzzle", Parent = stage.Base }),
	})

	local function emit(emitter: ParticleEmitter, place: Vector3, count: number)
		(emitter.Parent :: Attachment).Position = place - stage.Base.Position
		emitter:Emit(count)
	end
	local turn, tickedAt, litAt = 0, 0, 0
	local function land(bolt: Bolt)
		bolt.IsFlying = false
		bolt.Part.Transparency = 1
		local count = math.max(math.round(stage.Tier.Sparks * 0.5 * stage.Strain), 2)
		if bolt.Kind == "weak" then
			emit(weak, bolt.To, count + 2)
		else
			emit(usual, bolt.To, count)
		end
		onHit(bolt.Kind)
		if bolt.Kind and os.clock() - tickedAt > TICKS then
			tickedAt = os.clock()
			Sounds.Play(
				"IceBreaks",
				{ Place = bolt.To, Volume = if bolt.Kind == "weak" then 0.9 else 0.4, Speed = 1.7, Far = 160 }
			)
		end
	end

	return {
		Fire = function(player, to, kind)
			local gun = guns.Get(player)
			local from = Held.Muzzle(player, if gun then gun.End else nil)
			local camera = Workspace.CurrentCamera
			if not from or not camera then
				return
			end
			guns.Kick(player, 0.28, 7)
			-- Small, and seldom enough that a whole crowd doesn't flicker.
			if os.clock() - litAt > LIT and not stage.Reduced then
				litAt = os.clock()
				emit(muzzle, from, 1)
			end
			if (from - camera.CFrame.Position).Magnitude < HEARD then
				Sounds.Play("FreezeShot", { Place = from, Volume = 0.55, Speed = 1.5 })
			end
			turn = turn % MOST + 1
			local bolt = bolts[turn]
			bolt.From, bolt.To, bolt.Kind = from, to, kind
			bolt.At, bolt.Lasts, bolt.IsFlying = os.clock(), (to - from).Magnitude / SPEED, true
		end,
		Update = function()
			local now = os.clock()
			for _, bolt in bolts do
				if not bolt.IsFlying then
					continue
				end
				local share = (now - bolt.At) / math.max(bolt.Lasts, 0.02)
				if share >= 1 then
					land(bolt)
					continue
				end
				local way = bolt.To - bolt.From
				local long = math.min(LONG, way.Magnitude * 0.6)
				if long > 0.1 then
					local middle = bolt.From:Lerp(bolt.To, share)
					bolt.Part.Size = Vector3.new(0.3, 0.3, long)
					bolt.Part.CFrame = CFrame.lookAt(middle, middle + way)
					bolt.Part.Transparency = 0
				end
			end
		end,
	}
end
