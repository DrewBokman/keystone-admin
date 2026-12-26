--!strict
--[[
	Draws the bots of ;bot. The server has no body of them. It only says where each is and what it does, see Shared/HordeWire,
	and every device shows as many of them as well as it can.

	Params are those of HordeWire. While it runs the server sends more: another Look, ids that are Gone, or a new Epoch, with
	which all of them are gone.

		Book     what is known of each, and where it is between two news
		Levels   who is drawn how, by distance and by what the device can take
		Rig      what an avatar is made of, and the simpler bodies made of the same
		Figure   the simplest of them, for whoever is small on the screen or too many
		Clips    what joints do in an animation, for bodies without an Animator. Walk stands in until that is known
		Gaits    how those move that don't move like people
		Act      which animation it is, and where in it. Ground is how high the feet are. Both are the same for all levels
		Full     a body with an Animator
		Puppet   one without, near, far, a doll or a figure
		Stock    bodies to use again
		Bits     those that fall apart
		Dust     dirt that some of them throw up
		Sight    where others learn who is drawn where, such as the effect Blows

	One loop does it all, right before the physics, where animations have been worked out and joints can still be turned. All bodies
	move with one call. A bot that needs another body keeps the one it has until that is there and Roblox has had some time to put
	clothes on it. One that takes over comes from far away, and Roblox may not draw it at once, so the old one stays with the bot for
	another moment. So none is ever missing, and only a few bodies are made in a frame. A new one gets a figure first, which takes
	the least time, unless it is close. Nothing about how a body looks is changed later, nor is it moved to another parent. Roblox
	would put it together again each time, which is the slowest thing about it.

	Something of the server can hold a bot. Then there is a real body with a tag and the id of the bot, and this one waits out of
	sight while the real one is in the world with its parts.

	The server only sends what is around somebody's character. While their camera is far from there, Focus tells it where to look.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent.Parent.Parent.Client
local Bits = require("@self/Bits")
local Book = require("@self/Book")
local Detail = require("@Features/Capes/Client/Capes/Detail")
local Device = require("@Client/Core/Device")
local Disguise = require("@Shared/Disguise")
local Dust = require("@self/Dust")
local Figure = require("@self/Figure")
local Clips = require("@self/Clips")
local Focus = require("@self/Focus")
local Full = require("@self/Full")
local Ground = require("@self/Ground")
local Kit = require("@self/Kit")
local Levels = require("@self/Levels")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Pace = require("@Features/Capes/Client/Capes/Pace")
local Puppet = require("@self/Puppet")
local Rig = require("@self/Rig")
local Scope = require("@Client/Core/Scope")
local Sight = require("@self/Sight")
local Stock = require("@self/Stock")
local Wire = require("@Features/Bots/Shared/HordeWire")

type Entry = Book.Entry
type Body = Kit.Body

export type News = { Look: Wire.Look?, Gone: { number }?, Epoch: number? }

--- The step of detail that a device starts with while Roblox chooses the graphics quality, and the most it gets then.
type Usual = { Start: number, Most: number }
local COMPUTER: Usual, TOUCH: Usual = { Start = 3, Most = 4 }, { Start = 2, Most = 3 }

--- Seconds between two times at which everybody gets a level, and the least between them when the camera turns away or bots
--- are new.
local ASSIGNS, LEAST_ASSIGNS = 0.25, 0.05
--- How far the camera turns, as the cosine, and moves in studs, before that is needed.
local TURNED, MOVED = 0.97, 10
--- How often one moves in a second, so that all jump by as much on the screen: this divided by the studs to somebody of the usual
--- size who looks as large, on a screen 1080 pixels high. No level moves more often than its own rate, and nobody less often than
--- the second, however small. The last is for a turn that comes a little early.
local SMOOTH, LEAST_SMOOTH, EARLY = 2000, 10, 0.95
local USUAL_TALL = 771
--- How often what nobody sees moves in a second, and how often all others at least, however little time there is.
local UNSEEN_RATE, LEAST_RATE = 5, 5
--- How many bodies of a level can be made in a frame, from figures to full ones, and of all but figures together. Those with layered
--- clothes count as several. How many that waited can be used again for one that is made. No more are begun after so many
--- seconds in one frame. All that is for 60 frames in a second, and for up to so many times as long ones there is that much more.
local MADE, REUSED, MAKING, LONGER = { 20, 6, 3, 2, 1, 6 }, 4, 0.003, 4
local ALL = 6
--- Seconds that a new body waits before anybody sees it, since its clothes come a moment later.
local SETTLES = 0.25
--- Seconds and frames for which the old body of a bot stays where the new one is by now. With hundreds of bots some change their
--- body all the time, and each would blink if the new one weren't drawn at once. Where a body of the server takes over only the
--- frames count, since that one can stand in another way.
local STAYS, STAYS_FRAMES = 0.25, 5
--- Seconds of making bodies in which slow frames say nothing about how many bots a device can draw.
local MAKES = 5
--- Seconds for which one isn't drawn whose look hasn't arrived yet. After that it is gray.
local LOOKLESS = 0.4
--- Seconds for which a new one that is large on the screen waits for the body that it should have, before it takes a simpler one.
local PATIENCE = 0.6
--- Seconds between two frames from which on this device was asleep, such as a phone with another app in front.
local ASLEEP = 2
--- Bodies between two looks at the clock.
local CLOCKED = 16
--- Seconds between two times at which what is old is taken away.
local TIDIES = 1
--- The most frames in a second that count as smooth, the share of that below which the bots are too much however even they are, and
--- how much of what was possible is forgotten in a second, since something else may be the reason.
local SMOOTH_RATE, HEAVY, FORGETS = 60, 0.65, 0.005

--- A body of the server, the id of the bot that it stands for, where its root was in the last frame, and whether its parts are there.
--- Roblox can take those away and bring them back while the body stays.
type Real = { Id: number, Root: BasePart?, Place: Vector3?, IsThere: boolean }

--- A body that is about to take over, since when that has been, and whether it is in step.
type Warming = { Entry: Entry, Body: Body, Since: number, IsInStep: boolean }

--- A body that another one took over from, since when, and how many frames ago.
type Leaving = { Entry: Entry, Body: Body, Since: number, Frames: number }

--- One that a body of the server took over from, and how many frames ago.
type Covered = { Entry: Entry, Body: Body, Frames: number }

local FIGURE, DOLL, FAR, FULL = Rig.FIGURE, Rig.DOLL, Rig.FAR, Rig.FULL
--- By level, what the MicroProfiler shows.
local LABELS = { "KeystoneBots figures", "KeystoneBots dolls", "KeystoneBots far", "KeystoneBots near" }
local BROKEN = Wire.Pose.Broken

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

return function(params: Wire.Params): (() -> (), (news: News) -> ())
	local scope = Scope.new()
	local folder: Folder = New(scope, "Folder", { Name = "KeystoneBots", Parent = Workspace })
	-- What the server sends to everybody lies next to the modules.
	local shared = Client.Parent
	local stock = Stock.new(folder, function()
		return shared:FindFirstChild(params.Bodies)
	end)
	local book = Book.new(params.Epoch)
	--- Those that have a body, by its level.
	local shown: { { Entry } } = { {}, {}, {}, {}, {} }
	local raise, dusty = Dust(scope, folder), { shown[FULL], shown[Rig.NEAR] }
	--- Those that need another body, the nearest first, how many, and those that are about to take over.
	local queue: { Entry }, queued = {}, 0
	local warming: { Warming } = {}
	--- Those that somebody else took over from, and those that a body of the server just did.
	local leaving: { Leaving } = {}
	local covered: { Covered } = {}
	--- What is moved at the end of a frame, where to, how many of those there are, and how many times that happened.
	local parts: { BasePart }, frames: { CFrame }, moved, flushes = {}, {}, 0, 1
	local state, load = Levels.NewState(), Levels.NewLoad()
	local usual = if isTouch() then TOUCH else COMPUTER
	--- What the smoothness of the game allows, and the quality that the player asked for when that began.
	local pace, asked = Pace.New(usual.Start), 0
	--- By level, where the next turn begins and how many are due.
	local cursors, due = { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 }
	--- The current second and its frames, and the most frames that there were in one lately.
	local second, inSecond, possible = 0, 0, 0
	--- When there began to be bodies to make, or nil.
	local makesSince: number? = nil
	--- The place in the list of the bot whose body was looked at last, see replaceBroken.
	local checked = 0
	--- When everybody got a level last, and from where the camera saw them.
	local assignedAt, tidiedAt = -math.huge, 0
	--- When the last frame was.
	local steppedAt = os.clock()
	--- Tells the server when this camera is far from where it thinks that somebody looks from, and says what is within reach.
	local tellFocus, getFocus = Focus(scope)
	local seenFrom = CFrame.identity
	--- The bodies of the server.
	local real: { [Instance]: Real } = {}

	--- What this device can take now. Whoever asked for a quality gets that, but not when the game gets slow with it.
	local function getDetails(): Levels.Step
		return (if isTouch() then Levels.Touch else Levels.Computer)[pace.Step]
	end
	--- The tables for this moment, which only change between two frames.
	local details = getDetails()

	--- Notes how long a frame took, for that.
	local function watchPace(delta: number, now: number)
		second += delta
		inSecond += 1
		if not Device.Focused:get() then
			second, inSecond = 0, 0
		elseif second >= 1 then
			possible = math.clamp(inSecond / second, possible * (1 - FORGETS), SMOOTH_RATE)
			second, inSecond = 0, 0
		end
		local quality = Device.Quality:get()
		local start, most = usual.Start, usual.Most
		if quality ~= 0 then
			start = Detail.GetStep()
			most = start
		end
		if quality ~= asked then
			asked = quality
			pace = Pace.New(start)
		end
		if queued == 0 and #warming == 0 then
			makesSince = nil
		else
			makesSince = makesSince or now
		end
		if not Device.Focused:get() or makesSince and now - makesSince < MAKES then
			-- Roblox draws less often without focus, and making bodies is soon over.
			Pace.Skip(pace)
		else
			-- Few but even frames can be a limit that the player wants, but not when there were more a moment ago.
			Pace.Note(pace, delta, start, most, possible * HEAVY)
		end
		details = getDetails()
	end

	----------------------------------------------------------------------------------- moving bodies

	--- Notes where a body goes. Of several places in one frame the last one counts.
	local function put(body: Body, frame: CFrame)
		body.At = frame
		local shape: Figure.Shape? = body.Shape
		if shape then
			local own, places = shape.Parts, shape.Places
			if body.Flush ~= flushes then
				body.Flush, body.Place = flushes, moved + 1
				for index, part in own do
					parts[moved + index] = part
				end
				moved += #own
			end
			local before = body.Place - 1
			for index, place in places do
				frames[before + index] = frame * place
			end
			return
		end
		if body.Flush ~= flushes then
			moved += 1
			body.Flush, body.Place = flushes, moved
			parts[moved] = body.Root
		end
		frames[body.Place] = frame
	end
	local function hide(body: Body)
		put(body, body.Away)
	end
	--- Moves everything that was noted since the last time.
	local function flush()
		for index = #parts, moved + 1, -1 do
			parts[index], frames[index] = nil :: any, nil :: any
		end
		if moved > 0 then
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end
		moved = 0
		flushes += 1
	end

	--- Where the root of a bot is at this moment. The same for every body of its look, while a gray one has legs of its own.
	local function frameOf(entry: Entry, body: Body, now: number): CFrame
		local look = body.Look
		local foot, scale = if look then look.Foot else 3, if look then look.Scale else 1
		local height = entry.Y + Wire.RootOver(foot, scale, entry.Lean) + entry.Ground
		local flinch = if entry.Lean == 0 then Sight.LeanOf(entry, now) else 0
		if flinch ~= 0 then
			-- Around the feet, which stay where they are.
			local feet = height - foot
			return CFrame.fromOrientation(flinch, entry.Facing, 0) * CFrame.new(0, foot, 0)
				+ Vector3.new(entry.X, feet, entry.Z)
		end
		return CFrame.fromOrientation(entry.Lean, entry.Facing, 0) + Vector3.new(entry.X, height, entry.Z)
	end

	--- Shows a bot as it is at this moment.
	local function draw(entry: Entry, body: Body, now: number, isAtOnce: boolean)
		local wasStill = entry.IsStill and not isAtOnce
		Book.Ease(entry, now)
		local isFlinching = Sight.IsFlinching(entry, now)
		if wasStill and body.IsAtRest and entry.IsStill and not isFlinching then
			body.ShownAt = now
			return
		end
		local hasMoved = if body.IsAnimated
			then Full.Show(body, entry, now, isAtOnce)
			else Puppet.Show(body, entry, now, isAtOnce, 1 / details.Kinds[body.Level].Limbs)
		if entry.IsReal then
			if isAtOnce then
				hide(body)
			end
		elseif not wasStill or hasMoved or isFlinching then
			put(body, frameOf(entry, body, now))
		end
	end

	----------------------------------------------------------------------------------- who has which

	--- Takes the body of a bot, which has none then.
	local function release(entry: Entry): Body?
		local body: Body? = entry.Body
		if not body then
			return nil
		end
		local list = shown[body.Level]
		local last = list[#list]
		list[entry.Slot], last.Slot = last, entry.Slot
		list[#list] = nil
		entry.Body, entry.Level, entry.Slot = nil, 0, 0
		body.IsLeaving = false
		return body
	end

	local function putAway(body: Body)
		body.IsLeaving = false
		hide(body)
		Stock.Give(stock, body)
	end

	--- Takes those away that stayed long enough, or whose bot isn't there any more, and moves the others with it. IsAll is for a bot
	--- that has to be out of sight at once.
	local function finishLeaving(now: number, isAll: Entry?)
		local left = 0
		for _, one in leaving do
			local entry, body = one.Entry, one.Body
			local isOver = isAll == entry
				or entry.IsReal
				or entry.Pose == BROKEN
				or not entry.Body
				or book.ById[entry.Id] ~= entry
				or one.Frames >= STAYS_FRAMES and now - one.Since >= STAYS
			if isOver then
				putAway(body)
				continue
			end
			if not isAll then
				one.Frames += 1
				-- As the new one was drawn last, so that they look like one.
				if body.IsAnimated then
					Full.Show(body, entry, entry.EasedAt, false)
				else
					Puppet.Show(body, entry, entry.EasedAt, true, 0)
				end
				local new: Body = entry.Body
				put(body, if new.Look == body.Look then new.At else frameOf(entry, body, entry.EasedAt))
			end
			left += 1
			leaving[left] = one
		end
		for index = #leaving, left + 1, -1 do
			leaving[index] = nil
		end
	end

	--- Hides those for which there has been a body of the server for long enough, and lets the others go where that goes.
	local function finishCovered()
		local left = 0
		for _, one in covered do
			local entry, body = one.Entry, one.Body
			if entry.Body ~= body or not entry.IsReal then
				-- It has another one by now, or is seen again.
				continue
			end
			for _, held in real do
				if held.Id == entry.Id and held.IsThere and held.Root then
					put(body, held.Root.CFrame)
				end
			end
			one.Frames += 1
			if one.Frames >= STAYS_FRAMES then
				body.IsLeaving = false
				hide(body)
				continue
			end
			left += 1
			covered[left] = one
		end
		for index = #covered, left + 1, -1 do
			covered[index] = nil
		end
	end

	--- Gives a bot another body, in one moment.
	local function wear(entry: Entry, body: Body, now: number)
		local old = release(entry)
		if old then
			if old.IsAnimated then
				Full.Leave(old, entry)
			end
			if entry.IsReal then
				putAway(old)
			else
				old.IsLeaving = true
				table.insert(leaving, { Entry = entry, Body = old, Since = now, Frames = 0 })
			end
			-- Its feet go on from there too, instead of making up for the time since they were last seen to.
			entry.GroundSeen = now
			Book.Ease(entry, now)
			Book.Rejoin(entry, now)
		end
		local list = shown[body.Level]
		table.insert(list, entry)
		entry.Body, entry.Level, entry.Slot, entry.LevelSince = body, body.Level, #list, now
		entry.IsStale = not Stock.Fits(stock, entry.Look, body)
		-- From how high it stands, since a tall avatar has the same scale as a small one.
		entry.Scale = if body.Look then body.Look.Foot / 3 else 1
		if body.IsAnimated then
			Full.SetCrowded(body, not state.AreFew)
		end
		draw(entry, body, now, true)
	end

	--- Finds a body of a level for a bot, one that waits or a new one. Points are what may still be made in this frame, or nil when
	--- it has to be.
	local function find(entry: Entry, level: number, now: number, points: { number }?): Body?
		local counted = if level == FIGURE then FIGURE else ALL
		if points and (points[level] <= 0 or points[counted] <= 0) then
			return nil
		end
		local body, cost = Stock.Take(stock, entry.Look, level), 1 / REUSED
		if not body then
			body, cost = Stock.Make(stock, entry.Look, level, details, now)
		end
		if body and points then
			points[level] -= cost
			points[counted] -= if counted == level then 0 else cost
		end
		return body
	end

	--- Gets a body ready that a bot gets as soon as it can be seen.
	local function warm(entry: Entry, body: Body, now: number)
		entry.Coming = body
		table.insert(warming, { Entry = entry, Body = body, Since = now, IsInStep = false })
		if body.IsAnimated then
			Full.Wake(body, true)
			Full.Follow(body, entry)
			Full.Show(body, entry, now, true)
		end
	end

	--- Whether a body that nobody has seen can be seen by now.
	local function hasSettled(body: Body, now: number): boolean
		return body.IsPlain or now - body.MadeAt >= SETTLES
	end

	--- Gives a bot without a body something for now when it can't have the right one soon: a figure in gray, or all of it gray as
	--- long as nobody knows its look.
	local function standIn(entry: Entry, now: number, points: { number }?)
		local body = Stock.StandIn(stock, entry.Look, now)
		if not body and not Stock.IsReady(stock, entry.Look) then
			body = Stock.TakeGray(stock, now)
		end
		if body then
			if points then
				points[FIGURE] -= 1
			end
			wear(entry, body, now)
		end
	end

	--- Gives a bot the best that there is right now up to a level. Returns whether it is what it should be, or will be.
	local function improve(entry: Entry, level: number, now: number, points: { number }?): boolean
		if Stock.IsWhole(stock, entry.Look) then
			-- No figure looks like it.
			entry.IsWhole = true
			if level < DOLL then
				entry.Want, level = DOLL, DOLL
			end
		end
		-- One that is close can wait for a moment, but not for long, however busy this device is.
		local isPatient = points ~= nil and level >= FAR and now - entry.FirstAt < PATIENCE
		if points and entry.Coming and (entry.Body or isPatient or entry.Coming.Level < FAR) then
			return true
		end
		for lower = level, FIGURE, -1 do
			if lower == entry.Level and not entry.IsStale then
				return false
			elseif isPatient and lower < level and not entry.Body then
				return false
			end
			if lower == FIGURE and entry.IsWhole then
				break
			end
			local body = find(entry, lower, now, points)
			if body and points and not entry.Coming and (body.IsAnimated or not hasSettled(body, now)) then
				warm(entry, body, now)
				return lower == level
			elseif body then
				wear(entry, body, now)
				return lower == level
			elseif entry.Body then
				-- What it has does until the right one can be made.
				return false
			end
		end
		-- Without a look it waits a moment, since that is usually on its way.
		if not entry.Body and (not points or now - entry.FirstAt >= LOOKLESS) then
			standIn(entry, now, points)
		end
		return false
	end

	--- Lets bodies take over that can be seen by now.
	local function finishWarming(now: number)
		local left = 0
		for _, one in warming do
			local entry, body = one.Entry, one.Body
			local isFull = body.IsAnimated
			local isWanted = entry.Want > 0
				and entry.Pose ~= BROKEN
				and book.ById[entry.Id] == entry
				and Stock.Fits(stock, entry.Look, body)
				and Kit.IsWhole(body)
			-- Something else may be needed by now, or be there already. Whoever has nothing takes it anyway.
			if
				isWanted
				and entry.Body
				and not entry.IsStale
				and (entry.Want ~= body.Level or entry.Level == body.Level)
			then
				isWanted = false
			end
			if isWanted and not one.IsInStep then
				local isReady = hasSettled(body, now) and (not isFull or Full.IsReady(body, one.Since, now))
				one.IsInStep = isReady
				if isReady and isFull then
					Full.Follow(body, entry)
				end
				if isFull then
					Full.Show(body, entry, now, false)
				end
				if isFull or not isReady then
					-- A full one is worked out once more before it is seen.
					left += 1
					warming[left] = one
					continue
				end
			end
			entry.Coming = nil
			if isFull then
				Full.Wake(body, false)
			end
			if isWanted then
				wear(entry, body, now)
			else
				putAway(body)
			end
		end
		for index = #warming, left + 1, -1 do
			warming[index] = nil
		end
	end

	--- Gives everybody a level, and notes who needs another body for that. Whoever comes into view is drawn as they are by now,
	--- if that takes no longer than until ends.
	local function assign(now: number, ends: number)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		seenFrom, assignedAt, book.HasNew = camera.CFrame, now, false
		local place, look, size = seenFrom.Position, seenFrom.LookVector, camera.ViewportSize
		local up = math.tan(math.rad(camera.FieldOfView) / 2)
		local side = up * size.X / math.max(size.Y, 1)
		local wereFew = state.AreFew
		queued = Levels.Assign(state, book.List, {
			X = place.X,
			Y = place.Y,
			Z = place.Z,
			LookX = look.X,
			LookY = look.Y,
			LookZ = look.Z,
			Edge = 1 / math.sqrt(1 + up * up + side * side),
			Tall = size.Y / (2 * up),
		}, details, load.Share, now, queue)
		if state.AreFew ~= wereFew then
			for _, entry in shown[FULL] do
				if entry.Body.IsAnimated then
					Full.SetCrowded(entry.Body, wereFew)
				end
			end
		end
		for index, entry in book.List do
			if entry.ComesIntoView and entry.Body and entry.Level < FULL then
				draw(entry, entry.Body, now, false)
			end
			if index % CLOCKED == 0 and os.clock() > ends then
				break
			end
		end
	end

	--- Changes some of the bodies that aren't what they should be, first of those that have none. Delta is how long a frame takes.
	local function change(now: number, delta: number)
		if queued == 0 then
			return
		end
		local more = math.clamp(delta * SMOOTH_RATE, 1, LONGER)
		local points = table.clone(MADE)
		for index, one in points do
			points[index] = one * more
		end
		local ends = os.clock() + MAKING * more
		for index = 1, queued do
			local entry = queue[index]
			if not entry.Body and entry.Want > 0 and book.ById[entry.Id] == entry then
				improve(entry, entry.Want, now, points)
				if points[FIGURE] <= 0 or os.clock() > ends then
					break
				end
			end
		end
		local left = 0
		for index = 1, queued do
			local entry = queue[index]
			if book.ById[entry.Id] ~= entry or entry.Want == entry.Level and not entry.IsStale then
				continue
			elseif entry.Want == 0 then
				local body = release(entry)
				entry.IsStale = false
				if body then
					putAway(body)
				end
				continue
			end
			local isOver = points[ALL] <= 0 and points[FIGURE] <= 0 or os.clock() > ends
			if isOver or not entry.Body or not improve(entry, entry.Want, now, points) then
				left += 1
				queue[left] = entry
			end
		end
		for index = left + 1, queued do
			queue[index] = nil :: any
		end
		queued = left
	end

	--- Lets those fall apart that just did.
	local bits = Bits(putAway, put)
	local function shatter(now: number)
		for _, entry in book.Broken do
			local body: Body? = entry.Body
			if not body or book.ById[entry.Id] ~= entry or entry.Pose ~= BROKEN then
				continue
			end
			if body.IsAnimated and bits.CanFly() then
				local puppet = find(entry, Rig.NEAR, now)
				if puppet then
					wear(entry, puppet, now)
					body = puppet
				end
			end
			local frame = frameOf(entry, body :: Body, now)
			release(entry)
			local speed = Vector3.new(entry.VelocityX, entry.VelocityY, entry.VelocityZ)
			if entry.IsReal or not bits.Break(body :: Body, frame, speed, now) then
				putAway(body :: Body)
			end
		end
		table.clear(book.Broken)
	end

	------------------------------------------------------------------------------------- in a frame

	--- Moves some of a level on, those whose turn it is, until there is no time left. Room is the studs away at which one moves once
	--- in a second.
	local function takeTurns(
		level: number,
		rate: number,
		room: number,
		now: number,
		delta: number,
		ends: number
	)
		local list = shown[level]
		local count = #list
		local left = math.min(due[level] + count * rate * delta, count)
		local least = count * LEAST_RATE * delta
		local cursor, done = cursors[level], 0
		while left >= 1 do
			left -= 1
			done += 1
			cursor = cursor % count + 1
			local entry = list[cursor]
			-- Not since it was last worked out, which news do as well.
			local passed = now - entry.Body.ShownAt
			local waits = if entry.IsSeen
				then math.min(entry.Ring / room, 1 / LEAST_SMOOTH)
				else 1 / UNSEEN_RATE
			if passed >= waits * EARLY then
				draw(entry, entry.Body, now, false)
			end
			if done % CLOCKED == 0 and done >= least and os.clock() > ends then
				break
			end
		end
		cursors[level], due[level] = cursor, left
	end

	--- Whether a body of the server that has its parts stands for a bot.
	local function isHeld(id: number): boolean
		for _, one in real do
			if one.Id == id and one.IsThere then
				return true
			end
		end
		return false
	end

	--- Hides or shows a bot, for which the server has a body or not any more. To show it can't wait for the next frame, or there would
	--- be none, and it stays for a moment where that body is before it is hidden. Place is where the root of the real one was last,
	--- since news of that can be late.
	local function setReal(id: number, isReal: boolean, place: Vector3?)
		local entry = book.ById[id]
		if not entry or entry.IsReal == isReal then
			return
		end
		entry.IsReal = isReal
		local now = os.clock()
		if place then
			local known = stock.Looks[entry.Look]
			local foot, scale = if known then known.Look.Foot else 3, if known then known.Look.Scale else 1
			Book.PutAt(entry, now, place.X, place.Y - Wire.RootOver(foot, scale, entry.ToLean), place.Z)
		else
			Book.Snap(entry, now)
		end
		if isReal then
			finishLeaving(now, entry)
			local body: Body? = entry.Body
			if body then
				-- That one was made in this moment too.
				body.IsLeaving = true
				table.insert(covered, { Entry = entry, Body = body, Frames = 0 })
			end
		elseif entry.Body then
			entry.Body.IsLeaving = false
			draw(entry, entry.Body, now, true)
		elseif entry.Pose ~= BROKEN and entry.Want > 0 then
			improve(entry, entry.Want, now)
		end
		flush()
	end

	--- Looks for real bodies whose parts have come or gone.
	local function watchReal()
		for body, one in real do
			local root = one.Root
			if not root or root.Parent ~= body then
				root = body:FindFirstChild("HumanoidRootPart") :: BasePart?
				one.Root = root
			end
			local isThere = root ~= nil and body:FindFirstChild("Head") ~= nil
			if root then
				one.Place = root.Position
			end
			if isThere ~= one.IsThere then
				one.IsThere = isThere
				setReal(one.Id, isThere or isHeld(one.Id), if isThere then nil else one.Place)
			end
		end
	end

	--- Drops the body of a bot that something destroyed, and gives the bot another one.
	local function replace(entry: Entry, body: Body, now: number)
		release(entry)
		Stock.Lose(stock, body)
		improve(entry, math.max(entry.Want, FIGURE), now)
	end
	--- Looks for bodies that are gone. That some of its parts are takes longer to find out, so in each frame that is only asked of so
	--- many that all of them are once in a second or so.
	local function replaceLost(now: number)
		for _, entry in book.List do
			local body: Body? = entry.Body
			if body and (body.Root.Parent == nil or body.Instance.Parent == nil) then
				replace(entry, body, now)
			end
		end
	end
	local function replaceBroken(now: number, delta: number)
		local list = book.List
		for _ = 1, math.min(math.ceil(#list * delta / TIDIES), #list) do
			checked = checked % #list + 1
			local entry = list[checked]
			local body: Body? = entry.Body
			if body and not Kit.IsWhole(body) then
				replace(entry, body, now)
			end
		end
	end

	local function step(delta: number)
		if
			#book.List == 0
			and bits.Count() == 0
			and #warming == 0
			and #leaving == 0
			and #covered == 0
			and moved == 0
		then
			return
		end
		local now = os.clock()
		watchReal()
		watchPace(delta, now)

		-- Making bodies isn't counted as time, since there are few in a frame, and fewer bots wouldn't change that.
		debug.profilebegin("KeystoneBots bodies")
		shatter(now)
		finishWarming(now)
		change(now, delta)
		replaceBroken(now, delta)
		Clips.Step(stock.Clips, now)
		debug.profileend()

		local begun = os.clock()
		local ends = begun + details.Budget
		debug.profilebegin("KeystoneBots levels")
		local camera = Workspace.CurrentCamera
		local since = now - assignedAt
		if
			since >= ASSIGNS
			or since >= LEAST_ASSIGNS
				and (book.HasNew or camera ~= nil and (camera.CFrame.LookVector:Dot(seenFrom.LookVector) < TURNED or (
					camera.CFrame.Position - seenFrom.Position
				).Magnitude > MOVED))
		then
			replaceLost(now)
			assign(now, ends)
		end
		debug.profileend()

		debug.profilebegin("KeystoneBots full")
		for _, entry in shown[FULL] do
			draw(entry, entry.Body, now, false)
		end
		debug.profileend()
		local room = SMOOTH
		if camera then
			room *= camera.ViewportSize.Y / (2 * math.tan(math.rad(camera.FieldOfView) / 2)) / USUAL_TALL
		end
		for level = FULL - 1, 1, -1 do
			debug.profilebegin(LABELS[level])
			takeTurns(level, details.Kinds[level].Rate, room, now, delta, ends)
			debug.profileend()
		end
		finishLeaving(now)
		finishCovered()
		bits.Step(now)
		if pace.Step > 1 then
			raise(dusty, stock.Looks, now)
		end
		debug.profilebegin("KeystoneBots move")
		flush()
		debug.profileend()
		Levels.Measure(load, details, os.clock() - begun, delta)
	end

	--- What rays for the ground pass through: whoever could walk there.
	local function noteCharacters()
		local characters: { Instance } = { folder }
		for body in real do
			table.insert(characters, body)
		end
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(characters, player.Character)
			end
		end
		Ground.Rays.FilterDescendantsInstances = characters
	end

	--- Takes the bodies of some that are gone.
	local function forget(gone: { Entry })
		for _, entry in gone do
			local body = release(entry)
			if body then
				putAway(body)
			end
		end
	end

	local function tidy()
		forget(Book.Tidy(book, os.clock(), getFocus()))
		local uses: { [number]: number } = {}
		for _, entry in book.List do
			uses[entry.Look] = (uses[entry.Look] or 0) + 1
		end
		Stock.Tidy(stock, uses, details, os.clock())
		Stock.Trim(stock, details, os.clock())
		noteCharacters()
	end

	------------------------------------------------------------------------------------- what comes

	--- Begins with none again, unless that epoch is an earlier one. Messages can overtake each other.
	local function restart(epoch: number)
		local ahead = (epoch - book.Epoch) % 256
		if ahead == 0 or ahead >= 128 then
			return
		end
		forget(book.List)
		book = Book.new(epoch)
		queued = 0
		flush()
	end

	local function read(packet: buffer)
		debug.profilebegin("KeystoneBots read")
		local epoch = Wire.Head(packet)
		if epoch then
			-- It can come before the message that all of the earlier ones are gone.
			restart(epoch)
		end
		Book.Read(book, packet, os.clock())
		if book.HasNew then
			for _, one in real do
				local entry = book.ById[one.Id]
				if entry and one.IsThere then
					entry.IsReal = true
				end
			end
		end
		debug.profileend()
	end

	local function receive(news: News)
		if news.Epoch then
			restart(news.Epoch)
		end
		if news.Look and Stock.SetLook(stock, news.Look) then
			for _, entry in book.List do
				if entry.Look == news.Look.Index then
					entry.IsStale, entry.IsWhole = true, false
				end
			end
		end
		if news.Gone then
			forget(Book.Forget(book, news.Gone, os.clock()))
			flush()
		end
	end

	local function onReal(body: Instance)
		local id = body:GetAttribute(Disguise.Get("Bot"))
		if type(id) == "number" then
			local root = body:FindFirstChild("HumanoidRootPart") :: BasePart?
			local isThere = root ~= nil and body:FindFirstChild("Head") ~= nil
			real[body] = { Id = id, Root = root, IsThere = isThere }
			if isThere then
				setReal(id, true)
			end
		end
	end
	local function onRealGone(body: Instance)
		local gone = real[body]
		real[body] = nil
		if gone and gone.IsThere and not isHeld(gone.Id) then
			setReal(gone.Id, false, gone.Place)
		end
	end

	noteCharacters()
	for _, look in params.Looks do
		Stock.SetLook(stock, look)
	end
	local tag = Disguise.Get("KeystoneBody")
	scope:Connect(CollectionService:GetInstanceAddedSignal(tag), onReal)
	scope:Connect(CollectionService:GetInstanceRemovedSignal(tag), onRealGone)
	for _, body in CollectionService:GetTagged(tag) do
		onReal(body)
	end
	scope:Add(Sight.Open(function(id)
		return book.ById[id]
	end))
	scope:Add(Net.OnStream(read))
	scope:Connect(RunService.PreSimulation, function(delta: number)
		local now = os.clock()
		if now - steppedAt > ASLEEP then
			-- What the server said meanwhile may still be on its way.
			Book.Forgive(book, now - steppedAt)
		end
		steppedAt = now
		if now - tidiedAt >= TIDIES then
			tidiedAt = now
			tidy()
		end
		tellFocus(now)
		step(delta)
	end)

	return function()
		scope:Destroy()
		Stock.Clear(stock)
	end, receive
end
