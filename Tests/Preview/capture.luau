--[[
	Plays scenarios against the real client and turns their screens into PNGs:

		lune run Tests/Preview/capture.luau                  lists the scenarios
		lune run Tests/Preview/capture.luau all              plays all of them
		lune run Tests/Preview/capture.luau bar panel        plays those whose name contains one of the words
		lune run Tests/Preview/capture.luau bar --scale 3    options go to render.mjs, see README.md

	Every capture writes <scenario>-<shot>.json and .png to Tests/Preview/out. Anything the world reported during a
	scenario is printed, and makes the run fail after the pictures are made.

	A scenario is a file in scenarios/ that returns one of these, or a list of them:

		return {
			name = "ban-dialog",
			viewport = Vector2.new(1280, 720),   -- default of the worlds it creates
			backdrop = "game",                   -- game, light, dark, none or all
			run = function(Harness, capture, film)
				local world, client = session(Harness)
				client:tapKey(Enum.KeyCode.Semicolon)
				world:run(0.5)
				capture(client, "open")
				capture(client, "open-close-up", { crop = "CommandBar", scale = 3 })
				client:tapKey(Enum.KeyCode.Semicolon)
				film(client, "closing", { seconds = 0.3, crop = "CommandBar" })
			end,
		}
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Harness = require("../Harness")

export type ShotOptions = {
	backdrop: string?,
	--- "x,y,w,h" in screen pixels, or the name of an instance.
	crop: string?,
	--- Pixels per GUI pixel, 2 by default.
	scale: number?,
	--- false leaves out the Roblox topbar.
	topbar: boolean?,
}

export type Capture = (client: any, shot: string, options: ShotOptions?) -> ()

export type FilmOptions = {
	--- Seconds to film, and between pictures.
	seconds: number,
	every: number?,
	--- Defaults to the whole screen, as for a shot. An instance is where it is in the last picture.
	crop: string?,
	columns: number?,
	backdrop: string?,
}

--- Lets the world run and puts pictures of it on one sheet, to judge an animation by.
export type Film = (client: any, shot: string, options: FilmOptions) -> ()

export type Scenario = {
	name: string,
	viewport: any?,
	--- "desktop", "touch" or "gamepad".
	platform: string?,
	backdrop: string?,
	run: (Harness: typeof(Harness), capture: Capture, film: Film) -> (),
}

local PREVIEW = "Tests/Preview"
local OUT = `{PREVIEW}/out`

local function loadScenarios(): { Scenario }
	local scenarios = {}
	local files = fs.readDir(`{PREVIEW}/scenarios`)
	table.sort(files)
	for _, file in files do
		local name = string.match(file, "^(.+)%.luau$")
		if name then
			local result = require(`./scenarios/{name}`) :: any
			for _, scenario in if result.run then { result } else result do
				table.insert(scenarios, scenario)
			end
		end
	end
	return scenarios
end

--- The harness as a scenario sees it: new worlds get the scenario's viewport and platform, and are remembered.
local function harnessFor(scenario: Scenario, worlds: { any }): typeof(Harness)
	local overrides = {
		new = function(options: { [string]: any }?)
			local merged = table.clone(options or {})
			merged.viewport = merged.viewport or scenario.viewport
			merged.platform = merged.platform or scenario.platform
			local world = Harness.new(merged)
			table.insert(worlds, world)
			return world
		end,
	}
	return setmetatable(overrides, { __index = Harness }) :: any
end

--- Plays one scenario and appends a render job for each picture. Returns whether nothing went wrong.
local function play(scenario: Scenario, jobs: { any }, forcedBackdrop: string?): boolean
	local worlds = {}
	local clean = true

	local function capture(client: any, shot: string, options: ShotOptions?)
		local path = `{OUT}/{scenario.name}-{shot}`
		fs.writeFile(`{path}.json`, serde.encode("json", client:snapshotGui()))
		local given: ShotOptions = options or {}
		local backdrop = forcedBackdrop or given.backdrop or scenario.backdrop or "game"
		for _, name in if backdrop == "all" then { "game", "light", "dark" } else { backdrop } do
			table.insert(jobs, {
				file = `{path}.json`,
				output = if backdrop == "all" then `{path}-{name}.png` else `{path}.png`,
				backdrop = name,
				crop = given.crop,
				scale = given.scale,
				topbar = given.topbar,
			})
		end
	end

	local function film(client: any, shot: string, options: FilmOptions)
		local path = `{OUT}/{scenario.name}-{shot}`
		local every = options.every or 1 / 30
		local frames = {}
		for index = 0, math.round(options.seconds / every) do
			if index > 0 then
				client.world:run(every)
			end
			local file = `{path}-{index}.json`
			fs.writeFile(file, serde.encode("json", client:snapshotGui()))
			table.insert(frames, { file = file, label = `{math.round(index * every * 1000)} ms` })
		end
		table.insert(jobs, {
			frames = frames,
			output = `{path}.png`,
			backdrop = forcedBackdrop or options.backdrop or scenario.backdrop or "game",
			crop = options.crop,
			columns = options.columns,
		})
	end

	local ok, problem = xpcall(scenario.run, function(problem)
		return `{tostring(problem)}\n{debug.traceback(nil, 2)}`
	end, harnessFor(scenario, worlds), capture, film)
	if not ok then
		clean = false
		print(`{scenario.name}: FAILED: {problem}`)
	end
	for _, world in worlds do
		for _, entry in world.errors do
			clean = false
			print(`{scenario.name}: [{entry.side} {entry.kind}] {entry.message}\n{entry.traceback}`)
		end
	end
	return clean
end

local words, rendererOptions = {}, {}
local forcedBackdrop: string?
for _, argument in process.args do
	if #rendererOptions > 0 or string.sub(argument, 1, 2) == "--" then
		table.insert(rendererOptions, argument)
	else
		table.insert(words, argument)
	end
end

local position = table.find(rendererOptions, "--backdrop")
if position then
	-- Decides which pictures there are, so it can't be left to render.mjs.
	forcedBackdrop = rendererOptions[position + 1]
	table.remove(rendererOptions, position + 1)
	table.remove(rendererOptions, position)
end

local scenarios = loadScenarios()
if #words == 0 then
	print("usage: lune run Tests/Preview/capture.luau <scenario>...|all [render.mjs options]")
	for _, scenario in scenarios do
		print(`  {scenario.name}`)
	end
	process.exit(0)
end

local function wanted(name: string): boolean
	for _, word in words do
		if word == "all" or string.find(name, word, 1, true) then
			return true
		end
	end
	return false
end

fs.writeDir(OUT)
local jobs, played, clean = {}, 0, true
for _, scenario in scenarios do
	if wanted(scenario.name) then
		played += 1
		clean = play(scenario, jobs, forcedBackdrop) and clean
	end
end
if played == 0 then
	print(`No scenario matches {table.concat(words, " or ")}`)
	process.exit(2)
end

if #jobs > 0 then
	local list = `{OUT}/jobs.json`
	fs.writeFile(list, serde.encode("json", jobs))
	local result = process.exec(
		"node",
		{ `{PREVIEW}/render.mjs`, "--jobs", list, table.unpack(rendererOptions) },
		{ stdio = "forward" }
	)
	clean = result.ok and clean
end
process.exit(if clean then 0 else 1)
