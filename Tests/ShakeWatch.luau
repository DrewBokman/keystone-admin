--[[
	Sees how the camera of a device is moved while a picture is painted, compared with where everybody else finds it in the
	same frame. For tests of what shakes the screen.

		local seen = ShakeWatch.start(world, client)
		world:run(2)
		seen.Turn, seen.Shift      -- the furthest so far, in degrees and studs
		seen.List                  -- { At, Pitch, Yaw, Roll, Turn, Shift } of every picture
]]

local ShakeWatch = {}

function ShakeWatch.start(world, client)
	local seen = { Turn = 0, Shift = 0, Roll = 0, Fastest = 0, List = {} }
	client:run(function()
		local game = world.game
		local task = client:env().task
		local workspace = game:GetService("Workspace")
		local last
		seen.Connection = game:GetService("RunService").PreRender:Connect(function(dt)
			local steady = workspace.CurrentCamera.CFrame
			local at = workspace:GetServerTimeNow()
			-- After whatever was deferred in this frame, right before the picture.
			task.defer(function()
				task.defer(function()
					local change = steady:ToObjectSpace(workspace.CurrentCamera.CFrame)
					local pitch, yaw, roll = change:ToOrientation()
					local one = {
						At = at,
						Pitch = math.deg(pitch),
						Yaw = math.deg(yaw),
						Roll = math.deg(roll),
						Shift = change.Position.Magnitude,
						Offset = change.Position,
					}
					one.Turn = math.sqrt(one.Pitch ^ 2 + one.Yaw ^ 2 + one.Roll ^ 2)
					if last then
						local jump = math.sqrt(
							(one.Pitch - last.Pitch) ^ 2
								+ (one.Yaw - last.Yaw) ^ 2
								+ (one.Roll - last.Roll) ^ 2
						)
						seen.Fastest = math.max(seen.Fastest, jump / dt)
					end
					last = one
					seen.Turn = math.max(seen.Turn, one.Turn)
					seen.Shift = math.max(seen.Shift, one.Shift)
					seen.Roll = math.max(seen.Roll, math.abs(one.Roll))
					table.insert(seen.List, one)
				end)
			end)
		end)
	end)
	--- Starts to measure anew.
	function seen.Reset()
		seen.Turn, seen.Shift, seen.Roll, seen.Fastest = 0, 0, 0, 0
		table.clear(seen.List)
	end
	function seen.Stop()
		client:run(function()
			seen.Connection:Disconnect()
		end)
	end
	return seen
end

return ShakeWatch
