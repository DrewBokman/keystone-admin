--!strict
--- Words, numbers and colours of a game, the way that everything on the screen shows them.

local Client = script.Parent.Parent.Parent
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Row = GameTypes.Row

local Say = {}

--- "2:05".
function Say.Time(seconds: number): string
	seconds = math.max(math.floor(seconds), 0)
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

--- "1:05.32", or "42.10".
function Say.Exact(seconds: number): string
	local hundredths = math.floor(seconds * 100 + 0.5)
	local minutes, rest = hundredths // 6000, (hundredths % 6000) / 100
	return if minutes > 0 then string.format("%d:%05.2f", minutes, rest) else string.format("%.2f", rest)
end

--- "1st", "2nd", "13th".
function Say.Place(place: number): string
	local tens, last = place % 100, place % 10
	local ending = if tens >= 11 and tens <= 13
		then "th"
		elseif last == 1 then "st"
		elseif last == 2 then "nd"
		elseif last == 3 then "rd"
		else "th"
	return `{place}{ending}`
end

--- What somebody has by now, as a number to sort by.
function Say.Worth(row: GameTypes.Row, now: number): number
	return row.Score + if row.Since then math.max(now - row.Since, 0) else 0
end

--- What the scoreboard says next to somebody.
function Say.Score(view: GameTypes.View, row: GameTypes.Row, now: number): string
	if view.Kind == "race" then
		local all = GameTypes.CountPasses(#(view.Points or {}), view.Laps)
		return if row.Time then Say.Exact(row.Time) else `{row.Score}/{all}`
	elseif row.Role == "seeker" then
		return `{row.Score} found`
	elseif row.Role == "zombie" then
		return `{row.Score} caught`
	elseif view.Mode == "freeze" then
		return tostring(row.Score)
	end
	return Say.Time(row.Time or Say.Worth(row, now))
end

--- The word and the colour for a role.
function Say.Role(row: Row?): { Label: string, Color: string }
	return GameTypes.Roles[if row then row.Role else "free"] or GameTypes.Roles.free
end

--- The colour of what somebody is, also while the theme changes.
function Say.Color(scope: Scope.Scope, row: State.State<any>): State.State<Color3>
	local names, sources = {}, { row }
	for _, role in GameTypes.Roles do
		if not table.find(names, role.Color) then
			table.insert(names, role.Color)
			table.insert(sources, Theme.color(role.Color))
		end
	end
	return State.computed(scope, sources :: any, function(now: any, ...: Color3): Color3
		return (select(table.find(names, Say.Role(now).Color) :: number, ...))
	end) :: any
end

return Say
