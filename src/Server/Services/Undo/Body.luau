--!strict
--[[
	Where people were before a command moved, threw or killed them, for the state "Body".

	A command that only starts something, such as a launch or a tornado, is over long before anybody is hit. So a Watch goes
	on for a while after it, and for as long as its show lasts. The first time that something happens to somebody, Body
	remembers where they are at that moment and hands it to the command that did it as a Touch. What happens to them later
	only adds to it: that they died, and what they carried then.

	Of several commands that could be meant, it is the one that runs now or ran last for these people, and only then a show
	for everybody.

	Whoever is put back stands still, in the character that they have now or in a new one if they are dead. Nobody is put
	into a wall or above nothing, taken out of a cell or a game, or moved when another command has moved them since.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Harm = require(Server.Services.Harm)
local PowerTools = require(Server.Services.PowerTools)
local Respawn = require(Server.Services.Respawn)
local Signal = require(Server.Parent.Shared.Signal)
local Tools = require(Server.Services.Tools)
local Travel = require(Server.Services.Travel)

--- Seconds after a command, or after the end of its show, in which what happens still counts as its doing: a launch, a
--- long fall, a bolt of lightning that has to wait.
local AFTER = 15
--- Seconds between looks at whether a show goes on.
local LOOK = 1
--- Tools of somebody who died that are kept, for one person and for one command.
local MOST_TOOLS, MOST_FOR_ALL = 12, 200
--- Effects that throw people or carry them off.
local THROWS: { [string]: boolean } = {
	Blast = true,
	Devour = true,
	Launch = true,
	Stagger = true,
	Tide = true,
	Trip = true,
	Whirl = true,
	Wind = true,
}
--- Those of them that leave people about where they are. Nobody is moved because a show made them stumble: they may have
--- walked on for long since.
local STUMBLES: { [string]: boolean } = { Stagger = true, Trip = true }
--- Those that somebody has to be free of before they are put back.
local STOPS = { "Launch", "Blast", "Trip", "Stagger" }
--- Effects of whoever is held somewhere or plays a game, for a reason that undoing something else doesn't end.
local HELD = { "Jail", "Game", "GameHold", "Carry" }
--- Seconds that somebody who is dead has to be back at most.
local SPAWN_TIME = 10

--- What happened to somebody.
export type Touch = {
	Player: Player,
	--- The character that they had, and the one that they got because of it.
	Character: Model?,
	Next: Model?,
	Place: CFrame,
	--- Whether they stood on something. Otherwise there needs to be nothing below them when they come back.
	WasOnGround: boolean,
	Health: number,
	--- Thrown or hurt, so what they lost by it or on landing comes back too.
	WasThrown: boolean,
	--- Whether it took them away from where they were.
	WasMoved: boolean,
	HasDied: boolean,
	--- Time of os.clock when something last happened to them because of it.
	At: number,
	--- What they carried when they died with a copy of each, and tools of Keystone.
	Tools: { { Lost: Tool, Copy: Tool } },
	Grants: { PowerTools.Grant },
	--- What happened to them before that.
	Previous: Touch?,
}

export type Watch = {
	--- Those that the command names. Nil for a show, which can reach everybody.
	People: { [Player]: boolean }?,
	--- Whether its show goes on.
	IsGoing: () -> boolean,
	--- Called for everybody it reaches, once.
	OnTouch: (touch: Touch) -> (),
	Touched: { [Player]: Touch },
	Tools: number,
	IsRunning: boolean,
	--- Time of os.clock until which it goes on. Nil while the command runs.
	Ends: number?,
}

local Body = {
	--- Fires with a player, a tool that they lost and the copy of it that they got back.
	Returned = Signal.new() :: Signal.Signal<Player, Tool, Tool>,
}

--- Those that go on, the oldest first.
local watches: { Watch } = {}
--- What last happened to each player. Nobody is put back for anything before that.
local latest: { [Player]: Touch } = {}
--- Those who are moved by undoing right now, which isn't the doing of a command.
local isBeingPutBack: { [Player]: boolean } = {}

--- Whether something can still count as the doing of a watch.
local function isOpen(watch: Watch): boolean
	return watch.Ends == nil or os.clock() < watch.Ends or watch.IsGoing()
end

--- The watch that whatever happens to somebody now belongs to.
local function findWatch(player: Player): Watch?
	local named: Watch?, general: Watch? = nil, nil
	for index = #watches, 1, -1 do
		local watch = watches[index]
		if not isOpen(watch) then
			continue
		elseif not watch.People then
			general = general or watch
		elseif watch.People[player] then
			if watch.IsRunning then
				return watch
			end
			named = named or watch
		end
	end
	return named or general
end

--- Notes that something happens to somebody who was at a place until now, unless that is known already. With isMoved it takes
--- them away from there.
local function touch(watch: Watch, player: Player, place: CFrame, health: number, isMoved: boolean): Touch
	local known = watch.Touched[player]
	if known then
		known.At = os.clock()
		local character = player.Character
		local isNew = known.Character ~= character and known.Next ~= character
		if isNew then
			-- They have died of something else since, and it reached them again in their new life.
			known.Character, known.Next, known.Health = character, nil, health
			known.WasThrown, known.WasMoved = false, false
		end
		if isMoved and not known.WasMoved then
			-- Until now it had only hurt them, and they went on from there.
			known.Place, known.WasOnGround = Travel.Level(place), Travel.IsOnGround(place.Position)
			known.WasMoved = true
		end
		return known
	end
	local made: Touch = {
		Player = player,
		Character = player.Character,
		Place = Travel.Level(place),
		WasOnGround = Travel.IsOnGround(place.Position),
		Health = health,
		WasThrown = false,
		WasMoved = isMoved,
		HasDied = false,
		At = os.clock(),
		Tools = {},
		Grants = {},
		Previous = latest[player],
	}
	watch.Touched[player] = made
	latest[player] = made
	watch.OnTouch(made)
	return made
end

--- Keeps what somebody carries who is about to lose it with their character.
local function keepTools(watch: Watch, made: Touch)
	local own: { [Tool]: boolean } = {}
	for _, grant in PowerTools.ReadAll(made.Player) do
		own[grant.Tool] = true
		table.insert(made.Grants, grant)
	end
	for _, tool in Tools.GetCarried(made.Player) do
		if #made.Tools >= MOST_TOOLS or watch.Tools >= MOST_FOR_ALL then
			break
		end
		local copy = if tool.Archivable and not own[tool] then tool:Clone() else nil
		if copy then
			watch.Tools += 1
			table.insert(made.Tools, { Lost = tool, Copy = copy })
		end
	end
end

local function onDied(player: Player, character: Model, humanoid: Humanoid)
	local watch = findWatch(player)
	if not watch or player.Character ~= character then
		return
	end
	local known = watch.Touched[player]
	-- Whoever died of something else, after they had a new character.
	if known and known.Character ~= character then
		return
	end
	-- Shows go on for long, and people also die of other things meanwhile. This is about one only if it has just thrown or
	-- hurt them.
	if not watch.People and not (known and os.clock() - known.At <= AFTER) then
		return
	end
	-- Health is gone by now, and how much it was isn't known for every way to die. So they come back with all of it.
	local made = touch(watch, player, character:GetPivot(), humanoid.MaxHealth, true)
	if not made.HasDied then
		made.HasDied = true
		keepTools(watch, made)
	end
end

local function onCharacter(player: Player, character: Model)
	local made = latest[player]
	if made and not made.Next and made.HasDied and made.Character ~= character then
		made.Next = character
	end
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") and player.Character == character then
		humanoid.Died:Connect(function()
			onDied(player, character, humanoid)
		end)
	end
end

--[[
	Starts watching for what a command does, right before it runs. People are those it names, or nil for a show. isGoing
	says whether its show is still on, and onTouch is called for everybody it reaches, once. With isReplaced they are about to
	get another character without having died.
]]
function Body.Watch(
	people: { Player }?,
	isReplaced: boolean,
	isGoing: () -> boolean,
	onTouch: (touch: Touch) -> ()
): Watch
	local watch: Watch = {
		People = nil,
		IsGoing = isGoing,
		OnTouch = onTouch,
		Touched = {},
		Tools = 0,
		IsRunning = true,
		Ends = nil,
	}
	if people then
		local named: { [Player]: boolean } = {}
		for _, player in people do
			named[player] = true
			local parts = if isReplaced then Characters.Get(player) else nil
			if parts then
				local made = touch(watch, player, parts.Character:GetPivot(), parts.Humanoid.Health, true)
				made.HasDied = true
				keepTools(watch, made)
			end
		end
		watch.People = named
	end
	table.insert(watches, watch)
	return watch
end

--- Lets a watch go on for a while, since its command has ended.
function Body.Finish(watch: Watch)
	watch.IsRunning = false
	watch.Ends = os.clock() + AFTER
	task.spawn(function()
		while table.find(watches, watch) do
			if watch.IsGoing() then
				watch.Ends = os.clock() + AFTER
			elseif os.clock() >= (watch.Ends :: number) then
				Body.Close(watch)
				return
			end
			task.wait(LOOK)
		end
	end)
end

--- Whether a watch can still notice something.
function Body.IsWatching(watch: Watch): boolean
	return table.find(watches, watch) ~= nil and isOpen(watch)
end

--- Ends a watch. What it has noticed can still be undone.
function Body.Close(watch: Watch)
	local index = table.find(watches, watch)
	if index then
		table.remove(watches, index)
	end
end

--- Forgets what was remembered about somebody, when nobody can undo it any more.
function Body.Forget(made: Touch)
	for _, tool in made.Tools do
		tool.Copy:Destroy()
	end
	made.Tools, made.Grants = {}, {}
	if latest[made.Player] == made then
		latest[made.Player] = nil
	end
	-- Otherwise a chain of them would stay as long as somebody plays.
	made.Previous = nil
end

--- Gives somebody what they lost, apart from what they have again.
local function giveBack(made: Touch)
	local player = made.Player
	local has: { [string]: number } = {}
	for _, tool in Tools.GetCarried(player) do
		has[tool.Name] = (has[tool.Name] or 0) + 1
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	for _, tool in made.Tools do
		local copy = tool.Copy
		if (has[copy.Name] or 0) > 0 then
			has[copy.Name] -= 1
			copy:Destroy()
		elseif backpack then
			copy.Parent = backpack
			Body.Returned:Fire(player, tool.Lost, copy)
		end
	end
	made.Tools = {}
	local current = PowerTools.ReadAll(player)
	for _, grant in made.Grants do
		if not current[grant.Kind] then
			PowerTools.Renew(grant)
		end
	end
	made.Grants = {}
end

--- Waits until somebody who has died is back, and brings them back if nothing else does. Yields.
local function revive(player: Player): Characters.Parts?
	if not Respawn.IsLoading(player) then
		Respawn.Load(player)
	end
	local deadline = os.clock() + SPAWN_TIME
	while player.Parent == Players and os.clock() < deadline do
		local parts = Characters.Get(player)
		if parts then
			return parts
		end
		task.wait()
	end
	return nil
end

--- Why somebody can't be put back now, or nil.
local function whyNot(made: Touch): string?
	local player = made.Player
	if latest[player] ~= made then
		return "moved"
	end
	for _, name in HELD do
		if Effects.Has(player, name) then
			return "held"
		end
	end
	local character = player.Character
	if character and character ~= made.Character and character ~= made.Next then
		return "respawned"
	end
	return nil
end

--- Gives somebody the health that they had. Returns false when they aren't missing any.
local function heal(parts: Characters.Parts, made: Touch): boolean
	local health = math.min(made.Health, parts.Humanoid.MaxHealth)
	if parts.Humanoid.Health >= health then
		return false
	end
	parts.Humanoid.Health = health
	return true
end

--- Puts somebody back to where they were, alive and standing still. Returns whether that worked, and why not. Yields.
function Body.PutBack(made: Touch): (boolean, string?)
	local player = made.Player
	local reason = whyNot(made)
	if reason then
		return false, reason
	end
	local parts = Characters.Get(player)
	local wasDead = parts == nil
	if not parts then
		if not made.HasDied then
			-- They died of something else since.
			return false, "respawned"
		end
		parts = revive(player)
		if not parts then
			return false, "dead"
		end
		made.Next = player.Character
	end
	if not made.WasMoved then
		latest[player] = made.Previous
		return parts ~= nil and heal(parts, made), nil
	end
	-- Those who are carried up by now would go on from there.
	for _, name in STOPS do
		Effects.Stop(player, name)
	end
	Travel.Load({ [player] = made.Place.Position })
	reason = whyNot(made)
	parts = Characters.Get(player)
	if reason or not parts then
		return false, reason or "respawned"
	end
	local place = Travel.FindSafe(parts, made.Place, made.WasOnGround, made.Character)
	if not place then
		return false, "gone"
	end
	isBeingPutBack[player] = true
	Characters.Teleport(player, place)
	isBeingPutBack[player] = nil
	latest[player] = made.Previous
	if made.HasDied then
		if wasDead then
			parts.Humanoid.Health = math.min(made.Health, parts.Humanoid.MaxHealth)
		end
		giveBack(made)
	elseif made.WasThrown then
		heal(parts, made)
	end
	return true, nil
end

--- Starts to notice what happens to people. Called once at startup.
function Body.Start()
	Characters.Moved:Connect(function(player: Player, from: CFrame, cause: Characters.Cause?)
		if cause then
			-- Whoever was put somewhere by the experience belongs there now.
			latest[player] = if cause == "other" then nil else latest[player]
			return
		end
		local watch, parts = findWatch(player), Characters.Get(player)
		if watch and parts and not isBeingPutBack[player] then
			touch(watch, player, from, parts.Humanoid.Health, true)
		end
	end)
	Effects.Changed:Connect(function(player: Player, name: string, isOn: boolean)
		local watch = if isOn and THROWS[name] then findWatch(player) else nil
		local parts = Characters.Get(player)
		if watch and parts then
			local isMoved = watch.People ~= nil or not STUMBLES[name]
			local made = touch(watch, player, parts.Character:GetPivot(), parts.Humanoid.Health, isMoved)
			made.WasThrown = true
		end
	end)
	Harm.Hurting:Connect(function(player: Player)
		local watch, parts = findWatch(player), Characters.Get(player)
		if watch and parts then
			local made = touch(watch, player, parts.Character:GetPivot(), parts.Humanoid.Health, false)
			made.WasThrown = true
		end
	end)
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		latest[player] = nil
	end)
end

return Body
