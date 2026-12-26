--!strict
--- The pages of the panel, and who gets to see them.

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local Icon = require(Client.Components.Icon)
local Types = require(Client.Parent.Shared.Types)

export type Page = {
	Id: string,
	Label: string,
	Icon: Icon.Name,
	--- What is there, for the page that lists the others.
	About: string,
}

local Pages = {}

--- In the order they are shown.
Pages.All = {
	{
		Id = "players",
		Label = "Players",
		Icon = "People",
		About = "Who is here, and what you can do with them",
	},
	{
		Id = "anticheat",
		Label = "Anti-cheat",
		Icon = "Shield",
		About = "Who stands out, and what is checked",
	},
	{
		Id = "reports",
		Label = "Reports",
		Icon = "Flag",
		About = "Who players told you about",
	},
	{ Id = "commands", Label = "Commands", Icon = "Prompt", About = "What each command does" },
	{ Id = "code", Label = "Code", Icon = "Code", About = "Write code and run it" },
	{
		Id = "automation",
		Label = "Automation",
		Icon = "Bolt",
		About = "Shortcuts, your own commands and scheduled events",
	},
	{ Id = "bans", Label = "Bans", Icon = "Ban", About = "Who is banned, and for how long" },
	{ Id = "logs", Label = "Logs", Icon = "List", About = "What was run and said, and who came and went" },
	{ Id = "staff", Label = "Staff", Icon = "Chart", About = "What staff did, and how fast" },
	{ Id = "roles", Label = "Roles", Icon = "Key", About = "Who has which role" },
	{ Id = "settings", Label = "Settings", Icon = "Gear", About = "How Keystone looks for you" },
} :: { Page }

--- Lists the pages that have no tab of their own.
Pages.More = { Id = "more", Label = "More", Icon = "More", About = "" } :: Page

--- Which pages get one of those first. The most used ones, and what may be urgent.
local TABS_FIRST = {
	"players",
	"anticheat",
	"reports",
	"commands",
	"bans",
	"logs",
	"code",
	"automation",
	"staff",
	"roles",
	"settings",
}

--- The query that a page can't be without, when its name isn't that of the page.
local FROM_QUERY = {
	anticheat = "acoverview",
	reports = "reports",
	code = "code",
	bans = "bans",
	logs = "logs",
	staff = "staffstats",
	roles = "roles",
}

--- Whether a player with this catalog has any use for a page.
function Pages.IsAllowed(id: string, catalog: Types.Catalog): boolean
	if FROM_QUERY[id] then
		return catalog.Queries[FROM_QUERY[id]] == true
	elseif id == "automation" then
		return catalog.Queries.shortcuts == true
			or catalog.Queries.customcommands == true
			or catalog.Queries.events == true
	elseif id == "players" then
		return Actions.CanActOnAnyone(catalog.Commands)
	end
	return true
end

--- Pages that a player with this catalog has any use for.
function Pages.Allowed(catalog: Types.Catalog): { Page }
	local pages = {}
	for _, page in Pages.All do
		if Pages.IsAllowed(page.Id, catalog) then
			if page.Id == "settings" and catalog.CanConfigure then
				page = table.clone(page)
				page.About = "How Keystone looks for you, and how it works for everyone"
			end
			table.insert(pages, page)
		end
	end
	return pages
end

--- Splits pages into those with a tab, and those on the page behind the last tab. The second is empty when all of them
--- fit. The number of tabs that fit is Tabs of the panel's context.
function Pages.ToTabs(pages: { Page }, fits: number): ({ Page }, { Page })
	if #pages <= fits then
		return pages, {}
	end
	local tabs, rest = {}, {}
	local first: { [string]: boolean } = {}
	local count = 0
	for _, id in TABS_FIRST do
		for _, page in pages do
			if page.Id == id and count < fits - 1 then
				first[id] = true
				count += 1
			end
		end
	end
	for _, page in pages do
		table.insert(if first[page.Id] then tabs else rest, page)
	end
	table.insert(tabs, Pages.More)
	return tabs, rest
end

function Pages.Find(id: string): Page?
	if id == Pages.More.Id then
		return Pages.More
	end
	for _, page in Pages.All do
		if page.Id == id then
			return page
		end
	end
	return nil
end

--- 1 when the second page comes after the first, otherwise -1.
function Pages.Direction(from: string, to: string): number
	for _, page in Pages.All do
		if page.Id == from then
			return 1
		elseif page.Id == to then
			return -1
		end
	end
	return 1
end

return Pages
