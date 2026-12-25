--!strict
--[[
	Bots that walk around by themselves and look like somebody, for ;bot.

		Bots.Add(player, { Count = 3, Behavior = "wander", Seconds = nil, Level = 100, Maker = "Ann" })

	Their bodies are copies as those of ;clone, so whatever hits, holds or throws people works on them, see Services/Copies.
	The parts of this folder:

		Mind    what a bot wants
		Places  where one can walk and stand, and what makes sense
		Routes  ways from PathfindingService, a few a second for all bots together
		Legs    takes a bot along one, step by step
		Poses   animations, the head and the tag

	The server owns them. They touch and block nobody, use nothing of the experience, and are in no list of players: whoever
	counts players doesn't count them, and a tag says what they are. One that was defeated or fell off the map comes back
	somewhere sensible. They stay when whoever made them leaves, until ;unbot or for the time that was given.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Effects = require(Server.Effects)
local Legs = require(script.Legs)
local Mind = require(script.Mind)
local Places = require(script.Places)
local Poses = require(script.Poses)
local Readings = require(script.Parent.Readings)
local Routes = require(script.Routes)

--- What they look like, which those that were made together share.
type Look = {
	--- Isn't in the world. Every body is a copy of it.
	Body: Characters.Parts,
	Set: Poses.Set,
	Users: number,
}

type Bot = Mind.Bot & {
	Id: number,
	--- Such as "Bob's bot".
	Name: string,
	--- Whose look it has, and who made it.
	UserId: number,
	Maker: string,
	Level: number,
	Look: Look,
	Copy: Copies.Copy?,
	--- Takes its body away.
	Remove: (() -> ())?,
	--- When it gets a new body, while it has none, and since when it has been waiting for one.
	ReturnsAt: number,
	GoneSince: number,
	EndsAt: number,
	IsOver: boolean,
	--- Whether something else has its body, and whether that holds it still.
	IsTaken: boolean,
	IsFrozen: boolean,
	--- Whether its body has come apart.
	IsApart: boolean,
	Health: number,
	HurtAt: number,
	ThinksAt: number,
	--- Seconds that it still has to walk, while it only does so now and then.
	Owed: number,
	--- When something else than Keystone took its body away lately.
	Losses: { number },
}

export type Options = {
	Count: number,
	Behavior: Mind.Behavior,
	--- How long they stay, or nil for until they are taken away.
	Seconds: number?,
	--- That of whoever makes them, for tools that spare what higher roles made.
	Level: number,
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

local Bots = {
	--- The most in a server at once.
	MOST = 200,
}

--- Seconds between two thoughts of a bot, and with nobody near.
local THINKS, THINKS_ALONE = 0.2, 0.6
--- Studs from people beyond which a bot is alone, and seconds between its steps then.
local ALONE, ALONE_STEP = 180, 1 / 15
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

local all: { Bot } = {}
--- Those that are being made and don't exist yet.
local coming = 0
local lastId = 0
local stepping: RBXScriptConnection? = nil
local people: { Places.Person } = {}
local lookedAt, learned = 0, 0
local random = Random.new()
--- What went wrong already and was told.
local told: { [string]: boolean } = {}

------------------------------------------------------------------------------------- who is there

--- Everybody who stands in the world and can be seen. Nobody else counts, or a bot would give them away.
local function lookAround(now: number)
	if now - lookedAt < THINKS then
		return
	end
	lookedAt = now
	local list: { Places.Person } = {}
	local found: { Characters.Parts } = {}
	for _, player in Players:GetPlayers() do
		local parts = if Effects.Has(player, "Invisible") then nil else Characters.Get(player)
		local head = parts and parts.Character:FindFirstChild("Head")
		if parts and head and head:IsA("BasePart") then
			table.insert(list, {
				Player = player,
				Head = head,
				Place = parts.Root.Position,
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

local function isAlone(place: Vector3): boolean
	for _, person in people do
		if (person.Place - place).Magnitude < ALONE then
			return false
		end
	end
	return true
end

------------------------------------------------------------------------------------- bodies

--- Ends the use of a look. The last one takes it along.
local function release(look: Look)
	look.Users -= 1
	if look.Users <= 0 then
		look.Body.Character:Destroy()
	end
end

--- Somebody whom a bot belongs next to: whom it follows, or whom it was made from.
local function findHost(bot: Bot): Places.Person?
	for _, person in people do
		if person.Player == bot.Leader or (not bot.Leader and person.Player.UserId == bot.UserId) then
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
		if
			ground
			and not Places.IsBad(ground)
			and not Places.IsDeadly(ground.Position)
			and not Places.IsInside(ground.Position + Vector3.new(0, 3 * scale, 0), scale)
			and not Workspace:Raycast(place, way, Readings.SolidParams())
		then
			return ground.Position
		end
	end
	return nil
end

--- A place on the ground where a bot can appear, or nil when there is none anywhere near.
local function findStart(bot: Bot): Vector3?
	local scale = bot.Look.Body.Character:GetScale()
	local function accept(spot: Vector3): boolean
		for _, avoided in bot.Avoids do
			if (avoided.Place - spot).Magnitude < avoided.Radius then
				return false
			end
		end
		return true
	end
	if bot.Behavior == "stay" then
		local ground = Places.Below(bot.Home + Vector3.new(0, 2, 0), 20)
		if ground and not Places.IsBad(ground) then
			return ground.Position
		end
	end
	local host = findHost(bot)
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

local lose: (bot: Bot) -> ()

--- Gives it a body on the ground at a place.
local function embody(bot: Bot, spot: Vector3, facing: number)
	local template = bot.Look.Body.Character
	local model = template:Clone()
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local parts: Characters.Parts = { Character = model, Humanoid = humanoid, Root = root }
	local foot = Readings.StandingHeight(parts)
	model:PivotTo(
		CFrame.new(spot + Vector3.new(0, foot, 0))
			* CFrame.Angles(0, facing, 0)
			* root.CFrame:ToObjectSpace(model:GetPivot())
	)
	model.Parent = Workspace
	local poses = Poses.new(parts, bot.Look.Set, bot.Name)
	local copy: Copies.Copy
	bot.Remove, copy = Copies.Add(parts, bot.Name, bot.Level, Poses.Track(poses, "fall"), function()
		lose(bot)
	end)
	bot.Copy, bot.Poses, bot.Legs = copy, poses, Legs.new(copy)
	bot.Health = humanoid.Health
	bot.IsTaken, bot.IsFrozen, bot.IsApart, bot.Owed = false, false, false, 0
	bot.Fails, bot.ThinksAt = 0, 0
	Poses.Move(poses, "stands", 0, false)
	Mind.Forget(bot)
end

--- Takes its body away, whatever state that is in.
local function disembody(bot: Bot)
	Mind.Forget(bot)
	local remove = bot.Remove
	bot.Remove, bot.Copy, bot.Poses, bot.Legs = nil, nil, nil, nil
	if remove then
		remove()
	end
end

--- Ends it for good.
local function finish(bot: Bot)
	if bot.IsOver then
		return
	end
	bot.IsOver = true
	table.remove(all, table.find(all, bot))
	disembody(bot)
	release(bot.Look)
	if #all == 0 and stepping then
		stepping:Disconnect()
		stepping = nil
		-- Nobody who leaves is kept in here.
		people = {}
		Places.Rest()
	end
end

--- It fell apart, or off the map. It learns from it and comes back.
function lose(bot: Bot)
	local copy = bot.Copy
	if copy then
		Mind.Avoid(bot, copy.Parts.Root.Position, HURT_ROOM, DEAD_SECONDS)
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
	if #bot.Losses >= LOSSES then
		finish(bot)
	else
		disembody(bot)
		bot.GoneSince = now
		bot.ReturnsAt = now + random:NextNumber(RETURNS, RETURNS_MOST)
	end
end

------------------------------------------------------------------------------------- every step

--- Sees to its health: what scripts of the experience do to it counts as well.
local function feel(bot: Bot, copy: Copies.Copy, now: number, delta: number)
	local humanoid = copy.Parts.Humanoid
	local health = humanoid.Health
	if health < bot.Health then
		bot.HurtAt = now
		Mind.Avoid(bot, copy.Parts.Root.Position, HURT_ROOM, HURT_SECONDS)
	elseif health < humanoid.MaxHealth and now - bot.HurtAt > HEALS_AFTER then
		humanoid.Health = math.min(health + HEALS * delta, humanoid.MaxHealth)
		health = humanoid.Health
	end
	bot.Health = health
	local head = copy.Parts.Character:FindFirstChild("Head")
	local isWhole = head ~= nil
		and head:IsA("BasePart")
		and (head.Position - copy.Parts.Root.Position).Magnitude < 6 * copy.Scale
	if health <= 0 or not isWhole then
		Copies.Hurt(copy, math.huge)
	end
end

--- Shows what something else does with its body. When that is over it begins anew from where it is.
local function followTaker(bot: Bot, copy: Copies.Copy, legs: Legs.Legs, poses: Poses.Poses)
	if not bot.IsTaken then
		bot.IsTaken = true
		Mind.Forget(bot)
	end
	local isFrozen = Copies.IsHeld(copy) and copy.Parts.Root.Anchored
	if isFrozen ~= bot.IsFrozen then
		bot.IsFrozen = isFrozen
		Poses.Freeze(poses, isFrozen)
	end
	if not isFrozen then
		Poses.Flail(poses)
	end
	if bot.Behavior == "stay" then
		-- It walks back, unless that is far. Then it stays where somebody has put it.
		local place = copy.Parts.Root.Position
		if Copies.IsHeld(copy) and (place - bot.Home).Magnitude > 60 then
			bot.Home = place
		end
	end
	legs.Route = {}
end

--- Tells whoever reads the output what went wrong, each thing once: many bots may have the same trouble.
local function tell(what: string, problem: unknown)
	local text = `[Keystone] {what}: {problem}`
	if not told[text] then
		told[text] = true
		warn(text)
	end
end

local function move(bot: Bot, sight: Mind.Sight, now: number, delta: number)
	local copy, legs, poses = bot.Copy, bot.Legs, bot.Poses
	if bot.Leader and bot.Leader.Parent ~= Players then
		-- They have left, so it goes its own way.
		bot.Behavior, bot.Leader = "wander", nil
	end
	if not copy or not legs or not poses then
		if now < bot.ReturnsAt then
			return
		elseif now - bot.GoneSince > GIVES_UP then
			finish(bot)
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
		-- It fades, and then it is lost.
		if not copy.Parts.Root:IsDescendantOf(Workspace) then
			loseToOthers(bot)
		elseif not bot.IsApart then
			bot.IsApart = true
			Poses.End(poses)
		end
		return
	elseif not Copies.IsThere(copy) or copy.Parts.Humanoid.Parent ~= copy.Parts.Character then
		loseToOthers(bot)
		return
	end

	local thinks = now >= bot.ThinksAt
	if thinks then
		local isFar = isAlone(legs.Place)
		local pause = if isFar then THINKS_ALONE else THINKS
		feel(bot, copy, now, pause)
		if bot.Copy ~= copy or copy.State == "broken" then
			return
		end
		-- Not all in the same step.
		bot.ThinksAt = now + pause * random:NextNumber(0.9, 1.1)
		bot.Owed = if isFar then math.max(bot.Owed, 1e-6) else 0
	end

	if not Copies.Stands(copy) then
		followTaker(bot, copy, legs, poses)
		return
	elseif bot.IsTaken then
		bot.IsTaken = false
		if bot.IsFrozen then
			bot.IsFrozen = false
			Poses.Freeze(poses, false)
		end
		Legs.Reset(legs)
	end

	if thinks then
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
	if bot.Owed > 0 then
		bot.Owed += delta
		if bot.Owed < ALONE_STEP then
			return
		end
		delta, bot.Owed = bot.Owed, 1e-6
	end
	local news = Legs.Step(legs, now, delta)
	if news == "lost" then
		lose(bot)
		return
	elseif news then
		Mind.Hear(bot, news)
	end
	Poses.Move(poses, legs.Mode, legs.Speed, bot.Plan.Kind == "sits")
	-- Whatever is wrong with a neck, nobody has to go for that.
	local ok, problem = pcall(Poses.Turn, poses, now)
	if not ok then
		tell("A bot can't turn its head", problem)
		poses.Neck = nil
	end
end

local function step(delta: number)
	local now = os.clock()
	lookAround(now)
	Routes.Step(now)
	local sight: Mind.Sight = { People = people, Bots = all :: any }
	for _, bot in table.clone(all) do
		if bot.IsOver then
			continue
		elseif now > bot.EndsAt then
			finish(bot)
		else
			-- What scripts of the experience do to one of them mustn't stop the others.
			local ok, problem = pcall(move, bot, sight, now, delta)
			if not ok then
				-- It gets a new body, and only goes for good when that happens to it again and again.
				tell("A bot had to begin anew", problem)
				loseToOthers(bot)
			end
		end
	end
end

------------------------------------------------------------------------------------- for commands

--- How many more fit into the server.
function Bots.Room(): number
	return Bots.MOST - #all - coming
end

--[[
	Makes bots that look like somebody, next to them. Returns how many, and when it is fewer than asked for why. Yields while
	Roblox makes the avatar.
]]
function Bots.Add(player: Player, options: Options): (number, string?)
	local parts = Characters.Get(player)
	local count = math.min(options.Count, Bots.Room())
	if not parts then
		return 0, `{player.DisplayName} doesn't have a living character right now.`
	elseif count <= 0 then
		return 0, `There are {Bots.MOST} bots in this server already, which is the most.`
	end
	coming += count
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
	coming -= count
	if not body then
		return 0, `The avatar of {player.DisplayName} could not be copied. Try again in a moment.`
	end

	if Effects.Has(player, "Invisible") then
		(body :: Characters.Parts).Character:Destroy()
		return 0, `{player.DisplayName} is invisible now, and this would show where.`
	end

	-- They may have moved or died meanwhile.
	local now = os.clock()
	local host = Characters.Get(player)
	local center = (host or parts).Root.Position
	if host then
		Places.TrustBelow(host)
	end
	local _, heading = (host or parts).Root.CFrame:ToOrientation()
	local look: Look = { Body = body :: Characters.Parts, Set = set, Users = 1 }
	local made = 0
	for _ = 1, count do
		lastId += 1
		local bot: Bot = {
			Id = lastId,
			Name = `{player.DisplayName}'s bot`,
			UserId = player.UserId,
			Maker = options.Maker,
			Level = options.Level,
			Look = look,
			Behavior = options.Behavior,
			Leader = if options.Behavior == "follow" then player else nil,
			Home = center,
			HomeFacing = 0,
			Nature = Mind.NewNature(lastId),
			Plan = { Kind = "stands", Until = 0 },
			Greeted = {},
			Avoids = {},
			Heading = random:NextNumber(0, 2 * math.pi),
			Fails = 0,
			FailsSince = 0,
			WalkedAt = now,
			ReturnsAt = 0,
			GoneSince = 0,
			EndsAt = if options.Seconds then now + options.Seconds else math.huge,
			IsOver = false,
			IsTaken = false,
			IsFrozen = false,
			IsApart = false,
			Health = 0,
			HurtAt = 0,
			ThinksAt = 0,
			Owed = 0,
			Losses = {},
		}
		-- Next to them, not into each other.
		local scale = look.Body.Character:GetScale()
		local function accept(spot: Vector3): boolean
			for _, other in all do
				if other.Legs and (other.Legs.Place - spot).Magnitude < 4 then
					return false
				end
			end
			return true
		end
		local spot: Vector3?, tight: Vector3? =
			Places.Around(center, 4, 9, scale, accept, heading, math.pi * 0.6)
		if not spot then
			spot = Places.Around(center, 4, 25, scale, accept)
		end
		if not spot and not tight then
			spot, tight = Places.Around(center, 2, 12, scale)
		end
		spot = spot or tight
		if not spot then
			-- Better at their feet than not at all, if there is anything to stand on.
			local ground = Places.Below(center, 60)
			spot = if ground and not Places.IsBad(ground) then ground.Position else nil
		end
		if not spot then
			break
		end
		made += 1
		look.Users += 1
		local toward = Legs.AngleOf(center - spot)
		bot.Home, bot.HomeFacing = spot, toward
		-- They have just met.
		bot.Greeted[player.UserId] = now - 60
		table.insert(all, bot)
		embody(bot, spot, toward)
	end
	release(look)
	if made > 0 and not stepping then
		stepping = RunService.PreSimulation:Connect(step)
	end
	if made == 0 then
		return 0, `There is no ground near {player.DisplayName} that a bot could stand on.`
	end
	return made, nil
end

--- Takes bots away: all of them, or those with the look of some people. Those that somebody of a higher level made stay.
--- Returns how many went and how many stay for that.
function Bots.Remove(looks: { Player }?, level: number): (number, number)
	local count, spared = 0, 0
	for _, bot in table.clone(all) do
		local isMeant = looks == nil
		for _, player in looks or {} do
			isMeant = isMeant or player.UserId == bot.UserId
		end
		if isMeant and bot.Level > level then
			spared += 1
		elseif isMeant then
			finish(bot)
			count += 1
		end
	end
	return count, spared
end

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
		if not bot.Copy then
			doing = "Coming back in a moment"
		elseif bot.IsApart then
			doing = "Defeated"
		elseif bot.IsTaken then
			doing = if bot.IsFrozen then "Frozen" else "In the air"
		elseif bot.Behavior == "follow" and bot.Leader then
			doing = `Following {bot.Leader.DisplayName}`
		elseif bot.Behavior == "stay" and bot.Plan.Kind == "stands" then
			doing = "Staying there"
		end
		table.insert(list, {
			Name = bot.Name,
			UserId = bot.UserId,
			Maker = bot.Maker,
			Doing = doing,
			Place = if bot.Legs then bot.Legs.Place else nil,
			EndsAt = bot.EndsAt,
		})
	end
	return list
end

return Bots
