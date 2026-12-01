--!strict
-- Pure-Luau 2D campus footprint codec for StreamingEnabled-safe RescueMap replication.

export type Box2D = {
	name: string,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
}

export type Point2D = {
	x: number,
	z: number,
}

export type Payload = {
	buildings: { Box2D },
	field: Box2D?,
	spawn: Point2D?,
}

local MapFootprintCodec = {}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function normalizeBox(raw: any): Box2D?
	if type(raw) ~= "table" then
		return nil
	end
	if type(raw.name) ~= "string" then
		return nil
	end
	if
		not isFiniteNumber(raw.cx)
		or not isFiniteNumber(raw.cz)
		or not isFiniteNumber(raw.sx)
		or not isFiniteNumber(raw.sz)
	then
		return nil
	end
	return {
		name = raw.name,
		cx = raw.cx,
		cz = raw.cz,
		sx = raw.sx,
		sz = raw.sz,
	}
end

local function normalizePoint(raw: any): Point2D?
	if type(raw) ~= "table" then
		return nil
	end
	if not isFiniteNumber(raw.x) or not isFiniteNumber(raw.z) then
		return nil
	end
	return {
		x = raw.x,
		z = raw.z,
	}
end

function MapFootprintCodec.round2(n: number): number
	return math.floor(n * 100 + 0.5) / 100
end

function MapFootprintCodec.fromBounds(name: string, left: number, right: number, front: number, back: number): Box2D
	return {
		name = name,
		cx = MapFootprintCodec.round2((left + right) / 2),
		cz = MapFootprintCodec.round2((front + back) / 2),
		sx = MapFootprintCodec.round2(math.max(0.5, right - left)),
		sz = MapFootprintCodec.round2(math.max(0.5, back - front)),
	}
end

function MapFootprintCodec.normalizePayload(raw: any): Payload?
	if type(raw) ~= "table" or type(raw.buildings) ~= "table" then
		return nil
	end

	local count = #raw.buildings
	if count == 0 then
		return nil
	end

	local buildings: { Box2D } = {}
	for i = 1, count do
		local box = normalizeBox(raw.buildings[i])
		if box == nil then
			return nil
		end
		table.insert(buildings, box)
	end

	local field: Box2D? = nil
	if raw.field ~= nil then
		field = normalizeBox(raw.field)
		if field == nil then
			return nil
		end
	end

	local spawn: Point2D? = nil
	if raw.spawn ~= nil then
		spawn = normalizePoint(raw.spawn)
		if spawn == nil then
			return nil
		end
	end

	return {
		buildings = buildings,
		field = field,
		spawn = spawn,
	}
end

function MapFootprintCodec.computeExtent(payload: Payload, padding: number?): (number, number, number, number)
	local pad = if padding ~= nil then padding else 30
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge

	for _, box in ipairs(payload.buildings) do
		local halfX = box.sx * 0.5
		local halfZ = box.sz * 0.5
		minX = math.min(minX, box.cx - halfX)
		maxX = math.max(maxX, box.cx + halfX)
		minZ = math.min(minZ, box.cz - halfZ)
		maxZ = math.max(maxZ, box.cz + halfZ)
	end

	if payload.field ~= nil then
		local field = payload.field
		local halfX = field.sx * 0.5
		local halfZ = field.sz * 0.5
		minX = math.min(minX, field.cx - halfX)
		maxX = math.max(maxX, field.cx + halfX)
		minZ = math.min(minZ, field.cz - halfZ)
		maxZ = math.max(maxZ, field.cz + halfZ)
	end

	if payload.spawn ~= nil then
		local spawn = payload.spawn
		minX = math.min(minX, spawn.x)
		maxX = math.max(maxX, spawn.x)
		minZ = math.min(minZ, spawn.z)
		maxZ = math.max(maxZ, spawn.z)
	end

	if minX == math.huge then
		minX, maxX, minZ, maxZ = 0, 0, 0, 0
	end

	return minX - pad, maxX + pad, minZ - pad, maxZ + pad
end

return table.freeze(MapFootprintCodec)
