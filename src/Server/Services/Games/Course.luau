--!strict
--[[
	The course for races, which staff set by walking along it: the start line, checkpoints, and the finish.

	There is one for each place of the experience. It is saved, so the next server has it as well. Whoever changes it sees
	its checkpoints for a while.
]]

local Server = script.Parent.Parent.Parent
local Effects = require(Server.Effects)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Network = require(Server.Network)
local Store = require(Server.Store)

local STORE_KEY = `course_{game.PlaceId}`
local EFFECT = "Course"
local RETRY_SECONDS = 30
--- Studs that two checkpoints are apart at least, so that nobody passes two at once.
local APART = 2 * GameTypes.GATE + 5
--- And at most, so that everyone knows where to go.
local TOO_FAR = 1500
--- Seconds after the last change that somebody sees the course.
local SHOWN_SECONDS = 60

local Course = {
	--- Points that a course needs, and can have.
	LEAST = 2,
	MOST = 60,
	APART = APART,
}

local points: { Vector3 } = {}
local isLoaded = false
--- Whether it changed while it was being saved.
local isSaving, isStale = false, false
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

local function save()
	if isSaving then
		isStale = true
		return
	end
	isSaving = true
	task.spawn(function()
		repeat
			isStale = false
			local saved: { { number } } = {}
			for index, point in points do
				saved[index] = {
					math.round(point.X * 100) / 100,
					math.round(point.Y * 100) / 100,
					math.round(point.Z * 100) / 100,
				}
			end
			Store.Update(STORE_KEY, function()
				return saved
			end)
		until not isStale
		isSaving = false
	end)
end

--- Tells those who see it that it changed.
local function tell()
	for player in viewers do
		Network.Push(player, "effectData", { Name = EFFECT, Data = points })
	end
end

local function change()
	save()
	tell()
end

--- The points, the start line first. Don't change them.
function Course.Get(): { Vector3 }
	return points
end

--- Whether the saved one has arrived. Changes before that would replace it.
function Course.IsLoaded(): boolean
	return isLoaded
end

--- Adds a point. Returns why that isn't possible, or nil.
function Course.Add(place: Vector3): string?
	local last = points[#points]
	if #points >= Course.MOST then
		return `A course can have {Course.MOST} points at most. "racepoint undo" takes the last one away.`
	end
	for index, point in points do
		if (point - place).Magnitude < APART then
			return `That is too close to {if index == 1 then "the start line" else `checkpoint {index - 1}`}. Walk at least {APART} studs away from it.`
		end
	end
	if last and (last - place).Magnitude > TOO_FAR then
		return "That is too far from the last one. Set one in between first."
	end
	points = table.clone(points)
	table.insert(points, place)
	change()
	return nil
end

--- Takes the last point away. Returns false when there is none.
function Course.Undo(): boolean
	if #points == 0 then
		return false
	end
	points = table.clone(points)
	table.remove(points)
	change()
	return true
end

function Course.Clear(): boolean
	if #points == 0 then
		return false
	end
	points = {}
	change()
	return true
end

--- Shows the course to somebody for a while.
function Course.Show(player: Player)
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

game:GetService("Players").PlayerRemoving:Connect(function(player)
	viewers[player] = nil
end)

task.spawn(function()
	while true do
		local ok, saved = Store.Get(STORE_KEY)
		if ok then
			points, isLoaded = read(saved), true
			return
		end
		task.wait(RETRY_SECONDS)
	end
end)

return Course
