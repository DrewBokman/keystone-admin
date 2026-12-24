--!strict
--[[
	Bolts of lightning that somebody calls, for ;smite and the lightning staff.

	The server decides where and when each one strikes, and does whatever happens to people. Every device is told the same
	place, seed and time a moment before, and draws it with Client/Effects/Strike. Nothing on the map is changed.

	There is one line for the whole server, or many at once would become a strobe: bolts either fall together or a while
	after the ones before, see Shared/StrikeTimeline.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Timeline = require(Server.Parent.Shared.StrikeTimeline)

export type Order = {
	Position: Vector3,
	Normal: Vector3?,
	Who: Player?,
	Holder: Player?,
	--- What happens when it strikes. It must not yield.
	Land: (() -> ())?,
}

local EFFECT = "Strike"
--- Seconds in which every device has to hear of a bolt before it strikes, and in which it may also have to get what
--- draws it.
local LEAD, FIRST_LEAD = 0.45, 1
--- Seconds before a volley until which others can join it. Devices draw it a while before it strikes, and what comes
--- later than that has fewer bends and no light of its own there.
local JOIN = 0.6
--- Seconds after which nobody has anything left of a volley.
local OVER = 3
--- Seconds after the last bolt until devices stop waiting for more, if nobody has a staff.
local LINGER = 30

local Strikes = {}

--- Those that aren't over, in order. The same table is what devices get when they start.
local volleys: { Timeline.Volley } = {}
local params = { Volleys = volleys }
--- When all devices were told to be ready, or nil when they aren't.
local awakeSince: number? = nil
--- Whoever has a staff.
local holders: { [Player]: boolean } = {}
local lastId = 0
--- When the latest volley begins.
local latest = -math.huge
local random = Random.new()

--- Gets every device ready to draw bolts.
local function wake()
	if awakeSince then
		return
	end
	awakeSince = Workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		-- Without an attribute, since it is nothing that a player has.
		Effects.StartOnClient(player, EFFECT, params, true)
	end
end

--- Lets devices forget about it once nothing has happened for a while.
local function sleepLater()
	local id = lastId
	task.delay(LINGER, function()
		if awakeSince and id == lastId and not next(holders) then
			awakeSince = nil
			for _, player in Players:GetPlayers() do
				Effects.Stop(player, EFFECT)
			end
		end
	end)
end

Players.PlayerAdded:Connect(function(player)
	if awakeSince then
		Effects.StartOnClient(player, EFFECT, params, true)
	end
end)

--- Keeps devices ready for as long as somebody has a staff, so that its first bolt doesn't have to wait.
function Strikes.Hold(player: Player)
	holders[player] = true
	wake()
end

function Strikes.Release(player: Player)
	if holders[player] then
		holders[player] = nil
		sleepLater()
	end
end

--- Opens a volley, which strikes as soon as it may.
local function open(now: number): Timeline.Volley
	lastId += 1
	local lead = if awakeSince and now - awakeSince < FIRST_LEAD then FIRST_LEAD else LEAD
	latest = math.max(now + lead, latest + Timeline.SPACING)
	local volley: Timeline.Volley = { Id = lastId, At = latest, Bolts = {} }
	table.insert(volleys, volley)
	task.delay(latest - now + OVER, function()
		local index = table.find(volleys, volley)
		if index then
			table.remove(volleys, index)
		end
	end)
	sleepLater()
	return volley
end

--- Seconds until a new bolt could strike.
function Strikes.GetWait(): number
	return math.max(LEAD, latest + Timeline.SPACING - Workspace:GetServerTimeNow())
end

--[[
	Calls bolts, as many as possible together. Returns the server time at which the last of them strikes, and nothing
	happens and it returns nil when the first would have to wait for longer than so many seconds. Ready is how many
	seconds after its bolt the staff of a holder has charged again.
]]
function Strikes.Call(orders: { Order }, longest: number, ready: number?): number?
	wake()
	local now = Workspace:GetServerTimeNow()
	local volley: Timeline.Volley? = volleys[#volleys]
	-- Everyone has to hear of it in time.
	if volley and volley.At - now < JOIN then
		volley = nil
	end
	-- A group that fits into one flash isn't torn apart.
	if volley and #volley.Bolts + #orders > Timeline.MOST then
		volley = nil
	end
	if (if volley then volley.At - now else Strikes.GetWait()) > longest then
		return nil
	end

	local at = now
	for first = 1, #orders, Timeline.MOST do
		local into = volley or open(now)
		volley = nil
		at = into.At
		local new: { Timeline.Bolt } = {}
		for index = first, math.min(first + Timeline.MOST - 1, #orders) do
			local order = orders[index]
			local bolt: Timeline.Bolt = {
				Position = order.Position,
				Normal = order.Normal,
				Seed = random:NextInteger(1, 2 ^ 30),
				Who = order.Who,
				Holder = order.Holder,
				Ready = if ready then at + ready else nil,
			}
			table.insert(new, bolt)
			table.insert(into.Bolts, bolt)
			if order.Land then
				task.delay(at - now, order.Land)
			end
		end
		local message: Timeline.Volley = { Id = into.Id, At = at, Bolts = new }
		for _, player in Players:GetPlayers() do
			if Effects.Has(player, EFFECT) then
				Network.Push(player, "effectData", { Name = EFFECT, Data = message })
			end
		end
	end
	return at
end

return Strikes
