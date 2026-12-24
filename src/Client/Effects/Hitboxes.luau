--!strict
--[[
	Draws the size that body parts have on this device over the characters. The colour tells what
	stands out: parts much larger than the rest of the body, and parts whose size here isn't the
	one on the server. Those are listed in a label as well.

	Params: UserIds, or none for everyone else, and Hidden with those to leave out. The server sends
	the sizes it has when they change, and Hidden when it changes.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Marks = require(script.Parent.Overlay.Marks)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Theme = require(Client.Theme)

type ServerSize = { Size: Vector3, Enlarged: boolean }

--- Seconds in which everyone is looked at once.
local INTERVAL = 0.25
--- Studs from the camera, and people at a time, that get boxes. The rest is only checked.
local RANGE = 300
local MAX_PEOPLE = 20
--- Studs that sizes may differ before it counts.
local TOLERANCE = 0.05
--- Parts named in a label before it only counts them.
local MAX_NAMED = 3

type Person = { Player: Player, Distance: number }
--- A box, and what it was last set to, so that only what changes is written.
type Box = { Adornment: BoxHandleAdornment, Size: Vector3?, Color: Color3? }
--- The boxes of one person, by body part.
type Body = { [BasePart]: Box }

local function describe(size: Vector3): string
	local function round(value: number): number
		return math.round(value * 10) / 10
	end
	return `{round(size.X)} x {round(size.Y)} x {round(size.Z)}`
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local userIds: { number }? = params.UserIds
	local hidden: { number } = params.Hidden or {}
	local scope = Scope.new()
	local folder: Folder = New(scope, "Folder", { Name = "KeystoneHitboxes", Parent = Workspace })
	local marks = Marks.Add({ UserIds = userIds, Hidden = hidden, Notes = {} })
	scope:Add(marks.Remove)

	local serverSizes: { [number]: { [string]: ServerSize } } = {}
	local bodies: { [Player]: Body } = {}
	--- Boxes nobody uses, to be used again.
	local spare: { Box } = {}

	local function release(body: Body, part: BasePart)
		local box = body[part]
		body[part] = nil
		box.Adornment.Adornee = nil :: any
		box.Adornment.Visible = false
		table.insert(spare, box)
	end

	local function clear(player: Player)
		for part in bodies[player] or {} do
			release(bodies[player], part)
		end
		bodies[player] = nil
	end

	local function getBox(body: Body, part: BasePart): Box
		local current = body[part]
		if current then
			return current
		end
		local box: Box = table.remove(spare)
			or {
				Adornment = New(scope, "BoxHandleAdornment", {
					AlwaysOnTop = true,
					ZIndex = 1,
					Transparency = 0.65,
					Parent = folder,
				}) :: BoxHandleAdornment,
			}
		body[part] = box
		box.Adornment.Adornee = part
		box.Adornment.Visible = true
		return box
	end

	local function draw(box: Box, size: Vector3, color: Color3)
		if box.Size ~= size then
			box.Size = size
			box.Adornment.Size = size
		end
		if box.Color ~= color then
			box.Color = color
			box.Adornment.Color3 = color
		end
	end

	--- What a part should be pointed out for, and how to colour it.
	local function judge(name: string, size: Vector3, known: ServerSize?): (string, string?)
		if known and not size:FuzzyEq(known.Size, TOLERANCE) then
			return "Danger", `{name} {describe(size)}, server {describe(known.Size)}`
		elseif known and known.Enlarged then
			return "Warning", `{name} {describe(size)}`
		end
		return "SyntaxPlayer", nil
	end

	local function look(player: Player, isShown: boolean)
		local character = player.Character
		if not character or not character:IsDescendantOf(Workspace) then
			clear(player)
			marks.SetNote(player.UserId, nil)
			return
		end
		if not isShown then
			clear(player)
		end
		local known = serverSizes[player.UserId] or {}
		local body = bodies[player] or {}
		local findings: { string } = {}
		local present: { [BasePart]: boolean } = {}
		for _, part in character:GetChildren() do
			if not part:IsA("BasePart") then
				continue
			end
			local name, size = part.Name, part.Size
			local color, finding = judge(name, size, known[name])
			if finding then
				table.insert(findings, finding)
			end
			if isShown then
				present[part] = true
				draw(getBox(body, part), size, Theme.color(color):get())
			end
		end
		if isShown then
			bodies[player] = body
			for part in body do
				if not present[part] then
					release(body, part)
				end
			end
		end

		table.sort(findings)
		if #findings > MAX_NAMED then
			local more = #findings - MAX_NAMED
			findings = table.move(findings, 1, MAX_NAMED, 1, {})
			table.insert(findings, `and {more} more`)
		end
		marks.SetNote(player.UserId, if #findings > 0 then table.concat(findings, "\n") else nil)
	end

	local function isMeant(player: Player): boolean
		if table.find(hidden, player.UserId) then
			return false
		end
		return userIds == nil or table.find(userIds :: { number }, player.UserId) ~= nil
	end

	--- Everyone it is about, from the nearest, for one round.
	local function listPeople(): { Person }
		local camera = Workspace.CurrentCamera
		local from = if camera then camera.CFrame.Position else Vector3.zero
		local found: { Person } = {}
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer and isMeant(player) then
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				table.insert(found, {
					Player = player,
					Distance = if root and root:IsA("BasePart")
						then (root.Position - from).Magnitude
						else math.huge,
				})
			end
		end
		table.sort(found, function(a: Person, b: Person)
			return a.Distance < b.Distance
		end)
		return found
	end

	local people = listPeople()
	local turn, due = 0, 1
	scope:Connect(RunService.PreRender, function(delta: number)
		due += math.max(#people, 1) * delta / INTERVAL
		for _ = 1, math.min(math.floor(due), #people + 1) do
			turn += 1
			local entry = people[turn]
			if entry then
				if entry.Player.Parent == Players and isMeant(entry.Player) then
					look(entry.Player, turn <= MAX_PEOPLE and entry.Distance <= RANGE)
				end
			else
				people = listPeople()
				turn = 0
			end
		end
		due %= 1
	end)
	scope:Connect(Players.PlayerRemoving, function(player: Player)
		clear(player)
		serverSizes[player.UserId] = nil
		marks.SetNote(player.UserId, nil)
	end)

	return function()
		scope:Destroy()
	end, function(data: any)
		if data.Hidden then
			hidden = data.Hidden
			marks.SetHidden(hidden)
			for player in table.clone(bodies) do
				if not isMeant(player) then
					clear(player)
				end
			end
			return
		end
		local changes: { { UserId: number, Parts: { [string]: ServerSize } } } = data
		for _, change in changes do
			local known = serverSizes[change.UserId] or {}
			serverSizes[change.UserId] = known
			for name, size in change.Parts do
				known[name] = size
			end
		end
	end
end
