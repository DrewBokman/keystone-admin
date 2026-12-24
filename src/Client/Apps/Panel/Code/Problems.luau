--!strict
--- The line below the editor: what is wrong in the code, where the caret is and the limits. Its last button opens
--- the tools for the code.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Code = require(Client.Stores.Code)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local IconButton = require(Client.Components.IconButton)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Tools = require(script.Parent.Tools)
local Words = require(script.Parent.Parent.Words)

export type Diagnostic = {
	Severity: "Error" | "Warning" | "Info",
	Message: string,
	Line: number,
	Column: number,
	FromCompiler: boolean?,
}

export type Options = {
	Problems: State.State<{ Diagnostic }>,
	Caret: State.State<string>,
	--- What CodeEditor returned.
	Editor: any,
	IsShown: State.State<boolean>,
}

--- The first error, or else the first warning.
local function worst(problems: { Diagnostic }): Diagnostic?
	local found: Diagnostic? = nil
	for _, problem in problems do
		if problem.Severity == "Error" then
			return problem
		elseif not found and problem.Severity == "Warning" then
			found = problem
		end
	end
	return found
end

--- Characters that code can have. The server says that, and refuses more.
local function maxLength(): number
	return Session.Catalog:get().Interface.MaxCodeLength or math.huge
end

local function isTooLong(length: number): boolean
	return length > maxLength()
end

--- What limits are called in one or two words.
local function nameOf(limits: CodeLimits.Limits?): string
	local current, maximum = Code.GetLimits(limits)
	if not current or not maximum then
		return "Limits"
	end
	local preset = CodeLimits.PresetOf(current, maximum)
	return `Limits: {if preset then preset.Label else "your own"}`
end

--- Fills the lines 7 and 8 of a column.
return function(scope: Scope.Scope, parent: Instance, options: Options)
	local problems, editor = options.Problems, options.Editor
	local hasTools = State.value(false)
	local shown = State.computed(scope, { problems }, worst)
	local count = State.computed(scope, { problems }, function(all)
		local errors, warnings = 0, 0
		for _, problem in all do
			errors += if problem.Severity == "Error" then 1 else 0
			warnings += if problem.Severity == "Warning" then 1 else 0
		end
		return errors + warnings
	end)
	local problemButton: TextButton = New(scope, "TextButton", {
		Name = "Problem",
		LayoutOrder = 1,
		Size = UDim2.fromScale(0, 1),
		SelectionImageObject = Shape.selection(scope, "Chip"),
		Interactable = State.computed(scope, { shown }, function(problem)
			return problem ~= nil
		end),
		On = {
			Activated = function()
				local problem = shown:get()
				if problem then
					editor.GoTo(problem.Line, problem.Column)
				end
			end,
		},
	}, {
		Shape.fill(scope),
		Label(scope, {
			Text = State.computed(scope, { shown, count, Code.Text }, function(problem, many, text)
				if isTooLong(#text) then
					return `{Words.count(#text - maxLength(), "character")} too long`
				elseif not problem then
					return if text == ""
						then ""
						elseif #text > CodeLimits.MAX_CHECKED then "Too long to check"
						else "No problems found"
				end
				local more = if many > 1 then ` ({many - 1} more)` else ""
				return `Line {problem.Line}: {problem.Message}{more}`
			end),
			Size = "Small",
			Color = State.computed(
				scope,
				{ shown, Code.Text, Theme.color("Danger"), Theme.color("Warning"), Theme.color("Secondary") },
				function(problem, text, danger, warning, rest): Color3
					if isTooLong(#text) then
						return danger
					end
					return if not problem then rest elseif problem.Severity == "Error" then danger else warning
				end
			),
			Props = { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0) },
		}) :: Instance,
	})
	Interaction.wash(scope, problemButton)
	New(scope, "Frame", {
		Name = "Status",
		LayoutOrder = 7,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = options.IsShown,
		Parent = parent,
	}, {
		Shape.row(scope, 2),
		problemButton,
		Label(scope, {
			Text = options.Caret,
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Position", LayoutOrder = 2 },
		}) :: Instance,
		Button(scope, {
			Label = State.computed(scope, { Code.Limits, Code.Overview.Data }, function(limits)
				return nameOf(limits)
			end),
			Variant = "ghost",
			OnActivated = function()
				Code.View:set("details")
			end,
			Props = { Name = "Limits", LayoutOrder = 3 },
		}) :: Instance,
		IconButton(scope, {
			Icon = "More",
			Label = "Tools for the code",
			OnActivated = function()
				hasTools:set(not hasTools:get())
			end,
			Props = { LayoutOrder = 4 },
		}) :: Instance,
	})
	Reveal(scope, {
		Open = State.computed(scope, { hasTools, options.IsShown }, function(tools, isShown)
			return tools and isShown
		end),
		Build = function(own, content)
			Tools(own, content, editor)
		end,
		Props = { Name = "CodeTools", LayoutOrder = 8, Parent = parent },
	})
end
