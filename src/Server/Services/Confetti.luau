--!strict
--- Showers of confetti over people, for the command and for whoever wins a game.

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Sounds = require(script.Parent.Sounds)

--- A particle texture that is part of Roblox.
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local COLORS = {
	Color3.fromRGB(235, 95, 95),
	Color3.fromRGB(245, 200, 80),
	Color3.fromRGB(100, 200, 120),
	Color3.fromRGB(90, 160, 240),
	Color3.fromRGB(190, 120, 230),
}
--- Seconds for which a shower gives off particles, and until the last one is gone.
local SECONDS, LIFETIME = 0.2, 3
--- Showers that can fall at once.
local MOST = 20

local Confetti = {}

local falling = 0

--- How many more can fall right now.
function Confetti.Room(): number
	return MOST - falling
end

--- Throws some over a character, and cleans up after itself. Does nothing when too many fall already.
function Confetti.Throw(parts: Characters.Parts)
	if falling >= MOST then
		return
	end
	falling += 1
	local above = Vector3.new(0, 2.5 * parts.Character:GetScale(), 0)
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneBurst")
	attachment.CFrame = CFrame.new(parts.Root.Position + above)
	local emitters: { ParticleEmitter } = {}
	for _, color in COLORS do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = SPARK
		emitter.Color = ColorSequence.new(color)
		emitter.Rate = 60
		emitter.Lifetime = NumberRange.new(1.8, 2.5)
		emitter.Speed = NumberRange.new(12, 20)
		emitter.SpreadAngle = Vector2.new(40, 40)
		emitter.Acceleration = Vector3.new(0, -14, 0)
		emitter.Drag = 2
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-180, 180)
		emitter.Size = NumberSequence.new(0.35)
		emitter.Transparency = NumberSequence.new(0, 1)
		emitter.Parent = attachment
		table.insert(emitters, emitter)
	end
	attachment.Parent = Workspace.Terrain
	Sounds.At("Confetti", parts.Root.Position)
	-- Switching them off reaches every client, while Emit is lost on those that don't have the
	-- new emitter yet.
	task.delay(SECONDS, function()
		for _, emitter in emitters do
			emitter.Enabled = false
		end
	end)
	task.delay(LIFETIME, function()
		falling -= 1
		attachment:Destroy()
	end)
end

return Confetti
