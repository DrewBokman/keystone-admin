--!strict
--- A small live card about a player. Params: UserId. The numbers come from the query "inspect" in
--- Server/Commands/Watch.luau, which knows whom this is about.

local Players = game:GetService("Players")

local Client = script.Parent.Parent
local Card = require(script.Parent.Overlay.Card)
local Describe = require(Client.Parent.Shared.Describe)
local Label = require(Client.Components.Label)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

--- Seconds between questions. Each costs half a command of what a player may send.
local INTERVAL = 0.5
local MISSING = "-"

--- Rows from top to bottom, and what they show of an answer.
local ROWS: { { Label: string, Read: (data: any, body: any) -> any } } = {
	{
		Label = "Speed",
		Read = function(_, body)
			return body and `{Describe.Number(math.round(body.Speed * 10) / 10)} studs/s`
		end,
	},
	{
		Label = "Over ground",
		Read = function(_, body)
			if not body then
				return nil
			end
			return if body.Height
				then `{Describe.Number(math.round(body.Height * 10) / 10)} studs`
				else "Nothing below"
		end,
	},
	{
		Label = "Health",
		Read = function(_, body)
			if not body then
				return "No living character"
			elseif body.MaxHealth == math.huge then
				return "Unlimited"
			end
			return `{Describe.Number(math.ceil(body.Health))} of {Describe.Number(math.ceil(body.MaxHealth))}`
		end,
	},
	{
		Label = "State",
		Read = function(_, body)
			-- "FallingDown" is shown as "Falling down".
			local spaced = if body then string.gsub(body.State, "(%l)(%u)", "%1 %2") else nil
			return spaced and string.sub(spaced, 1, 1) .. string.lower(string.sub(spaced, 2))
		end,
	},
	{
		Label = "Walk speed",
		Read = function(_, body)
			return body and Describe.Number(body.WalkSpeed)
		end,
	},
	{
		Label = "Jump",
		Read = function(_, body)
			if not body then
				return nil
			end
			return if body.JumpPower
				then `{Describe.Number(body.JumpPower)} power`
				else `{Describe.Number(body.JumpHeight)} studs`
		end,
	},
	{
		Label = "Tool",
		Read = function(_, body)
			return body and (body.Tool or "None")
		end,
	},
	{
		Label = "Ping",
		Read = function(data)
			return `{data.Ping} ms`
		end,
	},
	{
		Label = "Effects",
		Read = function(data)
			return if #data.Effects > 0 then table.concat(data.Effects, ", ") else "None"
		end,
	},
	{
		Label = "Warnings",
		Read = function(data)
			return data.Warnings and tostring(data.Warnings)
		end,
	},
}

--- Share of the width that labels get.
local LABEL_SHARE = 0.4

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local player = Players:GetPlayerByUserId(params.UserId)
	local card = Card(scope, {
		Name = "KeystoneInspect",
		Title = if player then player.DisplayName else "",
		Detail = if player then `@{player.Name}` else "",
		UserId = params.UserId,
		Side = "Right",
		Command = "uninspect",
	})

	local texts: { State.State<string> } = {}
	for index, row in ROWS do
		local text = State.value(MISSING)
		texts[index] = text
		New(scope, "Frame", {
			Name = row.Label,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = index + 1,
			Parent = card.Content,
		}, {
			Label(scope, {
				Text = row.Label,
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Size = UDim2.fromScale(LABEL_SHARE, 0) },
			}) :: Instance,
			Label(scope, {
				Text = text,
				Size = "Small",
				Wrapped = true,
				Props = {
					Name = "Value",
					Position = UDim2.fromScale(LABEL_SHARE, 0),
					Size = UDim2.fromScale(1 - LABEL_SHARE, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
				},
			}),
		})
	end
	task.spawn(function()
		-- Not cancelled from outside, since it would be waiting for the server most of the time.
		while not scope:IsDestroyed() do
			local ok, data = Net.Query("inspect")
			if ok and data.UserId == params.UserId and not scope:IsDestroyed() then
				State.batch(function()
					for index, row in ROWS do
						texts[index]:set(row.Read(data, data.Body) or MISSING)
					end
				end)
			end
			task.wait(INTERVAL)
		end
	end)

	return function()
		scope:Destroy()
	end
end
