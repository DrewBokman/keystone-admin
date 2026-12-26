--!strict
--- How each player has capes shown on their own screen, see Client/Capes. Without a choice their device decides.

local Choice = require("@Server/Services/Choice")

local CapeStyles = {}

--- What there is to choose from.
CapeStyles.Names = { "smooth", "simple" }

CapeStyles.Choice = Choice.New("capes", CapeStyles.Names)

return CapeStyles
