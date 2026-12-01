local HttpService = game:GetService("HttpService")
local MapFootprintCodec = require(game.ReplicatedStorage.FNABKShared.MapFootprintCodec)

-- fromBounds + round2 + minimum 0.5 extent clamp
local b1 = MapFootprintCodec.fromBounds("A1", 10.124, 30.376, -15.004, 5.004)
assert(b1.name == "A1")
assert(b1.cx == 20.25)
assert(b1.cz == -5)
assert(b1.sx == 20.25)
assert(b1.sz == 20.01)

local tiny = MapFootprintCodec.fromBounds("Tiny", 4, 4.1, -2, -2)
assert(tiny.sx == 0.5 and tiny.sz == 0.5)

-- JSON round-trip
local payload = {
	buildings = { b1, MapFootprintCodec.fromBounds("B4", -40, -20, 10, 30) },
	field = MapFootprintCodec.fromBounds("FootballField", 50, 90, -30, 10),
	spawn = { x = -50.25, z = 42.5 },
}
local encoded = HttpService:JSONEncode(payload)
local decoded = HttpService:JSONDecode(encoded)
local normalized = MapFootprintCodec.normalizePayload(decoded)
assert(normalized ~= nil, "expected valid normalized payload")
assert(#normalized.buildings == 2)
assert(normalized.buildings[1].name == "A1")
assert(normalized.buildings[2].name == "B4")
assert(normalized.field ~= nil and normalized.field.name == "FootballField")
assert(normalized.spawn ~= nil and normalized.spawn.x == -50.25 and normalized.spawn.z == 42.5)

-- computeExtent with padding 30
local minX, maxX, minZ, maxZ = MapFootprintCodec.computeExtent(normalized, 30)
assert(math.abs(minX - (-50.25 - 30)) < 1e-4)
assert(math.abs(maxX - (90 + 30)) < 1e-4)
assert(math.abs(minZ - (-30 - 30)) < 1e-4)
assert(math.abs(maxZ - (42.5 + 30)) < 1e-4)

-- Rejection of malformed and empty inputs
assert(MapFootprintCodec.normalizePayload(nil) == nil)
assert(MapFootprintCodec.normalizePayload("bad") == nil)
assert(MapFootprintCodec.normalizePayload({}) == nil)
assert(MapFootprintCodec.normalizePayload({ buildings = {} }) == nil)
assert(MapFootprintCodec.normalizePayload({ buildings = { { name = 123, cx = 0, cz = 0, sx = 1, sz = 1 } } }) == nil)
assert(MapFootprintCodec.normalizePayload({ buildings = { { name = "A1", cx = 0 / 0, cz = 0, sx = 1, sz = 1 } } }) == nil)
assert(MapFootprintCodec.normalizePayload({ buildings = { b1 }, field = "bad" }) == nil)
assert(MapFootprintCodec.normalizePayload({ buildings = { b1 }, spawn = { x = 1 } }) == nil)

print("MapFootprintCodec check passed")
