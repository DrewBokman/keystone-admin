--!nocheck
--[[
	Looks for holes in the harness: code that Roblox rejects has to fail here too, and ordinary code has to work.

	Every line in WRONG is run by itself in a fresh world, and must raise an error or report one. Every entry in
	RIGHT must do neither. When the harness lets a mistake through, add the line that shows it.
]]
local Harness = require("./Harness")

local SETUP = {
	server = [==[
local player = game:GetService("Players"):GetPlayers()[1]
local part = Instance.new("Part", workspace)
local remote = game.ReplicatedStorage.Remote
local remoteFunction = game.ReplicatedStorage.Function
local store = game:GetService("DataStoreService"):GetDataStore("Store")
local function same(actual, expected)
	assert(actual == expected, `got {actual}, expected {expected}`)
end
]==],
	client = [==[
local player = game:GetService("Players").LocalPlayer
local gui = Instance.new("ScreenGui", player.PlayerGui)
local label = Instance.new("TextLabel", gui)
local box = Instance.new("TextBox", gui)
local image = Instance.new("ImageLabel", gui)
local button = Instance.new("TextButton", gui)
local scroller = Instance.new("ScrollingFrame", gui)
local group = Instance.new("CanvasGroup", gui)
local corner = Instance.new("UICorner", label)
local stroke = Instance.new("UIStroke", label)
local gradient = Instance.new("UIGradient", label)
local list = Instance.new("UIListLayout", scroller)
local padding = Instance.new("UIPadding", scroller)
local scale = Instance.new("UIScale", scroller)
local constraint = Instance.new("UISizeConstraint", scroller)
local flex = Instance.new("UIFlexItem", scroller)
local aspect = Instance.new("UIAspectRatioConstraint", image)
local remote = game.ReplicatedStorage:WaitForChild("Remote")
local remoteFunction = game.ReplicatedStorage:WaitForChild("Function")
local UIS, CAS = game:GetService("UserInputService"), game:GetService("ContextActionService")
local RunService, StarterGui = game:GetService("RunService"), game:GetService("StarterGui")
local TweenService, TextService = game:GetService("TweenService"), game:GetService("TextService")
local GuiService = game:GetService("GuiService")
local function same(actual, expected)
	assert(actual == expected, `got {actual}, expected {expected}`)
end
]==],
}

local WRONG = {
	server = [==[
part.Transparancy = 1
part.Transparency = "clear"
part.Position = CFrame.new()
part.Position = {1,2,3}
part.Color = "Red"
part.BrickColor = Color3.new()
part.Material = Enum.Material.Plastick
part.Material = Enum.KeyCode.A
part.Material = "Plastick"
part.Mass = 5
part.AssemblyMass = 5
part.ClassName = "x"
part.Name = nil
part.Name = {}
part.Anchored = nil
part.Anchored = 1
part.Parent = "workspace"
part.Parent = part
part:Destory()
part.Destroy()
part:FindFirstChild()
part:FindFirstChild({})
part:SetAttribute("a b", 1)
part:SetAttribute("a", {})
part:SetAttribute("a", workspace)
part:SetAttribute(nil, 1)
part:GetAttribute()
part:GetPropertyChangedSignal("Nope")
part:GetPropertyChangedSignal("Destroy")
part.Touched:connct(print)
part.Touched = print
part.Touched:Connect()
part.Touched:Fire()
part.CFrame = Vector3.new()
part.Size = 5
part.Nope()
part.Destroy = print
local x = part.Foo
part[1] = 2
local x = part[1]
local x = part[nil]
local x = #part
local x = part + 1
for _ in part do end
for _ in pairs(part) do end
part()
setmetatable(part, {})
rawset(part, "a", 1)
Instance.new("Partt")
Instance.new()
Instance.new("Instance")
Instance.new("Players")
Instance.new("BasePart")
Instance.new("Part", 5)
Instance.New("Part")
game:GetService("Playerz")
game:GetService()
local x = game.Playerz
local x = game.CoreGui
local x = Enum.KeyCode.Foo
local x = Enum.Foo
local x = Enum.KeyCode.A.Foo
Enum.KeyCode.A = 5
Vector3.New(1,2,3)
Vector3.new("a",2,3)
local x = Vector3.new(1,2,3) + 5
local x = Vector3.new(1,2,3) + Vector2.new(1,2)
local x = Vector3.new(1,2,3) < Vector3.new(1,2,3)
local x = Vector3.new() .. "x"
local v = Vector3.new(1,2,3); v.X = 5
local x = UDim2.new(0,0,0,0) * 2
local x = UDim2.new(0,0,0,0).x
local x = Color3.new(1,1,1) + Color3.new()
local x = Color3.new(1,1,1).r2
local x = Color3.fromRGB(1,2,3).Lerp()
Color3.fromHex("zzz")
Color3.fromHex()
Color3.fromRBG(1,2,3)
local x = CFrame.new() * 5
local x = CFrame.new() + 5
local x = CFrame.new().Foo
local c = CFrame.new(); c.Position = Vector3.new()
CFrame.Angles("x",0,0)
TweenInfo.new(1, "Quadd")
TweenInfo.new(1, Enum.EasingDirection.Out)
local t = TweenInfo.new(1); t.Time = 2
NumberSequence.new({})
NumberSequence.new()
NumberSequence.new({NumberSequenceKeypoint.new(0,0)})
NumberSequence.new({NumberSequenceKeypoint.new(0.1,0), NumberSequenceKeypoint.new(1,0)})
ColorSequence.new({ColorSequenceKeypoint.new(0,Color3.new())})
ColorSequence.new("red")
BrickColor.new({})
Random.new():NextInteger(5, 1)
Random.new():NextInteger()
table.insert({}, 1, 2, 3)
task.Wait(1)
task.wait("a")
task.delay("a", print)
task.spawn(nil)
task.defer(5)
task.cancel(nil)
task.cancel(print)
undefinedGlobal.foo = 1
require(part)
require(nil)
loadstring("return 1")()
game:GetService("Players").LocalPlayer.Name = "x"
game:GetService("Players").MaxPlayers = 5
game:GetService("Players"):GetPlayerByUserId("abc")
game:GetService("Players"):GetPlayerByUserId()
game:GetService("Players"):GetPlayerFromCharacter()
game:GetService("Players"):BanAsync({})
game:GetService("Players"):BanAsync()
game:GetService("Players"):BanAsync({UserIds = {5}})
game:GetService("Players"):BanAsync({UserIds = {5}, Duration = 0, DisplayReason = "a", PrivateReason = "b"})
game:GetService("Players"):BanAsync({UserIds = {5}, Duration = -5, DisplayReason = "a", PrivateReason = "b"})
game:GetService("Players"):BanAsync({UserIds = {5}, Duration = 5, DisplayReason = string.rep("a", 500), PrivateReason = "b"})
game:GetService("Players"):BanAsync({UserIds = {5}, Duration = 5, DisplayReason = "a", PrivateReason = string.rep("b", 1100)})
game:GetService("Players"):BanAsync({UserIds = 5, Duration = 5, DisplayReason = "a", PrivateReason = "b"})
game:GetService("Players"):UnbanAsync({})
game:GetService("Players"):GetNameFromUserIdAsync(99999999)
game:GetService("Players"):GetUserIdFromNameAsync("nobody_here_x")
game:GetService("Players").BanAsync({})
player.Kill()
player.Name2 = 5
player:Kick({})
player.Character.Humanoid.Helth = 5
player.Character.Humanoid.Health = "full"
player.Character.Humanoid.WalkSpeed = nil
player.Character.Humanoid:TakeDamage()
player.Character.Humanoid:MoveTo(CFrame.new())
player.Character.Humanoid:ChangeState("Nope")
player.Character.Humanoid:EquipTool(part)
player.Character.PrimaryPart.Position.X = 5
player.Character:MoveTo(5)
player.Character:PivotTo(Vector3.new())
player.Character:SetPrimaryPartCFrame()
player:IsInGroup()
player.Team = "Red"
player.TeamColor = "Bright red"
player.PlayerGui.Foo.Bar = 1
player:GetMouse().X = 5
player:SetAttribute("x", player)
player.PlayerScripts.Foo = 5
workspace.CurrentCamera2 = 5
workspace.Terrain.Foo = 5
workspace:Raycast(Vector3.new())
workspace:Raycast(Vector3.new(), CFrame.new())
workspace:Raycast(Vector3.new(), Vector3.new(), {})
workspace:GetPartBoundsInRadius()
workspace.Terrain:Destroy()
workspace:Destroy()
workspace.Parent = nil
workspace.Gravity = "low"
local p = RaycastParams.new(); p.FilterDescendants = {}
local p = RaycastParams.new(); p.FilterType = Enum.RaycastFilterType.Blacklistt
local p = RaycastParams.new(); p.FilterDescendantsInstances = 5
local o = OverlapParams.new(); o.MaxPart = 5
remote:FireServer()
remote:FireClient()
remote:FireClient(workspace)
remote:Fire()
remote.OnClientEvent:Connect(print); remote:FireAllClient()
remote.OnServerEvent = print
remoteFunction.OnServerInvoke:Connect(print)
remoteFunction.OnServerInvoke = 5
local x = remoteFunction.OnServerInvoke
remoteFunction:InvokeServer()
remoteFunction.OnServerinvoke = print
local t = {}; t.t = t; remote:FireAllClients(t)
game:GetService("DataStoreService"):GetDataStore()
game:GetService("DataStoreService"):GetDataStore("")
game:GetService("DataStoreService"):GetDataStore(string.rep("a", 51))
store:GetAsync()
store:GetAsync("")
store:GetAsync(string.rep("k", 51))
store:SetAsync("a", part)
store:SetAsync("a", {x = part})
store:SetAsync("a", {x = Vector3.new()})
store:SetAsync("a", print)
store:SetAsync("a", nil)
store:SetAsync("a", "\255\254")
store:SetAsync("a", 0/0)
store:UpdateAsync("a")
store:UpdateAsync("a", function() task.wait() return 1 end)
store:SetAsync("a", string.rep("a", 4200000))
store:GetASync("a")
game:GetService("DataStoreService"):GetOrderedDataStore("a"):SetAsync("k", "text")
game:GetService("DataStoreService"):GetOrderedDataStore("a"):SetAsync("k", 1.5)
game:GetService("DataStoreService"):GetOrderedDataStore("a"):SetAsync("k", {})
game:GetService("DataStoreService"):GetOrderedDataStore("a"):GetSortedAsync(true, 1000)
game:GetService("DataStoreService"):GetRequestBudgetForRequestType("Foo")
game:GetService("MessagingService"):PublishAsync()
game:GetService("MessagingService"):PublishAsync("t", string.rep("a", 1100))
game:GetService("MessagingService"):PublishAsync(string.rep("a", 90), "x")
game:GetService("MessagingService"):SubscribeAsync("t")
game:GetService("MemoryStoreService"):GetSortedMap("a"):SetAsync("k", 1)
game:GetService("HttpService"):JSONDecode("{")
game:GetService("HttpService"):JSONDecode("")
local t = {}; t.t = t; game:GetService("HttpService"):JSONEncode(t)
game:GetService("HttpService"):GetAsync()
game:GetService("HttpService"):GetAsync("ftp:x")
game:GetService("HttpService"):RequestAsync({})
game:GetService("HttpService").HttpEnabled = true
game:GetService("TextService"):FilterStringAsync(5, {})
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Foo = 1})
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Size = 1})
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Name = "x"})
game:GetService("TweenService"):Create(part, 1, {Transparency = 1})
game:GetService("TweenService"):Create(nil, TweenInfo.new(1), {Transparency = 1})
game:GetService("TweenService"):Create(part, TweenInfo.new(1))
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Material = Enum.Material.Wood})
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Transparency = 1}):Start()
game:GetService("TweenService"):Create(part, TweenInfo.new(1), {Transparency = 1}).TweenInfo = 5
game:GetService("RunService").RenderStepped:Connect(print)
game:GetService("RunService"):BindToRenderStep("a", 1, print)
game:GetService("RunService"):IsServr()
game:GetService("Debris"):AddItem()
game:GetService("Debris"):AddItem(5)
game:GetService("Debris"):AddItem(part, "x")
game:GetService("CollectionService"):AddTag(part)
game:GetService("CollectionService"):GetTagged()
game:GetService("CollectionService"):AddTag("x", "y")
game:GetService("TeleportService"):TeleportAsync(5)
game:GetService("TeleportService"):TeleportAsync(5, {})
game:GetService("TeleportService"):TeleportAsync(5, player)
game:GetService("TeleportService"):TeleportAsync("x", {player})
game:GetService("TeleportService"):ReserveServer()
game:GetService("MarketplaceService"):UserOwnsGamePassAsync("x", 1)
game:GetService("Lighting").ClockTime = "noon"
game:GetService("Lighting").TimeOfDay = "noonish"
game:GetService("Lighting").Technology = Enum.Technology.Future
game:GetService("StarterGui"):SetCore("SendNotification", {})
game:GetService("StarterGui"):SetCoreGuiEnabled("Foo", true)
game:GetService("UserInputService").InputBegan:Connect(5)
game:GetService("ScriptContext").ScriptsDisabled = true
game:GetService("Chat"):FilterStringAsync()
game:Shutdown()
game:BindToClose()
game:BindToClose(5)
game.JobId = "x"
Instance.new("Sound").Volume = "loud"
Instance.new("Sound").IsPlaying = true
Instance.new("Sound").TimeLength = 5
Instance.new("StringValue").Value = part
Instance.new("ObjectValue").Value = "x"
Instance.new("IntValue").Value = part
Instance.new("Tool").Grip = Vector3.new()
Instance.new("Explosion").BlastRadius = "x"
Instance.new("ForceField").Visibl = false
Instance.new("Highlight").FillColor = BrickColor.new("Red")
Instance.new("Highlight").Adornee = "x"
Instance.new("Attachment").Position = 5
Instance.new("WeldConstraint").Part0 = Instance.new("Folder")
Instance.new("Weld").C0 = Vector3.new()
Instance.new("AlignPosition").RigidityEnable = true
Instance.new("LinearVelocity").VectorVelocity = 5
Instance.new("Animation").AnimationId = {}
Instance.new("Script").Source = "print()"
local x = Instance.new("ModuleScript").Source
Instance.new("Team").TeamColor = Color3.new()
Instance.new("Message").Tex = "x"
Instance.new("ParticleEmitter").Rate = Vector2.new()
Instance.new("Fire").Size = "x"
local d = Instance.new("Part"); d:Destroy(); d.Parent = workspace
local f = Instance.new("Folder"); local d = Instance.new("Part", f); f:Destroy(); d.Parent = workspace
local d = player.Character; d:Destroy(); d.Parent = workspace
local a, b = Instance.new("Folder"), Instance.new("Folder"); a.Parent = b; b.Parent = a
part:WaitForChild(5, "x")
part:WaitForChild()
part.Name = part.Name + 1
part:SetNetworkOwner(5)
part:SetNetworkOwnr(player)
part:GetNetworkOwner().Foo = 5
DateTime.now():ToIsoDat()
DateTime.now().UnixTimestamp = 5
Font.new()
Font.new("rbxasset://fonts/families/BuilderSans.json", 5000)
Font.fromEnum("BuilderSanss")
Font.fromEnum(Enum.Font.BuilderSanss)
Font.fromName("Builder Sans", Enum.FontWeight.SemiBolt)
Rect.new(1,2,3,4).Foo = 5
Region3.new(5, 5)
Ray.new(5)
PhysicalProperties.new()
table.sort({ 3, 2, 1 }, function(a, b) task.wait() return a < b end)
local t = setmetatable({}, { __index = function() task.wait() return 1 end }); local x = t.x
for _ in UDim2.new() do end
for _ in pairs(UDim2.new()) do end
local x = #UDim2.new()
for _ in workspace.ChildAdded do end
remote.OnClientEvent:Connect(print)
remoteFunction.OnClientInvoke = print
workspace:Spherecast(Vector3.zero, 300, Vector3.xAxis)
workspace:Spherecast(Vector3.zero, 0, Vector3.xAxis)
workspace:Spherecast(Vector3.zero, 1, Vector3.xAxis * 2000)
workspace:Spherecast(Vector3.zero, Vector3.xAxis, 1)
]==],
	client = [==[
local x = gui.Nope
label.Text = nil
label.Text = {}
label.Text = Enum.Font.Arial
label.TextColor = Color3.new()
label.TextColor3 = BrickColor.new("Red")
label.TextColor3 = "red"
label.TextColor3 = nil
label.Size = UDim.new()
label.Size = Vector2.new()
label.Size = nil
label.Position = 5
label.AbsoluteSize = Vector2.new()
label.AbsolutePosition = Vector2.new()
label.TextBounds = Vector2.new()
label.Font = "BuilderSan"
label.Font = Font.fromEnum(Enum.Font.Arial)
label.FontFace = Enum.Font.BuilderSans
label.FontFace = "BuilderSans"
label.TextXAlignment = Enum.TextXAlignment.Centre
label.TextXAlignment = Enum.TextYAlignment.Center
label.TextXAlignment = "Middle"
label.TextTruncate = true
label.AutomaticSize = "Z"
label.AutomaticSize = true
label.BackgroundTransparency = "none"
label.BackgroundColor = Color3.new()
label.ZIndex = {}
label.Visible = "yes"
label.Visible = nil
label.LayoutOrder = nil
label.AnchorPoint = UDim2.new()
label.AnchorPoint = 0.5
label.CornerRadius = UDim.new()
label.OnClick = print
label.MouseButton1Click:Connect(print)
label.Activated:Connect(print)
label.PlaceholderText = "x"
label.Enabled = false
label.TextWrap2 = true
label.Rotation = Vector3.new()
label.InputBegan:Connect(nil)
label:TweenSizze()
label:CaptureFocus()
box.Focussed:Connect(print)
box.CursorPosition = "x"
box.ClearTextOnFocus = "no"
box:IsFocused2()
image.Image = nil
image.Image = {}
image.ImageColor3 = 5
image.ScaleType = "Streched"
image.SliceCenter = UDim2.new()
image.Text = "x"
button.AutoButtonColour = false
button.Activated:Fire()
button:Click()
button.Modal = nil
scroller.CanvasSize = Vector2.new()
scroller.CanvasPosition = UDim2.new()
scroller.AutomaticCanvasSize = "Q"
scroller.ScrollBarThickness = "thin"
scroller.ScrollBarThickness = {}
scroller.AbsoluteCanvasSize = Vector2.new()
scroller.AbsoluteWindowSize = Vector2.new()
scroller.ScrollingDirection = Enum.ScrollingDirection.Z
group.GroupTransparency = nil
group.GroupColor = Color3.new()
label.GroupTransparency = 0.5
corner.CornerRadius = 8
corner.CornerRadius = UDim2.new()
corner.Radius = UDim.new()
stroke.Colour = Color3.new()
stroke.Color = "x"
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Outline
stroke.Thickness = UDim.new()
gradient.Color = Color3.new()
gradient.Transparency = 0.5
gradient.Transparency = NumberRange.new(0)
gradient.Rotation = "x"
list.Padding = 5
list.Padding = UDim2.new()
list.FillDirection = Enum.FillDirection.Both
list.SortOrder = "Order"
list.AbsoluteContentSize = Vector2.new()
list.HorizontalAlignment = Enum.HorizontalAlignment.Middle
list.CellSize = UDim2.new()
list.VerticalFlex = Enum.VerticalAlignment.Top
padding.Padding = UDim.new()
padding.PaddingLeft = 5
scale.Scale = Vector2.new()
constraint.MaxSize = UDim2.new()
constraint.MaxSize = 5
flex.FlexMode = "Grow2"
flex.FlexMode = Enum.UIFlexMode.Expand
aspect.AspectRatio = "wide"
gui.Enabled = nil
gui.DisplayOrder = "x"
gui.ZIndexBehavior = Enum.ZIndexBehavior.Siblings
gui.Size = UDim2.new()
gui.ScreenInsets = "None2"
gui.AbsoluteSize = Vector2.new()
gui.Parent = game:GetService("CoreGui")
local x = game:GetService("CoreGui").Name
UIS.InputBegin:Connect(print)
UIS:IsKeyDown("AA")
UIS:IsKeyDown()
UIS:IsKeyDown(Enum.UserInputType.Touch)
UIS:GetFocusedTextbox()
UIS.TouchEnabled = true
UIS.MouseBehavior = "Lock"
UIS.KeyboardEnabled = false
UIS.MouseIcon = nil
CAS:BindAction("x", print, "no", Enum.KeyCode.A)
CAS:BindAction("x", nil, false, Enum.KeyCode.A)
CAS:BindAction("x", print, false, "Foo")
CAS:BindActionAtPriority("x", print, false, Enum.KeyCode.A)
RunService:BindToRenderStep("x", print)
RunService:BindToRenderStep("x", 1)
RunService:UnbindFromRenderStep("nope")
RunService.RenderSteped:Connect(print)
StarterGui:SetCore("SendNotification", {})
StarterGui:SetCore("SendNotification", {Title = "a"})
StarterGui:SetCore("NotAThing", {})
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Everything, true)
StarterGui:GetCore("NotAThing")
TweenService:Create(label, TweenInfo.new(1), {TextTransparancy = 1})
TweenService:Create(label, TweenInfo.new(1), {Size = Vector2.new()})
TweenService:Create(label, TweenInfo.new(1), {Text = "x"})
TweenService:Create(label, TweenInfo.new(1), {Visible = "x"})
TweenService:Create(corner, TweenInfo.new(1), {CornerRadius = 5})
TweenService:Create(gradient, TweenInfo.new(1), {Color = ColorSequence.new(Color3.new())})
TweenService:Create({}, TweenInfo.new(1), {Foo = 5})
TweenService:Create(label, TweenInfo.new(1), {AbsoluteSize = Vector2.new()})
TweenService:GetValue(0.5, "Foo", "Out")
TweenService:GetValue(0.5)
TextService:GetTextSize("x", 14, Enum.Font.BuilderSans)
TextService:GetTextSize("x", 14, Font.fromEnum(Enum.Font.Arial), Vector2.new())
TextService:GetTextBoundsAsync({Text = "x"})
TextService:FilterStringAsync("x", 11)
GuiService.SelectedObject = "x"
GuiService.TopbarInset = Rect.new()
GuiService.ReducedMotionEnabled = true
player.PlayerGui = nil
player.Character.Humanoid.HipHight = 5
player:LoadCharacter()
player:LoadCharacterAsync()
player.CharacterAdded2:Wait()
player.CameraMode = "Third"
player:GetMouse().Hit = 5
player:GetMouse().KeyDown2:Connect(print)
workspace.CurrentCamera.CFrame = Vector3.new()
workspace.CurrentCamera.CameraType = "Scripted"
workspace.CurrentCamera.CameraType = Enum.CameraType.Free
workspace.CurrentCamera.FieldOfView = nil
workspace.CurrentCamera.ViewportSize = Vector2.new()
workspace.CurrentCamera:WorldToScreenPoint()
workspace.CurrentCamera:WorldToViewportPoint(CFrame.new())
remote:FireClient(player)
remote:FireAllClients()
remoteFunction:InvokeClient(player)
remote:FireServr()
game:GetService("MessagingService"):PublishAsync("x", "y")
game:GetService("HttpService"):GetAsync("https://example.com")
game:GetService("Players"):BanAsync({UserIds = {5}, Duration = 5, DisplayReason = "a", PrivateReason = "b"})
game:GetService("ServerStorage").Foo.Bar = 1
game:GetService("ServerScriptService"):FindFirstChildd()
local x = game:GetService("ServerScriptService").Keystone
game:GetService("TeleportService"):TeleportAsync(5, {player})
game:GetService("TextChatService").TextChannels.RBXGeneral:SendAsync()
game:GetService("TextChatService").TextChannels.RBXGeneral:SendAsync(nil)
game:GetService("TextChatService").ChatVersion = Enum.ChatVersion.LegacyChatService
game:GetService("TextChatService").OnIncomingMessage = 5
Instance.new("ScreenGui", player.PlayerGui).ResetOnSpwan = false
Instance.new("UIListLayout").ItemLineAlignment = Enum.ItemLineAlignment.Middle
Instance.new("UIPadding").PaddingVertical = UDim.new()
Instance.new("ViewportFrame").CurrentCamera = label
Instance.new("TextButton").MouseButton1Clicked:Connect(print)
Instance.new("TextLabel").RichText = "yes"
Instance.new("TextLabel").LineHeight = UDim.new()
Instance.new("TextLabel").TextSize = nil
Instance.new("ProximityPrompt").HoldDuration = "x"
Instance.new("BillboardGui").Adornee = 5
Instance.new("BillboardGui").Size = Vector3.new()
Instance.new("BillboardGui").StudsOffset = Vector2.new()
Instance.new("Highlight").DepthMode = "Always"
Instance.new("UIShadow2")
Instance.new("Frame").Text = "x"
Instance.new("Frame").Image = "x"
Instance.new("Frame"):CaptureFocus()
Instance.new("Frame").Activated:Connect(print)
Instance.new("Frame").BorderSizePixel = "x"
Instance.new("Frame").Archivable = nil
local f = Instance.new("Frame"); f:Destroy(); f.Parent = gui
local f = Instance.new("Frame"); f.Parent = nil; f.Parent.Name = "x"
remote.OnServerEvent:Connect(print)
remoteFunction.OnServerInvoke = print
game:GetService("TextChatService").OnIncomingMessage = function() task.wait() end; game:GetService("TextChatService").TextChannels.RBXGeneral:SendAsync("x")
RunService:BindToSimulation(print)
Instance.new("InputBinding", Instance.new("InputAction")):Fire(true)
local b = Instance.new("InputBinding", Instance.new("InputAction")) b.Type = "Scriptable" b:Fire(1)
local b = Instance.new("InputBinding", Instance.new("InputAction")) b.Type = "Scriptable" b:Fire()
]==],
}

local RIGHT: { { side: string, name: string, source: string } } = {
	{
		side = "server",
		name = "sort comparator cannot yield",
		source = [==[
assert(not pcall(function()
	table.sort({ 3, 2, 1 }, function(a, b)
		task.wait()
		return a < b
	end)
end))
]==],
	},
	{
		side = "server",
		name = "__index cannot yield",
		source = [==[
local t = setmetatable({}, {
	__index = function()
		task.wait()
		return 1
	end,
})
assert(not pcall(function()
	return t.x
end))
]==],
	},
	{
		side = "server",
		name = "tostring forms",
		source = [==[
same(tostring(Vector3.new(1, 2.5, 3)), "1, 2.5, 3")
same(tostring(Enum.KeyCode.A), "Enum.KeyCode.A")
same(tostring(workspace), "Workspace")
same(tostring(UDim2.new(0.5, 1, 0, 2)), "{0.5, 1}, {0, 2}")
same(tostring(Color3.new(1, 0, 0)), "1, 0, 0")
same(tostring(BrickColor.new("Bright red")), "Bright red")
same(tostring(Enum.KeyCode), "KeyCode")
]==],
	},
	{
		side = "server",
		name = "typeof more",
		source = [==[
same(typeof(Enum), "Enums")
same(typeof(Random.new()), "Random")
same(typeof(RaycastParams.new()), "RaycastParams")
same(typeof(OverlapParams.new()), "OverlapParams")
same(typeof(BrickColor.Red()), "BrickColor")
same(typeof(Font.fromEnum(Enum.Font.Arial)), "Font")
same(typeof(ColorSequence.new(Color3.new())), "ColorSequence")
same(typeof(NumberRange.new(1)), "NumberRange")
same(typeof(Rect.new()), "Rect")
same(typeof(Ray.new(Vector3.zero, Vector3.one)), "Ray")
same(typeof(buffer.create(1)), "buffer")
same(type(Vector3.new()), "vector")
same(type(UDim2.new()), "userdata")
]==],
	},
	{
		side = "server",
		name = "iterating a datatype fails",
		source = [==[
assert(not pcall(function()
	for _ in UDim2.new() do
	end
end))
assert(not pcall(function()
	for _ in Color3.new() do
	end
end))
assert(not pcall(function()
	return #UDim2.new()
end))
assert(not pcall(function()
	return UDim2.new()()
end))
]==],
	},
	{
		side = "server",
		name = "pairs on a datatype fails",
		source = [==[
assert(not pcall(function()
	for _ in pairs(UDim2.new()) do
	end
end))
assert(not pcall(function()
	for _ in ipairs(Color3.new()) do
	end
end))
assert(not pcall(next, UDim2.new()))
]==],
	},
	{
		side = "server",
		name = "signal iteration fails",
		source = [==[
assert(not pcall(function()
	for _ in workspace.ChildAdded do
	end
end))
]==],
	},
	{
		side = "server",
		name = "brickcolor fallback",
		source = [==[
same(BrickColor.new("nonsense").Name, "Medium stone grey")
same(BrickColor.new(1).Name, "White")
]==],
	},
	{
		side = "server",
		name = "part limits",
		source = [==[
local p = Instance.new("Part")
p.Size = Vector3.zero
assert(p.Size.X > 0)
p.Transparency = 2
p.Transparency = "0.5"
same(p.Transparency, 0.5)
]==],
	},
	{
		side = "server",
		name = "health clamps, dies once",
		source = [==[
local h = player.Character.Humanoid
local n = 0
h.Died:Connect(function()
	n += 1
end)
h.Health = 500
same(h.Health, 100)
h.Health = 0
task.wait(0.1)
h.Health = 0
task.wait(0.1)
same(n, 1)
]==],
	},
	{
		side = "server",
		name = "MaxHealth 0, inf",
		source = [==[
local h = player.Character.Humanoid
h.MaxHealth = math.huge
h.Health = math.huge
same(h.Health, math.huge)
h:TakeDamage(50)
assert(h.Health > 0)
]==],
	},
	{
		side = "server",
		name = "forcefield blocks TakeDamage",
		source = [==[
local h = player.Character.Humanoid
Instance.new("ForceField", player.Character)
h:TakeDamage(50)
same(h.Health, 100)
]==],
	},
	{
		side = "server",
		name = "tween override cancels",
		source = [==[
local TS = game:GetService("TweenService")
local p = Instance.new("Part", workspace)
local a = TS:Create(p, TweenInfo.new(1), { Transparency = 1 })
local st
a.Completed:Connect(function(s)
	st = s
end)
a:Play()
task.wait(0.3)
local b = TS:Create(p, TweenInfo.new(1), { Transparency = 0 })
b:Play()
task.wait(0.2)
same(st, Enum.PlaybackState.Cancelled)
b.Completed:Wait()
same(p.Transparency, 0)
]==],
	},
	{
		side = "server",
		name = "tween pause resume reverse",
		source = [==[
local TS = game:GetService("TweenService")
local p = Instance.new("Part", workspace)
local a = TS:Create(
	p,
	TweenInfo.new(0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 1, true, 0.1),
	{ Transparency = 1 }
)
a:Play()
task.wait(0.05)
same(a.PlaybackState, Enum.PlaybackState.Delayed)
task.wait(0.3)
a:Pause()
local t = p.Transparency
task.wait(1)
same(p.Transparency, t)
a:Play()
same(a.Completed:Wait(), Enum.PlaybackState.Completed)
assert(p.Transparency < 0.01)
a:Destroy()
]==],
	},
	{
		side = "server",
		name = "tween then destroy",
		source = [==[
local TS = game:GetService("TweenService")
local p = Instance.new("Part", workspace)
local a = TS:Create(p, TweenInfo.new(0.5), { Transparency = 1 })
a:Play()
task.wait(0.1)
p:Destroy()
task.wait(1)
]==],
	},
	{
		side = "server",
		name = "tween cancel resets? keeps value",
		source = [==[
local TS = game:GetService("TweenService")
local p = Instance.new("Part", workspace)
local a = TS:Create(p, TweenInfo.new(1), { Transparency = 1 })
a:Play()
task.wait(0.5)
a:Cancel()
local v = p.Transparency
assert(v > 0 and v < 1)
task.wait(0.5)
same(p.Transparency, v)
]==],
	},
	{
		side = "server",
		name = "tween cframe, color, int, bool",
		source = [==[
local TS = game:GetService("TweenService")
local p = Instance.new("Part", workspace)
TS:Create(
	p,
	TweenInfo.new(0.2),
	{
		CFrame = CFrame.new(0, 10, 0) * CFrame.Angles(0, 1, 0),
		Color = Color3.new(1, 0, 0),
		Anchored = true,
		Size = Vector3.new(3, 3, 3),
	}
):Play()
task.wait(0.5)
same(p.Position, Vector3.new(0, 10, 0))
same(p.Color, Color3.new(1, 0, 0))
same(p.Anchored, true)
]==],
	},
	{
		side = "server",
		name = "destroyed instance",
		source = [==[
local p = Instance.new("Part", workspace)
local c = p.Changed:Connect(function() end)
local n = 0
p.Destroying:Connect(function()
	n += 1
end)
p:Destroy()
same(c.Connected, false)
same(p.Parent, nil)
p.Transparency = 1
p:SetAttribute("x", 1)
p:Destroy()
task.wait()
same(n, 1)
assert(not pcall(function()
	p.Parent = workspace
end))
same(p:IsDescendantOf(game), false)
]==],
	},
	{
		side = "server",
		name = "disconnect in handler",
		source = [==[
local e = Instance.new("BindableEvent")
local n = 0
local c
c = e.Event:Connect(function()
	n += 1
	c:Disconnect()
end)
e:Fire()
e:Fire()
task.wait()
same(n, 1)
]==],
	},
	{
		side = "server",
		name = "once",
		source = [==[
local e = Instance.new("BindableEvent")
local n = 0
e.Event:Once(function()
	n += 1
end)
e:Fire()
e:Fire()
task.wait()
same(n, 1)
]==],
	},
	{
		side = "server",
		name = "wait returns args",
		source = [==[
local e = Instance.new("BindableEvent")
task.delay(0.1, function()
	e:Fire(1, nil, 3)
end)
local a, b, c = e.Event:Wait()
same(a, 1)
same(b, nil)
same(c, 3)
]==],
	},
	{
		side = "server",
		name = "bindable mixed tables",
		source = [==[
local e = Instance.new("BindableEvent")
local got
e.Event:Connect(function(t)
	got = t
end)
local src = { 1, 2, x = 5 }
e:Fire(src)
task.wait()
assert(got ~= src)
same(got.x, nil)
]==],
	},
	{
		side = "server",
		name = "error objects through pcall",
		source = [==[
local ok, e = pcall(function()
	error({ a = 1 })
end)
same(e.a, 1)
local ok, e = pcall(error)
same(e, nil)
local ok, e = pcall(error, "x", 0)
same(e, "x")
]==],
	},
	{
		side = "server",
		name = "error has script position",
		source = [==[
local ok, e = pcall(function()
	error("boom")
end)
assert(tostring(e):match(":%d+: boom$"), e)
]==],
	},
	{
		side = "server",
		name = "xpcall traceback",
		source = [==[
local ok, t = xpcall(function()
	error("boom")
end, debug.traceback)
assert(t:find("boom"))
]==],
	},
	{
		side = "server",
		name = "xpcall with yields",
		source = [==[
local ok, v = xpcall(function()
	task.wait(0.1)
	return 5
end, function() end)
same(v, 5)
]==],
	},
	{
		side = "server",
		name = "pcall method",
		source = [==[
local ok, e = pcall(workspace.FindFirstChild, workspace, "x")
assert(ok)
local ok = pcall(game.GetService, game, "Nope")
assert(not ok)
same(game:FindService("Players"), game.Players)
]==],
	},
	{
		side = "server",
		name = "clone deep refs",
		source = [==[
local m = Instance.new("Model")
local a, b = Instance.new("Part", m), Instance.new("Part", m)
a.Name = "A"
local w = Instance.new("WeldConstraint", m)
w.Part0 = a
w.Part1 = b
local c = m:Clone()
same(c.Parent, nil)
same(c.WeldConstraint.Part0, c.A)
a:SetAttribute("z", 1)
a:AddTag("tag")
local d = a:Clone()
same(d:GetAttribute("z"), 1)
same(d:HasTag("tag"), true)
]==],
	},
	{
		side = "server",
		name = "clone non archivable",
		source = [==[
local p = Instance.new("Part")
p.Archivable = false
same(p:Clone(), nil)
]==],
	},
	{
		side = "server",
		name = "model pivot",
		source = [==[
local m = Instance.new("Model", workspace)
local p = Instance.new("Part", m)
p.Position = Vector3.new(0, 5, 0)
m.PrimaryPart = p
m:PivotTo(CFrame.new(10, 10, 10))
same(p.Position, Vector3.new(10, 10, 10))
same(m:GetPivot().Position, Vector3.new(10, 10, 10))
local cf, size = m:GetBoundingBox()
assert(size.X > 0)
m:ScaleTo(2)
same(m:GetScale(), 2)
]==],
	},
	{
		side = "server",
		name = "cframe math",
		source = [==[
local c = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, -5))
same(c.LookVector, Vector3.new(0, 0, -1))
local x, y, z = CFrame.Angles(0.1, 0.2, 0.3):ToEulerAnglesXYZ()
assert(math.abs(x - 0.1) < 1e-4)
local a = { CFrame.new(1, 2, 3):GetComponents() }
same(#a, 12)
same(CFrame.new(1, 2, 3):ToWorldSpace(CFrame.new(1, 0, 0)).X, 2)
same(CFrame.new(1, 2, 3):PointToObjectSpace(Vector3.new(1, 2, 3)), Vector3.zero)
CFrame.fromOrientation(0, 1, 0)
CFrame.fromAxisAngle(Vector3.yAxis, 1)
CFrame.fromMatrix(Vector3.zero, Vector3.xAxis, Vector3.yAxis)
CFrame.lookAlong(Vector3.zero, Vector3.xAxis)
c:Orthonormalize()
c:ToOrientation()
c:ToAxisAngle()
local _ = c.Rotation, c.RightVector, c.UpVector, c.XVector
c:Lerp(c, 0.5)
c:VectorToWorldSpace(Vector3.one)
]==],
	},
	{
		side = "server",
		name = "nan position",
		source = [==[
local p = Instance.new("Part", workspace)
p.Position = Vector3.new(0 / 0, 0, 0)
]==],
	},
	{
		side = "server",
		name = "players api",
		source = [==[
local P = game:GetService("Players")
same(P:GetPlayerByUserId(1), player)
same(P:GetPlayerFromCharacter(player.Character), player)
same(P:GetPlayerFromCharacter(nil), nil)
same(#P:GetPlayers(), 1)
assert(P.MaxPlayers > 0)
same(player.Parent, P)
same(P:FindFirstChild("Ada"), player)
assert(player.AccountAge >= 0)
same(player.DisplayName, "Ada")
same(player.LocaleId ~= nil, true)
same(P.CharacterAutoLoads, true)
P.RespawnTime = 3
]==],
	},
	{
		side = "server",
		name = "character structure",
		source = [==[
local c = player.Character
local h = c:WaitForChild("Humanoid")
same(h.RigType, Enum.HumanoidRigType.R15)
same(c.PrimaryPart, c.HumanoidRootPart)
same(h.RootPart, c.HumanoidRootPart)
assert(c.Head.Neck)
assert(h:FindFirstChildOfClass("Animator"))
assert(c.UpperTorso and c.LowerTorso and c.LeftFoot and c.RightHand)
same(c.Parent, workspace)
h.WalkSpeed = 0
h.JumpHeight = 0
h.JumpPower = 0
h.UseJumpPower = true
h.PlatformStand = true
h.Sit = true
h.AutoRotate = false
h.DisplayName = "x"
h.NameDisplayDistance = 0
h:GetAppliedDescription()
h:GetState()
h:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
h.BreakJointsOnDeath = false
h:UnequipTools()
h:GetAccessories()
h.RequiresNeck = false
h:Move(Vector3.one)
]==],
	},
	{
		side = "server",
		name = "humanoid description",
		source = [==[
local h = player.Character.Humanoid
local d = game:GetService("Players"):GetHumanoidDescriptionFromUserIdAsync(1)
d.HeadScale = 2
d.HeadColor = Color3.new(1, 0, 0)
h:ApplyDescriptionAsync(d)
same(h:GetAppliedDescription().HeadScale, 2)
]==],
	},
	{
		side = "server",
		name = "respawn",
		source = [==[
local old = player.Character
local got
player.CharacterAdded:Once(function(c)
	got = c
end)
player:LoadCharacterAsync()
task.wait(0.2)
assert(got and got ~= old and got == player.Character)
same(old.Parent, nil)
]==],
	},
	{
		side = "server",
		name = "character removing",
		source = [==[
local r
player.CharacterRemoving:Once(function(c)
	r = c
end)
player.Character:Destroy()
task.wait(0.1)
]==],
	},
	{
		side = "server",
		name = "auto respawn after death",
		source = [==[
local old = player.Character
old.Humanoid.Health = 0
task.wait(game.Players.RespawnTime + 1)
assert(player.Character ~= old)
]==],
	},
	{
		side = "server",
		name = "BreakJoints",
		source = [==[
player.Character:BreakJoints()
task.wait(0.1)
same(player.Character.Humanoid.Health, 0)
]==],
	},
	{
		side = "server",
		name = "seat",
		source = [==[
local s = Instance.new("Seat", workspace)
s:Sit(player.Character.Humanoid)
task.wait(0.1)
same(s.Occupant, player.Character.Humanoid)
same(player.Character.Humanoid.SeatPart, s)
]==],
	},
	{
		side = "server",
		name = "backpack tools",
		source = [==[
local t = Instance.new("Tool")
t.RequiresHandle = false
t.Parent = player.Backpack
player.Character.Humanoid:EquipTool(t)
same(t.Parent, player.Character)
player.Character.Humanoid:UnequipTools()
same(t.Parent, player.Backpack)
player.StarterGear:GetChildren()
game.StarterPack:GetChildren()
]==],
	},
	{
		side = "server",
		name = "leaderstats",
		source = [==[
local l = Instance.new("Folder")
l.Name = "leaderstats"
local v = Instance.new("IntValue", l)
v.Name = "Coins"
v.Value = 5.7
same(v.Value, 5)
l.Parent = player
local n = 0
v.Changed:Connect(function(x)
	n = x
end)
v.Value += 1
task.wait()
same(n, 6)
]==],
	},
	{
		side = "server",
		name = "value base",
		source = [==[
local b = Instance.new("BoolValue")
b.Value = true
local n = Instance.new("NumberValue")
n.Value = 0.1
same(n.Value, 0.1)
local o = Instance.new("ObjectValue")
o.Value = workspace
o.Value = nil
local c = Instance.new("Color3Value")
c.Value = Color3.new()
local v = Instance.new("Vector3Value")
v.Value = Vector3.one
local cf = Instance.new("CFrameValue")
cf.Value = CFrame.new()
local s = Instance.new("StringValue")
s.Value = "x"
]==],
	},
	{
		side = "server",
		name = "floats are single precision",
		source = [==[
local p = Instance.new("Part")
p.Transparency = 0.1
assert(p.Transparency ~= 0.1)
assert(math.abs(p.Transparency - 0.1) < 1e-6)
]==],
	},
	{
		side = "server",
		name = "lighting",
		source = [==[
local L = game:GetService("Lighting")
L.ClockTime = 14.5
same(L.TimeOfDay, "14:30:00")
L.TimeOfDay = "06:00:00"
same(L.ClockTime, 6)
L.Brightness = 2
L.FogEnd = 100
L.Ambient = Color3.new()
L.OutdoorAmbient = Color3.new()
L.GlobalShadows = false
L.ExposureCompensation = 1
L:GetMinutesAfterMidnight()
L:SetMinutesAfterMidnight(600)
same(L.ClockTime, 10)
Instance.new("BlurEffect", L).Size = 5
Instance.new("ColorCorrectionEffect", L).TintColor = Color3.new()
Instance.new("Atmosphere", L).Density = 0.5
Instance.new("Sky", L).CelestialBodiesShown = false
]==],
	},
	{
		side = "server",
		name = "sound",
		source = [==[
local s = Instance.new("Sound", workspace)
s.SoundId = "rbxassetid://1"
s.Volume = 1
s.Looped = true
s.PlaybackSpeed = 2
s:Play()
task.wait(0.1)
same(s.IsPlaying, true)
s:Pause()
same(s.IsPlaying, false)
s:Resume()
s:Stop()
s.TimePosition = 0
local _ = s.IsLoaded, s.TimeLength
s.RollOffMaxDistance = 10
]==],
	},
	{
		side = "server",
		name = "teams",
		source = [==[
local T = game:GetService("Teams")
local t = Instance.new("Team", T)
t.Name = "Red"
t.TeamColor = BrickColor.new("Really red")
t.AutoAssignable = false
player.Team = t
task.wait()
same(player.TeamColor, t.TeamColor)
same(#t:GetPlayers(), 1)
same(player.Neutral, false)
player.Team = nil
same(player.Neutral, true)
same(#T:GetTeams(), 1)
]==],
	},
	{
		side = "server",
		name = "sequence values",
		source = [==[
local n = NumberSequence.new(0, 1)
same(#n.Keypoints, 2)
same(n.Keypoints[2].Value, 1)
local c = ColorSequence.new(Color3.new(), Color3.new(1, 1, 1))
same(c.Keypoints[2].Time, 1)
NumberSequence.new({ NumberSequenceKeypoint.new(0, 0, 0), NumberSequenceKeypoint.new(1, 1) })
]==],
	},
	{
		side = "server",
		name = "stats, runservice",
		source = [==[
local R = game:GetService("RunService")
same(R:IsServer(), true)
same(R:IsClient(), false)
same(R:IsStudio(), false)
same(R:IsRunning(), true)
same(R:IsRunMode(), false)
R.Heartbeat:Wait()
local a, b = R.Stepped:Wait()
assert(b)
R.PreSimulation:Wait()
R.PostSimulation:Wait()
game:GetService("Stats"):GetTotalMemoryUsageMb()
local _ = game:GetService("Stats").HeartbeatTimeMs
]==],
	},
	{
		side = "server",
		name = "httpservice json",
		source = [==[
local H = game:GetService("HttpService")
same(H:JSONEncode({ 1, 2 }), "[1,2]")
same(H:JSONDecode('{"a":[1,null,3]}').a[1], 1)
same(#H:GenerateGUID(false), 36)
same(#H:GenerateGUID(), 38)
same(H:UrlEncode("a b&c"), "a%20b%26c")
same(H:JSONEncode({}), "[]")
local t = H:JSONDecode(H:JSONEncode({ [1] = "a", x = "b" }))
]==],
	},
	{
		side = "server",
		name = "collection",
		source = [==[
local CS = game:GetService("CollectionService")
local p = Instance.new("Part")
local n = 0
CS:GetInstanceAddedSignal("t"):Connect(function()
	n += 1
end)
CS:AddTag(p, "t")
task.wait()
same(n, 0)
same(#CS:GetTagged("t"), 0)
p.Parent = workspace
task.wait()
same(n, 1)
same(#CS:GetTagged("t"), 1)
same(CS:HasTag(p, "t"), true)
CS:GetInstanceRemovedSignal("t"):Connect(function()
	n += 1
end)
p:Destroy()
task.wait()
same(n, 2)
]==],
	},
	{
		side = "server",
		name = "debris",
		source = [==[
local p = Instance.new("Part", workspace)
game:GetService("Debris"):AddItem(p, 0.5)
task.wait(0.4)
same(p.Parent, workspace)
task.wait(0.3)
same(p.Parent, nil)
]==],
	},
	{
		side = "server",
		name = "physics props",
		source = [==[
local p = Instance.new("Part", workspace)
p.AssemblyLinearVelocity = Vector3.new(0, 5, 0)
p:ApplyImpulse(Vector3.new(0, 1, 0))
p.CustomPhysicalProperties = PhysicalProperties.new(1, 1, 1)
p.CustomPhysicalProperties = nil
p.CanCollide = false
p.CanQuery = false
p.CanTouch = false
p.Massless = true
p.CollisionGroup = "Default"
p:GetMass()
p:SetNetworkOwner(player)
p:SetNetworkOwnershipAuto()
p:GetTouchingParts()
p:GetConnectedParts()
local _ = p.AssemblyRootPart, p.AssemblyMass, p.Mass, p.AssemblyCenterOfMass
local g = game:GetService("PhysicsService")
g:RegisterCollisionGroup("x")
g:CollisionGroupSetCollidable("x", "Default", false)
p.CollisionGroup = "x"
]==],
	},
	{
		side = "server",
		name = "constraints",
		source = [==[
local p = player.Character.HumanoidRootPart
local a = Instance.new("Attachment", p)
local v = Instance.new("LinearVelocity", p)
v.Attachment0 = a
v.MaxForce = math.huge
v.VectorVelocity = Vector3.one
v.RelativeTo = Enum.ActuatorRelativeTo.World
local o = Instance.new("AlignOrientation", p)
o.Mode = Enum.OrientationAlignmentMode.OneAttachment
o.Attachment0 = a
o.CFrame = CFrame.new()
o.RigidityEnabled = true
local al = Instance.new("AlignPosition", p)
al.Mode = Enum.PositionAlignmentMode.OneAttachment
al.Position = Vector3.one
local av = Instance.new("AngularVelocity", p)
av.AngularVelocity = Vector3.one
local w = Instance.new("Weld", p)
w.Part0 = p
w.Part1 = player.Character.Head
w.C0 = CFrame.new()
Instance.new("NoCollisionConstraint", p)
Instance.new("RopeConstraint", p).Length = 5
local bv = Instance.new("BodyVelocity", p)
bv.MaxForce = Vector3.one
local _ = a.WorldPosition, a.WorldCFrame
]==],
	},
	{
		side = "server",
		name = "effects",
		source = [==[
local p = player.Character.Head
for _, n in
	{
		"Fire",
		"Smoke",
		"Sparkles",
		"PointLight",
		"SpotLight",
		"ParticleEmitter",
		"Trail",
		"Beam",
		"Highlight",
		"SelectionBox",
		"BillboardGui",
		"Decal",
		"SpecialMesh",
		"ProximityPrompt",
		"ClickDetector",
	}
do
	Instance.new(n, p)
end
local e = Instance.new("Explosion")
e.Position = Vector3.zero
e.BlastPressure = 0
e.DestroyJointRadiusPercent = 0
e.ExplosionType = Enum.ExplosionType.NoCraters
e.Parent = workspace
local f = Instance.new("ForceField", player.Character)
f.Visible = true
]==],
	},
	{
		side = "server",
		name = "debug info",
		source = [==[
local s, l, n = debug.info(1, "sln")
assert(type(l) == "number")
debug.traceback()
debug.profilebegin("x")
debug.profileend()
debug.setmemorycategory("x")
]==],
	},
	{
		side = "server",
		name = "os.date table",
		source = [==[
local d = os.date("!*t", 0)
same(d.year, 1970)
same(os.time({ year = 1970, month = 1, day = 2, hour = 0 }), 86400)
os.date("*t")
os.date("%H:%M")
os.date("!%c", 5)
]==],
	},
	{
		side = "server",
		name = "datetime",
		source = [==[
local d = DateTime.fromUnixTimestamp(0)
same(d:ToIsoDate(), "1970-01-01T00:00:00Z")
same(DateTime.fromIsoDate("1970-01-02T00:00:00Z").UnixTimestamp, 86400)
same(d:ToUniversalTime().Year, 1970)
d:FormatLocalTime("LLL", "en-us")
same(DateTime.fromUniversalTime(1970, 1, 1).UnixTimestampMillis, 0)
d:ToLocalTime()
same(DateTime.fromIsoDate("nope"), nil)
]==],
	},
	{
		side = "server",
		name = "actors etc",
		source = [==[
Instance.new("Actor")
Instance.new("Configuration")
Instance.new("Camera")
Instance.new("WorldModel")
Instance.new("MeshPart")
Instance.new("Tool")
Instance.new("Animation").AnimationId = "rbxassetid://5"
Instance.new("UnionOperation")
]==],
	},
	{
		side = "server",
		name = "animation",
		source = [==[
local a = Instance.new("Animation")
a.AnimationId = "rbxassetid://507770239"
local t = player.Character.Humanoid.Animator:LoadAnimation(a)
t.Priority = Enum.AnimationPriority.Action
t.Looped = true
t:Play(0.1, 1, 1)
same(t.IsPlaying, true)
t:AdjustSpeed(2)
t:Stop()
task.wait(0.5)
for _, x in player.Character.Humanoid.Animator:GetPlayingAnimationTracks() do
	x:Stop()
end
]==],
	},
	{
		side = "server",
		name = "textservice filter",
		source = [==[
local r = game:GetService("TextService"):FilterStringAsync("hi", 1)
same(r:GetNonChatStringForBroadcastAsync(), "hi")
same(r:GetNonChatStringForUserAsync(1), "hi")
game:GetService("TextService")
	:FilterStringAsync("hi", 1, Enum.TextFilterContext.PublicChat)
	:GetChatForUserAsync(1)
]==],
	},
	{
		side = "server",
		name = "textchat",
		source = [==[
local T = game:GetService("TextChatService")
same(T.ChatVersion, Enum.ChatVersion.TextChatService)
local c = T:WaitForChild("TextChannels"):WaitForChild("RBXGeneral")
local s = c:WaitForChild("Ada")
same(s.UserId, 1)
s.CanSend = false
local ch = Instance.new("TextChannel", T.TextChannels)
ch.Name = "Staff"
ch:AddUserAsync(1)
ch.ShouldDeliverCallback = function()
	return true
end
local cmd = Instance.new("TextChatCommand", T)
cmd.PrimaryAlias = "/x"
cmd.SecondaryAlias = "/y"
cmd.Triggered:Connect(function(src, text) end)
cmd.AutocompleteVisible = false
]==],
	},
	{
		side = "server",
		name = "marketplace",
		source = [==[
local M = game:GetService("MarketplaceService")
same(M:UserOwnsGamePassAsync(1, 5), false)
M:PlayerOwnsAsset(player, 5)
M:PromptGamePassPurchase(player, 5)
M.PromptGamePassPurchaseFinished:Connect(function() end)
M.ProcessReceipt = function()
	return Enum.ProductPurchaseDecision.PurchaseGranted
end
]==],
	},
	{
		side = "server",
		name = "datastore meta",
		source = [==[
local s = game:GetService("DataStoreService"):GetDataStore("a", "scope")
local v = s:SetAsync("k", { a = 1 }, { 1 })
local x, info = s:GetAsync("k")
same(x.a, 1)
same(info:GetUserIds()[1], 1)
assert(info.Version and info.UpdatedTime)
s:UpdateAsync("k", function(o, i)
	return nil
end)
same(s:GetAsync("k").a, 1)
same(s:IncrementAsync("n", 2), 2)
local old = s:RemoveAsync("k")
same(old.a, 1)
same(s:GetAsync("k"), nil)
local keys = s:ListKeysAsync()
keys:GetCurrentPage()
local o = game:GetService("DataStoreService"):GetOrderedDataStore("o")
o:SetAsync("a", 5)
local p = o:GetSortedAsync(false, 10)
same(p:GetCurrentPage()[1].value, 5)
same(p.IsFinished, true)
]==],
	},
	{
		side = "server",
		name = "datastore copy on read",
		source = [==[
local s = game:GetService("DataStoreService"):GetDataStore("a")
local t = { list = { 1 } }
s:SetAsync("k", t)
t.list[1] = 9
same(s:GetAsync("k").list[1], 1)
local r = s:GetAsync("k")
r.list[1] = 7
same(s:GetAsync("k").list[1], 1)
]==],
	},
	{
		side = "server",
		name = "datastore numeric keys become strings",
		source = [==[
local s = game:GetService("DataStoreService"):GetDataStore("a")
s:SetAsync("k", { [12345] = true })
same(s:GetAsync("k")[12345], nil)
same(s:GetAsync("k")["12345"], true)
]==],
	},
	{
		side = "server",
		name = "messaging",
		source = [==[
local M = game:GetService("MessagingService")
local got
local c = M:SubscribeAsync("t", function(m)
	got = m
end)
M:PublishAsync("t", { a = 1 })
task.wait(1)
same(got.Data.a, 1)
assert(got.Sent)
c:Disconnect()
]==],
	},
	{
		side = "server",
		name = "teleport",
		source = [==[
local T = game:GetService("TeleportService")
local o = Instance.new("TeleportOptions")
o.ShouldReserveServer = true
o:SetTeleportData({ a = 1 })
T:TeleportAsync(5, { player }, o)
T.TeleportInitFailed:Connect(function() end)
]==],
	},
	{
		side = "server",
		name = "soundservice etc",
		source = [==[
game:GetService("SoundService").RespectFilteringEnabled = true
game:GetService("ReplicatedFirst"):GetChildren()
game:GetService("ServerStorage"):GetChildren()
game:GetService("StarterPlayer").StarterPlayerScripts:GetChildren()
local _ = game:GetService("StarterPlayer").CharacterWalkSpeed
game:GetService("LocalizationService"):GetCountryRegionForPlayerAsync(player)
game:GetService("PolicyService"):GetPolicyInfoForPlayerAsync(player)
game:GetService("GroupService"):GetGroupsAsync(1)
]==],
	},
	{
		side = "server",
		name = "game props",
		source = [==[
local _ =
	game.PlaceId,
	game.GameId,
	game.JobId,
	game.CreatorId,
	game.CreatorType,
	game.PlaceVersion,
	game.PrivateServerId,
	game.PrivateServerOwnerId,
	workspace.DistributedGameTime
same(game:IsLoaded(), true)
same(game.Name ~= nil, true)
]==],
	},
	{
		side = "server",
		name = "path queries",
		source = [==[
same(player.Character.Head:GetFullName(), "Workspace.Ada.Head")
same(player.Character.Head:FindFirstAncestorOfClass("Model"), player.Character)
same(player.Character.Head:FindFirstAncestorWhichIsA("Model"), player.Character)
]==],
	},
	{
		side = "server",
		name = "raycast",
		source = [==[
local p = Instance.new("Part", workspace)
p.Anchored = true
p.Size = Vector3.new(10, 1, 10)
p.Position = Vector3.new(50, 0, 50)
local rp = RaycastParams.new()
rp.FilterDescendantsInstances = { player.Character }
rp.FilterType = Enum.RaycastFilterType.Exclude
rp.IgnoreWater = true
rp.RespectCanCollide = true
local r = workspace:Raycast(Vector3.new(50, 10, 50), Vector3.new(0, -20, 0), rp)
same(r.Instance, p)
same(r.Normal, Vector3.yAxis)
assert(math.abs(r.Distance - 9.5) < 1e-3)
same(r.Material, Enum.Material.Plastic)
same(workspace:Raycast(Vector3.new(500, 10, 50), Vector3.new(0, -20, 0)), nil)
workspace:GetPartsInPart(p)
workspace:GetPartBoundsInBox(CFrame.new(), Vector3.one)
]==],
	},
	{
		side = "server",
		name = "replaced string library",
		source = [==[
same(("a,b"):split(",")[2], "b")
same(("%s"):format(workspace.Name), "Workspace")
same(`{player}`, "Ada")
same(string.format("%*", player), "Ada")
]==],
	},
	{
		side = "server",
		name = "task thread args",
		source = [==[
local t = coroutine.create(function(a)
	local b = coroutine.yield()
	return a, b
end)
task.spawn(t, 1)
task.delay(0.1, t, 2)
task.wait(0.2)
same(coroutine.status(t), "dead")
]==],
	},
	{
		side = "server",
		name = "cancel running parent",
		source = [==[
local t
t = task.spawn(function()
	task.wait(0.1)
	error("never")
end)
task.cancel(t)
task.cancel(t)
task.wait(0.2)
]==],
	},
	{
		side = "server",
		name = "coroutine wait inside wrap",
		source = [==[
local done = false
coroutine.wrap(function()
	task.wait(0.1)
	done = true
end)()
same(done, false)
task.wait(0.2)
same(done, true)
]==],
	},
	{
		side = "server",
		name = "task.wait returns time",
		source = [==[
local t = task.wait(0.5)
assert(t >= 0.5 and t < 0.55)
assert(task.wait() > 0)
]==],
	},
	{
		side = "server",
		name = "changed on defer sees latest",
		source = [==[
local v = Instance.new("IntValue")
local got = {}
v.Changed:Connect(function(x)
	table.insert(got, x)
end)
v.Value = 1
v.Value = 2
task.wait()
same(#got, 2)
]==],
	},
	{
		side = "server",
		name = "AncestryChanged/ChildAdded",
		source = [==[
local f = Instance.new("Folder", workspace)
local n = 0
f.ChildAdded:Connect(function(c)
	n += 1
end)
f.DescendantAdded:Connect(function()
	n += 10
end)
local g = Instance.new("Folder")
Instance.new("Folder", g)
g.Parent = f
task.wait()
same(n, 21)
]==],
	},
	{
		side = "server",
		name = "attr signal",
		source = [==[
local n = 0
player:GetAttributeChangedSignal("x"):Connect(function()
	n += 1
end)
player.AttributeChanged:Connect(function(k)
	same(k, "x")
	n += 1
end)
player:SetAttribute("x", 1)
player:SetAttribute("x", 1)
task.wait()
same(n, 2)
player:SetAttribute("x", nil)
same(player:GetAttribute("x"), nil)
same(next(player:GetAttributes()), nil)
]==],
	},
	{
		side = "server",
		name = "kick",
		source = [==[
player:Kick("bye")
task.wait(0.5)
same(player.Parent, nil)
same(#game.Players:GetPlayers(), 0)
]==],
	},
	{
		side = "server",
		name = "player leaves then fire",
		source = [==[
local r = Instance.new("RemoteEvent", game.ReplicatedStorage)
player:Kick("x")
task.wait(0.5)
r:FireClient(player, 1)
]==],
	},
	{
		side = "server",
		name = "scripts get script props",
		source = [==[
local s = game:GetService("ServerScriptService")
assert(s:FindFirstChild("Keystone"))
]==],
	},
	{
		side = "server",
		name = "random",
		source = [==[
local r = Random.new(5)
local a = r:NextInteger(1, 10)
assert(a >= 1 and a <= 10)
r:NextNumber()
r:NextNumber(1, 2)
r:Clone()
r:Shuffle({ 1, 2, 3 })
r:NextUnitVector()
same(Random.new(5):NextInteger(1, 1000), Random.new(5):NextInteger(1, 1000))
]==],
	},
	{
		side = "server",
		name = "unknown enum by value",
		source = [==[
same(Enum.KeyCode:FromValue(97), Enum.KeyCode.A)
same(Enum.KeyCode:FromName("zz"), nil)
assert(#Enum.Material:GetEnumItems() > 10)
assert(#Enum:GetEnums() > 100)
]==],
	},
	{
		side = "server",
		name = "weak key instance",
		source = [==[
local t = setmetatable({}, { __mode = "k" })
t[player] = 1
same(t[player], 1)
same(player == game.Players.Ada, true)
same(rawequal(player, game.Players.Ada), true)
]==],
	},
	{
		side = "server",
		name = "vector lib",
		source = [==[
local v = vector.create(1, 2, 3)
assert(vector.magnitude(v) > 3)
]==],
	},
	{
		side = "server",
		name = "isa hierarchy",
		source = [==[
same(Instance.new("Part"):IsA("BasePart"), true)
same(Instance.new("Part"):IsA("PVInstance"), true)
same(Instance.new("TextButton"):IsA("GuiButton"), true)
same(Instance.new("Part"):IsA("Object"), true)
]==],
	},
	{
		side = "server",
		name = "chat legacy",
		source = [==[
player.Chatted:Connect(function() end)
]==],
	},
	{
		side = "server",
		name = "shutdown bind",
		source = [==[
game:BindToClose(function(reason) end)
]==],
	},
	{
		side = "server",
		name = "int prop big",
		source = [==[
local f = Instance.new("Frame")
f.ZIndex = 1e12
f.LayoutOrder = -5.7
same(f.LayoutOrder, -5)
]==],
	},
	{
		side = "server",
		name = "reflection",
		source = [==[
local R = game:GetService("ReflectionService")
local mine = SecurityCapabilities.fromCurrent()
same(mine:Contains(Enum.SecurityCapability.Plugin), false)
same(mine:Contains(SecurityCapabilities.new()), true)
local own = R:GetPropertiesOfClass("Part", { ExcludeInherited = true })
same(own[1].Name, "Shape")
same(own[1].Type.EnumType, "PartType")
same(mine:Contains(own[1].Permits.Write), true)
assert(#R:GetPropertiesOfClass("Part") > 50)
same(R:GetPropertiesOfClass("Nope"), nil)
assert(#R:GetClasses() > 200)
same(R:GetClass("Part").Superclass, "FormFactorPart")
same(R:GetClass("Players").Permits.New, nil)
]==],
	},
	{
		side = "client",
		name = "runservice client",
		source = [==[
local R = game:GetService("RunService")
same(R:IsClient(), true)
same(R:IsServer(), false)
R.RenderStepped:Wait()
R.PreRender:Wait()
R.PreAnimation:Wait()
local n = 0
R:BindToRenderStep("a", Enum.RenderPriority.Camera.Value + 1, function(dt)
	n += 1
end)
task.wait(0.1)
R:UnbindFromRenderStep("a")
assert(n > 3)
]==],
	},
	{
		side = "client",
		name = "localplayer",
		source = [==[
local P = game:GetService("Players")
same(P.LocalPlayer, player)
player:GetMouse()
local _ =
	player.PlayerGui,
	player.PlayerScripts,
	player:WaitForChild("PlayerGui"),
	player:GetMouse().X,
	player:GetMouse().Hit,
	player:GetMouse().Target,
	player:GetMouse().UnitRay
player:GetMouse().Icon = ""
]==],
	},
	{
		side = "client",
		name = "uis",
		source = [==[
local U = game:GetService("UserInputService")
same(U.KeyboardEnabled, true)
same(U:GetFocusedTextBox(), nil)
same(U:IsKeyDown(Enum.KeyCode.A), false)
U:GetMouseLocation()
U:GetLastInputType()
U.LastInputTypeChanged:Connect(function() end)
U:GetStringForKeyCode(Enum.KeyCode.A)
U:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
U:GetKeysPressed()
U.MouseBehavior = Enum.MouseBehavior.LockCenter
U.MouseIconEnabled = false
U.WindowFocused:Connect(function() end)
U.TouchTap:Connect(function() end)
U:GetConnectedGamepads()
local _ = U.PreferredInput, U.OnScreenKeyboardVisible, U.OnScreenKeyboardSize, U.OnScreenKeyboardPosition
U:GetImageForKeyCode(Enum.KeyCode.ButtonA)
]==],
	},
	{
		side = "client",
		name = "camera",
		source = [==[
local c = workspace.CurrentCamera
same(c.ViewportSize.X, 1280)
c.CameraType = Enum.CameraType.Scriptable
c.CFrame = CFrame.new(0, 5, 0)
same(c.CFrame.Y, 5)
c.CameraSubject = player.Character.Humanoid
c.FieldOfView = 70
c:WorldToViewportPoint(Vector3.new(0, 5, -10))
c:ViewportPointToRay(1, 1)
c:ScreenPointToRay(1, 1)
local _ = c.Focus
c:GetPropertyChangedSignal("ViewportSize"):Connect(function() end)
c.MaxAxisFieldOfView = 5
]==],
	},
	{
		side = "client",
		name = "gui basics",
		source = [==[
local g = Instance.new("ScreenGui")
g.ResetOnSpawn = false
g.IgnoreGuiInset = true
g.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
g.DisplayOrder = 5
g.Parent = player.PlayerGui
local f = Instance.new("Frame", g)
f.Size = UDim2.fromScale(0.5, 0.5)
f.Position = UDim2.fromScale(0.5, 0.5)
f.AnchorPoint = Vector2.new(0.5, 0.5)
same(f.AbsoluteSize, Vector2.new(640, 360))
f:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() end)
f.MouseEnter:Connect(function() end)
f.InputBegan:Connect(function(i) end)
f:IsDescendantOf(player.PlayerGui)
player.PlayerGui:GetGuiObjectsAtPosition(640, 300)
]==],
	},
	{
		side = "client",
		name = "scroll clamp by automatic canvas",
		source = [==[
local s = Instance.new("ScrollingFrame", Instance.new("ScreenGui", player.PlayerGui))
s.Size = UDim2.fromOffset(100, 100)
s.CanvasSize = UDim2.new()
s.AutomaticCanvasSize = Enum.AutomaticSize.Y
s.ScrollBarThickness = 0
local f = Instance.new("Frame", s)
f.Size = UDim2.new(1, 0, 0, 300)
task.wait()
same(s.AbsoluteCanvasSize.Y, 300)
s.CanvasPosition = Vector2.new(0, 9999)
task.wait()
same(s.CanvasPosition.Y, 200)
]==],
	},
	{
		side = "client",
		name = "images",
		source = [==[
local i = Instance.new("ImageLabel")
i.Image = "rbxassetid://5"
i.ScaleType = Enum.ScaleType.Fit
i.ImageRectSize = Vector2.one
i.ImageRectOffset = Vector2.zero
i.SliceCenter = Rect.new(1, 1, 2, 2)
i.TileSize = UDim2.new()
i.ResampleMode = Enum.ResamplerMode.Pixelated
local _ = i.IsLoaded
local v = Instance.new("ViewportFrame")
v.Ambient = Color3.new()
local c = Instance.new("Camera")
v.CurrentCamera = c
]==],
	},
	{
		side = "client",
		name = "content provider",
		source = [==[
game:GetService("ContentProvider"):PreloadAsync({ Instance.new("ImageLabel") })
local _ = game:GetService("ContentProvider").RequestQueueSize
]==],
	},
	{
		side = "client",
		name = "startergui",
		source = [==[
local S = game:GetService("StarterGui")
S:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
same(S:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList), false)
S:SetCore("SendNotification", { Title = "a", Text = "b", Duration = 5 })
S:SetCore("ResetButtonCallback", false)
]==],
	},
	{
		side = "client",
		name = "thumbnail",
		source = [==[
local u, ready = game:GetService("Players")
	:GetUserThumbnailAsync(1, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
same(type(u), "string")
same(ready, true)
]==],
	},
	{
		side = "client",
		name = "text bounds",
		source = [==[
local p = Instance.new("GetTextBoundsParams")
p.Text = "hello"
p.Font = Font.fromEnum(Enum.Font.BuilderSans)
p.Size = 20
p.Width = math.huge
local v = game:GetService("TextService"):GetTextBoundsAsync(p)
assert(v.X > 10)
assert(
	game:GetService("TextService"):GetTextSize("hello", 20, Enum.Font.BuilderSans, Vector2.new(1000, 1000)).X
		> 10
)
]==],
	},
	{
		side = "client",
		name = "textchat client",
		source = [==[
local T = game:GetService("TextChatService")
local c = T.TextChannels.RBXGeneral
c:DisplaySystemMessage("hi")
T.OnIncomingMessage = function(m)
	local p = Instance.new("TextChatMessageProperties")
	p.PrefixText = "x"
	return p
end
T.MessageReceived:Connect(function() end)
T.SendingMessage:Connect(function() end)
T.ChatWindowConfiguration.Enabled = true
T.ChatInputBarConfiguration.TargetTextChannel = c
local _ = T.ChatInputBarConfiguration.TextBox
T.ChatInputBarConfiguration.AutocompleteEnabled = false
c:SendAsync("hello")
]==],
	},
	{
		side = "client",
		name = "haptic, vr",
		source = [==[
local _ = game:GetService("VRService").VREnabled
]==],
	},
	{
		side = "client",
		name = "collection of modifers",
		source = [==[
for _, n in
	{
		"UIAspectRatioConstraint",
		"UIGridLayout",
		"UITextSizeConstraint",
		"UIPageLayout",
		"UIDragDetector",
		"Path2D",
		"UIShadow",
		"UIListLayout",
	}
do
	Instance.new(n)
end
]==],
	},
	{
		side = "client",
		name = "local rig",
		source = [==[
local h = player.Character.Humanoid
h:ChangeState(Enum.HumanoidStateType.Physics)
h:Move(Vector3.one, true)
h.WalkSpeed = 50
same(h.WalkSpeed, 50)
h.MoveDirection:Dot(Vector3.one)
h.StateChanged:Connect(function() end)
player.Character.HumanoidRootPart.CFrame = CFrame.new(0, 50, 0)
player.CharacterAdded:Connect(function() end)
player.CameraMaxZoomDistance = 10
player.CameraMode = Enum.CameraMode.LockFirstPerson
player.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Invisicam
]==],
	},
	{
		side = "client",
		name = "selfkick",
		source = [==[
player:Kick("x")
]==],
	},
	{
		side = "client",
		name = "highlight in gui",
		source = [==[
local h = Instance.new("Highlight", player.PlayerGui)
h.Adornee = player.Character
h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
local b = Instance.new("BillboardGui", player.PlayerGui)
b.Adornee = player.Character.Head
b.AlwaysOnTop = true
b.StudsOffset = Vector3.new(0, 2, 0)
b.Size = UDim2.fromOffset(100, 20)
b.MaxDistance = 1000
Instance.new("TextLabel", b)
]==],
	},
	{
		side = "client",
		name = "box adornments",
		source = [==[
local b = Instance.new("BoxHandleAdornment", workspace)
b.Adornee = workspace
b.AlwaysOnTop = true
b.ZIndex = 1
b.Size = Vector3.one
Instance.new("LineHandleAdornment")
]==],
	},
	{
		side = "server",
		name = "spherecasts against faces, edges, corners and turned boxes",
		source = [==[
local function near(actual, expected)
	local gap = actual - expected
	gap = if type(gap) == "number" then math.abs(gap) else gap.Magnitude
	assert(gap < 1e-3, `got {actual}, expected {expected}`)
end
part.Anchored, part.Size, part.CFrame = true, Vector3.new(4, 4, 4), CFrame.new(100, 100, 100)
local function cast(from, radius, direction)
	return workspace:Spherecast(Vector3.new(100, 100, 100) + from, radius, direction)
end
local face = cast(Vector3.new(-10, 1, 0), 1, Vector3.xAxis * 20)
near(face.Distance, 7)
near(face.Position, Vector3.new(98, 101, 100))
near(face.Normal, -Vector3.xAxis)
same(face.Instance, part)
-- 0.6 above the edge: a radius of 1 touches it 0.8 early.
local edge = cast(Vector3.new(-10, 2.6, 0), 1, Vector3.xAxis * 20)
near(edge.Distance, 8 - 0.8)
near(edge.Position, Vector3.new(98, 102, 100))
near(edge.Normal, Vector3.new(-0.8, 0.6, 0))
local corner = cast(Vector3.new(-10, 2.6, 2.6), 1, Vector3.xAxis * 20)
near(corner.Distance, 8 - math.sqrt(1 - 0.72))
same(cast(Vector3.new(-10, 2.8, 2.8), 1, Vector3.xAxis * 20), nil)
same(cast(Vector3.new(-10, 0, 0), 1, Vector3.xAxis * 6.9), nil)
-- What it touches at first doesn't count.
same(cast(Vector3.new(-2.5, 0, 0), 1, Vector3.xAxis * 20), nil)
part.CFrame *= CFrame.Angles(0, math.rad(45), 0)
near(cast(Vector3.new(-10, 0, 0), 1, Vector3.xAxis * 20).Distance, 10 - 2 * math.sqrt(2) - 1)
local params = RaycastParams.new()
params:AddToFilter(part)
same(workspace:Spherecast(Vector3.new(90, 100, 100), 1, Vector3.xAxis * 20, params), nil)
]==],
	},
	{
		side = "client",
		name = "input actions",
		source = [==[
local context = Instance.new("InputContext", player)
local function add(kind, properties)
	local action = Instance.new("InputAction")
	action.Type = kind
	local binding = Instance.new("InputBinding")
	for name, value in properties do
		binding[name] = value
	end
	binding.Parent = action
	action.Parent = context
	return action, binding
end
local toggle, touch = add("Bool", { Type = Enum.InputBindingType.Scriptable })
local log = {}
toggle.Pressed:Connect(function() table.insert(log, "pressed") end)
toggle.Released:Connect(function() table.insert(log, "released") end)
same(toggle:GetState(), false)
touch:Fire(true)
touch:Fire(true)
same(toggle:GetState(), true)
task.wait()
same(table.concat(log, " "), "pressed")
toggle.Enabled = false
same(toggle:GetState(), false)
touch:Fire(true)
same(toggle:GetState(), false)
task.wait()
same(table.concat(log, " "), "pressed released")
local move, client = add("Direction2D", { Type = Enum.InputBindingType.Scriptable })
client:Fire(Vector2.new(1, 0))
same(move:GetState(), Vector2.new(1, 0))
context.Enabled = false
same(move:GetState(), Vector2.zero)
]==],
	},
	{
		side = "client",
		name = "legacy key name",
		source = [==[
same(Enum.KeyCode.Unknown.Value, 0)
same(Enum.KeyCode.Unknown, Enum.KeyCode:FromValue(0))
]==],
	},
}

--- Runs the source on a side of a fresh world. Returns what went wrong, or nil.
local function run(side: string, source: string): string?
	local world = Harness.new({ src = "Tests/Harness/Fixtures/App", name = "Keystone" })
	local storage = world:service("ReplicatedStorage")
	local env = world:env()
	env.Instance.new("RemoteEvent", storage).Name = "Remote"
	env.Instance.new("RemoteFunction", storage).Name = "Function"
	local client = world:bootClient(world:addPlayer({ Name = "Ada", UserId = 1 }))
	world:run(0.5)
	world:clearErrors()
	local target = if side == "server" then world else client
	local ok, problem = pcall(target.execute, target, SETUP[side] .. source)
	world:run(0.2)
	if not ok then
		return tostring(problem)
	end
	return if world.errors[1] then world.errors[1].message else nil
end

for side, text in WRONG do
	Harness.test(`mistakes on the {side} fail`, function()
		local missed = {}
		for line in text:gmatch("[^\n]+") do
			local problem = run(side, line)
			if not problem then
				table.insert(missed, line)
			elseif problem:find("syntax error", 1, true) or problem:find("not implemented", 1, true) then
				table.insert(missed, `{line} -- only {problem}`)
			end
		end
		assert(#missed == 0, "went unnoticed:\n" .. table.concat(missed, "\n"))
	end)
end

for _, entry in RIGHT do
	Harness.test(`{entry.name} ({entry.side})`, function()
		local problem = run(entry.side, entry.source)
		assert(not problem, problem)
	end)
end
Harness.finish()
