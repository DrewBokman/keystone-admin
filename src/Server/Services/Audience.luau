--!strict
--[[
	Everyone's devices, for something that all of them draw and that can happen at any moment, such as bolts that somebody
	calls. They get ready when it could begin, hear of it as it happens, and forget about it once nothing has for a while.

		local audience = Audience.new("Strike", params)
		audience.Hold(player)      -- somebody has the tool for it, so devices stay ready
		audience.Send(message)     -- to Client/Effects/Strike on every device
		audience.Release(player)

	Params is what a device gets when it starts, so whoever joins late too. The table is sent as it is by then, so it
	should always have everything that isn't over, in lists: other tables with numbers as keys don't get there whole.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Network = require(Server.Network)

--- Seconds after the last thing that happened until devices stop waiting for more, if nobody has a tool.
local LINGER = 30

export type Audience = {
	--- Gets every device ready, and counts as something that happened.
	Wake: () -> (),
	--- Seconds for which devices have been told to be ready, or 0.
	AwakeFor: () -> number,
	Hold: (player: Player) -> (),
	Release: (player: Player) -> (),
	Send: (data: any) -> (),
}

local Audience = {}

--- Takes something out of such a list.
function Audience.Forget(list: { any }, item: any)
	local index = table.find(list, item)
	if index then
		table.remove(list, index)
	end
end

--- IsBusy says whether something still goes on that devices have to stay ready for.
function Audience.new(effect: string, params: { [string]: any }, isBusy: (() -> boolean)?): Audience
	--- When devices were told, or nil when they aren't ready.
	local awakeSince: number? = nil
	local holders: { [Player]: boolean } = {}
	--- When something last happened, and whether somebody looks later whether that is long enough ago.
	local lastEvent = 0
	local isWaiting = false

	--- Lets devices forget about it once nothing has happened for a while.
	local function rest(seconds: number)
		isWaiting = true
		task.delay(seconds, function()
			isWaiting = false
			local left = LINGER - (os.clock() - lastEvent)
			if next(holders) then
				-- Whoever is the last to let go starts this again.
				return
			elseif left > 0.1 then
				rest(left)
			elseif isBusy and isBusy() then
				rest(LINGER)
			else
				awakeSince = nil
				for _, player in Players:GetPlayers() do
					Effects.Stop(player, effect)
				end
			end
		end)
	end
	local function noteEvent()
		lastEvent = os.clock()
		if not isWaiting then
			rest(LINGER)
		end
	end

	local function wake()
		if not awakeSince then
			awakeSince = Workspace:GetServerTimeNow()
			for _, player in Players:GetPlayers() do
				-- Without an attribute, since it is nothing that a player has.
				Effects.StartOnClient(player, effect, params, true)
			end
		end
		noteEvent()
	end

	Players.PlayerAdded:Connect(function(player)
		if awakeSince then
			Effects.StartOnClient(player, effect, params, true)
		end
	end)

	return {
		Wake = wake,
		AwakeFor = function()
			return if awakeSince then Workspace:GetServerTimeNow() - awakeSince else 0
		end,
		Hold = function(player)
			holders[player] = true
			wake()
		end,
		Release = function(player)
			if holders[player] then
				holders[player] = nil
				noteEvent()
			end
		end,
		Send = function(data)
			for _, player in Players:GetPlayers() do
				if Effects.Has(player, effect) then
					Network.Push(player, "effectData", { Name = effect, Data = data })
				end
			end
		end,
	}
end

return Audience
