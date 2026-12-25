--!strict
--- Helpers for working with player characters.

local Allowances = require(script.Parent.AntiCheat.Movement.Allowances)
local Flight = require(script.Parent.Parent.Shared.Flight)
local Hold = require(script.Parent.Hold)
local Signal = require(script.Parent.Parent.Shared.Signal)

local Characters = {}

--- Why somebody is put somewhere, when that isn't what a command is for: "kept" when they are held or brought back, such as in a
--- cell, in a game or by the anti-cheat, and "other" when it is for something else than Keystone's commands to decide.
export type Cause = "kept" | "other"

--- Fires with a player whose character was just put somewhere by Keystone, where it was until then, and the cause.
Characters.Moved = Signal.new() :: Signal.Signal<Player, CFrame, Cause?>

export type Parts = { Character: Model, Humanoid: Humanoid, Root: BasePart }

--- The parts most commands need, or nil when the player has not spawned completely or is dead.
function Characters.Get(player: Player): Parts?
	local character = player.Character
	if not character or not character.Parent then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end
	return { Character = character, Humanoid = humanoid, Root = root }
end

--- Takes a character out of its seat, if it is in one.
function Characters.LeaveSeat(parts: Parts)
	local seat = parts.Humanoid.SeatPart
	if not seat then
		return
	end
	parts.Humanoid.Sit = false
	-- The weld has to break right away, or whatever happens next happens to the whole vehicle.
	local weld = seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
end

--- Moves a character, leaving its seat first and cancelling its momentum. Everything that puts
--- characters elsewhere has to go through here, or flight and Hold would pull them back and the
--- anti-cheat would take it for cheating.
function Characters.Teleport(player: Player, destination: CFrame, cause: Cause?): boolean
	local parts = Characters.Get(player)
	if not parts then
		return false
	end
	Characters.LeaveSeat(parts)
	local from = parts.Character:GetPivot()
	local offset = from:ToObjectSpace(parts.Root.CFrame)
	Allowances.Moved(player, (destination * offset).Position, "teleport")
	parts.Character:PivotTo(destination)
	parts.Root.AssemblyLinearVelocity = Vector3.zero
	parts.Root.AssemblyAngularVelocity = Vector3.zero
	Hold.NoteMoved(parts.Root)
	Flight.NoteMoved(parts.Root)
	Characters.Moved:Fire(player, from, cause)
	return true
end

return Characters
