--!strict
--[[
	Fades a whole tree of instances with a state from 0, invisible, to 1, as designed.

		Fade(scope, frame, opacity.Value)

	Trees inside one another can fade at the same time: a row fades in while its window does.

	A CanvasGroup could do this too, but it draws its contents to a texture that turns blurry at
	low graphics quality, and this interface is mostly small text.

	While partly faded, other code can keep changing transparency: a value that isn't the one
	written here is taken as the new unfaded value. Nothing is watched when fully visible.
]]

local Client = script.Parent.Parent
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

type Entry = {
	Instance: any,
	Property: string,
	--- Transparency when fully visible.
	Base: number,
	--- Transparency last written, as the instance reports it.
	Written: number,
	--- How visible each fade that covers it makes it.
	Factors: { [{}]: number },
}

--- Everything that is partly faded at the moment, by instance.
local faded: { [Instance]: { Entry } } = {}

--- The properties to fade by class, once an instance of it was met. Shared, so don't change them.
local known: { [string]: { string } } = {}

local function findProperties(instance: Instance): { string }
	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		return { "BackgroundTransparency", "TextTransparency" }
	elseif instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		return { "BackgroundTransparency", "ImageTransparency" }
	elseif instance:IsA("ScrollingFrame") then
		return { "BackgroundTransparency", "ScrollBarImageTransparency" }
	elseif instance:IsA("GuiObject") then
		return { "BackgroundTransparency" }
	elseif instance:IsA("UIStroke") or instance:IsA("UIShadow") or instance.ClassName == "UIBlur" then
		return { "Transparency" }
	end
	return {}
end

local function propertiesOf(instance: Instance): { string }
	local class = instance.ClassName
	local properties = known[class]
	if not properties then
		properties = findProperties(instance)
		known[class] = properties
	end
	return properties
end

local function entriesOf(instance: Instance): { Entry }?
	local entries = faded[instance]
	if entries then
		return entries
	end
	local properties = propertiesOf(instance)
	if #properties == 0 then
		return nil
	end
	local created: { Entry } = {}
	for _, property in properties do
		local value = (instance :: any)[property]
		table.insert(created, {
			Instance = instance,
			Property = property,
			Base = value,
			Written = value,
			Factors = {},
		})
	end
	faded[instance] = created
	return created
end

local function write(entry: Entry)
	local current = entry.Instance[entry.Property]
	if current ~= entry.Written then
		entry.Base = current
	end
	local visibility = 1
	for _, factor in entry.Factors do
		visibility *= factor
	end
	local value = 1 - (1 - entry.Base) * visibility
	if value ~= current then
		entry.Instance[entry.Property] = value
		-- Instances keep fewer digits.
		current = entry.Instance[entry.Property]
	end
	entry.Written = current
end

return function(scope: Scope.Scope, root: GuiObject, opacity: State.State<number>)
	--- Tells this fade apart from others that cover the same instances.
	local key = {}
	local covered: { [Instance]: boolean } = {}
	local added: RBXScriptConnection? = nil
	local visibility = 1

	local function cover(instance: Instance)
		local entries = entriesOf(instance)
		if entries then
			covered[instance] = true
			for _, entry in entries do
				entry.Factors[key] = visibility
				write(entry)
			end
		end
	end

	--- Leaves everything as designed, apart from what other fades do.
	local function release()
		if added then
			added:Disconnect()
			added = nil
		end
		for instance in covered do
			local entries = faded[instance] or {}
			local free = true
			for _, entry in entries do
				entry.Factors[key] = nil
				write(entry)
				free = free and next(entry.Factors) == nil
			end
			if free then
				faded[instance] = nil
			end
		end
		table.clear(covered)
	end

	local function rewrite()
		for instance in covered do
			for _, entry in faded[instance] do
				entry.Factors[key] = visibility
				write(entry)
			end
		end
	end

	-- What changed while it was hidden, or because it is shown, mustn't be seen for a frame.
	scope:Connect(root:GetPropertyChangedSignal("Visible"), function()
		if root.Visible then
			task.defer(rewrite)
		end
	end)

	scope:Add(release)
	scope:Add(opacity:observe(function(value)
		value = math.clamp(value, 0, 1)
		if value == visibility then
			return
		end
		visibility = value
		if visibility == 1 then
			release()
		elseif not added then
			added = root.DescendantAdded:Connect(cover)
			cover(root)
			for _, descendant in root:GetDescendants() do
				cover(descendant)
			end
		else
			rewrite()
		end
	end))
end
