--!strict
--[[
	Films on the devices of players: whoever makes one with ;film, and whoever is shown one with ;playfilm.

	Everything about the flight happens on the device. The server says who may do what: it checks what is saved, whom a
	camera may follow, and which areas are loaded for it. Those who are shown a film are held and protected here, and can
	skip it whenever they want.

	Requests are "film", with what to Do:

	  save      Name and Film, from whoever may delete films too
	  subject   UserId of somebody that the camera follows from now on, or nobody
	  near      Places that are about to be seen, for places with streaming
	  skip      from whoever is shown one
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Cameras = require(script.Parent.Cameras)
local Effects = require(Server.Effects)
local FilmPath = require(Server.Parent.Shared.FilmPath)
local Films = require(script.Parent.Films)
local Log = require(Server.Log)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Refuge = require(script.Parent.Refuge)
local Registry = require(Server.Registry)
local Visibility = require(script.Parent.Visibility)

local Filming = {}

local EDITOR, SHOW = "Film", "FilmShow"
--- Whoever may use this may save as well.
local SAVES = "removefilm"
--- Seconds of a 3-2-1, and that a device has more than it needs until the server ends a show by itself.
local COUNT, GRACE = 2.4, 6
--- Areas that one request can ask for, studs from the middle of the world, and seconds for each to load.
local MOST_PLACES, FARTHEST, LOAD_SECONDS = 12, 50000, 5
--- Studs between two areas along a film that is shown.
local PLACE_STUDS = 60

--- Whom the camera of somebody follows, and the part that keeps the area around that person loaded.
type Following = { Target: Player, Focus: BasePart?, Respawned: RBXScriptConnection? }

local following: { [Player]: Following } = {}
--- Those whose areas are being loaded.
local isLoading: { [Player]: boolean } = {}
--- Those whose film is being saved.
local isSaving: { [Player]: boolean } = {}
--- The show of each viewer, so that the end of an earlier one doesn't end the next.
local shows: { [Player]: { Target: Player? } } = {}

local function setFocus(viewer: Player, entry: Following, part: BasePart?)
	if not Workspace.StreamingEnabled then
		return
	end
	local previous = entry.Focus
	entry.Focus = part
	if previous then
		-- Fails when the part has been destroyed, in which case there is nothing to undo.
		pcall(viewer.RemoveReplicationFocus, viewer, previous)
	end
	if part then
		viewer:AddReplicationFocus(part)
	end
end

local function unfollow(viewer: Player)
	local entry = following[viewer]
	if not entry then
		return
	end
	following[viewer] = nil
	if entry.Respawned then
		entry.Respawned:Disconnect()
	end
	setFocus(viewer, entry, nil)
end

--- Lets the camera of somebody follow another player, whom they must be allowed to find.
local function follow(viewer: Player, target: Player)
	unfollow(viewer)
	local entry: Following = { Target = target }
	following[viewer] = entry
	if viewer == target then
		return
	end
	local function focusOn(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if following[viewer] == entry and root and root:IsA("BasePart") then
			setFocus(viewer, entry, root)
		end
	end
	entry.Respawned = target.CharacterAdded:Connect(focusOn)
	if target.Character then
		task.spawn(focusOn, target.Character)
	end
end

--- Loads areas for somebody, one after the other. One list at a time.
local function load(viewer: Player, places: { Vector3 })
	if not Workspace.StreamingEnabled or isLoading[viewer] then
		return
	end
	isLoading[viewer] = true
	task.spawn(function()
		for _, place in places do
			if viewer.Parent ~= Players then
				break
			end
			-- It is only a favor to the picture, so nothing depends on it.
			pcall(viewer.RequestStreamAroundAsync, viewer, place, LOAD_SECONDS)
		end
		isLoading[viewer] = nil
	end)
end

--- Closes what somebody makes films with. Returns whether it was open.
function Filming.Close(player: Player): boolean
	unfollow(player)
	return Effects.Stop(player, EDITOR)
end

--- Opens it, with a film that was saved if there is one.
function Filming.Open(player: Player, entry: Films.Saved?)
	Cameras.Take(player, EDITOR)
	Filming.Close(player)
	if entry and (entry.Film.Aim or entry.Film.Along) then
		-- Starts out with whoever opened it.
		follow(player, player)
	end
	Effects.StartOnClient(player, EDITOR, {
		Film = if entry then entry.Film else nil,
		Name = if entry then entry.Name else nil,
		Saved = Films.GetNames(player),
	})
end

--- Ends the film that somebody is shown. Returns whether there was one.
function Filming.StopShow(player: Player): boolean
	shows[player] = nil
	if not Effects.Stop(player, SHOW) then
		return false
	end
	unfollow(player)
	Refuge.Stop(player)
	return true
end

--- Seconds that a film takes, without the 3-2-1.
function Filming.GetLength(film: FilmPath.Film): number
	return FilmPath.GetLength(film)
end

--- Why a film can't be shown to others, or nil.
function Filming.WhyNot(film: FilmPath.Film): string?
	local length = Filming.GetLength(film)
	if length > FilmPath.LONGEST_SHOW then
		return `It takes {math.round(length)} seconds, and others can be shown at most {FilmPath.LONGEST_SHOW}. `
			.. "Make it faster or shorter with film."
	end
	return nil
end

--- Shows a film once to somebody, who is held and protected meanwhile. Target is whom it follows, if it follows anybody.
function Filming.Show(viewer: Player, entry: Films.Saved, target: Player?)
	Cameras.Take(viewer, SHOW)
	Filming.StopShow(viewer)
	local film = entry.Film
	local isAbout = if film.Aim or film.Along then target or viewer else nil
	local show = { Target = isAbout }
	shows[viewer] = show
	if isAbout then
		follow(viewer, isAbout)
	end
	if not film.Along then
		local places: { Vector3 } = {}
		for _, place in FilmPath.New(film).Trace(4) do
			local last = places[#places]
			if #places < MOST_PLACES and (not last or (place - last).Magnitude >= PLACE_STUDS) then
				table.insert(places, place)
			end
		end
		load(viewer, places)
	end
	Refuge.Start(viewer)
	Effects.StartOnClient(viewer, SHOW, { Film = film, UserId = if isAbout then isAbout.UserId else nil })
	local seconds = Filming.GetLength(film) + if film.Count then COUNT else 0
	task.delay(seconds + GRACE, function()
		if shows[viewer] == show then
			Filming.StopShow(viewer)
		end
	end)
end

--- Numbers of a place that a device sent, or nil when it isn't one.
local function readPlace(value: unknown): Vector3?
	if typeof(value) ~= "Vector3" then
		return nil
	end
	local place = value :: Vector3
	-- Also false for what isn't a number.
	return if place.Magnitude <= FARTHEST then place else nil
end

local ACTIONS: { [string]: (player: Player, payload: { [any]: unknown }) -> any } = {}

function ACTIONS.save(player, payload)
	local command = Registry.Find(SAVES)
	if not command or not Permissions.Has(player, command.Permission) then
		return { Ok = false, Message = "Your role can't save films. Ask somebody who can." }
	elseif type(payload.Name) ~= "string" or #payload.Name > 200 then
		return { Ok = false, Message = "Give the film a name." }
	end
	local film, problem = FilmPath.Check(payload.Film)
	if not film then
		return { Ok = false, Message = problem }
	end
	if isSaving[player] then
		return { Ok = false, Message = "Your film is still being saved. Try again in a moment." }
	end
	isSaving[player] = true
	local ok, name, reason = pcall(Films.Save, player, payload.Name, film)
	isSaving[player] = nil
	if not ok then
		error(name, 0)
	elseif not name then
		return { Ok = false, Message = reason }
	end
	-- Deleting one is in the log too, and so is showing it.
	Log.Add("commands", player, `film: saved {name}`, true)
	return { Ok = true, Message = `Saved the film as {name}.`, Name = name }
end

function ACTIONS.subject(player, payload)
	local userId = payload.UserId
	if userId == nil then
		unfollow(player)
		return { Ok = true }
	end
	local target = if type(userId) == "number"
			and userId == userId
			and math.abs(userId) < 2 ^ 53
		then Players:GetPlayerByUserId(userId)
		else nil
	if not target then
		return { Ok = false, Message = "They aren't here any more. Choose somebody else." }
	elseif not Visibility.CanFind(player, target) then
		return {
			Ok = false,
			Message = `{target.DisplayName} can't be followed right now. Choose somebody else.`,
		}
	end
	follow(player, target)
	return { Ok = true }
end

function ACTIONS.near(player, payload)
	if type(payload.Places) ~= "table" then
		return Network.REFUSAL
	end
	local places: { Vector3 } = {}
	for index = 1, MOST_PLACES do
		local place = readPlace((payload.Places :: any)[index])
		if place then
			table.insert(places, place)
		end
	end
	load(player, places)
	return { Ok = true }
end

--- What whoever is shown a film can ask for.
function ACTIONS.skip(player)
	return { Ok = Filming.StopShow(player) }
end

Network.Handle("film", function(player: Player, payload: unknown)
	if type(payload) ~= "table" then
		return Network.REFUSAL
	end
	local what = (payload :: any).Do
	local needs = if what == "skip" then SHOW else EDITOR
	local action = if type(what) == "string" then ACTIONS[what] else nil
	if not action or not Effects.Has(player, needs) then
		return Network.REFUSAL
	end
	return action(player, payload :: any)
end, function(player: Player)
	return Effects.Has(player, EDITOR) or Effects.Has(player, SHOW)
end)

Films.Changed:Connect(function()
	for _, player in Players:GetPlayers() do
		if Effects.Has(player, EDITOR) then
			Network.Push(player, "effectData", { Name = EDITOR, Data = { Saved = Films.GetNames(player) } })
		end
	end
end)

--- Lets go of somebody whose camera followed a player that can't be followed any more.
local function lose(viewer: Player, why: string)
	unfollow(viewer)
	if Effects.Has(viewer, SHOW) then
		Filming.StopShow(viewer)
		Network.Toast(viewer, why, "info")
	elseif Effects.Has(viewer, EDITOR) then
		Network.Push(viewer, "effectData", { Name = EDITOR, Data = { Subject = false } })
	end
end

Visibility.Changed:Connect(function()
	for viewer, entry in table.clone(following) do
		if not Visibility.CanFind(viewer, entry.Target) then
			lose(viewer, "The film is over, because the camera can't follow its player any more.")
		end
	end
end)
Players.PlayerRemoving:Connect(function(player)
	unfollow(player)
	shows[player], isLoading[player], isSaving[player] = nil, nil, nil
	for viewer, entry in table.clone(following) do
		if entry.Target == player then
			lose(viewer, `The film is over, because {player.DisplayName} left.`)
		end
	end
end)

-- Whoever loses the command loses what it opened.
Permissions.RoleChanged:Connect(function(player)
	local command = Registry.Find("film")
	if Effects.Has(player, EDITOR) and command and not Permissions.Has(player, command.Permission) then
		Filming.Close(player)
	end
end)

Cameras.Register(EDITOR, Filming.Close)
Cameras.Register(SHOW, Filming.StopShow)

return Filming
