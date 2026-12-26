--!strict
-- What "@Client" and the others mean in every require of Keystone. Paths are from the folder that this file is in. Players'
-- devices get it with their modules.
return {
	luau = {
		aliases = {
			Client = "./Client",
			Features = "./Features",
			Server = "./Server",
			Shared = "./Shared",
		},
	},
}
