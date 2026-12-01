--!strict
-- Shared 3D pickup visual sanitization, weapon handle cloning, and occluded Highlights.
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local PickupVisuals = {}

local SUPPLY_TEMPLATES: { [string]: string } = {
	Medkit = "MedicalKit",
	Food = "CannedFood",
	Water = "WaterBottle",
	Scrap = "ScrapMetal",
	Cloth = "Gauze",
}

local AMMO_STRIPE_COLORS: { [string]: Color3 } = {
	PistolAmmo = Color3.fromRGB(218, 165, 52),
	ShotgunAmmo = Color3.fromRGB(196, 56, 52),
	RifleAmmo = Color3.fromRGB(168, 162, 74),
}

local function makeDecorPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Parent = parent
	return part
end

local function findCuratedProp(name: string): Instance?
	local campusModel = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local propsFolder = campusModel and campusModel:FindFirstChild("CuratedUserProps_20261104")
	return if propsFolder then propsFolder:FindFirstChild(name) else nil
end

function PickupVisuals.sanitize(root: Instance)
	for _, child in ipairs(root:GetDescendants()) do
		if child:IsA("LuaSourceContainer")
			or child:IsA("Sound")
			or child:IsA("Light")
			or child:IsA("Smoke")
			or child:IsA("Fire")
			or child:IsA("ParticleEmitter")
			or child:IsA("WeldConstraint")
			or child:IsA("Weld")
			or child:IsA("ManualWeld")
			or child:IsA("GuiBase")
			or child:IsA("Camera")
			or child:IsA("RemoteEvent")
			or child:IsA("RemoteFunction")
			or child:IsA("BindableEvent")
			or child:IsA("BindableFunction") then
			child:Destroy()
		end
	end
end

function PickupVisuals.attachHighlight(target: Instance)
	if target:FindFirstChild("FNABKPickupHighlight") then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "FNABKPickupHighlight"
	highlight.FillColor = Color3.fromRGB(29, 144, 127)
	highlight.FillTransparency = 0.85
	highlight.OutlineColor = Color3.fromRGB(220, 239, 234)
	highlight.OutlineTransparency = 0.2
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Adornee = target
	highlight.Parent = target
end

local SKIP_WEAPON_PARTS: { [string]: boolean } = {
	BoltBack = true,
	C_HandleBack = true,
	TriggerBack = true,
	shell = true,
	Flash = true,
	Flare = true,
	Muzzle = true,
	ThumbnailCamera = true,
}

local DEFAULT_WEAPON_ASSETS: { [string]: string } = {
	Pistol = "Handgun",
	Rifle = "M16A4",
	Shotgun = "Shotgun",
}

local NIGHT_WATCH_GUNMETAL = Color3.fromRGB(36, 40, 46)
local NIGHT_WATCH_DARK = Color3.fromRGB(24, 27, 32)
local NIGHT_WATCH_TRITIUM = Color3.fromRGB(56, 212, 255)

local function findWeaponOriginal(kind: string, asset: string?): Instance?
	local library = ServerStorage:FindFirstChild("FNABK_UserStarterTools_20261104")
	if not library then
		return nil
	end
	local assetName = asset or DEFAULT_WEAPON_ASSETS[kind] or "Handgun"
	return library:FindFirstChild(assetName)
end

local function makeWeaponPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	anchored: boolean
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	part.Anchored = anchored
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = not anchored
	part.CastShadow = false
	part.Parent = parent
	return part
end

local function computeLocalExtents(parts: { BasePart }, referenceCF: CFrame): (Vector3, Vector3)
	local minV = Vector3.new(math.huge, math.huge, math.huge)
	local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in ipairs(parts) do
		local localCF = referenceCF:ToObjectSpace(part.CFrame)
		local half = part.Size * 0.5
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local corner = localCF:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
					minV = Vector3.new(math.min(minV.X, corner.X), math.min(minV.Y, corner.Y), math.min(minV.Z, corner.Z))
					maxV = Vector3.new(math.max(maxV.X, corner.X), math.max(maxV.Y, corner.Y), math.max(maxV.Z, corner.Z))
				end
			end
		end
	end
	if minV.X == math.huge then
		return Vector3.new(-0.2, -0.2, -0.5), Vector3.new(0.2, 0.2, 0.5)
	end
	return minV, maxV
end

local function buildFallbackWeaponParts(parent: Instance, kind: string, baseCF: CFrame, anchored: boolean): (Part, { BasePart })
	local parts: { BasePart } = {}
	local function add(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material): Part
		local p = makeWeaponPart(parent, name, size, baseCF * offset, color, material, anchored)
		table.insert(parts, p)
		return p
	end

	local handle = add("Handle", Vector3.new(0.26, 0.72, 0.34), CFrame.identity, NIGHT_WATCH_DARK, Enum.Material.SmoothPlastic)
	if kind == "Rifle" then
		add("Receiver", Vector3.new(0.3, 0.38, 1.55), CFrame.new(0, 0.44, -0.28), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("Stock", Vector3.new(0.24, 0.34, 0.92), CFrame.new(0, 0.38, 0.85), NIGHT_WATCH_DARK, Enum.Material.SmoothPlastic)
		add("Handguard", Vector3.new(0.26, 0.28, 0.98), CFrame.new(0, 0.46, -1.2), NIGHT_WATCH_DARK, Enum.Material.Metal)
		add("Barrel", Vector3.new(0.14, 0.14, 1.35), CFrame.new(0, 0.48, -1.72), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("Magazine", Vector3.new(0.18, 0.62, 0.3), CFrame.new(0, -0.02, -0.52) * CFrame.Angles(math.rad(-12), 0, 0), NIGHT_WATCH_DARK, Enum.Material.Metal)
	elseif kind == "Shotgun" then
		add("Receiver", Vector3.new(0.32, 0.36, 1.42), CFrame.new(0, 0.42, -0.24), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("Stock", Vector3.new(0.26, 0.36, 1.02), CFrame.new(0, 0.34, 0.88), Color3.fromRGB(58, 44, 34), Enum.Material.WoodPlanks)
		add("Barrel", Vector3.new(0.16, 0.16, 1.58), CFrame.new(0, 0.50, -1.68), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("PumpTube", Vector3.new(0.16, 0.16, 1.28), CFrame.new(0, 0.32, -1.52), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("PumpGrip", Vector3.new(0.28, 0.24, 0.64), CFrame.new(0, 0.32, -1.32), NIGHT_WATCH_DARK, Enum.Material.SmoothPlastic)
	else
		add("Slide", Vector3.new(0.28, 0.28, 1.32), CFrame.new(0, 0.42, -0.34), NIGHT_WATCH_GUNMETAL, Enum.Material.Metal)
		add("Barrel", Vector3.new(0.14, 0.14, 0.42), CFrame.new(0, 0.42, -1.06), NIGHT_WATCH_DARK, Enum.Material.Metal)
		add("TriggerGuard", Vector3.new(0.16, 0.2, 0.34), CFrame.new(0, 0.12, -0.28), NIGHT_WATCH_DARK, Enum.Material.Metal)
	end
	return handle, parts
end

local function addTacticalEmbellishments(
	parent: Instance,
	kind: string,
	baseCF: CFrame,
	minV: Vector3,
	maxV: Vector3,
	anchored: boolean
): { BasePart }
	local added: { BasePart } = {}
	local size = maxV - minV
	local center = (minV + maxV) * 0.5
	local function add(name: string, partSize: Vector3, offset: Vector3, color: Color3, material: Enum.Material)
		local p = makeWeaponPart(parent, name, partSize, baseCF * CFrame.new(offset), color, material, anchored)
		table.insert(added, p)
	end

	if kind == "Pistol" then
		local underY = center.Y + size.Y * 0.04
		local frontZ = minV.Z + size.Z * 0.24
		add("NWLaserHousing", Vector3.new(0.18, 0.14, 0.38), Vector3.new(center.X, underY, frontZ), NIGHT_WATCH_DARK, Enum.Material.Metal)
		add("NWLaserLens", Vector3.new(0.08, 0.08, 0.06), Vector3.new(center.X, underY, frontZ - 0.2), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
		add("NWSightFront", Vector3.new(0.06, 0.06, 0.06), Vector3.new(center.X, maxV.Y + 0.02, minV.Z + 0.08), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
		add("NWSightRearL", Vector3.new(0.04, 0.05, 0.05), Vector3.new(center.X - 0.06, maxV.Y + 0.02, maxV.Z - size.Z * 0.22), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
		add("NWSightRearR", Vector3.new(0.04, 0.05, 0.05), Vector3.new(center.X + 0.06, maxV.Y + 0.02, maxV.Z - size.Z * 0.22), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
	elseif kind == "Rifle" then
		local opticZ = center.Z + size.Z * 0.04
		add("NWHoloHood", Vector3.new(0.24, 0.18, 0.34), Vector3.new(center.X, maxV.Y + 0.07, opticZ), NIGHT_WATCH_DARK, Enum.Material.Metal)
		add("NWHoloReticle", Vector3.new(0.08, 0.08, 0.04), Vector3.new(center.X, maxV.Y + 0.08, opticZ), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
		add("NWRailLED", Vector3.new(0.05, 0.06, 0.22), Vector3.new(maxV.X + 0.02, center.Y + size.Y * 0.14, minV.Z + size.Z * 0.35), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
	else
		local ribLen = math.max(0.5, size.Z * 0.42)
		add("NWBarrelRib", Vector3.new(0.12, 0.06, ribLen), Vector3.new(center.X, maxV.Y + 0.02, minV.Z + ribLen * 0.55), NIGHT_WATCH_DARK, Enum.Material.Metal)
		add("NWTritiumBead", Vector3.new(0.07, 0.07, 0.07), Vector3.new(center.X, maxV.Y + 0.05, minV.Z + 0.1), NIGHT_WATCH_TRITIUM, Enum.Material.Neon)
	end

	return added
end

function PickupVisuals.cloneWeaponHandle(asset: string?): BasePart
	local library = ServerStorage:FindFirstChild("FNABK_UserStarterTools_20261104")
	local original = if asset and library then library:FindFirstChild(asset) else nil
	local source = original and original:FindFirstChild("Handle")
	local handle = if source and source:IsA("BasePart") then source:Clone() else Instance.new("Part")
	PickupVisuals.sanitize(handle)
	handle.Name = "Handle"
	handle.Anchored = false
	handle.CanCollide = false
	handle.CanTouch = false
	handle.CanQuery = false
	handle.Massless = true
	return handle
end

function PickupVisuals.buildWeaponTool(tool: Tool, kind: string, asset: string?)
	tool.RequiresHandle = true
	local original = findWeaponOriginal(kind, asset)
	local sourceHandle = original and original:FindFirstChild("Handle")
	local handle: BasePart? = nil
	local baseParts: { BasePart } = {}

	if original and original:IsA("Tool") and sourceHandle and sourceHandle:IsA("BasePart") then
		for _, desc in ipairs(original:GetDescendants()) do
			if desc:IsA("BasePart") and not SKIP_WEAPON_PARTS[desc.Name] then
				local copy = desc:Clone()
				PickupVisuals.sanitize(copy)
				copy.Anchored = false
				copy.CanCollide = false
				copy.CanTouch = false
				copy.CanQuery = false
				copy.Massless = true
				copy.CastShadow = false
				copy.CFrame = sourceHandle.CFrame:ToObjectSpace(desc.CFrame)
				copy.Parent = tool
				table.insert(baseParts, copy)
				if desc == sourceHandle then
					copy.Name = "Handle"
					handle = copy
				end
			end
		end
		if handle then
			tool.Grip = original.Grip
		end
	end

	if not handle then
		for _, p in ipairs(baseParts) do
			p:Destroy()
		end
		table.clear(baseParts)
		local fallbackHandle, fallbackParts = buildFallbackWeaponParts(tool, kind, CFrame.identity, false)
		handle = fallbackHandle
		baseParts = fallbackParts
		tool.Grip = CFrame.new(0, -0.18, 0.06)
	end

	local finalHandle = handle :: BasePart
	local minV, maxV = computeLocalExtents(baseParts, CFrame.identity)
	local size = maxV - minV
	local center = (minV + maxV) * 0.5

	addTacticalEmbellishments(tool, kind, CFrame.identity, minV, maxV, false)

	for _, part in ipairs(tool:GetChildren()) do
		if part:IsA("BasePart") and part ~= finalHandle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = finalHandle
			weld.Part1 = part
			weld.Parent = finalHandle
		end
	end

	local muzzlePos = Vector3.new(center.X, maxV.Y - size.Y * 0.22, minV.Z)
	if original and sourceHandle and sourceHandle:IsA("BasePart") then
		local muzzleNode = original:FindFirstChild("Muzzle", true)
			or original:FindFirstChild("Flare", true)
			or original:FindFirstChild("Flash", true)
		if muzzleNode then
			if muzzleNode:IsA("BasePart") then
				muzzlePos = sourceHandle.CFrame:ToObjectSpace(muzzleNode.CFrame).Position
			elseif muzzleNode:IsA("Attachment") then
				muzzlePos = sourceHandle.CFrame:ToObjectSpace(muzzleNode.WorldCFrame).Position
			end
		end
	end
	local muzzleAtt = Instance.new("Attachment")
	muzzleAtt.Name = "MuzzleAttachment"
	muzzleAtt.Position = muzzlePos
	muzzleAtt.Parent = finalHandle

	local ejectPos = Vector3.new(maxV.X + 0.04, center.Y + size.Y * 0.2, center.Z)
	if original and sourceHandle and sourceHandle:IsA("BasePart") then
		local boltNode = original:FindFirstChild("Bolt", true)
		if boltNode then
			if boltNode:IsA("BasePart") then
				ejectPos = sourceHandle.CFrame:ToObjectSpace(boltNode.CFrame).Position
			elseif boltNode:IsA("Attachment") then
				ejectPos = sourceHandle.CFrame:ToObjectSpace(boltNode.WorldCFrame).Position
			end
		end
	end
	local ejectAtt = Instance.new("Attachment")
	ejectAtt.Name = "EjectAttachment"
	ejectAtt.Position = ejectPos
	ejectAtt.Parent = finalHandle
end

function PickupVisuals.attachWeaponDisplay(pickup: BasePart, kind: string, asset: string?)
	local original = findWeaponOriginal(kind, asset)
	local sourceHandle = original and original:FindFirstChild("Handle")
	local displayCF = pickup.CFrame * CFrame.Angles(0, math.rad(35), math.rad(15))
	local model = Instance.new("Model")
	model.Name = "WeaponVisual"

	local baseParts: { BasePart } = {}
	if original and sourceHandle and sourceHandle:IsA("BasePart") then
		for _, desc in ipairs(original:GetDescendants()) do
			if desc:IsA("BasePart") and not SKIP_WEAPON_PARTS[desc.Name] then
				local copy = desc:Clone()
				PickupVisuals.sanitize(copy)
				copy.Anchored = true
				copy.CanCollide = false
				copy.CanTouch = false
				copy.CanQuery = false
				copy.CastShadow = false
				copy.CFrame = displayCF * sourceHandle.CFrame:ToObjectSpace(desc.CFrame)
				copy.Parent = model
				table.insert(baseParts, copy)
			end
		end
	end

	if #baseParts == 0 then
		local _, fallbackParts = buildFallbackWeaponParts(model, kind, displayCF, true)
		baseParts = fallbackParts
	end

	local minV, maxV = computeLocalExtents(baseParts, displayCF)
	addTacticalEmbellishments(model, kind, displayCF, minV, maxV, true)

	model.Parent = pickup
	pickup.Transparency = 1
	PickupVisuals.attachHighlight(model)
end

function PickupVisuals.attachAmmoVisual(box: BasePart, kind: string)
	local model = Instance.new("Model")
	model.Name = "SupplyVisual"
	local cf = box.CFrame
	local stripeColor = AMMO_STRIPE_COLORS[kind] or Color3.fromRGB(218, 165, 52)
	makeDecorPart(model, "TinBody", Vector3.new(1.05, 0.7, 0.65), cf, Color3.fromRGB(63, 72, 56), Enum.Material.Metal)
	makeDecorPart(model, "TinLid", Vector3.new(1.1, 0.12, 0.7), cf * CFrame.new(0, 0.36, 0), Color3.fromRGB(52, 60, 47), Enum.Material.Metal)
	makeDecorPart(model, "KindStripe", Vector3.new(1.08, 0.14, 0.68), cf * CFrame.new(0, 0.08, 0), stripeColor, Enum.Material.SmoothPlastic)
	makeDecorPart(model, "Handle", Vector3.new(0.45, 0.1, 0.12), cf * CFrame.new(0, 0.47, 0), Color3.fromRGB(36, 39, 38), Enum.Material.Metal)
	model.Parent = box
	box.Transparency = 1
	PickupVisuals.attachHighlight(model)
end

function PickupVisuals.attachElectronicsVisual(box: BasePart)
	local model = Instance.new("Model")
	model.Name = "SupplyVisual"
	local cf = box.CFrame
	makeDecorPart(model, "Board", Vector3.new(1.15, 0.16, 0.85), cf * CFrame.new(0, -0.1, 0), Color3.fromRGB(24, 42, 38), Enum.Material.SmoothPlastic)
	makeDecorPart(model, "CopperTrace", Vector3.new(0.85, 0.06, 0.14), cf * CFrame.new(0, 0, -0.18), Color3.fromRGB(184, 115, 51), Enum.Material.Metal)
	makeDecorPart(model, "TealNodeA", Vector3.new(0.24, 0.18, 0.24), cf * CFrame.new(-0.28, 0.06, 0.14), Color3.fromRGB(45, 195, 175), Enum.Material.Neon)
	makeDecorPart(model, "TealNodeB", Vector3.new(0.2, 0.22, 0.2), cf * CFrame.new(0.26, 0.08, 0.16), Color3.fromRGB(45, 195, 175), Enum.Material.Neon)
	makeDecorPart(model, "Capacitor", Vector3.new(0.28, 0.24, 0.22), cf * CFrame.new(0.02, 0.08, -0.05), Color3.fromRGB(58, 63, 66), Enum.Material.Metal)
	model.Parent = box
	box.Transparency = 1
	PickupVisuals.attachHighlight(model)
end

function PickupVisuals.attachStorageVisual(chest: BasePart)
	local template = findCuratedProp("StorageBox")
	if template and template:IsA("Model") then
		local propVisual = template:Clone()
		propVisual.Name = "StorageVisual"
		PickupVisuals.sanitize(propVisual)
		for _, desc in ipairs(propVisual:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.CastShadow = false
			end
		end
		local _, size = propVisual:GetBoundingBox()
		local maxExtent = math.max(size.X, size.Y, size.Z)
		if maxExtent > 0 then
			propVisual:ScaleTo(propVisual:GetScale() * (2.2 / maxExtent))
		end
		propVisual:PivotTo(chest.CFrame)
		propVisual.Parent = chest
		chest.Transparency = 1
		PickupVisuals.attachHighlight(propVisual)
		return
	end

	local fallback = Instance.new("Model")
	fallback.Name = "StorageVisual"
	local cf = chest.CFrame
	local wood = Color3.fromRGB(108, 86, 60)
	local trim = Color3.fromRGB(52, 58, 56)
	makeDecorPart(fallback, "CrateBody", Vector3.new(2.0, 1.4, 1.5), cf, wood, Enum.Material.WoodPlanks)
	makeDecorPart(fallback, "TopTrim", Vector3.new(2.08, 0.14, 1.58), cf * CFrame.new(0, 0.65, 0), trim, Enum.Material.Metal)
	makeDecorPart(fallback, "BottomTrim", Vector3.new(2.08, 0.14, 1.58), cf * CFrame.new(0, -0.65, 0), trim, Enum.Material.Metal)
	makeDecorPart(fallback, "Latch", Vector3.new(0.3, 0.28, 0.12), cf * CFrame.new(0, 0.25, -0.78), Color3.fromRGB(178, 146, 68), Enum.Material.Metal)
	fallback.Parent = chest
	chest.Transparency = 1
	PickupVisuals.attachHighlight(fallback)
end

function PickupVisuals.attachPowerPanelVisual(point: BasePart, powered: BoolValue)
	local folder = Instance.new("Folder")
	folder.Name = "PowerPanelVisual"
	folder.Parent = point

	local cf = point.CFrame
	makeDecorPart(folder, "Housing", Vector3.new(1.5, 1.7, 0.8), cf, Color3.fromRGB(72, 79, 76), Enum.Material.Metal)
	makeDecorPart(folder, "DoorPanel", Vector3.new(1.3, 1.45, 0.1), cf * CFrame.new(0, 0, -0.4), Color3.fromRGB(90, 98, 94), Enum.Material.Metal)
	makeDecorPart(folder, "HazardTrim", Vector3.new(1.4, 0.16, 0.14), cf * CFrame.new(0, -0.68, -0.42), Color3.fromRGB(214, 165, 48), Enum.Material.SmoothPlastic)

	local led = makeDecorPart(
		folder,
		"StatusLed",
		Vector3.new(0.22, 0.22, 0.12),
		cf * CFrame.new(-0.36, 0.45, -0.46),
		Color3.fromRGB(210, 60, 55),
		Enum.Material.Neon
	)
	local handle = makeDecorPart(
		folder,
		"BreakerHandle",
		Vector3.new(0.16, 0.55, 0.2),
		cf * CFrame.new(0.2, 0.05, -0.5),
		Color3.fromRGB(36, 40, 39),
		Enum.Material.Metal
	)

	local function updatePanel()
		local isPowered = powered.Value
		led.Color = if isPowered then Color3.fromRGB(75, 220, 145) else Color3.fromRGB(210, 60, 55)
		local tilt = if isPowered then math.rad(35) else math.rad(-35)
		local pivot = if isPowered then CFrame.new(0.2, 0.18, -0.52) else CFrame.new(0.2, -0.08, -0.52)
		handle.CFrame = cf * pivot * CFrame.Angles(tilt, 0, 0)
	end

	powered.Changed:Connect(updatePanel)
	updatePanel()

	point.Transparency = 1
	point.CanQuery = true
end

function PickupVisuals.attachRecoveryBagVisual(bag: BasePart)
	local model = Instance.new("Model")
	model.Name = "RecoveryBagVisual"
	local cf = bag.CFrame
	makeDecorPart(model, "DuffelBody", Vector3.new(1.9, 0.9, 1.3), cf, Color3.fromRGB(86, 70, 52), Enum.Material.Fabric)
	makeDecorPart(model, "ShoulderStrap", Vector3.new(1.96, 0.14, 0.24), cf * CFrame.new(0, 0.45, 0), Color3.fromRGB(38, 36, 34), Enum.Material.Fabric)
	makeDecorPart(model, "ReflectiveStrip", Vector3.new(1.6, 0.12, 1.34), cf * CFrame.new(0, 0.08, 0), Color3.fromRGB(218, 228, 214), Enum.Material.Neon)
	model.Parent = bag
	bag.Transparency = 1
	bag.CanQuery = true
	PickupVisuals.attachHighlight(model)
end

function PickupVisuals.attachRepairPropVisual(repair: BasePart)
	local model = Instance.new("Model")
	model.Name = "RepairPropVisual"
	local cf = repair.CFrame
	makeDecorPart(model, "ToolboxBody", Vector3.new(1.5, 0.9, 0.95), cf, Color3.fromRGB(132, 62, 48), Enum.Material.Metal)
	makeDecorPart(model, "Lid", Vector3.new(1.54, 0.16, 1.0), cf * CFrame.new(0, 0.45, 0), Color3.fromRGB(108, 50, 39), Enum.Material.Metal)
	makeDecorPart(model, "Handle", Vector3.new(0.55, 0.12, 0.14), cf * CFrame.new(0, 0.6, 0), Color3.fromRGB(38, 42, 41), Enum.Material.Metal)
	makeDecorPart(model, "Clasp", Vector3.new(0.22, 0.2, 0.1), cf * CFrame.new(0, 0.28, -0.5), Color3.fromRGB(192, 168, 86), Enum.Material.Metal)
	makeDecorPart(model, "Gauge", Vector3.new(0.28, 0.28, 0.08), cf * CFrame.new(-0.38, 0.1, -0.5), Color3.fromRGB(215, 226, 220), Enum.Material.SmoothPlastic)
	model.Parent = repair
	repair.Transparency = 1
	repair.CanQuery = true
end

function PickupVisuals.attachSupplyDisplay(box: BasePart, visual: Model?, kind: string)
	if visual then
		PickupVisuals.attachHighlight(visual)
		return
	end
	if AMMO_STRIPE_COLORS[kind] then
		PickupVisuals.attachAmmoVisual(box, kind)
		return
	end
	if kind == "Electronics" then
		PickupVisuals.attachElectronicsVisual(box)
		return
	end
	local templateName = SUPPLY_TEMPLATES[kind]
	local template = if templateName then findCuratedProp(templateName) else nil
	if template and template:IsA("Model") then
		local propVisual = template:Clone()
		propVisual.Name = "SupplyVisual"
		PickupVisuals.sanitize(propVisual)
		for _, desc in ipairs(propVisual:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.CastShadow = false
			end
		end
		local _, size = propVisual:GetBoundingBox()
		local maxExtent = math.max(size.X, size.Y, size.Z)
		if maxExtent > 0 then
			propVisual:ScaleTo(propVisual:GetScale() * (1.5 / maxExtent))
		end
		propVisual:PivotTo(box.CFrame)
		propVisual.Parent = box
		box.Transparency = 1
		PickupVisuals.attachHighlight(propVisual)
	else
		box.Material = Enum.Material.Metal
		box.CastShadow = false
		PickupVisuals.attachHighlight(box)
	end
end

return table.freeze(PickupVisuals)
