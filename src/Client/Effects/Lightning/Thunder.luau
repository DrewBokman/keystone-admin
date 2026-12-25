--!strict
--[[
	Thunder, which arrives later the farther away a flash was. A bolt close by is a sharp crack with a long tail. From
	farther away, and in the clouds, it is a roll, and from afar only a dull rumble. Under a roof all of it is
	quieter and duller, as the rain is.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)

--- Studs that sound comes far per second. In truth it is about 1200, but then nobody would notice on a map.
local SPEED = 340
--- Which sound from how many studs on, the nearest first, and how loud and how dull it is there and where the next one
--- begins. The first is only for what strikes the ground.
local KINDS = {
	{ From = 0, Name = "ThunderCrack", Loud = 1, Quiet = 0.7, Clear = 0, Dull = 0.25 },
	{ From = 380, Name = "ThunderRoll", Loud = 0.7, Quiet = 0.5, Clear = 0.15, Dull = 0.5 },
	{ From = 950, Name = "Thunder", Loud = 0.75, Quiet = 0.35, Clear = 0.1, Dull = 0.55 },
}
--- Where a sound with a direction is, in studs from the camera. It doesn't get quieter until much farther away, so only
--- the direction counts and not where somebody walks meanwhile.
local ASIDE, NEAR, FAR = 60, 200, 4000
--- From here on nothing is heard.
local SILENT = 2300
--- What is left under a roof, as for the rain.
local INDOORS_VOLUME, INDOORS_MUFFLE = 0.45, 0.7
--- Studs up to which the thunder of a bolt shakes the ground as strongly as it can, and from which on not at all.
local CLOSE, SHAKES = 25, 450
--- Seconds in which it fades when the storm is over.
local FADE = 1
--- Seconds after which a storm forgets a sound: longer than any of them.
local LONGEST = 30

local Thunder = { SPEED = SPEED, SILENT = SILENT }

function Thunder.preload(): () -> ()
	return Sounds.Preload({ "ThunderCrack", "ThunderRoll", "Thunder" })
end

--- Plays it for a flash so many studs away that is seen in so many seconds, or was that long ago if that is less than
--- nothing. Struck is the place where it struck the ground, from where the thunder comes. What stays in the clouds is
--- heard from everywhere. Asks whether there is a roof when it arrives.
function Thunder.play(
	scope: Scope.Scope,
	away: number,
	seconds: number,
	struck: Vector3?,
	isIndoors: () -> boolean
)
	local delay = seconds + away / SPEED
	if away > SILENT or delay < 0 then
		return
	end
	scope:Delay(delay, function()
		local index = if struck then 1 else 2
		while KINDS[index + 1] and away >= KINDS[index + 1].From do
			index += 1
		end
		local kind, following = KINDS[index], KINDS[index + 1]
		local to = if following then following.From else SILENT
		local part = math.max(away - kind.From, 0) / (to - kind.From)
		local isDull = isIndoors()
		local place: Vector3? = nil
		local way: Vector3? = nil
		local camera = Workspace.CurrentCamera
		if struck and camera then
			local ear = camera.CFrame.Position
			local toward = struck - ear
			if toward.Magnitude > 1 and toward.Magnitude < math.huge then
				place, way = ear + toward.Unit * ASIDE, -toward.Unit
			end
			-- What stays in the clouds is only heard.
			Shake.Hit("Thunder", {
				Strength = Shake.Falloff(away, CLOSE, SHAKES),
				Way = way,
				IsHere = true,
				Owner = scope,
			})
		end
		local stop = Sounds.Play(kind.Name, {
			Volume = (kind.Loud + (kind.Quiet - kind.Loud) * part) * if isDull then INDOORS_VOLUME else 1,
			Muffle = math.max(
				kind.Clear + (kind.Dull - kind.Clear) * part,
				if isDull then INDOORS_MUFFLE else 0
			),
			Place = place,
			Near = NEAR,
			Far = FAR,
		})
		local own = scope:Child()
		own:Add(function()
			stop(FADE)
		end)
		own:Delay(LONGEST, function()
			own:Destroy()
		end)
	end)
end

return Thunder
