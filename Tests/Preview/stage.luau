--[[
	An empty screen of a harness client to put instances on, for Tests/Layout.spec.luau and gallery.luau.
]]

local Harness = require("../Harness")

export type Stage = {
	world: any,
	client: any,
	--- Creates an instance on the client, with properties and children.
	make: (className: string, props: { [string]: any }?, children: { any }?) -> any,
	--- Puts ScreenGuis on the screen, replacing the previous ones.
	show: (...any) -> (),
}

return function(viewport: any): Stage
	-- Only client scripts would run, and src/Shared has none.
	local world = Harness.new({ src = "src/Shared", viewport = viewport })
	local client = world:bootClient(world:addPlayer({ Name = "Viewer", UserId = 1 }))
	local new = client:env().Instance.new

	local function make(className: string, props: { [string]: any }?, children: { any }?): any
		local instance = new(className)
		for name, value in props or {} do
			instance[name] = value
		end
		for _, child in children or {} do
			child.Parent = instance
		end
		return instance
	end

	local function show(...: any)
		client:gui():ClearAllChildren()
		for _, gui in { ... } do
			gui.Parent = client:gui()
		end
	end

	return { world = world, client = client, make = make, show = show }
end
