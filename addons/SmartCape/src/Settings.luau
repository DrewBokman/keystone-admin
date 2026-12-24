--!strict
--[[
	Settings of the SmartCape add-on. Everything else about capes is up to the cape command.
]]

return {
	--- Turns the add-on off without taking it out. Players then get nothing of it, and capes are the plain
	--- ones that Keystone always has.
	Enabled = true,

	--- The number in the asset ID of the uploaded Cape.glb, or 0. Without it the server makes the mesh itself.
	--- That needs the Mesh / Image APIs, a switch in the settings of the experience. When neither works, the
	--- strips of the plain cape move like cloth instead. README.md has the steps.
	Mesh = 0,

	--- Keeps capes out of the legs of whoever wears them. Off, only the back and the angle hold them.
	Collisions = true,

	--- The most capes that move at once on a device. Weak devices move fewer by themselves.
	MostCapes = 40,
}
