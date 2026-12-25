--!strict
--[[
	Before the mountain comes, the ground breaks open: jagged cracks run outwards from the middle, first dark and then with
	light in them. The mountain grows over them.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
--- Seconds in which they open, and pieces of each.
local FROM, TO, PIECES = 1.5, 7, 6
--- Studs over the ground, so that nothing flickers.
local LIFT = 0.04

type Piece = { Dark: BasePart, Hot: BasePart, From: number, Wide: number, IsOpen: boolean }

return function(scope: Scope.Scope, stage: Stage.Stage): (t: number, camera: Camera) -> ()
	local kind = stage.Kind
	local random = Random.new(stage.Seed + 47)
	local own: Scope.Scope? = scope:Child()
	local pieces: { Piece } = {}
	local count = if stage.Tier.Name == "low" then 5 else 8

	local function ground(offset: Vector3): Vector3
		local hit = Workspace:Raycast(stage.Origin + offset + Vector3.new(0, 8, 0), Vector3.new(0, -16, 0))
		return if hit then hit.Position else stage.Origin + offset
	end
	for crack = 1, count do
		local heading = (crack + random:NextNumber(-0.35, 0.35)) / count * 2 * math.pi
		local reach = kind.Radius * random:NextNumber(0.4, 0.72)
		local before = Vector3.zero
		for index = 1, PIECES do
			heading += random:NextNumber(-0.42, 0.42)
			local after = before + Vector3.new(math.cos(heading), 0, math.sin(heading)) * reach / PIECES
			local a, b = ground(before), ground(after)
			local way = b - a
			local wide = kind.Crater * 0.13 * (1 - 0.8 * (index - 1) / PIECES) * random:NextNumber(0.7, 1.2)
			local at = CFrame.lookAlong((a + b) / 2, way)
			local function strip(
				name: string,
				height: number,
				color: Color3,
				material: Enum.Material
			): BasePart
				return Kit.part(own :: any, "Part", {
					Name = name,
					Color = color,
					Material = material,
					Transparency = 1,
					Size = Vector3.new(wide, 0.05, way.Magnitude + 0.4 * wide),
					CFrame = at * CFrame.new(0, height, 0),
					Parent = stage.Base,
				})
			end
			table.insert(pieces, {
				Dark = strip("Crack", LIFT, Look.CRACK, Enum.Material.Basalt),
				Hot = strip("Ember", LIFT + 0.03, Kit.heat(0.2), Enum.Material.Neon),
				From = FROM + (TO - FROM) * (index - 1 + random:NextNumber(0, 0.5)) / PIECES,
				Wide = wide,
				IsOpen = false,
			})
			before = after
		end
	end

	return function(t)
		if not own then
			return
		end
		-- By then the mountain is over all of them.
		if t > Timeline.GROWN or stage.Left < 1 then
			own:Destroy()
			own = nil
			return
		end
		local hot = smooth(3.5, 8, t) * (0.8 + 0.4 * math.noise(stage.Seed, 1.9 * t))
		for _, piece in pieces do
			local open = smooth(0, 1.2, t - piece.From)
			if open <= 0 then
				continue
			end
			if open < 1 or not piece.IsOpen then
				piece.IsOpen = open == 1
				piece.Dark.Transparency = 1 - open
				piece.Dark.Size = Vector3.new(piece.Wide * (0.2 + 0.8 * open), 0.05, piece.Dark.Size.Z)
				piece.Hot.Size = Vector3.new(piece.Wide * 0.45 * open + 0.05, 0.05, piece.Hot.Size.Z)
			end
			local bright = math.clamp(hot * open, 0, 1)
			piece.Hot.Transparency = if bright > 0.02 then 0 else 1
			piece.Hot.Color = Kit.heat(0.08 + 0.55 * bright)
		end
	end
end
