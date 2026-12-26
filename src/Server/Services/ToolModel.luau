--!strict
--[[
	Builds tools out of parts, for those that Keystone hands out itself.

		local model = ToolModel.new({ Name = "Lightning Staff", ToolTip = "...", Grip = CFrame.new() })
		local handle = model.Add("Handle", { Size = ..., Color = ..., Material = ... })   -- always the first
		model.Add(Disguise.Get("KeystoneOrb"), { ... , CFrame = CFrame.new(0, 2, 0) })

	Worn builds something in the same way that is fixed to a body instead.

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
export type Maker = {
	Tool: Tool,
	Add: (name: string, look: Look) -> Part,
}

--- A part of a look, that nobody can touch.
local function createPart(name: string, look: Look, at: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	if look.Shape then
		part.Shape = look.Shape
	end
	part.Size = look.Size
	part.CFrame = at
	part.Color = look.Color
	part.Material = look.Material
	part.Transparency = look.Transparency or 0
	part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
	return part
end

--- Fixes a part to another one that it is at a frame from.
local function fix(part: Part, base: BasePart, look: Look)
	if look.Moves then
		local weld = Instance.new("Weld")
		weld.Part0, weld.Part1 = base, part
		weld.C0 = look.CFrame or CFrame.identity
		weld.Parent = part
	else
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = base, part
		weld.Parent = part
	end
end

function ToolModel.new(options: { Name: string, ToolTip: string, Grip: CFrame }): Maker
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
			local part = createPart(name, look, look.CFrame or CFrame.identity)
			if handle then
				fix(part, handle, look)
			else
				-- Roblox puts the part with the name Handle into the hand.
				handle = part
			end
			part.Parent = tool
			return part
		end,
	}
end

--- A tool with nothing in the hand, for what somebody wears or stands on while they have it out. Devices know it by a mark.
function ToolModel.Bare(options: { Name: string, ToolTip: string, Mark: string }): Tool
	local tool = Instance.new("Tool")
	tool.Name = options.Name
	tool.ToolTip = options.ToolTip
	tool.CanBeDropped = false
	tool.RequiresHandle = false
	tool.Archivable = false
	local mark = Instance.new("Configuration")
	mark.Name = options.Mark
	mark.Parent = tool
	return tool
end

--- What somebody wears: the first part is fixed to one of their body by a Weld that devices may move, and all others to that
--- first one. Frames of the others are from it. Parent it to the character when it is complete.
function ToolModel.Worn(name: string, body: BasePart): (Model, (name: string, look: Look) -> Part)
	local model = Instance.new("Model")
	model.Name = name
	model.Archivable = false
	local first: Part? = nil
	return model,
		function(partName, look)
			local at = look.CFrame or CFrame.identity
			local base: BasePart = first or body
			local part = createPart(partName, look, base.CFrame * at)
			if first then
				fix(part, first, look)
			else
				first = part
				local moving = table.clone(look)
				moving.Moves = true
				fix(part, body, moving)
				model.PrimaryPart = part
			end
			part.Parent = model
			return part
		end
end

return ToolModel
