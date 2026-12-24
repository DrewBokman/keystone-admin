--!strict
--- What flies off and rises where a bolt strikes: sparks and steam. It goes on after the flash until it is gone by itself.

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Tiers = require(script.Parent.Tiers)

export type Impact = {
	--- Where all of it is, on something of its own, since what the bolt is on is used again before the steam has gone.
	Place: Part,
	--- Sends it off.
	Emit: () -> (),
}

--- Seconds that steam and sparks can be there after they were made.
local LASTING = 5

return function(
	remains: Scope.Scope,
	parent: Instance,
	position: Vector3,
	normal: Vector3,
	tier: Tiers.Tier
): Impact
	local lasting = remains:Child()
	lasting:Delay(LASTING, function()
		lasting:Destroy()
	end)
	local place: Part = New(lasting, "Part", {
		Name = "Struck",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		Position = position,
		Parent = parent,
	})
	local up = if math.abs(normal.X) > 0.9 then Vector3.zAxis else Vector3.xAxis
	local at: Attachment = New(lasting, "Attachment", {
		-- Emitters send particles along its Y axis.
		CFrame = CFrame.fromMatrix(normal * 0.3, up:Cross(normal).Unit, normal),
		Parent = place,
	})
	local sparks: ParticleEmitter =
		New(lasting, "ParticleEmitter", { Rate = 0, Parent = at }, nil, Look.SPARKS)
	local steam: ParticleEmitter = New(lasting, "ParticleEmitter", { Rate = 0, Parent = at }, nil, Look.STEAM)
	return {
		Place = place,
		Emit = function()
			sparks:Emit(tier.Sparks)
			steam:Emit(tier.Steam)
		end,
	}
end
