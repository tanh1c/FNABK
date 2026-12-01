--!strict
-- Client-only procedural enemy armor, bioluminescence, telegraph discs, rim highlights, and combat FX.
-- All cosmetic parts live under Workspace.FNABKClientEnemyFX and are driven by NpcAnimator via attachments.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

export type HostLimbs = {
	root: BasePart,
	torso: BasePart?,
	head: BasePart?,
	leftHand: BasePart?,
	rightHand: BasePart?,
}

export type VisualAttachment = {
	part: BasePart,
	host: BasePart,
	offset: CFrame,
}

export type StateSnapshot = {
	state: string,
	windup: boolean,
	windupAlpha: number,
	attackActive: boolean,
	hpRatio: number,
	stunned: boolean,
	defeated: boolean,
	disguised: boolean,
	reducedFlash: boolean,
	now: number,
	dt: number,
}

export type EnemyVisualHandle = {
	folder: Folder,
	attachments: { VisualAttachment },
	updateState: (StateSnapshot) -> (),
	triggerAttackSlash: (CFrame) -> (),
	triggerRevealBurst: (Vector3) -> (),
	triggerDefeatBurst: (Vector3) -> (),
	destroy: () -> (),
}

local FX_ROOT_NAME = "FNABKClientEnemyFX"
local STUN_ARC_INTERVAL = 0.24

local COLORS = {
	Obsidian = Color3.fromRGB(22, 18, 24),
	Chitin = Color3.fromRGB(116, 28, 36),
	Crimson = Color3.fromRGB(226, 48, 54),
	Ember = Color3.fromRGB(255, 118, 44),
	ToxicAmber = Color3.fromRGB(224, 168, 48),
	TacticalCyan = Color3.fromRGB(58, 208, 238),
	BlazingWhiteRed = Color3.fromRGB(255, 190, 176),
	UVViolet = Color3.fromRGB(165, 108, 255),
	Gunmetal = Color3.fromRGB(48, 56, 66),
	DarkSmoke = Color3.fromRGB(28, 24, 28),
}

local function getOrCreateFXRoot(): Folder
	local existing = Workspace:FindFirstChild(FX_ROOT_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local root = Instance.new("Folder")
	root.Name = FX_ROOT_NAME
	root.Parent = Workspace
	return root
end

local function configureCosmeticPart(part: BasePart, color: Color3, material: Enum.Material, size: Vector3, transparency: number?)
	part.Size = size
	part.Color = color
	part.Material = material
	part.Transparency = transparency or 0
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
end

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	transparency: number?
): Part
	local part = Instance.new("Part")
	part.Name = name
	if shape then
		part.Shape = shape
	end
	configureCosmeticPart(part, color, material, size, transparency)
	part.Parent = parent
	return part
end

local function makeWedge(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	transparency: number?
): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Name = name
	configureCosmeticPart(wedge, color, material, size, transparency)
	wedge.Parent = parent
	return wedge
end

local function makeTrail(parent: BasePart, span: number, colorA: Color3, colorB: Color3): Trail
	local att0 = Instance.new("Attachment")
	att0.Position = Vector3.new(0, 0, -span * 0.5)
	att0.Parent = parent

	local att1 = Instance.new("Attachment")
	att1.Position = Vector3.new(0, 0, span * 0.5)
	att1.Parent = parent

	local trail = Instance.new("Trail")
	trail.Attachment0 = att0
	trail.Attachment1 = att1
	trail.Color = ColorSequence.new(colorA, colorB)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Lifetime = 0.22
	trail.MinLength = 0.1
	trail.LightEmission = 0.85
	trail.Enabled = false
	trail.Parent = parent
	return trail
end

local function makeEmitter(
	parent: Instance,
	name: string,
	colorA: Color3,
	colorB: Color3,
	sizeRange: NumberRange,
	lifetime: NumberRange,
	speed: NumberRange
): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Color = ColorSequence.new(colorA, colorB)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, sizeRange.Min),
		NumberSequenceKeypoint.new(0.5, sizeRange.Max),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = lifetime
	emitter.Speed = speed
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.LightEmission = 0.4
	emitter.Rate = 0
	emitter.Enabled = false
	emitter.Parent = parent
	return emitter
end

local function spawnTransientTweenPart(
	parent: Folder,
	name: string,
	cframe: CFrame,
	startSize: Vector3,
	endSize: Vector3,
	color: Color3,
	shape: Enum.PartType,
	duration: number,
	startTransparency: number?
)
	if not parent.Parent then
		return
	end
	local part = makePart(parent, name, startSize, color, Enum.Material.Neon, shape, startTransparency or 0.15)
	part.CFrame = cframe
	local tween = TweenService:Create(
		part,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = endSize, Transparency = 1 }
	)
	tween:Play()
	task.delay(duration + 0.05, function()
		if part.Parent then
			part:Destroy()
		end
	end)
end

local function spawnStunMiniArc(parent: Folder, center: Vector3, radius: number)
	if not parent.Parent then
		return
	end
	local angle = math.random() * math.pi * 2
	local height = (math.random() - 0.5) * radius * 1.4
	local offset = Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
	local arcCF = CFrame.lookAt(center + offset, center) * CFrame.Angles(math.random() * 0.6, 0, math.random() * 1.2)
	spawnTransientTweenPart(
		parent,
		"UVStunArc",
		arcCF,
		Vector3.new(0.08, 0.08, radius * 0.8),
		Vector3.new(0.03, 0.03, radius * 1.25),
		COLORS.UVViolet,
		Enum.PartType.Block,
		0.16,
		0.1
	)
end

local EnemyVisuals = {}

function EnemyVisuals.attach(model: Model, npcType: string, hosts: HostLimbs): EnemyVisualHandle
	local fxRoot = getOrCreateFXRoot()
	local folder = Instance.new("Folder")
	folder.Name = string.format("%s_%s", npcType, model.Name)
	folder.Parent = fxRoot

	local attachments: { VisualAttachment } = {}
	local allParts: { { part: BasePart, baseTransparency: number } } = {}
	local trails: { Trail } = {}
	local lights: { { light: PointLight, baseBrightness: number } } = {}

	local function registerPart(part: BasePart, host: BasePart, offset: CFrame, baseTransparency: number?)
		local t = baseTransparency or 0
		part.CFrame = host.CFrame * offset
		table.insert(attachments, { part = part, host = host, offset = offset })
		table.insert(allParts, { part = part, baseTransparency = t })
	end

	local root = hosts.root
	local torso = hosts.torso or root
	local head = hosts.head or torso
	local leftHand = hosts.leftHand
	local rightHand = hosts.rightHand

	local torsoSize = torso.Size
	local headSize = head.Size

	-- Mimic state refs
	local mimicCore: Part? = nil
	local mimicAura: ParticleEmitter? = nil

	-- Creature state refs
	local creatureSpines: { Part } = {}
	local creatureEyes: { Part } = {}
	local creatureMist: ParticleEmitter? = nil
	local creatureEmbers: ParticleEmitter? = nil
	local telegraphDisc: Part? = nil

	-- Machine state refs
	local machineVisor: Part? = nil
	local machinePods: { Part } = {}
	local machineReactor: Part? = nil
	local machineSparks: ParticleEmitter? = nil
	local machineSmoke: ParticleEmitter? = nil

	if npcType == "Mimic" then
		-- Obsidian shoulder pauldrons
		for _, side in { -1, 1 } do
			local pauldron = makeWedge(
				folder,
				if side < 0 then "MimicLeftPauldron" else "MimicRightPauldron",
				Vector3.new(torsoSize.X * 0.34, torsoSize.Y * 0.28, torsoSize.Z * 0.72),
				COLORS.Obsidian,
				Enum.Material.SmoothPlastic
			)
			local pauldronOffset = CFrame.new(side * torsoSize.X * 0.52, torsoSize.Y * 0.36, 0)
				* CFrame.Angles(0, if side < 0 then math.pi * 0.5 else -math.pi * 0.5, side * -0.22)
			registerPart(pauldron, torso, pauldronOffset)
		end

		-- 3 symmetric exposed crimson-chitin ribcage plates
		for i = 1, 3 do
			local yFrac = 0.22 - (i - 1) * 0.22
			for _, side in { -1, 1 } do
				local rib = makePart(
					folder,
					string.format("MimicRib_%d_%s", i, if side < 0 then "L" else "R"),
					Vector3.new(torsoSize.X * 0.32, torsoSize.Y * 0.11, torsoSize.Z * 0.56),
					COLORS.Chitin,
					Enum.Material.Slate
				)
				local ribOffset = CFrame.new(side * torsoSize.X * 0.34, torsoSize.Y * yFrac, -torsoSize.Z * 0.18)
					* CFrame.Angles(0.12, side * 0.35, side * -0.18)
				registerPart(rib, torso, ribOffset)
			end
		end

		-- Pulsing Neon MimicCore orb + PointLight
		local coreDiameter = math.min(torsoSize.X, torsoSize.Y) * 0.36
		local core = makePart(
			folder,
			"MimicCore",
			Vector3.new(coreDiameter, coreDiameter, coreDiameter),
			COLORS.Crimson,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
		local coreLight = Instance.new("PointLight")
		coreLight.Color = COLORS.Crimson
		coreLight.Range = 9
		coreLight.Brightness = 1.6
		coreLight.Parent = core
		table.insert(lights, { light = coreLight, baseBrightness = 1.6 })
		registerPart(core, torso, CFrame.new(0, torsoSize.Y * 0.08, -torsoSize.Z * 0.44))
		mimicCore = core

		-- 4 jagged dorsal spines
		for i = 1, 4 do
			local yFrac = 0.38 - (i - 1) * 0.22
			local spine = makeWedge(
				folder,
				"MimicDorsalSpine_" .. i,
				Vector3.new(torsoSize.X * 0.14, torsoSize.Y * 0.26, torsoSize.Z * 0.48),
				COLORS.Obsidian,
				Enum.Material.Slate
			)
			registerPart(spine, torso, CFrame.new(0, torsoSize.Y * yFrac, torsoSize.Z * 0.56) * CFrame.Angles(0.35, 0, 0))
		end

		-- Head: jagged jaw mandibles, crimson slit-visor brow, and horn crests
		for _, side in { -1, 1 } do
			local mandible = makeWedge(
				folder,
				if side < 0 then "MimicLeftMandible" else "MimicRightMandible",
				Vector3.new(headSize.X * 0.22, headSize.Y * 0.34, headSize.Z * 0.48),
				COLORS.Chitin,
				Enum.Material.Slate
			)
			registerPart(
				mandible,
				head,
				CFrame.new(side * headSize.X * 0.34, -headSize.Y * 0.28, -headSize.Z * 0.42)
					* CFrame.Angles(-0.35, side * -0.25, 0)
			)

			local horn = makeWedge(
				folder,
				if side < 0 then "MimicLeftHorn" else "MimicRightHorn",
				Vector3.new(headSize.X * 0.18, headSize.Y * 0.46, headSize.Z * 0.36),
				COLORS.Obsidian,
				Enum.Material.SmoothPlastic
			)
			registerPart(
				horn,
				head,
				CFrame.new(side * headSize.X * 0.36, headSize.Y * 0.54, headSize.Z * 0.06)
					* CFrame.Angles(-0.25, 0, side * -0.28)
			)
		end

		local brow = makePart(
			folder,
			"MimicSlitBrow",
			Vector3.new(headSize.X * 0.78, headSize.Y * 0.12, headSize.Z * 0.14),
			COLORS.Crimson,
			Enum.Material.Neon
		)
		registerPart(brow, head, CFrame.new(0, headSize.Y * 0.14, -headSize.Z * 0.51))

		-- 3 tapered razor claws with Neon tips + crimson attack Trail on hands
		for _, hand in { leftHand, rightHand } do
			if hand then
				local hs = hand.Size
				for c = -1, 1 do
					local claw = makeWedge(
						folder,
						"MimicClaw_" .. (c + 2),
						Vector3.new(hs.X * 0.18, hs.Y * 0.48, hs.Z * 0.22),
						COLORS.Crimson,
						Enum.Material.Neon
					)
					registerPart(
						claw,
						hand,
						CFrame.new(c * hs.X * 0.24, -hs.Y * 0.58, -hs.Z * 0.12) * CFrame.Angles(math.pi, 0, 0)
					)
				end
				local trailHost = makePart(
					folder,
					"MimicTrailHost",
					Vector3.new(0.12, 0.12, 0.12),
					COLORS.Crimson,
					Enum.Material.Neon,
					nil,
					1
				)
				registerPart(trailHost, hand, CFrame.new(0, -hs.Y * 0.45, 0), 1)
				table.insert(trails, makeTrail(trailHost, math.max(hs.Y * 0.7, 0.5), COLORS.Crimson, COLORS.Obsidian))
			end
		end

		-- Dark crimson/shadow aura ParticleEmitter (rate 5 when revealed)
		mimicAura = makeEmitter(
			torso,
			"MimicShadowAura",
			COLORS.Crimson,
			COLORS.Obsidian,
			NumberRange.new(0.45, 0.9),
			NumberRange.new(0.5, 0.9),
			NumberRange.new(0.8, 2.0)
		)
	elseif npcType == "Creature" then
		-- Twin glowing amber-crimson hunter eyes + PointLight
		local eyeSize = math.min(headSize.X, headSize.Y) * 0.22
		for _, side in { -1, 1 } do
			local eye = makePart(
				folder,
				if side < 0 then "CreatureLeftEye" else "CreatureRightEye",
				Vector3.new(eyeSize, eyeSize, eyeSize),
				COLORS.ToxicAmber,
				Enum.Material.Neon,
				Enum.PartType.Ball
			)
			registerPart(eye, head, CFrame.new(side * headSize.X * 0.24, headSize.Y * 0.12, -headSize.Z * 0.48))
			table.insert(creatureEyes, eye)
		end

		local eyeLight = Instance.new("PointLight")
		eyeLight.Color = COLORS.ToxicAmber
		eyeLight.Range = 8
		eyeLight.Brightness = 1.2
		eyeLight.Parent = creatureEyes[1] or head
		table.insert(lights, { light = eyeLight, baseBrightness = 1.2 })

		-- 3 bioluminescent dorsal spines
		for i = 1, 3 do
			local yFrac = 0.34 - (i - 1) * 0.28
			local spine = makeWedge(
				folder,
				"CreatureSpine_" .. i,
				Vector3.new(torsoSize.X * 0.16, torsoSize.Y * 0.32, torsoSize.Z * 0.52),
				COLORS.ToxicAmber,
				Enum.Material.Neon
			)
			registerPart(spine, torso, CFrame.new(0, torsoSize.Y * yFrac, torsoSize.Z * 0.58) * CFrame.Angles(0.32, 0, 0))
			table.insert(creatureSpines, spine :: any)
		end

		-- 3 glowing hunter talons + red slash Trail on hands
		for _, hand in { leftHand, rightHand } do
			if hand then
				local hs = hand.Size
				for c = -1, 1 do
					local talon = makeWedge(
						folder,
						"CreatureTalon_" .. (c + 2),
						Vector3.new(hs.X * 0.18, hs.Y * 0.46, hs.Z * 0.24),
						COLORS.Ember,
						Enum.Material.Neon
					)
					registerPart(
						talon,
						hand,
						CFrame.new(c * hs.X * 0.24, -hs.Y * 0.56, -hs.Z * 0.1) * CFrame.Angles(math.pi, 0, 0)
					)
				end
				local trailHost = makePart(
					folder,
					"CreatureTrailHost",
					Vector3.new(0.12, 0.12, 0.12),
					COLORS.Crimson,
					Enum.Material.Neon,
					nil,
					1
				)
				registerPart(trailHost, hand, CFrame.new(0, -hs.Y * 0.45, 0), 1)
				table.insert(trails, makeTrail(trailHost, math.max(hs.Y * 0.7, 0.5), COLORS.Ember, COLORS.Crimson))
			end
		end

		-- Stalker mist + wounded dark-crimson embers
		creatureMist = makeEmitter(
			torso,
			"CreatureStalkerMist",
			COLORS.DarkSmoke,
			COLORS.Obsidian,
			NumberRange.new(0.7, 1.4),
			NumberRange.new(0.8, 1.4),
			NumberRange.new(0.4, 1.2)
		)
		creatureEmbers = makeEmitter(
			torso,
			"CreatureWoundedEmbers",
			COLORS.Crimson,
			COLORS.Ember,
			NumberRange.new(0.2, 0.45),
			NumberRange.new(0.4, 0.8),
			NumberRange.new(1.5, 3.2)
		)

		-- Ground Windup Telegraph Disc (flat Neon cylinder raycasted to floor beneath root)
		local disc = makePart(
			folder,
			"CreatureWindupDisc",
			Vector3.new(0.12, 2.0, 2.0),
			COLORS.Ember,
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			1
		)
		telegraphDisc = disc
	elseif npcType == "Machine" then
		-- Sleek Neon optical scanner visor bar + twin sensor pods
		local visor = makePart(
			folder,
			"MachineScannerVisor",
			Vector3.new(headSize.X * 0.82, headSize.Y * 0.22, headSize.Z * 0.16),
			COLORS.TacticalCyan,
			Enum.Material.Neon
		)
		registerPart(visor, head, CFrame.new(0, headSize.Y * 0.08, -headSize.Z * 0.5))
		machineVisor = visor

		local podSize = math.min(headSize.X, headSize.Y) * 0.24
		for _, side in { -1, 1 } do
			local pod = makePart(
				folder,
				if side < 0 then "MachineLeftPod" else "MachineRightPod",
				Vector3.new(podSize, podSize, podSize),
				COLORS.TacticalCyan,
				Enum.Material.Neon,
				Enum.PartType.Ball
			)
			registerPart(pod, head, CFrame.new(side * headSize.X * 0.54, headSize.Y * 0.12, -headSize.Z * 0.16))
			table.insert(machinePods, pod)
		end

		-- Chest Neon Arc Reactor disc + PointLight + twin angled shoulder stabilizer fins
		local reactorDiameter = math.min(torsoSize.X, torsoSize.Y) * 0.42
		local reactor = makePart(
			folder,
			"MachineArcReactor",
			Vector3.new(0.14, reactorDiameter, reactorDiameter),
			COLORS.TacticalCyan,
			Enum.Material.Neon,
			Enum.PartType.Cylinder
		)
		registerPart(
			reactor,
			torso,
			CFrame.new(0, torsoSize.Y * 0.12, -torsoSize.Z * 0.48) * CFrame.Angles(0, math.pi * 0.5, 0)
		)
		machineReactor = reactor

		local reactorLight = Instance.new("PointLight")
		reactorLight.Color = COLORS.TacticalCyan
		reactorLight.Range = 10
		reactorLight.Brightness = 1.4
		reactorLight.Parent = reactor
		table.insert(lights, { light = reactorLight, baseBrightness = 1.4 })

		for _, side in { -1, 1 } do
			local fin = makeWedge(
				folder,
				if side < 0 then "MachineLeftFin" else "MachineRightFin",
				Vector3.new(torsoSize.X * 0.18, torsoSize.Y * 0.44, torsoSize.Z * 0.54),
				COLORS.Gunmetal,
				Enum.Material.Metal
			)
			registerPart(
				fin,
				torso,
				CFrame.new(side * torsoSize.X * 0.56, torsoSize.Y * 0.36, torsoSize.Z * 0.12)
					* CFrame.Angles(-0.2, 0, side * -0.28)
			)
		end

		-- Forearm plasma electro-blades + amber slash Trail
		for _, hand in { leftHand, rightHand } do
			if hand then
				local hs = hand.Size
				local blade = makeWedge(
					folder,
					"MachinePlasmaBlade",
					Vector3.new(hs.X * 0.22, hs.Y * 0.72, hs.Z * 0.32),
					COLORS.ToxicAmber,
					Enum.Material.Neon
				)
				registerPart(blade, hand, CFrame.new(0, -hs.Y * 0.48, -hs.Z * 0.22) * CFrame.Angles(math.pi, 0, 0))

				local trailHost = makePart(
					folder,
					"MachineTrailHost",
					Vector3.new(0.12, 0.12, 0.12),
					COLORS.ToxicAmber,
					Enum.Material.Neon,
					nil,
					1
				)
				registerPart(trailHost, hand, CFrame.new(0, -hs.Y * 0.5, 0), 1)
				table.insert(trails, makeTrail(trailHost, math.max(hs.Y * 0.7, 0.5), COLORS.ToxicAmber, COLORS.TacticalCyan))
			end
		end

		-- <50% HP electrical spark + dark vent smoke
		machineSparks = makeEmitter(
			torso,
			"MachineDamageSparks",
			COLORS.ToxicAmber,
			COLORS.TacticalCyan,
			NumberRange.new(0.15, 0.35),
			NumberRange.new(0.2, 0.45),
			NumberRange.new(3.0, 6.0)
		)
		machineSmoke = makeEmitter(
			torso,
			"MachineDamageSmoke",
			COLORS.DarkSmoke,
			COLORS.Gunmetal,
			NumberRange.new(0.5, 1.1),
			NumberRange.new(0.7, 1.2),
			NumberRange.new(1.0, 2.4)
		)
	end

	-- Unified FNABKEnemyRim Highlight on model
	local existingHighlight = model:FindFirstChild("FNABKEnemyRim")
	if existingHighlight and existingHighlight:IsA("Highlight") then
		existingHighlight:Destroy()
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "FNABKEnemyRim"
	highlight.Adornee = model
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillTransparency = 0.78
	highlight.OutlineTransparency = 0.18
	highlight.Enabled = false
	highlight.Parent = model

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { model, fxRoot }

	local stunArcCooldown = 0
	local destroyed = false

	local function setAllHidden(hidden: boolean)
		for _, entry in allParts do
			entry.part.Transparency = if hidden then 1 else entry.baseTransparency
		end
		for _, entry in lights do
			entry.light.Enabled = not hidden
			entry.light.Brightness = if hidden then 0 else entry.baseBrightness
		end
		for _, trail in trails do
			if hidden then
				trail.Enabled = false
			end
		end
	end

	local function updateHighlight(snap: StateSnapshot)
		if snap.defeated or (npcType == "Mimic" and snap.disguised) then
			highlight.Enabled = false
			return
		end
		if snap.stunned then
			highlight.Enabled = true
			highlight.FillColor = COLORS.UVViolet
			highlight.OutlineColor = COLORS.UVViolet
			highlight.FillTransparency = 0.72
			highlight.OutlineTransparency = 0.1
		elseif snap.windup then
			local pulse = if snap.reducedFlash then 0.5 else 0.5 + 0.5 * math.sin(snap.now * 14)
			highlight.Enabled = true
			highlight.FillColor = COLORS.Crimson:Lerp(COLORS.Ember, pulse)
			highlight.OutlineColor = COLORS.Ember
			highlight.FillTransparency = 0.65 + (1 - pulse) * 0.18
			highlight.OutlineTransparency = 0.08
		elseif snap.state == "Chase" or snap.state == "Attack" then
			highlight.Enabled = true
			highlight.FillColor = COLORS.Crimson
			highlight.OutlineColor = COLORS.Crimson
			highlight.FillTransparency = 0.82
			highlight.OutlineTransparency = 0.25
		else
			highlight.Enabled = false
		end
	end

	local function updateState(snap: StateSnapshot)
		if destroyed then
			return
		end

		local hideAll = snap.defeated or (npcType == "Mimic" and snap.disguised)
		setAllHidden(hideAll)

		for _, trail in trails do
			trail.Enabled = not hideAll and snap.attackActive
		end

		if npcType == "Mimic" then
			if mimicCore then
				local pulse = if snap.reducedFlash then 0.5 else 0.5 + 0.5 * math.sin(snap.now * 6)
				mimicCore.Color = COLORS.Chitin:Lerp(COLORS.Crimson, 0.4 + 0.6 * pulse)
				if lights[1] and not hideAll then
					lights[1].light.Brightness = 1.1 + pulse * 1.1
				end
			end
			if mimicAura then
				local active = not hideAll
				mimicAura.Enabled = active
				mimicAura.Rate = if active then 5 else 0
			end
		elseif npcType == "Creature" then
			local bioColor = COLORS.ToxicAmber
			if snap.windup then
				bioColor = COLORS.Ember
			elseif snap.state == "Investigate" or snap.state == "Chase" or snap.state == "Attack" then
				bioColor = COLORS.Crimson
			end
			for _, spine in creatureSpines do
				spine.Color = bioColor
			end
			for _, eye in creatureEyes do
				eye.Color = bioColor
			end
			if lights[1] and not hideAll then
				lights[1].light.Color = bioColor
			end
			if creatureMist then
				creatureMist.Enabled = not hideAll
				creatureMist.Rate = if not hideAll then 4 else 0
			end
			if creatureEmbers then
				local wounded = not hideAll and snap.hpRatio < 0.5
				creatureEmbers.Enabled = wounded
				creatureEmbers.Rate = if wounded then 5 else 0
			end
			if telegraphDisc then
				if snap.windup and not hideAll then
					local alpha = math.clamp(snap.windupAlpha, 0, 1)
					local diameter = 2.0 + (8.2 - 2.0) * alpha
					telegraphDisc.Size = Vector3.new(0.12, diameter, diameter)
					local pulse = if snap.reducedFlash then 0.4 else 0.5 + 0.5 * math.sin(snap.now * 16)
					telegraphDisc.Color = COLORS.Crimson:Lerp(COLORS.Ember, pulse)
					telegraphDisc.Transparency = 0.35 + (1 - alpha) * 0.25

					local origin = root.Position + Vector3.new(0, 1, 0)
					local hit = Workspace:Raycast(origin, Vector3.new(0, -18, 0), rayParams)
					local groundY = if hit then hit.Position.Y + 0.08 else root.Position.Y - root.Size.Y * 0.5 + 0.08
					telegraphDisc.CFrame = CFrame.new(root.Position.X, groundY, root.Position.Z)
						* CFrame.Angles(0, 0, math.pi * 0.5)
				else
					telegraphDisc.Transparency = 1
				end
			end
		elseif npcType == "Machine" then
			local sensorColor = COLORS.TacticalCyan
			if snap.attackActive then
				sensorColor = COLORS.BlazingWhiteRed
			elseif snap.state == "Investigate" or snap.state == "Chase" or snap.windup then
				sensorColor = COLORS.Ember
			end
			if machineVisor then
				machineVisor.Color = sensorColor
			end
			for _, pod in machinePods do
				pod.Color = sensorColor
			end
			if machineReactor then
				machineReactor.Color = sensorColor
			end
			if lights[1] and not hideAll then
				lights[1].light.Color = sensorColor
			end

			local damaged = not hideAll and snap.hpRatio < 0.5
			if machineSparks then
				machineSparks.Enabled = damaged
				machineSparks.Rate = if damaged then 5 else 0
			end
			if machineSmoke then
				machineSmoke.Enabled = damaged
				machineSmoke.Rate = if damaged then 5 else 0
			end
		end

		updateHighlight(snap)

		-- Continuous UV stun violet mini-arcs every 0.24s while stunned (unless reducedFlash)
		if snap.stunned and not snap.defeated and not snap.reducedFlash then
			stunArcCooldown -= math.max(snap.dt, 0)
			if stunArcCooldown <= 0 then
				stunArcCooldown = STUN_ARC_INTERVAL
				spawnStunMiniArc(folder, torso.Position, math.max(torsoSize.X, torsoSize.Y) * 0.75)
			end
		else
			stunArcCooldown = 0
		end
	end

	local function triggerAttackSlash(originCF: CFrame)
		if destroyed then
			return
		end
		local slashColor = if npcType == "Machine" then COLORS.ToxicAmber else COLORS.Crimson
		spawnTransientTweenPart(
			folder,
			"AttackSlashFX",
			originCF * CFrame.new(0, 0, -1.6) * CFrame.Angles(0, 0, 0.32),
			Vector3.new(2.2, 0.22, 0.8),
			Vector3.new(4.8, 0.08, 1.6),
			slashColor,
			Enum.PartType.Block,
			0.22,
			0.12
		)
	end

	local function triggerRevealBurst(pos: Vector3)
		if destroyed then
			return
		end
		spawnTransientTweenPart(
			folder,
			"RevealBurstFX",
			CFrame.new(pos),
			Vector3.new(1.2, 1.2, 1.2),
			Vector3.new(6.8, 6.8, 6.8),
			COLORS.Crimson,
			Enum.PartType.Ball,
			0.35,
			0.2
		)
	end

	local function triggerDefeatBurst(pos: Vector3)
		if destroyed then
			return
		end
		spawnTransientTweenPart(
			folder,
			"DefeatBurstFX",
			CFrame.new(pos),
			Vector3.new(1.4, 1.4, 1.4),
			Vector3.new(5.6, 5.6, 5.6),
			COLORS.DarkSmoke,
			Enum.PartType.Ball,
			0.45,
			0.25
		)
	end

	local function destroy()
		if destroyed then
			return
		end
		destroyed = true
		if mimicAura then
			mimicAura:Destroy()
		end
		if creatureMist then
			creatureMist:Destroy()
		end
		if creatureEmbers then
			creatureEmbers:Destroy()
		end
		if machineSparks then
			machineSparks:Destroy()
		end
		if machineSmoke then
			machineSmoke:Destroy()
		end
		if highlight.Parent then
			highlight:Destroy()
		end
		if folder.Parent then
			folder:Destroy()
		end
	end

	return {
		folder = folder,
		attachments = attachments,
		updateState = updateState,
		triggerAttackSlash = triggerAttackSlash,
		triggerRevealBurst = triggerRevealBurst,
		triggerDefeatBurst = triggerDefeatBurst,
		destroy = destroy,
	}
end

return EnemyVisuals
