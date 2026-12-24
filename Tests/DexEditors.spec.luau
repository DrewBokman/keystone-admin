-- Run with `lune run Tests/DexEditors.spec.luau` from the repository root.
-- Checks the parts of Dex's editors that don't need Roblox.
local Sequence = require("../src/Server/Dex/Dex_Client/main_NewDex/Core/Sequence")

-- Sequence
local points =
	Sequence.normalize({ { Time = 0.8, Value = 3 }, { Time = 0.1, Value = 1 }, { Time = 0.5, Value = 2 } })
assert(points[1].Value == 1 and points[2].Value == 2 and points[3].Value == 3, "sorted")
assert(points[1].Time == 0 and points[3].Time == 1, "starts at 0 and ends at 1")

local original = points[2].Time
local moved = Sequence.update(points, 2, { Time = 5 })
assert(
	moved[2].Time == 1 and points[2].Time == original,
	"limited by its neighbor, and the original is unchanged"
)
assert(Sequence.update(points, 1, { Time = 0.5 })[1].Time == 0, "the first can't be moved")
assert(Sequence.update(points, 3, { Time = 0.5 })[3].Time == 1, "the last can't be moved")

local added, index = Sequence.add(points, { Time = 0.7, Value = 9 })
assert(index == 3 and added[3].Value == 9 and #added == 4 and #points == 3, "added in order")
added, index = Sequence.add(points, { Time = 0, Value = 9 })
assert(index == 2 and added[1].Value == 1, "never added before the first")
added, index = Sequence.add(points, { Time = 1, Value = 9 })
assert(index == 3 and added[4].Value == 3 and added[4].Time == 1, "never added after the last")

local full = points
for position = 1, 30 do
	full = Sequence.add(full, { Time = position / 31, Value = position }) or full
end
assert(#full == Sequence.MAX_POINTS, "limited in number")
for position = 2, #full do
	assert(full[position].Time >= full[position - 1].Time, "times never decrease")
end

assert(Sequence.remove(points, 1) == points and Sequence.remove(points, 3) == points, "ends can't be removed")
assert(#Sequence.remove(points, 2) == 2, "others can be removed")

print("Dex editor checks passed")
