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

function PickupVisuals.attachSupplyDisplay(box: BasePart, visual: Model?, kind: string)
	if visual then
		PickupVisuals.attachHighlight(visual)
		return
	end
	local templateName = SUPPLY_TEMPLATES[kind]
	local campusModel = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local propsFolder = campusModel and campusModel:FindFirstChild("CuratedUserProps_20261104")
	local template = if templateName and propsFolder then propsFolder:FindFirstChild(templateName) else nil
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
