--!strict
--[[
	What everyone sees and hears of jetpacks: the fire that comes out of them, a smooth trail of smoke behind them, their light, and
	the dust that they blow away near the ground. How much they burn is known of this player's own, see Ride/Own, and worked out
	from how others move, so nothing is sent.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Band = require("@Features/Gadgets/Client/Effects/Ride/Band")
local Disguise = require("@Shared/Disguise")
local Jetpack = require("@Features/Gadgets/Shared/Jetpack")
local Lightning = require("@Client/Effects/Lightning/Look")
local Look = require("@Features/Gadgets/Client/Effects/Ride/Look")
local Make = require("@Client/Effects/Wield/Make")
local New = require("@Client/Core/New")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local Wearers = require("@Features/Gadgets/Client/Effects/Ride/Wearers")

--- Clear is how much shone through it when that was last set.
type Flame = { Nozzle: BasePart, Core: Make.Ribbon, Around: Make.Ribbon, Fire: ParticleEmitter, Clear: number }
type Jets = {
	Flames: { Flame },
	Smoke: Band.Band,
	Puffs: ParticleEmitter,
	Light: PointLight,
	Dust: ParticleEmitter,
	DustAt: BasePart,
	Burn: number,
	Phase: number,
	Sound: Sounds.Loop?,
	--- What somebody else's burn at, how fast they were when that was worked out, and how long ago that is.
	Goal: number,
	Up: number,
	Since: number,
}

--- Puffs of smoke per second, by what the device can draw.
local PUFFS: { [string]: number } = { low = 14, medium = 26, high = 40 }
--- How quickly a guess is followed up and down, per second.
local GROWS, SHRINKS = 16, 7
--- Studs that a flame is long at most, how wide it and its core are, and how much its length trembles.
local LONG, WIDE, THIN, TREMBLES = 3.4, 0.95, 0.4, 0.16
--- Studs over the ground in which it blows something away, and seconds between looks.
local BLOWS, LOOKS = 14, 0.12
--- Studs over the ground at which somebody stands on it.
local STANDS = 1
--- Below that they are off, and steps in which they get brighter.
local OFF, STEPS = 0.04, 16

return function(_: { [string]: any }): () -> ()
	local scope = Scope.new()
	local root = Make.Base(scope, "KeystoneJets", Workspace)
	local tier = Tiers.pick().Name
	local player = Players.LocalPlayer
	scope:Add(Sounds.Preload({ "JetBurns", "JetStarts" }))

	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.RespectCanCollide = true
	rays.IgnoreWater = false

	--- Looks at the ground below somebody, and at how they moved since the last time.
	local function look(jets: Jets, wearer: Wearers.Wearer)
		local position, up = wearer.Root.Position, wearer.Velocity.Y
		rays.FilterDescendantsInstances = { wearer.Character }
		local standing = position.Y
			- (wearer.Character:GetPivot().Y - wearer.Character:GetExtentsSize().Y / 2)
		local hit = Workspace:Raycast(position, Vector3.new(0, -standing - BLOWS, 0), rays)
		local height = if hit then hit.Distance - standing else math.huge
		jets.Goal = if height < STANDS then 0 else Jetpack.Guess(up, jets.Up, Workspace.Gravity, jets.Since)
		jets.Up, jets.Since = up, 0
		local blows = hit ~= nil and jets.Burn > 0.3
		jets.Dust.Enabled = blows
		if hit and blows then
			jets.DustAt.CFrame = Make.Upon(hit.Position + hit.Normal * 0.4, hit.Normal)
			jets.Dust.Color = if hit.Material == Enum.Material.Water then Look.SPRAY else Look.DUST
		end
	end

	local function draw(jets: Jets, wearer: Wearers.Wearer, burn: number)
		local isOn = burn > 0
		for index, flame in jets.Flames do
			local nozzle = flame.Nozzle
			local down = -nozzle.CFrame.XVector
			local mouth = nozzle.Position + down * nozzle.Size.X / 2
			-- Two waves that never meet, so that it trembles without flashing.
			local wave = math.sin(jets.Phase * 31 + index * 2) * 0.6 + math.sin(jets.Phase * 47 + index) * 0.4
			local long = LONG * burn * (1 + TREMBLES * wave)
			-- The air bends it back.
			local tip = mouth + down * long - wearer.Velocity * 0.012 * burn
			-- In steps, since a new sequence in every frame would cost more than anybody sees.
			local clear = 1 - math.ceil(math.min(burn * 1.4, 1) * STEPS) / STEPS * 0.92
			for _, ribbon in { flame.Around, flame.Core } do
				ribbon.Beam.Enabled = isOn
			end
			if isOn then
				flame.Around.Set(mouth - down * 0.2, down, tip, down, long / 3)
				flame.Core.Set(mouth - down * 0.1, down, mouth:Lerp(tip, 0.62), down, long / 5)
				if clear ~= flame.Clear then
					flame.Clear = clear
					flame.Around.Beam.Transparency = NumberSequence.new(clear, 1)
					flame.Core.Beam.Transparency = NumberSequence.new(clear * 0.8, 1)
				end
			end
			flame.Fire.Enabled = isOn
		end
		jets.Smoke.Set(burn)
		jets.Puffs.Enabled = burn > 0.15
		jets.Light.Brightness = burn * 1.3
		local sound = jets.Sound
		if isOn and not sound then
			local first = jets.Flames[1]
			local place = if first then first.Nozzle else wearer.Root
			Sounds.Play("JetStarts", { Place = place })
			jets.Sound = Sounds.Loop("JetBurns", { Place = place, Volume = 0, Fade = 0.05 })
		elseif sound then
			if isOn then
				sound.Set({ Volume = burn, Speed = 0.85 + 0.25 * burn }, 0.1)
			else
				sound.Stop(0.25)
				jets.Sound = nil
			end
		end
	end

	Wearers(scope, "KeystoneJetpack", function(own, wearer): Jets
		local flames: { Flame } = {}
		local first: BasePart? = nil
		for _, part in wearer.Model:GetChildren() do
			if not part:IsA("BasePart") or part.Name ~= Disguise.Get("KeystoneNozzle") then
				continue
			end
			first = first or part
			-- A cylinder lies along its X axis, which points up here.
			local mouth: Attachment = New(own, "Attachment", {
				CFrame = CFrame.fromMatrix(
					Vector3.new(-part.Size.X / 2, 0, 0),
					Vector3.zAxis,
					-Vector3.xAxis
				),
				Parent = part,
			})
			table.insert(flames, {
				Nozzle = part,
				Clear = -1,
				Around = Make.Ribbon(own, root, {
					Color = Look.FLAME,
					Width = WIDE,
					Brightness = 2.4,
					Clear = 1,
					IsSoft = true,
				}),
				Core = Make.Ribbon(own, root, {
					Color = Look.CORE,
					Width = THIN,
					Brightness = 3.4,
					Clear = 1,
					IsSoft = true,
				}),
				Fire = New(own, "ParticleEmitter", {
					Texture = Lightning.SPOT,
					Color = Look.FIRE,
					Transparency = NumberSequence.new(0.35, 1),
					Size = NumberSequence.new(0.75, 0.2),
					Lifetime = NumberRange.new(0.12, 0.24),
					Speed = NumberRange.new(16, 26),
					SpreadAngle = Vector2.new(5, 5),
					Rate = if tier == "low" then 16 else 34,
					LightEmission = 1,
					LightInfluence = 0,
					Brightness = 2,
					LockedToPart = true,
					Enabled = false,
					Parent = mouth,
				}) :: ParticleEmitter,
			})
		end
		-- The smoke of both comes together below them.
		local from = first or wearer.Root
		local middle = Vector3.zero
		for _, flame in flames do
			middle += flame.Nozzle.Position / #flames
		end
		local at = if #flames > 0
			then from.CFrame:PointToObjectSpace(middle - wearer.Root.CFrame.UpVector * 1.6)
			else Vector3.zero
		local tail: Attachment = New(own, "Attachment", {
			CFrame = CFrame.fromMatrix(at, Vector3.zAxis, -Vector3.xAxis),
			Parent = from,
		})
		local dustAt = Make.Base(own, "KeystoneJetDust", root)
		return {
			Flames = flames,
			Smoke = Band(own, from, {
				At = at,
				Side = from.CFrame:VectorToObjectSpace(wearer.Root.CFrame.RightVector),
				Half = 0.8,
				Grow = 2.6,
				Color = Look.SMOKE,
				Clear = 0.12,
				Lifetime = 1.5,
				IsPlain = tier == "low",
			}),
			Puffs = New(
				own,
				"ParticleEmitter",
				{ Rate = PUFFS[tier], Enabled = false, Parent = tail },
				nil,
				Look.PUFFS
			),
			Light = New(own, "PointLight", {
				Color = Look.FIRE_LIGHT,
				Range = 14,
				Brightness = 0,
				Parent = tail,
			}) :: PointLight,
			DustAt = dustAt,
			Dust = New(own, "ParticleEmitter", {
				Color = Look.DUST,
				Rate = if tier == "low" then 10 else 24,
				Enabled = false,
				Parent = dustAt,
			}, nil, Look.BLOWN),
			Burn = 0,
			Phase = math.random() * 10,
			Sound = nil,
			Goal = 0,
			Up = wearer.Velocity.Y,
			Since = 0,
		}
	end, function(jets: Jets, wearer, dt)
		jets.Since += dt
		if jets.Since > LOOKS then
			look(jets, wearer)
		end
		local goal = if wearer.IsHidden then 0 elseif wearer.Player == player then Own.Burn or 0 else jets.Goal
		jets.Burn += (goal - jets.Burn) * math.min((if goal > jets.Burn then GROWS else SHRINKS) * dt, 1)
		jets.Phase += dt
		draw(jets, wearer, if jets.Burn < OFF then 0 else jets.Burn)
	end, function(jets: Jets)
		if jets.Sound then
			jets.Sound.Stop(0.25)
		end
	end)
	return function()
		scope:Destroy()
	end
end
