--!strict
--[[
	Takes the picture with what Roblox has for that. Nothing is saved or shared before the player has said yes to Roblox's
	own question.

		local capture, problem = Shutter.Take()     -- yields
		Shutter.Save(capture, function(isSaved) ... end)
		Shutter.Share(capture)

	Whether it works depends on the device, and nothing but trying tells.
]]

local CaptureService = game:GetService("CaptureService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local Shutter = {}

--- Seconds that a device may take for a picture.
local PATIENCE = 6

local PROBLEMS: { [Enum.ScreenshotCaptureResult]: string } = {
	[Enum.ScreenshotCaptureResult.NoSpaceOnDevice] = "There is no space left on your device for a photo. Free some up, then try again.",
}
local OTHERWISE =
	"Your device can't take photos from here. Hide the buttons with the eye, and take a screenshot."

--- The picture that is on the screen right now with everything on it, or why there is none.
function Shutter.Take(): (Capture?, string?)
	local thread = coroutine.running()
	local isDone = false
	local function finish(capture: Capture?, problem: string?)
		if not isDone then
			isDone = true
			task.spawn(thread, capture, problem)
		end
	end
	task.defer(function()
		local ok = pcall(function()
			-- What isn't part of the picture is hidden already, and bars and frames are drawn by the interface.
			CaptureService:TakeScreenshotCaptureAsync(
				function(result: Enum.ScreenshotCaptureResult, capture: Capture?)
					if result == Enum.ScreenshotCaptureResult.Success and capture then
						finish(capture)
					else
						finish(nil, PROBLEMS[result] or OTHERWISE)
					end
				end,
				{ UICaptureMode = Enum.UICaptureMode.All }
			)
		end)
		if not ok then
			finish(nil, OTHERWISE)
		end
	end)
	task.delay(PATIENCE, finish, nil, OTHERWISE)
	return coroutine.yield()
end

--- Asks to save it to the gallery of the device, and says whether they did.
function Shutter.Save(capture: Capture, after: (isSaved: boolean) -> ())
	local ok = pcall(function()
		CaptureService:PromptSaveCapturesToGallery({ capture }, function(results: any)
			local isSaved = false
			if type(results) == "table" then
				for _, saved in results do
					isSaved = isSaved or saved == true
				end
			end
			after(isSaved)
		end)
	end)
	if not ok then
		after(false)
	end
end

--- Opens what the device has for sharing. Returns false where that can't be done.
function Shutter.Share(capture: Capture): boolean
	return (
		pcall(function()
			CaptureService:PromptShareCapture(Content.fromObject(capture), "", function() end, function() end)
		end)
	)
end

--- Whether this player may be offered to share something. Yields.
function Shutter.MayShare(): boolean
	local ok, policy = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(Players.LocalPlayer :: Player)
	end)
	return ok and type(policy) == "table" and policy.IsContentSharingAllowed == true
end

return Shutter
