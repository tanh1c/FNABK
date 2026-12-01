--!strict
-- Client-side world VFX: helicopter rotor spin & beacons, firearm tracers/flashes,
-- baton swing trail/bursts, UV/Scanner pulses, healing motes, and ambient motes.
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

local function resolveEquippedToolMuzzle(toolName: string): CFrame?
	local character = localPlayer.Character
	if not character then
		return nil
	end
	local tool = character:FindFirstChild(toolName)
	if not tool or not tool:IsA("Tool") then
		return nil
	end
	local att = tool:FindFirstChild("MuzzleAttachment", true)
	if att and att:IsA("Attachment") then
		return att.WorldCFrame
	end
	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle.CFrame
	end
	return nil
end

local function spawnUVCone()
	if isReducedFlash() then
		return
	end
	local root = getLocalRoot()
	local originCF = resolveEquippedToolMuzzle("UV Device") or (if root then root.CFrame else nil)
	if not originCF then
		return
	end

	local beam = createVfxPart("FNABKUVConeVFX", Color3.fromRGB(165, 95, 255), 0.52)
	beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(10, 2.2, 2.2)
	beam.CFrame = originCF * CFrame.new(0, 0, -5) * CFrame.Angles(0, math.rad(90), 0)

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
		local startCf = originCF * CFrame.new(spreadX * 0.4, spreadY * 0.4, -0.5)
		local endCf = originCF * CFrame.new(spreadX * 2.2, spreadY * 1.8, -6.5 - i * 0.4)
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

local function spawnSingleScannerRing(originCF: CFrame, color: Color3, isMuzzle: boolean)
	local ring = createVfxPart("FNABKScannerRingVFX", color, 0.45)
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.16, 2, 2)
	local yOffset = if isMuzzle then 0 else -2.5
	ring.CFrame = originCF * CFrame.new(0, yOffset, 0) * CFrame.Angles(0, 0, math.rad(90))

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
	local muzzleCF = resolveEquippedToolMuzzle("Scanner")
	local root = getLocalRoot()
	local originCF = muzzleCF or (if root then root.CFrame else nil)
	if not originCF then
		return
	end

	for i = 0, 2 do
		local delaySec = i * 0.10
		if delaySec == 0 then
			spawnSingleScannerRing(originCF, color, muzzleCF ~= nil)
		else
			task.delay(delaySec, function()
				if isReducedFlash() then
					return
				end
				local currentMuzzle = resolveEquippedToolMuzzle("Scanner")
				local currentRoot = getLocalRoot()
				local currentCF = currentMuzzle or (if currentRoot then currentRoot.CFrame else nil)
				if currentCF then
					spawnSingleScannerRing(currentCF, color, currentMuzzle ~= nil)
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
		local originCF = resolveEquippedToolMuzzle("UV Device") or (if root then root.CFrame else nil)
		if originCF then
			for i = 1, 3 do
				local endPos = (originCF * CFrame.new((i - 2) * 2.2, rng:NextNumber(-0.5, 1.0), -9.5)).Position
				spawnLightningBolt(originCF.Position, endPos, Color3.fromRGB(180, 115, 255), 5, 0.16)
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

-- 3. Firearm muzzle flash, barrel smoke, shell ejection, bullet tracer Beam & impact sparks
local TRACER_COLOR = ColorSequence.new(Color3.fromRGB(255, 245, 200), Color3.fromRGB(255, 175, 55))
local TRACER_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.1),
	NumberSequenceKeypoint.new(1, 0.35),
})

local function resolveMuzzleFrame(shooter: unknown, weaponKind: unknown, fallbackOrigin: Vector3): (CFrame, CFrame?)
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
				local muzzleAtt = tool:FindFirstChild("MuzzleAttachment", true)
				local ejectAtt = tool:FindFirstChild("EjectAttachment", true)
				local ejectCF = if ejectAtt and ejectAtt:IsA("Attachment") then ejectAtt.WorldCFrame else nil
				if muzzleAtt and muzzleAtt:IsA("Attachment") then
					return muzzleAtt.WorldCFrame, ejectCF
				end
				local handle = tool:FindFirstChild("Handle")
				if handle and handle:IsA("BasePart") then
					return handle.CFrame, ejectCF
				end
			end
		end
	end
	return CFrame.new(fallbackOrigin), nil
end

local function spawnMuzzleStarAndSmoke(muzzleCF: CFrame, aimDir: Vector3)
	local orientedCF = if aimDir.Magnitude > 0.05
		then CFrame.lookAt(muzzleCF.Position, muzzleCF.Position + aimDir.Unit)
		else muzzleCF

	if not isReducedFlash() then
		local flashCore = createVfxPart("FNABKMuzzleFlashVFX", Color3.fromRGB(255, 220, 130), 0.1)
		flashCore.Shape = Enum.PartType.Ball
		flashCore.Size = Vector3.new(0.45, 0.45, 0.45)
		flashCore.CFrame = orientedCF

		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 190, 90)
		light.Brightness = 2.6
		light.Range = 14
		light.Shadows = false
		light.Parent = flashCore
		Debris:AddItem(flashCore, 0.06)

		-- Directional 3-fin star muzzle flash
		for i = 0, 2 do
			local fin = createVfxPart("FNABKMuzzleFinVFX", Color3.fromRGB(255, 195, 85), 0.12)
			fin.Size = Vector3.new(0.9, 0.12, 0.42)
			fin.CFrame = orientedCF * CFrame.Angles(0, 0, math.rad(i * 60)) * CFrame.new(0, 0, -0.22)
			TweenService:Create(fin, TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(1.25, 0.04, 0.65),
				Transparency = 1,
			}):Play()
			Debris:AddItem(fin, 0.065)
		end
	end

	-- Light barrel smoke puff
	local smoke = createVfxPart("FNABKBarrelSmokeVFX", Color3.fromRGB(165, 172, 180), 0.65)
	smoke.Material = Enum.Material.SmoothPlastic
	smoke.Shape = Enum.PartType.Ball
	smoke.Size = Vector3.new(0.26, 0.26, 0.26)
	smoke.CFrame = orientedCF * CFrame.new(0, 0, -0.25)
	TweenService:Create(smoke, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = orientedCF * CFrame.new(rng:NextNumber(-0.15, 0.15), 0.55, -0.7),
		Size = Vector3.new(0.75, 0.75, 0.75),
		Transparency = 1,
	}):Play()
	Debris:AddItem(smoke, 0.3)
end

local function spawnBrassShellCasing(ejectCF: CFrame)
	local shell = createVfxPart("FNABKShellCasingVFX", Color3.fromRGB(218, 178, 72), 0)
	shell.Material = Enum.Material.Metal
	shell.Size = Vector3.new(0.08, 0.08, 0.22)
	shell.CFrame = ejectCF
	local ejectVel = ejectCF.RightVector * rng:NextNumber(5.5, 8.5)
		+ Vector3.yAxis * rng:NextNumber(4.5, 7.0)
		+ ejectCF.LookVector * rng:NextNumber(-1.5, 1.5)
	table.insert(activeBallistics, {
		part = shell,
		pos = ejectCF.Position,
		vel = ejectVel,
		gravity = 36,
		age = 0,
		lifetime = 0.45,
		spin = Vector3.new(rng:NextNumber(-18, 18), rng:NextNumber(-18, 18), rng:NextNumber(-18, 18)),
		angles = Vector3.zero,
	})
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

	local muzzleCF, ejectCF = resolveMuzzleFrame(shooter, weaponKind, origin)
	local muzzlePos = muzzleCF.Position
	local firstTarget = (endPositions :: { unknown })[1]
	local aimDir = if typeof(firstTarget) == "Vector3" then (firstTarget - muzzlePos) else muzzleCF.LookVector
	spawnMuzzleStarAndSmoke(muzzleCF, aimDir)
	if ejectCF then
		spawnBrassShellCasing(ejectCF)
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
			beam.Width0 = 0.1
			beam.Width1 = 0.025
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

-- 4. Electro-Baton dual layered Trail + energy glow + melee clash VFX
local BATON_CORE_TRAIL = "FNABKBatonCoreTrail"
local BATON_RIBBON_TRAIL = "FNABKBatonRibbonTrail"
local BATON_CRACKLE_NAME = "FNABKBatonCrackle"
local ICE_CYAN = Color3.fromRGB(56, 212, 255)
local SOLAR_GOLD = Color3.fromRGB(255, 202, 85)
local batonCoreTrail: Trail? = nil
local batonRibbonTrail: Trail? = nil
local batonGlowLight: PointLight? = nil
local batonCrackleEmitter: ParticleEmitter? = nil
local batonTrailVersion = 0

local function applyBatonComboColor(combo: number)
	local accent = if combo == 3 then SOLAR_GOLD else ICE_CYAN
	local ribbonEnd = if combo == 3 then Color3.fromRGB(255, 145, 45) else Color3.fromRGB(20, 120, 255)
	if batonCoreTrail and batonCoreTrail.Parent then
		batonCoreTrail.Color = ColorSequence.new(Color3.new(1, 1, 1), accent)
	end
	if batonRibbonTrail and batonRibbonTrail.Parent then
		batonRibbonTrail.Color = ColorSequence.new(accent, ribbonEnd)
	end
	if batonGlowLight and batonGlowLight.Parent then
		batonGlowLight.Color = accent
	end
	if batonCrackleEmitter and batonCrackleEmitter.Parent then
		batonCrackleEmitter.Color = ColorSequence.new(Color3.new(1, 1, 1), accent)
	end
end

local function findOrComputeBatonAttachment(handle: BasePart, preferredName: string, legacyName: string, fallbackPos: Vector3): Attachment
	local preferred = handle:FindFirstChild(preferredName)
	if preferred and preferred:IsA("Attachment") then
		return preferred
	end
	local legacy = handle:FindFirstChild(legacyName)
	if legacy and legacy:IsA("Attachment") then
		return legacy
	end
	local att = Instance.new("Attachment")
	att.Name = preferredName
	att.Position = fallbackPos
	att.Parent = handle
	return att
end

local function attachBatonTrail(handle: BasePart)
	local existingCore = handle:FindFirstChild(BATON_CORE_TRAIL)
	local existingRibbon = handle:FindFirstChild(BATON_RIBBON_TRAIL)
	local existingLight = handle:FindFirstChild("FNABKBatonGlow")
	local existingCrackle = handle:FindFirstChild(BATON_CRACKLE_NAME, true)
	if existingCore and existingCore:IsA("Trail") and existingRibbon and existingRibbon:IsA("Trail") then
		batonCoreTrail = existingCore
		batonRibbonTrail = existingRibbon
		batonGlowLight = if existingLight and existingLight:IsA("PointLight") then existingLight else nil
		batonCrackleEmitter = if existingCrackle and existingCrackle:IsA("ParticleEmitter") then existingCrackle else nil
		return
	end

	local halfY = handle.Size.Y * 0.5
	local top = findOrComputeBatonAttachment(handle, "BatonTipAttachment", "TrailTop", Vector3.new(0, math.max(1.2, halfY), 0))
	local mid = findOrComputeBatonAttachment(handle, "BatonMidAttachment", "TrailMid", Vector3.new(0, math.max(0.2, halfY * 0.2), 0))
	local bottom = findOrComputeBatonAttachment(handle, "BatonBaseAttachment", "TrailBottom", Vector3.new(0, -math.min(0.35, halfY * 0.3), 0))

	local core = Instance.new("Trail")
	core.Name = BATON_CORE_TRAIL
	core.Attachment0 = top
	core.Attachment1 = mid
	core.Lifetime = 0.14
	core.LightEmission = 1
	core.MinLength = 0.04
	core.Enabled = false
	core.Color = ColorSequence.new(Color3.new(1, 1, 1), ICE_CYAN)
	core.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(1, 1),
	})
	core.Parent = handle
	batonCoreTrail = core

	local ribbon = Instance.new("Trail")
	ribbon.Name = BATON_RIBBON_TRAIL
	ribbon.Attachment0 = top
	ribbon.Attachment1 = bottom
	ribbon.Lifetime = 0.24
	ribbon.LightEmission = 0.9
	ribbon.MinLength = 0.04
	ribbon.Enabled = false
	ribbon.Color = ColorSequence.new(ICE_CYAN, Color3.fromRGB(20, 120, 255))
	ribbon.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	ribbon.Parent = handle
	batonRibbonTrail = ribbon

	local glow = Instance.new("PointLight")
	glow.Name = "FNABKBatonGlow"
	glow.Color = ICE_CYAN
	glow.Brightness = 0.7
	glow.Range = 6
	glow.Shadows = false
	glow.Parent = handle
	batonGlowLight = glow

	local crackle = Instance.new("ParticleEmitter")
	crackle.Name = BATON_CRACKLE_NAME
	crackle.Rate = if isReducedFlash() then 0 else 6
	crackle.Lifetime = NumberRange.new(0.14, 0.26)
	crackle.Speed = NumberRange.new(0.6, 1.8)
	crackle.SpreadAngle = Vector2.new(180, 180)
	crackle.LightEmission = 1
	crackle.Color = ColorSequence.new(Color3.new(1, 1, 1), ICE_CYAN)
	crackle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.09),
		NumberSequenceKeypoint.new(1, 0),
	})
	crackle.Parent = top
	batonCrackleEmitter = crackle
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
			batonCrackleEmitter = nil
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

-- Dynamically swept 7-segment curved blade arc animated over 0.16s on RenderStepped.
local function spawnBatonSlashArc(combo: number)
	if isReducedFlash() then
		return
	end
	local root = getLocalRoot()
	if not root then
		return
	end

	local isFinisher = combo == 3
	local coreColor = if isFinisher then Color3.fromRGB(255, 245, 200) else Color3.new(1, 1, 1)
	local ribbonColor = if isFinisher then SOLAR_GOLD else ICE_CYAN
	local tilt = if combo == 1
		then CFrame.Angles(0, 0, math.rad(-34))
		elseif combo == 2 then CFrame.Angles(0, 0, math.rad(146))
		else CFrame.Angles(0, 0, math.rad(90))

	local baseCF = root.CFrame * CFrame.new(0, 0.45, -1.6) * tilt
	local arcRadius = 2.65
	local segCount = 7
	local startAngle = math.rad(-60)
	local endAngle = math.rad(60)
	local duration = 0.16

	type ArcSeg = {
		core: Part,
		ribbon: Part,
		angle: number,
		threshold: number,
	}
	local segments: { ArcSeg } = {}
	for i = 1, segCount do
		local frac = (i - 1) / (segCount - 1)
		local angle = startAngle + (endAngle - startAngle) * frac
		local core = createVfxPart("FNABKSlashCoreVFX", coreColor, 1)
		core.Size = Vector3.new(0.85, 0.05, 0.16)
		local ribbon = createVfxPart("FNABKSlashRibbonVFX", ribbonColor, 1)
		ribbon.Size = Vector3.new(1.0, 0.08, 0.48)
		table.insert(segments, {
			core = core,
			ribbon = ribbon,
			angle = angle,
			threshold = frac * 0.55,
		})
	end

	local elapsed = 0
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt: number)
		elapsed += dt
		local t = math.clamp(elapsed / duration, 0, 1)
		if t >= 1 then
			conn:Disconnect()
			for _, seg in ipairs(segments) do
				seg.core:Destroy()
				seg.ribbon:Destroy()
			end
			return
		end

		for _, seg in ipairs(segments) do
			if t >= seg.threshold then
				local localT = math.clamp((t - seg.threshold) / (1 - seg.threshold), 0, 1)
				local ease = 1 - (1 - localT) * (1 - localT)
				local r = arcRadius + ease * 0.95
				local segCF = baseCF * CFrame.Angles(0, seg.angle, 0) * CFrame.new(0, 0, -r)
				seg.core.CFrame = segCF
				seg.core.Size = Vector3.new(0.85 + ease * 0.4, 0.04, 0.18 + ease * 0.08)
				seg.core.Transparency = math.clamp(0.06 + localT * 0.94, 0, 1)

				seg.ribbon.CFrame = segCF * CFrame.new(0, 0, 0.14)
				seg.ribbon.Size = Vector3.new(1.0 + ease * 0.45, 0.06, 0.5 + ease * 0.25)
				seg.ribbon.Transparency = math.clamp(0.24 + localT * 0.76, 0, 1)
			end
		end
	end)

	if isFinisher then
		local downParams = RaycastParams.new()
		downParams.FilterType = Enum.RaycastFilterType.Exclude
		if localPlayer.Character then
			downParams.FilterDescendantsInstances = { localPlayer.Character }
		end
		downParams.RespectCanCollide = true
		local ahead = (root.CFrame * CFrame.new(0, 1, -3.6)).Position
		local groundHit = Workspace:Raycast(ahead, Vector3.new(0, -10, 0), downParams)
		local groundPos = if groundHit then groundHit.Position + Vector3.new(0, 0.06, 0) else (root.Position + root.CFrame.LookVector * 3.6 - Vector3.new(0, 2.8, 0))

		local slamRing = createVfxPart("FNABKSlamRingVFX", SOLAR_GOLD, 0.18)
		slamRing.Shape = Enum.PartType.Cylinder
		slamRing.Size = Vector3.new(0.14, 1.2, 1.2)
		slamRing.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
		TweenService:Create(slamRing, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.05, 8.2, 8.2),
			Transparency = 1,
		}):Play()
		Debris:AddItem(slamRing, 0.24)

		spawnBallisticBurst(groundPos, 5, Color3.fromRGB(64, 70, 78), 10, 20, 52, 0.42, true)
	end
end

-- 4-point star-cross clash flare, jagged lightning bolts, ballistic sparks, debris, and double ground shockwave.
local function spawnImpactShockwave(hitPos: Vector3, isDefeat: boolean, targetModel: Instance?)
	local npcType = if targetModel and targetModel:IsA("Model") then targetModel:GetAttribute("NPCType") else nil
	local isStudent = npcType == "Student"
	local isMachine = npcType == "Machine"
	local isCreatureOrMimic = npcType == "Creature" or npcType == "Mimic"

	local shockColor = if isStudent
		then Color3.fromRGB(235, 70, 65)
		elseif isMachine or isDefeat then SOLAR_GOLD
		else Color3.fromRGB(95, 232, 255)
	local boltColor = if isMachine then Color3.fromRGB(80, 195, 255) else shockColor
	local sparkColor = if isMachine
		then Color3.fromRGB(255, 200, 75)
		elseif isCreatureOrMimic then Color3.fromRGB(235, 65, 85)
		else Color3.fromRGB(255, 225, 130)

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

	-- Ground shockwave rings (Student: single brief warning red ring; enemies: double concentric rings)
	local ringCount = if isStudent then 1 else 2
	for idx = 0, ringCount - 1 do
		local delaySec = idx * 0.06
		local function emitRing()
			local ring = createVfxPart("FNABKImpactShockwaveVFX", shockColor, if isReducedFlash() then 0.55 else 0.18)
			ring.Shape = Enum.PartType.Cylinder
			ring.Size = Vector3.new(0.14, 1.2, 1.2)
			ring.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
			local endDiam = (if isStudent then 5.2 elseif isDefeat then 10.5 else 7.5) * (if idx == 1 then 0.72 else 1)
			TweenService:Create(ring, TweenInfo.new(if isStudent then 0.18 else 0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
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

	if not isReducedFlash() and not isStudent then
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
			spawnLightningBolt(hitPos, hitPos + dir.Unit * rng:NextNumber(3.5, 6.2), boltColor, 5, 0.14)
		end

		-- Ballistic spark shower + ground debris cubes
		local sparkCount = if isDefeat then 16 else 10
		if isCreatureOrMimic then
			spawnBallisticBurst(hitPos, math.ceil(sparkCount * 0.5), sparkColor, 18, 34, 42, 0.36, false)
			spawnBallisticBurst(hitPos, math.floor(sparkCount * 0.5), ICE_CYAN, 18, 34, 42, 0.36, false)
		else
			spawnBallisticBurst(hitPos, sparkCount, sparkColor, 18, 34, 42, 0.36, false)
		end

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
		hitFlash.FillColor = if isStudent then Color3.fromRGB(235, 70, 65) elseif isDefeat then Color3.fromRGB(255, 215, 130) else Color3.new(1, 1, 1)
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
	applyBatonComboColor(combo)
	batonTrailVersion += 1
	local version = batonTrailVersion
	local glow = batonGlowLight
	if glow and glow.Parent and not isReducedFlash() then
		glow.Brightness = 1.6
	end
	task.delay(0.06, function()
		if batonTrailVersion == version then
			activateBatonTrail()
		end
	end)
end)

localPlayer:GetAttributeChangedSignal("FNABKSwingStrikeSeq"):Connect(function()
	local raw = localPlayer:GetAttribute("FNABKSwingCombo")
	local combo = if typeof(raw) == "number" then raw else 1
	applyBatonComboColor(combo)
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
