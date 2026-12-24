--!strict
local Counter = require(script.Parent.Parent:WaitForChild("Counter"))

Counter.Value += 1
script:SetAttribute("Count", Counter.Value)
script:SetAttribute("Actor", if script:GetActor() then script:GetActor().Name else "none")
