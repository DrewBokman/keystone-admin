-- Reporting a player, and what staff see of it.
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)

--- The first visible button of a layer that says something.
local function button(client, layer, text)
	for _, object in client:gui()[layer]:GetDescendants() do
		if object:IsA("TextButton") and client:isVisible(object) then
			for _, label in object:GetDescendants() do
				if label:IsA("TextLabel") and label.Text == text then
					return object
				end
			end
		end
	end
	return error(`There is no button that says "{text}"`)
end

local function person(client, name)
	for _, row in client:gui().KeystoneReport:GetDescendants() do
		if row.Name == "Row" and client:isVisible(row) then
			if row:FindFirstChild("DisplayName", true).Text == name then
				return row
			end
		end
	end
	return error(`{name} isn't listed`)
end

--- The form, from the button in the top bar to the answer, for a player without a role.
local function form(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, _, players = session(harness)
			local client = world:bootClient(players.alanturing)
			world:run(1)
			capture(client, "button")
			client:click(client:gui().KeystoneReportButton:FindFirstChildWhichIsA("TextButton", true))
			world:run(1)
			capture(client, "who")
			client:click(person(client, "Grace"))
			world:run(1)
			capture(client, "what")
			client:click(button(client, "KeystoneReport", "Cheating"))
			world:run(0.6)
			capture(client, "ready")
			client:click(button(client, "KeystoneReport", "Send report"))
			world:run(1.4)
			capture(client, "done")
		end,
	}
end

--- Reports from several players, about two others.
local function fill(world, players)
	world:chat(
		players.Ada_Lovelace,
		";report @xX_LongestNameXx_20 flying over the whole map and through walls"
	)
	world:run(1)
	world:chat(players.alanturing, ";report @xX_LongestNameXx_20 Cheating")
	world:run(1)
	world:chat(players.GraceHopper, ";report @xX_LongestNameXx_20 he is so fast nobody can catch him")
	world:run(1)
	world:chat(players.xX_LongestNameXx_20, ";report @alanturing Spam")
	world:run(6)
end

local function page(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = session(harness)
			world:run(3)
			fill(world, players)
			capture(client, "notice")
			local keystone = world.game.ReplicatedStorage.Keystone.Client.Stores
			client:run(function()
				client
					:require(world.game.ReplicatedStorage.Keystone.Features.Reports.Client.Stores.Reports)
					.Open(nil)
			end)
			world:run(2)
			capture(client, "list")
			client:run(function()
				local store = client:require(
					world.game.ReplicatedStorage.Keystone.Features.Reports.Client.Stores.Reports
				)
				local oldest = math.huge
				for _, report in store.List.Data:get().Reports do
					oldest = math.min(oldest, report.Id)
				end
				store.Shown:set(oldest)
			end)
			world:run(1.5)
			capture(client, "report")
			local column
			for _, object in client:gui().KeystonePanel:GetDescendants() do
				if
					object.Name == "Scroller"
					and object:IsA("ScrollingFrame")
					and client:isVisible(object)
				then
					column = object
				end
			end
			column.CanvasPosition = Vector2.new(0, 420)
			world:run(0.5)
			capture(client, "report-more")
		end,
	}
end

return {
	form("report", DESKTOP),
	form("phone-report", PORTRAIT, "touch"),
	form("sideways-report", LANDSCAPE, "touch"),
	page("reports", DESKTOP),
	page("phone-reports", PORTRAIT, "touch"),
	page("sideways-reports", LANDSCAPE, "touch"),
}
