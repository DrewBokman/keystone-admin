--!strict
--[[
	Whether posting to Discord works, what to do if it doesn't, and a button that tries it.

	The server decides and words all of it. It never says anything about the address, so this can't show it either.
]]

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Button = require(Client.Components.Button)
local GameSettings = require(Client.Stores.GameSettings)
local Icon = require(Client.Components.Icon)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local Shape = require(Client.Components.Shape)
local Spinner = require(Client.Components.Spinner)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Scope = Scope.Scope
type Status = SettingsTypes.Discord

--- How each tone looks. Color is the name of a token.
local LOOKS: { [string]: { Icon: Icon.Name, Color: string } } = {
	good = { Icon = "Check", Color = "Success" },
	neutral = { Icon = "Info", Color = "Accent" },
	warning = { Icon = "Clock", Color = "Warning" },
	bad = { Icon = "Alert", Color = "Danger" },
}
--- States that end by themselves, and the seconds until the server is asked again.
local PASSING: { [string]: boolean } = { limited = true, down = true }
local ASK_AGAIN_SECONDS = 5
local BADGE = 32
local NUMBER = 22

--- A round spot with something in the middle.
local function spot(scope: Scope, side: number, color: State.State<Color3>, transparency: number): Frame
	return New(scope, "Frame", {
		Name = "Spot",
		Size = UDim2.fromOffset(side, side),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency,
	}, { Shape.corner(scope, "Round") })
end

--- Something small at the left, and texts below one another in the rest of the width. Inside moves it in from the left.
local function besides(
	scope: Scope,
	parent: Instance,
	order: number,
	lead: GuiObject,
	gap: number,
	inside: number?
): Frame
	local inset = lead.Size.X.Offset + gap
	local texts: Frame = New(scope, "Frame", {
		Name = "Texts",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(inset, 0),
		Size = UDim2.new(1, -inset, 0, lead.Size.Y.Offset),
	}, { Shape.column(scope, 0.5, { VerticalAlignment = Enum.VerticalAlignment.Center }) })
	New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.padding(scope, 0, 0, 0, (inside or 0) / 4),
		lead,
		texts,
	})
	return texts
end

--- What is known, with the steps that lead on.
local function describe(scope: Scope, parent: Frame, status: Status, isNew: boolean)
	local look = LOOKS[status.Tone] or LOOKS.neutral
	local round = spot(scope, BADGE, Theme.color(look.Color), 0.84)
	round.AnchorPoint, round.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	local badge: Frame = New(
		scope,
		"Frame",
		{ Name = "Badge", Size = UDim2.fromOffset(BADGE, BADGE) },
		{ round }
	)
	Icon(scope, {
		Name = look.Icon,
		Color = Theme.color(look.Color),
		Props = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = round },
	})
	if isNew then
		local scale = Motion.spring(scope, 0.5, Motion.Pop)
		New(scope, "UIScale", { Scale = scale.Value, Parent = round })
		scale:To(1)
	end
	local texts = besides(scope, parent, 1, badge, 12)
	Label(scope, {
		Text = status.Title,
		Font = "SemiBold",
		Wrapped = true,
		Props = { Name = "Title", LayoutOrder = 1, Parent = texts },
	})
	Blocks.Prose(scope, texts, 2, status.Text, { Size = "Small" })

	for index, step in status.Steps or {} do
		local number = spot(scope, NUMBER, Theme.color("Pressed"), 0)
		Label(scope, {
			Text = tostring(index),
			Size = "Small",
			Font = "SemiBold",
			Props = {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Parent = number,
			},
		})
		-- Below the middle of the badge.
		local line =
			besides(scope, parent, 1 + index, number, 12 + (BADGE - NUMBER) / 2, (BADGE - NUMBER) / 2)
		Blocks.Prose(scope, line, 1, step, { Size = "Small", Color = "Text" })
	end
end

return function(scope: Scope, parent: Instance, order: number)
	local status: State.State<Status?> = State.value(nil :: Status?)
	local problem = State.value(nil :: string?)
	local isTesting = State.value(false)
	--- Whether there is nothing to try yet, so that the button only looks whether there is now.
	local isMissing = State.computed(scope, { status }, function(current: Status?): boolean
		return current ~= nil and current.State == "missing"
	end)
	local hasLooked = State.value(false)
	--- Counts requests, so that a slow answer doesn't replace a newer one.
	local latest = 0

	--- Asks the server how it is, or to try it.
	local function ask(isTest: boolean)
		latest += 1
		local own = latest
		if isTest then
			isTesting:set(true)
		end
		scope:Add(task.spawn(function()
			local ok, answer = Net.Settings("discord", { Test = isTest })
			State.batch(function()
				if isTest then
					isTesting:set(false)
				end
				if own ~= latest then
					return
				end
				problem:set(if ok then nil else answer)
				if ok then
					status:set(answer)
				end
			end)
		end))
	end

	local section = Blocks.Section(scope, parent, order)
	section.Name = "Discord"
	local card: Frame = New(scope, "Frame", {
		Name = "Card",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Parent = section,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 3.5, 3.5),
		Shape.column(scope, 3.5),
	})
	local body: Frame = New(scope, "Frame", {
		Name = "Status",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	}, { Shape.column(scope, 3) })

	local contents = scope:Child()
	local shown: string? = nil
	scope:Add(State.computed(scope, { status, problem }, function(current: Status?, failed: string?): Status?
		return if current or not failed
			then current
			else {
				State = "",
				Tone = "warning",
				Title = "Couldn't load it",
				Text = failed,
				IsStudio = false,
			}
	end):observe(function(current: Status?)
		contents:Clear()
		if current then
			-- The badge only moves when there is something new to see, not each time that it is asked.
			describe(contents, body, current, shown ~= nil and shown ~= current.State)
			shown = current.State
		else
			local texts = besides(contents, body, 1, Spinner(contents, { Side = 20 }), 12)
			Label(contents, {
				Text = "Looking whether it works",
				Color = "Secondary",
				Props = { LayoutOrder = 1, Parent = texts },
			})
		end
	end))

	local answer = State.computed(
		scope,
		{ status, problem, isTesting, hasLooked },
		function(current: Status?, failed: string?, isBusy, looked): string
			if isBusy then
				return "On its way"
			elseif failed then
				return failed
			elseif looked and current and current.State == "missing" then
				return "Nothing there yet. This server may be too old to see it."
			end
			return (current and current.Answer) or ""
		end
	)
	New(scope, "Frame", {
		Name = "Test",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	}, {
		Shape.row(scope, 3),
		Button(scope, {
			Label = State.computed(scope, { isMissing }, function(missing): string
				return if missing then "Look again" else "Send a test"
			end),
			Disabled = State.computed(
				scope,
				{ status, isTesting },
				function(current: Status?, isBusy): boolean
					return isBusy or not current
				end
			),
			OnActivated = function()
				local missing = isMissing:get()
				ask(not missing)
				hasLooked:set(missing)
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		New(scope, "Frame", { Name = "Answer", LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, {
				Text = answer,
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Text" },
			}) :: Instance,
		}),
	})

	local notes = scope:Child()
	scope:Add(status:observe(function(current: Status?)
		notes:Clear()
		if current and current.Note then
			Blocks.Note(notes, section, 2, "Warning", current.Note, "Warning")
		end
		if current and current.IsStudio then
			Blocks.Note(notes, section, 3, "Info", "In Studio, only tests are posted.")
		end
	end))

	-- What was saved can change whether it works.
	scope:Add(GameSettings.Snapshot:observe(function()
		if not isTesting:get() then
			ask(false)
		end
	end))
	local waiting = scope:Child()
	scope:Add(status:observe(function(current: Status?)
		waiting:Clear()
		if current and PASSING[current.State] then
			waiting:Delay(ASK_AGAIN_SECONDS, function()
				if not isTesting:get() then
					ask(false)
				end
			end)
		end
	end))
end
