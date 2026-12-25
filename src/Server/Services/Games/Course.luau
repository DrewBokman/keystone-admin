--!strict
--[[
	The course for races, which staff set by walking along it: the start line, checkpoints, and the finish.

	There is one for each place of the experience. It is saved, so all its servers have the same one. Whoever changes it sees
	its checkpoints for a while. A server that hasn't heard of a change in another one takes that over instead of saving its
	own copy over it.
]]

local Server = script.Parent.Parent.Parent
local Bus = require(Server.Bus)
local Effects = require(Server.Effects)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Mirror = require(Server.Mirror)
local Network = require(Server.Network)
local Store = require(Server.Store)

local Players = game:GetService("Players")

local STORE_KEY = `course_{game.PlaceId}`
local MESSAGE = "course"
local EFFECT = "Course"
--- Studs that two checkpoints are apart at least, so that nobody passes two at once.
local APART = 2 * GameTypes.GATE + 5
--- And at most, so that everyone knows where to go.
local TOO_FAR = 1500
--- Seconds after the last change that somebody sees the course.
local SHOWN_SECONDS = 60
local NOT_SAVED = "It could not be saved, because Roblox's DataStores didn't answer. Try again in a moment."
local CHANGED = 'The course was changed in another server. Look at it with "racepoint show" first.'
--- The reason for a change that there is nothing to take away for.
local EMPTY = "The course is empty already."

local Course = {
	--- Points that a course needs, and can have.
	LEAST = 2,
	MOST = 60,
	APART = APART,
}

local points: { Vector3 } = {}
local isSaving = false
--- Who sees it, and until when.
local viewers: { [Player]: number } = {}

--- Reads what the store holds. Anything that can't be a place is left out.
local function read(saved: any): { Vector3 }
	local list: { Vector3 } = {}
	for _, entry in if type(saved) == "table" then saved else {} do
		if type(entry) == "table" and #list < Course.MOST then
			local x, y, z = tonumber(entry[1]), tonumber(entry[2]), tonumber(entry[3])
			if x and y and z and Vector3.new(x, y, z).Magnitude < 1e6 then
				table.insert(list, Vector3.new(x, y, z))
			end
		end
	end
	return list
end

--- The points as they are saved.
local function write(list: { Vector3 }): { { number } }
	local saved: { { number } } = {}
	for index, point in list do
		saved[index] = {
			math.round(point.X * 100) / 100,
			math.round(point.Y * 100) / 100,
			math.round(point.Z * 100) / 100,
		}
	end
	return saved
end

local mirror = Mirror.New(STORE_KEY, function(saved: any)
	points = read(saved)
	for player in viewers do
		Network.Push(player, "effectData", { Name = EFFECT, Data = points })
	end
end)

--- Saves what the edit does to the points, unless it returns why that isn't possible. Returns the reason, or nil when it
--- is saved. One after another, so that nobody's change is taken for one of another server. Yields.
local function change(edit: (list: { Vector3 }) -> string?): string?
	while isSaving do
		task.wait()
	end
	isSaving = true
	local problem: string? = nil
	local isNews = false
	local ok = mirror.Update(function(current)
		local list = read(current)
		isNews = not Store.IsSame(write(list), write(points))
		if isNews then
			return nil
		end
		problem = edit(list)
		return if problem then nil else write(list)
	end)
	if ok and isNews then
		mirror.Load()
	end
	isSaving = false
	if not ok then
		return NOT_SAVED
	elseif isNews then
		return CHANGED
	elseif not problem then
		task.spawn(Bus.Send, MESSAGE, game.PlaceId)
	end
	return problem
end

--- The points, the start line first. Don't change them.
function Course.Get(): { Vector3 }
	return points
end

--- Whether the saved one has arrived. Before that nobody can change it.
Course.IsLoaded = mirror.IsLoaded

--- Adds a point. Returns why that isn't possible, or nil. Yields.
function Course.Add(place: Vector3): string?
	return change(function(list)
		local last = list[#list]
		if #list >= Course.MOST then
			return `A course can have {Course.MOST} points at most. "racepoint undo" takes the last one away.`
		end
		for index, point in list do
			if (point - place).Magnitude < APART then
				return `That is too close to {if index == 1
					then "the start line"
					else `checkpoint {index - 1}`}. Walk at least {APART} studs away from it.`
			end
		end
		if last and (last - place).Magnitude > TOO_FAR then
			return "That is too far from the last one. Set one in between first."
		end
		table.insert(list, place)
		return nil
	end)
end

--- Takes the last point away. Returns false when there is none, or with a reason when that isn't possible. Yields.
function Course.Undo(): (boolean, string?)
	local problem = change(function(list)
		return if table.remove(list) then nil else EMPTY
	end)
	return problem == nil, if problem ~= EMPTY then problem else nil
end

--- Takes all of them away. Returns the same as Undo. Yields.
function Course.Clear(): (boolean, string?)
	local problem = change(function(list)
		if #list == 0 then
			return EMPTY
		end
		table.clear(list)
		return nil
	end)
	return problem == nil, if problem ~= EMPTY then problem else nil
end

--- Shows the course to somebody for a while, unless they have left.
function Course.Show(player: Player)
	if player.Parent ~= Players then
		return
	end
	local isNew = viewers[player] == nil
	local ends = os.clock() + SHOWN_SECONDS
	viewers[player] = ends
	if isNew then
		Effects.StartOnClient(player, EFFECT, { Points = points }, true)
	end
	task.delay(SHOWN_SECONDS + 0.1, function()
		if viewers[player] == ends then
			Course.Hide(player)
		end
	end)
end

function Course.Hide(player: Player): boolean
	if viewers[player] == nil then
		return false
	end
	viewers[player] = nil
	Effects.Stop(player, EFFECT)
	return true
end

--- Hides it from everybody, for a race that shows its own.
function Course.HideAll()
	for player in table.clone(viewers) do
		Course.Hide(player)
	end
end

Players.PlayerRemoving:Connect(function(player)
	viewers[player] = nil
end)

-- The message only says that something changed. The course itself comes from saved data.
Bus.On(MESSAGE, function(placeId)
	if placeId == game.PlaceId then
		mirror.Load()
	end
end)
mirror.Start()

return Course
