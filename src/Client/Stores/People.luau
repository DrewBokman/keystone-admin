--!strict
--[[
	Everyone in the server, as the completion modules want it, and kept up to date between People.Start and People.Stop.

		People.Start()
		local completion = Autocomplete.Complete({ World = People.World:get(), ... })

	Roles come from the server, and only staff ask for them.
]]

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")

local Client = script.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Net = require(script.Parent.Net)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)

local People = {}

--- Has every connection while it is kept up to date.
local running: Scope.Scope? = nil

--- Role IDs by user ID, as far as they are known.
local roles: { [number]: string } = {}

--- Players who are on their way out, which Players still lists for a moment.
local leaving: { [Player]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function describe(player: Player): Autocomplete.Person
	return {
		UserId = player.UserId,
		Name = player.Name,
		DisplayName = player.DisplayName,
		Team = if player.Team then player.Team.Name else nil,
		Role = roles[player.UserId],
	}
end

local function read(): Autocomplete.World
	local people, teams = {}, {}
	for _, player in Players:GetPlayers() do
		if not leaving[player] then
			table.insert(people, describe(player))
		end
	end
	for _, team in Teams:GetTeams() do
		table.insert(teams, { Name = team.Name, Color = `#{team.TeamColor.Color:ToHex()}` })
	end
	return { Me = describe(Players.LocalPlayer :: Player), People = people, Teams = teams }
end

--- A new table after every change. People are in the order they joined.
People.World = State.value(read())

local pending = false
--- Reads everyone again soon, once for changes that come together, such as a full team swap.
local function refresh()
	if pending then
		return
	end
	pending = true
	task.defer(function()
		pending = false
		People.World:set(read())
	end)
end

--- Remembers a role. The server sends these after it was asked for all of them.
function People.SetRole(update: { UserId: number, Role: string })
	roles[update.UserId] = update.Role
	refresh()
end

--- The person with a user ID, if they are in this server.
function People.Find(userId: number): Autocomplete.Person?
	for _, person in People.World:get().People do
		if person.UserId == userId then
			return person
		end
	end
	return nil
end

--- User ID of someone who may not be here, by their username. Nil when there is no such user or
--- Roblox can't be reached. Yields.
function People.LookUp(name: string): number?
	local ok, userId = pcall(function()
		return Players:GetUserIdFromNameAsync(name)
	end)
	return if ok then userId else nil
end

local function askForRoles()
	local ok, answer = Net.Query("people")
	if ok then
		for userId, role in answer.Roles do
			roles[tonumber(userId) :: number] = role
		end
		refresh()
	end
end

local watched: { [Player]: Scope.Scope } = {}

local function watch(scope: Scope.Scope, player: Player)
	local own = scope:Child()
	own:Connect(player:GetPropertyChangedSignal("Team"), refresh)
	own:Connect(player:GetPropertyChangedSignal("DisplayName"), refresh)
	watched[player] = own
end

--- Keeps everything up to date from now on. Does nothing while it does that already.
function People.Start()
	if running then
		return
	end
	local scope = Scope.new()
	running = scope

	local isStaff = State.computed(scope, { Session.Catalog }, function(catalog)
		return catalog.Role.Level > 0 and catalog.Queries.people == true
	end)
	scope:Add(isStaff:observe(function(staff)
		if staff then
			task.spawn(askForRoles)
		end
	end))

	for _, player in Players:GetPlayers() do
		watch(scope, player)
	end
	scope:Connect(Players.PlayerAdded, function(player: Player)
		watch(scope, player)
		refresh()
	end)
	scope:Connect(Players.PlayerRemoving, function(player: Player)
		if watched[player] then
			watched[player]:Destroy()
			watched[player] = nil
		end
		roles[player.UserId] = nil
		leaving[player] = true
		refresh()
	end)
	scope:Connect(Teams.ChildAdded, refresh)
	scope:Connect(Teams.ChildRemoved, refresh)
	refresh()
end

--- Listens to nothing any more, and forgets roles, which can change meanwhile.
function People.Stop()
	if running then
		running:Destroy()
		running = nil
		table.clear(watched)
		table.clear(roles)
	end
end

return People
