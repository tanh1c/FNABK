--!strict
-- Publishes compact 2D campus building footprints to ReplicatedStorage so StreamingEnabled clients can render RescueMap.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local MapBounds = require(sharedFolder:WaitForChild("MapBounds"))
local MapFootprintCodec = require(sharedFolder:WaitForChild("MapFootprintCodec"))

local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState", 10)
if not roundState then
	warn("[FNABK][MapFootprints] FNABKRoundState not found after 10s; skipping publish.")
	return
end

local campus = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
local buildingsFolder = if campus then campus:FindFirstChild("Buildings") else nil
if not campus or not buildingsFolder then
	warn("[FNABK][MapFootprints] Campus or Buildings folder not found; skipping publish.")
	return
end

local buildings: { MapFootprintCodec.Box2D } = {}
for _, building in ipairs(buildingsFolder:GetChildren()) do
	if building:IsA("Model") then
		local cf, size = building:GetBoundingBox()
		local left, right, front, back = MapBounds.project(cf, size)
		table.insert(buildings, MapFootprintCodec.fromBounds(building.Name, left, right, front, back))
	end
end

local fieldBox: MapFootprintCodec.Box2D? = nil
local fieldModel = campus:FindFirstChild("FootballField", true)
if fieldModel and fieldModel:IsA("Model") then
	local cf, size = fieldModel:GetBoundingBox()
	local left, right, front, back = MapBounds.project(cf, size)
	fieldBox = MapFootprintCodec.fromBounds("FootballField", left, right, front, back)
end

local graybox = Workspace:FindFirstChild("FNABKGraybox") or Workspace:WaitForChild("FNABKGraybox", 5)
local playerSpawn = if graybox
	then (graybox:FindFirstChild("PlayerSpawn") or graybox:WaitForChild("PlayerSpawn", 5))
	else nil
local spawnPoint: MapFootprintCodec.Point2D? = nil
if playerSpawn and playerSpawn:IsA("BasePart") then
	spawnPoint = {
		x = MapFootprintCodec.round2(playerSpawn.Position.X),
		z = MapFootprintCodec.round2(playerSpawn.Position.Z),
	}
end

local payload: MapFootprintCodec.Payload = {
	buildings = buildings,
	field = fieldBox,
	spawn = spawnPoint,
}

local existing = roundState:FindFirstChild("CampusFootprints")
local footprintValue: StringValue
if existing and existing:IsA("StringValue") then
	footprintValue = existing
else
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("StringValue")
	created.Name = "CampusFootprints"
	created.Parent = roundState
	footprintValue = created
end

footprintValue.Value = HttpService:JSONEncode(payload)

print(
	string.format(
		"[FNABK][MapFootprints] Published %d building footprints (field=%s, spawn=%s).",
		#buildings,
		tostring(fieldBox ~= nil),
		tostring(spawnPoint ~= nil)
	)
)
