--!strict
-- Client-side 60 FPS procedural NPC animator (root smoothing, zero-pop FK, bones, graybox limbs).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local AnimationCurves = require(sharedFolder:WaitForChild("AnimationCurves"))

local CULL_DISTANCE_STUDS = 160
local TELEPORT_SNAP_STUDS = 18
local ATTACK_DURATION = 0.44
local FLINCH_DURATION = 0.24
local REVEAL_DURATION = 0.30
local TWITCH_PERIOD = 3.4
local TWITCH_DURATION = 0.42

type JointRole =
	"Waist"
	| "Neck"
	| "LeftShoulder"
	| "RightShoulder"
	| "LeftElbow"
	| "RightElbow"
	| "LeftWrist"
	| "RightWrist"
	| "LeftHip"
	| "RightHip"
	| "LeftKnee"
	| "RightKnee"
	| "LeftAnkle"
	| "RightAnkle"

type MotorNode = {
	part0: BasePart,
	part1: BasePart,
	pivotIn0: CFrame,
	pivotIn1Inv: CFrame,
	role: JointRole?,
}

type ExtraPart = {
	part: BasePart,
	host: BasePart,
	offset: CFrame,
}

type SubRig = {
	model: Model,
	visualRoot: BasePart,
	rootToVisual: CFrame,
	nodes: { MotorNode },
	extras: { ExtraPart },
	bones: { [string]: Bone },
}

type GrayboxLimb = {
	part: BasePart,
	pivotIn0: CFrame,
	pivotIn1Inv: CFrame,
	role: JointRole,
}

type GrayboxRig = {
	torso: BasePart,
	torsoBindRel: CFrame,
	limbs: { GrayboxLimb },
	head: BasePart?,
	eyes: { { part: BasePart, offset: CFrame } },
}

type TrackedNPC = {
	model: Model,
	root: BasePart,
	npcType: string,
	smoothedRootCF: CFrame,
	lastServerPos: Vector3,
	lastServerMoveAt: number,
	tickSpeed: number,
	animSpeed: number,
	stridePhase: number,
	seed: number,
	attackTimer: number,
	attackSeqCount: number,
	hitFlinchTimer: number,
	revealTimer: number,
	defeatAlpha: number,
	headLookYaw: number,
	headLookPitch: number,
	lastEnemyHealth: number?,
	lastMimicHealth: number?,
	lastSurvivorHealth: number?,
	lastMimicState: string?,
	subRigs: { SubRig },
	grayboxRig: GrayboxRig?,
	connections: { RBXScriptConnection },
}

local STANDARD_JOINT_NAMES: { [string]: boolean } = {
	Root = true,
	RootJoint = true,
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	RightShoulder = true,
	LeftElbow = true,
	RightElbow = true,
	LeftWrist = true,
	RightWrist = true,
	LeftHip = true,
	RightHip = true,
	LeftKnee = true,
	RightKnee = true,
	LeftAnkle = true,
	RightAnkle = true,
	["Left Shoulder"] = true,
	["Right Shoulder"] = true,
	["Left Hip"] = true,
	["Right Hip"] = true,
}

local tracked: { [Model]: TrackedNPC } = {}
local npcSeedCounter = 0

local function isTrackedType(npcType: unknown): boolean
	return npcType == "Mimic" or npcType == "Student" or npcType == "Creature" or npcType == "Machine"
end

local function classifyRole(jointName: string, part1Name: string): JointRole?
	local j = string.lower(jointName)
	local p = string.lower(part1Name)
	if j == "neck" or p == "head" then
		return "Neck"
	elseif j == "waist" or p == "uppertorso" or p == "torso" then
		return "Waist"
	elseif j == "leftshoulder" or j == "left shoulder" or p == "leftupperarm" or p == "left arm" then
		return "LeftShoulder"
	elseif j == "rightshoulder" or j == "right shoulder" or p == "rightupperarm" or p == "right arm" then
		return "RightShoulder"
	elseif j == "leftelbow" or p == "leftlowerarm" then
		return "LeftElbow"
	elseif j == "rightelbow" or p == "rightlowerarm" then
		return "RightElbow"
	elseif j == "leftwrist" or p == "lefthand" then
		return "LeftWrist"
	elseif j == "rightwrist" or p == "righthand" then
		return "RightWrist"
	elseif j == "lefthip" or j == "left hip" or p == "leftupperleg" or p == "left leg" then
		return "LeftHip"
	elseif j == "righthip" or j == "right hip" or p == "rightupperleg" or p == "right leg" then
		return "RightHip"
	elseif j == "leftknee" or p == "leftlowerleg" then
		return "LeftKnee"
	elseif j == "rightknee" or p == "rightlowerleg" then
		return "RightKnee"
	elseif j == "leftankle" or p == "leftfoot" then
		return "LeftAnkle"
	elseif j == "rightankle" or p == "rightfoot" then
		return "RightAnkle"
	end
	return nil
end

local function scoreMotor(motor: Motor6D): number
	local p0 = motor.Part0
	local p1 = motor.Part1
	if not p0 or not p1 then
		return -math.huge
	end
	local bindRel = p0.CFrame:ToObjectSpace(p1.CFrame)
	local jointRel = motor.C0 * motor.C1:Inverse()
	local posError = (bindRel.Position - jointRel.Position).Magnitude
	local score = -posError * 10
	if STANDARD_JOINT_NAMES[motor.Name] then
		score += 5
	end
	return score
end

local function buildSubRig(npcRoot: BasePart, visual: Model): SubRig?
	local visualRootInst = visual:FindFirstChild("HumanoidRootPart")
		or visual.PrimaryPart
		or visual:FindFirstChild("Torso")
		or visual:FindFirstChild("LowerTorso")
	if not visualRootInst or not visualRootInst:IsA("BasePart") then
		return nil
	end
	local visualRoot: BasePart = visualRootInst

	local bestByPart1: { [BasePart]: Motor6D } = {}
	local bestScoreByPart1: { [BasePart]: number } = {}
	local bones: { [string]: Bone } = {}

	for _, desc in ipairs(visual:GetDescendants()) do
		if desc:IsA("Motor6D") then
			local p0 = desc.Part0
			local p1 = desc.Part1
			if p0 and p1 and p0:IsA("BasePart") and p1:IsA("BasePart") and p0 ~= p1 and p1 ~= visualRoot then
				local s = scoreMotor(desc)
				local prev = bestScoreByPart1[p1]
				if not prev or s > prev then
					bestScoreByPart1[p1] = s
					bestByPart1[p1] = desc
				end
			end
		elseif desc:IsA("Bone") then
			bones[string.lower(desc.Name)] = desc
		end
	end

	local childrenByPart0: { [BasePart]: { Motor6D } } = {}
	for _, motor in pairs(bestByPart1) do
		local p0 = motor.Part0 :: BasePart
		local list = childrenByPart0[p0]
		if not list then
			list = {}
			childrenByPart0[p0] = list
		end
		table.insert(list, motor)
	end

	local nodes: { MotorNode } = {}
	local drivenParts: { [BasePart]: boolean } = { [visualRoot] = true }
	local queue: { BasePart } = { visualRoot }
	local headIndex = 1
	while headIndex <= #queue do
		local parentPart = queue[headIndex]
		headIndex += 1
		local motors = childrenByPart0[parentPart]
		if motors then
			for _, motor in ipairs(motors) do
				local childPart = motor.Part1 :: BasePart
				if not drivenParts[childPart] then
					drivenParts[childPart] = true
					local bindRel = parentPart.CFrame:ToObjectSpace(childPart.CFrame)
					local pivotIn0 = CFrame.new(motor.C0.Position)
					local pivotIn1Inv = pivotIn0:Inverse() * bindRel
					table.insert(nodes, {
						part0 = parentPart,
						part1 = childPart,
						pivotIn0 = pivotIn0,
						pivotIn1Inv = pivotIn1Inv,
						role = classifyRole(motor.Name, childPart.Name),
					})
					table.insert(queue, childPart)
				end
			end
		end
	end

	local hostCandidates: { BasePart } = {}
	for _, candidateName in ipairs({ "Head", "UpperTorso", "Torso", "LowerTorso", "LeftHand", "RightHand" }) do
		local found = visual:FindFirstChild(candidateName, true)
		if found and found:IsA("BasePart") and drivenParts[found] then
			table.insert(hostCandidates, found)
		end
	end
	table.insert(hostCandidates, visualRoot)

	local extras: { ExtraPart } = {}
	for _, desc in ipairs(visual:GetDescendants()) do
		if desc:IsA("BasePart") and not drivenParts[desc] then
			local host: BasePart? = nil
			for _, child in ipairs(desc:GetChildren()) do
				if (child:IsA("Weld") or child:IsA("WeldConstraint")) and child.Part0 and child.Part1 then
					local other = if child.Part0 == desc then child.Part1 else child.Part0
					if other:IsA("BasePart") and drivenParts[other] then
						host = other
						break
					end
				end
			end
			if not host then
				local bestDist = math.huge
				for _, cand in ipairs(hostCandidates) do
					local d = (cand.Position - desc.Position).Magnitude
					if d < bestDist then
						bestDist = d
						host = cand
					end
				end
			end
			local chosenHost = host or visualRoot
			table.insert(extras, {
				part = desc,
				host = chosenHost,
				offset = chosenHost.CFrame:ToObjectSpace(desc.CFrame),
			})
		end
	end

	return {
		model = visual,
		visualRoot = visualRoot,
		rootToVisual = npcRoot.CFrame:ToObjectSpace(visualRoot.CFrame),
		nodes = nodes,
		extras = extras,
		bones = bones,
	}
end

local function buildGrayboxRig(npc: Model, npcRoot: BasePart): GrayboxRig?
	local torsoInst = npc:FindFirstChild("Torso")
	if not torsoInst or not torsoInst:IsA("BasePart") or torsoInst == npcRoot then
		return nil
	end
	local torso: BasePart = torsoInst
	local limbs: { GrayboxLimb } = {}

	local function addLimb(partName: string, role: JointRole, hingeRatioY: number): BasePart?
		local inst = npc:FindFirstChild(partName)
		if not inst or not inst:IsA("BasePart") then
			return nil
		end
		local bindRel = torso.CFrame:ToObjectSpace(inst.CFrame)
		local pivotIn0 = CFrame.new(bindRel.Position + Vector3.new(0, inst.Size.Y * hingeRatioY, 0))
		local pivotIn1Inv = pivotIn0:Inverse() * bindRel
		table.insert(limbs, {
			part = inst,
			pivotIn0 = pivotIn0,
			pivotIn1Inv = pivotIn1Inv,
			role = role,
		})
		return inst
	end

	local head = addLimb("Head", "Neck", -0.45)
	addLimb("LeftArm", "LeftShoulder", 0.42)
	addLimb("RightArm", "RightShoulder", 0.42)
	addLimb("LeftLeg", "LeftHip", 0.45)
	addLimb("RightLeg", "RightHip", 0.45)

	local eyes: { { part: BasePart, offset: CFrame } } = {}
	if head then
		for _, eyeName in ipairs({ "LeftEye", "RightEye" }) do
			local eye = npc:FindFirstChild(eyeName)
			if eye and eye:IsA("BasePart") then
				table.insert(eyes, {
					part = eye,
					offset = head.CFrame:ToObjectSpace(eye.CFrame),
				})
			end
		end
	end

	return {
		torso = torso,
		torsoBindRel = npcRoot.CFrame:ToObjectSpace(torso.CFrame),
		limbs = limbs,
		head = head,
		eyes = eyes,
	}
end

local function unregisterNPC(model: Model)
	local entry = tracked[model]
	if not entry then
		return
	end
	tracked[model] = nil
	for _, conn in ipairs(entry.connections) do
		conn:Disconnect()
	end
	table.clear(entry.connections)
end

local function attachSubModel(entry: TrackedNPC, child: Instance)
	if not child:IsA("Model") then
		return
	end
	for _, existing in ipairs(entry.subRigs) do
		if existing.model == child then
			return
		end
	end
	local rig = buildSubRig(entry.root, child)
	if rig then
		table.insert(entry.subRigs, rig)
	end
end

local function registerNPC(model: Model)
	if tracked[model] then
		return
	end
	local npcType = model:GetAttribute("NPCType")
	local root = model.PrimaryPart
	if not isTrackedType(npcType) or not root then
		return
	end

	npcSeedCounter += 1
	local initialMimicState = model:GetAttribute("MimicState")
	local entry: TrackedNPC = {
		model = model,
		root = root,
		npcType = npcType :: string,
		smoothedRootCF = root.CFrame,
		lastServerPos = root.Position,
		lastServerMoveAt = os.clock(),
		tickSpeed = 0,
		animSpeed = 0,
		stridePhase = npcSeedCounter * 1.1,
		seed = npcSeedCounter * 0.73,
		attackTimer = ATTACK_DURATION,
		attackSeqCount = 0,
		hitFlinchTimer = FLINCH_DURATION,
		revealTimer = REVEAL_DURATION,
		defeatAlpha = 0,
		headLookYaw = 0,
		headLookPitch = 0,
		lastEnemyHealth = if typeof(model:GetAttribute("EnemyHealth")) == "number" then model:GetAttribute("EnemyHealth") :: number else nil,
		lastMimicHealth = if typeof(model:GetAttribute("MimicHealth")) == "number" then model:GetAttribute("MimicHealth") :: number else nil,
		lastSurvivorHealth = if typeof(model:GetAttribute("SurvivorHealth")) == "number" then model:GetAttribute("SurvivorHealth") :: number else nil,
		lastMimicState = if typeof(initialMimicState) == "string" then initialMimicState else nil,
		subRigs = {},
		grayboxRig = buildGrayboxRig(model, root),
		connections = {},
	}
	tracked[model] = entry

	for _, child in ipairs(model:GetChildren()) do
		attachSubModel(entry, child)
	end

	table.insert(entry.connections, model.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			task.defer(function()
				if tracked[model] == entry and child.Parent == model then
					attachSubModel(entry, child)
				end
			end)
		elseif child:IsA("BasePart") and not entry.grayboxRig then
			task.defer(function()
				if tracked[model] == entry then
					entry.grayboxRig = buildGrayboxRig(model, entry.root)
				end
			end)
		end
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyAttackSeq"):Connect(function()
		entry.attackTimer = 0
		entry.attackSeqCount += 1
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyHealth"):Connect(function()
		local hp = model:GetAttribute("EnemyHealth")
		if typeof(hp) == "number" and entry.lastEnemyHealth and hp < entry.lastEnemyHealth then
			entry.hitFlinchTimer = 0
		end
		entry.lastEnemyHealth = if typeof(hp) == "number" then hp else nil
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicHealth"):Connect(function()
		local hp = model:GetAttribute("MimicHealth")
		if typeof(hp) == "number" and entry.lastMimicHealth and hp < entry.lastMimicHealth then
			entry.hitFlinchTimer = 0
		end
		entry.lastMimicHealth = if typeof(hp) == "number" then hp else nil
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("SurvivorHealth"):Connect(function()
		local hp = model:GetAttribute("SurvivorHealth")
		if typeof(hp) == "number" and entry.lastSurvivorHealth and hp < entry.lastSurvivorHealth then
			entry.hitFlinchTimer = 0
		end
		entry.lastSurvivorHealth = if typeof(hp) == "number" then hp else nil
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicState"):Connect(function()
		local nextState = model:GetAttribute("MimicState")
		if typeof(nextState) == "string" then
			local prev = entry.lastMimicState
			if (prev == "Disguise" or prev == "Suspicious") and (nextState == "Chase" or nextState == "Attack") then
				entry.revealTimer = 0
			end
			entry.lastMimicState = nextState
		end
	end))

	table.insert(entry.connections, model.Destroying:Connect(function()
		unregisterNPC(model)
	end))
end

local function tryRegisterInstance(inst: Instance)
	if inst:IsA("Model") and isTrackedType(inst:GetAttribute("NPCType")) then
		if inst.PrimaryPart then
			registerNPC(inst)
		else
			local conn: RBXScriptConnection? = nil
			conn = inst:GetPropertyChangedSignal("PrimaryPart"):Connect(function()
				if inst.PrimaryPart then
					if conn then
						conn:Disconnect()
					end
					registerNPC(inst)
				end
			end)
		end
	end
end

local function watchGraybox(graybox: Instance)
	for _, desc in ipairs(graybox:GetDescendants()) do
		tryRegisterInstance(desc)
	end
	graybox.DescendantAdded:Connect(tryRegisterInstance)
	graybox.DescendantRemoving:Connect(function(desc: Instance)
		if desc:IsA("Model") then
			unregisterNPC(desc)
		end
	end)
end

local existingGraybox = Workspace:FindFirstChild("FNABKGraybox")
if existingGraybox then
	watchGraybox(existingGraybox)
end
local existingCreature = Workspace:FindFirstChild("ListeningCreature")
if existingCreature then
	tryRegisterInstance(existingCreature)
end

Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "FNABKGraybox" then
		watchGraybox(child)
	elseif child.Name == "ListeningCreature" then
		tryRegisterInstance(child)
	end
end)

type PoseSet = {
	rootOffset: CFrame,
	joints: { [JointRole]: CFrame },
}

local function computePose(entry: TrackedNPC, dt: number, now: number): PoseSet
	local joints: { [JointRole]: CFrame } = {}
	local rootOffset = CFrame.identity

	local moveAlpha = AnimationCurves.clamp01(entry.animSpeed / 12)
	local swing, bob, sway = AnimationCurves.evalStrideWave(entry.stridePhase)
	local breath = math.sin(now * 2.1 + entry.seed)
	local npcType = entry.npcType

	local attackCoil, attackStrike = 0, 0
	if entry.attackTimer < ATTACK_DURATION then
		local p = AnimationCurves.clamp01(entry.attackTimer / ATTACK_DURATION)
		attackCoil, attackStrike = AnimationCurves.evalAttackLunge(p)
	end

	local flinch = 0
	if entry.hitFlinchTimer < FLINCH_DURATION then
		flinch = AnimationCurves.evalHitFlinch(AnimationCurves.clamp01(entry.hitFlinchTimer / FLINCH_DURATION))
	end

	if npcType == "Creature" then
		local windup = entry.model:GetAttribute("EnemyWindup") == true
		local tremor = if windup then math.sin(now * 38) * math.rad(3.5) else 0
		local crouchDrop = if windup then -0.55 else 0
		rootOffset = CFrame.new(0, crouchDrop + bob * 0.14 * moveAlpha, 0.25 * attackCoil - 1.15 * attackStrike)

		local waistPitch = math.rad(-18 - (if windup then 10 else 0) + 12 * attackCoil - 22 * attackStrike + breath * 2.2)
		joints.Waist = CFrame.Angles(waistPitch, sway * math.rad(8) * moveAlpha + tremor, sway * math.rad(5) * moveAlpha)
		joints.Neck = CFrame.Angles(math.rad(14 + (if windup then 8 else 0) - 8 * attackCoil + 10 * attackStrike), -sway * math.rad(5) * moveAlpha, tremor)

		local armSwing = swing * math.rad(46) * moveAlpha
		local windupArm = if windup then math.rad(-32) else 0
		local slashPitch = math.rad(-25 * attackCoil + 105 * attackStrike)
		joints.LeftShoulder = CFrame.Angles(math.rad(22) + armSwing + windupArm + slashPitch, 0, math.rad(-16 - 24 * attackCoil + 18 * attackStrike))
		joints.RightShoulder = CFrame.Angles(math.rad(22) - armSwing + windupArm + slashPitch, 0, math.rad(16 + 24 * attackCoil - 18 * attackStrike))
		joints.LeftElbow = CFrame.Angles(math.rad(38 + (if windup then 28 else 0) + 25 * attackStrike), 0, 0)
		joints.RightElbow = CFrame.Angles(math.rad(38 + (if windup then 28 else 0) + 25 * attackStrike), 0, 0)

		local legSwing = swing * math.rad(44) * moveAlpha
		local legBend = math.max(0, -swing) * math.rad(48) * moveAlpha
		local oppLegBend = math.max(0, swing) * math.rad(48) * moveAlpha
		joints.LeftHip = CFrame.Angles(legSwing + (if windup then math.rad(24) else 0), 0, 0)
		joints.RightHip = CFrame.Angles(-legSwing + (if windup then math.rad(24) else 0), 0, 0)
		joints.LeftKnee = CFrame.Angles(-legBend - (if windup then math.rad(36) else 0), 0, 0)
		joints.RightKnee = CFrame.Angles(-oppLegBend - (if windup then math.rad(36) else 0), 0, 0)
	elseif npcType == "Machine" then
		local state = entry.model:GetAttribute("EnemyState")
		local stomp = math.abs(math.sin(entry.stridePhase)) * 0.10 * moveAlpha
		rootOffset = CFrame.new(0, -stomp, -1.10 * attackStrike)

		joints.Waist = CFrame.Angles(math.rad(-4 - 16 * attackStrike), sway * math.rad(4) * moveAlpha, sway * math.rad(5) * moveAlpha)
		local radarYaw = if state == "Patrol" then math.sin(now * 1.4 + entry.seed) * math.rad(38) else 0
		joints.Neck = CFrame.Angles(math.rad(4 * attackStrike), radarYaw, 0)

		local armDrive = swing * math.rad(26) * moveAlpha
		local strikeArm = math.rad(78 * attackStrike)
		joints.LeftShoulder = CFrame.Angles(armDrive + strikeArm, 0, math.rad(-8))
		joints.RightShoulder = CFrame.Angles(-armDrive + strikeArm, 0, math.rad(8))
		joints.LeftElbow = CFrame.Angles(math.rad(24 + 20 * attackStrike), 0, 0)
		joints.RightElbow = CFrame.Angles(math.rad(24 + 20 * attackStrike), 0, 0)

		local legSwing = swing * math.rad(34) * moveAlpha
		joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
		joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
		joints.LeftKnee = CFrame.Angles(-math.max(0, -swing) * math.rad(36) * moveAlpha, 0, 0)
		joints.RightKnee = CFrame.Angles(-math.max(0, swing) * math.rad(36) * moveAlpha, 0, 0)
	elseif npcType == "Mimic" then
		local state = entry.model:GetAttribute("MimicState")
		local disguised = state == "Disguise" or state == "Suspicious"
		local stunned = state == "Stunned"
		local defeated = state == "Defeated"

		local targetDefeat = if defeated then 1 else 0
		entry.defeatAlpha += (targetDefeat - entry.defeatAlpha) * AnimationCurves.dampAlpha(8, dt)

		if entry.defeatAlpha > 0.01 then
			local d = entry.defeatAlpha
			rootOffset = CFrame.new(0, -1.9 * d, 0) * CFrame.Angles(math.rad(-82 * d), 0, math.rad(12 * d))
			joints.Waist = CFrame.Angles(math.rad(10 * d), 0, 0)
			joints.Neck = CFrame.Angles(math.rad(-14 * d), math.rad(16 * d), 0)
			joints.LeftShoulder = CFrame.Angles(math.rad(18 * d), 0, math.rad(-32 * d))
			joints.RightShoulder = CFrame.Angles(math.rad(14 * d), 0, math.rad(34 * d))
		elseif stunned then
			local reducedFlash = Players.LocalPlayer and Players.LocalPlayer:GetAttribute("FNABKReducedFlash") == true
			local freq = if reducedFlash then 6 else 44
			local amp = if reducedFlash then 3 else 11
			local shudder = math.sin(now * freq + entry.seed) * math.rad(amp)
			local shudder2 = math.cos(now * (freq * 0.87) + entry.seed) * math.rad(amp * 0.7)
			rootOffset = CFrame.new(shudder * 0.25, -0.18, 0)
			joints.Waist = CFrame.Angles(math.rad(10) + shudder * 0.6, shudder2, shudder * 0.5)
			joints.Neck = CFrame.Angles(math.rad(-12) - shudder * 0.8, -shudder2, shudder)
			joints.LeftShoulder = CFrame.Angles(math.rad(42) + shudder, 0, math.rad(-26))
			joints.RightShoulder = CFrame.Angles(math.rad(42) - shudder, 0, math.rad(26))
			joints.LeftElbow = CFrame.Angles(math.rad(45), 0, 0)
			joints.RightElbow = CFrame.Angles(math.rad(45), 0, 0)
		else
			local revealPitch, revealArm = 0, 0
			if entry.revealTimer < REVEAL_DURATION then
				local rp = AnimationCurves.clamp01(entry.revealTimer / REVEAL_DURATION)
				local pop = math.sin(rp * math.pi)
				revealPitch = math.rad(22 * pop)
				revealArm = math.rad(46 * pop)
			end

			local hunch = if disguised then -2 else -16
			local twitchRoll, twitchYaw = 0, 0
			if disguised then
				local cycle = (now + entry.seed) % TWITCH_PERIOD
				if cycle < TWITCH_DURATION then
					local tp = cycle / TWITCH_DURATION
					local bell = math.sin(tp * math.pi)
					local snap = AnimationCurves.easeOutBack(math.min(tp * 2, 1), 1.4)
					twitchRoll = math.rad(18) * bell * snap
					twitchYaw = math.rad(10) * bell
				end
			end

			local rightSlash = if entry.attackSeqCount % 2 == 0 then 1 else 0
			local leftSlash = 1 - rightSlash
			local slashTwist = (rightSlash - leftSlash) * math.rad(-26 * attackStrike + 14 * attackCoil)

			rootOffset = CFrame.new(0, bob * 0.12 * moveAlpha, 0.18 * attackCoil - 0.85 * attackStrike)
			joints.Waist = CFrame.Angles(
				math.rad(hunch + breath * 1.6 - 16 * attackStrike) + revealPitch,
				sway * math.rad(7) * moveAlpha + slashTwist,
				sway * math.rad(4) * moveAlpha
			)
			joints.Neck = CFrame.Angles(math.rad((if disguised then 2 else 12) + 8 * attackStrike), twitchYaw - slashTwist * 0.5, twitchRoll)

			local armSwing = swing * math.rad(42) * moveAlpha
			joints.LeftShoulder = CFrame.Angles(
				armSwing + math.rad(leftSlash * (-28 * attackCoil + 102 * attackStrike)) + revealArm,
				0,
				math.rad(-8 - 22 * (if entry.revealTimer < REVEAL_DURATION then 1 else 0))
			)
			joints.RightShoulder = CFrame.Angles(
				-armSwing + math.rad(rightSlash * (-28 * attackCoil + 102 * attackStrike)) + revealArm,
				0,
				math.rad(8 + 22 * (if entry.revealTimer < REVEAL_DURATION then 1 else 0))
			)
			joints.LeftElbow = CFrame.Angles(math.rad(22 + 30 * leftSlash * attackStrike), 0, 0)
			joints.RightElbow = CFrame.Angles(math.rad(22 + 30 * rightSlash * attackStrike), 0, 0)

			local legSwing = swing * math.rad(42) * moveAlpha
			joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
			joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
			joints.LeftKnee = CFrame.Angles(-math.max(0, -swing) * math.rad(44) * moveAlpha, 0, 0)
			joints.RightKnee = CFrame.Angles(-math.max(0, swing) * math.rad(44) * moveAlpha, 0, 0)
		end
	elseif npcType == "Student" then
		local state = entry.model:GetAttribute("StudentState")
		if state == "Incapacitated" then
			-- Server already pivots incapacitated students 90 deg; glide root smoothly without adding a second 90 deg rotation.
			joints.Waist = CFrame.Angles(math.rad(-8), 0, 0)
			joints.LeftShoulder = CFrame.Angles(math.rad(14), 0, math.rad(-18))
			joints.RightShoulder = CFrame.Angles(math.rad(14), 0, math.rad(18))
			joints.LeftKnee = CFrame.Angles(math.rad(-24), 0, 0)
			joints.RightKnee = CFrame.Angles(math.rad(-24), 0, 0)
		elseif state == "Fleeing" then
			rootOffset = CFrame.new(0, bob * 0.14 * moveAlpha, 0)
			joints.Waist = CFrame.Angles(math.rad(-14), sway * math.rad(9) * moveAlpha, 0)
			joints.Neck = CFrame.Angles(math.rad(10), 0, 0)
			local pump = swing * math.rad(54) * math.max(moveAlpha, 0.5)
			joints.LeftShoulder = CFrame.Angles(pump + math.rad(18), 0, math.rad(-8))
			joints.RightShoulder = CFrame.Angles(-pump + math.rad(18), 0, math.rad(8))
			joints.LeftElbow = CFrame.Angles(math.rad(75), 0, 0)
			joints.RightElbow = CFrame.Angles(math.rad(75), 0, 0)
			local legSwing = swing * math.rad(46) * math.max(moveAlpha, 0.5)
			joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
			joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
			joints.LeftKnee = CFrame.Angles(-math.max(0, -swing) * math.rad(48), 0, 0)
			joints.RightKnee = CFrame.Angles(-math.max(0, swing) * math.rad(48), 0, 0)
		elseif state == "Defending" then
			rootOffset = CFrame.new(0, breath * 0.03, -0.45 * attackStrike)
			joints.Waist = CFrame.Angles(math.rad(-8 - 12 * attackStrike), math.rad(-16 * attackStrike), 0)
			joints.Neck = CFrame.Angles(math.rad(6), math.rad(12 * attackStrike), 0)
			joints.LeftShoulder = CFrame.Angles(math.rad(48), 0, math.rad(-16))
			joints.RightShoulder = CFrame.Angles(math.rad(52 + 48 * attackStrike), 0, math.rad(16))
			joints.LeftElbow = CFrame.Angles(math.rad(80), 0, 0)
			joints.RightElbow = CFrame.Angles(math.rad(76 - 40 * attackStrike), 0, 0)
		else
			local targetYaw, targetPitch = 0, 0
			local localChar = Players.LocalPlayer and Players.LocalPlayer.Character
			local localRoot = localChar and localChar:FindFirstChild("HumanoidRootPart")
			if localRoot and localRoot:IsA("BasePart") then
				local rel = entry.smoothedRootCF:PointToObjectSpace(localRoot.Position)
				if rel.Magnitude <= 12 and rel.Z < 1.5 then
					targetYaw = math.clamp(math.atan2(-rel.X, -rel.Z), math.rad(-42), math.rad(42))
					targetPitch = math.clamp(math.atan2(rel.Y, math.sqrt(rel.X * rel.X + rel.Z * rel.Z)), math.rad(-18), math.rad(18))
				end
			end
			local lookAlpha = AnimationCurves.dampAlpha(8, dt)
			entry.headLookYaw += (targetYaw - entry.headLookYaw) * lookAlpha
			entry.headLookPitch += (targetPitch - entry.headLookPitch) * lookAlpha

			rootOffset = CFrame.new(0, bob * 0.08 * moveAlpha, 0)
			joints.Waist = CFrame.Angles(math.rad(breath * 1.5), sway * math.rad(4) * moveAlpha, 0)
			joints.Neck = CFrame.Angles(entry.headLookPitch, entry.headLookYaw, 0)
			local armSwing = swing * math.rad(28) * moveAlpha
			joints.LeftShoulder = CFrame.Angles(armSwing, 0, math.rad(-4))
			joints.RightShoulder = CFrame.Angles(-armSwing, 0, math.rad(4))
			local legSwing = swing * math.rad(30) * moveAlpha
			joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
			joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
		end
	end

	if flinch > 0.001 then
		joints.Waist = (joints.Waist or CFrame.identity) * CFrame.Angles(math.rad(18 * flinch), math.rad(-10 * flinch), math.rad(-6 * flinch))
		joints.Neck = (joints.Neck or CFrame.identity) * CFrame.Angles(math.rad(-14 * flinch), math.rad(8 * flinch), 0)
		joints.LeftShoulder = (joints.LeftShoulder or CFrame.identity) * CFrame.Angles(math.rad(24 * flinch), 0, math.rad(-14 * flinch))
		joints.RightShoulder = (joints.RightShoulder or CFrame.identity) * CFrame.Angles(math.rad(24 * flinch), 0, math.rad(14 * flinch))
	end

	return {
		rootOffset = rootOffset,
		joints = joints,
	}
end

local function applySubRigPose(rig: SubRig, animatedRootCF: CFrame, pose: PoseSet)
	if rig.visualRoot.Parent then
		rig.visualRoot.CFrame = animatedRootCF * rig.rootToVisual
	end

	for _, node in ipairs(rig.nodes) do
		if node.part0.Parent and node.part1.Parent then
			local angle = if node.role then (pose.joints[node.role] or CFrame.identity) else CFrame.identity
			node.part1.CFrame = node.part0.CFrame * node.pivotIn0 * angle * node.pivotIn1Inv
		end
	end

	for _, extra in ipairs(rig.extras) do
		if extra.part.Parent and extra.host.Parent then
			extra.part.CFrame = extra.host.CFrame * extra.offset
		end
	end

	if next(rig.bones) ~= nil then
		local function setBone(name: string, role: JointRole)
			local bone = rig.bones[name]
			if bone and bone.Parent then
				bone.Transform = pose.joints[role] or CFrame.identity
			end
		end
		setBone("pelvis", "Waist")
		setBone("spine", "Waist")
		setBone("head", "Neck")
		setBone("arm_l", "LeftShoulder")
		setBone("arm_r", "RightShoulder")
		setBone("lowerarm_l", "LeftElbow")
		setBone("lowerarm_r", "RightElbow")
		setBone("upperleg.l", "LeftHip")
		setBone("upperleg.r", "RightHip")
		setBone("lowerleg.l", "LeftKnee")
		setBone("lowerleg.r", "RightKnee")
	end
end

local function applyGrayboxPose(rig: GrayboxRig, animatedRootCF: CFrame, pose: PoseSet)
	if not rig.torso.Parent then
		return
	end
	local waistAngle = pose.joints.Waist or CFrame.identity
	rig.torso.CFrame = animatedRootCF * rig.torsoBindRel * waistAngle

	for _, limb in ipairs(rig.limbs) do
		if limb.part.Parent then
			local angle = pose.joints[limb.role] or CFrame.identity
			limb.part.CFrame = rig.torso.CFrame * limb.pivotIn0 * angle * limb.pivotIn1Inv
		end
	end

	if rig.head and rig.head.Parent then
		for _, eye in ipairs(rig.eyes) do
			if eye.part.Parent then
				eye.part.CFrame = rig.head.CFrame * eye.offset
			end
		end
	end
end

RunService.RenderStepped:Connect(function(dt: number)
	local clampedDt = math.min(dt, 0.1)
	local now = os.clock()
	local cam = Workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else nil

	for model, entry in pairs(tracked) do
		if not model.Parent or not entry.root.Parent then
			unregisterNPC(model)
			continue
		end

		local serverCF = entry.root.CFrame
		if camPos and (serverCF.Position - camPos).Magnitude > CULL_DISTANCE_STUDS then
			continue
		end

		if (serverCF.Position - entry.smoothedRootCF.Position).Magnitude > TELEPORT_SNAP_STUDS then
			entry.smoothedRootCF = serverCF
		else
			entry.smoothedRootCF = entry.smoothedRootCF:Lerp(serverCF, AnimationCurves.dampAlpha(16, clampedDt))
		end

		local serverPos = serverCF.Position
		local flatDelta = Vector3.new(serverPos.X - entry.lastServerPos.X, 0, serverPos.Z - entry.lastServerPos.Z)
		if flatDelta.Magnitude > 0.02 then
			local tickDt = math.max(now - entry.lastServerMoveAt, 0.05)
			entry.tickSpeed = math.clamp(flatDelta.Magnitude / tickDt, 0, 28)
			entry.lastServerPos = serverPos
			entry.lastServerMoveAt = now
		elseif now - entry.lastServerMoveAt > 0.22 then
			entry.tickSpeed = 0
		end

		entry.animSpeed += (entry.tickSpeed - entry.animSpeed) * AnimationCurves.dampAlpha(10, clampedDt)
		local strideFreq = if entry.npcType == "Creature" then 0.55
			elseif entry.npcType == "Machine" then 0.48
			elseif entry.npcType == "Mimic" then 0.62
			else 0.60
		entry.stridePhase += entry.animSpeed * strideFreq * clampedDt

		if entry.attackTimer < ATTACK_DURATION then
			entry.attackTimer += clampedDt
		end
		if entry.hitFlinchTimer < FLINCH_DURATION then
			entry.hitFlinchTimer += clampedDt
		end
		if entry.revealTimer < REVEAL_DURATION then
			entry.revealTimer += clampedDt
		end

		local pose = computePose(entry, clampedDt, now)
		local animatedRootCF = entry.smoothedRootCF * pose.rootOffset

		for _, subRig in ipairs(entry.subRigs) do
			if subRig.model.Parent then
				applySubRigPose(subRig, animatedRootCF, pose)
			end
		end

		if entry.grayboxRig then
			applyGrayboxPose(entry.grayboxRig, animatedRootCF, pose)
		end
	end
end)
