--!strict
--[[
	Shows a film on this device: a 3-2-1, black bars, everything else off the screen, and then the flight.

		local reel = Reel(scope, { Film = film, Subject = subject, Curtain = curtain, OnEnd = function(why) ... end })

	Any key, button or touch ends it, except those that recording programs use. It moves the camera until its scope ends,
	so whoever starts it ends that when OnEnd is called, and the camera is as before.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Bars = require("@Client/Effects/Lens/Bars")
local Curtain = require("@Client/Effects/Lens/Curtain")
local FilmPath = require("@Features/Films/Shared/FilmPath")
local Hint = require("@Client/Effects/Lens/Hint")
local Keep = require("@Client/Effects/Lens/Keep")
local Look = require("@Client/Effects/Lens/Look")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local Sounds = require("@Client/Sounds")
local State = require("@Client/Core/State")
local Subject = require("./Subject")
local Theme = require("@Client/Theme")

export type Options = {
	Film: FilmPath.Film,
	--- Whom the film looks at or goes along with, if it does.
	Subject: Subject.Subject?,
	--- Whether a film that goes on and on ends after its first round.
	IsOnce: boolean?,
	Curtain: Curtain.Curtain,
	--- What anybody can do about it, such as "Press any key to skip". It goes away after a while.
	Hint: string?,
	--- "over" at the end, and "key" when somebody ended it. Once.
	OnEnd: (why: "over" | "key") -> (),
}

local RENDER_STEP = "KeystoneFilm"
--- Over everything, also what Roblox lets nobody hide.
local ORDER = 5000
--- Seconds of each number, and from the end of the way to the end of the film.
local NUMBER, REST = 0.8, 0.4
--- Seconds that the hint is there.
local HINT = 4
--- Pixels of the numbers.
local DISC = 104
--- Handheld: degrees and studs that it strays by, and how often.
local SWAY, DRIFT, PACE = 0.55, 0.06, 0.45
--- Seconds until the hand shakes as much as it does, or the flight would begin with a jump.
local STEADY = 1.2
--- Seconds in the beginning in which nothing ends it for somebody who is shown it: they were in the middle of something.
local UNAWARE = 0.5

--- Keys that record or take a picture, or do something for the device itself.
local IGNORED: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Print] = true,
	[Enum.KeyCode.LeftAlt] = true,
	[Enum.KeyCode.RightAlt] = true,
	[Enum.KeyCode.LeftMeta] = true,
	[Enum.KeyCode.RightMeta] = true,
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.RightShift] = true,
	[Enum.KeyCode.LeftControl] = true,
	[Enum.KeyCode.RightControl] = true,
	-- A stick that isn't quite in the middle isn't a press.
	[Enum.KeyCode.Thumbstick1] = true,
	[Enum.KeyCode.Thumbstick2] = true,
}
for number = 1, 12 do
	IGNORED[(Enum.KeyCode :: any)[`F{number}`]] = true
end

local PRESSES: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.Keyboard] = true,
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.Touch] = true,
	[Enum.UserInputType.Gamepad1] = true,
}

--- How far a hand strays at a moment, from -1 to 1.
local function stray(at: number, which: number): number
	return math.clamp(
		math.noise(at * PACE, which * 17.3, 3.7) * 1.6 + math.noise(at * PACE * 3.1, which * 5.1) * 0.35,
		-1,
		1
	)
end

return function(scope: Scope.Scope, options: Options)
	local film, subject = options.Film, options.Subject
	local path = FilmPath.New(film)
	local isShaky = film.Handheld and not Motion.Reduced:get()
	local isOver = false
	--- Seconds into the flight. Below 0 it is counted.
	local at = if film.Count then -3 * NUMBER else 0
	local beganAt = os.clock()
	local number = State.value(0)

	local function finish(why: "over" | "key")
		if not isOver then
			isOver = true
			options.OnEnd(why)
		end
	end

	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneFilm",
		DisplayOrder = ORDER,
		ScreenInsets = Enum.ScreenInsets.None,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	options.Curtain.Keep(layer)
	options.Curtain.Set(if film.Clean then "all" else "own")
	options.Curtain.SetNames(not film.Clean)
	Bars(scope, layer, State.value(if film.Bars then "wide" else "none"))

	-- The numbers, each of which lands and shrinks a little.
	local isCounting = State.computed(scope, { number }, function(value)
		return value > 0
	end)
	local pop = Motion.spring(scope, 1, Motion.Pop)
	scope:Add(number:onChange(function(value)
		if value > 0 then
			pop:Jump(if Motion.Reduced:get() then 1 else 1.35)
			pop:To(1)
			Sounds.Play("CountdownTick")
		end
	end))
	New(scope, "Frame", {
		Name = "Count",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(DISC, DISC),
		BackgroundColor3 = Look.Black,
		BackgroundTransparency = 0.45,
		Visible = isCounting,
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIScale", { Scale = pop.Value }),
		New(scope, "TextLabel", {
			Name = "Number",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.6, 0.6),
			Text = State.computed(scope, { number }, tostring),
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Look.White,
			FontFace = Theme.font("SemiBold"),
		}),
	})
	if options.Hint then
		Hint(scope, layer, options.Hint, HINT)
	end

	-- What ends it.
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if
			PRESSES[input.UserInputType]
			and not IGNORED[input.KeyCode]
			and not UserInputService:GetFocusedTextBox()
			and not (options.IsOnce and os.clock() - beganAt < UNAWARE)
		then
			finish("key")
		end
	end)

	local camera = Workspace.CurrentCamera
	local previousType, previousFrame = camera.CameraType, camera.CFrame
	local keep = Keep.new(scope)

	local function render(delta: number)
		if isOver then
			return
		end
		at += delta
		number:set(if at < 0 then math.ceil(-at / NUMBER) else 0)
		if subject then
			subject.Update(delta)
		end
		local frame, fov = path.At(math.max(at, 0))
		if film.Along and subject then
			local base = subject.Base
			if not base then
				-- They aren't here yet, so there is nothing to look at.
				at = math.min(at, 0)
				return
			end
			frame = base * frame
		end
		local _, _, roll = frame:ToOrientation()
		if film.Aim and subject and subject.Head then
			local way = subject.Head - frame.Position
			if way.Magnitude > 0.1 then
				local unit = way.Unit
				frame = CFrame.new(frame.Position)
					* CFrame.fromOrientation(math.asin(unit.Y) * 0.999, math.atan2(-unit.X, -unit.Z), roll)
			end
		end
		if isShaky and at > 0 then
			-- Closer up a hand is seen to shake more, so that is made up for.
			local grown = math.min(at / STEADY, 1)
			grown *= grown * (3 - 2 * grown)
			local much, drift = SWAY * math.min(1, fov / 70) * grown, DRIFT * grown
			frame *= CFrame.new(stray(at, 4) * drift, stray(at, 5) * drift, 0) * CFrame.fromOrientation(
				math.rad(stray(at, 1) * much),
				math.rad(stray(at, 2) * much),
				math.rad(stray(at, 3) * much * 0.6)
			)
		end
		local current = Workspace.CurrentCamera
		if current.CameraType ~= Enum.CameraType.Scriptable then
			current.CameraType = Enum.CameraType.Scriptable
		end
		keep.Hold(current, "FieldOfView", fov)
		current.CFrame = frame
		current.Focus = frame * CFrame.new(0, 0, -10)
		if
			film.Loop and options.IsOnce and at >= path.Length
			or not film.Loop and at >= path.Length + REST
		then
			finish("over")
		end
	end
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 2, render)
	scope:Add(function()
		RunService:UnbindFromRenderStep(RENDER_STEP)
		if previousType == Enum.CameraType.Scriptable then
			-- Whatever has it goes on from where it was.
			Workspace.CurrentCamera.CFrame = previousFrame
		else
			Workspace.CurrentCamera.CameraType = previousType
		end
		options.Curtain.Set("none")
		options.Curtain.SetNames(true)
	end)
end
