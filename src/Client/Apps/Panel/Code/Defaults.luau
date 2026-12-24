--!strict
--- The limits that code starts with when nobody chose others.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Code = require(Client.Stores.Code)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Context = require(script.Parent.Parent.Context)
local Header = require(script.Parent.Parent.Header)
local Label = require(Client.Components.Label)
local LimitsForm = require(script.Parent.LimitsForm)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Parts = require(script.Parent.Parent.Parts)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)

type Limits = CodeLimits.Limits

--- Everything Config.luau caps, as a sentence. Empty when it caps nothing.
local function describeMaximum(maximum: Limits): string
	local parts = {}
	for _, field in CodeLimits.Fields do
		local most = (maximum :: any)[field.Id]
		if most > 0 and most < field.Max then
			table.insert(parts, CodeLimits.Describe(field, most))
		end
	end
	return if #parts > 0 then `The most that Config.luau allows:\n{table.concat(parts, "\n")}` else ""
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	Header(scope, context, {
		Title = "Limits for new code",
		OnBack = function()
			Code.Shown:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local contents = scope:Child()
	--- Built once the server has said what they are, and again after they changed.
	local key = State.computed(scope, { Code.Overview.Data }, function(data)
		return if data then `{CodeLimits.Format(data.Defaults)} {data.Write}` else ""
	end)
	scope:Add(key:observe(function(is)
		contents:Clear()
		local data = Code.Overview.Data:get()
		if is == "" or not data then
			return
		end
		local section = Parts.Section(contents, column, 1)
		Label(contents, {
			Text = "Code gets these when nothing else is chosen for a run or saved with a script. "
				.. "They are the same on every server, and don't change what is running already.",
			Color = "Secondary",
			Wrapped = true,
			Props = { LayoutOrder = 1, Parent = section },
		})
		local wanted = State.value(data.Defaults :: Limits)
		local sending, isWrong = State.value(false), State.value(false)
		LimitsForm(contents, {
			Limits = wanted,
			Maximum = State.value(data.Maximum),
			OnChanged = function(limits)
				wanted:set(limits)
			end,
			Wrong = isWrong,
			ReadOnly = not data.Write,
			Parent = section,
			Order = 2,
		})
		if data.Write then
			local save: TextButton
			save = Button(contents, {
				Label = "Use for new code",
				Variant = "primary",
				Disabled = State.computed(
					contents,
					{ wanted, sending, isWrong },
					function(limits, busy, wrong)
						return busy or wrong or CodeLimits.Format(limits) == CodeLimits.Format(data.Defaults)
					end
				),
				OnActivated = function()
					local from = Measure.center(save)
					sending:set(true)
					task.spawn(function()
						Code.Do(`codelimits {CodeLimits.Format(wanted:get())}`, from)
						sending:set(false)
						Code.Overview.Load()
					end)
				end,
				Props = { LayoutOrder = 1 },
			}) :: TextButton
			New(contents, "Frame", {
				Name = "Buttons",
				LayoutOrder = 3,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = section,
			}, { Shape.row(contents, 2), save })
		else
			Parts.Note(
				contents,
				section,
				3,
				"Key",
				"Only people who may run code on the server can change them."
			)
		end
		local maximum = describeMaximum(data.Maximum)
		if maximum ~= "" then
			Parts.Note(contents, Parts.Section(contents, column, 2), 1, "Info", maximum)
		end
	end))
end
