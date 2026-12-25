--!strict
--[[
	The address that alerts are posted to, and one request to it at a time.

	Whoever has the address of a Discord webhook can post there, so it is treated like a password. It never leaves this
	module: nobody gets it from a function, it is in no message and no error, and what Roblox says about a request that
	failed is only looked at, never shown. It comes from

	  1. a secret of the experience, named by Config.Discord.Secret, which scripts can use but not read
	  2. Config.Discord.Webhook, which is taken out of the configuration as soon as this module loads. An address that
	     somebody put into Config.Discord.Secret by mistake is treated the same, and Settings never takes it over.

	That keeps it from everyone who isn't allowed to run code on the server. Code there can use the same secret, and
	Discord tells the whole address to whoever asks at it, so nothing in here could keep it from that.

	Everything is posted below BASE, whatever the secret or the configuration has. So an alert can't reach any other site.
]]

local HttpService = game:GetService("HttpService")

local Server = script.Parent.Parent.Parent
local OptionRules = require(Server.Parent.Shared.OptionRules)
local Settings = require(Server.Settings)

--- What became of a request.
---   sent      Discord has it
---   missing   there is no address
---   wrong     Discord doesn't know the address, or it isn't one of a webhook
---   off       the experience may not send HTTP requests
---   refused   Discord doesn't let this server in
---   rejected  Discord didn't like the message
---   limited   too many, with the seconds to wait
---   down      no answer, or an error of Discord
export type Kind = "sent" | "missing" | "wrong" | "off" | "refused" | "rejected" | "limited" | "down"

--- Wait is how many seconds the next request has to wait, also after one that was sent.
export type Answer = { Kind: Kind, Wait: number? }

local Webhook = {}

--- With a version, since without one Discord uses an old one that counts in milliseconds.
local BASE = "https://discord.com/api/v10/webhooks/"
--- Has Discord answer once the message is saved, and say so if it wasn't.
local QUERY = "?wait=true"
local HOSTS: { [string]: boolean } = {
	["discord.com"] = true,
	["discordapp.com"] = true,
	["ptb.discord.com"] = true,
	["canary.discord.com"] = true,
}
--- What Discord is asked to wait when it doesn't say how long, and the longest that it can ask for.
local USUAL_WAIT = 5
local MAX_WAIT = 3600
local MIN_TOKEN, MAX_TOKEN = 20, 200

--- "<id>/<token>" when both look like those of a webhook.
local function join(id: any, token: any): string?
	if type(id) ~= "string" or type(token) ~= "string" then
		return nil
	elseif not string.match(id, "^%d+$") or #id > 25 then
		return nil
	elseif not string.match(token, "^[%w_%-]+$") or #token < MIN_TOKEN or #token > MAX_TOKEN then
		return nil
	end
	return `{id}/{token}`
end

--- The part of an address that tells webhooks apart, or nil when it isn't the address of one at Discord.
function Webhook.Read(address: unknown): string?
	if type(address) ~= "string" then
		return nil
	end
	local host, path = string.match(address, "^%s*https://([%w%.%-]+)/api/(%S+)%s*$")
	if not host or not HOSTS[string.lower(host)] then
		return nil
	end
	local id, token = string.match(string.gsub(path :: string, "^v%d+/", ""), "^webhooks/(%d+)/([%w_%-]+)/?$")
	return join(id, token)
end

--- What the configuration has for the address, and whether there was something that isn't one of Discord. Nobody else can
--- read it after this.
local inFile: string? = nil
local isFileWrong = false
do
	local config: any = require(Server.Parent.Config)
	local section = config.Discord
	if type(section) == "table" and section.Webhook ~= nil then
		local text = section.Webhook
		section.Webhook = nil
		inFile = Webhook.Read(text)
		isFileWrong = inFile == nil and text ~= ""
	end
	if
		type(section) == "table"
		and section.Secret ~= nil
		and not OptionRules.IsSecretName(section.Secret)
	then
		-- The settings have refused it as a name already. It may well be the address, or the end of one.
		local text = section.Secret
		section.Secret = nil
		inFile = inFile or Webhook.Read(text) or Webhook.Read(`{BASE}{text}`)
	end
end

--- Where to post, once it is known: text, or a secret that can't be read.
local address: any = nil

--- Whether the configuration has an address, where everyone who can open the place can read it.
function Webhook.IsInFile(): boolean
	return inFile ~= nil
end

--- Looks the address up again with the next request.
function Webhook.Forget()
	address = nil
end

local function toNumber(value: any): number?
	local number = tonumber(value)
	-- NaN isn't equal to itself.
	return if number and number == number and number >= 0 then math.min(number, MAX_WAIT) else nil
end

--- A header by its name in lower case.
local function getHeader(response: any, name: string): any
	for key, value in if type(response.Headers) == "table" then response.Headers else {} do
		if string.lower(tostring(key)) == name then
			return value
		end
	end
	return nil
end

--- The body of an answer when it is a table, or an empty one.
local function readBody(response: any): any
	local ok, body = pcall(HttpService.JSONDecode, HttpService, response.Body)
	return if ok and type(body) == "table" then body else {}
end

--- What an answer means.
local function judge(response: any): Answer
	local status = tonumber(response.StatusCode) or 0
	if status >= 200 and status < 300 then
		local left = toNumber(getHeader(response, "x-ratelimit-remaining"))
		local reset = toNumber(getHeader(response, "x-ratelimit-reset-after"))
		return { Kind = "sent", Wait = if left == 0 then reset else nil }
	elseif status == 429 then
		local wait = toNumber(getHeader(response, "retry-after")) or toNumber(readBody(response).retry_after)
		return { Kind = "limited", Wait = wait or USUAL_WAIT }
	elseif status == 401 or status == 404 then
		return { Kind = "wrong" }
	elseif status == 403 then
		return { Kind = "refused" }
	elseif status >= 400 and status < 500 and status ~= 408 then
		return { Kind = "rejected" }
	end
	return { Kind = "down" }
end

--- One request. The answer is nil when there was none. Yields.
local function request(options: any): any
	local ok, response = pcall(HttpService.RequestAsync, HttpService, options)
	return if ok and type(response) == "table" then response else nil
end

--- What tells a webhook apart, from what Discord says about it. Nil for anything else that answers.
local function identify(response: any): string?
	local about = readBody(response)
	return if about.type == 1 then join(about.id, about.token) else nil
end

--- Takes the address from what answered at a secret that has all of it.
local function takeWhole(response: any): Answer
	local answer = judge(response)
	local found = if answer.Kind == "sent" then identify(response) else nil
	if answer.Kind == "rejected" or (answer.Kind == "sent" and not found) then
		return { Kind = "wrong" }
	elseif found then
		-- Not the secret itself, which could lead to a site that only looks like Discord.
		address = `{BASE}{found}{QUERY}`
	end
	return answer
end

--- Finds out what a secret is: the whole address, as Discord copies it, or only what comes after BASE. Only asks what is
--- there and sends nothing. Yields.
local function resolve(secret: any): Answer
	local response = request({ Url = secret, Method = "GET" })
	if response then
		return takeWhole(response)
	end
	-- That was no address at all, or nothing answered.
	local whole = secret:AddPrefix(BASE)
	response = request({ Url = whole, Method = "GET" })
	if not response then
		return { Kind = "down" }
	end
	local answer = judge(response)
	if answer.Kind == "sent" and identify(response) then
		address = whole:AddSuffix(QUERY)
		return answer
	elseif answer.Kind == "limited" or answer.Kind == "down" or answer.Kind == "refused" then
		return answer
	end
	-- "Wrong" is for good, so it must not come from one request that got lost.
	response = request({ Url = secret, Method = "GET" })
	return if response then takeWhole(response) else { Kind = "wrong" }
end

--- The secret of the experience, or nil when there is none by that name.
local function getSecret(): any
	local ok, secret = pcall(HttpService.GetSecret, HttpService, Settings.Discord.Secret)
	return if ok then secret else nil
end

--- What is known to be wrong before anything is sent, or nil. Doesn't yield.
function Webhook.GetObstacle(): Kind?
	if not HttpService.HttpEnabled then
		return "off"
	elseif address or getSecret() or inFile then
		return nil
	end
	return if isFileWrong then "wrong" else "missing"
end

--- Makes sure that there is an address. Yields.
local function find(): Answer
	if address then
		return { Kind = "sent" }
	end
	local secret = getSecret()
	if secret then
		return resolve(secret)
	elseif inFile then
		address = `{BASE}{inFile}{QUERY}`
		return { Kind = "sent" }
	end
	return { Kind = if isFileWrong then "wrong" else "missing" }
end

--- Posts a message, which is a table for JSON. One at a time. Never raises. Yields.
function Webhook.Post(message: { [string]: any }): Answer
	if not HttpService.HttpEnabled then
		return { Kind = "off" }
	end
	local found = find()
	if found.Kind ~= "sent" then
		return found
	end
	local ok, body = pcall(HttpService.JSONEncode, HttpService, message)
	if not ok then
		return { Kind = "rejected" }
	end
	local response = request({
		Url = address,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = body,
	})
	local answer: Answer = if response then judge(response) else { Kind = "down" }
	if answer.Kind == "wrong" then
		Webhook.Forget()
	end
	return answer
end

return Webhook
