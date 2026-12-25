--!strict
--[[
	Photo mode: who may use it, and what happens to their character meanwhile.

	The moment only stands still on the device of whoever takes the picture. Here and for everybody else the game goes on,
	so their character stands around. Staff are held and protected. Players are only with the setting Photo.Safe, and then
	not while they fight or fall, or photo mode would be a way out of losing. Without it they are told that they aren't
	safe, and are back at once when somebody hits them.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Cameras = require(script.Parent.Cameras)
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Games = require(script.Parent.Games)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Refuge = require(script.Parent.Refuge)
local Settings = require(Server.Settings)

local Photos = {}

--- The permission of staff for it. Everybody else needs the setting, and gets less.
Photos.STAFF = "camera.photo"

local EFFECT = "Photo"
--- Seconds since somebody was hurt until they can be safe in here, and from one time to the next.
local CALM, PAUSE = 10, 15
--- Seconds that a player can be safe in here at most.
local LONGEST = 180

--- When somebody was last hurt, and when they last left photo mode after being safe in it.
local hurtAt: { [Player]: number } = {}
local endedAt: { [Player]: number } = {}
--- Has a table for each time, so that the end of an earlier one doesn't end the next.
local open: { [Player]: { IsSafe: boolean, IsStaff: boolean } } = {}
--- While players can be safe: who comes and gets a new character, and the health of each.
local watching: { RBXScriptConnection } = {}
local healths: { [Player]: RBXScriptConnection } = {}

local function isStaff(player: Player): boolean
	return Permissions.Has(player, Photos.STAFF)
end

--- Closes it. Returns whether it was open.
function Photos.Close(player: Player): boolean
	local entry = open[player]
	open[player] = nil
	if entry and entry.IsSafe and not isStaff(player) then
		endedAt[player] = os.clock()
	end
	if entry and entry.IsSafe then
		Refuge.Stop(player)
	end
	return Effects.Stop(player, EFFECT)
end

--- Closes it and tells them why.
local function throwOut(player: Player, why: string)
	if Photos.Close(player) then
		Network.Toast(player, why, "info")
	end
end

--- Opens it for somebody who may. Returns why not, or nil. IsSafe says whether their character is.
function Photos.Open(player: Player): (string?, boolean)
	local parts = Characters.Get(player)
	if not parts then
		return "You need a living character to take photos. Try again in a moment.", false
	end
	local staff = isStaff(player)
	local isSafe = staff or Settings.Photo.Safe
	if not staff then
		if Games.IsPlaying(player) then
			return "You can't take photos while you play. Finish the game first.", false
		end
		local now = os.clock()
		if isSafe then
			local calm = CALM - (now - (hurtAt[player] or -math.huge))
			local pause = PAUSE - (now - (endedAt[player] or -math.huge))
			if calm > 0 then
				return `You were just hurt. Try again in {math.ceil(calm)} s.`, false
			elseif pause > 0 then
				return `You can take photos again in {math.ceil(pause)} s.`, false
			elseif parts.Humanoid.FloorMaterial == Enum.Material.Air and not parts.Humanoid.SeatPart then
				return "Stand on something first, then try again.", false
			end
		end
	end

	Cameras.Take(player, EFFECT)
	Photos.Close(player)
	local entry = { IsSafe = isSafe, IsStaff = staff }
	open[player] = entry
	local first = parts.Character
	if isSafe then
		Refuge.Start(player)
	end
	Effects.StartOnBoth(player, EFFECT, function(current: Characters.Parts)
		if current.Character ~= first then
			-- The moment that was in the picture is gone.
			task.defer(throwOut, player, "Photo mode is over, because you have a new character.")
			return nil
		end
		local humanoid = current.Humanoid
		local health = humanoid.Health
		local changed = humanoid.HealthChanged:Connect(function(now)
			if now <= 0 then
				throwOut(player, "Photo mode is over, because you were defeated.")
			elseif now < health - 0.5 and not isSafe then
				throwOut(player, "Something hit you, so photo mode is over.")
			end
			health = now
		end)
		return function()
			changed:Disconnect()
		end
	end, {
		Range = if staff then nil else Settings.Photo.Range,
		IsSafe = isSafe,
	})
	if isSafe and not staff then
		task.delay(LONGEST, function()
			if open[player] == entry then
				throwOut(
					player,
					`Photo mode is over after {LONGEST // 60} minutes. You can open it again soon.`
				)
			end
		end)
	end
	return nil, isSafe
end

Network.Handle("photo", function(player: Player, payload: unknown)
	if type(payload) == "table" and (payload :: any).Do == "close" then
		return { Ok = Photos.Close(player) }
	end
	return Network.REFUSAL
end, function(player: Player)
	return Effects.Has(player, EFFECT)
end)

--- Notes when players are hurt, but only while that matters.
local function watchHealth()
	for _, connection in watching do
		connection:Disconnect()
	end
	table.clear(watching)
	for _, connection in healths do
		connection:Disconnect()
	end
	table.clear(healths)
	if not (Settings.Photo.ForEveryone and Settings.Photo.Safe) then
		return
	end
	local function onCharacter(player: Player, character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") and player.Character == character then
			local health = humanoid.Health
			local before = healths[player]
			if before then
				before:Disconnect()
			end
			healths[player] = humanoid.HealthChanged:Connect(function(now)
				if now < health - 0.5 then
					hurtAt[player] = os.clock()
				end
				health = now
			end)
		end
	end
	local function onPlayer(player: Player)
		table.insert(
			watching,
			player.CharacterAdded:Connect(function(character)
				onCharacter(player, character)
			end)
		)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		end
	end
	table.insert(watching, Players.PlayerAdded:Connect(onPlayer))
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
end

--- Whether somebody may still have it open, by their role and the settings of now.
local function mayUse(player: Player): boolean
	return isStaff(player) or Settings.Photo.ForEveryone
end
local function review()
	for player, entry in table.clone(open) do
		if not mayUse(player) then
			throwOut(player, "Photo mode was turned off.")
		elseif entry.IsStaff and not isStaff(player) then
			-- They are safe for as long as they like and can fly anywhere, which players can't.
			throwOut(player, "Your role changed, so photo mode is over. You can open it again.")
		end
	end
end
Settings.Follow({ "Photo" }, function()
	watchHealth()
	review()
end)
Permissions.RoleChanged:Connect(review)
watchHealth()

Players.PlayerRemoving:Connect(function(player)
	open[player], hurtAt[player], endedAt[player], healths[player] = nil, nil, nil, nil
end)

Cameras.Register(EFFECT, Photos.Close)

return Photos
