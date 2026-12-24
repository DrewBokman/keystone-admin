--!nocheck
-- TextService filtering and measuring, TextChatService, voice access lists, and localization.
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local throw = Context.throw
local read, fire = Instances.read, Instances.fire

local Layout = require("../LayoutLoader")

---------------------------------------------------------------------------------------- TextService

--- Replaces the words in world.filteredWords ("badword" by default) with hash marks.
function World:filterText(text)
	return (
		text:gsub("%w+", function(word)
			return if table.find(self.filteredWords, word:lower()) then string.rep("#", #word) else nil
		end)
	)
end

local function filtered(record, world)
	world:async("TextFilterResult")
	return world:filterText(record.text)
end
Instances.define("methods", "TextFilterResult", {
	GetNonChatStringForBroadcastAsync = filtered,
	GetNonChatStringForUserAsync = filtered,
	GetChatForUserAsync = filtered,
})

local function measure(world, text, font, size, width, richText)
	if not Layout then
		return Instances.unsupported(world, "measuring text without Layout.luau")
	end
	return Layout.measureText(text, font, size, if width and width > 0 then width else nil, richText or false)
end

Instances.define("methods", "TextService", {
	FilterStringAsync = function(_, world, text, userId)
		if not Instances.isServerView(Context.side) then
			throw("TextService:FilterStringAsync can only be called from the server")
		elseif utf8.len(text) == nil then
			throw("Text is not valid UTF-8")
		end
		world:async("TextService.FilterStringAsync")
		local isOnline = false
		for _, player in world.players do
			isOnline = isOnline or player.props.UserId == userId
		end
		if not isOnline then
			throw(
				`Players:GetPlayerByUserId({userId}) is not in this server, so their text can't be filtered`
			)
		end
		local record = Instances.create(world, "TextFilterResult")
		record.text = text
		return record.proxy
	end,
	GetTextSize = function(_, world, text, size, font, frame)
		return measure(world, text, Datatypes.Font.fromEnum(font), size, frame.X)
	end,
	GetTextBoundsAsync = function(_, world, params)
		local record = Instances.record(params)
		if not record or record.class.name ~= "GetTextBoundsParams" then
			throw("Argument 1 missing or nil")
		end
		-- Fonts load on demand in the engine, so this really does yield.
		world.scheduler:wait(0)
		return measure(
			world,
			read(record, "Text"),
			read(record, "Font"),
			read(record, "Size"),
			read(record, "Width"),
			read(record, "RichText")
		)
	end,
})

Instances.define("methods", "AudioDeviceInput", {
	GetUserIdAccessList = function(record)
		return table.clone(record.accessList or {})
	end,
	SetUserIdAccessList = function(record, _, userIds)
		record.accessList = table.clone(userIds)
	end,
})

------------------------------------------------------------------------------------- TextChatService

local function chatService(world)
	return world:serviceRecord("TextChatService")
end

local function newMessage(world, side, channel, source, text, metadata)
	world.messageCount = (world.messageCount or 0) + 1
	return Instances.build(world, "TextChatMessage", {
		MessageId = `message-{world.messageCount}`,
		Text = text,
		Metadata = metadata or "",
		PrefixText = if source then `{read(source, "Name")}:` else "",
		TextChannel = channel.proxy,
		TextSource = if source then source.proxy else nil,
		Status = Enum.TextChatMessageStatus.Success,
		Timestamp = Datatypes.newDateTime(function()
			return world.epoch + world.scheduler.now
		end).now(),
	}, nil, side)
end

local function callback(record, name, side)
	local entry = record.callbacks and record.callbacks[name]
	return if entry and (entry.side == side or entry.side.kind == "test") then entry.handler else nil
end

--- Shows a message on one client: OnIncomingMessage may restyle it, then MessageReceived fires.
local function receive(world, side, message, channel)
	for _, target in { chatService(world), channel } do
		local handler = callback(target, "OnIncomingMessage", side)
		if handler then
			world.scheduler:spawn(side, function()
				local style = world.scheduler:callback(handler, message.proxy)
				if style ~= nil then
					local properties = Instances.record(style)
					if not properties or not properties.class.members.PrefixText then
						throw("OnIncomingMessage must return TextChatMessageProperties or nil")
					end
					for _, name in { "PrefixText", "Text" } do
						local value = read(properties, name)
						if value ~= "" then
							message.props[name] = value
						end
					end
				end
			end)
		end
	end
	table.insert(side.chat, {
		text = message.props.Text,
		prefix = message.props.PrefixText,
		metadata = message.props.Metadata,
		channel = channel.props.Name,
		system = message.props.TextSource == nil,
	})
	fire(chatService(world), "MessageReceived", side, message.proxy)
	fire(channel, "MessageReceived", side, message.proxy)
end

local function sourceOf(channel, player)
	for _, child in channel.children do
		if child.class.name == "TextSource" and child.props.UserId == player.props.UserId then
			return child
		end
	end
	return nil
end

local function matchCommand(world, text)
	local first = text:match("^%S+")
	for _, child in chatService(world).proxy:GetDescendants() do
		local record = Instances.record(child)
		if record.class.name == "TextChatCommand" and read(record, "Enabled") and first then
			for _, name in { "PrimaryAlias", "SecondaryAlias" } do
				local alias = read(record, name)
				if alias ~= "" and alias:lower() == first:lower() then
					return record
				end
			end
		end
	end
	return nil
end

--- Tells the server's Player.Chatted what someone wrote, or only that they did with platform-integrated chat.
local function fireChatted(world, player, text)
	fire(player, "Chatted", function(listener)
		return listener.kind == "server"
	end, if world.options.platformChat then "" else text, nil)
end

--- What TextChannel:SendAsync does once it runs on the given client.
local function sendAsync(world, side, channel, text, metadata)
	local source = sourceOf(channel, side.player)
	if not source then
		throw(`{side.name} is not in the channel {channel.props.Name}`)
	end
	local command = matchCommand(world, text)
	local isSunk = command ~= nil and not read(command, "DeliverMessage")
	if command then
		fire(command, "Triggered", function(listener)
			return listener == side or listener.kind == "server"
		end, source.proxy, text)
	end
	local message = newMessage(world, side, channel, source, text, metadata)
	message.props.Status = Enum.TextChatMessageStatus.Sending
	if not isSunk then
		fire(chatService(world), "SendingMessage", side, message.proxy)
	end
	world:async("TextChannel.SendAsync")
	if side.dead then
		return nil
	end
	-- The classic event still fires on the server, for muted players too. The documentation doesn't say
	-- whether it does for commands that aren't delivered, so tests can choose.
	if not isSunk or not world.options.silentCommands then
		fireChatted(world, side.player, text)
	end
	if #text > 200 then
		message.props.Status = Enum.TextChatMessageStatus.MessageTooLong
		return message.proxy
	elseif not read(source, "CanSend", world.server) then
		message.props.Status = Enum.TextChatMessageStatus.InvalidTextChannelPermissions
		return message.proxy
	end
	message.props.Status = Enum.TextChatMessageStatus.Success
	if isSunk then
		return message.proxy
	end
	message.props.Text = world:filterText(text)
	local shouldDeliver = callback(channel, "ShouldDeliverCallback", world.server)
	table.insert(world.chatLog, { player = side.name, text = text, channel = channel.props.Name })
	for _, target in table.clone(world.clients) do
		local targetSource = sourceOf(channel, target.player)
		if targetSource then
			local allowed = true
			if shouldDeliver then
				world.scheduler:spawn(world.server, function()
					allowed = world.scheduler:callback(shouldDeliver, message.proxy, targetSource.proxy)
				end)
			end
			if allowed then
				local copy = newMessage(world, target, channel, source, message.props.Text, metadata)
				receive(world, target, copy, channel)
			end
		end
	end
	return message.proxy
end

Instances.define("methods", "TextChannel", {
	SendAsync = function(record, world, text, metadata)
		local side = Context.side
		if side.kind ~= "client" then
			throw("TextChannel:SendAsync can only be called from the client")
		end
		return sendAsync(world, side, record, text, metadata)
	end,
	DisplaySystemMessage = function(record, world, text, metadata)
		local side = Context.side
		if side.kind ~= "client" then
			throw("TextChannel:DisplaySystemMessage can only be called from the client")
		end
		local message = newMessage(world, side, record, nil, text, metadata)
		receive(world, side, message, record)
		return message.proxy
	end,
	AddUserAsync = function(record, world, userId)
		if not Instances.isServerView(Context.side) then
			throw("TextChannel:AddUserAsync can only be called from the server")
		end
		world:async("TextChannel.AddUserAsync")
		for _, player in world.players do
			if player.props.UserId == userId then
				return (sourceOf(record, player) or world:addTextSource(record, player)).proxy, true
			end
		end
		return nil, false
	end,
	SetDirectChatRequester = function(record, _, player)
		Instances.set(record, "DirectChatRequester", player)
	end,
})
Instances.define("methods", "TextChatService", {
	DisplayBubble = function(_, world, partOrCharacter, text)
		local side = Context.side
		if side.kind ~= "client" then
			throw("TextChatService:DisplayBubble can only be called from the client")
		end
		table.insert(side.bubbles, { target = partOrCharacter, text = text })
		fire(chatService(world), "BubbleDisplayed", side, partOrCharacter, nil)
	end,
	CanUserChatAsync = function(_, world)
		world:async("TextChatService.CanUserChatAsync")
		return true
	end,
	CanUsersChatAsync = function(_, world)
		world:async("TextChatService.CanUsersChatAsync")
		return true
	end,
	CanUsersDirectChatAsync = function(_, world, _, userIds)
		world:async("TextChatService.CanUsersDirectChatAsync")
		return userIds
	end,
})
Instances.fires([[
	TextChatService.MessageReceived TextChatService.SendingMessage TextChatService.BubbleDisplayed
	TextChannel.MessageReceived TextChatCommand.Triggered
]])

function World:addTextSource(channel, player)
	return Instances.build(self, "TextSource", {
		Name = player.props.Name,
		UserId = player.props.UserId,
		CanSend = true,
	}, channel)
end

--- Has a player type a message into the chat. The chat before TextChatService knows no channels or commands.
function World:chat(player, text, channelName)
	local side = assert(self:clientOf(Instances.record(player)), "chat: the player is not in the game")
	if read(chatService(self), "ChatVersion") == Enum.ChatVersion.LegacyChatService then
		fireChatted(self, side.player, text)
		self:flush()
		return nil
	end
	local folder = Instances.childNamed(chatService(self), "TextChannels")
	local channel =
		assert(folder and Instances.childNamed(folder, channelName or "RBXGeneral"), "no such channel")
	local message = self:awaitAs(side, function()
		return sendAsync(self, side, channel, text)
	end)
	self:flush()
	return message
end

--------------------------------------------------------------------------------------- localization

Instances.define("getters", "LocalizationService", {
	RobloxLocaleId = function()
		return "en-us"
	end,
	SystemLocaleId = function()
		return "en-us"
	end,
})
Instances.define("methods", "LocalizationService", {
	GetCountryRegionForPlayerAsync = function(_, world)
		world:async("LocalizationService.GetCountryRegionForPlayerAsync")
		return "US"
	end,
})

World.extend({
	setup = function(world)
		world.filteredWords = world.options.filteredWords or { "badword" }
		-- Delivered chat messages, unfiltered: { player, text, channel }.
		world.chatLog = {}
		local service = chatService(world)
		service.props.ChatVersion = world.options.chatVersion or Enum.ChatVersion.TextChatService
		for _, className in
			{
				"ChatWindowConfiguration",
				"ChatInputBarConfiguration",
				"BubbleChatConfiguration",
				"ChannelTabsConfiguration",
			}
		do
			Instances.build(world, className, {}, service)
		end
		Instances.childOfClass(service, "ChatInputBarConfiguration").props.IsFocused = false
		if service.props.ChatVersion == Enum.ChatVersion.TextChatService then
			local channels = Instances.build(world, "Folder", { Name = "TextChannels" }, service)
			Instances.build(world, "TextChannel", { Name = "RBXGeneral", AddPlayersOnJoin = true }, channels)
			Instances.build(world, "TextChannel", { Name = "RBXSystem", AddPlayersOnJoin = true }, channels)
			Instances.build(world, "Folder", { Name = "TextChatCommands" }, service)
			Instances.childOfClass(service, "ChatInputBarConfiguration").props.TargetTextChannel =
				Instances.childNamed(channels, "RBXGeneral").proxy
		end
	end,
	treeChanged = function(world, record, old)
		if record.class.name ~= "Player" then
			return
		end
		local folder = Instances.childNamed(chatService(world), "TextChannels")
		for _, channel in if folder then table.clone(folder.children) else {} do
			if
				record.parent
				and channel.class.name == "TextChannel"
				and read(channel, "AddPlayersOnJoin")
			then
				world:addTextSource(channel, record)
			elseif old then
				local source = sourceOf(channel, record)
				if source then
					Instances.destroy(source)
				end
			end
		end
	end,
})

return nil
