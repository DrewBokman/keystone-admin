--!strict
--[[
	Photo mode: the moment stands still on this device, and the camera flies around it. What can be seen is in Freeze, the
	looks in Filters, the card in Controls, and the picture is taken in Shutter.

	Everything that is changed is this device's own and is put back however this ends: light and time of day through Keep,
	screens through the curtain, and the rest are instances that go with the scope.

	Params: Range, the studs that the camera can go away from the character, or nothing for no limit, and IsSafe, whether
	the character can't be hurt meanwhile.
]]

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Bars = require("@Client/Effects/Lens/Bars")
local Careful = require("@Client/Effects/Lens/Careful")
local Controls = require("@self/Controls")
local Curtain = require("@Client/Effects/Lens/Curtain")
local Device = require("@Client/Core/Device")
local Disguise = require("@Shared/Disguise")
local Filters = require("@self/Filters")
local FreeCamera = require("@Client/Effects/Lens/FreeCamera")
local Freeze = require("@self/Freeze")
local Hint = require("@Client/Effects/Lens/Hint")
local Keep = require("@Client/Effects/Lens/Keep")
local Look = require("@Client/Effects/Lens/Look")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Poses = require("@self/Poses")
local Shape = require("@Client/Components/Shape")
local Shutter = require("@self/Shutter")
local Sounds = require("@Client/Sounds")
local State = require("@Client/Core/State")
local Toasts = require("@Client/Stores/Toasts")
local Vignette = require("@self/Vignette")
local Windows = require("@Client/Stores/Windows")

--- Below the card, over the screens of the experience.
local ORDER = 800
--- Studs per second to begin with. A picture is made close by.
local SPEED = 14
--- Characters that are copied at most, on a weak device and otherwise.
local MOST_WEAK, MOST = 12, 48
--- Studs that the camera keeps from walls.
local GAP = 0.5
--- Studs that the real character can be moved before this is over, because it was taken elsewhere.
local MOVED = 25
--- Studs in front of the camera that are sharp when nothing was clicked, and how far clicks reach.
local AHEAD, SIGHT = 12, 1000
--- Seconds that the card has to slide away before the picture.
local AWAY = 0.3
--- Seconds that it says how the buttons come back, which nobody wants in the picture.
local HINT = 2
--- Seconds from hiding the buttons until a tap brings them back.
local AGAIN = 0.4
--- What the time and the brightness are off by, which nobody sees. Otherwise it would go unnoticed when somebody sets the
--- very same time for everyone meanwhile, see Keep.
local OFF = 0.0001
--- Pixels of the ring that shows what was clicked, and seconds that it is there.
local RING, RING_SECONDS = 54, 0.9

return Careful(function(scope, params)
	local range: number? = params.Range
	local hadPanel = Windows.PanelOpen:get()
	Windows.ClosePanel()

	-- Everything is on while the card is there. A picture that is taken shows the card of the picture instead.
	local mode = State.value("edit" :: Controls.Mode)
	local shot: State.State<Capture?> = State.value(nil :: Capture?)
	local folder: Folder = New(scope, "Folder", { Name = "KeystonePhoto", Parent = Workspace })
	local freeze = Freeze(scope, {
		Parent = folder,
		Most = if Device.LowQuality:get() then MOST_WEAK else MOST,
	})
	local curtain = Curtain(scope)
	curtain.Set("theirs")
	-- Those of the real ones, who go on. The copies have their own.
	curtain.SetNames(false)
	local keep = Keep.new(scope)

	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystonePicture",
		DisplayOrder = ORDER,
		ScreenInsets = Enum.ScreenInsets.None,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	curtain.Keep(layer)

	local page = State.value("look")
	local filter, strength = State.value("none"), State.value(1)
	local blur, vignette = State.value(0), State.value(0)
	local frame, hasGrid = State.value("none"), State.value(false)
	local hour, exposure = State.value(Lighting.ClockTime), State.value(Lighting.ExposureCompensation)
	local hasOthers, hasNames = State.value(true), State.value(false)
	local pose, share = State.value(""), State.value(0.5)

	--- Rays go through the real characters, which nobody can see now.
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	local solid = RaycastParams.new()
	solid.FilterType = Enum.RaycastFilterType.Exclude
	-- Whatever nobody bumps into can be flown through as well.
	solid.RespectCanCollide = true
	local function readHidden()
		rays.FilterDescendantsInstances = freeze.GetHidden()
		local all = table.clone(freeze.GetHidden())
		table.insert(all, folder)
		solid.FilterDescendantsInstances = all
	end
	readHidden()

	--- As far as the camera gets on its way: not through walls and not too far from the character.
	local function limit(from: Vector3, to: Vector3): Vector3
		local reach = range
		local own = freeze.Own
		if not reach or not own then
			return to
		end
		local away = to - own.Position
		if away.Magnitude > reach then
			to = own.Position + away.Unit * reach
		end
		local at = from
		-- Twice, so that it slides along a wall.
		for _ = 1, 2 do
			local way = to - at
			local length = way.Magnitude
			if length < 0.001 then
				return at
			end
			local reaches = way.Unit * math.min(length + GAP, 1000)
			local hit = Workspace:Spherecast(at, GAP, reaches, solid)
			local free = if hit then hit.Distance - 0.05 else 0
			if not hit then
				-- A ball doesn't notice what it touches already, so a wall at its side could be gone through.
				hit = Workspace:Raycast(at, reaches, solid)
				free = if hit then hit.Distance - GAP else 0
			end
			if not hit then
				return to
			end
			at += way.Unit * math.clamp(free, 0, length)
			local rest = to - at
			to = at + rest - hit.Normal * rest:Dot(hit.Normal)
		end
		return at
	end

	local camera: FreeCamera.FreeCamera
	--- What is sharp: a place, or one's own character in the beginning.
	local focus: Vector3? = if freeze.Own then freeze.Own.Position + Vector3.new(0, 1.5, 0) else nil
	local ringAt = State.value(Vector2.zero)
	local ring = Motion.fade(scope, 0)
	local ringSize = Motion.spring(scope, 1, Motion.Pop)
	New(scope, "Frame", {
		Name = "Focus",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = State.computed(scope, { ringAt }, function(at: Vector2)
			return UDim2.fromOffset(at.X, at.Y)
		end),
		Size = UDim2.fromOffset(RING, RING),
		ZIndex = 4,
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIStroke", {
			Color = Look.White,
			Thickness = 2,
			Transparency = State.computed(scope, { ring.Value }, function(value: number)
				return 1 - value * 0.9
			end),
		}),
		New(scope, "UIScale", { Scale = ringSize.Value }),
	})
	local fading = scope:Child()

	local hinting = scope:Child()
	local hiddenAt = 0
	local function show()
		hinting:Clear()
		mode:set("edit")
	end
	local function hide()
		if mode:get() == "edit" then
			mode:set("hidden")
			hiddenAt = os.clock()
			local input = Device.Input:get()
			hinting:Clear()
			Hint(
				hinting,
				layer,
				if input == "touch"
					then "Tap to bring the buttons back"
					elseif input == "gamepad" then "Press Y to bring the buttons back"
					else "Click or press H to bring the buttons back",
				HINT
			)
		end
	end

	--- Makes sharp what is somewhere on the screen.
	local function focusAt(position: Vector2)
		local ray = Workspace.CurrentCamera:ViewportPointToRay(position.X, position.Y)
		readHidden()
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * SIGHT, rays)
		focus = if hit then hit.Position else ray.Origin + ray.Direction * SIGHT
		if blur:get() == 0 and page:get() == "camera" then
			blur:set(0.5)
		end
		if blur:get() > 0 then
			ringAt:set(position)
			ring:To(1)
			ringSize:Jump(if Motion.Reduced:get() then 1 else 1.4)
			ringSize:To(1)
			fading:Clear()
			fading:Delay(RING_SECONDS, function()
				ring:To(0)
			end)
		end
	end

	camera = FreeCamera(scope, {
		HasLens = true,
		Speed = SPEED,
		Limit = limit,
		OnTap = function(position, isTaken)
			if mode:get() == "hidden" then
				-- The tap that hid them ends right after.
				if os.clock() - hiddenAt > AGAIN then
					show()
				end
				return
			elseif isTaken or mode:get() ~= "edit" then
				return
			end
			focusAt(position)
		end,
	})
	if range and freeze.Own then
		-- Roblox's camera can see over a wall, and nobody should get to the other side that way.
		local head = freeze.Own.Position + Vector3.new(0, 1.5, 0)
		local start = camera.GetFrame()
		camera.Look(start.Rotation + limit(head, start.Position))
	end

	Bars(scope, layer, frame)
	Vignette.new(scope, layer, vignette)
	Vignette.Grid(
		scope,
		layer,
		State.computed(scope, { hasGrid, mode }, function(grid, now)
			return grid and now == "edit"
		end)
	)
	local filters = Filters.new(scope)
	scope:Add(State.computed(scope, { filter, strength }, function(id, much)
		return { Id = id, Strength = much }
	end):observe(function(now: { Id: string, Strength: number })
		filters.Set(now.Id, now.Strength)
	end))
	local depth = scope:Add(Instance.new("DepthOfFieldEffect")) :: DepthOfFieldEffect
	depth.Name = Disguise.Get("KeystonePhotoDepth")
	scope:Add(blur:observe(function(much: number)
		depth.Enabled = much > 0
		depth.FarIntensity = much
		depth.NearIntensity = much * 0.8
		-- The more blur, the less is sharp.
		depth.InFocusRadius = 14 - 12 * much
	end))

	-- Only what the player has changed is held. The rest goes on as it would.
	scope:Add(hour:onChange(function(at: number)
		keep.Hold(Lighting, "ClockTime", if at < 12 then at + OFF else at - OFF)
	end))
	scope:Add(exposure:onChange(function(much: number)
		keep.Hold(Lighting, "ExposureCompensation", much + OFF)
	end))
	local function resetLight()
		keep.Clear(Lighting)
		hour:set(Lighting.ClockTime)
		exposure:set(Lighting.ExposureCompensation)
		keep.Clear(Lighting)
	end

	scope:Add(hasOthers:onChange(freeze.SetOthers))
	scope:Add(hasNames:onChange(freeze.SetNames))
	scope:Add(State.computed(scope, { pose, share }, function(name, at)
		return { Name = name, Share = at }
	end):onChange(function(now: { Name: string, Share: number })
		freeze.Pose(now.Name, now.Share)
	end))

	scope:Add(mode:observe(function(now)
		-- A picture that is looked at has the buttons of Roblox's own questions in front of it.
		curtain.Set(if now == "shoot" then "all" elseif now == "hidden" then "screens" else "theirs")
		camera.Paused:set(now == "shoot" or now == "shot")
	end))

	local isClosing = false
	local function close()
		if isClosing then
			return
		end
		isClosing = true
		task.spawn(function()
			Net.UseTool("photo", { Do = "close" })
			-- Also when the server couldn't be asked.
			scope:Destroy()
			if hadPanel then
				Windows.OpenPanel()
			end
		end)
	end

	local function take()
		if mode:get() ~= "edit" then
			return
		end
		mode:set("shoot")
		GuiService.SelectedObject = nil
		scope:Add(task.spawn(function()
			task.wait(AWAY)
			RunService.PreRender:Wait()
			local capture, problem = Shutter.Take()
			if scope:IsDestroyed() then
				return
			end
			if capture then
				Sounds.Play("CountdownTick")
				shot:set(capture)
				mode:set("shot")
			else
				mode:set("edit")
				Toasts.Show({ Kind = "error", Text = problem or "That didn't work. Try again." })
			end
		end))
	end
	local function putAway()
		shot:set(nil)
		mode:set("edit")
	end

	Controls.new(scope, {
		Mode = mode,
		Page = page,
		Shot = shot,
		IsSafe = params.IsSafe == true,
		HasOwn = freeze.Own ~= nil,
		Filter = filter,
		Strength = strength,
		Fov = camera.Fov,
		Roll = camera.Roll,
		Blur = blur,
		Hour = hour,
		Exposure = exposure,
		Others = hasOthers,
		Names = hasNames,
		Pose = pose,
		Share = share,
		Frame = frame,
		Grid = hasGrid,
		Vignette = vignette,
		OnPose = function(name)
			State.batch(function()
				pose:set(name)
				if name ~= "" then
					share:set(Poses.GetShare(name))
				end
			end)
		end,
		OnFace = function()
			freeze.Face(camera.GetFrame().Position)
		end,
		OnResetLight = resetLight,
		OnTake = take,
		OnHide = hide,
		OnClose = close,
		OnSave = function()
			local capture = shot:get()
			if capture then
				Shutter.Save(capture, function(isSaved)
					if scope:IsDestroyed() then
						return
					end
					Toasts.Show(if isSaved
						then { Kind = "success", Text = "Saved the photo." }
						else {
							Kind = "info",
							Text = "The photo wasn't saved. You can still save or share it.",
						})
					if isSaved and shot:get() == capture then
						putAway()
					end
				end)
			end
		end,
		OnShare = function()
			local capture = shot:get()
			if capture and not Shutter.Share(capture) then
				Toasts.Show({
					Kind = "error",
					Text = "Your device can't share photos from here. Save it instead.",
				})
			end
		end,
		OnDiscard = putAway,
	})

	scope:Connect(RunService.PreRender, function()
		filters.Follow()
		local current = Workspace.CurrentCamera
		if depth.Parent ~= current then
			depth.Parent = current
		end
		local eye = current.CFrame.Position
		depth.FocusDistance = math.clamp(if focus then (focus - eye).Magnitude else AHEAD, 0, 500)
		local own = freeze.Own
		local character = (Players.LocalPlayer :: Player).Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if
			own
			and root
			and root:IsA("BasePart")
			and (root.Position - own.Position).Magnitude > MOVED
			and not isClosing
		then
			Toasts.Show({ Kind = "info", Text = "Photo mode is over, because you were moved." })
			close()
		end
	end)

	local keys: { [Enum.KeyCode]: () -> () } = {
		[Enum.KeyCode.Space] = take,
		[Enum.KeyCode.ButtonR1] = take,
		-- Without a pointer it is what is in the middle.
		[Enum.KeyCode.ButtonL1] = function()
			focusAt(Workspace.CurrentCamera.ViewportSize / 2)
		end,
		[Enum.KeyCode.G] = function()
			hasGrid:set(not hasGrid:get())
		end,
	}
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if processed or UserInputService:GetFocusedTextBox() then
			return
		end
		local now = mode:get()
		if input.KeyCode == Enum.KeyCode.H then
			if now == "hidden" then
				show()
			else
				hide()
			end
		elseif now == "hidden" and input.KeyCode == Enum.KeyCode.ButtonY then
			show()
		elseif now == "edit" and keys[input.KeyCode] then
			keys[input.KeyCode]()
		end
	end)

	return nil
end)
