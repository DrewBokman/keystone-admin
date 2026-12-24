--!strict
--- The code that is being written, or the saved script that is opened.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Code = require(Client.Stores.Code)
local Context = require(script.Parent.Parent.Context)
local Header = require(script.Parent.Parent.Header)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local ScriptDetails = require(script.Parent.ScriptDetails)
local State = require(Client.Core.State)
local Swap = require(Client.Components.Swap)
local Tabs = require(Client.Components.Tabs)
local Theme = require(Client.Theme)
local Words = require(script.Parent.Parent.Words)
local Writer = require(script.Parent.Writer)

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local naming = State.value(false)
	local save: TextButton
	save = Button(scope, {
		Label = "Save",
		Disabled = State.computed(scope, { Code.IsDirty, Code.Text }, function(isDirty, text)
			return not isDirty or string.match(text, "^%s*$") ~= nil
		end),
		OnActivated = function()
			if Code.Name:get() == "" or Code.IsGone:get() then
				State.batch(function()
					Code.View:set("code")
					naming:set(not naming:get())
				end)
			else
				task.spawn(Code.Save, nil, Measure.center(save))
			end
		end,
		Props = {
			Name = "Save",
			Visible = State.computed(scope, { Code.Overview.Data }, function(overview)
				return overview ~= nil and overview.Write
			end),
		},
	}) :: TextButton
	Header(scope, context, {
		Title = State.computed(scope, { Code.Name }, function(name)
			return if name == "" then "New code" else name
		end),
		Subtitle = State.computed(
			scope,
			{ Code.Name, Code.IsDirty, Code.IsGone, Code.Scripts.Data, context.Now },
			function(name, isDirty, gone, _, now)
				local entry = if name ~= "" then Code.Find(name) else nil
				if gone then
					return "Not saved any more"
				elseif not entry then
					return "Not saved"
				elseif isDirty then
					return "Changed, not saved"
				end
				return `Saved by {entry.ByName}, {string.lower(Words.ago(entry.At, now))}`
			end
		),
		Tools = { save },
		OnBack = function()
			Code.Shown:set(nil)
		end,
		Props = { Parent = parent },
	})
	local hasTabs = State.computed(scope, { context.Top }, function(top)
		return top > 0
	end)
	Tabs(scope, {
		Items = { { Id = "code", Label = "Code" }, { Id = "details", Label = "Details and limits" } },
		Selected = Code.View,
		OnSelected = function(id)
			Code.View:set(id)
		end,
		Props = {
			Position = State.computed(scope, { context.Top }, function(top)
				return UDim2.fromOffset(Context.SIDE - 4, top)
			end),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.new(1, -2 * Context.SIDE + 8, 0, height)
			end),
			Visible = hasTabs,
			Parent = parent,
		},
	})
	local offset = State.computed(scope, { context.Top, Theme.Control }, function(top, height)
		return if top > 0 then top + height + 8 else 4
	end)
	local body: Frame = New(scope, "Frame", {
		Name = "Body",
		Position = State.computed(scope, { offset }, function(top)
			return UDim2.fromOffset(0, top)
		end),
		Size = State.computed(scope, { offset }, function(top)
			return UDim2.new(1, 0, 1, -top)
		end),
		Parent = parent,
	})
	Swap(scope, {
		Key = Code.View,
		Axis = "X",
		Direction = function(_, to)
			return if to == "details" then 1 else -1
		end,
		Build = function(own, view, frame)
			if view == "details" then
				ScriptDetails(own, frame, function()
					State.batch(function()
						Code.View:set("code")
						naming:set(true)
					end)
				end)
			else
				Writer(own, context, frame, naming)
			end
		end,
		Props = { Parent = body },
	})
end
