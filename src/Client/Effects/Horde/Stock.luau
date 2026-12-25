--!strict
--[[
	The bodies of bots: what they are copied from, one for each look and level, and those that wait to be used again. Never makes
	more than the step of detail allows, and slowly takes away what nobody needs any more.
]]

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Figure = require(script.Parent.Figure)
local Full = require(script.Parent.Full)
local Kit = require(script.Parent.Kit)
local Levels = require(script.Parent.Levels)
local Speck = require(script.Parent.Speck)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- What makes and shows the bodies of a level.
type Maker = {
	Prepare: (model: any, look: any) -> Model,
	new: (template: Model, look: any, parent: Instance) -> Body,
	Rest: (body: Body) -> (),
}

--- A look and what is there for it.
type Known = {
	Look: Wire.Look,
	--- By level, what bodies are copied from, and those that wait.
	Templates: { [number]: Model },
	Free: { { Body } },
	--- How many parts and other things its model had when it was last looked at, and when that was.
	Count: number,
	LookedAt: number,
	IsReady: boolean,
}

export type Stock = {
	--- What everything is in.
	Folder: Instance,
	--- Finds the folder of the server with the models.
	FindModels: () -> Instance?,
	Looks: { [number]: Known },
	--- Gray specks that wait, and what they are copied from.
	Gray: Model?,
	GrayFree: { Body },
	--- By level, how many there are, how many of those wait, and since when that is more than it should be.
	Made: { number },
	Waiting: { number },
	IdleSince: { number },
}

--- How many bodies there can be for each that is allowed to be drawn, because some are always on their way.
local SPARE = 1.25
--- Seconds between two looks for a model that isn't there, and without the number of things in it that the server writes on it.
local LOOKS = 0.1
--- Of those that wait, how many may, as a share of those in use and at least. The rest goes after some seconds, a few at once.
local MAY_WAIT, MAY_WAIT_LEAST, IDLE, AT_ONCE = 0.25, 6, 15, 3
--- The attribute of a model with the number of its descendants, which arrive piece by piece.
local SIZE = "Size"

local MAKERS: { Maker } = { Speck :: any, Figure :: any, Full :: any }

local Stock = {}

function Stock.new(folder: Instance, findModels: () -> Instance?): Stock
	return {
		Folder = folder,
		FindModels = findModels,
		Looks = {},
		GrayFree = {},
		Made = { 0, 0, 0 },
		Waiting = { 0, 0, 0 },
		IdleSince = { 0, 0, 0 },
	}
end

--- Destroys a body for good.
local function destroy(stock: Stock, body: Body)
	stock.Made[body.Level] -= 1
	body.Instance:Destroy()
end

local function drop(stock: Stock, known: Known)
	for level, free in known.Free do
		stock.Waiting[level] -= #free
		for _, body in free do
			destroy(stock, body)
		end
	end
	for _, template in known.Templates do
		template:Destroy()
	end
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
		Free = { {}, {}, {} },
		Count = -1,
		LookedAt = -math.huge,
		IsReady = false,
	}
	return old ~= nil
end

--- Whether the whole model of a look is there.
local function isReady(known: Known, model: Instance?): boolean
	if
		not model
		or not model:FindFirstChildOfClass("Humanoid")
		or not model:FindFirstChild("HumanoidRootPart")
		or not model:FindFirstChild("Head")
	then
		return false
	end
	local size, count = model:GetAttribute(Disguise.Get(SIZE)), #model:GetDescendants()
	local isWhole = if type(size) == "number" then count >= size else count == known.Count
	known.Count = count
	return isWhole
end

--- What bodies of a level are copied from, or nil when the model isn't there yet.
local function templateOf(stock: Stock, known: Known, level: number, now: number): Model?
	local template = known.Templates[level]
	if template then
		return template
	elseif not known.IsReady and now - known.LookedAt < LOOKS then
		return nil
	end
	known.LookedAt = now
	local models = stock.FindModels()
	local model = if models then models:FindFirstChild(known.Look.Body) else nil
	known.IsReady = isReady(known, model)
	if not known.IsReady then
		return nil
	end
	template = MAKERS[level].Prepare(model, known.Look)
	known.Templates[level] = template
	return template
end

--- Whether a body for an index is what it should be, and not one of another look or a gray one that could be better.
function Stock.Fits(stock: Stock, index: number, body: Body): boolean
	local known = stock.Looks[index]
	return known ~= nil and body.Look == known.Look
end

--- Whether the model of a look was there the last time that somebody needed it.
function Stock.IsReady(stock: Stock, index: number): boolean
	local known = stock.Looks[index]
	return known ~= nil and known.IsReady
end

--- A body that waits for a look, or nil.
function Stock.Take(stock: Stock, index: number, level: number): Body?
	local known = stock.Looks[index]
	local body = if known then table.remove(known.Free[level]) else nil
	if body then
		stock.Waiting[level] -= 1
	end
	return body
end

--- Takes one away that waits for any look, to make room.
local function makeRoom(stock: Stock, level: number): boolean
	for _, known in stock.Looks do
		local body = table.remove(known.Free[level])
		if body then
			stock.Waiting[level] -= 1
			destroy(stock, body)
			return true
		end
	end
	local gray = if level == 1 then table.remove(stock.GrayFree) else nil
	if gray then
		stock.Waiting[1] -= 1
		destroy(stock, gray)
	end
	return gray ~= nil
end

--- Makes one more body of a level, or returns nil when its model isn't there yet or there are as many as there can be. It waits
--- where nobody sees it.
function Stock.Make(stock: Stock, index: number, level: number, details: Levels.Step, now: number): Body?
	local known = stock.Looks[index]
	local template = if known then templateOf(stock, known, level, now) else nil
	if not known or not template then
		return nil
	elseif
		stock.Made[level] >= math.ceil(details.Kinds[level].Most * SPARE) and not makeRoom(stock, level)
	then
		return nil
	end
	stock.Made[level] += 1
	return MAKERS[level].new(template, known.Look, stock.Folder)
end

--- A gray speck, for one whose look isn't there yet.
function Stock.TakeGray(stock: Stock, details: Levels.Step): Body?
	local body = table.remove(stock.GrayFree)
	if body then
		stock.Waiting[1] -= 1
		return body
	elseif stock.Made[1] >= math.ceil(details.Kinds[1].Most * SPARE) and not makeRoom(stock, 1) then
		return nil
	end
	local template = stock.Gray or Speck.Prepare(nil, nil)
	stock.Gray = template
	stock.Made[1] += 1
	return Speck.new(template, nil, stock.Folder)
end

--- Takes a body back that nobody needs now. Whoever had it moves it out of sight.
function Stock.Give(stock: Stock, body: Body)
	local look, level = body.Look, body.Level
	local known = if look then stock.Looks[look.Index] else nil
	if look and (not known or known.Look ~= look) then
		destroy(stock, body)
		return
	end
	MAKERS[level].Rest(body)
	stock.Waiting[level] += 1
	table.insert(if known then known.Free[level] else stock.GrayFree, body)
end

--- Forgets looks that the server took away and that no bot has any more, and gets those ready to fall apart that never were
--- figures. Uses is how many bots there are by the index of their look. Once in a second or so.
function Stock.Tidy(stock: Stock, uses: { [number]: number })
	local models = stock.FindModels()
	for index, known in stock.Looks do
		local model = if models then models:FindFirstChild(known.Look.Body) else nil
		if model and known.IsReady and not known.Templates[2] then
			known.Templates[2] = Figure.Prepare(model :: Model, known.Look)
		elseif not model and known.IsReady and not uses[index] then
			drop(stock, known)
			stock.Looks[index] = nil
		end
	end
end

--- Takes some of those away that wait for too long. Once in a second or so.
function Stock.Trim(stock: Stock, details: Levels.Step, now: number)
	for level = 1, 3 do
		local made, waiting = stock.Made[level], stock.Waiting[level]
		local most = math.ceil(details.Kinds[level].Most * SPARE)
		local isOver = made > most
		if not isOver and waiting <= MAY_WAIT * (made - waiting) + MAY_WAIT_LEAST then
			stock.IdleSince[level] = now
		elseif isOver or now - stock.IdleSince[level] > IDLE then
			for _ = 1, AT_ONCE * level do
				if not makeRoom(stock, level) then
					break
				end
			end
		end
	end
end

--- Destroys what isn't in the folder. That has to go with its own owner.
function Stock.Clear(stock: Stock)
	for _, known in stock.Looks do
		for _, template in known.Templates do
			template:Destroy()
		end
	end
	if stock.Gray then
		stock.Gray:Destroy()
	end
	table.clear(stock.Looks)
end

return Stock
