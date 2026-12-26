--!strict
--[[
	The small bots that the giant of ;boss calls: they look like it, climb out of the ground around the fight and run after people.
	A touch costs health of the fight. They hunt as the zombies of a game do, see Games/Zombies/Hunt, and count as bots: in a server
	that is full of those there are none, and the giant does something else instead.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Bots = require(Server.Services.Bots)
local Characters = require(Server.Characters)
local Copies = require(Server.Services.Copies)
local Hunt = require(Server.Services.Games.Zombies.Hunt)
local Mind = require(Server.Services.Bots.Mind)
local Readings = require(Server.Services.Readings)
local Rise = require(Server.Services.Games.Zombies.Rise)

type Look = typeof(assert(Bots.MakeLook(nil, "", function() end)))

--- Somebody whom they hunt.
export type Target = { Key: any, Parts: Characters.Parts }

export type Minions = {
	--- Lets so many come out of the ground around people, a few at a time.
	Call: (self: Minions, count: number) -> (),
	--- Tells them where everybody is.
	Watch: (self: Minions, targets: { Target }, now: number) -> (),
	--- Whether one of them touches a place right now, and where it stands.
	Touches: (self: Minions, place: Vector3) -> Vector3?,
	Count: (self: Minions) -> number,
	--- Whether any is there or still has to come up.
	IsBusy: (self: Minions) -> boolean,
	--- Whether a copy is one of them.
	Has: (self: Minions, copy: Copies.Copy) -> boolean,
	--- Lets all of them fall apart.
	End: (self: Minions) -> (),
}

--- Seconds that they climb out of the ground, and how fast they run, in studs per second.
local RISES, PACE = 1.8, 11.5
--- Studs from which they notice somebody.
local SENSES = 400
--- Studs between the middles of one and of somebody whom it touches, to the side and up and down.
local REACH, REACH_UP = 3.4, 4.5
--- How many places are looked at in one step, and seconds after which those who found none stay below.
local TRIES, WAITS = 2, 2
--- Health of one, which three shots of a blaster take.
local HEALTH = 30

--- The way of moving that has them climb out of the ground.
local GAIT = "undead"

local Minions = {}
local near: { Mind.Bot } = {}

--- Gets them ready. The look is that of a player as they are now, or of nobody in particular when they aren't here, changed by dress.
--- Yields. Host is whoever began the fight.
function Minions.New(host: Player, model: Player?, dress: (parts: Characters.Parts) -> ()): Minions
	local horde: Hunt.Horde = { Preys = {}, Senses = SENSES, Pace = PACE, Count = 0 } :: any
	local preys: { [any]: Hunt.Prey } = {}
	local isOver = false
	--- How many still have to come up, and until when.
	local waiting, waitsUntil = 0, 0
	local look: Look? = nil
	task.spawn(function()
		local made = Bots.MakeLook(model, GAIT, dress) or Bots.MakeLook(nil, GAIT, dress)
		if made and isOver then
			Bots.ReleaseLook(made)
		else
			look = made
		end
	end)

	local troop: Bots.Troop = {
		Name = "a small giant",
		Doing = "Fighting",
		MakerId = host.UserId,
		Maker = host.DisplayName,
		-- Whoever is in the fight can hit them, whatever their role is.
		Level = 0,
		IsOver = false,
		Count = 0,
		Think = function(bot, now)
			if Hunt.IsLost(horde, bot, bot.Own) then
				Bots.Discharge(bot)
			else
				Hunt.Think(horde, bot, bot.Own, now)
			end
		end,
		Step = function(bot, now, delta)
			return Hunt.Step(horde, bot, bot.Own, now, delta)
		end,
		Hear = function(bot, news)
			Hunt.Hear(bot, bot.Own, news)
		end,
	}
	Bots.Muster(troop)

	local self = {} :: any
	--- Lets some of those come up who still have to.
	local function raise(targets: { Target })
		local people: { Rise.Person } = {}
		for _, target in targets do
			local root = target.Parts.Root
			table.insert(people, { Place = root.Position, Looks = root.CFrame.LookVector })
		end
		for _ = 1, TRIES do
			if waiting <= 0 or not look or Bots.Room() < 1 or not Bots.LendRays() then
				break
			end
			local spot, toward = Rise.Find(people, Vector3.zero, 0)
			if spot and toward then
				local bot = Bots.Enlist(troop, look :: Look, spot, toward, "cheer", RISES)
				if not bot then
					break
				end
				bot.Own = Hunt.NewOwn(os.clock(), RISES)
				local copy: Copies.Copy? = (bot :: any).Copy
				if copy then
					copy.Health, copy.MaxHealth = HEALTH, HEALTH
				end
				waiting -= 1
			end
		end
	end
	function self.Call(_: Minions, count: number)
		waiting, waitsUntil = count, os.clock() + WAITS
	end
	function self.Watch(_: Minions, targets: { Target }, _: number)
		if waiting > 0 and not isOver and os.clock() < waitsUntil then
			raise(targets)
		end
		horde.Count = troop.Count
		local isThere: { [any]: boolean } = {}
		for _, target in targets do
			local place = target.Parts.Root.Position
			local speed = target.Parts.Root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			isThere[target.Key] = true
			if not preys[target.Key] then
				local new: Hunt.Prey = {
					Place = place,
					Feet = place,
					IsHigh = false,
					Moves = Vector3.zero,
					Quick = 1,
					Hunters = 0,
					Mark = place,
					MarkAt = os.clock(),
					WayAt = os.clock(),
					Misses = 0,
					FeelsAt = 0,
					Heap = nil,
					HeapsLeft = 0,
					IsGone = false,
				}
				preys[target.Key] = new
				table.insert(horde.Preys, new)
			end
			local below = Workspace:Raycast(place, Vector3.new(0, -60, 0), Readings.SolidParams())
			local foot = 3 * target.Parts.Character:GetScale()
			local own = preys[target.Key]
			own.Place = place
			own.Feet = if below then below.Position else place - Vector3.new(0, foot, 0)
			own.IsHigh = below == nil or below.Distance > foot + 6.5
			own.Moves = if speed.Magnitude < 60 then speed else Vector3.zero
		end
		for key, prey in preys do
			if not isThere[key] then
				prey.IsGone = true
				preys[key] = nil
				local index = table.find(horde.Preys, prey)
				if index then
					table.remove(horde.Preys, index)
				end
			end
		end
	end
	function self.Touches(_: Minions, place: Vector3): Vector3?
		local now = os.clock()
		for index = 1, if troop.Count > 0 then Bots.Around(troop, place, REACH, near) else 0 do
			local bot = near[index]
			local legs = bot.Legs
			if
				legs
				and bot.Own
				and now >= bot.Own.UpAt
				and math.abs(legs.Place.Y - place.Y) <= REACH_UP
				and Bots.IsUp(bot)
				-- Not through a wall.
				and not Workspace:Raycast(place, legs.Place - place, Readings.SolidParams())
			then
				return legs.Place
			end
		end
		return nil
	end
	function self.Count(_: Minions): number
		return troop.Count
	end
	function self.IsBusy(_: Minions): boolean
		return troop.Count > 0 or (waiting > 0 and os.clock() < waitsUntil)
	end
	function self.Has(_: Minions, copy: Copies.Copy): boolean
		for _, bot in Bots.Of(troop) do
			if (bot :: any).Copy == copy then
				return true
			end
		end
		return false
	end
	function self.End(_: Minions)
		if isOver then
			return
		end
		isOver = true
		for _, prey in horde.Preys do
			prey.IsGone = true
		end
		Bots.Crumble(troop, 30)
		-- They need a moment to fall apart.
		task.delay(Copies.FALLS_APART, function()
			Bots.Disband(troop)
			if look then
				Bots.ReleaseLook(look)
			end
		end)
	end
	return self
end

return Minions
