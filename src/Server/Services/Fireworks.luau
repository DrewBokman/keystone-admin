--!strict
--[[
	When and where fireworks burst. Client/Effects/Fireworks.luau draws them on every device.

	All shows share the same moments, however many there are. Each burst gets brighter and darker, and
	three of these changes in a second are the most that is safe for people with photosensitive epilepsy.
	The shells of one moment go to a device together, so more shows don't send more messages.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Network = require(Server.Network)

--- Seconds between two moments, and shells of one show, one in each.
local BEAT = 0.9
local SHELLS = 4
--- Seconds from the ground up. The client gets a shell this long before it bursts, so a slow connection
--- doesn't change the time between two bursts.
local RISE = 1.1
--- Seconds after its last shell has been sent in which a show is still in the sky.
local REST = 4
--- Studs above the player and to the sides.
local LOWEST, HIGHEST = 30, 42
local ASIDE = 14

--- One rocket, as the client gets it.
export type Shell = {
	From: Vector3,
	To: Vector3,
	--- What the client picks the colours by.
	Color: number,
}

type Show = {
	Player: Player,
	--- Where the player was last seen.
	Position: Vector3,
	Left: number,
	Color: number,
	OnEnd: () -> (),
}

local Fireworks = {}

local random = Random.new()
local shows: { Show } = {}
local isRunning = false

local function newShell(show: Show): Shell
	local parts = Characters.Get(show.Player)
	-- Someone who has turned invisible meanwhile isn't followed.
	if parts and not Effects.Has(show.Player, "Invisible") then
		show.Position = parts.Root.Position
	end
	show.Color += 1
	local aside = random:NextUnitVector() * Vector3.new(ASIDE, 0, ASIDE)
	return {
		From = show.Position + aside * 0.3,
		To = show.Position + aside + Vector3.yAxis * random:NextNumber(LOWEST, HIGHEST),
		Color = show.Color,
	}
end

--- Sends the shells of one moment and forgets shows that have sent all of theirs.
local function fire()
	local shells: { Shell } = {}
	for index = #shows, 1, -1 do
		local show = shows[index]
		table.insert(shells, newShell(show))
		show.Left -= 1
		if show.Left == 0 then
			table.remove(shows, index)
			task.delay(REST, show.OnEnd)
		end
	end
	local volley = { At = Workspace:GetServerTimeNow() + RISE, Rise = RISE, Shells = shells }
	for _, player in Players:GetPlayers() do
		Network.Push(player, "effect", { Name = "Fireworks", Enabled = true, Params = volley })
	end
end

--- Starts a show above a player. Calls onEnd when nothing is left of it.
function Fireworks.Launch(player: Player, parts: Characters.Parts, onEnd: () -> ())
	table.insert(shows, {
		Player = player,
		Position = parts.Root.Position,
		Left = SHELLS,
		Color = random:NextInteger(1, 100),
		OnEnd = onEnd,
	})
	if isRunning then
		return
	end
	isRunning = true
	-- Deferred, so that shows started together burst together.
	task.defer(function()
		-- One moment after the last show has ended too, in case the next one starts right then.
		repeat
			local wasBusy = #shows > 0
			if wasBusy then
				fire()
			end
			task.wait(BEAT)
		until not wasBusy
		isRunning = false
	end)
end

return Fireworks
