--!strict
--- The places of this experience and their names. Asked of Roblox, so a place ID from a message or from memory can be
--- checked with it.

local AssetService = game:GetService("AssetService")
local TeleportService = game:GetService("TeleportService")

--- Seconds that the list counts, and until it is asked for again after that failed.
local KNOWN_SECONDS = 600
local RETRY_SECONDS = 30
--- Characters of a name that are shown.
local MAX_NAME = 40

local Places = {}

local names: { [number]: string } = {}
local loadedAt, triedAt = -math.huge, -math.huge
local loading = false

local function load()
	if loading then
		while loading do
			task.wait()
		end
		return
	end
	loading = true
	triedAt = os.clock()
	local found: { [number]: string } = {}
	local ok = pcall(function()
		local pages = AssetService:GetGamePlacesAsync() :: any
		while true do
			for _, place in pages:GetCurrentPage() do
				found[place.PlaceId] = tostring(place.Name)
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	if ok then
		names, loadedAt = found, os.clock()
	end
	loading = false
end

--- Asks for the list if it is old or missing, so that names are known. Yields.
function Places.Load()
	local now = os.clock()
	if now - loadedAt >= KNOWN_SECONDS and now - triedAt >= RETRY_SECONDS then
		load()
	end
end

--- Whether a place belongs to this experience, or nil when that could not be looked up. Yields.
function Places.IsOwn(placeId: number): boolean?
	if placeId == game.PlaceId then
		return true
	elseif not names[placeId] then
		Places.Load()
	end
	return if names[placeId] then true elseif loadedAt > -math.huge then false else nil
end

--- The name of a place of this experience, as far as it is known already. Doesn't yield.
function Places.GetName(placeId: number): string?
	local name = names[placeId]
	if not name then
		return nil
	end
	local short = string.gsub(name, "%c+", " ")
	local cut = utf8.offset(short, MAX_NAME + 1)
	return if cut then string.sub(short, 1, cut - 1) .. "..." else short
end

--- Finds out in which server of this experience somebody is: its place and its JobId, or nil when they are in none or
--- Roblox doesn't say. Yields.
function Places.Locate(userId: number): { PlaceId: number, JobId: string }?
	local ok, isHere, _, placeId, jobId = pcall(function()
		return TeleportService:GetPlayerPlaceInstanceAsync(userId)
	end)
	if not ok then
		return nil
	elseif isHere then
		return { PlaceId = game.PlaceId, JobId = game.JobId }
	elseif type(placeId) ~= "number" or type(jobId) ~= "string" or jobId == "" then
		return nil
	end
	return if Places.IsOwn(placeId) then { PlaceId = placeId, JobId = jobId } else nil
end

return Places
