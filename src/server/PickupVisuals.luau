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

function PickupVisuals.attachWeaponDisplay(pickup: BasePart, kind: string, asset: string?)
	local visualAsset = asset or (if kind == "Pistol" then "Handgun" elseif kind == "Rifle" then "M16A4" else "Shotgun")
	local library = ServerStorage:FindFirstChild("FNABK_UserStarterTools_20261104")
	local original = library and library:FindFirstChild(visualAsset)
	local source = original and original:FindFirstChild("Handle")
	if source and source:IsA("BasePart") then
		local display = source:Clone()
		PickupVisuals.sanitize(display)
		display.Name = "WeaponVisual"
		display.Anchored = true
		display.CanCollide = false
		display.CanTouch = false
		display.CanQuery = false
		display.CastShadow = false
		display.CFrame = pickup.CFrame * CFrame.Angles(0, math.rad(35), math.rad(15))
		display.Parent = pickup
		pickup.Transparency = 1
		PickupVisuals.attachHighlight(display)
	else
		PickupVisuals.attachHighlight(pickup)
	end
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
