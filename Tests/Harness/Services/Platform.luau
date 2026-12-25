--!nocheck
-- Purchases, teleports, core GUI settings, assets, policies, collision groups and logs.
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local Serializer = require("../Serializer")
local Servers = require("./Servers")
local World = require("../World")

local Enum = Datatypes.Enum
local throw = Context.throw
local read, fire = Instances.read, Instances.fire

local function clientSide(what)
	local side = Context.side
	if side.kind ~= "client" then
		throw(`{what} can only be called from the client`)
	end
	return side
end

-------------------------------------------------------------------------------- MarketplaceService

local function ownsPass(_, world, userId, passId)
	world:async("MarketplaceService.UserOwnsGamePassAsync")
	local user = world.users[userId]
	return user ~= nil and table.find(user.gamepasses, passId) ~= nil
end
local function productInfo(_, world, id)
	world:async("MarketplaceService.GetProductInfoAsync")
	local info = world.products[id]
	if not info then
		throw("MarketplaceService:GetProductInfoAsync() failed because HTTP 400 (Bad Request)")
	end
	return Serializer.store(info)
end
local function prompt(kind)
	return function(_, world, player, id)
		if player == nil then
			throw("Argument 1 missing or nil")
		end
		table.insert(world.prompts, { kind = kind, player = Instances.record(player).props.Name, id = id })
	end
end
Instances.define("methods", "MarketplaceService", {
	UserOwnsGamePassAsync = ownsPass,
	GetProductInfo = productInfo,
	GetProductInfoAsync = productInfo,
	PlayerOwnsAsset = function(_, world)
		world:async("MarketplaceService.PlayerOwnsAssetAsync")
		return false
	end,
	PlayerOwnsAssetAsync = function(_, world)
		world:async("MarketplaceService.PlayerOwnsAssetAsync")
		return false
	end,
	PromptGamePassPurchase = prompt("GamePass"),
	PromptProductPurchase = prompt("Product"),
	PromptPurchase = prompt("Asset"),
})

----------------------------------------------------------------------------------- TeleportService

local function teleport(world, placeId, players, options, method)
	if not Instances.isServerView(Context.side) then
		throw(`{method} can only be called from the server`)
	elseif type(placeId) ~= "number" or placeId <= 0 then
		throw(`{method}: invalid place id`)
	elseif #players == 0 or #players > 50 then
		throw(`{method}: expected 1 to 50 players`)
	end
	local names = {}
	for index, player in players do
		local record = Instances.record(player)
		if not record or record.class.name ~= "Player" or not record.parent then
			throw(`{method}: players must be in the game`)
		end
		names[index] = record.props.Name
	end
	world:async(`TeleportService.{method}`)
	local record = if options then Instances.record(options) else nil
	local entry = {
		placeId = placeId,
		players = names,
		instanceId = if record then read(record, "ServerInstanceId") else "",
		accessCode = if record then read(record, "ReservedServerAccessCode") else "",
		vipServerId = if record then read(record, "VipServerId") else "",
		reserve = if record then read(record, "ShouldReserveServer") else false,
		data = if record then record.teleportData else nil,
	}
	local result = if world.options.isStudio or world.failTeleports then Enum.TeleportResult.Failure else nil
	if Datatypes.typeof(world.failTeleports) == "EnumItem" then
		result = world.failTeleports
	elseif not result and entry.instanceId ~= "" and #world.experience.worlds > 1 then
		-- The others are known here, so that a server which closed or is full can say so.
		local target = Servers.findServer(world, entry.instanceId)
		local props = target and target.gameRecord.props
		if not target or props.PlaceId ~= placeId then
			result = Enum.TeleportResult.GameEnded
		elseif props.PrivateServerId ~= "" then
			result = Enum.TeleportResult.Unauthorized
		elseif #target.players >= read(target:serviceRecord("Players"), "MaxPlayers") then
			result = Enum.TeleportResult.GameFull
		end
	end
	entry.result = result
	table.insert(world.teleports, entry)
	for _, player in table.clone(players) do
		local target = Instances.record(player)
		if result then
			-- Studio cannot teleport, and servers can be full or gone. It fails after the call returned.
			fire(
				world:serviceRecord("TeleportService"),
				"TeleportInitFailed",
				nil,
				player,
				result,
				"Teleport failed",
				placeId,
				options
			)
		else
			fire(target, "OnTeleport", nil, Enum.TeleportState.InProgress, placeId, "")
			world.scheduler:delay(world.server, 1, function()
				world:removePlayer(player)
			end)
		end
	end
	return entry
end

Instances.define("methods", "TeleportService", {
	TeleportAsync = function(_, world, placeId, players, options)
		local entry = teleport(world, placeId, players, options, "TeleportAsync")
		local result = Instances.create(world, "TeleportAsyncResult")
		result.props.ReservedServerAccessCode = entry.accessCode
		result.props.PrivateServerId = if entry.reserve then world:guid() else ""
		return result.proxy
	end,
	Teleport = function(_, world, placeId, player)
		teleport(world, placeId, { player }, nil, "Teleport")
	end,
	TeleportPartyAsync = function(_, world, placeId, players)
		teleport(world, placeId, players, nil, "TeleportPartyAsync")
	end,
	TeleportToPlaceInstance = function(_, world, placeId, instanceId, player)
		teleport(world, placeId, { player }, nil, "TeleportToPlaceInstance").instanceId = instanceId
	end,
	TeleportToPrivateServer = function(_, world, placeId, code, players)
		teleport(world, placeId, players, nil, "TeleportToPrivateServer").accessCode = code
	end,
	ReserveServer = function(_, world)
		world:async("TeleportService.ReserveServerAsync")
		return world:guid(), world:guid()
	end,
	ReserveServerAsync = function(_, world)
		world:async("TeleportService.ReserveServerAsync")
		return world:guid(), world:guid()
	end,
	--- Whether they are in this server, a problem, and where they are. Raises for whom Roblox can't find.
	GetPlayerPlaceInstanceAsync = function(_, world, userId)
		world:async("TeleportService.GetPlayerPlaceInstanceAsync")
		local found = Servers.findUser(world, userId)
		if world.options.isStudio or not found then
			throw("Unable to find the place of this player")
		end
		local props = found.gameRecord.props
		return found == world, "", props.PlaceId, props.JobId
	end,
	GetLocalPlayerTeleportData = function()
		return (clientSide("GetLocalPlayerTeleportData").player.joinData or {}).TeleportData
	end,
	SetTeleportGui = function() end,
	GetArrivingTeleportGui = function()
		return nil
	end,
})
Instances.define("methods", "TeleportOptions", {
	SetTeleportData = function(record, _, data)
		record.teleportData = Serializer.store(data, "teleport data")
	end,
	GetTeleportData = function(record)
		return record.teleportData
	end,
})
Instances.fires("TeleportService.TeleportInitFailed Player.OnTeleport")

---------------------------------------------------------------------------------------- StarterGui

local CORE_NAMES = {}
for name in
	([[
		ActiveBlockedUserIds AvatarContextMenuEnabled AvatarContextMenuTarget AvatarContextMenuTheme BadgesNotificationsActive
		ChatActive ChatBarDisabled ChatMakeSystemMessage ChatWindowPosition ChatWindowSize
		CoreGuiChatConnections DevConsoleVisible PlayerBlockedEvent PlayerFriendedEvent PlayerMutedEvent PlayerUnblockedEvent
		PlayerUnfriendedEvent PlayerUnmutedEvent PointsNotificationsActive PromptBlockPlayer PromptSendFriendRequest
		PromptUnblockPlayer PromptUnfriend ResetButtonCallback SendNotification TopbarEnabled VRLaserPointerMode
	]]):gmatch("%S+")
do
	CORE_NAMES[name] = true
end

--- Core scripts register their functions shortly after a client starts. Calling earlier is a classic bug.
local function checkCore(method, name)
	local side = clientSide(`StarterGui:{method}`)
	local ready = side.bootedAt and side.world.scheduler.now >= side.bootedAt + side.world.coreScriptDelay
	if not CORE_NAMES[name] or not ready then
		throw(`{method}: {name} has not been registered by the CoreScripts`)
	end
	return side
end

Instances.define("methods", "StarterGui", {
	SetCore = function(_, _, name, value)
		local side = checkCore("SetCore", name)
		if name == "SendNotification" then
			if type(value) ~= "table" or type(value.Title) ~= "string" or type(value.Text) ~= "string" then
				throw("SetCore: SendNotification needs a Title and a Text string")
			end
			table.insert(side.notifications, table.clone(value))
		elseif name == "ChatMakeSystemMessage" then
			if type(value) ~= "table" or type(value.Text) ~= "string" then
				throw("SetCore: ChatMakeSystemMessage needs a Text string")
			end
			table.insert(side.chat, { text = value.Text, prefix = "", system = true })
		else
			side.core[name] = value
		end
	end,
	GetCore = function(_, _, name)
		return checkCore("GetCore", name).core[name]
	end,
	SetCoreGuiEnabled = function(_, _, kind, enabled)
		local side = clientSide("StarterGui:SetCoreGuiEnabled")
		if kind == Enum.CoreGuiType.All then
			table.clear(side.coreGui)
			side.coreGuiDefault = enabled
		else
			side.coreGui[kind] = enabled
		end
	end,
	GetCoreGuiEnabled = function(_, _, kind)
		local side = clientSide("StarterGui:GetCoreGuiEnabled")
		if side.coreGui[kind] ~= nil then
			return side.coreGui[kind]
		end
		return side.coreGuiDefault ~= false
	end,
})

------------------------------------------------------------------------------------- assets, content

local function loadAsset(_, world, id)
	world:async("InsertService.LoadAssetAsync")
	local asset = world.assets[id]
	if not asset then
		throw("User is not authorized to access Asset.")
	end
	local model = Instances.build(world, "Model", {})
	local copy = Instances.clone(Instances.record(asset), nil)
	Instances.setParent(copy, model)
	return model.proxy
end
Instances.define("methods", "InsertService", { LoadAsset = loadAsset })
Instances.define("methods", "AssetService", {
	GetGamePlacesAsync = function(_, world)
		world:async("AssetService.GetGamePlacesAsync")
		return world:pages("StandardPages", table.clone(world.places), 100)
	end,
	LoadAssetAsync = loadAsset,
})
Instances.define("methods", "ContentProvider", {
	PreloadAsync = function(_, world, list, callback)
		world:async("ContentProvider.PreloadAsync")
		for _, entry in list do
			local contents = {}
			local record = Instances.record(entry)
			if record then
				for _, name in { "SoundId", "Image", "Texture", "AnimationId", "MeshId", "TextureID" } do
					if record.class.members[name] and read(record, name) ~= "" then
						table.insert(contents, read(record, name))
					end
				end
			elseif type(entry) == "string" then
				table.insert(contents, entry)
			else
				throw("Unable to cast Array to Array")
			end
			for _, content in contents do
				if callback then
					-- world.missingContent[id] = true simulates content that does not load.
					callback(
						content,
						if world.missingContent[content]
							then Enum.AssetFetchStatus.Failure
							else Enum.AssetFetchStatus.Success
					)
				end
			end
		end
	end,
	GetAssetFetchStatus = function(_, world, content)
		return if world.missingContent[content]
			then Enum.AssetFetchStatus.Failure
			else Enum.AssetFetchStatus.Success
	end,
})
Instances.define("getters", "ContentProvider", {
	RequestQueueSize = function()
		return 0
	end,
	BaseUrl = function()
		return "https://www.roblox.com/"
	end,
})

--------------------------------------------------------------------------------------------- pictures

--- World.captureResult is the name of what comes of a picture, and World.captures has one entry for each, with the mode
--- and what was asked for with it. World.savesCaptures is what the player answers, true unless it is false.
Instances.define("methods", "CaptureService", {
	TakeScreenshotCaptureAsync = function(_, world, onReady, params)
		local result = Enum.ScreenshotCaptureResult[world.captureResult or "Success"]
		local entry = { mode = params and params.UICaptureMode, asked = {} }
		world.captures = world.captures or {}
		table.insert(world.captures, entry)
		world.scheduler:delay(Context.side, 0.1, function()
			local capture = if result == Enum.ScreenshotCaptureResult.Success
				then Instances.create(world, "ScreenshotCapture", Context.side).proxy
				else nil
			onReady(result, capture)
		end)
	end,
	PromptSaveCapturesToGallery = function(_, world, captures, onAnswer)
		if type(captures) ~= "table" or #captures == 0 or type(onAnswer) ~= "function" then
			throw("PromptSaveCapturesToGallery needs captures and a callback")
		end
		table.insert(world.captures[#world.captures].asked, "save")
		world.scheduler:delay(Context.side, 0.1, function()
			onAnswer({ [captures[1]] = world.savesCaptures ~= false })
		end)
	end,
	PromptShareCapture = function(_, world)
		table.insert(world.captures[#world.captures].asked, "share")
	end,
})

-------------------------------------------------------------------------------- policies and the like

Instances.define("methods", "PolicyService", {
	GetPolicyInfoForPlayerAsync = function(_, world, player)
		if player == nil then
			throw("Argument 1 missing or nil")
		end
		world:async("PolicyService.GetPolicyInfoForPlayerAsync")
		return {
			AreAdsAllowed = true,
			ArePaidRandomItemsRestricted = false,
			AllowedExternalLinkReferences = { "Discord", "X" },
			IsContentSharingAllowed = true,
			IsEligibleToPurchaseCommerceProduct = true,
			IsEligibleToPurchaseSubscription = true,
			IsPaidItemTradingAllowed = true,
			IsSubjectToChinaPolicies = false,
		}
	end,
})
Instances.define("methods", "VoiceChatService", {
	IsVoiceEnabledForUserIdAsync = function(_, world)
		world:async("VoiceChatService.IsVoiceEnabledForUserIdAsync")
		return false
	end,
})
Instances.define("methods", "BadgeService", {
	UserHasBadgeAsync = function(_, world)
		world:async("BadgeService.UserHasBadgeAsync")
		return false
	end,
})

Instances.define("methods", "PhysicsService", {
	RegisterCollisionGroup = function(_, world, name)
		if #world.collisionGroups >= 32 then
			throw("Cannot register collision group, the limit is 32")
		end
		if not table.find(world.collisionGroups, name) then
			table.insert(world.collisionGroups, name)
		end
	end,
	UnregisterCollisionGroup = function(_, world, name)
		local index = table.find(world.collisionGroups, name)
		if index then
			table.remove(world.collisionGroups, index)
		end
	end,
	RenameCollisionGroup = function(_, world, from, to)
		local index = table.find(world.collisionGroups, from)
		if index then
			world.collisionGroups[index] = to
		end
	end,
	IsCollisionGroupRegistered = function(_, world, name)
		return table.find(world.collisionGroups, name) ~= nil
	end,
	CollisionGroupSetCollidable = function(_, world, first, second, collidable)
		for _, name in { first, second } do
			if not table.find(world.collisionGroups, name) then
				throw(`Both collision groups must be valid.`)
			end
		end
		world.uncollidable[`{first}|{second}`] = not collidable
		world.uncollidable[`{second}|{first}`] = not collidable
	end,
	CollisionGroupsAreCollidable = function(_, world, first, second)
		return not world.uncollidable[`{first}|{second}`]
	end,
	GetMaxCollisionGroups = function()
		return 32
	end,
	GetRegisteredCollisionGroups = function(_, world)
		local list = {}
		for index, name in world.collisionGroups do
			list[index] = { name = name, mask = -1 }
		end
		return list
	end,
})

----------------------------------------------------------------------------------------------- logs

local MESSAGE_TYPES = {
	print = Enum.MessageType.MessageOutput,
	warn = Enum.MessageType.MessageWarning,
	error = Enum.MessageType.MessageError,
}
Instances.define("methods", "LogService", {
	GetLogHistory = function(_, world)
		local list = {}
		local name = Context.side.name
		for _, entry in world.output do
			if entry.side == name and MESSAGE_TYPES[entry.kind] then
				table.insert(list, {
					message = entry.message,
					messageType = MESSAGE_TYPES[entry.kind],
					timestamp = world.epoch + entry.time,
				})
			end
		end
		return list
	end,
	ClearOutput = function() end,
})
Instances.fires("LogService.MessageOut ScriptContext.Error")

local record = World.record
function World:record(kind, message, side)
	record(self, kind, message, side)
	if MESSAGE_TYPES[kind] and side and self.services.LogService then
		fire(self.services.LogService, "MessageOut", side, message, MESSAGE_TYPES[kind])
	end
end

--- The script an error comes from, found by the name in front of a line number. Nil when it is from none.
local function scriptBehind(side, message, traceback)
	for line in string.gmatch(`{message}\n{traceback or ""}`, "[^\n]+") do
		local name = line:match("^%s*(.-):%d+")
		if name and side.scripts[name] then
			return side.scripts[name].proxy
		end
	end
	return nil
end

--- Prints something on a side's console that no script of the experience is behind, such as what injected code
--- causes. Nothing of it lands in world.errors.
function World:console(side, message, kind)
	self:record(kind or "print", message, side)
	if kind == "error" and self.services.ScriptContext then
		fire(self.services.ScriptContext, "Error", side, message, "", nil)
	end
	self:flush()
end

local report = World.report
function World:report(kind, message, traceback, side)
	report(self, kind, message, traceback, side)
	if kind == "error" and side and self.services.ScriptContext then
		fire(
			self.services.ScriptContext,
			"Error",
			side,
			message,
			traceback,
			scriptBehind(side, message, traceback)
		)
	end
end

------------------------------------------------------------------------------------- user settings

Instances.define("methods", "UserSettings", {
	IsUserFeatureEnabled = function()
		return false
	end,
	GetService = function(_, world, name)
		if name ~= "UserGameSettings" then
			throw(`'{name}' is not a valid Service name`)
		end
		return world:service("UserGameSettings", true)
	end,
})
Instances.define("methods", "UserGameSettings", {
	InStudioMode = function(_, world)
		return world.options.isStudio == true
	end,
	InFullScreen = function()
		return false
	end,
})
Instances.define("getters", "UserGameSettings", {
	-- Tests change it as the slider in the menu does: client:set(settings, "SavedQualityLevel", level)
	SavedQualityLevel = function(record)
		return Instances.read(record, "SavedQualityLevel") or Enum.SavedQualitySetting.Automatic
	end,
})

---------------------------------------------------------------------------------------- HapticEffect

Instances.define("methods", "HapticEffect", {
	SetWaveformKeys = function(record, _, keys)
		assert(#keys >= 2 and #keys <= 100, "SetWaveformKeys: that many keys can't be used")
		record.waveform = keys
	end,
	GetWaveformKeys = function(record)
		return record.waveform or {}
	end,
	Play = function(record, world)
		clientSide("HapticEffect:Play")
		local most = 0
		for _, key in record.waveform or {} do
			most = math.max(most, key.Value)
		end
		table.insert(world.vibrations, { Most = most })
	end,
	Stop = function() end,
})

World.extend({
	setup = function(world)
		-- Every HapticEffect that was played: { Most }
		world.vibrations = {}
		-- Asset id -> what GetProductInfoAsync returns. Unknown ids raise.
		world.products = world.options.products or {}
		-- Asset id -> instance that InsertService finds.
		world.assets = {}
		-- What AssetService:GetGamePlacesAsync lists: { { Name, PlaceId } }
		world.places = world.options.places
			or { { Name = "Start Place", PlaceId = world.gameRecord.props.PlaceId } }
		-- Purchase prompts: { kind, player, id }
		world.prompts = {}
		-- Teleports: { placeId, players = { names }, instanceId, accessCode, reserve, data }
		world.teleports = {}
		-- True for the usual failure, or an Enum.TeleportResult. A server that is full or gone fails by itself.
		world.failTeleports = false
		world.missingContent = {}
		world.soundLengths = {}
		world.collisionGroups = { "Default" }
		world.uncollidable = {}
		-- Seconds until StarterGui:SetCore works on a new client.
		world.coreScriptDelay = 0.25
	end,
})

return nil
