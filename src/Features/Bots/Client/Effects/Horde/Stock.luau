--!strict
--[[
	The bodies of bots: what they are copied from, one for each look and level, and those that wait to be used again. Never makes
	more than the step of detail allows, and slowly takes away what nobody needs any more. There is no limit for figures, nor for
	dolls of an avatar that no figure looks like, so that nobody is missing.
]]

local Disguise = require("@Shared/Disguise")
local Clips = require("./Clips")
local Figure = require("./Figure")
local Full = require("./Full")
local Kit = require("./Kit")
local Levels = require("./Levels")
local Puppet = require("./Puppet")
local Rig = require("./Rig")
local Wire = require("@Features/Bots/Shared/HordeWire")

type Body = Kit.Body

--- A look and what is there for it.
export type Known = {
	Look: Wire.Look,
	--- By level, what bodies are copied from, and those that wait. Full ones with an Animator have a model of their own.
	Templates: { [number]: Rig.Template | Figure.Template },
	FullModel: Model?,
	--- Whether no figure looks like it, and what stands in then until there is a doll.
	IsWhole: boolean,
	StandIn: Figure.Template?,
	--- What its joints do, as soon as its model is there.
	Clips: Clips.Set?,
	--- By class.
	Free: { { Body } },
	--- How many times the work of a simple body it is to make one. Roblox fits layered clothes to each.
	Cost: number,
	--- How many parts and other things its model had when it was last looked at, since when, and when that look was.
	Count: number,
	CountedAt: number,
	LookedAt: number,
	IsReady: boolean,
}

export type Stock = {
	--- What everything is in.
	Folder: Instance,
	--- Finds the folder of the server with the models.
	FindModels: () -> Instance?,
	Looks: { [number]: Known },
	--- What the joints of all of them do.
	Clips: Clips.Clips,
	--- Gray ones that wait, and what they are copied from.
	Gray: Rig.Template?,
	GraySet: Clips.Set?,
	GrayFree: { Body },
	--- By class, how many there are, how many of those wait, and since when that is more than it should be.
	Made: { number },
	Waiting: { number },
	IdleSince: { number },
}

--- How many bodies there can be for each that is allowed to be drawn, because some are always on their way.
local SPARE = 1.25
--- Seconds between two looks for a model that isn't there, and without the number of things in it that the server writes on it.
local LOOKS = 0.1
--- After as many seconds without anything new, a model is taken as it is. What never comes must not keep its bots gray.
local PATIENCE = 5
--- Of those that wait, how many may, as a share of those in use and at least. The rest goes after some seconds, a few at
--- once, and more of them when there are hundreds, as after a crowd has come.
local MAY_WAIT, MAY_WAIT_LEAST, IDLE, AT_ONCE, MOST_AT_ONCE = 0.25, 6, 15, 8, 40
--- The attribute of a model with the number of its descendants, which arrive piece by piece.
local SIZE = "Size"

--- How many simple bodies one with layered clothes counts as.
local LAYERED = 3
--- Bodies are counted by class: their level, or this for all dolls that somebody has instead of a figure or of a look that isn't
--- there yet.
local WHOLE = 6
local CLASSES = 6
local FIGURE, DOLL, FULL = Rig.FIGURE, Rig.DOLL, Rig.FULL
--- What moves a gray one: the sketches of Walk, in the size of an older body.
local GRAY: Wire.Look = { Index = 0, Body = "", IsR15 = false, Scale = 1, Foot = 3, Tag = "", Set = {} }

local Stock = {}

function Stock.new(folder: Instance, findModels: () -> Instance?): Stock
	return {
		Folder = folder,
		FindModels = findModels,
		Looks = {},
		Clips = Clips.new(folder),
		GrayFree = {},
		Made = table.create(CLASSES, 0),
		Waiting = table.create(CLASSES, 0),
		IdleSince = table.create(CLASSES, 0),
	}
end

--- With which others the bodies of a look and level are counted.
local function classOf(known: Known, level: number): number
	return if level == DOLL and known.IsWhole then WHOLE else level
end

--- Destroys a body for good.
local function destroy(stock: Stock, body: Body)
	stock.Made[body.Class] -= 1
	body.Instance:Destroy()
end

local function dropTemplates(stock: Stock, known: Known)
	for _, template in known.Templates do
		template.Model:Destroy()
	end
	if known.StandIn then
		known.StandIn.Model:Destroy()
	end
	if known.FullModel then
		known.FullModel:Destroy()
	end
	if known.Clips then
		Clips.Remove(stock.Clips, known.Clips)
	end
end

local function drop(stock: Stock, known: Known)
	for class, free in known.Free do
		stock.Waiting[class] -= #free
		for _, body in free do
			destroy(stock, body)
		end
	end
	dropTemplates(stock, known)
end

--- Takes in what bots with an index look like. Returns whether another look had it before, so that its bodies are of no use.
function Stock.SetLook(stock: Stock, look: Wire.Look): boolean
	local old = stock.Looks[look.Index]
	if old and old.Look.Body == look.Body and old.Look.Tag == look.Tag then
		return false
	end
	if old then
		drop(stock, old)
	end
	stock.Looks[look.Index] = {
		Look = look,
		Templates = {},
		IsWhole = false,
		Free = { {}, {}, {}, {}, {}, {} },
		Cost = 1,
		Count = -1,
		CountedAt = -math.huge,
		LookedAt = -math.huge,
		IsReady = false,
	}
	return old ~= nil
end

--- Whether the whole model of a look is there, or nothing more has come for a while.
local function isReady(known: Known, model: Instance?, now: number): boolean
	if
		not model
		or not model:FindFirstChildOfClass("Humanoid")
		or not model:FindFirstChild("HumanoidRootPart")
		or not model:FindFirstChild("Head")
	then
		return false
	end
	local size, count = model:GetAttribute(Disguise.Get(SIZE)), #model:GetDescendants()
	local isSame = count == known.Count
	if not isSame then
		known.Count, known.CountedAt = count, now
	end
	local isWhole = if type(size) == "number"
		then count >= size or (isSame and now - known.CountedAt >= PATIENCE)
		else isSame
	return isWhole
end

--- The model of a look, or nil when it isn't there yet.
local function modelOf(stock: Stock, known: Known, now: number): Model?
	if not known.IsReady and now - known.LookedAt < LOOKS then
		return nil
	end
	known.LookedAt = now
	local models = stock.FindModels()
	local model = if models then models:FindFirstChild(known.Look.Body) else nil
	if model and (known.IsReady or isReady(known, model, now)) then
		if not known.IsReady then
			known.IsReady = true
			known.Cost = if model:FindFirstChildWhichIsA("WrapLayer", true) then LAYERED else 1
			-- Now, since it says how all of its dolls are counted.
			local figure = Figure.Prepare(model :: Model, known.Look, false)
			if figure then
				known.Templates[FIGURE] = figure
			else
				known.IsWhole = true
			end
		end
		return model :: Model
	end
	return nil
end

--- What the bodies of a level are copied from that have no Animator, or nil when the model isn't there yet. The full ones of a look
--- with a gait of its own are such bodies as well, with shadows. Also nil for a figure of an avatar that has none.
local function templateOf(
	stock: Stock,
	known: Known,
	level: number,
	now: number
): (Rig.Template | Figure.Template)?
	local template = known.Templates[level]
	if template and known.Clips then
		return template
	end
	local model = modelOf(stock, known, now)
	if not model then
		return nil
	end
	known.Clips = known.Clips or Clips.Add(stock.Clips, known.Look, model)
	template = known.Templates[level]
	if template or level == FIGURE then
		return template
	end
	local made = Rig.Prepare(model, known.Look, level)
	if level == FULL then
		for _, part in made.Model:GetDescendants() do
			if part:IsA("BasePart") then
				part.CastShadow = true
			end
		end
	end
	known.Templates[level] = made
	return made
end

--- Whether a body for an index is what it should be, and not one of another look or a gray one that could be better.
function Stock.Fits(stock: Stock, index: number, body: Body): boolean
	local known = stock.Looks[index]
	return known ~= nil and body.Look == known.Look and not body.IsStandIn
end

--- Whether no figure looks like it, so that a doll has to do. Not known before its model is there.
function Stock.IsWhole(stock: Stock, index: number): boolean
	local known = stock.Looks[index]
	return known ~= nil and known.IsWhole
end

--- Whether the model of a look was there the last time that somebody needed it.
function Stock.IsReady(stock: Stock, index: number): boolean
	local known = stock.Looks[index]
	return known ~= nil and known.IsReady
end

--- A body that waits for a look, or nil.
function Stock.Take(stock: Stock, index: number, level: number): Body?
	local known = stock.Looks[index]
	if not known then
		return nil
	end
	local class = classOf(known, level)
	while true do
		local body = table.remove(known.Free[class])
		if not body then
			return nil
		end
		stock.Waiting[class] -= 1
		if Kit.IsWhole(body) then
			return body
		end
		destroy(stock, body)
	end
end

--- Forgets a body that something destroyed, or a part of it.
function Stock.Lose(stock: Stock, body: Body)
	destroy(stock, body)
end

--- Takes one away that waits for any look, to make room.
local function makeRoom(stock: Stock, class: number): boolean
	for _, known in stock.Looks do
		local body = table.remove(known.Free[class])
		if body then
			stock.Waiting[class] -= 1
			destroy(stock, body)
			return true
		end
	end
	local gray = if class == WHOLE then table.remove(stock.GrayFree) else nil
	if gray then
		stock.Waiting[WHOLE] -= 1
		destroy(stock, gray)
	end
	return gray ~= nil
end

--- How many bodies of a class there can be.
local function mostOf(class: number, details: Levels.Step): number
	return if class == WHOLE or class == FIGURE
		then math.huge
		else math.ceil(details.Kinds[class].Most * SPARE)
end

--- Whether there can be one more body of a class. One that waits may have to go for it.
local function hasRoom(stock: Stock, class: number, details: Levels.Step): boolean
	return stock.Made[class] < mostOf(class, details) or makeRoom(stock, class)
end

--- Makes one more body of a level, or returns nil when its model isn't there yet or there are as many as there can be. It waits
--- where nobody sees it. The second is how much work that was, compared with a simple one.
function Stock.Make(
	stock: Stock,
	index: number,
	level: number,
	details: Levels.Step,
	now: number
): (Body?, number)
	local known = stock.Looks[index]
	if not known then
		return nil, 0
	elseif level == FULL and not known.Look.Gait then
		local model = known.FullModel
		if not model then
			local source = modelOf(stock, known, now)
			model = if source then Full.Prepare(source, known.Look) else nil
			known.FullModel = model
		end
		if not model or not hasRoom(stock, level, details) then
			return nil, 0
		end
		stock.Made[level] += 1
		return Full.new(model, known.Look, stock.Folder, now), known.Cost
	end
	local template = templateOf(stock, known, level, now)
	local class = classOf(known, level)
	if not template or not hasRoom(stock, class, details) then
		return nil, 0
	end
	stock.Made[class] += 1
	local body =
		Puppet.new(template, level, known.Look, stock.Folder, stock.Clips, known.Clips :: Clips.Set, now)
	body.Class = class
	return body, if level == FIGURE then 1 else known.Cost
end

--- A figure in gray clothes for somebody who has to wait for a doll, or nil when the model isn't there yet.
function Stock.StandIn(stock: Stock, index: number, now: number): Body?
	local known = stock.Looks[index]
	local model = if known then modelOf(stock, known, now) else nil
	if not known or not model then
		return nil
	end
	local template = known.StandIn or Figure.Prepare(model, known.Look, true)
	if not template or #template.Pieces == 0 then
		return nil
	end
	known.StandIn = template
	known.Clips = known.Clips or Clips.Add(stock.Clips, known.Look, model)
	stock.Made[FIGURE] += 1
	local body =
		Puppet.new(template, FIGURE, known.Look, stock.Folder, stock.Clips, known.Clips :: Clips.Set, now)
	body.IsStandIn = true
	return body
end

--- A gray one, for somebody whose look isn't there yet.
function Stock.TakeGray(stock: Stock, now: number): Body
	local waiting = table.remove(stock.GrayFree)
	if waiting then
		stock.Waiting[WHOLE] -= 1
		return waiting
	end
	local template = stock.Gray or Rig.Gray()
	local set = stock.GraySet or { Look = GRAY, Model = template.Model, Axes = {}, Clips = {} }
	stock.Gray, stock.GraySet = template, set
	stock.Made[WHOLE] += 1
	local body = Puppet.new(template, DOLL, nil, stock.Folder, stock.Clips, set, now)
	body.Class = WHOLE
	return body
end

--- Takes a body back that nobody needs now. Whoever had it moves it out of sight.
function Stock.Give(stock: Stock, body: Body)
	local look, class = body.Look, body.Class
	local known = if look then stock.Looks[look.Index] else nil
	if body.IsStandIn or look and (not known or known.Look ~= look) then
		destroy(stock, body)
		return
	end
	if body.IsAnimated then
		Full.Rest(body)
	else
		Puppet.Rest(body)
	end
	stock.Waiting[class] += 1
	table.insert(if known then known.Free[class] else stock.GrayFree, body)
end

--- Forgets looks that the server took away and that no bot has any more. Also prepares what is needed for the levels that a look
--- doesn't have yet, and one body for each that can fall apart, or it would have to be made in the moment when that happens. Uses
--- is how many bots there are by the index of their look. Once in a second or so.
function Stock.Tidy(stock: Stock, uses: { [number]: number }, details: Levels.Step, now: number)
	local models = stock.FindModels()
	local hasMade = false
	for index, known in stock.Looks do
		local model = if models then models:FindFirstChild(known.Look.Body) else nil
		if not model and known.IsReady and not uses[index] then
			drop(stock, known)
			stock.Looks[index] = nil
		elseif model and known.IsReady and uses[index] and not hasMade then
			for level = Rig.NEAR, Rig.DOLL, -1 do
				if not known.Templates[level] then
					templateOf(stock, known, level, now)
					hasMade = true
					break
				end
			end
			local isWanted = stock.Waiting[Rig.NEAR] < MAY_WAIT_LEAST
				and stock.Made[Rig.NEAR] < details.Kinds[Rig.NEAR].Most
			if not hasMade and isWanted and #known.Free[Rig.NEAR] == 0 then
				local body = Stock.Make(stock, index, Rig.NEAR, details, now)
				if body then
					Stock.Give(stock, body)
					hasMade = true
				end
			end
		end
	end
end

--- Takes some of those away that wait for too long. Once in a second or so.
function Stock.Trim(stock: Stock, details: Levels.Step, now: number)
	for class = 1, CLASSES do
		local made, waiting = stock.Made[class], stock.Waiting[class]
		local isOver = made > mostOf(class, details)
		if not isOver and waiting <= MAY_WAIT * (made - waiting) + MAY_WAIT_LEAST then
			stock.IdleSince[class] = now
		elseif isOver or now - stock.IdleSince[class] > IDLE then
			for _ = 1, math.clamp(waiting // 15, AT_ONCE, MOST_AT_ONCE) do
				if not makeRoom(stock, class) then
					break
				end
			end
		end
	end
end

--- Destroys what isn't in the folder. That has to go with its own owner.
function Stock.Clear(stock: Stock)
	for _, known in stock.Looks do
		dropTemplates(stock, known)
	end
	if stock.Gray then
		stock.Gray.Model:Destroy()
	end
	Clips.Clear(stock.Clips)
	table.clear(stock.Looks)
end

return Stock
