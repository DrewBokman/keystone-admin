--!strict
--[[
	How everything is, in one line and a sentence: whether somebody needs a look, or something waits for an answer.
	What is only a hint never sounds like an alarm.
]]

local Client = script.Parent.Parent.Parent.Parent
local AntiCheat = require(Client.Stores.AntiCheat)
local Icon = require(Client.Components.Icon)
local Points = require(script.Parent.Points)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Words = require(script.Parent.Parent.Words)

export type Headline = {
	Icon: Icon.Name,
	--- Name of a colour token.
	Color: string,
	Title: string,
	Text: string,
	--- Whether somebody should do something, which the card shows with more than its icon.
	IsUrgent: boolean,
	--- Those who need a look, the highest score first. Pressing the card goes through them.
	Waiting: { number },
}

local Headline = {}

--- What the checks are doing, for when nothing else is going on.
local function describeChecks(overview: Views.Overview): string
	if overview.Learning == 0 then
		return `{Words.count(overview.Acting, "check")} at work.`
	elseif overview.Acting == 0 then
		return `{Words.count(overview.Learning, "check")} still learning this game.`
	end
	return `{Words.count(overview.Acting, "check")} at work, {overview.Learning} still learning.`
end

--- Whether so many checks are suspended that finding nobody says little.
function Headline.IsMostlyPaused(overview: Views.Overview): boolean
	return overview.Suspended > 2 and overview.Suspended >= overview.Acting
end

--- Reads the headline from the two views. Nil while they load.
function Headline.Read(overview: Views.Overview?, people: Views.People?, problem: string?): Headline?
	if not overview then
		return if problem
			then {
				Icon = "Warning",
				Color = "Warning",
				Title = "Couldn't load it",
				Text = problem,
				IsUrgent = false,
				Waiting = {},
			}
			else nil
	elseif not overview.IsOn then
		return {
			Icon = "Shield",
			Color = "Faint",
			Title = "Turned off",
			Text = "Config.luau turns it off for this game.",
			IsUrgent = false,
			Waiting = {},
		}
	end

	local waiting: { Views.Person } = {}
	for _, person in if people then people.People else {} do
		if Points.NeedsLook(person) then
			table.insert(waiting, person)
		end
	end
	local questions = if overview.CanConfigure then overview.Questions else 0
	local question = if questions == 1
		then "A question waits for you"
		else `{questions} questions wait for you`
	if #waiting > 0 then
		local first = waiting[1]
		local ids: { number } = {}
		for index, person in waiting do
			ids[index] = person.UserId
		end
		return {
			Icon = "Alert",
			Color = "Warning",
			Title = if #waiting == 1
				then `{first.DisplayName} needs a look`
				else `{Words.count(#waiting, "player")} need a look`,
			Text = if questions > 0 then `{question} as well.` else "Press to see why.",
			IsUrgent = true,
			Waiting = ids,
		}
	elseif overview.Suspended > 0 then
		return {
			Icon = "Warning",
			Color = "Warning",
			Title = if Headline.IsMostlyPaused(overview)
				then "Mostly paused"
				elseif overview.Suspended == 1 then "A check is paused"
				else `{overview.Suspended} checks are paused`,
			Text = if overview.Suspended == 1
				then "It went off for many players."
				else "They went off for many players.",
			IsUrgent = true,
			Waiting = {},
		}
	elseif questions > 0 then
		return {
			Icon = "Info",
			Color = "Accent",
			Title = question,
			Text = "A check needs to know your game.",
			IsUrgent = false,
			Waiting = {},
		}
	end
	return {
		Icon = "Check",
		Color = "Success",
		Title = "Nothing to do",
		Text = describeChecks(overview),
		IsUrgent = false,
		Waiting = {},
	}
end

--- The headline, kept up to date.
function Headline.new(scope: Scope.Scope): State.State<Headline?>
	return State.computed(
		scope,
		{ AntiCheat.Overview.Data, AntiCheat.People.Data, AntiCheat.Overview.Problem },
		Headline.Read
	)
end

return Headline
