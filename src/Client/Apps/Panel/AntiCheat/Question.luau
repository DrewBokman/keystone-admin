--!strict
--- Something that only the owner of the game can answer, with both answers and what follows from each. Others can
--- read it.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Modes = require(script.Parent.Modes)
local New = require(Client.Core.New)
local Pieces = require(script.Parent.Pieces)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Views = require(Client.Parent.Shared.AntiCheatTypes)

--- The check is the one that asks. The card says so with Title.
return function(
	scope: Scope.Scope,
	parent: Instance,
	order: State.Can<number>,
	check: State.State<Views.Check>
): Frame
	local card = Pieces.Card(scope, parent, order, { Name = "Question" })
	New(scope, "UIStroke", { Color = Theme.color("Accent"), Parent = card })
	Label(scope, {
		Text = State.computed(scope, { check }, function(current)
			return current.Name
		end),
		Size = "Small",
		Font = "SemiBold",
		Color = "Secondary",
		Props = { Name = "Title", LayoutOrder = 1, Parent = card },
	})
	--- Stays readable while it closes.
	local last = check:get().Question or ""
	Pieces.Text(
		scope,
		card,
		2,
		State.computed(scope, { check }, function(current): string
			last = current.Question or last
			return last
		end)
	)
	local canAnswer = Pieces.CanUse(scope, "acanswer")
	Pieces.Text(
		scope,
		card,
		3,
		State.computed(scope, { check }, function(current): string
			local names = current.Players or {}
			return if #names > 0 then `Seen here lately with: {table.concat(names, ", ")}.` else ""
		end),
		"Secondary",
		{
			Name = "Players",
			Visible = State.computed(scope, { check }, function(current)
				return #(current.Players or {}) > 0
			end),
		}
	)
	--- An answer with what follows from it.
	local function answer(label: string, choice: string, place: number, follows: State.Can<string>)
		local button: TextButton
		button = Button(scope, {
			Label = label,
			OnActivated = function()
				Pieces.Run(`acanswer {check:get().Id} {choice}`, Measure.center(button))
			end,
			Props = { Name = choice, LayoutOrder = place, Visible = canAnswer, Parent = card },
		}) :: TextButton
		Pieces.Text(scope, card, place + 1, follows, "Secondary", {
			Name = "Follows",
			Visible = canAnswer,
		})
	end
	answer(
		"Part of my game",
		"feature",
		4,
		"Nobody gets points for it from now on, in all servers of this game."
	)
	answer(
		"Cheating",
		"cheat",
		6,
		State.computed(scope, { check }, function(current)
			return `"{current.Name}" starts right away in all servers. {Modes.Describe(current.Mode).About}`
		end)
	)
	Pieces.Text(scope, card, 8, "An owner of the game can answer this.", "Secondary", {
		Visible = State.computed(scope, { canAnswer }, function(can)
			return not can
		end),
	})
	return card
end
