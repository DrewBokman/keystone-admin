--!strict
--[[
	Bots that walk around by themselves and look like somebody, for ;bot. There can be more than a thousand.

		local made, problem = Bots.Make(player, { Count = 3, Behavior = "wander", Seconds = nil, Level = 100, MakerId = 1, Maker = "Ann" })
		local gone, kept = Bots.Clear(executor, { [player.UserId] = true })

	A bot is a few numbers here: where it is, what it does and where it looks. Devices get those ten times a second and draw
	the bodies, see Client/Effects/Horde. Whatever hits, holds or throws people works on them as on clones, see Services/Copies,
	and only what a tool holds gets a real body for that long. The parts of this folder:

		Mind    what a bot wants
		Pack    places next to whom they walk with, and Crew what is numbers of that
		Legs    takes a bot along a way, step by step
		Lanes   next to each other around corners, and Joins from where one is onto a way that has just come
		Routes  asks PathfindingService for ways, as many as it answers in time
		Places  where one can walk and stop, and what makes sense
		Rays    counts all rays, so that there is a limit for each frame
		Apart   who is near whom
		Looks   the models that devices draw them with
		Poses   their animations, and the body for holding
		Sender  who gets to know where which of them are

	Other parts of Keystone can lead bots of their own, such as the zombies of a game, see Bots.Muster. Those do what they are told
	to, are in no list of whom bots look like, and don't come back by themselves. Everything else is the same for them.

	Everything is done in ticks of a tenth of a second, whose work is spread over the frames in between: each kind of it may take
	so long in a frame, and may use so many rays, and goes on in the next one, see Bots.Budget. It looks at the clock after every few
	bots, so it can take a little longer than that. With too many of them they think a little later, and those near people look closely
	before the others do.

	The server owns them. They touch and block nobody, use nothing of the experience, and are in no list of players: whoever
	counts players doesn't count them, and a tag says what they are. One that was defeated or fell off the map comes back
	somewhere sensible. They stay when whoever made them leaves, until ;clearbots or for the time that was given.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Apart = require(script.Apart)
local Arguments = require(Server.Arguments)
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Crowd = require(script.Parent.Crowd)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local HordeWire = require(Server.Parent.Shared.HordeWire)
local Legs = require(script.Legs)
local Looks = require(script.Looks)
local Mind = require(script.Mind)
local Pack = require(script.Pack)
local Places = require(script.Places)
local Poses = require(script.Poses)
local Rays = require(script.Rays)
local Readings = require(script.Parent.Readings)
local Routes = require(script.Routes)
local Sender = require(script.Sender)
local Settings = require(Server.Settings)
local States = require(script.Parent.Undo.States)

type Bot = Mind.Bot & {
	--- Its place in the list of all.
	Index: number,
	--- Such as "Bob's bot".
	Name: string,
	--- Whose look it has, and who made it.
	Person: Crowd.Person,
	MakerId: number,
	Maker: string,
	Level: number,
	Look: Looks.Look,
	--- What devices know of it.
	Entry: Sender.Entry,
	Copy: Copies.Copy?,
	--- Takes its body away.
	Remove: (() -> ())?,
	--- The real body that it has while something holds it.
	Body: Characters.Parts?,
	--- Where its middle was a step ago and is now, and when that was. Devices are in between.
	From: Vector3,
	To: Vector3,
	SteppedAt: number,
	Health: number,
	--- When it gets a new body, while it has none, and since when it has been waiting for one.
	ReturnsAt: number,
	GoneSince: number,
	EndsAt: number,
	IsOver: boolean,
	--- Whether something else has it.
	IsTaken: boolean,
	HurtAt: number,
	ThinksAt: number,
	ThoughtAt: number,
	--- When something else than Keystone took its body away lately.
	Losses: { number },
}

--- One of a troop, for whoever leads it.
export type Member = Mind.Bot

export type Options = {
	Count: number,
	Behavior: Mind.Behavior,
	--- How long they stay, or nil for until they are taken away.
	Seconds: number?,
	--- That of whoever makes them, for tools and commands that spare what higher roles made.
	Level: number,
	MakerId: number,
	Maker: string,
}

--- What others get to know about a bot.
export type Report = {
	Name: string,
	UserId: number,
	Maker: string,
	Doing: string,
	Place: Vector3?,
	EndsAt: number,
}

--- Bots that something else thinks for. Everything of it is called in the turn of a bot, and none of it may yield. What it wants to
--- remember about one is in bot.Own.
export type Troop = {
	--- What one of them is called, such as "a zombie", and what it is doing, for a list.
	Name: string,
	Doing: string,
	--- Whoever they are of, for tools and commands that spare what higher roles made.
	MakerId: number,
	Maker: string,
	Level: number,
	--- A few times in a second, more often near people, while it is on its feet.
	Think: (bot: Mind.Bot, now: number) -> (),
	--- In every tick, before its legs move. What it returns is where the middle of its body is, which way that faces and its pose, and
	--- then its legs do nothing. Nil lets them walk.
	Step: ((bot: Mind.Bot, now: number, delta: number) -> (Vector3?, number?, number?))?,
	--- One of them has lost that much health to something, and so much is left, in percent: a tool, an explosion, or whoever called
	--- Bots.Hurt or Bots.Defeat.
	Hurt: ((bot: Mind.Bot, damage: number, left: number) -> ())?,
	--- Whether they don't get better by themselves.
	StaysHurt: boolean?,
	--- "arrived" or "stuck" from its legs, "taken" when a tool or an explosion has it, and "gone" when it is gone for good.
	Hear: (bot: Mind.Bot, news: string) -> (),
	--- Whether somebody has cleared them. Nobody can add any then.
	IsOver: boolean,
	Count: number,
}

--- Bots that are being made.
type Job = { Person: Crowd.Person, MakerId: number, Level: number, Left: number, IsOver: boolean }

--- What bots may use of one frame: seconds for each kind of work, and rays. Each kind also gets the rays that those before it have
--- left, and what is left over in the end is for whoever is in trouble.
export type Budget = {
	Step: number,
	Think: number,
	Ways: number,
	Send: number,
	--- For new ways, for steps and for thoughts.
	WaysRays: number,
	StepRays: number,
	ThinkRays: number,
	--- For those that fly. They get more while nobody walks.
	FlightRays: number,
}

local Bots = {
	--- The most of one player with one command.
	AT_ONCE = 3000,
	--- The argument type for those whom bots look like.
	PEOPLE = "bot",
	Budget = {
		Step = 0.0012,
		Think = 0.0008,
		Ways = 0.0006,
		Send = 0.0006,
		WaysRays = 60,
		StepRays = 200,
		ThinkRays = 90,
		FlightRays = 120,
	} :: Budget,
	--- What the last frame took of it, for tests and measuring: seconds for each kind of work.
	Spent = { Rest = 0, Step = 0, Think = 0, Ways = 0, Send = 0 },
}

--- Seconds of a tick, and the most that somebody moves on at once.
local TICK, LONGEST = 0.1, 0.5
--- The most ticks that are counted at once, and how much more of a frame steps may take when they are late.
local MOST_LEFT_OUT, LATE = 10, 1.5
--- Seconds between two thoughts of a bot, by how many studs away the nearest person is.
local THINKS_NEAR, THINKS, THINKS_ALONE = 0.2, 0.5, 1
local NEAR, FAR = 80, 200
--- Studs from people within which those who walk look closely, at least and at most, see Legs.Within.
local LEAST_WITHIN, MOST_WITHIN = 25, 150
--- Seconds after which devices have a bot where the last tick said.
local BEHIND = 0.115
--- Seconds after which one that was defeated is back, and after which it gives up when there is no place for it.
local RETURNS, RETURNS_MOST, GIVES_UP = 5, 8, 60
--- Bodies that something else may take away within so many seconds before it gives up.
local LOSSES, LOSS_SECONDS = 4, 60
--- Studs and seconds in which a bot keeps away from where it was hurt or defeated.
local HURT_ROOM, HURT_SECONDS, DEAD_SECONDS = 9, 60, 180
--- Seconds after being hurt until it gets better, and how much health it gets back per second then.
local HEALS_AFTER, HEALS = 8, 4
--- Longest wait for an avatar, in seconds.
local TIMEOUT = 10
--- Up to so many at once find their places in front of somebody, and the others all around them, side by side.
local FEW = 15
--- Studs between those, for a scale of 1, how many of them appear in a frame, and how many places are tried for each.
local SPACING, APPEAR, SPREAD_TRIES = 3.5, 40, 5
--- Studs around somebody in which a few of them appear, and how many studs above the middle of their body at most.
local NEXT_TO, HIGHER = 25, 8
--- Rays in a frame for finding places for new ones, on top of what the others may use.
local APPEAR_RAYS = 250
--- Up to so many move in the same frame.
local AT_ONCE = 60
--- Rays that a single thought takes at most, or nearly, and that have to be left for whoever looks for a place to come back to.
local THOUGHT, SEARCH = 60, 150
--- Rays that have to be left for one more thought. With fewer it would know nothing and still count as one.
local ENOUGH = 8
--- The farthest that a tile of the stream can be away, in studs, and seconds until the number of one that is gone is used again.
local EDGE, REUSED = 1e6, 60

local Pose = HordeWire.Pose

local all: { Bot } = {}
local byId: { [number]: Mind.Bot } = {}
local jobs: { Job } = {}
local troops: { Troop } = {}
--- The one whose bots get their places now. The others wait, so that many at once cost a frame no more than one does.
local placing: Job? = nil
--- Bots by whom they look like, for the list of names.
local counts: { [number]: number } = {}
local lastId = 0
--- Numbers in the stream: until when each can't be used.
local wires: { [number]: number } = {}
local lastWire = 0
local stepping: RBXScriptConnection? = nil
local people: { Places.Person } = {}
local lookedAt, learned = 0, 0
local random = Random.new()
--- The present tick, when it began, the next bot to move in it, and whether everybody has got it.
local tick, tickAt, nextToMove, isSent = 0, 0, 1, true
--- The bot to think next.
local nextToThink = 1
--- When the last frame was.
local steppedAt = 0
--- Whether there were too few rays for those who walked in this tick.
local isShort = false
--- Whether somebody who looks for places got no rays in this frame, so that the bots leave some in the next one.
local isWaitedFor = false
--- What went wrong already and was told.
local told: { [string]: boolean } = {}

------------------------------------------------------------------------------------- who is there

--- Everybody who stands in the world and can be seen. Nobody else counts, or a bot would give them away.
local function lookAround(now: number)
	if now - lookedAt < TICK - 0.001 then
		return
	end
	lookedAt = now
	local list: { Places.Person } = {}
	local found: { Characters.Parts } = {}
	for _, player in Players:GetPlayers() do
		local parts = if Effects.Has(player, "Invisible") then nil else Characters.Get(player)
		local head = parts and parts.Character:FindFirstChild("Head")
		if parts and head and head:IsA("BasePart") then
			local place = parts.Root.Position
			table.insert(list, {
				Player = player,
				Eyes = head.Position,
				Place = place,
				Feet = place - Vector3.new(0, Readings.StandingHeight(parts), 0),
				Speed = parts.Root.AssemblyLinearVelocity * Vector3.new(1, 0, 1),
			})
			table.insert(found, parts)
		end
	end
	people = list
	-- What somebody stands on unhurt is no trap. One of them at a time is enough.
	if #list > 0 then
		learned = math.clamp(learned, 1, #list)
		if
			Effects.Has(list[learned].Player, "God") or not Places.Learn(list[learned].Player, found[learned])
		then
			learned = learned % #list + 1
		end
	end
end

--- Studs from a place to the nearest person.
local function awayFrom(place: Vector3): number
	local nearest = math.huge
	for _, person in people do
		nearest = math.min(nearest, (person.Place - place).Magnitude)
	end
	return nearest
end

local near: { number } = {}
--- Whether no bot is nearer to a place on the ground than so many studs.
local function isFree(spot: Vector3, studs: number): boolean
	for index = 1, Apart.Near(Legs.Grid, spot.X, spot.Z, studs, near) do
		if math.abs(Legs.Grid.Y[near[index]] - spot.Y - 3) < 5 then
			return false
		end
	end
	return true
end

------------------------------------------------------------------------------------- bodies

--- Somebody whom a bot belongs next to: whom it follows, or whom it was made from.
local function findHost(bot: Bot): Places.Person?
	for _, person in people do
		if person.Player == bot.Leader or (not bot.Leader and person.Player.UserId == bot.Person.UserId) then
			return person
		end
	end
	return if bot.Behavior == "follow" then nil else people[1]
end

--- A place for one that follows somebody, also where there is little room, such as on a tower.
local function findNextTo(place: Vector3, scale: number, accept: (spot: Vector3) -> boolean): Vector3?
	local spot, tight = Places.Around(place, 5, 16, scale, accept)
	if spot or tight then
		return spot or tight
	end
	local first = random:NextNumber(0, 2 * math.pi)
	for index = 1, 8 do
		local way = Legs.WayOf(first + index * math.pi / 4) * 3.6 * scale
		local ground = Places.Below(place + way + Vector3.new(0, 1, 0), 9 * scale)
		if not Rays.HasAny(1) then
			return nil
		elseif
			ground
			and not Places.IsBad(ground)
			and not Places.IsDeadly(ground.Position)
			and not Places.IsInside(ground.Position + Vector3.new(0, 3 * scale, 0), scale)
			and not Rays.Cast(place, way)
		then
			return ground.Position
		end
	end
	return nil
end

--- A place on the ground where a bot can appear, or nil when there is none anywhere near.
local function findStart(bot: Bot): Vector3?
	local scale = bot.Look.Shown.Scale
	local function accept(spot: Vector3): boolean
		for _, avoided in bot.Avoids do
			if (avoided.Place - spot).Magnitude < avoided.Radius then
				return false
			end
		end
		return isFree(spot, 3)
	end
	if bot.Behavior == "stay" then
		local ground = Places.Below(bot.Home + Vector3.new(0, 2, 0), 20)
		if ground and not Places.IsBad(ground) then
			return ground.Position
		end
	end
	local host = findHost(bot)
	local pack = Pack.Get(bot.Leader)
	if pack and host and math.abs(pack.Leader.Y - host.Feet.Y) < 12 then
		local spot, isOwn = Pack.GoalOf(pack, bot.Id)
		if isOwn and accept(spot) and Places.IsFree(pack.Leader, spot, scale) then
			return spot
		end
	end
	if bot.Behavior == "follow" and host then
		return findNextTo(host.Place, scale, accept)
	end
	-- One whose leader isn't there or can't be seen waits where it began.
	local tight: Vector3? = nil
	local function try(center: Vector3, least: number, most: number): Vector3?
		local spot, other = Places.Around(center, least, most, scale, accept)
		tight = tight or other
		return spot
	end
	return (if host then try(host.Place, 8, 26) else nil)
		or try(bot.Home, 0, 20)
		or (if host then try(host.Place, 3, 60) else nil)
		or tight
end

--- Tells whoever reads the output what went wrong, each thing once: many bots may have the same trouble.
local function tell(what: string, problem: unknown)
	local text = `[Keystone] {what}: {problem}`
	if not told[text] then
		told[text] = true
		warn(text)
	end
end

local lose: (bot: Bot) -> ()

--- A number for the stream that no device can still know.
local function takeWire(now: number): number
	repeat
		lastWire = lastWire % 65535 + 1
	until (wires[lastWire] or 0) < now
	wires[lastWire] = math.huge
	return lastWire
end

--- Says where it is and what it does. Devices only hear of it when that is something else than before.
local function show(
	bot: Bot,
	place: Vector3,
	facing: number,
	pose: number,
	yaw: number,
	pitch: number,
	under: number
)
	local entry = bot.Entry
	local shown = entry.Shown
	local y = place.Y - under
	if
		pose ~= shown.Pose
		or math.abs(place.X - shown.X) > 0.02
		or math.abs(place.Z - shown.Z) > 0.02
		or math.abs(y - shown.Y) > 0.05
		or math.abs(facing - shown.Facing) > 0.02
		or math.abs(yaw - shown.Yaw) > 0.03
		or math.abs(pitch - shown.Pitch) > 0.05
	then
		shown.X, shown.Y, shown.Z, shown.Facing = place.X, y, place.Z, facing
		shown.Yaw, shown.Pitch, shown.Pose = yaw, pitch, pose
		entry.Changed = tick
		Sender.Put(entry)
	end
	bot.From = bot.To
	bot.To = place
end

--- Makes a real body for a tool that holds it, where devices see it now.
local function solidify(bot: Bot, isLoose: boolean): (Characters.Parts?, AnimationTrack?)
	local copy, look = bot.Copy, bot.Look
	if not copy then
		return nil, nil
	end
	local model = look.Body.Character:Clone()
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil, nil
	end
	local parts: Characters.Parts = { Character = model, Humanoid = humanoid, Root = root }
	model.Name = Disguise.Get("KeystoneCopy")
	model:SetAttribute(Disguise.Get("Size"), nil)
	model:SetAttribute(Disguise.Get("Bot"), bot.Entry.Shown.Id)
	model:PivotTo(
		CFrame.new(copy.Place)
			* CFrame.Angles(0, copy.Facing, 0)
			* root.CFrame:ToObjectSpace(model:GetPivot())
	)
	CollectionService:AddTag(model, Disguise.Get("KeystoneBody"))
	-- Devices take their own body away for it as soon as it is there, so it has to come with all of its parts.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.Parent = Workspace
	if bot.Name ~= "" then
		Poses.Tag(parts, bot.Name, copy.Scale)
	end
	local legs = bot.Legs
	local name = if isLoose
		then "fall"
		elseif bot.Plan.Kind == "sits" then "sit"
		elseif legs and legs.Mode == "walks" then "walk"
		else "idle"
	bot.Body = parts
	return parts, Poses.Play(parts, look.Shown.Set, name)
end

local function dissolve(bot: Bot)
	local body = bot.Body
	bot.Body = nil
	if body then
		body.Character:Destroy()
	end
end

--- Puts it on the ground at a place.
local function embody(bot: Bot, spot: Vector3, facing: number)
	local look = bot.Look
	local shown = look.Shown
	local now = os.clock()
	local place = spot + Vector3.new(0, shown.Foot, 0)
	bot.Entry = {
		Shown = {
			Id = takeWire(now),
			X = spot.X,
			Y = spot.Y,
			Z = spot.Z,
			Facing = facing,
			Yaw = 0,
			Pitch = 0,
			Pose = Pose.Stands,
			Look = shown.Index,
		},
		Changed = tick + 1,
		Slot = 0,
	}
	Sender.Put(bot.Entry)
	local remove, copy = Copies.AddLight(
		{
			See = function()
				local share = math.clamp((os.clock() - bot.SteppedAt) / BEHIND, 0, 1)
				return bot.From:Lerp(bot.To, share), bot.Entry.Shown.Facing
			end,
			Solidify = function(isLoose)
				return solidify(bot, isLoose)
			end,
			Dissolve = function()
				dissolve(bot)
			end,
			Hurt = if bot.Troop and bot.Troop.Hurt
				then function(damage: number, left: number)
					local troop, body = bot.Troop :: Troop?, bot.Copy
					if troop and troop.Hurt and body then
						troop.Hurt(bot, damage / body.MaxHealth * 100, left / body.MaxHealth * 100)
					end
				end
				else nil,
		},
		if bot.Troop then bot.Troop.Name else bot.Name,
		bot.Level,
		shown.Scale,
		shown.Foot,
		look.Health,
		function()
			lose(bot)
		end
	)
	copy.Place, copy.Facing = place, facing
	bot.Remove, bot.Copy = remove, copy
	bot.Legs = Legs.new(bot.Id, shown.Scale, shown.Foot, place, facing)
	bot.From, bot.To, bot.SteppedAt = place, place, now
	bot.IsTaken = false
	-- Not all in the same moment.
	bot.Fails, bot.ThinksAt, bot.ThoughtAt = 0, now + random:NextNumber(0, THINKS_NEAR), now
	Mind.Forget(bot)
end

--- Takes its body away, whatever state that is in.
local function disembody(bot: Bot)
	Mind.Forget(bot)
	local remove, legs = bot.Remove, bot.Legs
	if legs then
		Legs.End(legs)
		local wire = bot.Entry.Shown.Id
		wires[wire] = os.clock() + REUSED
		Looks.Gone(wire)
		Sender.Take(bot.Entry)
	end
	bot.Remove, bot.Copy, bot.Legs = nil, nil, nil
	if remove then
		remove()
	end
end

--- Ends it for good. Returns false when it is over already.
local function finish(bot: Bot): boolean
	if bot.IsOver then
		return false
	end
	bot.IsOver = true
	local last = all[#all]
	all[bot.Index], last.Index = last, bot.Index
	all[#all] = nil
	byId[bot.Id] = nil
	disembody(bot)
	if bot.Leader then
		Pack.Leave(bot.Leader, bot.Id)
	end
	Looks.Release(bot.Look)
	local id, troop = bot.Person.UserId, bot.Troop :: Troop?
	if troop then
		troop.Count -= 1
		troop.Hear(bot, "gone")
	else
		counts[id] -= 1
		if counts[id] == 0 then
			counts[id] = nil
			Arguments.ListChanged:Fire(Bots.PEOPLE)
		end
	end
	if #all == 0 and stepping then
		stepping:Disconnect()
		stepping = nil
		Looks.Flush()
		-- Nobody who leaves is kept in here.
		people = {}
		Places.Rest()
		Mind.Clear()
		Pack.Clear()
		Sender.Clear()
		Routes.Clear()
	end
	return true
end

--- It fell apart, or off the map. It learns from it and comes back, unless whoever leads it sees to that.
function lose(bot: Bot)
	if bot.Troop then
		finish(bot)
		return
	end
	local copy = bot.Copy
	if copy then
		Mind.Avoid(bot, copy.Place, HURT_ROOM, DEAD_SECONDS)
	end
	disembody(bot)
	bot.GoneSince = os.clock()
	bot.ReturnsAt = bot.GoneSince + random:NextNumber(RETURNS, RETURNS_MOST)
end

--- Something that isn't Keystone took its body away, such as a script that cleans up the map. That is no fight to go on with.
local function loseToOthers(bot: Bot)
	local now = os.clock()
	table.insert(bot.Losses, now)
	while bot.Losses[1] and now - bot.Losses[1] > LOSS_SECONDS do
		table.remove(bot.Losses, 1)
	end
	if #bot.Losses >= LOSSES or bot.Troop then
		finish(bot)
	else
		disembody(bot)
		bot.GoneSince = now
		bot.ReturnsAt = now + random:NextNumber(RETURNS, RETURNS_MOST)
	end
end

------------------------------------------------------------------------------------- one step of one bot

--- Looks at the real body that it has for a moment: what scripts of the experience do to that counts as well. Returns whether it
--- goes on.
local function checkBody(bot: Bot, copy: Copies.Copy, parts: Characters.Parts): boolean
	if not parts.Root:IsDescendantOf(Workspace) or parts.Humanoid.Parent ~= parts.Character then
		loseToOthers(bot)
		return false
	end
	local head = parts.Character:FindFirstChild("Head")
	local isWhole = head ~= nil
		and head:IsA("BasePart")
		and (head.Position - parts.Root.Position).Magnitude < 6 * copy.Scale
	Copies.Notice(copy)
	if parts.Humanoid.Health <= 0 or not isWhole then
		Copies.Hurt(copy, math.huge)
	end
	return true
end

--- Shows what something else does with it.
local function followTaker(bot: Bot, copy: Copies.Copy, now: number, delta: number)
	if not bot.IsTaken then
		bot.IsTaken = true
		Mind.Forget(bot)
		if bot.Troop then
			bot.Troop.Hear(bot, "taken")
		end
	end
	Copies.Step(copy, now, delta)
	if bot.Copy ~= copy then
		-- That was off the map.
		return
	end
	local place, facing = copy.Place, copy.Facing
	local parts = Copies.PartsOf(copy)
	if parts then
		place, facing = Copies.PlaceOf(copy)
	end
	local isUp = copy.State == "held" or copy.State == "stands"
	local lean = if isUp then 0 else copy.Lean
	local pose = if copy.State == "flies"
		then Pose.Thrown
		elseif copy.State == "lies" or copy.State == "rises" then Pose.Lies
		elseif copy.State == "held" and not (parts and parts.Root.Anchored) then Pose.Falls
		else Pose.Stands
	show(bot, place, facing, pose, lean % (2 * math.pi), 0, HordeWire.RootOver(copy.Foot, copy.Scale, lean))
	Apart.Set(Legs.Grid, bot.Id, place.X, place.Z, place.Y)
	if bot.Behavior == "stay" and copy.State == "held" and (place - bot.Home).Magnitude > 60 then
		-- It walks back, unless that is far. Then it stays where somebody has put it.
		bot.Home = place - Vector3.new(0, copy.Foot, 0)
	end
end

local function poseOf(bot: Bot, legs: Legs.Legs, now: number): number
	local mode = legs.Mode
	if bot.Plan.Kind == "sits" then
		return Pose.Sits
	elseif mode == "walks" and legs.Speed > 0.8 * legs.Scale then
		return Pose.Walks
	elseif mode == "jumps" then
		return Pose.Jumps
	elseif mode == "falls" then
		return Pose.Falls
	elseif mode == "climbs" then
		return Pose.Climbs
	elseif bot.Gesture and now < bot.GestureUntil then
		return (Pose :: any)[bot.Gesture]
	end
	return Pose.Stands
end

--- What a thought of any of them can see.
local sight: Mind.Sight = { People = people, Bots = byId, Count = 0 }

local function move(bot: Bot, now: number, delta: number)
	local copy, legs = bot.Copy, bot.Legs
	if bot.Leader and bot.Leader.Parent ~= Players then
		-- They have left, so it goes its own way.
		Pack.Leave(bot.Leader, bot.Id)
		bot.Behavior, bot.Leader = "wander", nil
	end
	if not copy or not legs then
		if now < bot.ReturnsAt then
			return
		elseif now - bot.GoneSince > GIVES_UP then
			finish(bot)
			return
		end
		if not Rays.HasAny(SEARCH) then
			-- Many come back at once.
			return
		end
		bot.ReturnsAt = now + 2
		local spot = findStart(bot)
		if spot then
			embody(bot, spot, random:NextNumber(0, 2 * math.pi))
		end
		return
	end
	if copy.State == "broken" then
		-- Devices let it fly apart, and then it is lost.
		show(bot, copy.Place, copy.Facing, Pose.Broken, 0, 0, copy.Foot)
		if now - copy.Since > Copies.FALLS_APART then
			lose(bot)
		end
		return
	end
	local parts = Copies.PartsOf(copy)
	if parts and not checkBody(bot, copy, parts) then
		return
	end
	if not Copies.Stands(copy) or parts then
		followTaker(bot, copy, now, delta)
		return
	elseif bot.IsTaken then
		bot.IsTaken = false
		Legs.Reset(legs, copy.Place, copy.Facing)
	end

	local troop = bot.Troop :: Troop?
	if troop and troop.Step then
		local at, facing, pose = troop.Step(bot, now, delta)
		if bot.IsOver then
			return
		elseif at and facing and pose then
			legs.Place, legs.Facing, legs.Towards = at, facing, facing
			if pose == Pose.Sits then
				-- Whoever sits on the ground is in nobody's way, or the beaten would be a wall between two armies.
				Apart.Remove(Legs.Grid, bot.Id)
			else
				Apart.Set(Legs.Grid, bot.Id, at.X, at.Z, at.Y)
			end
			Copies.Walk(copy, at, facing)
			show(bot, at, facing, pose, 0, 0, legs.Foot)
			return
		end
	elseif bot.Plan.IsDirect then
		Mind.Trail(bot, sight)
	end
	local news = Legs.Step(legs, now, delta)
	local place = legs.Place
	if
		news == "lost"
		or math.abs(place.X) > EDGE
		or math.abs(place.Z) > EDGE
		or math.abs(place.Y) > EDGE / 32
	then
		lose(bot)
		return
	elseif news and troop then
		troop.Hear(bot, news)
	elseif news then
		Mind.Hear(bot, news)
	end
	Copies.Walk(copy, place, legs.Facing)
	local yaw, pitch = 0, 0
	if bot.Away < FAR then
		-- Whatever is wrong with where it looks, nobody has to stop for that.
		local ok, around: any, up = pcall(Mind.Gaze, bot, sight)
		if ok then
			yaw, pitch = around, up
		else
			tell("A bot can't turn its head", around)
		end
	end
	show(bot, place, legs.Facing, poseOf(bot, legs, now), yaw, pitch, legs.Foot)
end

--- One thought: whether it is hurt, where it is, and what it wants.
local function think(bot: Bot, now: number)
	local copy, legs = bot.Copy, bot.Legs
	local passed = now - bot.ThoughtAt
	bot.ThoughtAt = now
	if not copy or not legs then
		bot.ThinksAt = now + THINKS
		return
	end
	local away = awayFrom(copy.Place)
	bot.Away, legs.Away = away, away
	local pause = if away < NEAR then THINKS_NEAR elseif away < FAR then THINKS else THINKS_ALONE
	-- Not all in the same step.
	bot.ThinksAt = now + pause * random:NextNumber(0.9, 1.1)

	if copy.State == "broken" then
		return
	end
	local health = Copies.HealthOf(copy)
	if health < bot.Health then
		bot.HurtAt = now
		Mind.Avoid(bot, copy.Place, HURT_ROOM, HURT_SECONDS)
	elseif
		health < copy.MaxHealth
		and now - bot.HurtAt > HEALS_AFTER
		and not (bot.Troop and bot.Troop.StaysHurt)
	then
		health = math.min(health + HEALS * passed, copy.MaxHealth)
		copy.Health = health
		if copy.Parts then
			copy.Parts.Humanoid.Health = health
		end
	end
	bot.Health = health
	if bot.IsTaken or not Copies.Stands(copy) then
		return
	end
	if bot.Troop then
		bot.Troop.Think(bot, now)
		return
	end
	if Mind.IsTrapped(bot, sight) then
		local spot = findStart(bot)
		if spot then
			local facing = legs.Facing
			disembody(bot)
			embody(bot, spot, facing)
			return
		end
		bot.FailsSince = now
	end
	Mind.SeeOthers(bot, sight)
	Mind.Think(bot, sight, now)
end

------------------------------------------------------------------------------------- every frame

--- What goes wrong with one of them mustn't stop the others, and it goes on from where it is. Only one with a real body, which
--- scripts of the experience can do anything with, gets a new one.
local function try(bot: Bot, what: (...any) -> (), ...: any)
	local ok, problem = pcall(what, bot, ...)
	if not ok then
		tell("A bot had to begin anew", problem)
		local copy, legs = bot.Copy, bot.Legs
		if bot.IsOver then
			return
		elseif bot.Body or not copy or not legs then
			loseToOthers(bot)
		else
			Mind.Forget(bot)
			Legs.Reset(legs, copy.Place, copy.Facing)
		end
	end
end

--- Moves those on whose turn it is, until a time, and no more than so many. Returns whether that is everybody.
local function moveOn(now: number, untilWhen: number, most: number): boolean
	local count = 0
	while nextToMove <= #all and count < most do
		local bot = all[nextToMove]
		local delta = now - bot.SteppedAt
		if now > bot.EndsAt then
			finish(bot)
		elseif bot.IsTaken or delta >= Legs.PauseOf(bot.Away) - 0.01 then
			try(bot, move, now, math.min(delta, LONGEST))
			bot.SteppedAt = now
		end
		-- Another one may have its place now.
		if all[nextToMove] == bot then
			nextToMove += 1
		end
		count += 1
		if count % 4 == 0 and os.clock() >= untilWhen then
			return nextToMove > #all
		end
	end
	return nextToMove > #all
end

--- Lets those think whose turn it is, one after another, until a time.
local function thinkOn(now: number, untilWhen: number)
	for _ = 1, #all do
		if nextToThink > #all then
			nextToThink = 1
		end
		local bot = all[nextToThink]
		if not bot then
			return
		end
		if now >= bot.ThinksAt then
			try(bot, think, now)
			if os.clock() >= untilWhen or not Rays.Has(ENOUGH) then
				nextToThink += 1
				return
			end
		end
		nextToThink += 1
	end
end

local function step()
	local budget, spent = Bots.Budget, Bots.Spent
	local now = os.clock()
	Rays.Used, Rays.Until = 0, budget.WaysRays
	-- With many bots and slow frames nobody else would ever get any.
	local most = Rays.MOST - (if isWaitedFor then SEARCH else THOUGHT)
	isWaitedFor = false
	lookAround(now)
	local at = os.clock()
	spent.Rest = at - now
	debug.profilebegin("KeystoneBots ways")
	Routes.Step(now, at + budget.Ways)
	debug.profileend()
	sight.People, sight.Count = people, #all
	spent.Ways = os.clock() - at
	at = os.clock()

	spent.Step, spent.Send = 0, 0
	if isSent and now - tickAt >= TICK - 0.001 then
		-- Ticks go with the time, so with more work than fits into one some are left out, and devices know how much later it is.
		local passed = math.max((now - tickAt + 0.001) // TICK, 1)
		tickAt = if passed > MOST_LEFT_OUT then now else tickAt + passed * TICK
		tick += math.min(passed, MOST_LEFT_OUT)
		Legs.Tick = tick
		nextToMove, isSent = 1, false
		-- Those near people look closely, as far around them as there are rays for that.
		Legs.Within = math.clamp(Legs.Within * (if isShort then 0.8 else 1.1), LEAST_WITHIN, MOST_WITHIN)
		isShort = false
		Pack.Step(people)
	end
	if not isSent then
		debug.profilebegin("KeystoneBots step")
		Rays.Until = math.min(Rays.Used + budget.StepRays, most)
		Copies.Rays = budget.FlightRays
		-- Spread over the frames of a tick, so that there are rays for all of them.
		local share = math.min((now - tickAt + (now - steppedAt)) / TICK * 1.1, 1)
		local due = math.ceil(#all * share) - nextToMove + 1
		-- What doesn't get done within its tick may take a little longer in each frame.
		local seconds = budget.Step * (if now - tickAt > TICK then LATE else 1)
		local isDone = moveOn(now, at + seconds, math.max(due, AT_ONCE))
		isShort = isShort or not Rays.Has(1)
		debug.profileend()
		local after = os.clock()
		spent.Step = after - at
		if isDone then
			debug.profilebegin("KeystoneBots send")
			Looks.Flush()
			isSent = Sender.Step(tick, after + budget.Send)
			debug.profileend()
		end
		at = os.clock()
		spent.Send = at - after
	end

	debug.profilebegin("KeystoneBots think")
	-- One thought can take some more than there are.
	Rays.Until = math.min(Rays.Used + budget.ThinkRays, most)
	if Rays.Has(ENOUGH) then
		thinkOn(now, at + budget.Think)
	end
	debug.profileend()
	steppedAt = now
	spent.Think = os.clock() - at
end

------------------------------------------------------------------------------------- how they come

--- Makes the body that all of a look are drawn with. Yields.
local function buildBody(parts: Characters.Parts?): (Characters.Parts?, Poses.Set)
	local set: Poses.Set = {}
	local body: Characters.Parts? = nil
	local isDone, isLate = false, false
	task.spawn(function()
		local built = Copies.Build(parts, function(container)
			if container.Name == "Animate" then
				Poses.Read(container, set)
			end
		end)
		if isLate and built then
			built.Character:Destroy()
		else
			body = built
		end
		isDone = true
	end)
	local deadline = os.clock() + TIMEOUT
	while not isDone and os.clock() < deadline do
		task.wait()
	end
	isLate = not isDone
	return body, set
end

--- Finds places for a few of them, next to somebody and not into each other. That is never on a roof over them, or in the middle of
--- something large that only begins near them.
local function findPlace(center: Vector3, heading: number, scale: number): Vector3?
	local function isNear(spot: Vector3): boolean
		local way = spot - center
		return way.Y < HIGHER and way.X * way.X + way.Z * way.Z <= NEXT_TO * NEXT_TO
	end
	local function accept(spot: Vector3): boolean
		return isNear(spot) and isFree(spot, 4)
	end
	local spot: Vector3?, tight: Vector3? = Places.Around(center, 4, 9, scale, accept, heading, math.pi * 0.6)
	if not spot then
		spot = Places.Around(center, 4, NEXT_TO, scale, accept)
	end
	if not spot and not tight then
		spot = Places.OnSomething(center, NEXT_TO, scale, accept)
	end
	if not spot and not tight then
		spot, tight = Places.Around(center, 2, 12, scale, isNear)
	end
	return spot or tight
end

--[[
	Goes through places for many of them, side by side and from the inside out, each one reached from another in a straight line. So
	nobody appears behind a wall or on another floor. What this returns gives the next one, or nil when there is none, and "soon" while
	there are no rays left for looking.
]]
local function spread(feet: Vector3, scale: number, most: number): () -> (Vector3 | string)?
	local found = Apart.new()
	Apart.Set(found, 0, feet.X, feet.Z, feet.Y)
	local spacing = SPACING * scale
	--- Those that nothing leads to so far, and whether anything was found since they were tried.
	local waiting: { Vector3 }, again: { Vector3 } = {}, {}
	local index, count, hasFound = 2, 0, false
	local isSecond = false
	local reached: { number } = {}
	return function()
		while true do
			if not Rays.Has(6) then
				return "soon"
			end
			local place: Vector3
			if not isSecond and index < most * SPREAD_TRIES + 60 then
				-- The golden angle, so that they are spread evenly and don't look drilled.
				local out = math.sqrt(index) * spacing * 0.6
				place = feet
					+ Vector3.new(math.sin(index * 2.39996) * out, 0, math.cos(index * 2.39996) * out)
				index += 1
			elseif #waiting > 0 then
				isSecond = true
				place = table.remove(waiting) :: Vector3
			elseif hasFound and #again > 0 then
				waiting, again, hasFound = again, {}, false
				continue
			else
				return nil
			end
			local best: number?, nearest = nil, math.huge
			for number = 1, Apart.Near(found, place.X, place.Z, spacing * 2.4, reached) do
				local id = reached[number]
				local away = (found.X[id] - place.X) ^ 2 + (found.Z[id] - place.Z) ^ 2
				if away < nearest then
					best, nearest = id, away
				end
			end
			local spot: Vector3? = nil
			if best then
				local from = Vector3.new(found.X[best], found.Y[best], found.Z[best])
				local ground = Places.Below(Vector3.new(place.X, from.Y + 3, place.Z), 6)
				if ground and ground.Normal.Y > 0.7 and not Places.IsBad(ground) then
					spot = if Places.IsOpen(from, ground.Position, scale) then ground.Position else nil
				end
			end
			if not spot then
				table.insert(again, place)
				continue
			end
			hasFound = true
			count += 1
			Apart.Set(found, count, spot.X, spot.Z, spot.Y)
			if
				(place - feet).Magnitude > 2.5 * scale
				and isFree(spot, spacing * 0.6)
				and not Rays.Cast(spot + Vector3.new(0, 0.1, 0), Vector3.new(0, 5 * scale, 0))
				and not Places.IsDeadly(spot)
			then
				return spot
			end
		end
	end
end

--- What something new has to know of whoever made it.
type Maker = { MakerId: number, Maker: string, Level: number }

local function add(
	person: Crowd.Person,
	options: Maker,
	look: Looks.Look,
	spot: Vector3,
	center: Vector3,
	leader: Player?,
	troop: Troop?,
	behavior: Mind.Behavior?,
	seconds: number?
): Bot
	lastId += 1
	local now = os.clock()
	local toward = Legs.AngleOf(center - spot)
	local bot: Bot = {
		Id = lastId,
		Index = #all + 1,
		Name = look.Shown.Tag,
		Person = person,
		MakerId = options.MakerId,
		Maker = options.Maker,
		Level = options.Level,
		Look = look,
		Entry = nil :: any,
		Behavior = behavior or "wander",
		Leader = leader,
		Troop = troop,
		Own = nil,
		Home = spot,
		HomeFacing = toward,
		Nature = Mind.NewNature(lastId),
		Plan = { Kind = "stands", Until = 0 },
		GestureUntil = 0,
		Misses = 0,
		-- They have just met.
		Greeted = { [person.UserId] = now - 60 },
		Avoids = {},
		Heading = random:NextNumber(0, 2 * math.pi),
		Fails = 0,
		FailsSince = 0,
		WalkedAt = now,
		From = spot,
		To = spot,
		SteppedAt = now,
		ReturnsAt = 0,
		GoneSince = 0,
		EndsAt = if seconds then now + seconds else math.huge,
		IsOver = false,
		IsTaken = false,
		Health = 0,
		HurtAt = 0,
		ThinksAt = 0,
		ThoughtAt = now,
		Away = 0,
		Losses = {},
	}
	look.Users += 1
	table.insert(all, bot)
	byId[bot.Id] = bot
	if leader then
		Pack.Join(leader, bot.Id, spot, look.Shown.Scale)
	end
	if troop then
		troop.Count += 1
	else
		counts[person.UserId] = (counts[person.UserId] or 0) + 1
		if counts[person.UserId] == 1 then
			Arguments.ListChanged:Fire(Bots.PEOPLE)
		end
	end
	embody(bot, spot, toward)
	stepping = stepping or RunService.PreSimulation:Connect(step)
	return bot
end

--- Bots that exist or are being made.
function Bots.Count(): number
	local count = #all
	for _, job in jobs do
		count += job.Left
	end
	return count
end

--- How many more fit into the server.
function Bots.Room(): number
	return math.max(Settings.Limits.Bots - Bots.Count(), 0)
end

--- Puts them around somebody, as many as there are places for. Yields when there are many.
local function place(
	player: Player,
	person: Crowd.Person,
	options: Options,
	look: Looks.Look,
	job: Job,
	parts: Characters.Parts
): number
	local function waitForRays()
		task.wait()
		Rays.Used = Rays.MOST - APPEAR_RAYS
	end
	-- They may have moved or died meanwhile.
	local host = Characters.Get(player)
	local center = (host or parts).Root.Position
	if host then
		Places.TrustBelow(host)
	end
	local _, heading = (host or parts).Root.CFrame:ToOrientation()
	local leader = if options.Behavior == "follow" then player else nil
	local scale = look.Shown.Scale
	local made = 0
	local maker: Maker = { MakerId = options.MakerId, Maker = options.Maker, Level = options.Level }
	local function put(spot: Vector3)
		add(person, maker, look, spot, center, leader, nil, options.Behavior, options.Seconds)
		made += 1
		job.Left -= 1
	end
	while options.Count <= FEW and made < options.Count and not job.IsOver and player.Parent == Players do
		if not Rays.HasAny(SEARCH) then
			-- With too few it would find nothing where there is room.
			waitForRays()
		end
		local spot = findPlace(center, heading, scale)
		if not spot then
			break
		end
		put(spot)
	end
	if made == options.Count or job.IsOver then
		return made
	end

	local ground = Places.Below(center, 60)
	if not ground then
		return made
	elseif options.Count <= FEW then
		-- Better at their feet than not at all, if there is anything to stand on.
		if made == 0 and not Places.IsBad(ground) then
			put(ground.Position)
		end
		return made
	end
	local find = spread(ground.Position, scale, options.Count)
	local inFrame = 0
	while made < options.Count and not job.IsOver and player.Parent == Players do
		Rays.Until = Rays.MOST
		local spot = find()
		if typeof(spot) == "Vector3" then
			put(spot)
			inFrame += 1
		elseif not spot then
			break
		end
		if type(spot) == "string" or inFrame >= APPEAR then
			inFrame = 0
			waitForRays()
		end
	end
	return made
end

--[[
	Makes bots that look like somebody, next to them. Room for all of them has to be there, see Room, and is theirs from the first
	moment. Returns how many there are now, and when it is fewer than asked for why. Yields while Roblox makes the avatar and while
	they come.
]]
function Bots.Make(player: Player, options: Options): (number, string?)
	local parts = Characters.Get(player)
	if not parts then
		return 0, `{player.DisplayName} doesn't have a living character right now.`
	end
	local person = { UserId = player.UserId, Name = player.Name, DisplayName = player.DisplayName }
	local job: Job = {
		Person = person,
		MakerId = options.MakerId,
		Level = options.Level,
		Left = options.Count,
		IsOver = false,
	}
	table.insert(jobs, job)
	local isNew = #all == 0 and #jobs == 1
	Looks.Wake(isNew)
	if isNew then
		Sender.Begin(Looks.Params.Epoch)
	end
	local body, set = buildBody(parts)
	-- Before looking at who is there and can be seen, which can be something else after that.
	while placing do
		task.wait()
	end
	local made = 0
	local problem: string? = nil
	if not body then
		problem = `The avatar of {player.DisplayName} could not be copied. Try again in a moment.`
	elseif Effects.Has(player, "Invisible") or job.IsOver then
		body.Character:Destroy()
		problem = if job.IsOver
			then "Somebody took bots away while they were being made."
			else `{player.DisplayName} is invisible now, and this would show where.`
	else
		local look = Looks.Add(player.UserId, body, set, `{player.DisplayName}'s bot`)
		if look then
			placing = job
			-- Whatever goes wrong there, the others mustn't wait for it for ever, and its room is free again.
			local ok, result: any = pcall(place, player, person, options, look, job, parts)
			placing = nil
			made = if ok then result elseif job.IsOver then 0 else options.Count - job.Left
			Looks.Release(look)
			if not ok then
				tell("Not all bots could be made", result)
				problem = "Something went wrong while they were being made. Try again in a moment."
			elseif job.IsOver then
				problem = "Somebody took bots away while they were being made."
			elseif made == 0 then
				problem = `There is no ground near {player.DisplayName} that a bot could stand on.`
			elseif made < options.Count then
				problem =
					`There is no more room on the ground near {player.DisplayName}. Try it somewhere else.`
			end
		else
			problem = "There are bots with too many different avatars already. Make room with clearbots."
		end
	end
	Looks.Flush()
	table.remove(jobs, table.find(jobs, job))
	return made, problem
end

--- Those that somebody made, without those that something else leads, such as an army.
States.Define("Bots", {
	Of = "self",
	Read = function(userId: number)
		local own: { [Bot]: Bot } = {}
		for _, bot in all do
			if bot.MakerId == userId and not bot.Troop then
				own[bot] = bot
			end
		end
		return own
	end,
	Put = function(_, bot: Bot)
		return finish(bot)
	end,
	Flush = Looks.Flush,
})

--- Takes bots away in whatever state they are, also those that are still being made: all, or those that look like some people,
--- by user ID. Returns how many went, and how many stay because whoever made them ranks above whoever asks.
function Bots.Clear(executor: Player, chosen: { [number]: boolean }?): (number, number)
	local gone, kept = 0, 0
	for _, job in jobs do
		if job.IsOver or (chosen and not chosen[job.Person.UserId]) then
			continue
		elseif Crowd.MayClear(executor, job.MakerId, job.Level) then
			gone += job.Left
			job.IsOver, job.Left = true, 0
		else
			kept += job.Left
		end
	end
	for _, troop in troops do
		-- Whoever leads them doesn't make new ones then.
		troop.IsOver = troop.IsOver or not chosen and Crowd.MayClear(executor, troop.MakerId, troop.Level)
	end
	for _, bot in table.clone(all) do
		if bot.IsOver or (chosen and not chosen[bot.Person.UserId]) then
			continue
		elseif not Crowd.MayClear(executor, bot.MakerId, bot.Level) then
			kept += 1
		elseif finish(bot) then
			gone += 1
		end
	end
	Looks.Flush()
	return gone, kept
end

--------------------------------------------------------------------------------- led by others

--- Those that have a leader aren't like anybody.
local NOBODY: Crowd.Person = { UserId = 0, Name = "", DisplayName = "" }

--- Makes something that others lead known, so that whoever clears bots clears it as well, also while there are none of it. Until Disband.
function Bots.Muster(troop: Troop)
	table.insert(troops, troop)
end

--- Makes a look for those: that of somebody, or of nobody in particular, with a gait as HordeWire has them and changed by dress before
--- anybody sees it. Give it back with ReleaseLook. Yields. Nil when Roblox doesn't answer or there are too many looks.
function Bots.MakeLook(player: Player?, gait: string, dress: (parts: Characters.Parts) -> ()): Looks.Look?
	local parts = if player then Characters.Get(player) else nil
	if player and not parts then
		return nil
	end
	Looks.Wake(false)
	local body, set = buildBody(parts)
	if not body then
		return nil
	end
	dress(body)
	return Looks.Add(if player then player.UserId else 0, body, set, "", gait)
end

--- Ends that. The last bot with it takes it along.
function Bots.ReleaseLook(look: Looks.Look)
	Looks.Release(look)
end

local function makerOf(troop: Troop): Maker
	return { MakerId = troop.MakerId, Maker = troop.Maker, Level = troop.Level }
end

--- Puts one more of a troop on the ground at a place, looking at another one, and with a gesture for some seconds from the first moment
--- on if that is given. Nil when the server has no room for it.
function Bots.Enlist(
	troop: Troop,
	look: Looks.Look,
	spot: Vector3,
	toward: Vector3,
	gesture: string?,
	seconds: number?
): Mind.Bot?
	if troop.IsOver or Bots.Room() < 1 then
		return nil
	end
	if #all == 0 and #jobs == 0 then
		Looks.Wake(true)
		Sender.Begin(Looks.Params.Epoch)
	end
	local bot = add(NOBODY, makerOf(troop), look, spot, toward, nil, troop)
	if gesture then
		Mind.Play(bot, gesture, seconds or 1)
		bot.Entry.Shown.Pose = (Pose :: any)[gesture]
	end
	return bot
end

--- Takes one of a troop away.
function Bots.Discharge(bot: Mind.Bot)
	finish(bot :: Bot)
end

--- Takes all of a troop away.
function Bots.Disband(troop: Troop)
	troop.IsOver = true
	local index = table.find(troops, troop)
	if index then
		table.remove(troops, index)
	end
	for _, bot in table.clone(all) do
		if bot.Troop == troop then
			finish(bot)
		end
	end
	Looks.Flush()
end

--- Lets somebody who puts many of a troop somewhere use all the rays that are left of this frame. Returns whether there are enough.
function Bots.LendRays(): boolean
	if #all == 0 then
		Rays.Used = Rays.MOST - APPEAR_RAYS
	end
	Rays.Until = Rays.MOST
	isWaitedFor = isWaitedFor or not Rays.HasAny(SEARCH)
	return Rays.HasAny(SEARCH)
end

--- All of a troop, in no particular order.
function Bots.Of(troop: Troop): { Mind.Bot }
	local list: { Mind.Bot } = {}
	for _, bot in all do
		if bot.Troop == troop then
			table.insert(list, bot)
		end
	end
	return list
end

--- Ends a troop where everybody can see it: those nearest to people fall apart, no more than so many, and the others are gone. None come
--- after them. Disband still has to follow.
function Bots.Crumble(troop: Troop, most: number)
	troop.IsOver = true
	local list = Bots.Of(troop) :: { Bot }
	table.sort(list, function(a: Bot, b: Bot): boolean
		return if a.Away == b.Away then a.Id < b.Id else a.Away < b.Away
	end)
	for index, bot in list do
		if index <= most and bot.Copy and bot.Away < FAR then
			Copies.Hurt(bot.Copy, math.huge)
		else
			finish(bot)
		end
	end
end

--- Bots of a troop around a place, in no particular order, as many as fit into into. Returns how many there are.
function Bots.Around(troop: Troop, middle: Vector3, reach: number, into: { Mind.Bot }): number
	local count = 0
	for index = 1, Apart.Near(Legs.Grid, middle.X, middle.Z, reach, near) do
		local bot = byId[near[index]]
		if bot and bot.Troop == troop then
			count += 1
			into[count] = bot
		end
	end
	return count
end

--- Whether one is on its feet, so that it can do something to others: nothing holds or throws it, and it isn't falling apart.
function Bots.IsUp(bot: Mind.Bot): boolean
	local copy = (bot :: Bot).Copy
	return copy ~= nil and not (bot :: Bot).IsTaken and Copies.Stands(copy)
end

--- How much health one has left, in percent.
function Bots.HealthOf(bot: Mind.Bot): number
	local copy = (bot :: Bot).Copy
	return if copy then Copies.HealthOf(copy) / copy.MaxHealth * 100 else 0
end

--- Takes some percent of its health from one. Without any left it falls apart.
function Bots.Hurt(bot: Mind.Bot, damage: number)
	local copy = (bot :: Bot).Copy
	if copy then
		Copies.Hurt(copy, damage / 100 * copy.MaxHealth)
	end
end

--- Where devices have one and under which number, or nil when it is gone. Only for reading.
function Bots.ShownOf(bot: Mind.Bot): HordeWire.Shown?
	return if (bot :: Bot).Copy then (bot :: Bot).Entry.Shown else nil
end

--- Lets one fall apart, as if somebody had defeated it.
function Bots.Defeat(bot: Mind.Bot)
	local copy = (bot :: Bot).Copy
	if copy then
		Copies.Hurt(copy, math.huge)
	end
end

------------------------------------------------------------------------------------- for the list

--- What a bot is up to, for a list.
local DOING: { [string]: string } = {
	stands = "Looking around",
	goes = "Walking around",
	escorts = "Walking with somebody",
	greets = "Saying hello",
	talks = "Standing with another bot",
	sits = "Sitting",
	leaves = "Getting up",
	dances = "Dancing",
	flees = "Running away",
}

--- All of them, for a list.
function Bots.GetAll(): { Report }
	local list: { Report } = {}
	for _, bot in all do
		local doing = DOING[bot.Plan.Kind]
		local copy = bot.Copy
		if not copy then
			doing = "Coming back in a moment"
		elseif copy.State == "broken" then
			doing = "Defeated"
		elseif bot.Troop then
			doing = bot.Troop.Doing
		elseif not Copies.Stands(copy) then
			local parts = Copies.PartsOf(copy)
			doing = if Copies.IsHeld(copy) and parts and parts.Root.Anchored then "Frozen" else "In the air"
		elseif bot.Behavior == "follow" and bot.Leader then
			doing = `Following {bot.Leader.DisplayName}`
		elseif bot.Behavior == "stay" and bot.Plan.Kind == "stands" then
			doing = "Staying there"
		end
		table.insert(list, {
			Name = if bot.Troop then (string.gsub(bot.Troop.Name, "^%l", string.upper)) else bot.Name,
			UserId = bot.Person.UserId,
			Maker = bot.Maker,
			Doing = doing,
			Place = if copy then copy.Place else nil,
			EndsAt = bot.EndsAt,
		})
	end
	return list
end

Players.PlayerRemoving:Connect(function(player)
	-- With many who come and go, each bot would remember more and more of them.
	for _, bot in all do
		bot.Greeted[player.UserId] = nil
	end
end)

Crowd.DefinePeople(Bots.PEOPLE, function()
	local found: { Crowd.Person } = {}
	local isKnown: { [number]: boolean } = {}
	for _, list in { all, jobs } :: { any } do
		for _, entry in list do
			if not entry.Troop and not isKnown[entry.Person.UserId] then
				isKnown[entry.Person.UserId] = true
				table.insert(found, entry.Person)
			end
		end
	end
	return found
end)

return Bots
