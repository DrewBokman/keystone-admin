--!strict
--[[
	Posts what happens in the game to a channel in Discord, for owners who set that up. docs/DISCORD.md is about using it.

		Alerts.Post("Kick", { People = { bob }, By = ann, Reason = "spamming" })

	Post can be called from anywhere at any time. It does nothing while alerts are off, never yields and never raises, so
	nothing has to wait for Discord or fails with it. Kinds has what can be posted, and Sources posts what isn't done by a
	command. Reasons that people typed have to be filtered before they come here.

	Webhook is the only module that knows the address.
]]

local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Kinds = require(script.Kinds)
local Message = require(script.Message)
local Outbox = require(script.Outbox)
local Settings = require(Server.Settings)
local SettingsTypes = require(Server.Parent.Shared.SettingsTypes)
local StandIn = require(Server.StandIn)
local Webhook = require(script.Webhook)

export type Person = Message.Person

export type Data = {
	--- Whom it is about: a list of Person, which players fit as well.
	People: { any }?,
	--- Who did it. Nobody for what the anti-cheat does. For a scheduled event that is who made it, and the alert says so.
	By: Person?,
	Reason: string?,
	--- What else there is to know, in a few words each.
	Fields: { Message.Field }?,
}

local Alerts = {}

--- Seconds between two tests in a server.
local TEST_SECONDS = 5
--- People that are kept of one alert. More only count.
local MAX_PEOPLE = 100

local isTesting = false
local testedAt = -math.huge

--- Whether alerts of a kind are posted.
function Alerts.IsOn(kind: string): boolean
	local entry = Kinds[kind]
	return entry ~= nil and Settings.Discord.Enabled and (Settings.Discord :: any)[entry.Setting] == true
end

--- A copy that has what a message needs, whatever a caller got wrong, since one bad alert would take others with it.
local function toPerson(person: Person): Person
	return {
		UserId = tonumber(person.UserId) or 0,
		Name = tostring(person.Name or "Unknown"),
		DisplayName = if person.DisplayName then tostring(person.DisplayName) else nil,
	}
end

--- Posts something. With isCertain also when the setting says no, for the change that turned it off. Nothing is posted
--- from Studio, except by the test.
function Alerts.Post(kind: string, data: Data, isCertain: boolean?)
	if RunService:IsStudio() or not Kinds[kind] or not (isCertain or Alerts.IsOn(kind)) then
		return
	end
	-- Players can be gone by the time that it is sent.
	local people: { Person } = {}
	local fields: { Message.Field } = {}
	for _, field in data.Fields or {} do
		table.insert(fields, { Name = tostring(field.Name), Value = tostring(field.Value) })
	end
	if data.By and StandIn.Is(data.By :: any) then
		-- Otherwise it would look as if they had been here.
		table.insert(fields, { Name = "Through", Value = "A scheduled event" })
	end
	for index, person in data.People or {} do
		if index > MAX_PEOPLE then
			break
		end
		people[index] = toPerson(person)
	end
	Outbox.Add({
		Kind = kind,
		At = os.time(),
		People = people,
		By = if data.By then toPerson(data.By) else nil,
		Reason = if data.Reason then tostring(data.Reason) else nil,
		Fields = fields,
		HasLinks = Settings.Discord.Links,
	})
end

--- What the settings page says for each state.
local STATES: { [string]: { Tone: SettingsTypes.Tone, Title: string, Text: string } } = {
	untried = {
		Tone = "neutral",
		Title = "Not tried yet",
		Text = "There is an address. Send a test to see whether it works.",
	},
	sent = { Tone = "good", Title = "It works", Text = "Discord took the last message of this server." },
	missing = { Tone = "neutral", Title = "Not set up yet", Text = "Keystone needs to know where to post:" },
	wrong = {
		Tone = "bad",
		Title = "Wrong address",
		Text = "Discord doesn't know this webhook. It may have been deleted there. Copy its address again, put it in "
			.. "place of the old one, and send a test.",
	},
	off = {
		Tone = "bad",
		Title = "HTTP requests are off",
		Text = "In Studio, open File, Experience Settings, Security, and turn on Allow HTTP Requests. Servers that are "
			.. "running already need a restart.",
	},
	refused = {
		Tone = "bad",
		Title = "Discord doesn't let this server in",
		Text = "That can happen when it gets too much from Roblox. It is tried again by itself, and other servers may "
			.. "still get through.",
	},
	rejected = {
		Tone = "bad",
		Title = "Discord didn't take the last message",
		Text = "The webhook has to be one of an ordinary text channel. The next message is sent as usual.",
	},
	limited = {
		Tone = "warning",
		Title = "Discord wants a pause",
		Text = "There were too many messages. The rest is sent together after that.",
	},
	down = {
		Tone = "warning",
		Title = "No answer from Discord",
		Text = "It is tried again by itself. If this stays, look at the domain of the secret. It has to be discord.com.",
	},
}

local IN_FILE = "The address is in Config.luau, where everyone who can open the place reads it, and so does whoever gets a "
	.. "copy. Anyone who has it can post in your channel. A secret is safer."

--- What the page shows about the webhook as this server knows it. Never the address or a part of it.
function Alerts.GetStatus(): SettingsTypes.Discord
	local state: string = Outbox.GetState()
	-- What is missing can be told without asking Discord, and may be there since the last time.
	local obstacle = Webhook.GetObstacle()
	if obstacle then
		state = obstacle
	elseif state == "missing" or state == "off" then
		state = "untried"
	end
	local text = STATES[state]
	local shown = text.Text
	local wait = math.ceil(Outbox.GetWait())
	if state == "limited" then
		shown = if wait > 0
			then `There were too many messages. It goes on in {wait} {if wait == 1
				then "second"
				else "seconds"}.`
			else "There were too many messages. It goes on by itself."
	end
	return {
		State = state,
		Tone = text.Tone,
		Title = text.Title,
		Text = shown,
		Steps = if state == "missing"
			then {
				"In Discord, open the settings of a private text channel, then Integrations, Webhooks, New Webhook, "
					.. "and press Copy Webhook URL.",
				"On create.roblox.com, open your game, then Secrets, Create Secret. The name is "
					.. `{Settings.Discord.Secret}, the domain is discord.com, and the secret is what you copied.`,
				"In Studio, turn on Allow HTTP Requests under File, Experience Settings, Security. Servers that start "
					.. "after that can use it.",
			}
			else nil,
		Note = if Webhook.IsInFile() then IN_FILE else nil,
		IsStudio = RunService:IsStudio(),
	}
end

--- Posts a test and returns what came of it. Works while alerts are off too, so that it can be tried first. Yields.
function Alerts.Test(by: Person): SettingsTypes.Discord
	local left = testedAt + TEST_SECONDS - os.clock()
	if isTesting or left > 0 then
		local status = Alerts.GetStatus()
		status.Answer = "There was a test just now. Wait a few seconds."
		return status
	end
	isTesting = true
	local tester = toPerson(by)
	local ok, answer = pcall(Outbox.SendNow, function(place)
		return Message.Test(tester, place)
	end)
	isTesting, testedAt = false, os.clock()
	local status = Alerts.GetStatus()
	if not ok or answer.Kind ~= "sent" then
		status.Answer = "The test didn't get there."
	elseif Settings.Discord.Enabled then
		status.Answer = "Sent. Have a look at your channel."
	else
		status.Answer = "Sent. If it is in your channel, turn on Post to Discord."
	end
	return status
end

--- Why alerts don't arrive, for ;doctor and next to the switch, or nil when nothing is known to be wrong.
function Alerts.GetProblem(): string?
	local status = Alerts.GetStatus()
	return if status.Tone == "bad" or status.State == "missing" then status.Title else nil
end

--- Whether there is or was anything to post to, so that messages about somebody can be there.
function Alerts.IsUsed(): boolean
	return Settings.Discord.Enabled or Webhook.GetObstacle() ~= "missing"
end

--- Starts sending what is left when the server closes.
function Alerts.Start()
	Outbox.Start()
	if Webhook.IsInFile() then
		warn(
			"[Keystone] Config.Discord: put the address of the webhook into a secret instead. docs/DISCORD.md says how. "
				.. "Everyone who can open the place can read it here."
		)
	end
	Settings.Follow({ "Discord.Enabled" }, function()
		if Settings.Discord.Enabled then
			Outbox.Reopen()
		else
			Outbox.Drop()
		end
	end)
end

return Alerts
