--!nocheck
--[[
	What exists on which class: the Roblox API description in ApiDump.txt (see GenerateApi.luau), plus
	default property values from Lune's reflection database.
]]
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local Datatypes = require("./Datatypes")

local Api = {}

export type Member = {
	kind: "property" | "method" | "event" | "callback",
	name: string,
	category: string?, -- Primitive, DataType, Enum, Class or Group
	display: string?, -- category in the Properties window
	type: string?,
	read: string, -- security, "-" when open to scripts
	write: string,
	readOnly: boolean,
	notScriptable: boolean,
	deprecated: boolean,
	yields: boolean,
	--- Whether functions bound with RunService:BindToSimulation may use it.
	simulated: boolean,
	params: { { name: string, category: string, type: string, optional: boolean } }?,
}

local CAPABILITIES = {
	P = "Plugin",
	L = "LocalUser",
	R = "RobloxScript",
	X = "RobloxEngine",
	N = "NotAccessible",
}

local classes = {}
Api.classes = classes

--- The name Roblox uses in "lacking capability ..." errors.
function Api.capability(security: string): string
	return CAPABILITIES[security] or security
end

do
	local here = debug.info(1, "s"):gsub("[^/]+$", "")
	local class
	for line in fs.readFile(`{here}ApiDump.txt`):gmatch("[^\n]+") do
		local fields = line:split("|")
		local tag, name = fields[1], fields[2]
		if tag == "C" then
			class = {
				name = name,
				superName = fields[3],
				service = fields[4]:find("S") ~= nil,
				creatable = fields[4]:find("[XS]") == nil,
				deprecated = fields[4]:find("D") ~= nil,
				own = {},
			}
			classes[name] = class
		else
			local member = { name = name }
			local tags
			if tag == "P" then
				member.kind = "property"
				member.category, member.type = fields[3]:match("^(%w+):(.+)$")
				member.read, member.write = fields[4]:sub(1, 1), fields[4]:sub(2, 2)
				tags = fields[5]
				member.display = fields[6]
			else
				member.kind = if tag == "F" then "method" elseif tag == "E" then "event" else "callback"
				member.read, member.write = fields[3], fields[3]
				tags = fields[4]
				if tag == "F" then
					member.params = {}
					for param in fields[5]:gmatch("%S+") do
						local paramName, category, kind, default = param:match("^(.-):(%w+):([^=]+)(=?)$")
						table.insert(member.params, {
							name = paramName,
							category = category,
							type = kind:gsub("%?$", ""),
							optional = default == "=" or kind:sub(-1) == "?",
						})
					end
				end
			end
			member.readOnly = tags:find("R") ~= nil
			member.notScriptable = tags:find("N") ~= nil
			member.deprecated = tags:find("D") ~= nil
			member.yields = tags:find("Y") ~= nil
			member.simulated = tags:find("A") ~= nil
			class.own[name] = member
		end
	end
	for _, entry in classes do
		entry.super = classes[entry.superName]
	end
	for _, entry in classes do
		-- Member lookup falls through to the superclass.
		entry.members = entry.own
		if entry.super then
			setmetatable(entry.own, { __index = entry.super.own })
		end
	end
end

-- Where the API description is less strict, or less precise, than the engine.
classes.Instance.own.WaitForChild.params[2].optional = true
for _, name in { "Script", "ModuleScript" } do
	local member = classes[name].own.Source
	member.read, member.write = "P", "P"
end

local ancestry = {}

--- Whether a class is, or derives from, another. False for class names that do not exist.
function Api.isA(class, name: string): boolean
	local known = ancestry[class]
	if not known then
		known = {}
		local current = class
		while current do
			known[current.name] = true
			current = current.super
		end
		ancestry[class] = known
	end
	return known[name] == true
end

local ZERO = {
	bool = false,
	int = 0,
	int64 = 0,
	float = 0,
	double = 0,
	string = "",
}
local ZERO_TYPES = {
	ContentId = "",
	Vector3 = Datatypes.Vector3.zero,
	Vector2 = Datatypes.Vector2.zero,
	CFrame = Datatypes.CFrame.identity,
	Content = Datatypes.Content.none,
	Color3 = Datatypes.Color3.new(),
	UDim2 = Datatypes.UDim2.new(),
	UDim = Datatypes.UDim.new(),
	Rect = Datatypes.Rect.new(),
}

-- Defaults that Lune's database does not know.
local DEFAULTS = {
	Player = {
		CameraMode = "Classic",
		MembershipType = "None",
		DevComputerMovementMode = "UserChoice",
		DevTouchMovementMode = "UserChoice",
		DevComputerCameraMode = "UserChoice",
		DevTouchCameraMode = "UserChoice",
		DevCameraOcclusionMode = "Zoom",
		DevEnableMouseLock = true,
		AutoJumpEnabled = true,
		CanLoadCharacterAppearance = true,
		Neutral = true,
	},
	Instance = { Archivable = true },
	DataStoreGetOptions = { UseCache = true },
	UserInputService = { MouseBehavior = "Default", MouseIconEnabled = true },
	GuiService = {
		AutoSelectGuiEnabled = true,
		GuiNavigationEnabled = true,
		TouchControlsEnabled = true,
		PreferredTransparency = 1,
	},
	GuiObject = { InputSink = "None", Visible = true, Interactable = true },
	WeldConstraint = { Enabled = true },
	Humanoid = { Health = 100 },
	Decal = { ResampleMode = "Default" },
	UIBlur = { Color = Datatypes.Color3.new(1, 1, 1), Enabled = true, Strength = "Medium", Transparency = 0 },
	BaseScript = { Enabled = true },
	LayerCollector = { Enabled = true, ResetOnSpawn = true, InputSinkEnabled = "Default" },
}

local database

local function override(class, member)
	local current = class
	while current do
		local value = DEFAULTS[current.name] and DEFAULTS[current.name][member.name]
		if value ~= nil then
			return if member.category == "Enum" then Datatypes.toEnum(value, member.type) else value
		end
		current = current.super
	end
	return nil
end

--- The value a fresh instance has. The second result is false when nothing is known about it.
function Api.default(class, member): (any, boolean)
	local defaults = class.defaults
	if not defaults then
		database = database or roblox.getReflectionDatabase()
		local entry = database:FindClass(class.name)
		defaults = if entry then entry.DefaultProperties else {}
		class.defaults = defaults
		class.converted = {}
		local ok, sample = pcall(roblox.Instance.new, class.name)
		class.sample = if ok then sample else nil
	end
	local name = member.name
	local value = class.converted[name]
	if value ~= nil then
		return value, true
	end
	local source = defaults[name]
	if source ~= nil then
		value = Datatypes.fromLune(source)
	end
	if value == nil then
		value = override(class, member)
	end
	if value == nil and member.category == "Enum" and class.sample then
		-- Lune's instances know a few enum defaults that the database entry leaves out.
		local ok, result = pcall(function()
			return class.sample[name]
		end)
		value = if ok then result else nil
	end
	if value == nil then
		if member.category == "Primitive" then
			value = ZERO[member.type]
		elseif member.category == "DataType" then
			value = ZERO_TYPES[member.type]
		elseif member.category == "Class" then
			return nil, true
		end
		if value == nil then
			-- Optional datatypes, such as CustomPhysicalProperties, start out nil.
			return nil, member.category == "DataType"
		elseif member.readOnly then
			return value, false
		end
	end
	class.converted[name] = value
	return value, true
end

return Api
