--!strict
--- The settings of one group, under their headings. What a group has besides settings is added by Extras.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Context = require(script.Parent.Parent.Context)
local Discord = require(script.Parent.Discord)
local GameSettings = require(Client.Stores.GameSettings)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local Row = require(script.Parent.Row)
local Scope = require(Client.Core.Scope)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local State = require(Client.Core.State)
local Values = require(Client.Stores.GameSettings.Values)
local Warps = require(script.Parent.Warps)

type Scope = Scope.Scope

local Group = {}

local COPIES = "A copy of this place in another experience takes Config.luau along, but nothing that was saved here. "
	.. "What you only turned off in the game is on there. Export has it as text."
--- Where in the column a setting is put that a search led to, from its top.
local SHOW_AT = 1 / 3

--- The width of a section as a state, for rows to go by.
function Group.Width(scope: Scope, section: GuiObject): State.State<number>
	local width = State.value(Blocks.MAX_WIDTH)
	local function measure()
		local across = Measure.size(section).X - Context.SIDE * 2
		if across > 0 then
			width:set(across)
		end
	end
	scope:Connect(section:GetPropertyChangedSignal("AbsoluteSize"), measure)
	measure()
	return width
end

--- Scrolls a column to the setting that a search led to. Rows are named after their paths.
function Group.FollowShown(scope: Scope, column: ScrollingFrame)
	local scrolling = scope:Child()
	scope:Add(GameSettings.Shown:observe(function(shown)
		scrolling:Clear()
		if not shown then
			return
		end
		-- Its texts have to find their height first.
		scrolling:Delay(0.06, function()
			local row = column:FindFirstChild(shown.Path, true) :: GuiObject?
			if not row then
				return
			end
			local scale = Measure.scale(column)
			local at = (row.AbsolutePosition.Y - column.AbsolutePosition.Y) / scale + column.CanvasPosition.Y
			local target = at - Measure.size(column).Y * SHOW_AT
			local last = math.max(0, column.AbsoluteCanvasSize.Y / scale - Measure.size(column).Y)
			local spring = Motion.spring(scrolling, column.CanvasPosition.Y, Motion.Glide)
			scrolling:Add(spring.Value:onChange(function(y)
				column.CanvasPosition = Vector2.new(0, y)
			end))
			spring:To(math.clamp(target, 0, last))
		end)
	end))
	-- Whoever scrolls themselves decides.
	scope:Connect(column.InputBegan, function()
		scrolling:Clear()
	end)
end

function Group.Build(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	id: string,
	back: () -> ()
)
	local outline = view:get().Outline
	local group: SettingsTypes.Group? = nil
	for _, other in outline.Groups do
		if other.Id == id then
			group = other
		end
	end
	if not group then
		return
	end
	local column = Blocks.Page(scope, context, parent, group.Label, { Back = back })
	Blocks.Notes(scope, column, 1)
	local about = Blocks.Section(scope, column, 2)
	about.Name = "About"
	Blocks.Prose(scope, about, 1, group.Explain)

	if id == "discord" then
		Discord(scope, column, 3)
	end

	local section: Frame? = nil
	local width: State.State<number>
	local heading: string? = nil
	local order = 3
	local place = 0
	for _, option in outline.Options do
		if option.Group ~= id then
			continue
		end
		local current = section
		if not current or option.Section ~= heading then
			order += 1
			heading = option.Section
			place = 0
			current = Blocks.Section(scope, column, order, heading)
			section = current
			width = Group.Width(scope, current :: Frame)
		else
			place += 1
			Blocks.Divider(scope, current, place)
		end
		place += 1
		if option.Intro then
			Blocks.Prose(scope, current :: Frame, place, option.Intro).Name = "Intro"
			place += 1
		end
		Row(
			scope,
			{ View = view, Path = option.Path, Width = width, Order = place, Parent = current :: Frame }
		)
	end

	if id == "places" then
		Warps(scope, column, order + 1)
	elseif id == "file" then
		local note = Blocks.Section(scope, column, order + 1)
		Blocks.Note(scope, note, 1, "Info", COPIES)
	end
	Blocks.End(scope, column)
	Group.FollowShown(scope, column)
end

return Group
