--!strict
-- Client-side world VFX: helicopter rotor spin & beacons, UV/Scanner pulses, and chase threat rim.
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local uvFeedback = remotes:WaitForChild("UVFeedback") :: RemoteEvent
local scannerFeedback = remotes:WaitForChild("ScannerFeedback") :: RemoteEvent

local VFX_LIFETIME = 0.35
local CHASE_RIM_NAME = "FNABKChaseRim"

-- 1. Helicopter rotor spin & beacons
local helicopter: Model? = nil
local function refreshHelicopter()
	local found = Workspace:FindFirstChild("FNABKRescueHelicopter")
	helicopter = if found and found:IsA("Model") then found else nil
end

Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "FNABKRescueHelicopter" and child:IsA("Model") then
		helicopter = child
	end
end)
Workspace.ChildRemoved:Connect(function(child: Instance)
	if child == helicopter then
		helicopter = nil
	end
end)
refreshHelicopter()

local function updateBeacon(beacon: Instance?, lit: boolean)
	if not beacon then
		return
	end
	if beacon:IsA("BasePart") then
		beacon.Transparency = if lit then 0 else 0.65
		local light = beacon:FindFirstChildWhichIsA("Light")
		if light then
			light.Enabled = lit
		end
	elseif beacon:IsA("Light") then
		beacon.Enabled = lit
	end
end

local beaconClock = 0
RunService.Heartbeat:Connect(function(dt: number)
	local craft = helicopter
	if not craft or not craft.Parent then
		return
	end

	local mast = craft:FindFirstChild("RotorMast")
	if mast and mast:IsA("BasePart") then
		local pivot = mast.CFrame
		local spin = pivot * CFrame.Angles(0, dt * 14, 0) * pivot:Inverse()
		local rotorA = craft:FindFirstChild("RotorA")
		if rotorA and rotorA:IsA("BasePart") then
			rotorA.CFrame = spin * rotorA.CFrame
		end
		local rotorB = craft:FindFirstChild("RotorB")
		if rotorB and rotorB:IsA("BasePart") then
			rotorB.CFrame = spin * rotorB.CFrame
		end
	end

	beaconClock += dt
	local redLit = (beaconClock % 1.0) < 0.35
	local whiteLit = ((beaconClock + 0.5) % 1.0) < 0.25
	updateBeacon(craft:FindFirstChild("BeaconRed"), redLit)
	updateBeacon(craft:FindFirstChild("BeaconWhite"), whiteLit)
end)

-- 2. UV beam & Scanner pulse VFX
local function getLocalRoot(): BasePart?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function createVfxPart(name: string, color: Color3, transparency: number): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = transparency
	part.Parent = Workspace
	return part
end

local function spawnUVCone()
	if localPlayer:GetAttribute("FNABKReducedFlash") == true then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	local beam = createVfxPart("FNABKUVConeVFX", Color3.fromRGB(165, 95, 255), 0.52)
	beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(10, 2.2, 2.2)
	beam.CFrame = root.CFrame * CFrame.new(0, 0, -6) * CFrame.Angles(0, math.rad(90), 0)

	local tween = TweenService:Create(
		beam,
		TweenInfo.new(VFX_LIFETIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(12, 4.4, 4.4),
			Transparency = 1,
		}
	)
	tween:Play()
	Debris:AddItem(beam, VFX_LIFETIME)
end

local function spawnScannerRing(color: Color3)
	if localPlayer:GetAttribute("FNABKReducedFlash") == true then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	local ring = createVfxPart("FNABKScannerRingVFX", color, 0.45)
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.16, 2, 2)
	ring.CFrame = root.CFrame * CFrame.new(0, -2.5, 0) * CFrame.Angles(0, 0, math.rad(90))

	local tween = TweenService:Create(
		ring,
		TweenInfo.new(VFX_LIFETIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.1, 18, 18),
			Transparency = 1,
		}
	)
	tween:Play()
	Debris:AddItem(ring, VFX_LIFETIME)
end

uvFeedback.OnClientEvent:Connect(function(code: unknown)
	if code == "UVStunned" then
		spawnUVCone()
	end
end)

scannerFeedback.OnClientEvent:Connect(function(code: unknown)
	if code == "ScanStarted" or code == "ScanClear" then
		spawnScannerRing(Color3.fromRGB(70, 210, 235))
	elseif code == "ScanAnomaly" then
		spawnScannerRing(Color3.fromRGB(235, 165, 65))
	end
end)

-- 3. Night chase threat rim
local watchedEnemies: { [Model]: { RBXScriptConnection } } = {}

local function syncChaseRim(enemy: Model)
	local isChasing = enemy:GetAttribute("EnemyState") == "Chase" or enemy:GetAttribute("MimicState") == "Chase"
	local existing = enemy:FindFirstChild(CHASE_RIM_NAME)
	if isChasing then
		if not existing then
			local highlight = Instance.new("Highlight")
			highlight.Name = CHASE_RIM_NAME
			highlight.FillColor = Color3.fromRGB(210, 70, 65)
			highlight.FillTransparency = 0.9
			highlight.OutlineColor = Color3.fromRGB(210, 70, 65)
			highlight.OutlineTransparency = 0.35
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded
			highlight.Adornee = enemy
			highlight.Parent = enemy
		end
	elseif existing then
		existing:Destroy()
	end
end

local function unwatchEnemy(enemy: Model)
	local conns = watchedEnemies[enemy]
	if conns then
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
		watchedEnemies[enemy] = nil
	end
end

local function watchEnemy(enemy: Instance)
	if not enemy:IsA("Model") or watchedEnemies[enemy] then
		return
	end
	local conns: { RBXScriptConnection } = {}
	table.insert(conns, enemy:GetAttributeChangedSignal("EnemyState"):Connect(function()
		syncChaseRim(enemy)
	end))
	table.insert(conns, enemy:GetAttributeChangedSignal("MimicState"):Connect(function()
		syncChaseRim(enemy)
	end))
	table.insert(conns, enemy.AncestryChanged:Connect(function(_, parent)
		if not parent then
			unwatchEnemy(enemy)
		end
	end))
	watchedEnemies[enemy] = conns
	syncChaseRim(enemy)
end

local function watchContainer(container: Instance)
	for _, child in ipairs(container:GetChildren()) do
		watchEnemy(child)
	end
	container.ChildAdded:Connect(watchEnemy)
end

local function bindGraybox(graybox: Instance)
	local waveAttackers = graybox:FindFirstChild("WaveAttackers")
	if waveAttackers then
		watchContainer(waveAttackers)
	end
	local listeningCreature = graybox:FindFirstChild("ListeningCreature")
	if listeningCreature then
		watchEnemy(listeningCreature)
	end
	graybox.ChildAdded:Connect(function(child: Instance)
		if child.Name == "WaveAttackers" then
			watchContainer(child)
		elseif child.Name == "ListeningCreature" then
			watchEnemy(child)
		end
	end)
end

local existingGraybox = Workspace:FindFirstChild("FNABKGraybox")
if existingGraybox then
	bindGraybox(existingGraybox)
end
Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "FNABKGraybox" then
		bindGraybox(child)
	end
end)

local worldCreature = Workspace:FindFirstChild("ListeningCreature")
if worldCreature then
	watchEnemy(worldCreature)
end
Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "ListeningCreature" then
		watchEnemy(child)
	end
end)
