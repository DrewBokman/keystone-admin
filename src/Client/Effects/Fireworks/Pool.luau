--!strict
--[[
	Stars with a tail: small unseen parts with a Trail, which are used again and again. The engine draws the tails,
	so a star costs a script no more than its next position, and all of them are moved with one call.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

export type Star = {
	Part: BasePart,
	Trail: Trail,
	--- What it is dressed up as.
	Style: Look.Style?,
}

--- Half the width of the widest tail in studs. Others are a part of that.
local HALF = 3
--- Stars that are made in a frame until there are as many as the device may have. No frame makes more than that,
--- also when someone joins in the middle of a finale.
local MADE_PER_FRAME = 5
--- Studs between two points of a tail. Closer ones can't be told apart from where people stand.
local BETWEEN = 1.4

local Pool = {}
Pool.__index = Pool

Pool.WIDEST = 2 * HALF

function Pool.new(scope: Scope.Scope, stage: Stage.Stage)
	return setmetatable({
		Scope = scope,
		Stage = stage,
		Made = 0,
		--- How many more this frame may make.
		Left = MADE_PER_FRAME,
		Free = {} :: { Star },
		--- What is moved in this frame.
		Parts = {} :: { BasePart },
		Frames = {} :: { CFrame },
		Count = 0,
	}, Pool)
end

local function make(self: any): Star
	self.Made += 1
	self.Left -= 1
	local scope: Scope.Scope = self.Scope
	local part: Part = New(scope, "Part", {
		Name = "Star",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one * 0.2,
		CFrame = self.Stage.Frame,
	})
	local trail: Trail = New(scope, "Trail", {
		Enabled = false,
		FaceCamera = true,
		LightInfluence = 0,
		MinLength = BETWEEN,
		-- The sparks of a tail stay where they are, while the star flies on.
		TextureMode = Enum.TextureMode.Static,
		Attachment0 = New(scope, "Attachment", { Position = Vector3.new(-HALF, 0, 0), Parent = part }),
		Attachment1 = New(scope, "Attachment", { Position = Vector3.new(HALF, 0, 0), Parent = part }),
		Parent = part,
	})
	part.Parent = self.Stage.Base
	return { Part = part, Trail = trail, Style = nil }
end

--- Makes a few more ahead of time, up to what the device may have.
function Pool.Prepare(self: any)
	while self.Left > 0 and self.Made < self.Stage.Tier.Stars do
		table.insert(self.Free, make(self))
	end
end

--- A star that isn't in use, or none while there aren't enough yet.
function Pool.Take(self: any): Star?
	local star = table.remove(self.Free)
	if star then
		return star
	end
	return if self.Left > 0 and self.Made < self.Stage.Tier.Stars then make(self) else nil
end

--- Gives one back whose tail is gone.
function Pool.Return(self: any, star: Star)
	star.Trail.Enabled = false
	star.Trail:Clear()
	table.insert(self.Free, star)
end

--- Dresses up a star. Width is in studs. Vary makes the sparks of its tail hang closer together or farther apart than
--- usual, so that no two tails look the same.
function Pool.Dress(star: Star, style: Look.Style, width: number, vary: number)
	local trail = star.Trail
	trail.WidthScale = Look.width(width / Pool.WIDEST, style.Profile)
	trail.TextureLength = style.Length * width * vary
	if star.Style == style then
		return
	end
	star.Style = style
	trail.Texture = style.Texture
	trail.Color = style.Color
	trail.Transparency = style.Transparency
	trail.Brightness = style.Brightness
	trail.LightEmission = style.LightEmission
end

--- Moves a star at the end of this frame.
function Pool.Move(self: any, star: Star, position: Vector3)
	local count = self.Count + 1
	self.Count = count
	self.Parts[count] = star.Part
	self.Frames[count] = CFrame.new(position)
end

function Pool.Flush(self: any)
	local parts, frames, count = self.Parts, self.Frames, self.Count
	for index = #parts, count + 1, -1 do
		parts[index] = nil
		frames[index] = nil
	end
	if count > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	self.Count = 0
	self.Left = MADE_PER_FRAME
end

return Pool
