--!strict
--- An add-on that waits before it adds something, which it should not. For Standard.spec.luau.
return {
	Start = function(replicated: Instance)
		task.wait(5)
		local folder = Instance.new("Folder")
		folder.Name = "Slow"
		folder.Parent = replicated
	end,
}
