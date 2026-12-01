--!strict
-- Objective map; positions are supplied by the server.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local MapBounds = require(shared:WaitForChild("MapBounds"))
local MapFootprintCodec = require(shared:WaitForChild("MapFootprintCodec"))
local UITheme = require(shared:WaitForChild("UITheme"))
local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local objectives = roundState:WaitForChild("RescueObjectives")

local gui = UITheme.createScreenGui("FNABKRescueMap", 20)

local panel = Instance.new("Frame")
panel.Name = "MapPanel"
panel.Size = UDim2.fromOffset(600, 460)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Visible = false
UITheme.stylePanel(panel, UITheme.Colors.Surface, 12)
local panelLimit = Instance.new("UISizeConstraint")
panelLimit.MaxSize = Vector2.new(600, 460)
panelLimit.MinSize = Vector2.new(320, 260)
panelLimit.Parent = panel
panel.Parent = gui

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, -110, 0, 32)
title.Position = UDim2.fromOffset(0, 0)
title.BackgroundTransparency = 1
title.Text = "CAMPUS OBJECTIVES"
title.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(title, 17, UITheme.Colors.TextPrimary)
title.Parent = panel

local closeButton = UITheme.createButton(
	panel,
	"CloseMap",
	"CLOSE [M]",
	UDim2.fromOffset(100, 30),
	UDim2.new(1, 0, 0, 0),
	Vector2.new(1, 0),
	UITheme.Colors.Danger
)
closeButton.Activated:Connect(function()
	panel.Visible = false
end)

local mapArea = Instance.new("Frame")
mapArea.Name = "MapArea"
mapArea.Position = UDim2.fromOffset(0, 40)
mapArea.Size = UDim2.new(1, 0, 1, -40)
mapArea.BackgroundTransparency = 1
mapArea.Parent = panel

local map = Instance.new("Frame")
map.Name = "MapCanvas"
map.AnchorPoint = Vector2.new(0.5, 0.5)
map.Position = UDim2.fromScale(0.5, 0.5)
map.Size = UDim2.fromScale(1, 1)
UITheme.stylePanel(map, UITheme.Colors.SurfaceAlt)
map.BackgroundTransparency = 0.05
map.Parent = mapArea

type BuildingRecord = {
	name: string,
	pos: Vector3,
	size: Vector3,
}

local function decodeFootprints(rawJson: string): MapFootprintCodec.Payload?
	if rawJson == "" then
		return nil
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(rawJson)
	end)
	if not ok then
		return nil
	end
	return MapFootprintCodec.normalizePayload(decoded)
end

local function waitForServerPayload(): MapFootprintCodec.Payload?
	local footprintsValue = roundState:WaitForChild("CampusFootprints", 4)
	if not footprintsValue or not footprintsValue:IsA("StringValue") then
		return nil
	end
	local decoded = decodeFootprints(footprintsValue.Value)
	if decoded then
		return decoded
	end
	local deadline = os.clock() + 2
	while footprintsValue.Value == "" and os.clock() < deadline do
		task.wait(0.1)
	end
	return decodeFootprints(footprintsValue.Value)
end

local records: { BuildingRecord } = {}
local fieldBounds: { pos: Vector3, size: Vector3 }? = nil
local spawnPos: Vector3? = nil
local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge

local serverPayload = waitForServerPayload()
if serverPayload then
	for _, box in ipairs(serverPayload.buildings) do
		table.insert(records, {
			name = box.name,
			pos = Vector3.new(box.cx, 0, box.cz),
			size = Vector3.new(box.sx, 0, box.sz),
		})
	end
	if serverPayload.field then
		fieldBounds = {
			pos = Vector3.new(serverPayload.field.cx, 0, serverPayload.field.cz),
			size = Vector3.new(serverPayload.field.sx, 0, serverPayload.field.sz),
		}
	end
	if serverPayload.spawn then
		spawnPos = Vector3.new(serverPayload.spawn.x, 0, serverPayload.spawn.z)
	end
	minX, maxX, minZ, maxZ = MapFootprintCodec.computeExtent(serverPayload, 30)
else
	local campus = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local buildings = if campus then campus:FindFirstChild("Buildings") else nil
	if buildings then
		for _, building in ipairs(buildings:GetChildren()) do
			if building:IsA("Model") then
				local cf, size = building:GetBoundingBox()
				local left, right, front, back = MapBounds.project(cf, size)
				table.insert(records, {
					name = building.Name,
					pos = Vector3.new((left + right) / 2, 0, (front + back) / 2),
					size = Vector3.new(right - left, 0, back - front),
				})
				minX, maxX = math.min(minX, left), math.max(maxX, right)
				minZ, maxZ = math.min(minZ, front), math.max(maxZ, back)
			end
		end
	end
	local graybox = Workspace:FindFirstChild("FNABKGraybox")
	local playerSpawn = graybox and graybox:FindFirstChild("PlayerSpawn")
	if playerSpawn and playerSpawn:IsA("BasePart") then
		spawnPos = playerSpawn.Position
		minX, maxX = math.min(minX, playerSpawn.Position.X), math.max(maxX, playerSpawn.Position.X)
		minZ, maxZ = math.min(minZ, playerSpawn.Position.Z), math.max(maxZ, playerSpawn.Position.Z)
	end
	local fieldModel = if campus then campus:FindFirstChild("FootballField", true) else nil
	if fieldModel and fieldModel:IsA("Model") then
		local cf, size = fieldModel:GetBoundingBox()
		local left, right, front, back = MapBounds.project(cf, size)
		fieldBounds = {
			pos = Vector3.new((left + right) / 2, 0, (front + back) / 2),
			size = Vector3.new(right - left, 0, back - front),
		}
		minX, maxX = math.min(minX, left), math.max(maxX, right)
		minZ, maxZ = math.min(minZ, front), math.max(maxZ, back)
	end
	if minX == math.huge then
		minX, maxX, minZ, maxZ = -100, 100, -100, 100
	end
	minX -= 30
	maxX += 30
	minZ -= 30
	maxZ += 30
end
local width, depth = math.max(1, maxX - minX), math.max(1, maxZ - minZ)

local aspect = Instance.new("UIAspectRatioConstraint")
aspect.AspectRatio = width / depth
aspect.AspectType = Enum.AspectType.FitWithinMaxSize
aspect.DominantAxis = Enum.DominantAxis.Width
aspect.Parent = map

local function position(p: Vector3): UDim2
	return UDim2.fromScale((p.X - minX) / width, (p.Z - minZ) / depth)
end

local playerMarker = Instance.new("TextLabel")
playerMarker.Name = "PlayerMarker"
playerMarker.AnchorPoint = Vector2.new(0.5, 0.5)
playerMarker.Size = UDim2.fromOffset(42, 22)
playerMarker.Text = "YOU"
playerMarker.ZIndex = 4
playerMarker.Visible = false
UITheme.stylePanel(playerMarker, UITheme.Colors.Accent)
playerMarker.BackgroundTransparency = 0
UITheme.styleText(playerMarker, 12, UITheme.Colors.TextPrimary)
playerMarker.Parent = map

RunService.RenderStepped:Connect(function()
	if not panel.Visible then
		return
	end
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		playerMarker.Visible = false
		return
	end
	local projected = position(root.Position)
	playerMarker.Position = UDim2.fromScale(math.clamp(projected.X.Scale, 0, 1), math.clamp(projected.Y.Scale, 0, 1))
	playerMarker.Text = if projected.X.Scale < 0
			or projected.X.Scale > 1
			or projected.Y.Scale < 0
			or projected.Y.Scale > 1
		then "EDGE"
		else "YOU"
	playerMarker.Visible = true
end)

if fieldBounds then
	local helipad = Instance.new("TextLabel")
	helipad.Name = "HelipadZone"
	helipad.AnchorPoint = Vector2.new(0.5, 0.5)
	helipad.Position = position(fieldBounds.pos)
	helipad.Size = UDim2.fromScale((fieldBounds.size.X * 0.62) / width, (fieldBounds.size.Z * 0.62) / depth)
	helipad.ZIndex = 1
	helipad.BackgroundColor3 = Color3.fromRGB(45, 92, 66)
	helipad.BackgroundTransparency = 0.25
	helipad.BorderSizePixel = 0
	helipad.Text = "HELIPAD"
	UITheme.styleText(helipad, 11, UITheme.Colors.TextMuted)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = helipad
	helipad.Parent = map
end

if spawnPos then
	local gateBadge = Instance.new("TextLabel")
	gateBadge.Name = "Gate1Landmark"
	gateBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	gateBadge.Position = position(spawnPos) + UDim2.fromOffset(0, 18)
	gateBadge.Size = UDim2.fromOffset(64, 20)
	gateBadge.ZIndex = 3
	gateBadge.Text = "GATE 1"
	UITheme.stylePanel(gateBadge, Color3.fromRGB(42, 74, 110), 2)
	UITheme.styleText(gateBadge, 11, UITheme.Colors.TextPrimary)
	gateBadge.Parent = map
end

local buildingBlocks: { [string]: TextLabel } = {}
for _, b in ipairs(records) do
	local block = Instance.new("TextLabel")
	block.AnchorPoint = Vector2.new(0.5, 0.5)
	block.Position = position(b.pos)
	block.Size = UDim2.fromScale(b.size.X / width, b.size.Z / depth)
	block.ZIndex = 2
	block.BackgroundColor3 = Color3.fromRGB(58, 79, 98)
	block.BorderSizePixel = 0
	block.Text = b.name
	UITheme.styleText(block, 12, UITheme.Colors.TextMuted)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 3)
	corner.Parent = block
	block.Parent = map
	buildingBlocks[b.name] = block
end

local activeBaseValue = roundState:FindFirstChild("ActiveBase")
if activeBaseValue and activeBaseValue:IsA("StringValue") then
	local function refreshActiveBase()
		for name, block in pairs(buildingBlocks) do
			local isActive = activeBaseValue.Value == name
			block.BackgroundColor3 = if isActive then UITheme.Colors.Accent else Color3.fromRGB(58, 79, 98)
			block.Text = if isActive then "★ " .. name else name
			block.TextColor3 = if isActive then UITheme.Colors.TextPrimary else UITheme.Colors.TextMuted
		end
	end
	activeBaseValue.Changed:Connect(refreshActiveBase)
	refreshActiveBase()
end

local flags: { [string]: BoolValue } = {
	Power = objectives:WaitForChild("Power") :: BoolValue,
	Frequency = objectives:WaitForChild("Frequency") :: BoolValue,
	Transmitter = objectives:WaitForChild("Transmitter") :: BoolValue,
}
local sent = objectives:WaitForChild("SignalSent") :: BoolValue
for _, name in ipairs({ "Power", "Frequency", "Transmitter" }) do
	local flag = flags[name]
	local marker = Instance.new("TextLabel")
	marker.Name = name .. "Marker"
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Size = UDim2.fromOffset(112, 28)
	marker.ZIndex = 3
	UITheme.stylePanel(marker, UITheme.Colors.Warning, 2)
	marker.BackgroundTransparency = 0.08
	UITheme.styleText(marker, 11, UITheme.Colors.TextPrimary)
	marker.Parent = map
	local function refresh()
		local point = flag:GetAttribute("Position")
		marker.Visible = typeof(point) == "Vector3"
		if typeof(point) == "Vector3" then
			marker.Position = position(point) + UDim2.fromOffset(0, -18)
		end
		local signalReady = name == "Transmitter"
			and flags.Power.Value
			and flags.Frequency.Value
			and flags.Transmitter.Value
			and not sent.Value
		local status = if signalReady then "SEND SIGNAL [G]" elseif flag.Value then name .. " ✓" else name .. " !"
		marker.Text = status
			.. "\n"
			.. tostring(flag:GetAttribute("Building") or "...")
			.. " · "
			.. tostring(flag:GetAttribute("Floor") or "...")
		marker.BackgroundColor3 = if flag.Value and not signalReady then UITheme.Colors.Accent else UITheme.Colors.Warning
	end
	for _, value in pairs(flags) do
		value.Changed:Connect(refresh)
	end
	sent.Changed:Connect(refresh)
	for _, attribute in ipairs({ "Position", "Building", "Floor" }) do
		flag:GetAttributeChangedSignal(attribute):Connect(refresh)
	end
	refresh()
end

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.M then
		panel.Visible = not panel.Visible
	end
end)

local localPlayer = Players.LocalPlayer
localPlayer:GetAttributeChangedSignal("FNABKToggleMap"):Connect(function()
	if localPlayer:GetAttribute("FNABKToggleMap") == true then
		localPlayer:SetAttribute("FNABKToggleMap", false)
		panel.Visible = not panel.Visible
	end
end)
