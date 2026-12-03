--!strict
-- Bottom-right Night Watch tactical Minimap (DisplayOrder = 8, SURV-06 zero-spoiler).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local MapBounds = require(shared:WaitForChild("MapBounds"))
local MapFootprintCodec = require(shared:WaitForChild("MapFootprintCodec"))
local UITheme = require(shared:WaitForChild("UITheme"))

local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local objectives = roundState:WaitForChild("RescueObjectives")

local VIEW_RADIUS = 220
local VIEW_DIAMETER = VIEW_RADIUS * 2
local PERIMETER_CLAMP = 0.44

local TEAMMATE_COLORS: { Color3 } = {
	Color3.fromRGB(88, 196, 255), -- Sky
	Color3.fromRGB(110, 235, 175), -- Mint
	Color3.fromRGB(255, 206, 92), -- Gold
}

local gui = UITheme.createScreenGui("FNABKMinimap", 8)

local minimapCard = Instance.new("Frame")
minimapCard.Name = "MinimapCard"
minimapCard.Size = UDim2.fromOffset(210, 196)
minimapCard.AnchorPoint = Vector2.new(1, 1)
minimapCard.Position = UDim2.new(1, -12, 1, -16)
minimapCard.Visible = true
UITheme.stylePanel(minimapCard, UITheme.Colors.Surface, 6)
UITheme.addCornerBrackets(minimapCard, UITheme.Colors.Accent, 7)
minimapCard.Parent = gui

localPlayer:SetAttribute("FNABKMinimapVisible", true)

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 22)
topBar.Position = UDim2.fromOffset(0, 0)
topBar.BackgroundTransparency = 1
topBar.Parent = minimapCard

local radarIcon = UITheme.createIcon(topBar, "Radar", 13, UITheme.Colors.AccentGlow)
radarIcon.Position = UDim2.fromOffset(0, 4)

local headerLabel = Instance.new("TextLabel")
headerLabel.Name = "Header"
headerLabel.Position = UDim2.fromOffset(17, 0)
headerLabel.Size = UDim2.new(1, -76, 1, 0)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "RADAR [N]"
headerLabel.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(headerLabel, 11, UITheme.Colors.TextMuted)
headerLabel.Parent = topBar

local mapButton = UITheme.createButton(
	topBar,
	"MapButton",
	"MAP [M]",
	UDim2.fromOffset(56, 20),
	UDim2.new(1, 0, 0, 1),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)
UITheme.styleText(mapButton, 10, UITheme.Colors.AccentGlow)
mapButton.Activated:Connect(function()
	localPlayer:SetAttribute("FNABKToggleMap", true)
end)

local viewport = Instance.new("Frame")
viewport.Name = "Viewport"
viewport.Size = UDim2.new(1, 0, 1, -26)
viewport.Position = UDim2.fromOffset(0, 26)
viewport.ClipsDescendants = true
viewport.BackgroundColor3 = Color3.fromRGB(10, 19, 28)
viewport.BorderSizePixel = 0
viewport.Parent = minimapCard

local viewportCorner = Instance.new("UICorner")
viewportCorner.CornerRadius = UDim.new(0, 4)
viewportCorner.Parent = viewport

local viewportStroke = Instance.new("UIStroke")
viewportStroke.Color = UITheme.Colors.Accent
viewportStroke.Transparency = 0.78
viewportStroke.Thickness = 1
viewportStroke.Parent = viewport

local hCrosshair = Instance.new("Frame")
hCrosshair.Name = "CrosshairH"
hCrosshair.AnchorPoint = Vector2.new(0.5, 0.5)
hCrosshair.Position = UDim2.fromScale(0.5, 0.5)
hCrosshair.Size = UDim2.new(1, 0, 0, 1)
hCrosshair.BackgroundColor3 = UITheme.Colors.Accent
hCrosshair.BackgroundTransparency = 0.86
hCrosshair.BorderSizePixel = 0
hCrosshair.ZIndex = 1
hCrosshair.Parent = viewport

local vCrosshair = Instance.new("Frame")
vCrosshair.Name = "CrosshairV"
vCrosshair.AnchorPoint = Vector2.new(0.5, 0.5)
vCrosshair.Position = UDim2.fromScale(0.5, 0.5)
vCrosshair.Size = UDim2.new(0, 1, 1, 0)
vCrosshair.BackgroundColor3 = UITheme.Colors.Accent
vCrosshair.BackgroundTransparency = 0.86
vCrosshair.BorderSizePixel = 0
vCrosshair.ZIndex = 1
vCrosshair.Parent = viewport

local playerArrow = Instance.new("TextLabel")
playerArrow.Name = "LocalPlayerArrow"
playerArrow.AnchorPoint = Vector2.new(0.5, 0.5)
playerArrow.Position = UDim2.fromScale(0.5, 0.5)
playerArrow.Size = UDim2.fromOffset(18, 18)
playerArrow.BackgroundTransparency = 1
playerArrow.Text = "▲"
playerArrow.ZIndex = 6
UITheme.styleText(playerArrow, 14, UITheme.Colors.AccentGlow)
playerArrow.Parent = viewport

type WorldRectEntry = {
	frame: GuiObject,
	x: number,
	z: number,
	sx: number,
	sz: number,
	name: string,
}

type WorldPointEntry = {
	frame: GuiObject,
	x: number,
	z: number,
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

local buildingsList: { WorldRectEntry } = {}
local fieldEntry: WorldRectEntry? = nil
local gateEntry: WorldPointEntry? = nil

local function buildCampusFromPayload(payload: MapFootprintCodec.Payload)
	for _, box in ipairs(payload.buildings) do
		local block = Instance.new("Frame")
		block.Name = "Bldg_" .. box.name
		block.AnchorPoint = Vector2.new(0.5, 0.5)
		block.Size = UDim2.fromScale(box.sx / VIEW_DIAMETER, box.sz / VIEW_DIAMETER)
		block.BackgroundColor3 = Color3.fromRGB(48, 68, 88)
		block.BackgroundTransparency = 0.15
		block.BorderSizePixel = 0
		block.ZIndex = 2
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 2)
		corner.Parent = block
		block.Parent = viewport
		table.insert(buildingsList, {
			frame = block,
			x = box.cx,
			z = box.cz,
			sx = box.sx,
			sz = box.sz,
			name = box.name,
		})
	end

	if payload.field then
		local helipad = Instance.new("TextLabel")
		helipad.Name = "HelipadZone"
		helipad.AnchorPoint = Vector2.new(0.5, 0.5)
		helipad.Size = UDim2.fromScale((payload.field.sx * 0.62) / VIEW_DIAMETER, (payload.field.sz * 0.62) / VIEW_DIAMETER)
		helipad.BackgroundColor3 = Color3.fromRGB(45, 92, 66)
		helipad.BackgroundTransparency = 0.25
		helipad.BorderSizePixel = 0
		helipad.Text = "HELIPAD"
		helipad.ZIndex = 2
		UITheme.styleText(helipad, 9, UITheme.Colors.TextMuted)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 3)
		corner.Parent = helipad
		helipad.Parent = viewport
		fieldEntry = {
			frame = helipad,
			x = payload.field.cx,
			z = payload.field.cz,
			sx = payload.field.sx,
			sz = payload.field.sz,
			name = "HELIPAD",
		}
	end

	if payload.spawn then
		local gateBadge = Instance.new("TextLabel")
		gateBadge.Name = "Gate1Landmark"
		gateBadge.AnchorPoint = Vector2.new(0.5, 0.5)
		gateBadge.Size = UDim2.fromOffset(42, 14)
		gateBadge.Text = "GATE 1"
		gateBadge.ZIndex = 3
		UITheme.stylePanel(gateBadge, Color3.fromRGB(42, 74, 110), 1)
		UITheme.styleText(gateBadge, 8, UITheme.Colors.TextPrimary)
		gateBadge.Parent = viewport
		gateEntry = {
			frame = gateBadge,
			x = payload.spawn.x,
			z = payload.spawn.z,
		}
	end
end

local serverPayload = waitForServerPayload()
if serverPayload then
	buildCampusFromPayload(serverPayload)
else
	local fallbackBuildings: { MapFootprintCodec.Box2D } = {}
	local campus = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local buildingsFolder = if campus then campus:FindFirstChild("Buildings") else nil
	if buildingsFolder then
		for _, building in ipairs(buildingsFolder:GetChildren()) do
			if building:IsA("Model") then
				local cf, size = building:GetBoundingBox()
				local left, right, front, back = MapBounds.project(cf, size)
				table.insert(fallbackBuildings, MapFootprintCodec.fromBounds(building.Name, left, right, front, back))
			end
		end
	end
	local fallbackField: MapFootprintCodec.Box2D? = nil
	local fieldModel = if campus then campus:FindFirstChild("FootballField", true) else nil
	if fieldModel and fieldModel:IsA("Model") then
		local cf, size = fieldModel:GetBoundingBox()
		local left, right, front, back = MapBounds.project(cf, size)
		fallbackField = MapFootprintCodec.fromBounds("FootballField", left, right, front, back)
	end
	local fallbackSpawn: MapFootprintCodec.Point2D? = nil
	local graybox = Workspace:FindFirstChild("FNABKGraybox")
	local playerSpawn = if graybox then graybox:FindFirstChild("PlayerSpawn") else nil
	if playerSpawn and playerSpawn:IsA("BasePart") then
		fallbackSpawn = { x = playerSpawn.Position.X, z = playerSpawn.Position.Z }
	end
	buildCampusFromPayload({
		buildings = fallbackBuildings,
		field = fallbackField,
		spawn = fallbackSpawn,
	})
end

local activeBaseValue = roundState:FindFirstChild("ActiveBase")
if activeBaseValue and activeBaseValue:IsA("StringValue") then
	local function refreshActiveBase()
		for _, entry in ipairs(buildingsList) do
			local isActive = activeBaseValue.Value == entry.name
			entry.frame.BackgroundColor3 = if isActive then UITheme.Colors.Accent else Color3.fromRGB(48, 68, 88)
			entry.frame.BackgroundTransparency = if isActive then 0.05 else 0.15
		end
	end
	activeBaseValue.Changed:Connect(refreshActiveBase)
	refreshActiveBase()
end

type ObjectiveDotEntry = {
	dot: Frame,
	flag: BoolValue,
	pos: Vector3?,
}

local flags: { [string]: BoolValue } = {
	Power = objectives:WaitForChild("Power") :: BoolValue,
	Frequency = objectives:WaitForChild("Frequency") :: BoolValue,
	Transmitter = objectives:WaitForChild("Transmitter") :: BoolValue,
}
local signalSent = objectives:WaitForChild("SignalSent") :: BoolValue
local objectiveDots: { ObjectiveDotEntry } = {}

for _, name in ipairs({ "Power", "Frequency", "Transmitter" }) do
	local flag = flags[name]
	local dot = Instance.new("Frame")
	dot.Name = name .. "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(8, 8)
	dot.BackgroundColor3 = UITheme.Colors.Warning
	dot.BorderSizePixel = 0
	dot.ZIndex = 4
	dot.Visible = false
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot
	local dotStroke = Instance.new("UIStroke")
	dotStroke.Color = Color3.fromRGB(8, 14, 22)
	dotStroke.Thickness = 1
	dotStroke.Parent = dot
	dot.Parent = viewport

	local entry: ObjectiveDotEntry = {
		dot = dot,
		flag = flag,
		pos = nil,
	}
	table.insert(objectiveDots, entry)

	local function refreshObjective()
		local point = flag:GetAttribute("Position")
		if typeof(point) == "Vector3" then
			entry.pos = point
			dot.Visible = true
		else
			entry.pos = nil
			dot.Visible = false
		end
		local signalReady = name == "Transmitter"
			and flags.Power.Value
			and flags.Frequency.Value
			and flags.Transmitter.Value
			and not signalSent.Value
		if signalReady then
			dot.BackgroundColor3 = UITheme.Colors.AccentGlow
		elseif flag.Value then
			dot.BackgroundColor3 = UITheme.Colors.Accent
		else
			dot.BackgroundColor3 = UITheme.Colors.Warning
		end
	end

	for _, value in pairs(flags) do
		value.Changed:Connect(refreshObjective)
	end
	signalSent.Changed:Connect(refreshObjective)
	flag:GetAttributeChangedSignal("Position"):Connect(refreshObjective)
	refreshObjective()
end

type TeammateMarker = {
	root: Frame,
	dot: TextLabel,
	tag: TextLabel,
	slotColor: Color3,
}

local teammateMarkers: { [Player]: TeammateMarker } = {}

local function getSlotColor(target: Player): Color3
	local others: { Player } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= localPlayer then
			table.insert(others, p)
		end
	end
	table.sort(others, function(a, b)
		return a.UserId < b.UserId
	end)
	for index, p in ipairs(others) do
		if p == target then
			return TEAMMATE_COLORS[((index - 1) % #TEAMMATE_COLORS) + 1]
		end
	end
	return TEAMMATE_COLORS[1]
end

local function createTeammateMarker(target: Player): TeammateMarker
	local color = getSlotColor(target)
	local container = Instance.new("Frame")
	container.Name = "Mate_" .. tostring(target.UserId)
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Size = UDim2.fromOffset(26, 20)
	container.BackgroundTransparency = 1
	container.ZIndex = 5
	container.Visible = false
	container.Parent = viewport

	local dot = Instance.new("TextLabel")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.35)
	dot.Size = UDim2.fromOffset(9, 9)
	dot.BackgroundColor3 = color
	dot.BorderSizePixel = 0
	dot.Text = ""
	dot.ZIndex = 5
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(8, 14, 22)
	stroke.Thickness = 1
	stroke.Parent = dot
	dot.Parent = container

	local tag = Instance.new("TextLabel")
	tag.Name = "Tag"
	tag.AnchorPoint = Vector2.new(0.5, 0)
	tag.Position = UDim2.fromScale(0.5, 0.62)
	tag.Size = UDim2.fromOffset(28, 9)
	tag.BackgroundTransparency = 1
	tag.Text = string.upper(string.sub(target.Name, 1, 3))
	tag.ZIndex = 5
	UITheme.styleText(tag, 8, color)
	tag.Parent = container

	local marker: TeammateMarker = {
		root = container,
		dot = dot,
		tag = tag,
		slotColor = color,
	}
	teammateMarkers[target] = marker
	return marker
end

local function removeTeammateMarker(target: Player)
	local marker = teammateMarkers[target]
	if marker then
		marker.root:Destroy()
		teammateMarkers[target] = nil
	end
end

local function refreshSlotColors()
	for target, marker in pairs(teammateMarkers) do
		marker.slotColor = getSlotColor(target)
	end
end

for _, p in ipairs(Players:GetPlayers()) do
	if p ~= localPlayer then
		createTeammateMarker(p)
	end
end

Players.PlayerAdded:Connect(function(p)
	if p ~= localPlayer then
		createTeammateMarker(p)
		refreshSlotColors()
	end
end)

Players.PlayerRemoving:Connect(function(p)
	removeTeammateMarker(p)
	refreshSlotColors()
end)

local function getPlayerWorldPos(target: Player): Vector3?
	local character = target.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local attrPos = target:GetAttribute("FNABKMapPos")
	if typeof(attrPos) == "Vector3" then
		return attrPos
	end
	return nil
end

local function worldToMinimapScale(wx: number, wz: number, px: number, pz: number): (number, number)
	return 0.5 + (wx - px) / VIEW_DIAMETER, 0.5 + (wz - pz) / VIEW_DIAMETER
end

RunService.RenderStepped:Connect(function()
	if not minimapCard.Visible then
		return
	end
	local character = localPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		playerArrow.Visible = false
		return
	end

	local pos = root.Position
	local px, pz = pos.X, pos.Z

	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else root.CFrame.LookVector
	playerArrow.Rotation = math.deg(math.atan2(look.X, -look.Z))
	playerArrow.Visible = true

	for _, entry in ipairs(buildingsList) do
		local ux, uz = worldToMinimapScale(entry.x, entry.z, px, pz)
		entry.frame.Position = UDim2.fromScale(ux, uz)
	end

	if fieldEntry then
		local ux, uz = worldToMinimapScale(fieldEntry.x, fieldEntry.z, px, pz)
		fieldEntry.frame.Position = UDim2.fromScale(ux, uz)
	end

	if gateEntry then
		local ux, uz = worldToMinimapScale(gateEntry.x, gateEntry.z, px, pz)
		gateEntry.frame.Position = UDim2.fromScale(ux, uz)
	end

	for _, objEntry in ipairs(objectiveDots) do
		if objEntry.pos then
			local ux, uz = worldToMinimapScale(objEntry.pos.X, objEntry.pos.Z, px, pz)
			objEntry.dot.Position = UDim2.fromScale(ux, uz)
		end
	end

	local now = os.clock()
	local reducedFlash = localPlayer:GetAttribute("FNABKReducedFlash") == true
	for target, marker in pairs(teammateMarkers) do
		local matePos = getPlayerWorldPos(target)
		if not matePos then
			marker.root.Visible = false
		else
			local relX = (matePos.X - px) / VIEW_DIAMETER
			local relZ = (matePos.Z - pz) / VIEW_DIAMETER
			local clampedX = math.clamp(relX, -PERIMETER_CLAMP, PERIMETER_CLAMP)
			local clampedZ = math.clamp(relZ, -PERIMETER_CLAMP, PERIMETER_CLAMP)
			marker.root.Position = UDim2.fromScale(0.5 + clampedX, 0.5 + clampedZ)
			marker.root.Visible = true

			local isEliminated = target:GetAttribute("FNABKEliminated") == true
			local isDowned = target:GetAttribute("FNABKDowned") == true
			if isEliminated then
				marker.dot.BackgroundTransparency = 1
				marker.dot.Text = "✕"
				UITheme.styleText(marker.dot, 11, Color3.fromRGB(190, 68, 68))
				marker.tag.TextColor3 = Color3.fromRGB(170, 82, 82)
			elseif isDowned then
				marker.dot.Text = ""
				local pulse = if reducedFlash then 0 else 0.35 + 0.35 * math.sin(now * 6)
				marker.dot.BackgroundTransparency = pulse
				marker.dot.BackgroundColor3 = UITheme.Colors.Warning
				marker.tag.TextColor3 = UITheme.Colors.Warning
			else
				marker.dot.Text = ""
				marker.dot.BackgroundTransparency = 0
				marker.dot.BackgroundColor3 = marker.slotColor
				marker.tag.TextColor3 = marker.slotColor
			end
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.N then
		minimapCard.Visible = not minimapCard.Visible
		localPlayer:SetAttribute("FNABKMinimapVisible", minimapCard.Visible)
	end
end)
