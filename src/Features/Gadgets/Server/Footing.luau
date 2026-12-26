--!strict
--[[
	Remembers where people last stood firmly who can get into the air with something of Keystone, so that they are left safe when
	that ends up there.

		Footing.Watch(player, "Jetpack")
		Footing.LetDown(player)             -- comes down unharmed, or is put back where there is nothing below
		Footing.Forget(player, "Jetpack")
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Characters = require("@Server/Characters")
local Landing = require("@Server/Services/Landing")
local Readings = require("@Server/Services/Readings")
local Travel = require("@Server/Services/Travel")

--- Seconds between looks, and studs over the ground that count as standing on it.
local LOOKS, STANDS = 0.3, 2
--- Studs over the ground from which on somebody is let down, and how far below them it can be to count at all.
local HIGH, DEEPEST = 5, 2000

type Watched = { Uses: { [string]: boolean }, Last: CFrame? }

local Footing = {}

local watched: { [Player]: Watched } = {}
local looking: thread? = nil

local function look(player: Player, watch: Watched)
	local parts = Characters.Get(player)
	if not parts or parts.Humanoid.SeatPart then
		return
	end
	local hit = Workspace:Raycast(parts.Root.Position, Vector3.new(0, -DEEPEST, 0), Readings.SolidParams())
	if not hit then
		return
	end
	local height = parts.Root.Position.Y - hit.Position.Y - Readings.StandingHeight(parts)
	-- What moves may be somewhere else by then.
	local isFirm = hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Anchored
	if height < STANDS and isFirm and hit.Normal.Y > 0.7 then
		watch.Last = Travel.Level(parts.Root.CFrame - Vector3.new(0, math.max(height, 0), 0))
	end
end

--- Keeps an eye on somebody for as long as something needs it.
function Footing.Watch(player: Player, use: string)
	local watch: Watched = watched[player] or { Uses = {}, Last = nil }
	watched[player] = watch
	watch.Uses[use] = true
	look(player, watch)
	looking = looking
		or task.spawn(function()
			while next(watched) do
				task.wait(LOOKS)
				for one, theirs in watched do
					look(one, theirs)
				end
			end
			looking = nil
		end)
end

function Footing.Forget(player: Player, use: string)
	local watch = watched[player]
	if watch then
		watch.Uses[use] = nil
		if not next(watch.Uses) then
			watched[player] = nil
		end
	end
end

--- Where somebody last stood, or nil when that isn't known.
function Footing.Last(player: Player): CFrame?
	local watch = watched[player]
	return if watch then watch.Last else nil
end

--- Lets somebody come down unharmed who is high up in the air. Whoever has nothing below them is put back to where they last
--- stood.
function Footing.LetDown(player: Player)
	local parts = if player.Parent == Players then Characters.Get(player) else nil
	if not parts then
		return
	end
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	if height and height < HIGH then
		return
	end
	local start = Footing.Last(player) or parts.Root.CFrame
	Landing.Watch(player, parts.Character, start, Landing.Shield(parts))
end

Players.PlayerRemoving:Connect(function(player)
	watched[player] = nil
end)

return Footing
