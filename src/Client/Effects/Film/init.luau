--!strict
--[[
	Making a film on one's own screen: flying around, setting points, and watching the camera go through them.

	Nothing of it is seen by anybody else. What was made stays on this device when it is closed and is there again the next
	time, until another film is opened. The server only gets it to save it, and to load the areas that the camera goes
	through.

	Params: Film and Name of a saved one to begin with, if there is one, and Saved, the names of all. The server sends a
	new Saved when they change, and Subject = false when somebody can't be followed any more.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Careful = require(script.Parent.Lens.Careful)
local Controls = require(script.Controls)
local Curtain = require(script.Parent.Lens.Curtain)
local FilmPath = require(Client.Parent.Shared.FilmPath)
local FreeCamera = require(script.Parent.Lens.FreeCamera)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Reel = require(script.Parent.Lens.Reel)
local Runner = require(Client.Stores.Runner)
local State = require(Client.Core.State)
local Subject = require(script.Parent.Lens.Subject)
local Toasts = require(Client.Stores.Toasts)
local Windows = require(Client.Stores.Windows)
local World = require(script.World)

--- Changes that can be taken back, and seconds within which a number that is still being changed counts as one of them.
local MOST_UNDO, SAME_CHANGE = 40, 1
--- Pixels from a point within which a press chooses it.
local REACH = 34
--- Places along the way that the server is asked to load, and studs around the camera that are there anyway.
local MOST_PLACES, PLACE_STUDS = 12, 60
--- Studs in front of the camera that a ready-made move is about when nothing is there, and how far it looks.
local AHEAD, SIGHT = 20, 300
--- Seconds of a ready-made move.
local ORBIT, PUSH, RISE = 14, 5, 6

--- A film as it was, and where its points were meant from.
type Before = { Film: FilmPath.Film, Base: CFrame }

--- What was made last on this device.
local draft: { Film: FilmPath.Film, Name: string }? = nil

return Careful(function(scope, params)
	local start = if params.Film
		then { Film = params.Film :: FilmPath.Film, Name = params.Name or "" }
		else draft or { Film = FilmPath.Empty(), Name = "" }
	local film = State.value(start.Film)
	local name = State.value(start.Name)
	local saved = State.value((params.Saved or {}) :: { string })
	local selected = State.value(0)
	local isEditing = State.value(true)
	-- What was there before another one was opened can be had back, too.
	local undo = State.value(
		if params.Film
				and draft
				and #draft.Film.Points > 0
			then { { Film = draft.Film, Base = CFrame.identity } }
			else {} :: { Before }
	)
	local subjectId = State.value(0)
	local subject: Subject.Subject? = nil

	-- The world is what this is about, and the panel covers it.
	local hadPanel = Windows.PanelOpen:get()
	Windows.ClosePanel()

	local folder: Folder = New(scope, "Folder", { Name = "KeystoneFilm", Parent = Workspace })
	local world = World(scope, folder)
	local curtain = Curtain(scope)
	local camera: FreeCamera.FreeCamera

	--- Where the points of a film are meant from.
	local function getBase(): CFrame
		return if film:get().Along and subject and subject.Base then subject.Base else CFrame.identity
	end
	local lastChange, changedAt = "", 0
	--- What is the name of a number that is dragged, so that all of it is taken back at once. Base is where the points
	--- were meant from until now, if that has just changed.
	local function change(to: FilmPath.Film, what: string?, base: CFrame?)
		local before = table.clone(undo:get())
		local isSame = what ~= nil and what == lastChange and os.clock() - changedAt < SAME_CHANGE
		lastChange, changedAt = what or "", os.clock()
		if not isSame or #before == 0 then
			table.insert(before, { Film = film:get(), Base = base or getBase() })
		end
		if #before > MOST_UNDO then
			table.remove(before, 1)
		end
		State.batch(function()
			undo:set(before)
			film:set(to)
			selected:set(math.min(selected:get(), #to.Points))
		end)
	end
	--- A copy of the film with other values, and points that can be changed.
	local function with(values: { [string]: any }): FilmPath.Film
		local copy = table.clone(film:get()) :: any
		copy.Points = table.clone(copy.Points)
		for key, value in values do
			copy[key] = value
		end
		return copy
	end
	--- The same film with points that are meant from the world, and about nobody.
	local function settled(from: FilmPath.Film, base: CFrame): FilmPath.Film
		local copy = table.clone(from)
		copy.Points = table.clone(copy.Points)
		if copy.Along then
			for index, point in copy.Points do
				local frame = base * FilmPath.ToFrame(point)
				copy.Points[index] = FilmPath.ToPoint(frame, point.Roll, point.Fov, point.Time, point.Hold)
			end
		end
		copy.Along, copy.Aim = false, false
		return copy
	end
	--- The point that the camera would make where it is.
	local function capture(like: FilmPath.Point?): FilmPath.Point
		local frame = getBase():ToObjectSpace(camera.GetFrame())
		return FilmPath.ToPoint(
			frame,
			camera.Roll:get(),
			camera.Fov:get(),
			if like then like.Time else nil,
			if like then like.Hold else nil
		)
	end

	local function look(index: number)
		local point = film:get().Points[index]
		if point then
			local frame = getBase() * FilmPath.ToFrame(point)
			State.batch(function()
				camera.Roll:set(point.Roll)
				camera.Fov:set(point.Fov)
			end)
			camera.Look(frame)
		end
	end
	local function add()
		local points = film:get().Points
		if #points >= FilmPath.MAX_POINTS then
			Toasts.Show({
				Kind = "info",
				Text = `A film can have at most {FilmPath.MAX_POINTS} points. Remove one to set another.`,
			})
			return
		end
		-- After the one that is chosen, or at the end.
		local after = if selected:get() > 0 then selected:get() else #points
		local copy = with({})
		table.insert(copy.Points, after + 1, capture(points[after]))
		change(copy)
		if selected:get() > 0 then
			selected:set(after + 1)
		end
	end
	local function remove(index: number)
		if film:get().Points[index] then
			local copy = with({})
			table.remove(copy.Points, index)
			change(copy)
		end
	end
	local function moveHere(index: number)
		local point = film:get().Points[index]
		if point then
			local copy = with({})
			copy.Points[index] = capture(point)
			change(copy)
		end
	end
	local function reorder(index: number, way: number)
		local points = film:get().Points
		if points[index] and points[index + way] then
			local copy = with({})
			copy.Points[index], copy.Points[index + way] = points[index + way], points[index]
			change(copy)
			selected:set(index + way)
		end
	end
	local function takeBack()
		local before = table.clone(undo:get())
		local last = table.remove(before)
		if last then
			lastChange = ""
			-- Whom it was about may not be followed any more.
			local isAbout = last.Film.Along or last.Film.Aim
			local to = if isAbout and not subject then settled(last.Film, last.Base) else last.Film
			State.batch(function()
				undo:set(before)
				film:set(to)
				selected:set(math.min(selected:get(), #to.Points))
			end)
		end
	end

	--- What a ready-made move is about: the person who is chosen, or what is in the middle of the picture.
	local function getMiddle(): Vector3
		if subject and subject.Head then
			return subject.Head - Vector3.new(0, 1, 0)
		end
		local frame = camera.GetFrame()
		local rays = RaycastParams.new()
		rays.FilterType = Enum.RaycastFilterType.Exclude
		rays.FilterDescendantsInstances = { folder }
		local hit = Workspace:Raycast(frame.Position, frame.LookVector * SIGHT, rays)
		return if hit then hit.Position else frame.Position + frame.LookVector * AHEAD
	end
	--- Puts a ready-made move in the place of all points. It can be taken back, and changed like any other film.
	local function make(kind: Controls.Move)
		local base, frame, middle = getBase(), camera.GetFrame(), getMiddle()
		local fov = camera.Fov:get()
		local points: { FilmPath.Point }
		local isOrbit = kind == "orbit"
		if isOrbit then
			points = FilmPath.Orbit(base:ToObjectSpace(frame), base:PointToObjectSpace(middle), fov, ORBIT)
		else
			local to: CFrame
			local seconds = PUSH
			if kind == "push" then
				-- Most of the way there, and never into it.
				to = frame + (middle - frame.Position) * 0.65
			else
				local up = math.max(12, (middle - frame.Position).Magnitude * 0.7)
				local high = frame.Position + Vector3.new(0, up, 0)
				to = CFrame.lookAt(high, middle)
				seconds = RISE
			end
			points = {
				FilmPath.ToPoint(base:ToObjectSpace(frame), camera.Roll:get(), fov, seconds),
				FilmPath.ToPoint(base:ToObjectSpace(to), camera.Roll:get(), fov, seconds),
			}
		end
		change(with({ Points = points, Loop = isOrbit, Even = isOrbit, Ease = true }))
		selected:set(0)
	end

	--- Follows somebody, if the server says that they may be, or nobody for 0. Yields.
	local function follow(userId: number)
		if userId ~= 0 then
			local isOk, problem = Net.UseTool("film", { Do = "subject", UserId = userId })
			if scope:IsDestroyed() then
				return
			elseif not isOk then
				Toasts.Show({ Kind = "error", Text = problem or "They can't be followed right now." })
				return
			end
		elseif subjectId:get() ~= 0 then
			task.spawn(Net.UseTool, "film", { Do = "subject" })
		end
		local wasAlong = film:get().Along
		local base = getBase()
		subject = if userId ~= 0 then Subject.new(userId) else nil
		subjectId:set(userId)
		if userId == 0 then
			-- The points stay where they are in the world.
			if wasAlong or film:get().Aim then
				change(settled(film:get(), base), nil, base)
			end
		elseif not wasAlong and not film:get().Aim then
			-- Somebody is chosen to be looked at.
			change(with({ Aim = true }))
		end
	end
	--- Turns going along with somebody on or off. The points stay where they are in the world.
	local function setAlong(isAlong: boolean)
		local followed = subject
		if film:get().Along == isAlong or not followed then
			return
		end
		if isAlong then
			followed.Face()
			followed.Update(0)
		end
		local base = followed.Base
		if not base then
			return
		end
		local copy = with({ Along = isAlong })
		for index, point in copy.Points do
			local frame = FilmPath.ToFrame(point)
			copy.Points[index] = FilmPath.ToPoint(
				if isAlong then base:ToObjectSpace(frame) else base * frame,
				point.Roll,
				point.Fov,
				point.Time,
				point.Hold
			)
		end
		change(copy)
	end

	--- Asks the server for the areas that the camera goes through, if they aren't all on this device.
	local function load(film_: FilmPath.Film)
		if not Workspace.StreamingEnabled or #film_.Points < 2 then
			return
		end
		local base = getBase()
		local places: { Vector3 } = {}
		for _, place in FilmPath.New(film_).Trace(4) do
			local real = base * place
			local last = places[#places]
			if #places < MOST_PLACES and (not last or (real - last).Magnitude >= PLACE_STUDS) then
				table.insert(places, real)
			end
		end
		task.spawn(Net.UseTool, "film", { Do = "near", Places = places })
	end

	local playing = scope:Child()
	local function play()
		local current = film:get()
		if not isEditing:get() then
			return
		elseif #current.Points < 2 then
			Toasts.Show({ Kind = "info", Text = "Set at least two points first: fly somewhere, and add one." })
			return
		elseif (current.Aim or current.Along) and not subject then
			Toasts.Show({ Kind = "info", Text = "Choose whom the camera follows first, under Follow." })
			return
		end
		load(current)
		isEditing:set(false)
		camera.Paused:set(true)
		world.IsVisible(false)
		-- The press that started it is still going on.
		local function back()
			if not scope:IsDestroyed() then
				playing:Clear()
				world.IsVisible(true)
				camera.Paused:set(false)
				isEditing:set(true)
			end
		end
		playing:Add(task.defer(function()
			local ok, problem = pcall(Reel, playing, {
				Film = current,
				Subject = subject,
				Curtain = curtain,
				OnEnd = function()
					task.defer(back)
				end,
			})
			if not ok then
				-- Or there would be neither a film nor a card to get out of it with.
				task.defer(back)
				error(problem, 0)
			end
		end))
	end

	camera = FreeCamera(scope, {
		HasLens = true,
		OnTap = function(position, isTaken)
			if isTaken then
				return
			end
			local view = Workspace.CurrentCamera
			local base = getBase()
			local best, distance = 0, REACH
			for index, point in film:get().Points do
				local at, isSeen = view:WorldToViewportPoint(base * Vector3.new(point.X, point.Y, point.Z))
				local far = (Vector2.new(at.X, at.Y) - position).Magnitude
				if isSeen and far < distance then
					best, distance = index, far
				end
			end
			selected:set(best)
		end,
	})

	Controls(scope, {
		Film = film,
		Name = name,
		Saved = saved,
		Selected = selected,
		IsEditing = isEditing,
		CanUndo = State.computed(scope, { undo }, function(list: { any })
			return #list > 0
		end),
		Roll = camera.Roll,
		Fov = camera.Fov,
		SubjectId = subjectId,
		OnAdd = add,
		OnPlay = play,
		OnUndo = takeBack,
		OnRemove = remove,
		OnMoveHere = moveHere,
		OnLook = look,
		OnReorder = reorder,
		OnMake = make,
		OnChange = function(values)
			change(with(values), if values.Speed then "Speed" else nil)
		end,
		OnChangePoint = function(index, values)
			local point = film:get().Points[index]
			if point then
				local copy, new = with({}), table.clone(point) :: any
				for key, value in values do
					new[key] = value
				end
				copy.Points[index] = new
				change(copy, `{next(values)} {index}`)
			end
		end,
		OnFollow = function(userId)
			task.spawn(follow, userId)
		end,
		OnAlong = setAlong,
		OnSave = function(as)
			local isOk, message, answer = Net.UseTool("film", { Do = "save", Name = as, Film = film:get() })
			if scope:IsDestroyed() then
				return
			end
			if isOk then
				name:set(answer.Name or as)
			end
			Toasts.Show({
				Kind = if isOk then "success" else "error",
				Text = message or if isOk then "Saved." else "That could not be saved. Try again.",
			})
		end,
		OnOpen = function(which)
			task.spawn(Runner.Run, `film "{which}"`, nil, nil)
		end,
		OnShow = function(which)
			Windows.OpenBar(`playfilm "{which}" `)
		end,
		OnDelete = function(which)
			task.spawn(Runner.Run, `removefilm "{which}"`, nil, nil)
		end,
		OnClose = function()
			task.spawn(function()
				Runner.Run("unfilm")
				if hadPanel then
					Windows.OpenPanel()
				end
			end)
		end,
	})

	scope:Add(film:observe(function(current: FilmPath.Film)
		draft = { Film = current, Name = name:get() }
		world.Show({ Film = current, Selected = selected:get() })
	end))
	scope:Add(name:onChange(function(now: string)
		draft = { Film = film:get(), Name = now }
	end))
	scope:Add(selected:onChange(function(index: number)
		world.Show({ Film = film:get(), Selected = index })
	end))
	scope:Connect(RunService.PreRender, function(delta: number)
		if subject and isEditing:get() then
			subject.Update(delta)
		end
		world.Move(getBase())
	end)

	local keys: { [Enum.KeyCode]: () -> () } = {
		[Enum.KeyCode.P] = add,
		[Enum.KeyCode.ButtonX] = add,
		[Enum.KeyCode.Space] = play,
		[Enum.KeyCode.ButtonR1] = play,
		[Enum.KeyCode.Delete] = function()
			remove(selected:get())
		end,
		[Enum.KeyCode.Backspace] = function()
			remove(selected:get())
		end,
	}
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if processed or not isEditing:get() or UserInputService:GetFocusedTextBox() then
			return
		elseif input.KeyCode == Enum.KeyCode.Z and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
			takeBack()
			return
		end
		local press = keys[input.KeyCode]
		if press then
			press()
		end
	end)

	-- A saved film about somebody needs one: whoever made it, until another is chosen.
	if start.Film.Aim or start.Film.Along then
		subject = Subject.new((Players.LocalPlayer :: Player).UserId)
		subjectId:set((Players.LocalPlayer :: Player).UserId)
	end

	return function(data)
		if type(data) ~= "table" then
			return
		elseif data.Saved then
			saved:set(data.Saved)
		elseif data.Subject == false and subjectId:get() ~= 0 then
			task.spawn(follow, 0)
			Toasts.Show({
				Kind = "info",
				Text = "Whom the camera followed can't be followed any more. Choose somebody else.",
			})
		end
	end
end)
