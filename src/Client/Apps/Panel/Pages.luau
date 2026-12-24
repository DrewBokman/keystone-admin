--!strict
--- The pages of the panel, and who gets to see them.

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local Icon = require(Client.Components.Icon)
local Types = require(Client.Parent.Shared.Types)

export type Page = { Id: string, Label: string, Icon: Icon.Name }

local Pages = {}

--- In the order they are shown.
Pages.All = {
	{ Id = "players", Label = "Players", Icon = "People" },
	{ Id = "commands", Label = "Commands", Icon = "Prompt" },
	{ Id = "code", Label = "Code", Icon = "Code" },
	{ Id = "bans", Label = "Bans", Icon = "Ban" },
	{ Id = "logs", Label = "Logs", Icon = "List" },
	{ Id = "roles", Label = "Roles", Icon = "Key" },
	{ Id = "settings", Label = "Settings", Icon = "Gear" },
} :: { Page }

--- Pages that show the answer to a query of the same name.
local FROM_QUERY = { code = true, bans = true, logs = true, roles = true }

--- Whether a player with this catalog has any use for a page.
function Pages.IsAllowed(id: string, catalog: Types.Catalog): boolean
	if FROM_QUERY[id] then
		return catalog.Queries[id] == true
	elseif id == "players" then
		return Actions.CanActOnAnyone(catalog.Commands)
	end
	return true
end

function Pages.Find(id: string): Page?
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
