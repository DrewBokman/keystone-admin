--!strict
--!native
--[[
	What other effects may know and do about bots that this device draws. The effect Horde says who there is while it runs.

		local entry = Sight.Find(id)     -- as it is drawn at this moment, or nil. Only for reading, and only for this frame
		Sight.Flinch(entry)              -- it jerks back a little, as if something had hit it
		Sight.IsClear(from, place)       -- whether nothing of the map is between both. Bots and people don't count

	Only the root of a body leans for that, around its feet. How it looks isn't changed: Roblox would put the whole body together again,
	see Bits.
]]

local Workspace = game:GetService("Workspace")

local Book = require(script.Parent.Book)
local Ground = require(script.Parent.Ground)

type Entry = Book.Entry

--- Seconds that a flinch takes, how much of it goes back, and how far that is, in radians.
local TAKES, JERKS, LEANS = 0.26, 0.25, 0.24
--- How clear a part of the map is at least that counts as a window, or as a wall that nobody sees.
local WINDOW = 0.4

local Sight = {}

local find: ((id: number) -> Entry?)? = nil
--- When somebody was hit. Those who are gone go from here as well.
local flinches: { [Entry]: number } = setmetatable({}, { __mode = "k" }) :: any

--- Lets others ask who there is. Returns a function that ends it.
function Sight.Open(ask: (id: number) -> Entry?): () -> ()
	find = ask
	return function()
		if find == ask then
			find = nil
			table.clear(flinches)
		end
	end
end

--- Who has an id in HordeWire at this moment.
function Sight.Find(id: number): Entry?
	return if find then find(id) else nil
end

--- Begins a flinch. One that hasn't ended goes on, so many blows don't bend anybody over.
function Sight.Flinch(entry: Entry)
	local now, since = os.clock(), flinches[entry]
	-- One of somebody who wasn't drawn since then has never been put back.
	if not since or now - since >= TAKES then
		flinches[entry] = now
	end
end

--- Whether the root of somebody has to be moved because of that. True once more after it has ended, to put it back.
function Sight.IsFlinching(entry: Entry, now: number): boolean
	local since = flinches[entry]
	if since and now - since >= TAKES then
		flinches[entry] = nil
	end
	return since ~= nil
end

--- How far somebody leans back because of that, in radians.
function Sight.LeanOf(entry: Entry, now: number): number
	local since = flinches[entry]
	if not since then
		return 0
	end
	local share = (now - since) / TAKES
	if share >= 1 then
		return 0
	end
	return LEANS * if share < JERKS then share / JERKS else ((1 - share) / (1 - JERKS)) ^ 2
end

--- Whether somebody at one place could see another one, as far as the map goes. One ray.
function Sight.IsClear(from: Vector3, place: Vector3): boolean
	local hit = Workspace:Raycast(from, place - from, Ground.Rays)
	return hit == nil or hit.Instance.Transparency >= WINDOW
end

return Sight
