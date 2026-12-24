--!nocheck
-- The layout engine, or nil when Layout.luau is not there. Without it, sizes cannot be read.
local fs = require("@lune/fs")

if fs.isFile(debug.info(1, "s"):gsub("[^/]+$", "") .. "Layout.luau") then
	return require("./Layout")
end
return nil
