--!strict
local App = script.Parent.Parent
local Counter = require(App.Shared.Counter)
local Menu = require(script.Parent.UI.Menu)

Counter.add(100)
Menu.start(App:WaitForChild("Push"), App:WaitForChild("Request"))
