--!strict
--- Dark marks on the ground where bolts struck. They only lie on top of it, on this device, and fade after a while.

local TweenService = game:GetService("TweenService")

local Client = script.Parent.Parent.Parent
local Look = require(Client.Effects.Lightning.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

--- Adds a mark, turned around the way that the ground faces. The oldest gives way when there are too many.
export type Add = (position: Vector3, normal: Vector3, turn: number) -> ()

--- Studs across, and above the ground, so that the two don't flicker.
local SIZE, LIFT = 14, 0.04
--- Seconds that one stays as it is, and in which it fades then.
local STAYS, FADES = 4, 5
--- Marks at the same time.
local MOST = 12

--- Marks belong to the scope and are inside of the parent.
return function(scope: Scope.Scope, parent: Instance): Add
	local marks: { Scope.Scope } = {}

	return function(position, normal, turn)
		if #marks >= MOST then
			(table.remove(marks, 1) :: Scope.Scope):Destroy()
		end
		local side = normal:Cross(if math.abs(normal.X) > 0.9 then Vector3.zAxis else Vector3.xAxis).Unit
		local own = scope:Child()
		table.insert(marks, own)
		-- What is on a part can be seen even if the part can't.
		local place: Part = New(own, "Part", {
			Name = "Mark",
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Transparency = 1,
			Size = Vector3.new(SIZE, 0.05, SIZE),
			CFrame = CFrame.fromMatrix(position + normal * LIFT, side, normal) * CFrame.Angles(0, turn, 0),
			Parent = parent,
		})
		local decal: Decal = New(own, "Decal", {
			Face = Enum.NormalId.Top,
			Texture = Look.BLOT,
			Color3 = Look.SCORCH,
			Transparency = Look.SCORCH_CLEAR,
			Parent = place,
		})
		own:Delay(STAYS, function()
			TweenService:Create(decal, TweenInfo.new(FADES, Enum.EasingStyle.Linear), { Transparency = 1 })
				:Play()
		end)
		own:Delay(STAYS + FADES, function()
			own:Destroy()
			local index = table.find(marks, own)
			if index then
				table.remove(marks, index)
			end
		end)
	end
end
