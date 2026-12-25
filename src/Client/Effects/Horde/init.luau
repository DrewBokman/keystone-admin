--!strict
--[[
	Draws the bots of ;bot. The server has no body of them. It only says where each is and what it does, see Shared/HordeWire,
	and every device shows as many of them as well as it can.

	Params are those of HordeWire. While it runs the server sends more: another Look, ids that are Gone, or a new Epoch, with
	which all of them are gone.

		Book     what is known of each, and where it is between two news
		Levels   who is drawn how, by distance and by what the device can take
		Stock    bodies to use again: Full with animations, Figure of six parts, Speck of three
		Bits     those that fall apart

	One loop does it all, right before the physics, where animations have been worked out and joints can still be turned. All bodies
	move with one call. A bot that needs another body keeps the one it has until that is there. So none is ever missing, and only
	a few bodies are made in a frame.

	Something of the server can hold a bot. Then there is a real body with a tag and the id of the bot, and this one waits out of
	sight while the real one is in the world.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Bits = require(script.Bits)
local Book = require(script.Book)
local Detail = require(Client.Capes.Detail)
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Figure = require(script.Figure)
local Full = require(script.Full)
local Kit = require(script.Kit)
local Levels = require(script.Levels)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Pace = require(Client.Capes.Pace)
local Scope = require(Client.Core.Scope)
local Speck = require(script.Speck)
local Stock = require(script.Stock)
local Wire = require(Client.Parent.Shared.HordeWire)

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
--- Half the height of what a camera sees that isn't zoomed in, one stud away.
local USUAL_VIEW = math.tan(math.rad(70) / 2)
--- How often specks move in a second, near by and farther than so many studs away.
local SPECK_RATE, FAR_RATE, FAR = 20, 10, 150
--- How often what nobody sees moves in a second, and how often all others at least, however little time there is.
local UNSEEN_RATE, LEAST_RATE = 5, 5
--- How many bodies of a level can be made in a frame, from specks to full ones, and how many that waited can be used again for one
--- that is made.
local MADE, REUSED = { 20, 4, 1 }, 4
--- How high a walking speck bounces in studs, how fast, and from which speed on.
local BOUNCE, STEPS, STROLLS = 0.3, 8, 2
--- Seconds for which one isn't drawn whose look hasn't arrived yet. After that it is gray.
local LOOKLESS = 0.4
--- Seconds for which a new one waits for the body that it should have, before it takes a simpler one.
local PATIENCE = 0.35
--- Bodies between two looks at the clock.
local CLOCKED = 16
--- Seconds between two times at which what is old is taken away.
local TIDIES = 1

--- A body of the server, the id of the bot that it stands for, and where its root was in the last frame.
type Real = { Id: number, Root: BasePart?, Place: Vector3? }

local SHOW: { (body: Body, entry: Entry, now: number, isAtOnce: boolean) -> boolean } =
	{ Speck.Show, Figure.Show, Full.Show }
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
	local shown: { { Entry } } = { {}, {}, {} }
	--- Those that need another body, the nearest first, how many, and the full ones that are about to take over.
	local queue: { Entry }, queued = {}, 0
	local warming: { { Entry: Entry, Body: Body } } = {}
	--- What is moved at the end of a frame, where to, how many of those there are, and how many times that happened.
	local parts: { BasePart }, frames: { CFrame }, moved, flushes = {}, {}, 0, 1
	local state, load = Levels.NewState(), Levels.NewLoad()
	local usual = if isTouch() then TOUCH else COMPUTER
	local pace = Pace.New(usual.Start)
	--- By level, where the next turn begins and how many are due.
	local cursors, due = { 0, 0, 0 }, { 0, 0, 0 }
	--- When everybody got a level last, and from where the camera saw them.
	local assignedAt, tidiedAt = -math.huge, 0
	local seenFrom = CFrame.identity
	--- The bodies of the server.
	local real: { [Instance]: Real } = {}

	--- What this device can take now.
	local function getDetails(): Levels.Step
		local step = if Device.Quality:get() ~= 0 then Detail.GetStep() else pace.Step
		return (if isTouch() then Levels.Touch else Levels.Computer)[step]
	end

	----------------------------------------------------------------------------------- moving bodies

	--- Notes where the parts of a body go. Of several places in one frame the last one counts.
	local function put(body: Body, frame: CFrame, isAway: boolean)
		local first = if body.Flush == flushes then body.First else moved
		if first == moved then
			moved += #body.Parts
			body.Flush, body.First = flushes, first
		end
		for index, part in body.Parts do
			parts[first + index] = part
			frames[first + index] = if isAway then frame else frame * body.Offsets[index]
		end
	end
	local function hide(body: Body)
		put(body, body.Away, true)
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

	--- Where the root of a bot is at this moment.
	local function frameOf(entry: Entry, body: Body, now: number): CFrame
		local look = body.Look
		local foot, scale = if look then look.Foot else Figure.FOOT, if look then look.Scale else 1
		local height = entry.Y + Wire.RootOver(foot, scale, entry.Lean)
		if body.Level == 3 then
			height += body.Own.Ground
		elseif body.Level == 1 and entry.Speed > STROLLS then
			-- It has no limbs to swing, so only this tells that it walks.
			height += BOUNCE * scale * math.abs(math.sin(now * STEPS + entry.Id))
		end
		return CFrame.fromOrientation(entry.Lean, entry.Facing, 0) + Vector3.new(entry.X, height, entry.Z)
	end

	--- Shows a bot as it is at this moment.
	local function draw(entry: Entry, body: Body, now: number, isAtOnce: boolean)
		local wasStill = entry.IsStill and not isAtOnce
		Book.Ease(entry, now)
		if wasStill and body.Level == 1 then
			return
		end
		local hasMoved = SHOW[body.Level](body, entry, now, isAtOnce)
		if entry.IsReal then
			if isAtOnce then
				hide(body)
			end
		elseif not wasStill or hasMoved then
			put(body, frameOf(entry, body, now), false)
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
		return body
	end

	local function putAway(body: Body)
		hide(body)
		Stock.Give(stock, body)
	end

	--- Gives a bot another body, in one moment.
	local function wear(entry: Entry, body: Body, now: number)
		local old = release(entry)
		if old then
			putAway(old)
			Book.Ease(entry, now)
			Book.Rejoin(entry, now)
		end
		local list = shown[body.Level]
		table.insert(list, entry)
		entry.Body, entry.Level, entry.Slot, entry.LevelSince = body, body.Level, #list, now
		entry.IsStale = not Stock.Fits(stock, entry.Look, body)
		if body.Level == 3 then
			Full.SetCrowded(body, not state.AreFew)
		end
		draw(entry, body, now, true)
	end

	--- Finds a body of a level for a bot, one that waits or a new one. Points are what may still be made in this frame, or nil when
	--- it has to be.
	local function find(entry: Entry, level: number, now: number, points: { number }?): Body?
		if points and points[level] <= 0 then
			return nil
		end
		local body, cost = Stock.Take(stock, entry.Look, level), 1 / REUSED
		if not body then
			body, cost = Stock.Make(stock, entry.Look, level, getDetails(), now), 1
		end
		if body and points then
			points[level] -= cost
		end
		return body
	end

	--- Gives a bot the best that there is right now up to a level. Returns whether it is what it should be.
	local function improve(entry: Entry, level: number, now: number, points: { number }?): boolean
		for lower = level, 1, -1 do
			if lower == entry.Level and not entry.IsStale then
				return false
			elseif points and lower < level and not entry.Body and now - entry.FirstAt < PATIENCE then
				return false
			end
			local body = find(entry, lower, now, points)
			if body and lower == 3 and points then
				-- Its animations start one frame before it is seen.
				Full.Wake(body, true)
				Full.Show(body, entry, now, true)
				table.insert(warming, { Entry = entry, Body = body })
				return true
			elseif body then
				wear(entry, body, now)
				return lower == level
			elseif entry.Body then
				-- What it has does until the right one can be made.
				return false
			end
		end
		-- Without a look it waits a moment, since that is usually on its way. With one it only has to wait for its turn.
		local isForNow = points ~= nil and (now - entry.FirstAt < LOOKLESS or points[1] <= 0)
		if isForNow or Stock.IsReady(stock, entry.Look) then
			return false
		end
		local gray = Stock.TakeGray(stock, getDetails())
		if gray then
			wear(entry, gray, now)
		end
		if points then
			points[1] -= 1
		end
		return false
	end

	--- Lets full bodies take over that have been ready for a frame.
	local function finishWarming(now: number)
		for index = #warming, 1, -1 do
			local entry, body = warming[index].Entry, warming[index].Body
			warming[index] = nil
			Full.Wake(body, false)
			local isWanted = entry.Want == 3 and book.ById[entry.Id] == entry
			if isWanted and entry.Pose ~= BROKEN and Stock.Fits(stock, entry.Look, body) then
				wear(entry, body, now)
			else
				putAway(body)
			end
		end
	end

	--- Gives everybody a level, and notes who needs another body for that. Whoever comes into view is drawn as they are by now,
	--- if that takes no longer than until ends.
	local function assign(now: number, details: Levels.Step, ends: number)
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
			Zoom = math.min(up / USUAL_VIEW, 1),
		}, details, load.Share, now, queue)
		if state.AreFew ~= wereFew then
			for _, entry in shown[3] do
				Full.SetCrowded(entry.Body, wereFew)
			end
		end
		for index, entry in book.List do
			if entry.ComesIntoView and entry.Body and entry.Level < 3 then
				draw(entry, entry.Body, now, false)
			end
			if index % CLOCKED == 0 and os.clock() > ends then
				break
			end
		end
	end

	--- Changes some of the bodies that aren't what they should be.
	local function change(now: number)
		local points = table.clone(MADE)
		local left = 0
		for index = 1, queued do
			local entry = queue[index]
			if points[1] <= 0 and points[2] <= 0 and points[3] <= 0 then
				left += 1
				queue[left] = entry
				continue
			elseif book.ById[entry.Id] ~= entry or (entry.Want == entry.Level and not entry.IsStale) then
				continue
			end
			if entry.Want == 0 then
				local body = release(entry)
				entry.IsStale = false
				if body then
					putAway(body)
				end
			elseif not improve(entry, entry.Want, now, points) then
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
	local bits = Bits(putAway)
	local function shatter(now: number)
		for _, entry in book.Broken do
			local body: Body? = entry.Body
			if not body or book.ById[entry.Id] ~= entry or entry.Pose ~= BROKEN then
				continue
			end
			if body.Level == 3 and bits.CanFly() then
				local figure = find(entry, 2, now)
				if figure then
					wear(entry, figure, now)
					body = figure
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

	--- Moves some of a level on, those whose turn it is, until there is no time left.
	local function takeTurns(level: number, rate: number, now: number, delta: number, ends: number)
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
			if
				(entry.IsSeen or passed >= 1 / UNSEEN_RATE)
				and (level ~= 1 or entry.Ring < FAR or passed >= 0.95 / FAR_RATE)
			then
				draw(entry, entry.Body, now, false)
			end
			if done % CLOCKED == 0 and done >= least and os.clock() > ends then
				break
			end
		end
		cursors[level], due[level] = cursor, left
	end

	local function step(delta: number)
		if #book.List == 0 and bits.Count() == 0 and #warming == 0 and moved == 0 then
			return
		end
		local now = os.clock()
		for body, one in real do
			local root = one.Root or body:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				one.Root, one.Place = root, root.Position
			end
		end
		if not Device.Focused:get() then
			-- Roblox draws less often then, which says nothing about the device.
			Pace.Skip(pace)
		elseif Device.Quality:get() == 0 then
			Pace.Note(pace, delta, usual.Start, usual.Most)
		end
		local details = getDetails()

		-- Making bodies isn't counted as time, since there are few in a frame, and fewer bots wouldn't change that.
		debug.profilebegin("KeystoneBots bodies")
		shatter(now)
		finishWarming(now)
		change(now)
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
			assign(now, details, ends)
		end
		debug.profileend()

		debug.profilebegin("KeystoneBots full")
		for _, entry in shown[3] do
			draw(entry, entry.Body, now, false)
		end
		debug.profileend()
		debug.profilebegin("KeystoneBots figures")
		takeTurns(2, details.Rate, now, delta, ends)
		debug.profileend()
		debug.profilebegin("KeystoneBots specks")
		takeTurns(1, SPECK_RATE, now, delta, ends)
		debug.profileend()
		bits.Step(now)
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
		Full.Rays.FilterDescendantsInstances = characters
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
		forget(Book.Tidy(book, os.clock()))
		local uses: { [number]: number } = {}
		for _, entry in book.List do
			uses[entry.Look] = (uses[entry.Look] or 0) + 1
		end
		Stock.Tidy(stock, uses)
		Stock.Trim(stock, getDetails(), os.clock())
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
				if entry then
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
				entry.IsStale = entry.IsStale or entry.Look == news.Look.Index
			end
		end
		if news.Gone then
			forget(Book.Forget(book, news.Gone, os.clock()))
			flush()
		end
	end

	--- Hides or shows a bot, for which the server has a body or not any more. That can't wait for the next frame, or there would be
	--- two of it or none. Place is where the root of the real one was last, since news of that can be late.
	local function setReal(id: number, isReal: boolean, place: Vector3?)
		local entry = book.ById[id]
		if not entry or entry.IsReal == isReal then
			return
		end
		entry.IsReal = isReal
		local now = os.clock()
		if place then
			local known = stock.Looks[entry.Look]
			local foot, scale =
				if known then known.Look.Foot else Figure.FOOT, if known then known.Look.Scale else 1
			Book.PutAt(entry, now, place.X, place.Y - Wire.RootOver(foot, scale, entry.ToLean), place.Z)
		else
			Book.Snap(entry, now)
		end
		if isReal then
			if entry.Body then
				hide(entry.Body)
			end
		elseif entry.Body then
			draw(entry, entry.Body, now, true)
		elseif entry.Pose ~= BROKEN and entry.Want > 0 then
			improve(entry, entry.Want, now)
		end
		flush()
	end
	local function onReal(body: Instance)
		local id = body:GetAttribute(Disguise.Get("Bot"))
		if type(id) == "number" then
			real[body] = { Id = id }
			setReal(id, true)
		end
	end
	local function onRealGone(body: Instance)
		local gone = real[body]
		real[body] = nil
		if not gone then
			return
		end
		for _, other in real do
			if other.Id == gone.Id then
				return
			end
		end
		setReal(gone.Id, false, gone.Place)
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
	scope:Add(Net.OnStream(read))
	scope:Connect(RunService.PreSimulation, function(delta: number)
		if os.clock() - tidiedAt >= TIDIES then
			tidiedAt = os.clock()
			tidy()
		end
		step(delta)
	end)

	return function()
		scope:Destroy()
		Stock.Clear(stock)
	end, receive
end
