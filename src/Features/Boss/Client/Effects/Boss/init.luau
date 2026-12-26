--!strict
--[[
	Draws a fight against a giant with somebody's avatar, for everybody in the server. The server decides everything, see
	Server/Boss: it sends what the giant does as acts, see Shared/BossTimeline, and from the shared clock every device
	works out the same moment of that, also one that joins in the middle.

		Title, Difficulty, Size, Seed
		Folder, Look, Count   where its avatar is, and how many instances belong to it
		At, Ends              server time at which it began, and at which time runs out
		Health, Phase, Act, Weak, Spot, Rows
		Own                   { MayJoin, IsIn } for this player
		Over                  how it ended, once it has. See Finish

	What changes comes as data with the same names, and Own once the server knows the role of somebody who has just come. Besides
	that there are Shots of others, and Hit with what a tool of the experience did in the hand of this player.

	  Giant, Beam, Marks, Blows, Dust, Cracks     what is in the world: it, and what it does to the ground
	  Air                                         the picture
	  Shots, Link                                 the blasters, together with Client/Effects/BossBlaster
	  Bar, Own, Title, Numbers, Finish            what is on the screen
	  Kneel, Downed                               people who are down

	Nothing of the map is moved or changed on this device.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent.Parent.Parent.Client
local Air = require("@self/Air")
local Bar = require("@self/Bar")
local Beam = require("@self/Beam")
local Blows = require("@self/Blows")
local BossBody = require("@Features/Boss/Shared/BossBody")
local Call = require("@Features/Games/Client/Effects/Game/Call")
local Downed = require("@self/Downed")
local Finish = require("@self/Finish")
local Giant = require("@self/Giant")
local Kit = require("@Client/Effects/Disaster/Kit")
local Kneel = require("@self/Kneel")
local Link = require("@self/Link")
local Marks = require("@self/Marks")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Numbers = require("@self/Numbers")
local Own = require("@self/Own")
local Scope = require("@Client/Core/Scope")
local Shots = require("@self/Shots")
local Sounds = require("@Client/Sounds")
local Stage = require("@self/Stage")
local State = require("@Client/Core/State")
local Tiers = require("@self/Tiers")
local Timeline = require("@Features/Boss/Shared/BossTimeline")
local Title = require("@self/Title")

type Row = Stage.Row

--- Seconds between two looks at the clock for what is on the screen, and that the screen takes to clear in the end.
local TICK, LEAVES = 0.2, 0.4
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- How fast the end of the beam goes to where the server says it is, per second.
local FOLLOWS = 14
--- Seconds after which the avatar is drawn even if some of it seems to be missing.
local PATIENCE = 6
--- Studs that a shot flies, as on the server.
local FAR = 300
--- Seconds after the end until the result shows, for both ways of ending.
local WON, LOST = Timeline.BURSTS + 0.7, Timeline.LEAVES + 0.7

--- What it plays, loaded before it is needed.
local SOUNDS = {
	"MeteorHitBig",
	"MeteorHit",
	"MeteorRubble",
	"MeteorRush",
	"ZombieGroan",
	"VolcanoRoar",
	"QuakeThud",
	"QuakeTear",
	"AvalancheGust",
	"HoleHum",
	"FreezeShot",
	"IceBreaks",
	"Confetti",
}

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Everything in the world, which ends without fading.
	local player = Players.LocalPlayer :: Player
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneBoss",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(params.Act.Place),
		Parent = Workspace,
	})
	local stage: Stage.Stage = {
		Tier = Tiers.All[params.Tier] or Tiers.pick(),
		Reduced = Motion.Reduced:get(),
		Base = base,
		Origin = base.Position,
		Rays = RaycastParams.new(),
		Size = params.Size,
		Seed = params.Seed,
		Now = Workspace:GetServerTimeNow(),
		Delta = 0,
		Act = params.Act,
		Acts = {},
		Phase = params.Phase,
		Weak = params.Weak,
		Spot = params.Spot,
		Stand = CFrame.new(params.Act.Place),
		Places = {},
		IsThere = false,
		Eyes = params.Act.Place,
		WeakPlace = params.Act.Place,
		Hands = { params.Act.Place, params.Act.Place },
		Night = 0,
		Strain = 1,
		Wind = Vector3.new(5, 0, 2),
		IsOver = params.Over ~= nil,
	}
	stage.Rays.RespectCanCollide = true
	stage.Rays.FilterType = Enum.RaycastFilterType.Exclude
	--- Marks and rings lie on the ground and not on the heads of people.
	local function noteCharacters()
		local characters: { Instance } = {}
		for _, one in Players:GetPlayers() do
			if one.Character then
				table.insert(characters, one.Character)
			end
		end
		stage.Rays.FilterDescendantsInstances = characters
	end
	scope:Add(Sounds.Preload(SOUNDS))

	------------------------------------------------------------------------------- on the screen
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBossBar",
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = player:WaitForChild("PlayerGui"),
	})
	--- Numbers are at places of the world, where the edges of the screen don't matter.
	local over: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBossNumbers",
		DisplayOrder = 893,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local health, phase = State.value(params.Health), State.value(params.Phase)
	local isIn, mayJoin = State.value(params.Own.IsIn), State.value(params.Own.MayJoin)
	local rows = State.value({} :: { [number]: Row })
	local mine = State.computed(scope, { rows }, function(all: { [number]: Row }): Row?
		return all[player.UserId]
	end)
	local left = State.value(0)
	local isOver = State.value(params.Over ~= nil)
	local entered = State.value(stage.Now - params.At > 1.2)
	local shown = Motion.spring(scope, 0, Motion.Open)
	shown:To(1)
	local barShown = Motion.follow(
		scope,
		State.computed(scope, { entered, isOver }, function(isThere, ended)
			return if isThere and not ended then 1 else 0
		end),
		Motion.Open
	)
	local screen = State.computed(scope, { shown.Value, barShown }, function(value, there)
		return value * there
	end)
	Bar(scope, {
		Layer = layer,
		Title = params.Title,
		Health = health,
		Phase = phase,
		Left = left,
		MayJoin = mayJoin,
		IsIn = isIn,
		Shown = screen,
	})
	Own(scope, layer, mine, screen)
	local call = Call(scope, layer)
	local score, moveNumbers = Numbers(scope, over)
	Downed(scope, scope:Add(New(scope, "Folder", { Name = "KeystoneRoles", Parent = Workspace })), rows)
	Kneel(scope, function()
		return rows:get()
	end, function()
		return isOver:get()
	end)

	local function takeRows(news: { Row })
		local all = table.clone(rows:get())
		for _, row in news do
			local before = all[row.UserId]
			all[row.UserId] = if row.State == "away" then nil else row
			if row.UserId == player.UserId and before and before.State ~= row.State then
				if row.State == "down" then
					-- On a low screen there is no room for that next to their own health.
					call({
						Text = "You're down",
						Detail = if row.Tries > 0
							then "Wait, or let somebody stand next to you"
							else "Somebody has to stand next to you",
						Tone = "bad",
					}, 2.6)
				elseif row.State == "out" then
					call({ Text = "You're out", Detail = "Watch how the others do", Tone = "bad" }, 2.4)
				elseif before.State == "down" and row.State == "up" then
					call({ Text = "Back up!", Tone = "good" }, 1.2)
				end
			end
		end
		rows:set(all)
	end
	takeRows(params.Rows)

	local function finish(result: Finish.Over)
		isOver:set(true)
		stage.IsOver = true
		call(nil)
		local wait = (if result.IsWon then WON else LOST) - (Workspace:GetServerTimeNow() - result.At)
		scope:Delay(math.max(wait, 0), function()
			Finish(scope, layer, params.Title, result, player.UserId, shown.Value)
			Sounds.Play("CountdownEnd")
		end)
	end

	------------------------------------------------------------------------------- in the world
	local updateMarks, addMarks = Marks(scope, stage)
	local playBlows, addBlows = Blows(scope, stage)
	local updateBeam = Beam(scope, stage)
	local updateAir = Air(scope, stage)
	local giant: Giant.Giant? = nil
	local updateGiant: (() -> ())? = nil
	local shots = Shots(scope, stage, function(kind)
		if kind == "weak" and giant then
			giant.Flash()
		end
	end)

	local function takeAct(act: Timeline.Act)
		noteCharacters()
		stage.Act = act
		if act.Kind ~= "beam" then
			stage.Spot = nil
		end
		addMarks(act)
		addBlows(act)
	end
	takeAct(params.Act)

	--- Its avatar, once all of it is here.
	local function findLook(since: number): Model?
		local folder = Client.Parent:FindFirstChild(params.Folder)
		local look = folder and folder:FindFirstChild(params.Look)
		if look and look:IsA("Model") and (#look:GetDescendants() >= params.Count or since > PATIENCE) then
			return look
		end
		return nil
	end

	local began, frame, measured, frames, kept = os.clock(), 0, 0, 0, 1
	local last = os.clock()
	local isNamed = stage.Now - params.At > Timeline.NAMED + 1.5
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		elseif base.Parent ~= Workspace then
			-- The experience may have emptied it, for a new map for example.
			base.Parent = Workspace
		end
		local clock = os.clock()
		stage.Now = Workspace:GetServerTimeNow()
		stage.Delta = math.min(clock - last, 0.1)
		frame += 1
		if frame % 30 == 1 then
			noteCharacters()
			stage.Night = 1 - Timeline.Smooth((Lighting:GetSunDirection().Y + 0.1) / 0.4)
			stage.Strain = kept * if Kit.isCrowded(base) then BESIDE else 1
		end
		-- A device that turns out to be too slow gets less of it, once.
		if frame > 10 and kept == 1 then
			measured += clock - last
			frames += 1
			if measured > MEASURE then
				if measured / frames > SLOW_FRAME then
					kept = STRAINED
				end
				measured, frames = 0, 0
			end
		end
		last = clock
		if not updateGiant then
			local look = findLook(clock - began)
			if look then
				giant, updateGiant = Giant(scope, stage, look)
			end
		end
		local goal: Vector3? = if stage.Act.Kind == "beam" then params.Spot else nil
		local spot = stage.Spot
		stage.Spot = if goal and spot then spot:Lerp(goal, 1 - math.exp(-FOLLOWS * stage.Delta)) else goal
		if updateGiant then
			updateGiant()
			playBlows()
			updateBeam()
		end
		updateMarks()
		updateAir(camera)
		shots.Update()
		moveNumbers()
		if not isNamed and stage.Now - params.Act.At > Timeline.NAMED and stage.Act == params.Act then
			isNamed = true
			Title(scope, layer, params.Title, "Hit the glowing spot, stay out of the red")
		end
	end)
	scope:Add(task.spawn(function()
		while true do
			local now = Workspace:GetServerTimeNow()
			left:set(math.max(math.ceil(params.Ends - now), 0))
			if not entered:get() and now - params.At > 1.2 then
				entered:set(true)
			end
			task.wait(TICK)
		end
	end))

	------------------------------------------------------------------------------- for the blaster
	--- Where a ray hits its body, as it is drawn here.
	local function castBody(from: Vector3, way: Vector3, ends: number): number
		if giant and not stage.IsOver then
			local part, along =
				BossBody.Cast(giant.Skeleton, stage.Places, stage.Stand, from, way, stage.Size)
			if part then
				return math.min(along, ends)
			end
		end
		return ends
	end
	local link: Link.Link = {
		CanShoot = function()
			local row = mine:get()
			return row ~= nil and row.State == "up" and not stage.IsOver
		end,
		Help = function(ray, degrees)
			if degrees <= 0 or not giant then
				return ray
			end
			local way = ray.Direction.Unit
			local isWeakOpen = stage.Weak.Left > 0 and stage.Now > stage.Weak.At
			local chest = (stage.Stand * stage.Places.UpperTorso).Position
			for _, place in if isWeakOpen then { stage.WeakPlace, chest } else { chest } do
				local toward = place - ray.Origin
				local angle = math.deg(math.acos(math.clamp(way:Dot(toward.Unit), -1, 1)))
				-- Near by it is large, and nobody needs any help.
				if angle < degrees then
					return Ray.new(ray.Origin, toward.Unit)
				end
			end
			return ray
		end,
		Guess = function(ray)
			local way = ray.Direction.Unit
			local rays = RaycastParams.new()
			rays.RespectCanCollide = true
			rays.FilterDescendantsInstances = { player.Character :: any }
			rays.FilterType = Enum.RaycastFilterType.Exclude
			local hit = Workspace:Raycast(ray.Origin, way * FAR, rays)
			return ray.Origin + way * castBody(ray.Origin, way, if hit then hit.Distance else FAR)
		end,
		Fire = shots.Fire,
		Score = function(at, damage, kind)
			score(at, damage, kind == "weak")
			if kind == "weak" and giant then
				giant.Flash()
			end
		end,
	}
	Link.Current = link
	scope:Add(function()
		if Link.Current == link then
			Link.Current = nil
		end
	end)
	if params.Over then
		finish(params.Over)
	end

	return function()
		shown:To(0, Motion.Close)
		base.Parent = nil
		scope:Delay(LEAVES, function()
			scope:Destroy()
		end)
	end, function(data: any)
		for _, field in { "Health", "Phase", "Weak", "Spot", "Ends" } do
			if data[field] ~= nil then
				params[field] = data[field]
			end
		end
		if data.Phase then
			stage.Phase = data.Phase
			phase:set(data.Phase)
			if data.Phase >= Timeline.PHASES then
				call({ Text = "It's enraged!", Detail = "Faster, and no more mercy", Tone = "bad" }, 2.2)
			else
				call({ Text = `Phase {data.Phase}`, Detail = "It has new tricks now", Tone = "plain" }, 2)
			end
		end
		if data.Health then
			health:set(data.Health)
		end
		if data.Weak then
			if data.Weak.Left <= 0 and stage.Weak.Left > 0 then
				call({ Text = "Weak spot broken!", Detail = "Hit it now", Tone = "good" }, 1.8)
			end
			stage.Weak = data.Weak
		end
		if data.Own then
			isIn:set(data.Own.IsIn)
			mayJoin:set(data.Own.MayJoin)
		end
		if data.Act and data.Act.Id ~= stage.Act.Id then
			params.Spot = nil
			takeAct(data.Act)
		end
		if data.Rows then
			takeRows(data.Rows)
		end
		for _, shot in data.Shots or {} do
			local from = if shot.UserId ~= player.UserId then Players:GetPlayerByUserId(shot.UserId) else nil
			if from then
				shots.Fire(from, shot.At, shot.Kind)
			end
		end
		if data.Hit then
			score(
				(stage.Stand * CFrame.new(0, 14 * stage.Size, -4 * stage.Size)).Position,
				data.Hit.Damage,
				false
			)
		end
		if data.Over then
			finish(data.Over)
		end
	end
end
