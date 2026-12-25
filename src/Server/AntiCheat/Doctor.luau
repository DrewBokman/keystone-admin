--!strict
--- Looks at how the experience is set up, for ;doctor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPack = game:GetService("StarterPack")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Alerts = require(Server.Services.Alerts)
local Beat = require(script.Parent.Beat)
local Calls = require(Server.Services.Calls)
local Calibration = require(script.Parent.Calibration)
local Checks = require(script.Parent.Checks)
local Floors = require(script.Parent.Movement.Floors)
local Guard = require(script.Parent.Guard)
local Network = require(Server.Network)
local Replay = require(script.Parent.Replay)
local Settings = require(Server.Settings)
local Types = require(script.Parent.Types)

type Finding = Types.Finding

local Doctor = {}

--- Whether reports and replays reach other servers.
local function describeServers(add: (kind: "ok" | "note" | "problem", text: string, id: string?) -> ())
	if not Settings.Moderation.Reports or not Settings.Moderation.CallStaff then
		return
	end
	local problem, isNever = Calls.GetProblem()
	if isNever then
		add(
			"note",
			"Reports can't call staff from other servers here. That needs a published game, and not Studio."
		)
	elseif problem then
		add(
			"problem",
			"Staff in other servers can't be told of reports right now, because Roblox's shared memory or messages don't "
				.. "answer. Reports still work in each server by itself, and it is tried again."
		)
	else
		add("ok", "Reports can call staff from other servers.")
	end
	if not isNever and Replay.GetProblem() then
		add("note", "Replays can't be sent to other servers right now. It is tried again.")
	end
end

--- Instances that are looked at before the server gets a moment for something else.
local CHUNK = 2000
--- Names in one line, and characters in one.
local MAX_NAMES = 8
local MAX_LENGTH = 60

--- The scripts on players' devices, by slot.
local SCRIPTS: { [Types.Slot]: string } = { "Link", "Body", "Engine", "Face" }

--- Studs along both sides from which something loose can be stood on by several people.
local LARGE = 8

--- What the place taught about speed that slopes and a bad connection don't explain.
local SPRINT_FACTOR = 1.2

--- Made by Roblox, for its old chat.
local OLD_CHAT = "DefaultChatSystemChatEvents"

--- The families of what devices say. They share a line, since there are many.
local DEVICE: { [string]: boolean } = { Client = true, Console = true, Liveness = true }

local ORDER: { [string]: number } = { problem = 1, note = 2, ok = 3 }

--- What needs a guard and is used by players. By what it is called in the report.
type Unguarded = { [string]: { string } }

--- Names can contain anything that a script puts there.
local function getPath(instance: Instance): string
	local path = string.gsub(instance:GetFullName(), "%c+", " ")
	return if utf8.len(path) and #path > MAX_LENGTH then `...{string.sub(path, -MAX_LENGTH)}` else path
end

local function listNames(names: { string }): string
	table.sort(names)
	local shown = table.concat(names, ", ", 1, math.min(#names, MAX_NAMES))
	return if #names > MAX_NAMES then `{shown} and {#names - MAX_NAMES} more` else shown
end

local function getKind(instance: Instance): string?
	if instance:IsA("BaseRemoteEvent") or instance:IsA("RemoteFunction") then
		return "Remotes"
	elseif instance:IsA("ProximityPrompt") then
		return "Prompts"
	elseif instance:IsA("ClickDetector") then
		return "Click detectors"
	end
	return nil
end

--- Whether something large is loose and Roblox decides who simulates it. That is then the device of whoever is near, so
--- it can move it, and everybody who stands on it.
local function isLoose(instance: Instance): boolean
	if not instance:IsA("BasePart") or instance.Anchored or instance.AssemblyRootPart ~= instance then
		return false
	end
	local size = instance.Size
	return math.min(size.X, size.Z) >= LARGE
		and instance.CanCollide
		and instance:CanSetNetworkOwnership()
		and instance:GetNetworkOwnershipAuto()
end

--- Whether something is a seat that whoever sits in it can fly around with, such as the one of a chair that isn't
--- anchored. Vehicles have to be loose, and those have something that turns their wheels or pushes them.
local function isLooseSeat(instance: Instance): boolean
	if
		not (instance:IsA("Seat") or instance:IsA("VehicleSeat"))
		or not instance:CanSetNetworkOwnership()
		or not instance:GetNetworkOwnershipAuto()
	then
		return false
	end
	return not Floors.HasMovers(instance)
end

--- What has no guard by kind, the names of what is large and loose, and those of loose seats.
local function look(): (Unguarded, { string }, { string })
	local found: Unguarded = {}
	local loose: { string } = {}
	local seats: { string } = {}
	local seen = 0
	local folder = Network.GetFolder()
	for _, container in { ReplicatedStorage, StarterPack, Workspace } :: { Instance } do
		for _, instance in container:GetDescendants() do
			seen += 1
			if seen % CHUNK == 0 then
				task.wait()
			end
			if container == Workspace and isLoose(instance) then
				table.insert(loose, getPath(instance))
			end
			if container == Workspace and isLooseSeat(instance) then
				table.insert(seats, getPath(instance))
			end
			local kind = getKind(instance)
			if
				kind
				and not Guard.IsGuarded(instance)
				and not (folder and instance:IsDescendantOf(folder))
				and not instance:FindFirstAncestor(OLD_CHAT)
			then
				local names = found[kind] or {}
				found[kind] = names
				table.insert(names, getPath(instance))
			end
		end
	end
	return found, loose, seats
end

--- What is worth knowing, problems first: remotes and prompts without Guard, Server Authority, checks that can't
--- act and why. Only reads names and changes nothing. Yields when there is a lot to look through.
function Doctor.Report(): { Finding }
	local findings = Guard.GetFindings()
	local function add(kind: "ok" | "note" | "problem", text: string, id: string?)
		table.insert(findings, { Kind = kind, Text = text, Id = id })
	end

	if not Settings.AntiCheat.Enabled then
		add("problem", "The settings of this game turn the anti-cheat off. Guard works without it.")
	end

	local unguarded, loose, seats = look()
	if not next(unguarded) then
		add("ok", "Every remote, prompt and click detector that was found has a guard.")
	end
	for kind, names in unguarded do
		add(
			"note",
			if kind == "Remotes"
				then `Remotes without a guard: {listNames(names)}. Those that players' devices call have to check everything themselves.`
				else `{kind} without a guard: {listNames(names)}. They can be used from anywhere.`
		)
	end

	describeServers(add)
	local discord = if Settings.Discord.Enabled then Alerts.GetProblem() else nil
	if discord then
		add("problem", `Alerts don't reach Discord: {discord}. The Settings page says what to do.`)
	end

	if #loose > 0 then
		add(
			"note",
			`Large and loose: {listNames(loose)}. The device of whoever is near moves them, so the anti-cheat doubts what `
				.. "happens on them. Call SetNetworkOwner(nil) on those that people ride."
		)
	end

	if #seats > 0 then
		add(
			"note",
			`Loose seats: {listNames(seats)}. Whoever sits in one can fly around with it, and only their speed is looked at `
				.. "then. Anchor chairs and benches, and call SetNetworkOwner(nil) on what nobody should drive."
		)
	end

	if Workspace.AuthorityMode == Enum.AuthorityMode.Server then
		add("ok", "Server Authority is on, so players' devices don't decide where their characters are.")
	else
		add(
			"note",
			"Server Authority is off, so players' devices decide where their characters are. Keystone looks for "
				.. "movement that isn't possible, but turning it on prevents it. See AuthorityMode of Workspace."
		)
	end

	local factor = Calibration.GetFactor()
	if factor >= SPRINT_FACTOR and not Calibration.GetNormal().Speed then
		add(
			"note",
			string.format(
				"Players here move up to %.1f times as fast as the server's WalkSpeed, probably by a sprint script on "
					.. "their devices. Give its top speed to API.AntiCheat.SetNormal, or set WalkSpeed on the server.",
				factor
			)
		)
	end

	if Settings.AntiCheat.Client then
		if not Calibration.IsClientOn() then
			add(
				"note",
				"The scripts on players' devices are turned off in this game. Turn them on with ;acmode client on."
			)
		elseif Checks.LiveTested.Silence and not Calibration.IsSilenceRare() then
			add(
				"note",
				"A device that doesn't answer is only told to staff. It leads to a kick once 200 longer visits have "
					.. "shown that this almost never happens here by itself."
			)
		end
	end

	local staying: { string } = {}
	local isAnyAway = false
	for slot, count in Beat.CountAway() do
		isAnyAway = isAnyAway or count.Away > 0
		if count.Staying > 0 then
			table.insert(staying, `{SCRIPTS[slot]} on {count.Staying} of {count.Away + count.Staying}`)
		end
	end
	if #staying > 0 then
		add(
			"note",
			`Some of Keystone's scripts have to stay in PlayerGui on players' devices: {listNames(staying)}. They work `
				.. "there, and it is no sign of cheating, but a script that empties PlayerGui stops them."
		)
	elseif isAnyAway then
		add(
			"ok",
			"Keystone's scripts on players' devices have left PlayerGui, so a LocalScript that empties it doesn't stop them."
		)
	end

	local learning: { string } = {}
	local untested: { string } = {}
	local areDevicesUntested = false
	for id, check in Checks.All do
		if check.MaxMode == "watch" then
			continue
		end
		local status = Calibration.GetStatus(id)
		if status.Suspended then
			add(
				"problem",
				`"{check.Name}" is paused here, because it went off for several players at once.`,
				`suspended {id}`
			)
		end
		if status.Question then
			add("problem", `{check.Name}: {status.Question}`, `question {id}`)
		end
		if Checks.GetLimit(id) ~= check.MaxMode then
			if DEVICE[check.Family] then
				areDevicesUntested = true
			else
				table.insert(untested, check.Name)
			end
		elseif status.Reason then
			add("note", `{check.Name}: {status.Reason}`)
		elseif status.Mode ~= "off" and not status.Armed then
			table.insert(learning, check.Name)
		end
	end
	if #learning > 0 then
		add(
			"note",
			`Still learning what is normal here, so they don't act yet: {listNames(learning)}.`,
			"learning"
		)
	end
	if #untested > 0 then
		add("note", `Held back until they have been tried in Roblox with two devices: {listNames(untested)}.`)
	end

	if areDevicesUntested and Settings.AntiCheat.Client then
		add(
			"note",
			"What the scripts on players' devices find is only noted, or told to staff, until it has been tried in Roblox. "
				.. "How to do that is under Live tests in docs/ANTICHEAT.md."
		)
	end

	table.sort(findings, function(a: Finding, b: Finding)
		if a.Kind ~= b.Kind then
			return ORDER[a.Kind] < ORDER[b.Kind]
		end
		return a.Text < b.Text
	end)
	return findings
end

return Doctor
