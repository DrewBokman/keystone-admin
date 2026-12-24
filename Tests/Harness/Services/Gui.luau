--!nocheck
--[[
	GUI objects: when layout runs, and what depends on it.

	Layout is lazy. Changing anything that affects it marks the ScreenGui as dirty; it is laid out again
	when a script reads a measured property such as AbsoluteSize, and once at the end of every frame, when
	the change events of measured properties fire.
]]
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local Layout = require("../LayoutLoader")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector2 = Datatypes.Vector2
local read, store = Instances.read, Instances.store

-- Changing these cannot move or resize anything.
local COSMETIC = {}
for name in
	([[
		BackgroundColor3 BackgroundTransparency BorderColor3 TextColor3 TextTransparency TextStrokeColor3
		TextStrokeTransparency ImageColor3 ImageTransparency Image ImageContent ImageRectOffset ImageRectSize ZIndex
		Active Interactable AutoButtonColor Modal Selectable Selected Color Transparency Enabled Offset GroupTransparency
		GroupColor3 ScrollBarImageColor3 ScrollBarImageTransparency CursorPosition SelectionStart TextEditable ClearTextOnFocus
		PlaceholderColor3 ClipsDescendants DisplayOrder ZIndexBehavior ResetOnSpawn CornerRadius Thickness Archivable
		SelectionOrder NextSelectionUp NextSelectionDown NextSelectionLeft NextSelectionRight SelectionImageObject
	]]):gmatch("%S+")
do
	COSMETIC[name] = true
end

local MEASURED = {
	AbsoluteSize = Vector2.zero,
	AbsolutePosition = Vector2.zero,
	AbsoluteRotation = 0,
	AbsoluteContentSize = Vector2.zero,
	AbsoluteCanvasSize = Vector2.zero,
	AbsoluteWindowSize = Vector2.zero,
	AbsoluteCellSize = Vector2.zero,
	AbsoluteCellCount = Vector2.zero,
	TextBounds = Vector2.zero,
	TextFits = true,
}

local function isGui(record)
	local class = record.class
	if class.isGui == nil then
		class.isGui = Api.isA(class, "GuiBase2d") or Api.isA(class, "UIBase")
	end
	return class.isGui
end

local function collectorOf(record)
	local current = record
	while current do
		if Api.isA(current.class, "LayerCollector") then
			return current
		end
		current = current.parent
	end
	return nil
end

--- The client whose screen a GUI is on, or nil for GUIs in the workspace.
local function screenSide(world, collector)
	local current = collector
	while current do
		if current.privateTo then
			return world:clientOf(current.privateTo)
		end
		current = current.parent
	end
	return nil
end

local function measure(world, collector)
	collector.layoutDirty = false
	if not Layout then
		Instances.unsupported(world, "layout without Layout.luau")
	end
	world.measuring = true
	local side = screenSide(world, collector)
	local viewport = if side then side.viewport else world.viewport
	local moved = {}
	local function set(instance, name, value)
		local record = Instances.record(instance)
		if name == "CanvasPosition" then
			-- Layout reports the position after clamping it to the canvas.
			if read(record, name) ~= value then
				store(record, name, value)
			end
			return
		end
		record.measured = record.measured or {}
		local old = record.measured[name]
		if old == nil then
			old = MEASURED[name]
		end
		if old ~= value then
			table.insert(moved, { record, name, value, old })
		end
		record.measured[name] = value
	end
	local ok, problem = pcall(Context.with, side or world.test, function()
		Layout.compute({ collector.proxy }, viewport, function(instance, position, size)
			set(instance, "AbsolutePosition", position)
			set(instance, "AbsoluteSize", size)
		end, set)
	end)
	world.measuring = false
	collector.layoutDirty = false
	if not ok then
		error(problem, 0)
	end
	for _, change in moved do
		local record, name, value, old = table.unpack(change)
		Instances.notify(record, name, value, old, side)
	end
end

--- Lays out the ScreenGui a record is in, if something changed.
function World:ensureLayout(record)
	if self.measuring then
		return
	end
	local collector = collectorOf(record)
	if collector and collector.layoutDirty ~= false and self:inGame(collector) then
		measure(self, collector)
	end
end

local measured = {}
for name in MEASURED do
	measured[name] = function(record, world)
		world:ensureLayout(record)
		local value = record.measured and record.measured[name]
		return if value == nil then MEASURED[name] else value
	end
end
for className, class in Api.classes do
	for name, getter in measured do
		if rawget(class.own, name) then
			Instances.define("getters", className, { [name] = getter })
		end
	end
end

----------------------------------------------------------------------------------- derived properties

local fontNames

--- The Enum.Font that stands for a font face, or Unknown.
local function fontEnum(face)
	if not fontNames then
		fontNames = {}
		for _, item in Enum.Font:GetEnumItems() do
			local ok, font = pcall(Datatypes.Font.fromEnum, item)
			if ok then
				fontNames[tostring(font)] = fontNames[tostring(font)] or item
			end
		end
	end
	return fontNames[tostring(face)] or Enum.Font.Unknown
end

local function plainText(record)
	local text = read(record, "Text")
	if not read(record, "RichText") or not Layout then
		return text
	end
	local spans = Layout.parseRichText(text)
	if not spans then
		return text
	end
	local parts = {}
	for index, span in spans do
		parts[index] = span.text
	end
	return table.concat(parts)
end

for _, className in { "TextLabel", "TextButton", "TextBox" } do
	Instances.define("getters", className, {
		Font = function(record)
			return fontEnum(read(record, "FontFace"))
		end,
		ContentText = plainText,
		TextWrap = function(record)
			return read(record, "TextWrapped")
		end,
	})
	Instances.define("setters", className, {
		Font = function(record, value)
			if value == Enum.Font.Unknown then
				Context.throw("Font cannot be set to Enum.Font.Unknown")
			end
			store(record, "FontFace", Datatypes.Font.fromEnum(value))
		end,
		TextWrap = function(record, value)
			store(record, "TextWrapped", value)
		end,
	})
end
for _, className in { "TextLabel", "TextButton" } do
	Instances.define("getters", className, {
		LocalizedText = function(record)
			return read(record, "Text")
		end,
	})
end

Instances.define("getters", "ScreenGui", {
	IgnoreGuiInset = function(record)
		return read(record, "ScreenInsets") ~= Enum.ScreenInsets.CoreUISafeInsets
	end,
})
Instances.define("setters", "ScreenGui", {
	IgnoreGuiInset = function(record, value)
		store(
			record,
			"ScreenInsets",
			if value then Enum.ScreenInsets.DeviceSafeInsets else Enum.ScreenInsets.CoreUISafeInsets
		)
	end,
})

-- How long a picture takes to arrive.
local IMAGE_SECONDS = 0.1

for _, className in { "ImageLabel", "ImageButton" } do
	Instances.define("getters", className, {
		IsLoaded = function(record)
			return record.loadedImage ~= nil and record.loadedImage == read(record, "Image")
		end,
	})
	Instances.define("changed", className, {
		Image = function(record, value, _, world)
			if value == "" then
				return
			end
			world.scheduler:delay(Context.side, IMAGE_SECONDS, function()
				if
					not record.destroyed
					and read(record, "Image") == value
					and record.loadedImage ~= value
				then
					record.loadedImage = value
					Instances.notify(record, "IsLoaded", true, false)
				end
			end)
		end,
	})
end

Instances.define("getters", "GuiObject", {
	GuiState = function(record)
		if not read(record, "Interactable") then
			return Enum.GuiState.NonInteractable
		end
		return record.guiState or Enum.GuiState.Idle
	end,
})

------------------------------------------------------------------------------------------- pages

local function pagesOf(record)
	local pages = {}
	for _, child in if record.parent then record.parent.children else {} do
		if Api.isA(child.class, "GuiObject") and read(child, "Visible") then
			table.insert(pages, child)
		end
	end
	local byName = read(record, "SortOrder") == Enum.SortOrder.Name
	table.sort(pages, function(a, b)
		if byName then
			return read(a, "Name") < read(b, "Name")
		elseif read(a, "LayoutOrder") == read(b, "LayoutOrder") then
			return a.id < b.id
		end
		return read(a, "LayoutOrder") < read(b, "LayoutOrder")
	end)
	return pages
end
local function currentPage(record)
	local pages = pagesOf(record)
	if not record.page or not table.find(pages, record.page) then
		record.page = pages[1]
	end
	return record.page, pages
end
local function jump(record, page)
	local old = currentPage(record)
	if page and page ~= old then
		record.page = page
		Instances.notify(record, "CurrentPage", page.proxy, old.proxy)
		Instances.fire(record, "PageLeave", nil, old.proxy)
		Instances.fire(record, "PageEnter", nil, page.proxy)
		Instances.fire(record, "Stopped", nil, page.proxy)
	end
end
local function turn(offset)
	return function(record)
		local page, pages = currentPage(record)
		local index = (table.find(pages, page) or 1) + offset
		if read(record, "Circular") then
			index = (index - 1) % #pages + 1
		end
		jump(record, pages[index])
	end
end
Instances.define("getters", "UIPageLayout", {
	CurrentPage = function(record)
		local page = currentPage(record)
		return if page then page.proxy else nil
	end,
})
Instances.define("methods", "UIPageLayout", {
	JumpTo = function(record, _, page)
		jump(record, Instances.record(page))
	end,
	JumpToIndex = function(record, _, index)
		jump(record, pagesOf(record)[index + 1])
	end,
	Next = turn(1),
	Previous = turn(-1),
})
Instances.fires("UIPageLayout.PageEnter UIPageLayout.PageLeave UIPageLayout.Stopped")

------------------------------------------------------------------------------------------- hit testing

--- Everything visible under a point of a client's screen, topmost first. Coordinates are those of
--- AbsolutePosition: (0, 0) is below the topbar.
function World:objectsAt(side, point)
	local collectors = {}
	Context.with(side, function()
		Instances.descend(side.playerGui, function(child)
			if child.class.name == "ScreenGui" and read(child, "Enabled") then
				table.insert(collectors, child)
			end
		end)
	end)
	table.sort(collectors, function(a, b)
		local first, second = read(a, "DisplayOrder"), read(b, "DisplayOrder")
		return if first == second then a.id < b.id else first < second
	end)

	local painted = {}
	local function contains(record)
		local position, size = record.measured.AbsolutePosition, record.measured.AbsoluteSize
		return position ~= nil
			and point.X >= position.X
			and point.Y >= position.Y
			and point.X < position.X + size.X
			and point.Y < position.Y + size.Y
	end
	-- Lists objects in painting order. Hidden subtrees and clipped regions drop out.
	local function visit(parent, global, clipped)
		local children = {}
		for index, child in parent.children do
			if Instances.visibleHere(child, side) then
				if Api.isA(child.class, "GuiObject") then
					table.insert(children, { child, index })
				elseif child.class.name == "Folder" or child.class.name == "Configuration" then
					visit(child, global, clipped)
				end
			end
		end
		if not global then
			table.sort(children, function(a, b)
				local first, second = read(a[1], "ZIndex"), read(b[1], "ZIndex")
				return if first == second then a[2] < b[2] else first < second
			end)
		end
		for _, entry in children do
			local child = entry[1]
			if read(child, "Visible") and child.measured then
				local hit = contains(child)
				if hit and not clipped then
					table.insert(painted, child)
				end
				visit(child, global, clipped or not hit and read(child, "ClipsDescendants"))
			end
		end
	end
	Context.with(side, function()
		for _, collector in collectors do
			self:ensureLayout(collector)
			local global = read(collector, "ZIndexBehavior") == Enum.ZIndexBehavior.Global
			local first = #painted + 1
			visit(collector, global, false)
			if global then
				local slice = table.move(painted, first, #painted, 1, {})
				local order = {}
				for index, record in slice do
					order[record] = index
				end
				table.sort(slice, function(a, b)
					local za, zb = read(a, "ZIndex"), read(b, "ZIndex")
					return if za == zb then order[a] < order[b] else za < zb
				end)
				table.move(slice, 1, #slice, first, painted)
			end
		end
	end)
	local result = {}
	for index = #painted, 1, -1 do
		table.insert(result, painted[index])
	end
	return result
end

Instances.define("methods", "BasePlayerGui", {
	GetGuiObjectsAtPosition = function(_, world, x, y)
		local side = Context.side
		if side.kind ~= "client" then
			Context.throw("GetGuiObjectsAtPosition can only be called from the client")
		end
		local list = world:objectsAt(side, Vector2.new(x, y))
		for index, record in list do
			list[index] = record.proxy
		end
		return list
	end,
})

local function markDirty(record)
	local collector = record and collectorOf(record)
	if collector then
		collector.layoutDirty = true
	end
end

World.extend({
	setup = function(world)
		world.collectors = {}
		world.topbar = if Layout then Layout.TOPBAR else 58
	end,
	propertyChanged = function(_, record, name)
		if isGui(record) and not COSMETIC[name] and MEASURED[name] == nil then
			markDirty(record)
		end
	end,
	treeChanged = function(world, record, old)
		if isGui(record) or record.class.name == "Folder" or record.class.name == "Configuration" then
			markDirty(record.parent)
			markDirty(old)
			if Api.isA(record.class, "LayerCollector") then
				record.layoutDirty = true
				world.collectors[record] = true
			else
				Instances.descend(record, function(child)
					if Api.isA(child.class, "LayerCollector") then
						child.layoutDirty = true
						world.collectors[child] = true
					end
				end)
			end
		end
	end,
	destroyed = function(world, record)
		world.collectors[record] = nil
	end,
	step = {
		finish = function(world)
			if not Layout then
				return
			end
			local collectors = {}
			for collector in world.collectors do
				table.insert(collectors, collector)
			end
			table.sort(collectors, function(a, b)
				return a.id < b.id
			end)
			for _, collector in collectors do
				if collector.layoutDirty ~= false and world:inGame(collector) then
					measure(world, collector)
				end
			end
		end,
	},
})

return nil
