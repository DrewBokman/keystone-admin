--!strict
--- Turns what the server says about points into what the meters and legends show. The same everywhere.

local Client = script.Parent.Parent.Parent.Parent
local Legend = require(Client.Components.Legend)
local Meter = require(Client.Components.Meter)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Views = require(Client.Parent.Shared.AntiCheatTypes)

local Points = {}

--- What a full meter stands for, or more when a kick takes that much.
local FULL = 100
--- Kept free after the mark for a kick, so that it isn't at the very end.
local AFTER_KICK = 20
--- How many kinds of signs have a colour of their own. More would be hard to tell apart.
local COLORS = 6

local always = Scope.new()

--- The colours of the theme for kinds of signs, in order, and one for all others at the end.
local colors: State.State<{ Color3 }>
do
	local tokens: { any } = {}
	for index = 1, COLORS do
		table.insert(tokens, Theme.color(`Series{index}`))
	end
	table.insert(tokens, Theme.color("Secondary"))
	colors = State.computed(always, tokens, function(...): { Color3 }
		return { ... }
	end)
end
Points.Colors = colors

--- The colour of a kind of signs. It goes by its place among all of them, so it is the same for everybody.
function Points.ColorOf(families: { Views.Family }, id: string, all: { Color3 }): Color3
	for index, family in families do
		if family.Id == id then
			return all[math.min(index, COLORS + 1)]
		end
	end
	return all[COLORS + 1]
end

--- One person's points as a meter. NoticeAt and KickAt are the marks on it, as far as there are any.
function Points.Content(
	person: Views.Person,
	families: { Views.Family },
	all: { Color3 },
	noticeAt: number?,
	kickAt: number?
): Meter.Content
	local parts: { Meter.Part } = {}
	for _, family in families do
		local value = person.Families[family.Id]
		if value then
			table.insert(
				parts,
				{ Key = family.Id, Value = value, Color = Points.ColorOf(families, family.Id, all) }
			)
		end
	end
	local marks: { Meter.Mark } = {}
	if noticeAt then
		table.insert(marks, { Key = "notice", At = noticeAt })
	end
	-- Nobody can be kicked by their score here when the server gives no share of it.
	if kickAt and person.Removal then
		table.insert(marks, { Key = "kick", At = kickAt })
	end
	return {
		Id = person.UserId,
		Max = math.max(FULL, if kickAt and person.Removal then kickAt + AFTER_KICK else 0),
		Parts = parts,
		Marks = marks,
	}
end

--- The kinds of signs that anyone in a list has, for its legend.
function Points.Used(people: { Views.Person }, families: { Views.Family }, all: { Color3 }): { Legend.Item }
	local items: { Legend.Item } = {}
	for _, family in families do
		for _, person in people do
			if person.Families[family.Id] then
				table.insert(items, {
					Key = family.Id,
					Label = family.Name,
					Color = Points.ColorOf(families, family.Id, all),
				})
				break
			end
		end
	end
	return items
end

--- Whether staff should have a look at somebody: enough was found for a notice, and they can still be watched.
function Points.NeedsLook(person: Views.Person): boolean
	return person.IsHere and person.Notice >= 1
end

return Points
