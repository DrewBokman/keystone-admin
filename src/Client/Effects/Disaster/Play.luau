--!strict
--[[
	Runs a show that follows from the shared clock, from its first frame to its last.

		return Play({
			Over = function(params) return Timeline.times(params.Seconds) end,
			Stop = Timeline.STOP,
			Build = function(scope, params, stage)
				return function(stage) ... end, base     -- every frame, and the part that holds everything
			end,
		})

	Params have At, the server's time at which it began, and Ends when somebody has stopped it, which can also come later. It
	gets fainter then, as stage.Left says, and nothing jumps. Whoever joins in the middle sees that moment.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(script.Parent.Kit)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)

export type Stage = {
	--- Seconds since it began, and since the last frame.
	T: number,
	Delta: number,
	Camera: Camera,
	Eye: Vector3,
	--- From 1 to 0 after somebody has stopped it.
	Left: number,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- What is left of particles on a device that is too slow, and next to another large show.
	Strain: number,
}
export type Params = { [string]: any }
export type Update = (stage: Stage) -> ()
export type Show = {
	--- When nothing of it is left, in seconds since it began.
	Over: (params: Params) -> number,
	--- Seconds in which it goes away when somebody stops it.
	Stop: number,
	Build: (scope: Scope.Scope, params: Params, stage: Stage) -> (Update, BasePart),
}

--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- Frames between two looks at whether there is one, and those at the beginning that say nothing.
local LOOKS, FIRST = 30, 10

return function(show: Show): (params: Params) -> (() -> (), (data: any) -> ())
	return function(params)
		local scope = Scope.new()
		local over = show.Over(params)
		local update: Update? = nil
		local base: BasePart? = nil
		local stage: Stage = {
			T = 0,
			Delta = 0,
			Left = 1,
			Reduced = Motion.Reduced:get(),
			Strain = 1,
		} :: any
		local frames, measured, count, kept, beside = 0, 0, 0, 1, 1
		local last = os.clock()

		scope:Connect(RunService.PreRender, function(delta: number)
			local camera = Workspace.CurrentCamera
			if not camera then
				return
			end
			local eye = camera.CFrame.Position
			if not (eye.Magnitude < math.huge) then
				-- Other scripts can put it nowhere for a moment.
				return
			end
			-- A clock that isn't quite the server's can be a moment early.
			local t = math.max(Workspace:GetServerTimeNow() - params.At, 0)
			local ends: number? = params.Ends
			stage.Left = if ends then 1 - math.clamp((params.At + t - ends) / show.Stop, 0, 1) else 1
			-- The game may have emptied the Workspace, for a new map for example.
			if t > over or stage.Left <= 0 or (base and base.Parent ~= Workspace) then
				scope:Destroy()
				return
			end
			stage.T, stage.Delta, stage.Camera, stage.Eye = t, delta, camera, eye
			stage.Reduced = stage.Reduced or Motion.Reduced:get()
			local run = update
			if not run then
				local made
				run, made = show.Build(scope, params, stage)
				made.Parent = Workspace
				update, base = run, made
			end
			-- A device that turns out to be too slow gets less of it, for good.
			local now = os.clock()
			if frames > FIRST and kept == 1 then
				measured += now - last
				count += 1
				if measured > MEASURE then
					kept = if measured / count > SLOW_FRAME then STRAINED else 1
					measured, count = 0, 0
				end
			end
			last = now
			if frames % LOOKS == 0 then
				beside = if Kit.isCrowded(base :: BasePart) then BESIDE else 1
			end
			frames += 1
			stage.Strain = kept * beside;
			(run :: Update)(stage)
		end)

		return function()
			scope:Destroy()
		end, function(data)
			if typeof(data) == "table" and typeof(data.Ends) == "number" then
				params.Ends = data.Ends
			end
		end
	end
end
