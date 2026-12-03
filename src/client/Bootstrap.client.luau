--!strict
-- AC-01/AC-04/AC-05/AC-07/AC-08 client slice: send intent and render server-owned feedback.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(shared:WaitForChild("UITheme"))

local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local attackRequest = remotes:WaitForChild("AttackRequest") :: RemoteEvent
local attackFeedback = remotes:WaitForChild("AttackFeedback") :: RemoteEvent
local uvRequest = remotes:WaitForChild("UVRequest") :: RemoteEvent
local uvFeedback = remotes:WaitForChild("UVFeedback") :: RemoteEvent
local scannerRequest = remotes:WaitForChild("ScannerRequest") :: RemoteEvent
local scannerFeedback = remotes:WaitForChild("ScannerFeedback") :: RemoteEvent
local reviveFeedback = remotes:WaitForChild("ReviveFeedback") :: RemoteEvent
local medkitFeedback = remotes:WaitForChild("MedkitFeedback") :: RemoteEvent
local medkitRequest = remotes:WaitForChild("MedkitRequest") :: RemoteEvent
local objectiveHint = remotes:WaitForChild("ObjectiveHint") :: RemoteEvent
local movementRequest = remotes:WaitForChild("MovementRequest") :: RemoteEvent

local FEEDBACK: { [string]: { text: string, color: Color3 } } = {
	Hit = { text = "HIT", color = Color3.fromRGB(140, 220, 180) },
	FriendlyHit = { text = "TEAMMATE HIT", color = UITheme.Colors.Warning },
	Defeated = { text = "ENEMY DEFEATED", color = Color3.fromRGB(140, 220, 180) },
	WrongfulHit = { text = "WRONGFUL HIT", color = UITheme.Colors.Danger },
	Miss = { text = "BATON MISS", color = UITheme.Colors.TextMuted },
	OutOfRange = { text = "OUT OF RANGE", color = UITheme.Colors.Warning },
	Blocked = { text = "LINE OF SIGHT BLOCKED", color = UITheme.Colors.Warning },
	NoBaton = { text = "EQUIP BATON (KEY 1)", color = UITheme.Colors.Warning },
	Rejected = { text = "ATTACK REJECTED", color = UITheme.Colors.Danger },
	UVStunned = { text = "MIMIC STUNNED", color = Color3.fromRGB(145, 200, 255) },
	UVAlreadyStunned = { text = "MIMIC ALREADY STUNNED", color = Color3.fromRGB(145, 200, 255) },
	UVNoDevice = { text = "UV DEVICE MISSING", color = UITheme.Colors.Warning },
	UVOutOfRange = { text = "UV OUT OF RANGE", color = UITheme.Colors.Warning },
	UVBlocked = { text = "UV LINE OF SIGHT BLOCKED", color = UITheme.Colors.Warning },
	UVMiss = { text = "UV MISS", color = UITheme.Colors.TextMuted },
	UVCooldown = { text = "UV RECHARGING", color = UITheme.Colors.TextMuted },
	UVRejected = { text = "UV REQUEST REJECTED", color = UITheme.Colors.Danger },
	ScanStarted = { text = "SCANNING NPC", color = Color3.fromRGB(145, 200, 255) },
	ScanAnomaly = { text = "ANOMALY SUSPECTED", color = UITheme.Colors.Warning },
	ScanClear = { text = "NO ANOMALY FOUND", color = Color3.fromRGB(140, 220, 180) },
	ScanNoScanner = { text = "SCANNER MISSING", color = UITheme.Colors.Warning },
	ScanOutOfRange = { text = "SCANNER OUT OF RANGE", color = UITheme.Colors.Warning },
	ScanBlocked = { text = "SCANNER LINE OF SIGHT BLOCKED", color = UITheme.Colors.Warning },
	ScanInterrupted = { text = "SCAN INTERRUPTED", color = UITheme.Colors.Warning },
	ScanMiss = { text = "SCANNER MISS", color = UITheme.Colors.TextMuted },
	ScanCooldown = { text = "SCANNER RECHARGING", color = UITheme.Colors.TextMuted },
	ScanRejected = { text = "SCAN REQUEST REJECTED", color = UITheme.Colors.Danger },
	LibraryLocked = { text = "LIBRARY LOCKED", color = UITheme.Colors.Warning },
	LibraryClue = { text = "EVIDENCE", color = Color3.fromRGB(145, 200, 255) },
	LibraryNeedEvidence = { text = "MORE EVIDENCE NEEDED", color = UITheme.Colors.Warning },
	LibraryWrongAccusation = { text = "NO ANOMALY FOUND", color = UITheme.Colors.Warning },
	LibraryMimicIdentified = { text = "MIMIC IDENTIFIED", color = Color3.fromRGB(140, 220, 180) },
	LibraryComplete = { text = "LIBRARY COMPLETE", color = Color3.fromRGB(140, 220, 180) },
	LibraryBlocked = { text = "NPC NOT VISIBLE", color = UITheme.Colors.Warning },
	LibraryRejected = { text = "INTERACTION REJECTED", color = UITheme.Colors.Danger },
	B4Locked = { text = "B4 LOCKED", color = UITheme.Colors.Warning },
	B4FuseCollected = { text = "FUSE COLLECTED", color = Color3.fromRGB(145, 200, 255) },
	B4NeedFuse = { text = "GENERATOR NEEDS FUSE", color = UITheme.Colors.Warning },
	B4PowerRestored = { text = "B4 POWER RESTORED", color = Color3.fromRGB(140, 220, 180) },
	B4Complete = { text = "B4 COMPLETE", color = Color3.fromRGB(140, 220, 180) },
	B4Blocked = { text = "GENERATOR NOT VISIBLE", color = UITheme.Colors.Warning },
	B4Rejected = { text = "B4 INTERACTION REJECTED", color = UITheme.Colors.Danger },
	GateLocked = { text = "GATE LOCKED", color = UITheme.Colors.Warning },
	GateHoldCancelled = { text = "GATE HOLD CANCELLED", color = UITheme.Colors.Warning },
	GateOpened = { text = "GATE 1 OPEN", color = Color3.fromRGB(140, 220, 180) },
	GateRejected = { text = "GATE INTERACTION REJECTED", color = UITheme.Colors.Danger },
	RoundWon = { text = "GROUP RESCUE", color = Color3.fromRGB(140, 220, 180) },
	RoundLost = { text = "RUN FAILED", color = UITheme.Colors.Danger },
	Downed = { text = "DOWNED", color = UITheme.Colors.Warning },
	Eliminated = { text = "ELIMINATED", color = UITheme.Colors.Danger },
	ReviveCancelled = { text = "REVIVE CANCELLED", color = UITheme.Colors.Warning },
	ReviveRejected = { text = "REVIVE REJECTED", color = UITheme.Colors.Danger },
	ReviveSuccess = { text = "TEAMMATE REVIVED", color = Color3.fromRGB(140, 220, 180) },
	YouWereRevived = { text = "YOU WERE REVIVED", color = Color3.fromRGB(140, 220, 180) },
	MedkitPickedUp = { text = "MEDKIT COLLECTED", color = Color3.fromRGB(140, 220, 180) },
	SupplyPickedUp = { text = "SUPPLY COLLECTED", color = Color3.fromRGB(140, 220, 180) },
	SupplyTaken = { text = "SUPPLY ALREADY TAKEN", color = UITheme.Colors.Warning },
	MedkitUsed = { text = "MEDKIT USED", color = Color3.fromRGB(140, 220, 180) },
	MedkitFull = { text = "INVENTORY FULL", color = UITheme.Colors.Warning },
	MedkitNoItem = { text = "NO MEDKIT", color = UITheme.Colors.Warning },
	MedkitFullHealth = { text = "HEALTH ALREADY FULL", color = UITheme.Colors.Warning },
	MedkitRejected = { text = "MEDKIT UNAVAILABLE", color = UITheme.Colors.Danger },
	QuestComplete = { text = "SURVIVOR HELPED", color = Color3.fromRGB(140, 220, 180) },
	QuestUnavailable = { text = "REQUEST UNAVAILABLE", color = UITheme.Colors.Warning },
	ObjectiveHint = { text = "HINT", color = Color3.fromRGB(145, 200, 255) },
}

local feedbackGui = UITheme.createScreenGui("FNABKCombatFeedback", 10)
local feedbackLabel = UITheme.createLabel(
	feedbackGui,
	"Message",
	UDim2.fromOffset(390, 42),
	UDim2.new(0.5, 0, 1, -64),
	Vector2.new(0.5, 1),
	16
)
feedbackLabel.Visible = false
local feedbackVersion = 0

-- Center crosshair (visible while holding Baton or a firearm) + hitmarker flash.
local crosshair = Instance.new("Frame")
crosshair.Name = "Crosshair"
crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
crosshair.Position = UDim2.fromScale(0.5, 0.5)
crosshair.Size = UDim2.fromOffset(26, 26)
crosshair.BackgroundTransparency = 1
crosshair.Visible = false
crosshair.Parent = feedbackGui

local function addReticleBar(parent: Instance, size: UDim2, pos: UDim2, rotation: number?, color: Color3?): Frame
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = pos
	bar.Size = size
	bar.Rotation = rotation or 0
	bar.BackgroundColor3 = color or UITheme.Colors.TextPrimary
	bar.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(8, 14, 22)
	stroke.Thickness = 1
	stroke.Transparency = 0.35
	stroke.Parent = bar
	bar.Parent = parent
	return bar
end

local topBar = addReticleBar(crosshair, UDim2.fromOffset(2, 6), UDim2.new(0.5, 0, 0.5, -8))
local bottomBar = addReticleBar(crosshair, UDim2.fromOffset(2, 6), UDim2.new(0.5, 0, 0.5, 8))
local leftBar = addReticleBar(crosshair, UDim2.fromOffset(6, 2), UDim2.new(0.5, -8, 0.5, 0))
local rightBar = addReticleBar(crosshair, UDim2.fromOffset(6, 2), UDim2.new(0.5, 8, 0.5, 0))
addReticleBar(crosshair, UDim2.fromOffset(2, 2), UDim2.fromScale(0.5, 0.5), 0, UITheme.Colors.Accent)
local crosshairKick = 0
local currentSpread = 7

local hitmarker = Instance.new("Frame")
hitmarker.Name = "Hitmarker"
hitmarker.AnchorPoint = Vector2.new(0.5, 0.5)
hitmarker.Position = UDim2.fromScale(0.5, 0.5)
hitmarker.Size = UDim2.fromOffset(28, 28)
hitmarker.BackgroundTransparency = 1
hitmarker.Visible = false
hitmarker.Parent = feedbackGui

local hitmarkerTicks: { Frame } = {
	addReticleBar(hitmarker, UDim2.fromOffset(2, 8), UDim2.new(0.5, -6, 0.5, -6), -45),
	addReticleBar(hitmarker, UDim2.fromOffset(2, 8), UDim2.new(0.5, 6, 0.5, -6), 45),
	addReticleBar(hitmarker, UDim2.fromOffset(2, 8), UDim2.new(0.5, -6, 0.5, 6), 45),
	addReticleBar(hitmarker, UDim2.fromOffset(2, 8), UDim2.new(0.5, 6, 0.5, 6), -45),
}
local hitmarkerVersion = 0
local function flashHitmarker(isDefeat: boolean)
	hitmarkerVersion += 1
	local version = hitmarkerVersion
	local reduced = localPlayer:GetAttribute("FNABKReducedFlash") == true
	local color = if reduced
		then UITheme.Colors.TextMuted
		elseif isDefeat then UITheme.Colors.Warning
		else UITheme.Colors.TextPrimary
	local duration = if reduced then 0.08 else 0.16
	for _, tickBar in ipairs(hitmarkerTicks) do
		tickBar.BackgroundColor3 = color
	end
	hitmarker.Visible = true
	task.delay(duration, function()
		if hitmarkerVersion == version and hitmarker.Parent then
			hitmarker.Visible = false
		end
	end)
end

-- Full-screen red damage vignette pulse when the local humanoid loses HP.
local damageVignette = Instance.new("Frame")
damageVignette.Name = "DamageVignette"
damageVignette:SetAttribute("NoResponsiveScale", true)
damageVignette.Size = UDim2.fromScale(1, 1)
damageVignette.Position = UDim2.fromScale(0, 0)
damageVignette.BackgroundTransparency = 1
damageVignette.ZIndex = 1
damageVignette.Visible = false
damageVignette.Parent = feedbackGui

local vignetteEdges: { Frame } = {}
local function createVignetteEdge(name: string, size: UDim2, pos: UDim2, rotation: number): Frame
	local edge = Instance.new("Frame")
	edge.Name = name
	edge.Size = size
	edge.Position = pos
	edge.BackgroundColor3 = UITheme.Colors.Danger
	edge.BackgroundTransparency = 1
	edge.BorderSizePixel = 0
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = edge
	edge.Parent = damageVignette
	table.insert(vignetteEdges, edge)
	return edge
end

createVignetteEdge("TopEdge", UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0), 90)
createVignetteEdge("BottomEdge", UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0.84), 270)
createVignetteEdge("LeftEdge", UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0, 0), 0)
createVignetteEdge("RightEdge", UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0.88, 0), 180)

local vignetteVersion = 0
local function pulseDamageVignette()
	vignetteVersion += 1
	local version = vignetteVersion
	local reduced = localPlayer:GetAttribute("FNABKReducedFlash") == true
	local startTransparency = if reduced then 0.72 else 0.25
	damageVignette.Visible = true
	for _, edge in ipairs(vignetteEdges) do
		edge.BackgroundTransparency = startTransparency
		TweenService:Create(
			edge,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		):Play()
	end
	task.delay(0.42, function()
		if vignetteVersion == version and damageVignette.Parent then
			damageVignette.Visible = false
		end
	end)
end

-- Directional damage indicator ring (160x160 centered, rotated toward nearest threat).
local damageRing = Instance.new("Frame")
damageRing.Name = "DamageIndicatorRing"
damageRing.AnchorPoint = Vector2.new(0.5, 0.5)
damageRing.Position = UDim2.fromScale(0.5, 0.5)
damageRing.Size = UDim2.fromOffset(160, 160)
damageRing.BackgroundTransparency = 1
damageRing.ZIndex = 4
damageRing.Visible = false
damageRing.Parent = feedbackGui

local chevronLeft = Instance.new("Frame")
chevronLeft.Name = "ChevronLeft"
chevronLeft.AnchorPoint = Vector2.new(0.5, 0.5)
chevronLeft.Position = UDim2.new(0.5, -5, 0, 6)
chevronLeft.Size = UDim2.fromOffset(14, 3)
chevronLeft.Rotation = -35
chevronLeft.BackgroundColor3 = UITheme.Colors.Danger
chevronLeft.BorderSizePixel = 0
chevronLeft.ZIndex = 4
chevronLeft.Parent = damageRing

local chevronRight = Instance.new("Frame")
chevronRight.Name = "ChevronRight"
chevronRight.AnchorPoint = Vector2.new(0.5, 0.5)
chevronRight.Position = UDim2.new(0.5, 5, 0, 6)
chevronRight.Size = UDim2.fromOffset(14, 3)
chevronRight.Rotation = 35
chevronRight.BackgroundColor3 = UITheme.Colors.Danger
chevronRight.BorderSizePixel = 0
chevronRight.ZIndex = 4
chevronRight.Parent = damageRing

local function getModelPosition(model: Model): Vector3?
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local anyPart = model:FindFirstChildWhichIsA("BasePart")
	return if anyPart then anyPart.Position else nil
end

local function findNearestHostilePosition(origin: Vector3): Vector3?
	local bestPos: Vector3? = nil
	local bestDistSq = 50 * 50
	local function considerModel(model: Model)
		local pos = getModelPosition(model)
		if not pos then
			return
		end
		local delta = pos - origin
		local distSq = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
		if distSq <= bestDistSq then
			bestDistSq = distSq
			bestPos = pos
		end
	end

	local graybox = Workspace:FindFirstChild("FNABKGraybox")
	if graybox then
		for _, childName in ipairs({ "WaveAttackers", "Mimic", "ListeningCreature", "PatrolMachine" }) do
			local target = graybox:FindFirstChild(childName)
			if target then
				if target:IsA("Model") then
					considerModel(target)
				else
					for _, desc in ipairs(target:GetChildren()) do
						if desc:IsA("Model") then
							considerModel(desc)
						end
					end
				end
			end
		end
	end
	local topCreature = Workspace:FindFirstChild("ListeningCreature")
	if topCreature and topCreature:IsA("Model") then
		considerModel(topCreature)
	end
	return bestPos
end

local damageRingVersion = 0
local function showDamageIndicator()
	local character = localPlayer.Character
	local camera = Workspace.CurrentCamera
	if not character or not camera then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local threatPos = findNearestHostilePosition(root.Position)
	if not threatPos then
		return
	end
	local look = camera.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local flatThreat = Vector3.new(threatPos.X - root.Position.X, 0, threatPos.Z - root.Position.Z)
	if flatLook.Magnitude < 1e-4 or flatThreat.Magnitude < 1e-4 then
		return
	end
	local camForward = flatLook.Unit
	local camRight = Vector3.new(-camForward.Z, 0, camForward.X)
	local toThreat = flatThreat.Unit
	local angle = math.atan2(camRight:Dot(toThreat), camForward:Dot(toThreat))

	damageRingVersion += 1
	local version = damageRingVersion
	local reduced = localPlayer:GetAttribute("FNABKReducedFlash") == true
	local startTransp = if reduced then 0.6 else 0.1
	damageRing.Rotation = math.deg(angle)
	damageRing.Visible = true
	for _, chev in ipairs({ chevronLeft, chevronRight }) do
		chev.BackgroundTransparency = startTransp
		TweenService:Create(
			chev,
			TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		):Play()
	end
	task.delay(0.87, function()
		if damageRingVersion == version and damageRing.Parent then
			damageRing.Visible = false
		end
	end)
end

-- Round HUD + Top-Right status stack + Bottom-Left vitals stack + Controls Help overlay.
local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local roundStatus = roundState:WaitForChild("RoundStatus") :: StringValue
local roundTimeRemaining = roundState:WaitForChild("RoundTimeRemaining") :: IntValue
local survivalDay = roundState:WaitForChild("SurvivalDay") :: IntValue
local survivalPhase = roundState:WaitForChild("SurvivalPhase") :: StringValue

local roundGui = UITheme.createScreenGui("FNABKRoundHUD", 5)

local roundHud = UITheme.createLabel(
	roundGui,
	"Status",
	UDim2.fromOffset(470, 40),
	UDim2.new(0.5, 0, 0, 8),
	Vector2.new(0.5, 0),
	18
)
UITheme.addCornerBrackets(roundHud, UITheme.Colors.AccentGlow, 8)
local phaseSunIcon = UITheme.createIcon(roundHud, "Sun", 16, UITheme.Colors.AccentGlow)
phaseSunIcon.AnchorPoint = Vector2.new(0, 0.5)
phaseSunIcon.Position = UDim2.new(0, 8, 0.5, 0)
local phaseMoonIcon = UITheme.createIcon(roundHud, "Moon", 16, UITheme.Colors.Danger)
phaseMoonIcon.AnchorPoint = Vector2.new(0, 0.5)
phaseMoonIcon.Position = UDim2.new(0, 8, 0.5, 0)
phaseMoonIcon.Visible = false
local phaseProgressTrack = Instance.new("Frame")
phaseProgressTrack.Name = "PhaseProgressTrack"
phaseProgressTrack.AnchorPoint = Vector2.new(0, 1)
phaseProgressTrack.Position = UDim2.new(0, 0, 1, 0)
phaseProgressTrack.Size = UDim2.new(1, 0, 0, 3)
phaseProgressTrack.BackgroundColor3 = UITheme.Colors.SurfaceAlt
phaseProgressTrack.BorderSizePixel = 0
phaseProgressTrack.ClipsDescendants = true
local trackCorner = Instance.new("UICorner")
trackCorner.CornerRadius = UDim.new(0, 2)
trackCorner.Parent = phaseProgressTrack
phaseProgressTrack.Parent = roundHud

local phaseProgressFill = Instance.new("Frame")
phaseProgressFill.Name = "PhaseProgressFill"
phaseProgressFill.Size = UDim2.fromScale(1, 1)
phaseProgressFill.BackgroundColor3 = UITheme.Colors.Accent
phaseProgressFill.BorderSizePixel = 0
local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(0, 2)
fillCorner.Parent = phaseProgressFill
phaseProgressFill.Parent = phaseProgressTrack

local objectiveHud = UITheme.createLabel(
	roundGui,
	"Objective",
	UDim2.fromOffset(470, 26),
	UDim2.new(0.5, 0, 0, 52),
	Vector2.new(0.5, 0),
	14
)
objectiveHud.BackgroundColor3 = UITheme.Colors.SurfaceAlt
local objectives: Folder? = nil

-- Top-Right stack (X=1, -12, Anchor (1, 0)): Trust -> 2x2 Dock (INV [TAB] / MAP [M] / HELP [F1] / MENU [F4])
local trustHud = UITheme.createLabel(
	roundGui,
	"Trust",
	UDim2.fromOffset(196, 30),
	UDim2.new(1, -12, 0, 56),
	Vector2.new(1, 0),
	14
)
UITheme.stylePassiveBadge(trustHud, UITheme.Colors.Accent)
trustHud.Text = "TRUST —"
task.spawn(function()
	local trust = roundState:WaitForChild("Trust") :: IntValue
	local function refreshTrust()
		local tier = if trust.Value >= 70 then "NORMAL" elseif trust.Value >= 30 then "WARY" else "NO TRADE"
		local tierColor = if trust.Value >= 70
			then UITheme.Colors.Accent
			elseif trust.Value >= 30 then UITheme.Colors.Warning
			else UITheme.Colors.Danger
		trustHud.Text = string.format("TRUST %d | %s", trust.Value, tier)
		trustHud.TextColor3 = if trust.Value >= 70
			then UITheme.Colors.TextPrimary
			elseif trust.Value >= 30 then UITheme.Colors.Warning
			else UITheme.Colors.Danger
		local accentBar = trustHud:FindFirstChild("AccentBar")
		if accentBar and accentBar:IsA("Frame") then
			accentBar.BackgroundColor3 = tierColor
		end
	end
	trust.Changed:Connect(refreshTrust)
	refreshTrust()
end)

local mapButton = UITheme.createButton(
	roundGui,
	"MapToggle",
	"MAP [M]",
	UDim2.fromOffset(96, 30),
	UDim2.new(1, -12, 0, 92),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)
mapButton.Activated:Connect(function()
	localPlayer:SetAttribute("FNABKToggleMap", true)
	local bus = SoundService:FindFirstChild("FNABKAudioBus")
	if bus and bus:IsA("BindableEvent") then
		bus:Fire("UIClick")
	end
end)

local controlsButton = UITheme.createButton(
	roundGui,
	"ControlsToggle",
	"HELP [F1]",
	UDim2.fromOffset(96, 30),
	UDim2.new(1, -112, 0, 126),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

-- Controls Help overlay (toggled by F1 or the CONTROLS [F1] button).
local controlsOverlay = Instance.new("Frame")
controlsOverlay.Name = "ControlsOverlay"
controlsOverlay.AnchorPoint = Vector2.new(0.5, 0.5)
controlsOverlay.Position = UDim2.fromScale(0.5, 0.5)
controlsOverlay.Size = UDim2.fromOffset(520, 534)
controlsOverlay.ZIndex = 20
controlsOverlay.Visible = false
UITheme.stylePanel(controlsOverlay, UITheme.Colors.Surface, 12)
controlsOverlay.Parent = roundGui

local controlsHeader = Instance.new("TextLabel")
controlsHeader.Name = "Header"
controlsHeader.Size = UDim2.new(1, -108, 0, 32)
controlsHeader.Position = UDim2.fromOffset(0, 0)
controlsHeader.BackgroundTransparency = 1
controlsHeader.Text = "CONTROLS & KEYBINDS"
controlsHeader.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(controlsHeader, 18, UITheme.Colors.TextPrimary)
controlsHeader.Parent = controlsOverlay

local controlsClose = UITheme.createButton(
	controlsOverlay,
	"Close",
	"CLOSE [F1]",
	UDim2.fromOffset(100, 30),
	UDim2.new(1, 0, 0, 0),
	Vector2.new(1, 0),
	UITheme.Colors.Danger
)

local KEYBIND_ROWS: { { string } } = {
	{ "WASD", "Move" },
	{ "Shift", "Sprint" },
	{ "C", "Crouch" },
	{ "LMB", "Attack / Fire" },
	{ "R", "Reload Firearm" },
	{ "H", "Use Medkit" },
	{ "Tab / B", "Inventory" },
	{ "M", "Campus Map" },
	{ "N", "Toggle Minimap" },
	{ "E", "Interact / Revive" },
	{ "F", "UV Device" },
	{ "Q", "Scanner" },
	{ "G", "Rescue Station / Signal" },
	{ "P", "Base Power" },
	{ "L", "Barricade" },
	{ "V", "Bag Weapon" },
	{ "K", "Survivor Info" },
	{ "[ / ]", "Spectate Prev / Next" },
	{ "F1", "Toggle Controls Help" },
	{ "F2", "Range Guide (Studio)" },
	{ "F3", "Perf Overlay (SURV-12)" },
	{ "Shift+F3", "15s FPS Benchmark" },
	{ "F4", "Menu & Audio Settings" },
}

local keyList = Instance.new("Frame")
keyList.Name = "KeyList"
keyList.Position = UDim2.fromOffset(0, 40)
keyList.Size = UDim2.new(1, 0, 1, -40)
keyList.BackgroundTransparency = 1
keyList.Parent = controlsOverlay

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.new(0.49, 0, 0, 32)
grid.CellPadding = UDim2.new(0.02, 0, 0, 6)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = keyList

for index, pair in ipairs(KEYBIND_ROWS) do
	local row = Instance.new("Frame")
	row.Name = "Row" .. index
	row.LayoutOrder = index
	UITheme.stylePanel(row, UITheme.Colors.SurfaceAlt, 4)
	row.Parent = keyList

	local keyBadge = Instance.new("TextLabel")
	keyBadge.Size = UDim2.new(0, 74, 1, 0)
	keyBadge.BackgroundColor3 = UITheme.Colors.Accent
	keyBadge.BackgroundTransparency = 0.25
	keyBadge.BorderSizePixel = 0
	keyBadge.Text = pair[1]
	UITheme.styleText(keyBadge, 13, UITheme.Colors.TextPrimary)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = keyBadge
	keyBadge.Parent = row

	local desc = Instance.new("TextLabel")
	desc.Position = UDim2.fromOffset(82, 0)
	desc.Size = UDim2.new(1, -84, 1, 0)
	desc.BackgroundTransparency = 1
	desc.Text = pair[2]
	desc.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(desc, 13, UITheme.Colors.TextMuted)
	desc.Parent = row
end

local function toggleControlsOverlay()
	UITheme.setModalVisible(controlsOverlay, not controlsOverlay.Visible)
end
controlsButton.Activated:Connect(toggleControlsOverlay)
controlsClose.Activated:Connect(function()
	UITheme.setModalVisible(controlsOverlay, false)
end)

-- Bottom-Left vitals stack (X=0, 12, Anchor (0, 1)): HealthStatus -> StaminaStatus -> NeedsLabel (InventoryHud)
local function createBarHud(name: string, size: UDim2, pos: UDim2, fillColor: Color3, iconKind: string): (Frame, Frame, TextLabel)
	local container = Instance.new("Frame")
	container.Name = name
	container.AnchorPoint = Vector2.new(0, 1)
	container.Position = pos
	container.Size = size
	container.ClipsDescendants = true
	UITheme.stylePanel(container, UITheme.Colors.Surface)
	container.Parent = roundGui

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = fillColor
	fill.BackgroundTransparency = 0.45
	fill.BorderSizePixel = 0
	fill.ZIndex = 2
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 7)
	fillCorner.Parent = fill
	fill.Parent = container

	local icon = UITheme.createIcon(container, iconKind, 14, UITheme.Colors.TextPrimary)
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 6, 0.5, 0)
	icon.ZIndex = 4

	local text = Instance.new("TextLabel")
	text.Name = "Label"
	text.Size = UDim2.new(1, -28, 1, 0)
	text.Position = UDim2.fromOffset(24, 0)
	text.BackgroundTransparency = 1
	text.ZIndex = 4
	UITheme.styleText(text, 14, UITheme.Colors.TextPrimary)
	text.Parent = container
	return container, fill, text
end

local healthPanel, healthFill, healthLabel = createBarHud(
	"HealthStatus",
	UDim2.fromOffset(230, 32),
	UDim2.new(0, 12, 1, -16),
	UITheme.Colors.Accent,
	"Medkit"
)
local healthStroke = healthPanel:FindFirstChild("PanelStroke") :: UIStroke?

local healthLagFill = Instance.new("Frame")
healthLagFill.Name = "LagFill"
healthLagFill.Size = UDim2.fromScale(1, 1)
healthLagFill.BackgroundColor3 = Color3.fromRGB(245, 240, 230)
healthLagFill.BackgroundTransparency = 0.35
healthLagFill.BorderSizePixel = 0
healthLagFill.ZIndex = 1
local lagCorner = Instance.new("UICorner")
lagCorner.CornerRadius = UDim.new(0, 7)
lagCorner.Parent = healthLagFill
healthLagFill.Parent = healthPanel

for seg = 1, 4 do
	local divider = Instance.new("Frame")
	divider.Name = "Segment_" .. tostring(seg)
	divider.Position = UDim2.fromScale(seg * 0.2, 0)
	divider.Size = UDim2.new(0, 1, 1, 0)
	divider.BackgroundColor3 = UITheme.Colors.SurfaceDeep
	divider.BackgroundTransparency = 0.72
	divider.BorderSizePixel = 0
	divider.ZIndex = 3
	divider.Parent = healthPanel
end

local _, staminaFill, staminaLabel = createBarHud(
	"StaminaStatus",
	UDim2.fromOffset(230, 28),
	UDim2.new(0, 12, 1, -54),
	UITheme.Colors.Accent,
	"Bolt"
)

local activeHumanoid: Humanoid? = nil
local lastHealthRatio = 1
local healthLagTween: Tween? = nil
local lowHealthPulseActive = false

local function updateHealthLag(targetRatio: number)
	if healthLagTween then
		healthLagTween:Cancel()
		healthLagTween = nil
	end
	if targetRatio < lastHealthRatio - 0.005 then
		healthLagTween = TweenService:Create(
			healthLagFill,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(targetRatio, 1) }
		)
		if healthLagTween then
			healthLagTween:Play()
		end
	else
		healthLagFill.Size = UDim2.fromScale(targetRatio, 1)
	end
	lastHealthRatio = targetRatio
end

local function refreshHealthHud()
	local downed = localPlayer:GetAttribute("FNABKDowned") == true
	local eliminated = localPlayer:GetAttribute("FNABKEliminated") == true
	local respawnsRaw = localPlayer:GetAttribute("FNABKRespawns")
	local respawns = if typeof(respawnsRaw) == "number" then math.max(0, math.floor(respawnsRaw)) else 3
	local hp = if activeHumanoid then math.max(0, math.ceil(activeHumanoid.Health)) else 100
	local maxHp = if activeHumanoid and activeHumanoid.MaxHealth > 0 then math.ceil(activeHumanoid.MaxHealth) else 100
	local ratio = math.clamp(hp / math.max(1, maxHp), 0, 1)

	if eliminated then
		healthFill.Size = UDim2.fromScale(0, 1)
		healthFill.BackgroundColor3 = UITheme.Colors.Danger
		healthLabel.Text = "ELIMINATED  |  0 LIVES"
		healthLabel.TextColor3 = UITheme.Colors.Danger
		updateHealthLag(0)
		lowHealthPulseActive = false
	elseif downed then
		local downedRatio = math.max(0.08, ratio)
		healthFill.Size = UDim2.fromScale(downedRatio, 1)
		healthFill.BackgroundColor3 = UITheme.Colors.Warning
		healthLabel.Text = string.format("DOWNED  |  LIVES %d", respawns)
		healthLabel.TextColor3 = UITheme.Colors.Warning
		updateHealthLag(downedRatio)
		lowHealthPulseActive = false
	else
		healthFill.Size = UDim2.fromScale(ratio, 1)
		healthFill.BackgroundColor3 = if ratio > 0.5
			then UITheme.Colors.Accent
			elseif ratio > 0.25 then UITheme.Colors.Warning
			else UITheme.Colors.Danger
		healthLabel.Text = string.format("HP %d/%d  |  LIVES %d", hp, maxHp, respawns)
		healthLabel.TextColor3 = if ratio <= 0.25 then UITheme.Colors.Danger else UITheme.Colors.TextPrimary
		updateHealthLag(ratio)
		lowHealthPulseActive = hp > 0 and hp <= 30
	end
	if not lowHealthPulseActive and healthStroke then
		healthStroke.Color = UITheme.Colors.Accent
		healthStroke.Transparency = 0.55
	end
end

local function refreshStaminaHud()
	local raw = localPlayer:GetAttribute("FNABKStamina")
	local stamina = if typeof(raw) == "number" then math.clamp(math.floor(raw), 0, 100) else 100
	local crouching = localPlayer:GetAttribute("FNABKCrouching") == true
	staminaFill.Size = UDim2.fromScale(stamina / 100, 1)
	staminaFill.BackgroundColor3 = if stamina <= 20 then UITheme.Colors.Warning else UITheme.Colors.Accent
	staminaLabel.Text = string.format("STAMINA %d/100%s", stamina, if crouching then " | CROUCH" else "")
end

localPlayer:GetAttributeChangedSignal("FNABKStamina"):Connect(refreshStaminaHud)
localPlayer:GetAttributeChangedSignal("FNABKCrouching"):Connect(refreshStaminaHud)
localPlayer:GetAttributeChangedSignal("FNABKRespawns"):Connect(refreshHealthHud)
localPlayer:GetAttributeChangedSignal("FNABKDowned"):Connect(refreshHealthHud)
localPlayer:GetAttributeChangedSignal("FNABKEliminated"):Connect(refreshHealthHud)
refreshStaminaHud()
refreshHealthHud()

local crouchRequested = false
local leftShiftHeld = false
local rightShiftHeld = false
local function clearMovementInput()
	leftShiftHeld = false
	rightShiftHeld = false
	crouchRequested = false
	movementRequest:FireServer("Sprint", false)
	movementRequest:FireServer("Crouch", false)
end
UserInputService.WindowFocusReleased:Connect(clearMovementInput)
localPlayer.CharacterAdded:Connect(clearMovementInput)
localPlayer:GetAttributeChangedSignal("FNABKDowned"):Connect(function()
	if localPlayer:GetAttribute("FNABKDowned") == true then
		clearMovementInput()
	end
end)
localPlayer:GetAttributeChangedSignal("FNABKEliminated"):Connect(function()
	if localPlayer:GetAttribute("FNABKEliminated") == true then
		clearMovementInput()
	end
end)

local NIGHT_PHASE_DURATIONS: { number } = { 300, 300, 300, 360, 480 }
local BRIGHT_TEAL = Color3.fromRGB(64, 210, 185)

local function refreshRoundHud()
	local seconds = math.max(0, roundTimeRemaining.Value)
	local phase = survivalPhase.Value
	local dayIndex = math.clamp(survivalDay.Value, 1, #NIGHT_PHASE_DURATIONS)
	local phaseDuration = if phase == "Day"
		then 720
		elseif phase == "Night" then NIGHT_PHASE_DURATIONS[dayIndex]
		elseif phase == "SignalGrace" then 600
		elseif phase == "RescueWait" then 240
		elseif phase == "Boarding" then 180
		else 1
	local phaseRatio = math.clamp(seconds / math.max(1, phaseDuration), 0, 1)
	local phaseColor = if phase == "Day"
		then (if seconds <= 90 then UITheme.Colors.Warning else UITheme.Colors.Accent)
		elseif phase == "Night" or phase == "SignalGrace" then UITheme.Colors.Danger
		elseif phase == "RescueWait" or phase == "Boarding" then BRIGHT_TEAL
		else UITheme.Colors.Accent
	phaseProgressFill.Size = UDim2.fromScale(phaseRatio, 1)
	phaseProgressFill.BackgroundColor3 = phaseColor
	UITheme.setBracketColor(roundHud, phaseColor)
	local isNightPhase = phase == "Night" or phase == "SignalGrace"
	phaseSunIcon.Visible = not isNightPhase
	phaseMoonIcon.Visible = isNightPhase

	local timeText = string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
	local function complete(name: string): boolean
		local value = objectives and objectives:FindFirstChild(name)
		return value ~= nil and value:IsA("BoolValue") and value.Value
	end
	local count = (if complete("Power") then 1 else 0)
		+ (if complete("Frequency") then 1 else 0)
		+ (if complete("Transmitter") then 1 else 0)
	local result = localPlayer:GetAttribute("FNABKRescueResult")
	local terminal = roundStatus.Value == "Won" or roundStatus.Value == "Lost"
	local objectiveText = if terminal and result == "Rescued"
		then "YOU WERE RESCUED"
		elseif terminal and result == "LeftBehind"
		then "YOU WERE LEFT BEHIND"
		elseif terminal and result == "Eliminated"
		then "YOU WERE ELIMINATED"
		elseif roundStatus.Value == "Won"
		then "GROUP RESCUED — CHECKING YOUR RESULT"
		elseif roundStatus.Value == "Lost"
		then "RUN FAILED"
		elseif roundStatus.Value == "Waiting"
		then "WAITING FOR THE RUN"
		elseif localPlayer:GetAttribute("FNABKDowned") == true
		then "DOWNED — WAIT FOR A TEAMMATE"
		elseif localPlayer:GetAttribute("FNABKEliminated") == true
		then "ELIMINATED"
		elseif survivalPhase.Value == "Boarding"
		then "BOARD THE HELICOPTER AT THE SPORTS FIELD"
		elseif survivalPhase.Value == "RescueWait"
		then "REACH THE SPORTS FIELD — HELICOPTER APPROACHING"
		elseif complete("SignalSent")
		then "SIGNAL SENT — SURVIVE THROUGH NIGHT 5"
		elseif not objectives
		then "LOCATING RESCUE STATIONS"
		elseif count == 3
		then "RETURN TO THE TRANSMITTER AND SEND THE SIGNAL [G]"
		else string.format("RESCUE STATIONS %d/3 — OPEN MAP [M]", count)
	roundHud.Text = string.format("DAY %d   |   %s   |   %s", survivalDay.Value, string.upper(survivalPhase.Value), timeText)
	objectiveHud.Text = objectiveText
	if terminal and (result == "LeftBehind" or result == "Eliminated") then
		roundHud.TextColor3 = UITheme.Colors.Danger
	elseif roundStatus.Value == "Won" then
		roundHud.TextColor3 = Color3.fromRGB(140, 220, 180)
	elseif roundStatus.Value == "Lost" then
		roundHud.TextColor3 = UITheme.Colors.Danger
	elseif localPlayer:GetAttribute("FNABKDowned") == true then
		roundHud.TextColor3 = UITheme.Colors.Warning
	elseif localPlayer:GetAttribute("FNABKEliminated") == true then
		roundHud.TextColor3 = UITheme.Colors.Danger
	else
		roundHud.TextColor3 = UITheme.Colors.TextPrimary
	end
end

roundStatus.Changed:Connect(refreshRoundHud)
roundTimeRemaining.Changed:Connect(refreshRoundHud)
survivalDay.Changed:Connect(refreshRoundHud)
survivalPhase.Changed:Connect(refreshRoundHud)
localPlayer:GetAttributeChangedSignal("FNABKDowned"):Connect(refreshRoundHud)
localPlayer:GetAttributeChangedSignal("FNABKEliminated"):Connect(refreshRoundHud)
localPlayer:GetAttributeChangedSignal("FNABKRescueResult"):Connect(refreshRoundHud)
refreshRoundHud()
task.spawn(function()
	local folder = roundState:WaitForChild("RescueObjectives") :: Folder
	objectives = folder
	for _, name in ipairs({ "Power", "Frequency", "Transmitter", "SignalSent" }) do
		folder:WaitForChild(name).Changed:Connect(refreshRoundHud)
	end
	refreshRoundHud()
end)

local function hasEquippedWeapon(character: Model?): boolean
	if not character then
		return false
	end
	for _, name in ipairs({ "Baton", "Pistol", "Rifle", "Shotgun" }) do
		local tool = character:FindFirstChild(name)
		if tool and tool:IsA("Tool") then
			return true
		end
	end
	return false
end

local function hideOwnRevivePrompt(instance: Instance)
	if instance:IsA("ProximityPrompt") and instance.Name == "FNABKRevivePrompt" then
		instance.Enabled = false
	end
end

local characterConnections: { RBXScriptConnection } = {}
local function watchOwnCharacter(character: Model)
	for _, connection in ipairs(characterConnections) do
		connection:Disconnect()
	end
	table.clear(characterConnections)

	for _, descendant in ipairs(character:GetDescendants()) do
		hideOwnRevivePrompt(descendant)
	end
	table.insert(characterConnections, character.DescendantAdded:Connect(hideOwnRevivePrompt))

	local function refreshCrosshair()
		crosshair.Visible = hasEquippedWeapon(character)
	end
	table.insert(characterConnections, character.ChildAdded:Connect(refreshCrosshair))
	table.insert(characterConnections, character.ChildRemoved:Connect(refreshCrosshair))
	refreshCrosshair()

	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") or localPlayer.Character ~= character then
			return
		end
		activeHumanoid = humanoid
		local lastHealth = humanoid.Health
		table.insert(characterConnections, humanoid.HealthChanged:Connect(function(newHealth: number)
			if newHealth < lastHealth - 0.1 then
				pulseDamageVignette()
				showDamageIndicator()
			end
			lastHealth = newHealth
			refreshHealthHud()
		end))
		table.insert(characterConnections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(refreshHealthHud))
		refreshHealthHud()
	end)
end

localPlayer.CharacterAdded:Connect(watchOwnCharacter)
if localPlayer.Character then
	watchOwnCharacter(localPlayer.Character)
end

local function displayFeedback(code: string, detail: string?)
	local definition = FEEDBACK[code] or FEEDBACK.Rejected
	feedbackVersion += 1
	local thisVersion = feedbackVersion
	local isClue = code == "LibraryClue" or code == "ObjectiveHint"
	feedbackLabel.Size = if isClue then UDim2.fromOffset(560, 64) else UDim2.fromOffset(390, 42)
	feedbackLabel.Text = if detail and detail ~= "" then definition.text .. "  |  " .. detail else definition.text
	feedbackLabel.TextColor3 = definition.color
	feedbackLabel.Visible = true

	local isRoundResult = code == "RoundWon" or code == "RoundLost"
	task.delay(if isClue or isRoundResult then 5 else 1.6, function()
		if feedbackVersion == thisVersion and feedbackLabel.Parent then
			feedbackLabel.Visible = false
		end
	end)
end

local function equippedBaton(): boolean
	local character = localPlayer.Character
	local baton = character and character:FindFirstChild("Baton")
	return baton ~= nil and baton:IsA("Tool")
end

local function isAimNpcModel(model: Model): boolean
	local npcType = model:GetAttribute("NPCType")
	return npcType == "Mimic" or npcType == "Student" or npcType == "Creature" or npcType == "Machine"
end

local function isLivingOtherPlayer(otherPlayer: Player): boolean
	if otherPlayer == localPlayer then
		return false
	end
	local character = otherPlayer.Character
	if not character then
		return false
	end
	if otherPlayer:GetAttribute("FNABKDowned") == true
		or otherPlayer:GetAttribute("FNABKEliminated") == true
		or character:GetAttribute("FNABKDowned") == true
		or character:GetAttribute("FNABKEliminated") == true then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function getAimedNpc(includePlayers: boolean?): Model?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end

	local aimScreen = if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		then camera.ViewportSize * 0.5
		else UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(aimScreen.X, aimScreen.Y)
	local maxRange = 250

	local worldExclude: { Instance } = {}
	local seenExclude: { [Instance]: boolean } = {}
	local livingTargets: { Instance } = {}

	local function addExclude(inst: Instance?)
		if inst and not seenExclude[inst] then
			seenExclude[inst] = true
			table.insert(worldExclude, inst)
		end
	end

	addExclude(localPlayer.Character)
	addExclude(Workspace:FindFirstChild("FNABKBaseClaimPoints"))

	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		local otherChar = otherPlayer.Character
		if otherChar then
			addExclude(otherChar)
			if includePlayers and isLivingOtherPlayer(otherPlayer) then
				table.insert(livingTargets, otherChar)
			end
		end
	end

	local function scanContainer(container: Instance?)
		if not container then
			return
		end
		for _, descendant in ipairs(container:GetDescendants()) do
			if descendant:IsA("Model") and isAimNpcModel(descendant) then
				addExclude(descendant)
				if descendant:GetAttribute("MimicState") ~= "Defeated"
					and descendant:GetAttribute("EnemyState") ~= "Defeated" then
					table.insert(livingTargets, descendant)
				end
			end
		end
	end

	scanContainer(Workspace:FindFirstChild("FNABKGraybox"))
	scanContainer(Workspace:FindFirstChild("FNABKWaveEnemies"))
	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("Model") and isAimNpcModel(child) then
			addExclude(child)
			if child:GetAttribute("MimicState") ~= "Defeated"
				and child:GetAttribute("EnemyState") ~= "Defeated" then
				table.insert(livingTargets, child)
			end
		end
	end

	if #livingTargets == 0 then
		return nil
	end

	local worldParams = RaycastParams.new()
	worldParams.FilterType = Enum.RaycastFilterType.Exclude
	worldParams.FilterDescendantsInstances = worldExclude
	worldParams.RespectCanCollide = true
	worldParams.IgnoreWater = true
	local worldHit = Workspace:Raycast(unitRay.Origin, unitRay.Direction * maxRange, worldParams)
	local worldDist = if worldHit then worldHit.Distance else maxRange

	local hitboxParams = RaycastParams.new()
	hitboxParams.FilterType = Enum.RaycastFilterType.Include
	hitboxParams.FilterDescendantsInstances = livingTargets
	hitboxParams.RespectCanCollide = false
	hitboxParams.IgnoreWater = true
	local hitboxHit = Workspace:Raycast(unitRay.Origin, unitRay.Direction * maxRange, hitboxParams)
	if not hitboxHit or hitboxHit.Distance > worldDist then
		return nil
	end

	local instance: Instance? = hitboxHit.Instance
	while instance and instance ~= Workspace do
		if instance:IsA("Model") then
			if includePlayers and Players:GetPlayerFromCharacter(instance) then
				return instance
			end
			if isAimNpcModel(instance) then
				return instance
			end
		end
		instance = instance.Parent
	end
	return nil
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F1 then
		toggleControlsOverlay()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		if hasEquippedWeapon(localPlayer.Character) then
			crosshairKick = math.min(crosshairKick + 5, 9)
		end
		if equippedBaton() then
			-- This is only target intent. The server rechecks target, range, LOS and cooldown.
			attackRequest:FireServer(getAimedNpc(true))
		end
	elseif input.KeyCode == Enum.KeyCode.F then
		-- UV uses the same target-intent pattern; the server owns the stun and its duration.
		uvRequest:FireServer(getAimedNpc())
	elseif input.KeyCode == Enum.KeyCode.Q then
		-- Scanner sends only the aimed NPC; the server owns scan duration and classification.
		scannerRequest:FireServer(getAimedNpc())
	elseif input.KeyCode == Enum.KeyCode.H then
		medkitRequest:FireServer()
	elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		if input.KeyCode == Enum.KeyCode.LeftShift then
			leftShiftHeld = true
		else
			rightShiftHeld = true
		end
		movementRequest:FireServer("Sprint", true)
	elseif input.KeyCode == Enum.KeyCode.C then
		crouchRequested = not crouchRequested
		movementRequest:FireServer("Crouch", crouchRequested)
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.KeyCode == Enum.KeyCode.LeftShift then
		leftShiftHeld = false
	elseif input.KeyCode == Enum.KeyCode.RightShift then
		rightShiftHeld = false
	else
		return
	end
	movementRequest:FireServer("Sprint", leftShiftHeld or rightShiftHeld)
end)

attackFeedback.OnClientEvent:Connect(function(code: string, detail: string?)
	if code == "Cooldown" then
		return
	end
	if code == "Hit" or code == "Defeated" then
		flashHitmarker(code == "Defeated")
	end
	displayFeedback(code, detail)
end)

uvFeedback.OnClientEvent:Connect(function(code: string, detail: string?)
	displayFeedback(code, detail)
end)

scannerFeedback.OnClientEvent:Connect(function(code: string, detail: string?)
	displayFeedback(code, detail)
end)

reviveFeedback.OnClientEvent:Connect(function(code: string, detail: string?)
	displayFeedback(code, detail)
end)

medkitFeedback.OnClientEvent:Connect(function(code: string, detail: string?)
	if code == "Hit" or code == "Defeated" then
		flashHitmarker(code == "Defeated")
	end
	displayFeedback(code, detail)
end)

objectiveHint.OnClientEvent:Connect(function(detail: string)
	displayFeedback("ObjectiveHint", detail)
end)

-- Legacy A01 mission feedback remotes may not exist in Survival mode; bind lazily without blocking.
local optionalRemotes: { [string]: boolean } = {
	LibraryFeedback = false,
	B4Feedback = false,
	GateFeedback = false,
}
local function tryBindOptionalRemote(child: Instance)
	if optionalRemotes[child.Name] == false and child:IsA("RemoteEvent") then
		optionalRemotes[child.Name] = true
		child.OnClientEvent:Connect(function(code: string, detail: string?)
			displayFeedback(code, detail)
		end)
	end
end
for name in pairs(optionalRemotes) do
	local existing = remotes:FindFirstChild(name)
	if existing then
		tryBindOptionalRemote(existing)
	end
end
remotes.ChildAdded:Connect(tryBindOptionalRemote)

RunService.RenderStepped:Connect(function(dt: number)
	if crosshair.Visible then
		crosshairKick = math.max(0, crosshairKick - dt * 28)
		local crouching = localPlayer:GetAttribute("FNABKCrouching") == true
		local baseSpread = if crouching then 5 else 7
		local velSpread = 0
		local character = localPlayer.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local v = root.AssemblyLinearVelocity
			local horizSpeed = math.sqrt(v.X * v.X + v.Z * v.Z)
			velSpread = math.clamp(horizSpeed / 24, 0, 1) * 7
		end
		local targetSpread = math.clamp(baseSpread + velSpread + crosshairKick, 5, 16)
		local alpha = math.clamp(dt * 18, 0, 1)
		currentSpread = currentSpread + (targetSpread - currentSpread) * alpha
		local px = math.round(currentSpread)
		topBar.Position = UDim2.new(0.5, 0, 0.5, -px)
		bottomBar.Position = UDim2.new(0.5, 0, 0.5, px)
		leftBar.Position = UDim2.new(0.5, -px, 0.5, 0)
		rightBar.Position = UDim2.new(0.5, px, 0.5, 0)
	end

	if healthStroke then
		if lowHealthPulseActive and localPlayer:GetAttribute("FNABKReducedFlash") ~= true then
			healthStroke.Color = UITheme.Colors.Danger
			healthStroke.Transparency = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(os.clock() * 5))
		end
	end
end)

print("[FNABK] Round HUD, vitals, crosshair, controls help, Baton, UV, Scanner ready")
