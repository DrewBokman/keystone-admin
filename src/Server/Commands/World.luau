--!strict
--[[
	Lighting, gravity, music and cleaning up, for everyone in the server.

	The first change to a property remembers what the experience had, so restorelighting can
	put everything back. What the experience sets meanwhile stays as it is, also a new Atmosphere.
]]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local MarketplaceService = game:GetService("MarketplaceService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Registry = require(Server.Registry)
local Spectacle = require(Server.Services.Spectacle)
local States = require(Server.Services.Undo.States)

type Context = Registry.Context

local DAY = 14
local NIGHT = 0
--- Far enough away to never be seen.
local NO_FOG = 1000000
local AUDIO_ASSET_TYPE = 3
--- Longest wait for a sound to load, in seconds.
local LOAD_TIMEOUT = 10

--- What a property was before, and what it was set to here, as the engine rounded it. A new one with each change.
type Saved = { Original: any, Set: any }

local originals: { [Instance]: { [string]: Saved } } = {}
--- What was taken out of Lighting because of the fog.
local hiddenAtmospheres: { Atmosphere } = {}

local music: Sound? = nil
local musicVolume = 50
--- Where music was when it was stopped, so that it can go on there.
local stoppedAt: { [Sound]: number } = setmetatable({}, { __mode = "k" }) :: any
--- Identifies the latest request, so that a slow one can't replace it.
local musicRequest = 0

--- Whether the experience has set a property since it was changed here, and then it knows better. A cycle of day and night
--- moves the time on from wherever it is, which doesn't count.
local function isTheirs(instance: Instance, property: string, saved: Saved): boolean
	return property ~= "ClockTime" and (instance :: any)[property] ~= saved.Set
end

--- Changes a property and remembers its original value for restoreAll.
local function change(instance: Instance, property: string, value: any)
	local properties = originals[instance] or {}
	originals[instance] = properties
	local saved = properties[property]
	if not saved or isTheirs(instance, property, saved) then
		saved = { Original = (instance :: any)[property], Set = nil }
	end
	(instance :: any)[property] = value
	properties[property] = { Original = saved.Original, Set = (instance :: any)[property] }
end

--- Sets the time of day, and tells the shows in the sky, which end when that isn't theirs.
local function setClock(hours: number)
	change(Lighting, "ClockTime", hours)
	Spectacle.ClockSet:Fire(hours)
end

--- Puts one property back. Returns false when it was never changed.
local function restore(instance: Instance, property: string): boolean
	local properties = originals[instance]
	local saved = properties and properties[property]
	if not saved then
		return false
	end
	if not isTheirs(instance, property, saved) then
		(instance :: any)[property] = saved.Original
	end
	properties[property] = nil
	if not next(properties) then
		originals[instance] = nil
	end
	return true
end

--- Puts everything back. Returns false when nothing was changed.
local function restoreAll(): boolean
	local changed = #hiddenAtmospheres > 0 or next(originals) ~= nil
	for instance, properties in table.clone(originals) do
		for property in table.clone(properties) do
			restore(instance, property)
		end
	end
	local hidden = hiddenAtmospheres
	hiddenAtmospheres = {}
	-- Unless the experience has another one by now, such as that of its next map.
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		for _, atmosphere in hidden do
			-- It may have put it somewhere else, or destroyed it, which must not keep the others away.
			if not atmosphere.Parent then
				pcall(function()
					atmosphere.Parent = Lighting
				end)
			end
		end
	end
	return changed
end

local function setFog(distance: number)
	-- Roblox ignores the fog properties while Lighting contains an Atmosphere.
	local found: { Atmosphere } = {}
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") then
			child.Parent = nil
			table.insert(found, child)
		end
	end
	-- If there are any again, the experience has replaced those from before.
	if #found > 0 then
		hiddenAtmospheres = found
	end
	change(Lighting, "FogStart", 0)
	change(Lighting, "FogEnd", distance)
end

--- Reads "14", "14.5" or "14:30" as hours after midnight.
local function readClock(text: string): number?
	local hourText, minuteText = string.match(text, "^(%d%d?):(%d%d)$")
	local time: number? = nil
	if hourText and minuteText then
		local hours, minutes = tonumber(hourText) :: number, tonumber(minuteText) :: number
		time = if minutes < 60 then hours + minutes / 60 else nil
	elseif string.match(text, "^%d+%.?%d*$") then
		time = tonumber(text)
	end
	return if time and time <= 24 then time % 24 else nil
end

local function formatClock(time: number): string
	local minutes = math.round(time * 60) % 1440
	return string.format("%02d:%02d", minutes // 60, minutes % 60)
end

local function stopMusic(): boolean
	musicRequest += 1
	local playing = music
	music = nil
	if playing then
		stoppedAt[playing] = playing.TimePosition
		playing:Destroy()
	end
	return playing ~= nil
end

--- Every property that is changed at the moment, by its name. There are no two instances with the same one.
States.Define("World", {
	Of = "server",
	Noun = "the light, fog or gravity",
	Read = function()
		local changed: { [string]: Saved } = {}
		for _, properties in originals do
			for property, saved in properties do
				changed[property] = saved
			end
		end
		return changed
	end,
	Put = function(_, property: string, before: Saved?)
		local instance: Instance = if property == "Gravity" then Workspace else Lighting
		local saved = originals[instance] and originals[instance][property]
		if saved and isTheirs(instance, property, saved) then
			return false, "The game has changed some of it by itself since, and that stays."
		end
		if before then
			(instance :: any)[property] = before.Set
			originals[instance] = originals[instance] or {}
			originals[instance][property] = before
		else
			restore(instance, property)
		end
		if property == "ClockTime" then
			Spectacle.ClockSet:Fire(Lighting.ClockTime)
		end
		return true
	end,
})

--- Atmospheres that were taken out because of the fog. Those that are out now come back unless they were out before.
States.Define("Atmosphere", {
	Of = "server",
	Noun = "the haze",
	Read = function()
		return { Hidden = if #hiddenAtmospheres > 0 then hiddenAtmospheres else nil }
	end,
	Put = function(_, _, before: { Atmosphere }?, after: { Atmosphere }?)
		for _, atmosphere in after or {} do
			if not atmosphere.Parent then
				pcall(function()
					atmosphere.Parent = Lighting
				end)
			end
		end
		for _, atmosphere in before or {} do
			if atmosphere.Parent == Lighting then
				atmosphere.Parent = nil
			end
		end
		hiddenAtmospheres = before or {}
		return true
	end,
})

--- Plays a sound for everyone in place of the one before.
local function play(sound: Sound)
	if music then
		stoppedAt[music] = music.TimePosition
		music:Destroy()
	end
	music = sound
	sound.Volume = musicVolume / 100
	sound.Parent = SoundService
	sound:Play()
end

local function newMusic(soundId: string): Sound
	local sound = Instance.new("Sound")
	sound.Name = Disguise.Get("KeystoneMusic")
	sound.SoundId = soundId
	sound.Looped = true
	sound.Volume = musicVolume / 100
	return sound
end

States.Define("Music", {
	Of = "server",
	Noun = "the music",
	Read = function()
		return { Music = music, Volume = musicVolume }
	end,
	Put = function(_, part: string, before: any)
		if part == "Volume" then
			musicVolume = before
			if music then
				music.Volume = musicVolume / 100
			end
			return true
		end
		-- Nothing that still loads may start after that.
		stopMusic()
		if not before then
			return true
		end
		local sound = newMusic(before.SoundId)
		play(sound)
		sound.TimePosition = stoppedAt[before] or 0
		return true, nil, sound
	end,
})

--- Things that lie in the world and were cleared away. They are put aside, and gone when nobody can undo that any more.
States.Define("LooseItems", {
	Of = "server",
	Read = function()
		local items: { [Instance]: Instance } = {}
		for _, child in Workspace:GetChildren() do
			if child:IsA("Tool") or child:IsA("Accoutrement") then
				items[child] = child
			end
		end
		return items
	end,
	Put = function(_, item: Instance, before: Instance?)
		return before ~= nil and pcall(function()
			item.Parent = Workspace
		end), nil
	end,
	Drop = function(item: Instance)
		if not item.Parent then
			item:Destroy()
		end
	end,
})

--- Loads a sound on the server. Returns false when Roblox refuses it, for example because it
--- is private. A sound that is merely slow counts as fine. Yields.
local function loadSound(sound: Sound): boolean
	local status: Enum.AssetFetchStatus? = nil
	local finished = false
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ sound }, function(_, result)
				status = result
			end)
		end)
		finished = true
	end)
	local deadline = os.clock() + LOAD_TIMEOUT
	while not finished and os.clock() < deadline do
		task.wait()
	end
	return status ~= Enum.AssetFetchStatus.Failure
end

return Registry.AllowUnattended({
	{
		Name = "time",
		Category = "World",
		Description = "Sets the time of day.",
		Args = {
			{ Name = "time", Type = "string", Description = "Hours from 0 to 24, or a time like 14:30" },
		},
		Undo = { "World" },
		Run = function(context: Context, text: string)
			local time = readClock(text)
			if not time then
				context:Fail(`"{text}" is not a time. Use hours from 0 to 24, or a time like 14:30.`)
			end
			setClock(time :: number)
			return `It is now {formatClock(time :: number)}.`
		end,
	},
	{
		Name = "day",
		Category = "World",
		Description = "Makes it day.",
		Undo = { "World" },
		Run = function()
			setClock(DAY)
			return "It is now day."
		end,
	},
	{
		Name = "night",
		Category = "World",
		Description = "Makes it night.",
		Undo = { "World" },
		Run = function()
			setClock(NIGHT)
			return "It is now night."
		end,
	},
	{
		Name = "brightness",
		Category = "World",
		Description = "Sets how strong sunlight and moonlight are.",
		Args = {
			{ Name = "amount", Type = "number", Description = "2 or 3 is usual", Min = 0, Max = 10 },
		},
		Undo = { "World" },
		Run = function(_: Context, amount: number)
			change(Lighting, "Brightness", amount)
			return `Set the brightness to {Format.Number(amount)}.`
		end,
	},
	{
		Name = "ambient",
		Category = "World",
		Description = "Sets the color of light in shade and indoors.",
		Args = {
			{ Name = "color", Type = "color" },
		},
		Undo = { "World" },
		Run = function(_: Context, color: Color3)
			change(Lighting, "Ambient", color)
			change(Lighting, "OutdoorAmbient", color)
			return `Set the ambient light to #{string.upper(color:ToHex())}.`
		end,
	},
	{
		Name = "fog",
		Category = "World",
		Description = "Fills the world with fog.",
		Args = {
			{
				Name = "distance",
				Type = "number",
				Description = "Studs people can see",
				Min = 10,
				Max = 100000,
			},
		},
		Undo = { "World", "Atmosphere" },
		Run = function(_: Context, distance: number)
			setFog(distance)
			return `Fog now hides everything past {Format.Number(distance)} studs.`
		end,
	},
	{
		Name = "nofog",
		Aliases = { "unfog" },
		Category = "World",
		Description = "Removes all fog and haze.",
		Undo = { "World", "Atmosphere" },
		Run = function()
			setFog(NO_FOG)
			return "Removed the fog."
		end,
	},
	{
		Name = "gravity",
		Aliases = { "grav" },
		Category = "World",
		Description = "Sets gravity, or puts it back to normal when no amount is given.",
		Args = {
			{
				Name = "amount",
				Type = "number",
				Description = "196.2 is usual",
				Optional = true,
				Min = 0,
				Max = 1000,
			},
		},
		Undo = { "World" },
		Run = function(context: Context, amount: number?)
			if amount then
				change(Workspace, "Gravity", amount)
				return `Set gravity to {Format.Number(amount)}.`
			end
			if not restore(Workspace, "Gravity") then
				context:Nothing("Gravity is already normal.")
			end
			return `Gravity is back to {Format.Number(Workspace.Gravity)}.`
		end,
	},
	{
		Name = "restorelighting",
		Aliases = { "restoreworld" },
		Category = "World",
		Description = "Undoes every change to light, time, fog and gravity.",
		Undo = { "World", "Atmosphere" },
		Run = function(context: Context)
			if not restoreAll() then
				context:Nothing("Light, time, fog and gravity have not been changed.")
			end
			return "Light, time, fog and gravity are back to normal."
		end,
	},
	{
		Name = "fullbright",
		Aliases = { "fb" },
		Category = "Camera",
		Description = "Lights up everything on your own screen.",
		Undo = { "Effects" },
		Run = function(context: Context)
			Effects.StartOnClient(context.Executor, "Fullbright")
			return "Everything is bright on your screen. Use unfullbright to stop."
		end,
	},
	{
		Name = "unfullbright",
		Aliases = { "unfb" },
		Category = "Camera",
		Description = "Shows normal lighting on your screen again.",
		Undo = { "Effects" },
		Run = function(context: Context)
			if not Effects.Stop(context.Executor, "Fullbright") then
				context:Fail("Fullbright is not on.")
			end
			return "Your screen shows normal lighting again."
		end,
	},
	{
		Name = "music",
		Category = "World",
		Description = "Plays a sound for everyone, repeating until it is stopped.",
		Args = {
			{ Name = "soundId", Type = "string", Description = "The ID of an audio asset" },
		},
		Undo = { "Music" },
		Run = function(context: Context, text: string)
			local soundId = string.match(text, "^%d+$") or string.match(text, "^rbxassetid://(%d+)$")
			if not soundId then
				context:Fail(`"{text}" is not a sound ID. Use the number from the audio's page.`)
			end

			local known, info = pcall(function()
				return MarketplaceService:GetProductInfoAsync(
					tonumber(soundId) :: number,
					Enum.InfoType.Asset
				)
			end)
			if known and info.AssetTypeId ~= AUDIO_ASSET_TYPE then
				context:Fail(`{soundId} is not a sound.`)
			end

			musicRequest += 1
			local request = musicRequest
			local sound = newMusic(`rbxassetid://{soundId}`)
			if not loadSound(sound) then
				sound:Destroy()
				context:Fail("That sound can't be played. It may not exist or be private to its owner.")
			end
			if request ~= musicRequest then
				sound:Destroy()
				context:Fail("Something else was played or stopped before that sound had loaded.")
			end

			play(sound)
			return `Playing {if known then info.Name else `sound {soundId}`}.`
		end,
	},
	{
		Name = "stopmusic",
		Aliases = { "unmusic" },
		Category = "World",
		Description = "Stops the music started with music.",
		Undo = { "Music" },
		Run = function(context: Context)
			if not stopMusic() then
				context:Nothing("No music is playing.")
			end
			return "Stopped the music."
		end,
	},
	{
		Name = "musicvolume",
		Category = "World",
		Description = "Sets how loud the music is, now and for the next sounds.",
		Args = {
			{ Name = "percent", Type = "number", Min = 0, Max = 100 },
		},
		Undo = { "Music" },
		Run = function(_: Context, percent: number)
			musicVolume = percent
			if music then
				music.Volume = percent / 100
			end
			return `Set the music volume to {Format.Number(percent)}%.`
		end,
	},
	{
		Name = "cleartools",
		Category = "World",
		Description = "Removes tools and accessories that lie loose in the world.",
		Undo = { "LooseItems" },
		Run = function(context: Context)
			local count = 0
			-- Dropped items sit directly in Workspace. Anything deeper is part of the map or worn.
			for _, child in Workspace:GetChildren() do
				if child:IsA("Tool") or child:IsA("Accoutrement") then
					-- Kept for a while, so that it can be undone.
					child.Parent = nil
					count += 1
				end
			end
			if count == 0 then
				context:Nothing("There is nothing to clear.")
			end
			return `Removed {Format.Count(count, "item")}.`
		end,
	},
}, { "fullbright", "unfullbright" })
