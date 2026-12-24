--!strict
--[[
	Builds tools out of parts, for those that Keystone hands out itself.

		local model = ToolModel.new({ Name = "Lightning Staff", ToolTip = "...", Grip = CFrame.new() })
		local handle = model.Add("Handle", { Size = ..., Color = ..., Material = ... })   -- always the first
		model.Add(Disguise.Get("KeystoneOrb"), { ... , CFrame = CFrame.new(0, 2, 0) })

	Frames are from the handle, whose -Z points away from whoever holds it and +Y up, for both kinds of bodies. Parts that
	devices move for themselves have a Weld, whose C0 they change, and all others a WeldConstraint.
]]

local ToolModel = {}

export type Look = {
	Size: Vector3,
	--- From the handle.
	CFrame: CFrame?,
	Color: Color3,
	Material: Enum.Material,
	Shape: Enum.PartType?,
	Transparency: number?,
	--- Whether devices move it.
	Moves: boolean?,
}
export type Model = {
	Tool: Tool,
	Add: (name: string, look: Look) -> Part,
}

function ToolModel.new(options: { Name: string, ToolTip: string, Grip: CFrame }): Model
	local tool = Instance.new("Tool")
	-- These are for people: the backpack shows them.
	tool.Name = options.Name
	tool.ToolTip = options.ToolTip
	tool.CanBeDropped = false
	tool.Grip = options.Grip
	-- Nobody can copy it.
	tool.Archivable = false

	local handle: Part? = nil
	return {
		Tool = tool,
		Add = function(name, look)
			local part = Instance.new("Part")
			part.Name = name
			if look.Shape then
				part.Shape = look.Shape
			end
			local at = look.CFrame or CFrame.identity
			part.Size = look.Size
			part.CFrame = at
			part.Color = look.Color
			part.Material = look.Material
			part.Transparency = look.Transparency or 0
			part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
			part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
			if handle and look.Moves then
				local weld = Instance.new("Weld")
				weld.Part0, weld.Part1 = handle, part
				weld.C0 = at
				weld.Parent = part
			elseif handle then
				local weld = Instance.new("WeldConstraint")
				weld.Part0, weld.Part1 = handle, part
				weld.Parent = part
			else
				-- Roblox puts the part with the name Handle into the hand.
				handle = part
			end
			part.Parent = tool
			return part
		end,
	}
end

return ToolModel
