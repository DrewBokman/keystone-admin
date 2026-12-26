--!strict
--[[
	Sends each player only the modules that they need.

	Everyone gets the same tree in ReplicatedStorage. With Config.Hidden it only has what every player uses: messages,
	windows that anyone may see, themes, and what runs effects. The rest goes to single players:

	  report     the button that reports somebody, and its form, unless a setting turns it off
	  staff      the command bar, the panel and all behind them, for as long as they have a role above level 0
	  an effect  its module and all it requires, when it starts for the first time

	That arrives in a container in their own PlayerGui, which nobody else's device is told of. A container has the
	modules in folders like those of the tree, and the attribute Size with the number of its descendants, because they
	arrive one by one. Client/Stores/Parts waits for all of them and copies them to where they belong in the tree, so a
	container isn't needed any more after that, and nothing is lost when the experience empties PlayerGui. The remotes
	aren't in there: a player's device couldn't even ask what went wrong if they didn't arrive.

	That Roblox brings everything in PlayerGui to the device can't be taken for granted. So a container that doesn't get
	there is put into Keystone's folder in ReplicatedStorage instead, where others could see it but nothing uses it. The
	device says when the staff's part has started. When it doesn't, the output of the server and the player are told what
	to do. Commands in the chat need none of this.

	What a module requires is in Parts.luau. Without Config.Hidden everything is in the tree and nothing else is sent.
	Either way only the folders Client and Shared of a feature are, and a feature that has neither isn't even named.
	None of this protects anything by itself. The server checks every request, whatever is on the device.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Keystone = script.Parent.Parent
local Disguise = require("@Shared/Disguise")
local Network = require("./Network")
local Parts = require("./Parts")
local Types = require("@Features/AntiCheat/Server/AntiCheat/Types")

export type Bundle = "staff" | "report"

local Delivery = {}

--- The folders that players have in common.
local TREES = { "Shared", "Themes", "Client", "Features" }
--- What a device may have of a feature. The rest of it never leaves the server.
local SIDES = { "Client", "Shared" }
--- The module that says what "@Client" and the like mean, for all modules below the folder that it is in.
local CONFIG = ".config"
--- What each bundle starts with.
local ROOTS: { [Bundle]: { string } } = { staff = { "Client/Staff" }, report = { "Client/Report" } }
--- Folder with the scripts that Replace sends, and what each one is called there.
local SCRIPTS = "Fragments"
local SLOTS: { [Types.Slot]: string } = { "Link", "Body", "Engine", "Face" }
--- Seconds that a container which was taken away stays, so that one which is still arriving isn't cut off.
local TAKE_DELAY = 5
--- Seconds to wait for somebody's PlayerGui when they joined just now.
local GUI_TIMEOUT = 60
--- How often one player can ask again for something that got lost, and seconds until one more time is added.
local MAX_RESENDS = 5
local RESEND_SECONDS = 300
--- How often a container has to be removed from PlayerGui until the next one goes to ReplicatedStorage. One that never
--- arrived there goes at once.
local MAX_REMOVED = 2
--- Seconds that staff's part has to start on a device, before somebody is told. In Studio nothing is far away.
local START_SECONDS = if RunService:IsStudio() then 60 else 180
--- The names of remotes that are kept for each player: two for each script, and those of the copies before.
local MAX_REMOTE_NAMES = 24

--- Losses is how often what is in it got lost before, and IsPublic whether it is in ReplicatedStorage.
type Container = {
	Gui: ScreenGui,
	Name: string,
	Bundle: string,
	Paths: { string },
	Losses: number,
	IsPublic: boolean,
}

--- Modules that the common tree has, by path.
local common: { [string]: boolean } = {}
--- What single players were sent, by path.
local given: { [Player]: { [string]: Container } } = {}
--- The containers they have now, oldest first, and the scripts of Replace by slot.
local containers: { [Player]: { Container } } = {}
local scripts: { [Player]: { [Types.Slot]: ScreenGui } } = {}
--- What was sent again to each player, and when the first of those times is added again.
local resends: { [Player]: { Count: number, Since: number } } = {}
--- Players for whom it was said that they don't get everything, and that something needed another way.
local isReported: { [Player]: boolean } = {}
local isDetourReported: { [Player]: boolean } = {}
--- Players whose device doesn't get what is in PlayerGui, so that they don't have to wait for each part again.
local needsDetour: { [Player]: boolean } = {}
--- Players who were sent staff's part, with a value of its own for each time, until their device says that it runs.
local starting: { [Player]: {} } = {}
--- The names of the latest remotes of each player's scripts, and what they are written on. See Delivery.NameRemotes.
local remoteNames: { [Player]: { string } } = {}
local named: { [Player]: Instance } = {}
--- Every container that a player was sent.
local own: { [Instance]: boolean } = {}
local lastId = 0

--- Where the module of each effect is, by the name of the effect.
local effects: { [string]: string } = {}
for path in Parts do
	local name = string.match(path, "^Client/Effects/([^/]+)$")
		or string.match(path, "^Features/[^/]+/Client/Effects/([^/]+)$")
	if name then
		effects[name] = path
	end
end

--- Whether a path is of something that a device may have.
local function isForDevices(path: string): boolean
	local names = string.split(path, "/")
	return table.find(SIDES, if names[1] == "Features" then names[3] else names[1]) ~= nil
		or names[1] == "Themes"
end

--- A copy of each module without the modules in it, made when it is first sent.
local templates: { [string]: Instance } = {}

--- Finds a module by its path. Nil when it was deleted from this copy of Keystone.
local function find(path: string): Instance?
	local at: Instance? = Keystone
	for _, name in string.split(path, "/") do
		at = at and at:FindFirstChild(name)
	end
	return at
end

local function getTemplate(path: string): Instance
	local template = templates[path]
	if not template then
		local source = find(path) :: Instance
		template = source:Clone()
		for _, child in template:GetChildren() do
			if child:IsA("LuaSourceContainer") or child:IsA("Folder") then
				child:Destroy()
			end
		end
		templates[path] = template
	end
	return template
end

--- Adds a module and everything it requires to a set. A module inside of another one can't be there without it.
local function collect(path: string, into: { [string]: boolean })
	if into[path] or not Parts[path] or not isForDevices(path) or not find(path) then
		return
	end
	into[path] = true
	for _, required in string.split(Parts[path], " ") do
		collect(required, into)
	end
	local parent = string.match(path, "^(.*)/")
	while parent do
		collect(parent, into)
		parent = string.match(parent, "^(.*)/")
	end
end

--- What collect finds for one module, which is the same every time.
local closures: { [string]: { string } } = {}

--- Every module that has to be there for these to work, in no particular order.
local function getNeeded(roots: { string }): { string }
	local first = roots[1]
	if #roots == 1 and closures[first] then
		return closures[first]
	end
	local needed: { [string]: boolean } = {}
	for _, root in roots do
		collect(root, needed)
	end
	local paths = {}
	for path in needed do
		table.insert(paths, path)
	end
	if #roots == 1 then
		closures[first] = paths
	end
	return paths
end

--- Puts copies of modules into a container, in the same folders as here.
local function build(paths: { string }, container: Instance)
	-- A module comes before those in it.
	table.sort(paths)
	for _, path in paths do
		local at = container
		local names = string.split(path, "/")
		for index = 1, #names - 1 do
			local folder = at:FindFirstChild(names[index])
			if not folder then
				folder = Instance.new("Folder")
				folder.Name = names[index]
				folder.Parent = at
			end
			at = folder :: Instance
		end
		getTemplate(path):Clone().Parent = at
	end
end

--- Puts a copy of the module with the aliases where they count for all modules in a tree.
local function addConfig(tree: Instance)
	(find(CONFIG) :: Instance):Clone().Parent = tree
end

--- A copy of the folder with the features that has only what devices may have.
local function copyFeatures(): Folder
	local all = Instance.new("Folder")
	all.Name = "Features"
	for _, feature in (Keystone :: any).Features:GetChildren() do
		local copy = Instance.new("Folder")
		copy.Name = feature.Name
		for _, side in SIDES do
			local folder = feature:FindFirstChild(side)
			if folder then
				folder:Clone().Parent = copy
			end
		end
		if copy:FindFirstChildWhichIsA("Instance") then
			copy.Parent = all
		end
	end
	return all
end

--- Puts something into a player's PlayerGui, which can take a moment to exist when they just joined.
local function place(player: Player, gui: ScreenGui)
	own[gui] = true
	gui.Destroying:Once(function()
		own[gui] = nil
	end)
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		gui.Parent = playerGui
		return
	end
	task.spawn(function()
		local late = player:WaitForChild("PlayerGui", GUI_TIMEOUT)
		if late and own[gui] and player.Parent == Players then
			gui.Parent = late
		else
			gui:Destroy()
		end
	end)
end

local function newContainer(): ScreenGui
	lastId += 1
	local gui = Instance.new("ScreenGui")
	gui.Name = Disguise.Get(`KeystonePart{lastId}`)
	gui.ResetOnSpawn = false
	gui.Enabled = false
	return gui
end

--- Tells when staff's part hasn't started on a device after a while. Something may be wrong that nobody thought of, and
--- the device could be unable to say so, or never have asked for anything.
function Delivery.AwaitStart(player: Player)
	if not Disguise.IsOn() then
		return
	end
	local mark = {}
	starting[player] = mark
	task.delay(START_SECONDS, function()
		if starting[player] ~= mark or player.Parent ~= Players then
			return
		end
		starting[player] = nil
		warn(
			`[Keystone] The command bar and the panel haven't started for {player.Name} within {START_SECONDS} seconds. `
				.. "Commands in the chat work without them. If they don't come either when this player rejoins, set "
				.. "Config.Hidden = false."
		)
		Network.Toast(
			player,
			"The command bar and the panel haven't reached your device yet. Commands in the chat work. If they don't come "
				.. "either when you rejoin, the owner can set Config.Hidden = false.",
			"warning"
		)
	end)
end

--- Notes that staff's part runs on a player's device.
function Delivery.NoteStarted(player: Player)
	starting[player] = nil
end

--- Sends what a player is still missing of some modules and all that these require. Losses is how often that was tried
--- in vain, and with isPublic it goes to where every device gets it.
local function send(player: Player, roots: { string }, bundle: string, losses: number?, isPublic: boolean?)
	if player.Parent ~= Players then
		return
	end
	local has = given[player] or {}
	given[player] = has
	local missing = {}
	for _, path in getNeeded(roots) do
		if not common[path] and not has[path] then
			table.insert(missing, path)
		end
	end
	if #missing == 0 then
		return
	end

	local gui = newContainer()
	build(missing, gui)
	gui:SetAttribute("Size", #gui:GetDescendants())
	local home = Network.GetFolder()
	local container: Container = {
		Gui = gui,
		Name = gui.Name,
		Bundle = bundle,
		Paths = missing,
		Losses = losses or 0,
		IsPublic = home ~= nil and (isPublic or needsDetour[player]) == true,
	}
	for _, path in missing do
		has[path] = container
	end
	containers[player] = containers[player] or {}
	table.insert(containers[player], container)
	if container.IsPublic then
		own[gui] = true
		gui.Destroying:Once(function()
			own[gui] = nil
		end)
		gui.Parent = home
	else
		place(player, gui)
	end
	if bundle == "staff" and not losses then
		Delivery.AwaitStart(player)
	end
	-- Before anything that needs it. The device keeps what comes after it until all of it is there.
	Network.Push(player, "parts", { Names = { container.Name } })
end

--- Forgets that a player has what is in a container.
local function forget(player: Player, container: Container)
	local list = containers[player]
	local index = list and table.find(list, container)
	if index then
		table.remove(list, index)
	end
	for _, path in container.Paths do
		if given[player][path] == container then
			given[player][path] = nil
		end
	end
end

--- Points out modules that somebody added without telling scripts/parts.luau.
local function reportUnlisted(instance: Instance, path: string)
	if instance:IsA("LuaSourceContainer") and not Parts[path] then
		warn(
			`[Keystone] {path} isn't in Server/Parts, so players don't get it. Run scripts/parts.luau, or set `
				.. "Config.Hidden to false."
		)
	end
	for _, child in instance:GetChildren() do
		reportUnlisted(child, `{path}/{child.Name}`)
	end
end

--- Fills the folder that everyone gets. The folders in it say how many descendants they have, for Client/Main.
function Delivery.Fill(replicated: Instance)
	Disguise.Share(replicated)
	addConfig(replicated)
	if not Disguise.IsOn() then
		for _, name in TREES do
			local copy = if name == "Features"
				then copyFeatures()
				else (Keystone :: any)[name]:Clone() :: Instance
			copy:SetAttribute("Size", #copy:GetDescendants())
			copy.Parent = replicated
		end
		for path in Parts do
			common[path] = true
		end
		return
	end

	for _, name in TREES do
		-- Anyone may add themes, and they are sent whether they are in Parts or not.
		if name ~= "Themes" then
			reportUnlisted(if name == "Features" then copyFeatures() else (Keystone :: any)[name], name)
		end
	end
	for path in Parts do
		local source = find(path)
		-- Scripts start by themselves, and any theme may be chosen for anyone.
		if source and (source:IsA("BaseScript") or string.find(path, "^Themes/")) then
			collect(path, common)
		end
	end
	local paths = {}
	for path in common do
		table.insert(paths, path)
	end
	local all = Instance.new("Folder")
	build(paths, all)
	-- As they are, with what the owner has put into them.
	local themes = (Keystone :: any).Themes:Clone() :: Instance
	(all :: any).Themes:Destroy()
	themes.Parent = all
	for _, name in TREES do
		local copy = all:FindFirstChild(name) or Instance.new("Folder")
		copy.Name = name
		copy:SetAttribute("Size", #copy:GetDescendants())
		copy.Parent = replicated
	end
end

--- Sends what a player is still missing of a bundle.
function Delivery.Give(player: Player, bundle: Bundle)
	send(player, ROOTS[bundle], bundle)
end

--- Sends an effect that is about to start for a player, unless they have it already.
function Delivery.GiveEffect(player: Player, name: string)
	local path = effects[name]
	if path then
		send(player, { path }, name)
	end
end

--- Takes a bundle away again. The device is told to forget it. That doesn't undo that it had it.
function Delivery.Take(player: Player, bundle: Bundle)
	local names = {}
	for _, container in table.clone(containers[player] or {}) do
		if container.Bundle == bundle then
			forget(player, container)
			table.insert(names, container.Name)
			task.delay(TAKE_DELAY, function()
				container.Gui:Destroy()
			end)
		end
	end
	if bundle == "staff" then
		starting[player] = nil
	end
	if #names > 0 then
		Network.Push(player, "parts", { Drop = names })
	end
end

--- What may be the reason that something in PlayerGui doesn't arrive, by what the device has seen. A script of the
--- server can't be it when it was removed: then the device would have got a new one.
local function explain(isRemoved: boolean): string
	return if isRemoved
		then "something on their device removes it from PlayerGui. If a LocalScript of this game empties PlayerGui, let it "
			.. "leave alone what it didn't make"
		else "Roblox didn't bring it to their device in time, which a very slow connection can be the reason for"
end

--- Says once for each player that something had to be put where others can see it.
local function reportDetour(player: Player, isRemoved: boolean)
	if not isDetourReported[player] then
		isDetourReported[player] = true
		warn(
			`[Keystone] {player.Name} didn't get a part of Keystone through PlayerGui: {explain(isRemoved)}. It is in `
				.. "ReplicatedStorage for them now, where everyone's device can see it. If the command bar or an effect "
				.. "is still missing, set Config.Hidden = false."
		)
	end
end

--- Says once for each player that they don't get something at all.
local function reportLost(player: Player, container: Container)
	if isReported[player] then
		return
	end
	isReported[player] = true
	warn(
		`[Keystone] {player.Name} doesn't get all of Keystone, neither through PlayerGui nor through ReplicatedStorage. `
			.. "Set Config.Hidden = false, which gives everyone all of it from the start. Commands in the chat still work."
	)
	if container.Bundle == "staff" then
		-- This says it already.
		starting[player] = nil
		Network.Toast(
			player,
			"The command bar and the panel can't reach your device. The owner can set Config.Hidden = false. Commands in "
				.. "the chat still work.",
			"warning"
		)
	end
end

--- Sends a container again that never arrived in full, for example because the experience emptied PlayerGui. The name
--- comes from the device, and whether it saw something remove it there. Does nothing when there is no such container, or
--- when it was lost too often.
function Delivery.Resend(player: Player, lost: unknown, isRemoved: unknown)
	for _, container in table.clone(containers[player] or {}) do
		if container.Name ~= lost then
			continue
		end
		local now = os.clock()
		local state = resends[player] or { Count = 0, Since = now }
		resends[player] = state
		local back = math.min(state.Count, (now - state.Since) // RESEND_SECONDS)
		state.Count -= back
		state.Since = if state.Count == 0 then now else state.Since + back * RESEND_SECONDS
		if state.Count >= MAX_RESENDS then
			reportLost(player, container)
			continue
		end
		state.Count += 1
		forget(player, container)
		container.Gui:Destroy()
		local losses = container.Losses + 1
		local isPublic = container.IsPublic or isRemoved ~= true or losses >= MAX_REMOVED
		if isPublic then
			needsDetour[player] = true
			reportDetour(player, isRemoved == true)
		end
		send(player, container.Paths, container.Bundle, losses, isPublic)
	end
end

--- The names of all containers with modules that a player's device should have.
function Delivery.GetNames(player: Player): { string }
	local names = {}
	for _, container in containers[player] or {} do
		table.insert(names, container.Name)
	end
	return names
end

--- Writes the names of the remotes of a player's scripts on something that only this player gets, as its attribute
--- Remotes, separated by commas. Follows them until it is called again, with nil for nothing. On the device those remotes
--- aren't in their containers any more, so Dex couldn't tell that they are Keystone's.
function Delivery.NameRemotes(player: Player, target: Instance?)
	named[player] = target :: any
	if target then
		target:SetAttribute("Remotes", table.concat(remoteNames[player] or {}, ","))
	end
end

--- Copies modules and all that they require into a container that something else sends, such as Dex. The container gets
--- the aliases as well, since what is in one may be anywhere on the device.
function Delivery.Copy(roots: { string }, container: Instance)
	addConfig(container)
	build(getNeeded(roots), container)
end

--- Sends a new copy of one script in a new container, in place of the last one for that slot. Returns its channel, or
--- nil when there is no such script. The script finds it as the only RemoteEvent next to it, and the container has the
--- attribute Size like any other. The script is the child of the folder Fragments with the name of the slot, and is
--- copied with everything in it. There also is an UnreliableRemoteEvent next to the channel.
---
--- On the device the script and both remotes leave PlayerGui as soon as they are there, unless stays is true. Here they
--- are where they were. So the remotes have names of their own that tell nobody which script or container they belong to.
function Delivery.Replace(player: Player, slot: Types.Slot, stays: boolean?): RemoteEvent?
	local folder = Keystone:FindFirstChild(SCRIPTS)
	local source = folder and folder:FindFirstChild(SLOTS[slot])
	if not source or player.Parent ~= Players then
		return nil
	end
	local mine = scripts[player] or {}
	scripts[player] = mine
	if mine[slot] then
		mine[slot]:Destroy()
	end
	local gui = newContainer()
	local copy = source:Clone()
	copy.Name = Disguise.Get(`Keystone{SLOTS[slot]}`)
	for _, inner in copy:GetDescendants() do
		inner.Name = Disguise.Get(`Keystone{inner.Name}`)
	end
	copy.Parent = gui
	local channel = Instance.new("RemoteEvent")
	channel.Name = Disguise.Draw("KeystoneChannel")
	channel.Parent = gui
	local quick = Instance.new("UnreliableRemoteEvent")
	quick.Name = Disguise.Draw("KeystoneQuick")
	quick.Parent = gui
	-- Only where the folder is that everyone has. The names of the remotes would tell which of them are really used.
	local home = Network.GetFolder()
	gui:SetAttribute("Home", if home then home.Name else nil)
	gui:SetAttribute("Stay", if stays then true else nil)
	gui:SetAttribute("Size", #gui:GetDescendants())
	mine[slot] = gui
	local names = remoteNames[player] or {}
	remoteNames[player] = names
	table.insert(names, channel.Name)
	table.insert(names, quick.Name)
	while #names > MAX_REMOTE_NAMES do
		table.remove(names, 1)
	end
	-- Before the remotes are there.
	Delivery.NameRemotes(player, named[player])
	place(player, gui)
	return channel
end

--- Takes the script of a slot away from a player.
function Delivery.Withdraw(player: Player, slot: Types.Slot)
	local mine = scripts[player]
	if mine and mine[slot] then
		mine[slot]:Destroy()
		mine[slot] = nil
	end
end

--- The containers that a player has of their own.
function Delivery.GetContainers(player: Player): { Instance }
	local list: { Instance } = {}
	for _, container in containers[player] or {} do
		table.insert(list, container.Gui)
	end
	for _, gui in scripts[player] or {} do
		table.insert(list, gui)
	end
	return list
end

--- Whether an instance is part of what was sent to somebody.
function Delivery.IsOwn(instance: Instance): boolean
	local at: Instance? = instance
	while at do
		if own[at] then
			return true
		end
		at = at.Parent
	end
	return false
end

--- Every container that anyone was sent.
function Delivery.GetAll(): { Instance }
	local list = {}
	for gui in own do
		table.insert(list, gui)
	end
	return list
end

Players.PlayerRemoving:Connect(function(player)
	task.defer(function()
		for _, container in containers[player] or {} do
			if container.IsPublic then
				-- What is in PlayerGui goes with it.
				container.Gui:Destroy()
			end
		end
		for _, gui in Delivery.GetContainers(player) do
			own[gui] = nil
		end
		given[player], containers[player], scripts[player] = nil, nil, nil
		resends[player], isReported[player], isDetourReported[player] = nil, nil, nil
		needsDetour[player], starting[player] = nil, nil
		remoteNames[player], named[player] = nil, nil
	end)
end)

return Delivery
