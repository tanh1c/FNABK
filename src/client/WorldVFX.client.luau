--!strict
-- Client-side world VFX: helicopter rotor spin & beacons, firearm tracers/flashes,
-- baton swing trail/bursts, UV/Scanner pulses, healing motes, ambient motes, and chase threat rim.
local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local uvFeedback = remotes:WaitForChild("UVFeedback") :: RemoteEvent
local scannerFeedback = remotes:WaitForChild("ScannerFeedback") :: RemoteEvent

local VFX_LIFETIME = 0.35
local CHASE_RIM_NAME = "FNABKChaseRim"
local rng = Random.new()

local function isReducedFlash(): boolean
	return localPlayer:GetAttribute("FNABKReducedFlash") == true
end

local function bindRemote(name: string, handler: (...any) -> ())
	local function hook(remote: Instance)
		if remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(handler)
		end
	end

	local existing = remotes:FindFirstChild(name)
	if existing then
		hook(existing)
	else
		remotes.ChildAdded:Connect(function(child: Instance)
			if child.Name == name then
				hook(child)
			end
		end)
	end
end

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
	if isReducedFlash() then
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

	-- 4 small crackling violet Neon spark streaks bursting forward
	for i = 1, 4 do
		local spark = createVfxPart("FNABKUVSparkVFX", Color3.fromRGB(195, 130, 255), 0.1)
		spark.Size = Vector3.new(0.08, 0.08, 0.95)
		local spreadX = rng:NextNumber(-1.1, 1.1)
		local spreadY = rng:NextNumber(-0.7, 0.8)
		local startCf = root.CFrame * CFrame.new(spreadX * 0.4, spreadY * 0.4, -1.5)
		local endCf = root.CFrame * CFrame.new(spreadX * 2.2, spreadY * 1.8, -7.5 - i * 0.4)
		spark.CFrame = CFrame.lookAt(startCf.Position, endCf.Position)

		local sparkTween = TweenService:Create(
			spark,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.lookAt(endCf.Position, endCf.Position + (endCf.Position - startCf.Position)),
				Transparency = 1,
			}
		)
		sparkTween:Play()
		Debris:AddItem(spark, 0.3)
	end
end

local function spawnSingleScannerRing(root: BasePart, color: Color3)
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

local function spawnScannerRing(color: Color3)
	if isReducedFlash() then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	for i = 0, 2 do
		local delaySec = i * 0.10
		if delaySec == 0 then
			spawnSingleScannerRing(root, color)
		else
			task.delay(delaySec, function()
				local currentRoot = getLocalRoot()
				if currentRoot and not isReducedFlash() then
					spawnSingleScannerRing(currentRoot, color)
				end
			end)
		end
	end
end

-- Procedural multi-segment jagged lightning bolt using Terrain attachments + glowing Beams.
local function spawnLightningBolt(startPos: Vector3, endPos: Vector3, color: Color3, segments: number, lifetime: number)
	if isReducedFlash() then
		return
	end
	local count = math.max(2, segments)
	local delta = endPos - startPos
	local len = delta.Magnitude
	if len < 0.1 then
		return
	end
	local forward = delta.Unit
	local refUp = if math.abs(forward.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	local right = forward:Cross(refUp).Unit
	local up = right:Cross(forward).Unit

	local attachments: { Attachment } = {}
	for i = 0, count do
		local t = i / count
		local pos = startPos:Lerp(endPos, t)
		if i > 0 and i < count then
			local jitter = math.min(1.4, len * 0.16)
			pos += right * rng:NextNumber(-jitter, jitter) + up * rng:NextNumber(-jitter, jitter)
		end
		local att = Instance.new("Attachment")
		att.WorldPosition = pos
		att.Parent = Workspace.Terrain
		table.insert(attachments, att)
		Debris:AddItem(att, lifetime)
	end

	local boltColor = ColorSequence.new(Color3.new(1, 1, 1), color)
	for i = 1, #attachments - 1 do
		local beam = Instance.new("Beam")
		beam.Name = "FNABKLightningBeam"
		beam.Attachment0 = attachments[i]
		beam.Attachment1 = attachments[i + 1]
		beam.Width0 = 0.16
		beam.Width1 = 0.07
		beam.LightEmission = 1
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Color = boltColor
		beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(0.7, 0.2),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		beam.Parent = attachments[i]
	end
end

-- Pooled ballistic particles (molten sparks & tumbling ground debris) updated on one Heartbeat.
type BallisticItem = {
	part: Part,
	pos: Vector3,
	vel: Vector3,
	gravity: number,
	age: number,
	lifetime: number,
	spin: Vector3?,
	angles: Vector3,
}
local activeBallistics: { BallisticItem } = {}

RunService.Heartbeat:Connect(function(dt: number)
	if #activeBallistics == 0 then
		return
	end
	local step = math.min(dt, 0.05)
	for i = #activeBallistics, 1, -1 do
		local item = activeBallistics[i]
		item.age += step
		if item.age >= item.lifetime or not item.part.Parent then
			if item.part.Parent then
				item.part:Destroy()
			end
			table.remove(activeBallistics, i)
		else
			item.vel = Vector3.new(item.vel.X, item.vel.Y - item.gravity * step, item.vel.Z)
			item.pos += item.vel * step
			local t = item.age / item.lifetime
			item.part.Transparency = math.clamp(0.1 + t * 0.9, 0, 1)
			if item.spin then
				item.angles += item.spin * step
				item.part.CFrame = CFrame.new(item.pos) * CFrame.Angles(item.angles.X, item.angles.Y, item.angles.Z)
			elseif item.vel.Magnitude > 0.2 then
				item.part.CFrame = CFrame.lookAt(item.pos, item.pos + item.vel)
			else
				item.part.Position = item.pos
			end
		end
	end
end)

local function spawnBallisticBurst(origin: Vector3, count: number, color: Color3, speedMin: number, speedMax: number, gravity: number, lifetime: number, isDebris: boolean)
	for _ = 1, count do
		local part = createVfxPart(if isDebris then "FNABKDebrisCubeVFX" else "FNABKBallisticSparkVFX", color, 0.1)
		if isDebris then
			part.Material = Enum.Material.Slate
			part.Size = Vector3.new(0.32, 0.32, 0.32)
		else
			part.Size = Vector3.new(0.08, 0.08, 0.65)
		end
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.25, 1.15), rng:NextNumber(-1, 1))
		if dir.Magnitude < 0.01 then
			dir = Vector3.yAxis
		end
		local vel = dir.Unit * rng:NextNumber(speedMin, speedMax)
		part.CFrame = CFrame.lookAt(origin, origin + vel)
		table.insert(activeBallistics, {
			part = part,
			pos = origin,
			vel = vel,
			gravity = gravity,
			age = 0,
			lifetime = lifetime * rng:NextNumber(0.8, 1.15),
			spin = if isDebris then Vector3.new(rng:NextNumber(-9, 9), rng:NextNumber(-9, 9), rng:NextNumber(-9, 9)) else nil,
			angles = Vector3.zero,
		})
	end
end

uvFeedback.OnClientEvent:Connect(function(code: unknown)
	if code == "UVStunned" then
		spawnUVCone()
		local root = getLocalRoot()
		if root then
			for i = 1, 3 do
				local endPos = (root.CFrame * CFrame.new((i - 2) * 2.2, rng:NextNumber(-0.5, 1.0), -10)).Position
				spawnLightningBolt(root.Position + Vector3.new(0, 0.5, 0), endPos, Color3.fromRGB(180, 115, 255), 5, 0.16)
			end
		end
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

-- 4. Firearm muzzle flash, bullet tracer Beam & impact sparks
local TRACER_COLOR = ColorSequence.new(Color3.fromRGB(255, 245, 200), Color3.fromRGB(255, 175, 55))
local TRACER_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.1),
	NumberSequenceKeypoint.new(1, 0.35),
})

local function resolveMuzzlePosition(shooter: unknown, weaponKind: unknown, fallbackOrigin: Vector3): Vector3
	if typeof(shooter) == "Instance" and shooter:IsA("Player") then
		local character = shooter.Character
		if character then
			local tool: Instance? = if type(weaponKind) == "string"
				then character:FindFirstChild(weaponKind)
				else nil
			if not tool or not tool:IsA("Tool") then
				tool = character:FindFirstChildOfClass("Tool")
			end
			if tool and tool:IsA("Tool") then
				local handle = tool:FindFirstChild("Handle")
				if handle and handle:IsA("BasePart") then
					return handle.Position
				end
			end
		end
	end
	return fallbackOrigin
end

local function spawnImpactSparks(endPos: Vector3, hitEnemy: boolean)
	local sparkColor = if hitEnemy then Color3.fromRGB(235, 75, 55) else Color3.fromRGB(255, 210, 95)
	for _ = 1, 3 do
		local spark = createVfxPart("FNABKImpactSparkVFX", sparkColor, 0.1)
		spark.Size = Vector3.new(0.08, 0.08, 0.26)
		local dir = Vector3.new(
			rng:NextNumber(-1, 1),
			rng:NextNumber(-0.4, 1),
			rng:NextNumber(-1, 1)
		)
		if dir.Magnitude < 0.05 then
			dir = Vector3.yAxis
		else
			dir = dir.Unit
		end
		local targetPos = endPos + dir * rng:NextNumber(1.1, 1.9)
		spark.CFrame = CFrame.lookAt(endPos, targetPos)

		local tween = TweenService:Create(
			spark,
			TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.lookAt(targetPos, targetPos + dir),
				Transparency = 1,
			}
		)
		tween:Play()
		Debris:AddItem(spark, 0.2)
	end
end

bindRemote("FirearmVFX", function(shooter: unknown, origin: unknown, endPositions: unknown, weaponKind: unknown, hitEnemy: unknown)
	if typeof(origin) ~= "Vector3" or type(endPositions) ~= "table" then
		return
	end

	local muzzlePos = resolveMuzzlePosition(shooter, weaponKind, origin)
	if not isReducedFlash() then
		local flash = createVfxPart("FNABKMuzzleFlashVFX", Color3.fromRGB(255, 200, 95), 0.15)
		flash.Shape = Enum.PartType.Ball
		flash.Size = Vector3.new(0.55, 0.55, 0.55)
		flash.CFrame = CFrame.new(muzzlePos)

		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 190, 90)
		light.Brightness = 2.5
		light.Range = 14
		light.Shadows = false
		light.Parent = flash

		Debris:AddItem(flash, 0.06)
	end

	local enemyHit = hitEnemy == true
	for _, endPos in ipairs(endPositions :: { unknown }) do
		if typeof(endPos) == "Vector3" then
			local att0 = Instance.new("Attachment")
			att0.WorldPosition = muzzlePos
			att0.Parent = Workspace.Terrain

			local att1 = Instance.new("Attachment")
			att1.WorldPosition = endPos
			att1.Parent = Workspace.Terrain

			local beam = Instance.new("Beam")
			beam.Name = "FNABKTracerBeam"
			beam.Attachment0 = att0
			beam.Attachment1 = att1
			beam.Width0 = 0.09
			beam.Width1 = 0.03
			beam.LightEmission = 1
			beam.FaceCamera = true
			beam.Segments = 1
			beam.Color = TRACER_COLOR
			beam.Transparency = TRACER_TRANSPARENCY
			beam.Parent = att0

			Debris:AddItem(att0, 0.08)
			Debris:AddItem(att1, 0.08)
			spawnImpactSparks(endPos, enemyHit)
		end
	end
end)

-- 5. Electro-Baton dual layered Trail + energy glow + melee clash VFX
local BATON_CORE_TRAIL = "FNABKBatonCoreTrail"
local BATON_RIBBON_TRAIL = "FNABKBatonRibbonTrail"
local batonCoreTrail: Trail? = nil
local batonRibbonTrail: Trail? = nil
local batonGlowLight: PointLight? = nil
local batonTrailVersion = 0

local function attachBatonTrail(handle: BasePart)
	local existingCore = handle:FindFirstChild(BATON_CORE_TRAIL)
	local existingRibbon = handle:FindFirstChild(BATON_RIBBON_TRAIL)
	local existingLight = handle:FindFirstChild("FNABKBatonGlow")
	if existingCore and existingCore:IsA("Trail") and existingRibbon and existingRibbon:IsA("Trail") then
		batonCoreTrail = existingCore
		batonRibbonTrail = existingRibbon
		batonGlowLight = if existingLight and existingLight:IsA("PointLight") then existingLight else nil
		return
	end

	local top = handle:FindFirstChild("TrailTop")
	if not top or not top:IsA("Attachment") then
		local att = Instance.new("Attachment")
		att.Name = "TrailTop"
		att.Position = Vector3.new(0, 1.35, 0)
		att.Parent = handle
		top = att
	end

	local mid = handle:FindFirstChild("TrailMid")
	if not mid or not mid:IsA("Attachment") then
		local att = Instance.new("Attachment")
		att.Name = "TrailMid"
		att.Position = Vector3.new(0, 0.2, 0)
		att.Parent = handle
		mid = att
	end

	local bottom = handle:FindFirstChild("TrailBottom")
	if not bottom or not bottom:IsA("Attachment") then
		local att = Instance.new("Attachment")
		att.Name = "TrailBottom"
		att.Position = Vector3.new(0, -0.35, 0)
		att.Parent = handle
		bottom = att
	end

	local core = Instance.new("Trail")
	core.Name = BATON_CORE_TRAIL
	core.Attachment0 = top :: Attachment
	core.Attachment1 = mid :: Attachment
	core.Lifetime = 0.14
	core.LightEmission = 1
	core.MinLength = 0.04
	core.Enabled = false
	core.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(140, 242, 255))
	core.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(1, 1),
	})
	core.Parent = handle
	batonCoreTrail = core

	local ribbon = Instance.new("Trail")
	ribbon.Name = BATON_RIBBON_TRAIL
	ribbon.Attachment0 = top :: Attachment
	ribbon.Attachment1 = bottom :: Attachment
	ribbon.Lifetime = 0.24
	ribbon.LightEmission = 0.9
	ribbon.MinLength = 0.04
	ribbon.Enabled = false
	ribbon.Color = ColorSequence.new(Color3.fromRGB(40, 200, 255), Color3.fromRGB(20, 120, 255))
	ribbon.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	ribbon.Parent = handle
	batonRibbonTrail = ribbon

	local glow = Instance.new("PointLight")
	glow.Name = "FNABKBatonGlow"
	glow.Color = Color3.fromRGB(80, 220, 255)
	glow.Brightness = 0.7
	glow.Range = 6
	glow.Shadows = false
	glow.Parent = handle
	batonGlowLight = glow
end

local function inspectBatonTool(tool: Instance)
	if not tool:IsA("Tool") or tool.Name ~= "Baton" then
		return
	end
	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		attachBatonTrail(handle)
		return
	end
	tool.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Handle" and child:IsA("BasePart") then
			attachBatonTrail(child)
		end
	end)
end

local function watchLocalCharacter(character: Model)
	batonCoreTrail = nil
	batonRibbonTrail = nil
	batonGlowLight = nil
	for _, child in ipairs(character:GetChildren()) do
		inspectBatonTool(child)
	end
	character.ChildAdded:Connect(inspectBatonTool)
	character.ChildRemoved:Connect(function(child: Instance)
		if child:IsA("Tool") and child.Name == "Baton" then
			if batonCoreTrail then
				batonCoreTrail.Enabled = false
			end
			if batonRibbonTrail then
				batonRibbonTrail.Enabled = false
			end
			batonCoreTrail = nil
			batonRibbonTrail = nil
			batonGlowLight = nil
		end
	end)
end

if localPlayer.Character then
	watchLocalCharacter(localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(watchLocalCharacter)

local function activateBatonTrail()
	local core = batonCoreTrail
	local ribbon = batonRibbonTrail
	local glow = batonGlowLight
	batonTrailVersion += 1
	local version = batonTrailVersion
	if core and core.Parent then
		core.Enabled = true
	end
	if ribbon and ribbon.Parent then
		ribbon.Enabled = true
	end
	if glow and glow.Parent and not isReducedFlash() then
		glow.Brightness = 2.2
	end
	task.delay(0.28, function()
		if batonTrailVersion == version then
			if core and core.Parent then
				core.Enabled = false
			end
			if ribbon and ribbon.Parent then
				ribbon.Enabled = false
			end
			if glow and glow.Parent then
				glow.Brightness = 0.7
			end
		end
	end)
end

local function spawnMeleeHitBurst()
	if isReducedFlash() then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	local center = root.CFrame * CFrame.new(0, 0.35, -3.2)
	local flash = createVfxPart("FNABKMeleeHitVFX", Color3.fromRGB(115, 235, 255), 0.15)
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.new(0.45, 0.45, 0.45)
	flash.CFrame = center

	local flashTween = TweenService:Create(
		flash,
		TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(1.5, 1.5, 1.5),
			Transparency = 1,
		}
	)
	flashTween:Play()
	Debris:AddItem(flash, 0.22)

	for i = 1, 3 do
		local color = if i == 2 then Color3.fromRGB(255, 215, 110) else Color3.fromRGB(115, 235, 255)
		local spark = createVfxPart("FNABKMeleeSparkVFX", color, 0.1)
		spark.Size = Vector3.new(0.1, 0.1, 0.55)
		local offset = Vector3.new(rng:NextNumber(-1.4, 1.4), rng:NextNumber(-0.8, 1.2), rng:NextNumber(-1.2, 0.6))
		local targetPos = center.Position + offset
		spark.CFrame = CFrame.lookAt(center.Position, targetPos)

		local sparkTween = TweenService:Create(
			spark,
			TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.lookAt(targetPos, targetPos + offset),
				Transparency = 1,
			}
		)
		sparkTween:Play()
		Debris:AddItem(spark, 0.22)
	end
end

-- 5-segment curved double-layered energy crescent matching the 3-hit martial combo.
local function spawnBatonSlashArc(combo: number)
	if isReducedFlash() then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	local tilt = if combo == 1
		then CFrame.Angles(0, 0, math.rad(-32))
		elseif combo == 2 then CFrame.Angles(0, 0, math.rad(148))
		else CFrame.Angles(0, 0, math.rad(90))
	local coreColor = Color3.new(1, 1, 1)
	local ribbonColor = if combo == 3 then Color3.fromRGB(255, 200, 85) else Color3.fromRGB(45, 200, 255)
	local baseCF = root.CFrame * CFrame.new(0, 0.4, -2.5) * tilt

	for seg = -2, 2 do
		local segAngle = CFrame.Angles(0, math.rad(seg * 18), 0)
		local startCF = baseCF * segAngle * CFrame.new(0, 0, -0.45)
		local endCF = baseCF * segAngle * CFrame.new(0, 0, -1.45)

		local core = createVfxPart("FNABKSlashCoreVFX", coreColor, 0.08)
		core.Size = Vector3.new(1.05, 0.05, 0.16)
		core.CFrame = startCF
		TweenService:Create(core, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = endCF,
			Size = Vector3.new(1.35, 0.03, 0.22),
			Transparency = 1,
		}):Play()
		Debris:AddItem(core, 0.2)

		local ribbon = createVfxPart("FNABKSlashRibbonVFX", ribbonColor, 0.28)
		ribbon.Size = Vector3.new(1.2, 0.08, 0.46)
		ribbon.CFrame = startCF * CFrame.new(0, 0, 0.12)
		TweenService:Create(ribbon, TweenInfo.new(0.19, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = endCF * CFrame.new(0, 0, 0.15),
			Size = Vector3.new(1.55, 0.04, 0.65),
			Transparency = 1,
		}):Play()
		Debris:AddItem(ribbon, 0.21)
	end
end

-- 4-point star-cross clash flare, jagged lightning bolts, ballistic sparks, debris, and double ground shockwave.
local function spawnImpactShockwave(hitPos: Vector3, isDefeat: boolean, targetModel: Instance?)
	local shockColor = if isDefeat then Color3.fromRGB(255, 190, 75) else Color3.fromRGB(95, 232, 255)
	local groundPos = Vector3.new(hitPos.X, hitPos.Y - 2, hitPos.Z)
	local downParams = RaycastParams.new()
	downParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignored: { Instance } = {}
	if localPlayer.Character then
		table.insert(ignored, localPlayer.Character)
	end
	if targetModel and targetModel:IsA("Model") then
		table.insert(ignored, targetModel)
	end
	downParams.FilterDescendantsInstances = ignored
	downParams.RespectCanCollide = true
	local groundHit = Workspace:Raycast(hitPos + Vector3.new(0, 1, 0), Vector3.new(0, -12, 0), downParams)
	if groundHit then
		groundPos = groundHit.Position + Vector3.new(0, 0.06, 0)
	end

	-- Double concentric ground shockwave rings
	for idx = 0, 1 do
		local delaySec = idx * 0.06
		local function emitRing()
			local ring = createVfxPart("FNABKImpactShockwaveVFX", shockColor, if isReducedFlash() then 0.55 else 0.18)
			ring.Shape = Enum.PartType.Cylinder
			ring.Size = Vector3.new(0.14, 1.2, 1.2)
			ring.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
			local endDiam = (if isDefeat then 10.5 else 7.5) * (if idx == 1 then 0.72 else 1)
			TweenService:Create(ring, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.05, endDiam, endDiam),
				Transparency = 1,
			}):Play()
			Debris:AddItem(ring, 0.26)
		end
		if delaySec == 0 then
			emitRing()
		else
			task.delay(delaySec, emitRing)
		end
	end

	if not isReducedFlash() then
		-- 4-point anisotropic star-cross clash flare
		local cam = Workspace.CurrentCamera
		local flareCF = if cam then CFrame.lookAt(hitPos, cam.CFrame.Position) else CFrame.new(hitPos)
		local coreBall = createVfxPart("FNABKClashCoreVFX", Color3.new(1, 1, 1), 0.05)
		coreBall.Shape = Enum.PartType.Ball
		coreBall.Size = Vector3.new(0.65, 0.65, 0.65)
		coreBall.CFrame = flareCF
		TweenService:Create(coreBall, TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(1.8, 1.8, 1.8),
			Transparency = 1,
		}):Play()
		Debris:AddItem(coreBall, 0.14)

		local hBlade = createVfxPart("FNABKClashStarH", shockColor, 0.08)
		hBlade.Size = Vector3.new(if isDefeat then 9.2 else 7.2, 0.14, 0.14)
		hBlade.CFrame = flareCF
		TweenService:Create(hBlade, TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(1.5, 0.04, 0.04),
			Transparency = 1,
		}):Play()
		Debris:AddItem(hBlade, 0.14)

		local vBlade = createVfxPart("FNABKClashStarV", Color3.new(1, 1, 1), 0.08)
		vBlade.Size = Vector3.new(0.14, if isDefeat then 6.8 else 5.2, 0.14)
		vBlade.CFrame = flareCF
		TweenService:Create(vBlade, TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.04, 1.2, 0.04),
			Transparency = 1,
		}):Play()
		Debris:AddItem(vBlade, 0.14)

		local flashLight = Instance.new("PointLight")
		flashLight.Color = shockColor
		flashLight.Brightness = if isDefeat then 4.5 else 3
		flashLight.Range = 18
		flashLight.Shadows = false
		flashLight.Parent = coreBall

		-- Jagged lightning bolts
		local boltCount = if isDefeat then 4 else 2
		for _ = 1, boltCount do
			local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.4, 0.9), rng:NextNumber(-1, 1))
			if dir.Magnitude < 0.01 then
				dir = Vector3.xAxis
			end
			spawnLightningBolt(hitPos, hitPos + dir.Unit * rng:NextNumber(3.5, 6.2), shockColor, 5, 0.14)
		end

		-- Molten ballistic spark shower + ground debris cubes
		spawnBallisticBurst(hitPos, if isDefeat then 16 else 10, Color3.fromRGB(255, 225, 130), 18, 34, 42, 0.36, false)
		local combo = localPlayer:GetAttribute("FNABKSwingCombo")
		if isDefeat or combo == 3 then
			spawnBallisticBurst(groundPos, 6, Color3.fromRGB(50, 56, 64), 10, 22, 55, 0.45, true)
		end
	end

	if targetModel and targetModel:IsA("Model") and targetModel.Parent then
		local prevFlash = targetModel:FindFirstChild("FNABKHitFlash")
		if prevFlash then
			prevFlash:Destroy()
		end
		local hitFlash = Instance.new("Highlight")
		hitFlash.Name = "FNABKHitFlash"
		hitFlash.FillColor = if isDefeat then Color3.fromRGB(255, 215, 130) else Color3.new(1, 1, 1)
		hitFlash.FillTransparency = if isReducedFlash() then 0.65 else 0.18
		hitFlash.OutlineColor = shockColor
		hitFlash.OutlineTransparency = 0
		hitFlash.DepthMode = Enum.HighlightDepthMode.Occluded
		hitFlash.Adornee = targetModel
		hitFlash.Parent = targetModel
		Debris:AddItem(hitFlash, 0.09)
	end
end

localPlayer:GetAttributeChangedSignal("FNABKPreviewCombatHit"):Connect(function()
	local mode = localPlayer:GetAttribute("FNABKPreviewCombatHit")
	if mode == "Hit" or mode == "Defeated" then
		localPlayer:SetAttribute("FNABKPreviewCombatHit", nil)
		local root = getLocalRoot()
		if root then
			spawnImpactShockwave((root.CFrame * CFrame.new(0, 0.5, -4.5)).Position, mode == "Defeated", nil)
		end
	end
end)

localPlayer:GetAttributeChangedSignal("FNABKSwingSeq"):Connect(function()
	local raw = localPlayer:GetAttribute("FNABKSwingCombo")
	local combo = if typeof(raw) == "number" then raw else 1
	activateBatonTrail()
	spawnBatonSlashArc(combo)
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		local character = localPlayer.Character
		local baton = character and character:FindFirstChild("Baton")
		if baton and baton:IsA("Tool") then
			activateBatonTrail()
		end
	end
end)

bindRemote("CombatVFX", function(_attacker: unknown, hitPos: unknown, isDefeat: unknown, targetModel: unknown)
	if typeof(hitPos) ~= "Vector3" then
		return
	end
	spawnImpactShockwave(hitPos, isDefeat == true, if typeof(targetModel) == "Instance" then targetModel else nil)
end)

bindRemote("AttackFeedback", function(code: unknown)
	if code == "Hit" or code == "Defeated" or code == "Miss" then
		activateBatonTrail()
	end
	if code == "Hit" or code == "Defeated" then
		spawnMeleeHitBurst()
	end
end)

-- 6. Medkit / Bandage healing motes
local function spawnHealingMotes()
	local root = getLocalRoot()
	if not root then
		return
	end

	for _ = 1, 6 do
		local mote = createVfxPart("FNABKHealMoteVFX", Color3.fromRGB(65, 230, 175), 0.15)
		mote.Shape = Enum.PartType.Ball
		mote.Size = Vector3.new(0.18, 0.18, 0.18)
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(1.0, 2.1)
		local startPos = root.Position + Vector3.new(math.cos(angle) * radius, rng:NextNumber(-1.6, 0.4), math.sin(angle) * radius)
		local endPos = startPos + Vector3.new(0, rng:NextNumber(2.8, 4.0), 0)
		mote.CFrame = CFrame.new(startPos)

		local tween = TweenService:Create(
			mote,
			TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.new(endPos),
				Transparency = 1,
			}
		)
		tween:Play()
		Debris:AddItem(mote, 0.78)
	end
end

bindRemote("MedkitFeedback", function(code: unknown)
	if code == "MedkitUsed" then
		spawnHealingMotes()
	end
end)

bindRemote("ShareFeedback", function(message: unknown)
	if message == "Bandage applied" then
		spawnHealingMotes()
	end
end)

-- 7. Subtle Night Campus Ambient Motes (Intel Iris Xe Safe)
local ambientHost = Instance.new("Part")
ambientHost.Name = "FNABKAmbientMotesHost"
ambientHost.Size = Vector3.new(26, 8, 26)
ambientHost.Anchored = true
ambientHost.CanCollide = false
ambientHost.CanTouch = false
ambientHost.CanQuery = false
ambientHost.CastShadow = false
ambientHost.Transparency = 1
ambientHost.Parent = Workspace

local ambientEmitter = Instance.new("ParticleEmitter")
ambientEmitter.Name = "FNABKAmbientMotes"
ambientEmitter.Rate = 0
ambientEmitter.Lifetime = NumberRange.new(3, 4.5)
ambientEmitter.Speed = NumberRange.new(0.4, 1.1)
ambientEmitter.SpreadAngle = Vector2.new(180, 180)
ambientEmitter.LightEmission = 0.7
ambientEmitter.LightInfluence = 0.2
ambientEmitter.Color = ColorSequence.new(Color3.fromRGB(245, 225, 165), Color3.fromRGB(150, 230, 215))
ambientEmitter.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.08),
	NumberSequenceKeypoint.new(0.5, 0.14),
	NumberSequenceKeypoint.new(1, 0.04),
})
ambientEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.25, 0.45),
	NumberSequenceKeypoint.new(0.8, 0.55),
	NumberSequenceKeypoint.new(1, 1),
})
ambientEmitter.Parent = ambientHost

local survivalPhaseRef: StringValue? = nil
local function getSurvivalPhase(): string
	if not survivalPhaseRef or not survivalPhaseRef.Parent then
		local roundState = ReplicatedStorage:FindFirstChild("FNABKRoundState")
		local phase = roundState and roundState:FindFirstChild("SurvivalPhase")
		survivalPhaseRef = if phase and phase:IsA("StringValue") then phase else nil
	end
	return if survivalPhaseRef then survivalPhaseRef.Value else "Day"
end

task.spawn(function()
	while true do
		local root = getLocalRoot()
		if root then
			ambientHost.CFrame = CFrame.new(root.Position + Vector3.new(0, 3, 0))
		end

		local hour = Lighting.ClockTime % 24
		local phase = getSurvivalPhase()
		local isNightOrDusk = (hour < 6 or hour >= 16) or phase == "Night" or phase == "SignalGrace"
		ambientEmitter.Rate = if isNightOrDusk and not isReducedFlash() and root ~= nil then 5 else 0

		task.wait(0.5)
	end
end)
