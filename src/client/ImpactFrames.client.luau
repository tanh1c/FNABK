--!strict
-- Brief 2-frame anime radial speed-lines impact frame on heavy finishers / combo slams.
-- Pre-allocated 24 rays; strictly suppressed when FNABKReducedFlash is enabled.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local previous = playerGui:FindFirstChild("FNABKImpactFrames")
if previous then
	previous:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "FNABKImpactFrames"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 22
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local container = Instance.new("Frame")
container.Name = "ImpactContainer"
container.Size = UDim2.fromScale(1, 1)
container.BackgroundColor3 = Color3.new(0, 0, 0)
container.BackgroundTransparency = 1
container.BorderSizePixel = 0
container.Visible = false
container:SetAttribute("NoResponsiveScale", true)
container.Parent = gui

local RAY_COUNT = 24
local rays: { Frame } = {}
for i = 1, RAY_COUNT do
	local angleDeg = (i - 1) * (360 / RAY_COUNT)
	local rad = math.rad(angleDeg)
	local radius = if i % 2 == 0 then 0.44 else 0.50
	local ray = Instance.new("Frame")
	ray.Name = "SpeedRay_" .. tostring(i)
	ray.AnchorPoint = Vector2.new(0.5, 0.5)
	ray.Position = UDim2.fromScale(0.5 + math.cos(rad) * radius, 0.5 + math.sin(rad) * radius)
	ray.Size = UDim2.fromOffset(if i % 3 == 0 then 5 else 3, if i % 2 == 0 then 280 else 230)
	ray.Rotation = angleDeg + 90
	ray.BackgroundColor3 = Color3.new(1, 1, 1)
	ray.BackgroundTransparency = 0.05
	ray.BorderSizePixel = 0
	ray.Parent = container
	table.insert(rays, ray)
end

local impactVersion = 0
local function triggerImpactFrame(isFinisher: boolean)
	if localPlayer:GetAttribute("FNABKReducedFlash") == true then
		return
	end
	impactVersion += 1
	local version = impactVersion

	local rayColor = if isFinisher then Color3.new(1, 1, 1) else Color3.fromRGB(115, 238, 255)
	container.BackgroundTransparency = if isFinisher then 0.58 else 0.88
	for _, ray in ipairs(rays) do
		ray.BackgroundColor3 = rayColor
		ray.BackgroundTransparency = if isFinisher then 0.05 else 0.25
	end
	container.Visible = true

	task.delay(if isFinisher then 0.065 else 0.05, function()
		if impactVersion ~= version or not container.Parent then
			return
		end
		TweenService:Create(container, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()
		for _, ray in ipairs(rays) do
			TweenService:Create(ray, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			}):Play()
		end
		task.delay(0.09, function()
			if impactVersion == version and container.Parent then
				container.Visible = false
			end
		end)
	end)
end

local function bindRemotes(remotes: Instance)
	local bound = false
	local function tryBind(child: Instance)
		if not bound and child.Name == "CombatVFX" and child:IsA("RemoteEvent") then
			bound = true
			child.OnClientEvent:Connect(function(attacker: unknown, _hitPos: unknown, isDefeat: unknown)
				if attacker ~= localPlayer then
					return
				end
				if isDefeat == true then
					triggerImpactFrame(true)
				elseif localPlayer:GetAttribute("FNABKSwingCombo") == 3 then
					triggerImpactFrame(false)
				end
			end)
		end
	end
	for _, child in ipairs(remotes:GetChildren()) do
		tryBind(child)
	end
	remotes.ChildAdded:Connect(tryBind)
end

local remotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
if remotes then
	bindRemotes(remotes)
else
	local conn: RBXScriptConnection? = nil
	conn = ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == "FNABKRemotes" then
			if conn then
				conn:Disconnect()
				conn = nil
			end
			bindRemotes(child)
		end
	end)
end

localPlayer:GetAttributeChangedSignal("FNABKPreviewCombatHit"):Connect(function()
	local mode = localPlayer:GetAttribute("FNABKPreviewCombatHit")
	if mode == "Defeated" then
		triggerImpactFrame(true)
	elseif mode == "Hit" then
		triggerImpactFrame(false)
	end
end)
