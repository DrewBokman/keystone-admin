--!strict
--[[
	Keeps the particles within the screens that a tier may cover. Every ring of them says how many it wants, how large
	they are and where, and all get the same share of that: everything from afar, and less the closer the camera is.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Stage = require(script.Parent.Stage)

--- What else can fill the screen with particles, and what is left for the tornado meanwhile.
local OTHERS = {
	Disguise.Get("KeystoneNuke"),
	Disguise.Get("KeystoneWeather"),
	Disguise.Get("KeystoneMeteors"),
	Disguise.Get("KeystoneVolcano"),
	Disguise.Get("KeystoneEarthquake"),
	Disguise.Get("KeystoneBlackhole"),
	Disguise.Get("KeystoneFlood"),
	Disguise.Get("KeystoneTsunami"),
	Disguise.Get("KeystoneAvalanche"),
	Disguise.Get("KeystoneBoss"),
	Disguise.Get("KeystoneSandstorm"),
}
local BESIDE = 0.6
--- What is left on a device that is too slow.
local STRAINED = 0.55

local Budget = {}

--- Screens that so many squares of a size cover, when they are spread over a ring around a place.
local function fill(camera: Camera, count: number, size: number, place: Vector3, radius: number): number
	local view = camera.ViewportSize
	local offset = place - camera.CFrame.Position
	local distance = math.sqrt(offset.Magnitude ^ 2 + (0.5 * radius) ^ 2)
	-- How much of the ring is in front of the camera.
	local ahead = if offset.Magnitude > radius
		then math.clamp(0.75 + camera.CFrame.LookVector:Dot(offset) / distance, 0.05, 1)
		else 0.6
	local tall = size / math.max(2 * distance * math.tan(math.rad(camera.FieldOfView) / 2), 1)
	-- Those on the near side count for more than those behind.
	local near = 1 + 0.95 * math.min(radius / math.max(offset.Magnitude, 1), 1)
	return count * ahead * near * math.min(tall * tall * view.Y / math.max(view.X, 1), 1)
end

--- Asks for particles. What it gets is stage.Share, from the next frame on.
function Budget.want(
	stage: Stage.Stage,
	camera: Camera,
	count: number,
	size: number,
	place: Vector3,
	radius: number
)
	stage.Wanted += fill(camera, count, size, place, radius)
end

--- Looks whether another large show is there as well. Not needed in every frame.
function Budget.lookAround(stage: Stage.Stage)
	stage.IsAlone = true
	for _, name in OTHERS do
		stage.IsAlone = stage.IsAlone and Workspace:FindFirstChild(name) == nil
	end
end

--- Shares out what everything asked for in the last frame.
function Budget.share(stage: Stage.Stage)
	local most = stage.Tier.Fill
		* (if stage.Strained then STRAINED else 1)
		* (if stage.IsAlone then 1 else BESIDE)
	stage.Share = if stage.Wanted > most then most / stage.Wanted else 1
	stage.Wanted = 0
end

return Budget
