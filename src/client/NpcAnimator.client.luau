--!strict
-- Client-side 60 FPS procedural NPC animator (root smoothing, zero-pop FK, bones, graybox limbs).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local AnimationCurves = require(sharedFolder:WaitForChild("AnimationCurves"))
local EnemyVisuals = require(script.Parent:WaitForChild("EnemyVisuals"))

local CULL_DISTANCE_STUDS = 160
local TELEPORT_SNAP_STUDS = 18
local ATTACK_DURATION = 0.44
local FLINCH_DURATION = 0.24
local HEAVY_FLINCH_DURATION = 0.36
local REVEAL_DURATION = 0.45
local TWITCH_PERIOD = 3.4
local TWITCH_DURATION = 0.42
local EYE_LOCK_RANGE = 45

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

type BoneBinding = {
	bone: Bone,
	role: JointRole,
}

type SubRig = {
	model: Model,
	visualRoot: BasePart,
	rootToVisual: CFrame,
	nodes: { MotorNode },
	extras: { ExtraPart },
	boneBindings: { BoneBinding },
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

type EnemyVisualAttachment = {
	part: BasePart,
	host: BasePart,
	offset: CFrame,
}

type EnemyVisualHosts = {
	root: BasePart,
	torso: BasePart?,
	head: BasePart?,
	leftHand: BasePart?,
	rightHand: BasePart?,
}

type EnemyVisualState = {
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

type EnemyVisualHandle = {
	attachments: { EnemyVisualAttachment },
	updateState: (state: EnemyVisualState) -> (),
	triggerAttackSlash: (originCF: CFrame) -> (),
	triggerRevealBurst: (pos: Vector3) -> (),
	triggerDefeatBurst: (pos: Vector3) -> (),
	destroy: () -> (),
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
	flinchDuration: number,
	flinchDirX: number,
	flinchHeavy: boolean,
	knockbackZ: number,
	windupAlpha: number,
	revealTimer: number,
	defeatAlpha: number,
	defeatBurstPlayed: boolean,
	headLookYaw: number,
	headLookPitch: number,
	maxHealth: number?,
	lastEnemyHealth: number?,
	lastMimicHealth: number?,
	lastSurvivorHealth: number?,
	lastMimicState: string?,
	subRigs: { SubRig },
	watchedSubModels: { [Model]: boolean },
	grayboxRig: GrayboxRig?,
	visuals: EnemyVisualHandle?,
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

local function detectBoneSide(lowerName: string): ("Left" | "Right")?
	if
		string.find(lowerName, "left", 1, true)
		or string.match(lowerName, "^l[ _%.%-]")
		or string.match(lowerName, "[ _%.%-]l$")
		or string.match(lowerName, "[ _%.%-]l[ _%.%-%d]")
	then
		return "Left"
	end
	if
		string.find(lowerName, "right", 1, true)
		or string.match(lowerName, "^r[ _%.%-]")
		or string.match(lowerName, "[ _%.%-]r$")
		or string.match(lowerName, "[ _%.%-]r[ _%.%-%d]")
	then
		return "Right"
	end
	return nil
end

local function classifyBoneRole(boneName: string): JointRole?
	local n = string.lower(boneName)
	if string.find(n, "head", 1, true) or string.find(n, "neck", 1, true) then
		return "Neck"
	elseif
		string.find(n, "spine", 1, true)
		or string.find(n, "chest", 1, true)
		or string.find(n, "torso", 1, true)
		or string.find(n, "pelvis", 1, true)
		or string.find(n, "hips", 1, true)
		or n == "waist"
	then
		return "Waist"
	end

	local side = detectBoneSide(n)
	if not side then
		return nil
	end

	if string.find(n, "hand", 1, true) or string.find(n, "wrist", 1, true) then
		return if side == "Left" then "LeftWrist" else "RightWrist"
	elseif
		string.find(n, "forearm", 1, true)
		or string.find(n, "lowerarm", 1, true)
		or string.find(n, "lower_arm", 1, true)
		or string.find(n, "lower arm", 1, true)
		or string.find(n, "elbow", 1, true)
	then
		return if side == "Left" then "LeftElbow" else "RightElbow"
	elseif
		string.find(n, "upperarm", 1, true)
		or string.find(n, "upper_arm", 1, true)
		or string.find(n, "upper arm", 1, true)
		or string.find(n, "shoulder", 1, true)
		or string.find(n, "clavicle", 1, true)
		or string.find(n, "arm", 1, true)
	then
		return if side == "Left" then "LeftShoulder" else "RightShoulder"
	elseif string.find(n, "foot", 1, true) or string.find(n, "ankle", 1, true) then
		return if side == "Left" then "LeftAnkle" else "RightAnkle"
	elseif
		string.find(n, "lowerleg", 1, true)
		or string.find(n, "lower_leg", 1, true)
		or string.find(n, "lower leg", 1, true)
		or string.find(n, "shin", 1, true)
		or string.find(n, "calf", 1, true)
		or string.find(n, "knee", 1, true)
	then
		return if side == "Left" then "LeftKnee" else "RightKnee"
	elseif
		string.find(n, "upleg", 1, true)
		or string.find(n, "upperleg", 1, true)
		or string.find(n, "upper_leg", 1, true)
		or string.find(n, "upper leg", 1, true)
		or string.find(n, "thigh", 1, true)
		or string.find(n, "hip", 1, true)
	then
		return if side == "Left" then "LeftHip" else "RightHip"
	elseif string.find(n, "leg", 1, true) then
		return if side == "Left" then "LeftKnee" else "RightKnee"
	end
	return nil
end

type JointLink = {
	part0: BasePart,
	part1: BasePart,
	pivotIn0: CFrame,
	name: string,
	isMotor: boolean,
	score: number,
}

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

	local bestByPart1: { [BasePart]: JointLink } = {}
	local boneBindings: { BoneBinding } = {}

	for _, desc in ipairs(visual:GetDescendants()) do
		if desc:IsA("Motor6D") then
			local p0 = desc.Part0
			local p1 = desc.Part1
			if p0 and p1 and p0:IsA("BasePart") and p1:IsA("BasePart") and p0 ~= p1 and p1 ~= visualRoot then
				local s = scoreMotor(desc)
				local prev = bestByPart1[p1]
				if not prev or not prev.isMotor or s > prev.score then
					bestByPart1[p1] = {
						part0 = p0,
						part1 = p1,
						pivotIn0 = CFrame.new(desc.C0.Position),
						name = desc.Name,
						isMotor = true,
						score = s,
					}
				end
			end
		elseif desc:IsA("AnimationConstraint") then
			local att0 = desc.Attachment0
			local att1 = desc.Attachment1
			local p0 = if att0 then att0.Parent else nil
			local p1 = if att1 then att1.Parent else nil
			if att0 and att1 and p0 and p1 and p0:IsA("BasePart") and p1:IsA("BasePart") and p0 ~= p1 and p1 ~= visualRoot then
				local prev = bestByPart1[p1]
				if not prev or not prev.isMotor then
					local bindRel = p0.CFrame:ToObjectSpace(p1.CFrame)
					local jointRel = att0.CFrame * att1.CFrame:Inverse()
					local posError = (bindRel.Position - jointRel.Position).Magnitude
					local s = -posError * 10 + (if STANDARD_JOINT_NAMES[desc.Name] then 5 else 0) - 100
					if not prev or s > prev.score then
						bestByPart1[p1] = {
							part0 = p0,
							part1 = p1,
							pivotIn0 = CFrame.new(att0.CFrame.Position),
							name = desc.Name,
							isMotor = false,
							score = s,
						}
					end
				end
			end
		elseif desc:IsA("Bone") then
			local role = classifyBoneRole(desc.Name)
			if role then
				table.insert(boneBindings, {
					bone = desc,
					role = role,
				})
			end
		end
	end

	local childrenByPart0: { [BasePart]: { JointLink } } = {}
	for _, link in pairs(bestByPart1) do
		local list = childrenByPart0[link.part0]
		if not list then
			list = {}
			childrenByPart0[link.part0] = list
		end
		table.insert(list, link)
	end

	local nodes: { MotorNode } = {}
	local drivenParts: { [BasePart]: boolean } = { [visualRoot] = true }
	local queue: { BasePart } = { visualRoot }
	local headIndex = 1
	while headIndex <= #queue do
		local parentPart = queue[headIndex]
		headIndex += 1
		local links = childrenByPart0[parentPart]
		if links then
			for _, link in ipairs(links) do
				local childPart = link.part1
				if not drivenParts[childPart] then
					drivenParts[childPart] = true
					local bindRel = parentPart.CFrame:ToObjectSpace(childPart.CFrame)
					local pivotIn0 = link.pivotIn0
					local pivotIn1Inv = pivotIn0:Inverse() * bindRel
					table.insert(nodes, {
						part0 = parentPart,
						part1 = childPart,
						pivotIn0 = pivotIn0,
						pivotIn1Inv = pivotIn1Inv,
						role = classifyRole(link.name, childPart.Name),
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
		boneBindings = boneBindings,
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

local function isHostileType(npcType: string): boolean
	return npcType == "Mimic" or npcType == "Creature" or npcType == "Machine"
end

local function getCurrentHealth(model: Model, npcType: string): number?
	local key = if npcType == "Mimic" then "MimicHealth" else "EnemyHealth"
	local hp = model:GetAttribute(key)
	if typeof(hp) == "number" then
		return hp
	end
	return nil
end

local function getHpRatio(entry: TrackedNPC): number
	if not isHostileType(entry.npcType) then
		return 1
	end
	local hp = getCurrentHealth(entry.model, entry.npcType)
	if not hp then
		return 1
	end
	if not entry.maxHealth or hp > entry.maxHealth then
		entry.maxHealth = hp
	end
	local maxHp = entry.maxHealth :: number
	if maxHp <= 0 then
		return 0
	end
	return math.clamp(hp / maxHp, 0, 1)
end

local function triggerDefeatBurstOnce(entry: TrackedNPC)
	if entry.defeatBurstPlayed then
		return
	end
	entry.defeatBurstPlayed = true
	if entry.visuals then
		entry.visuals.triggerDefeatBurst(entry.smoothedRootCF.Position)
	end
end

local function findSubRigPart(subRig: SubRig, names: { string }, roles: { JointRole }): BasePart?
	for _, name in ipairs(names) do
		local found = subRig.model:FindFirstChild(name, true)
		if found and found:IsA("BasePart") then
			return found
		end
	end
	for _, role in ipairs(roles) do
		for _, node in ipairs(subRig.nodes) do
			if node.role == role and node.part1.Parent then
				return node.part1
			end
		end
	end
	return nil
end

local function resolveHostLimbs(entry: TrackedNPC): EnemyVisualHosts
	local hosts: EnemyVisualHosts = {
		root = entry.root,
	}

	if entry.npcType == "Mimic" then
		local rig = entry.grayboxRig
		if rig then
			hosts.torso = rig.torso
			hosts.head = rig.head
			for _, limb in ipairs(rig.limbs) do
				if limb.role == "LeftShoulder" or limb.part.Name == "LeftArm" then
					hosts.leftHand = limb.part
				elseif limb.role == "RightShoulder" or limb.part.Name == "RightArm" then
					hosts.rightHand = limb.part
				end
			end
		end
		return hosts
	end

	for _, subRig in ipairs(entry.subRigs) do
		if subRig.model.Parent then
			hosts.torso = findSubRigPart(subRig, { "UpperTorso", "Torso" }, { "Waist" })
			hosts.head = findSubRigPart(subRig, { "Head" }, { "Neck" })
			hosts.leftHand = findSubRigPart(subRig, { "LeftHand", "Left Arm" }, { "LeftWrist", "LeftElbow", "LeftShoulder" })
			hosts.rightHand = findSubRigPart(subRig, { "RightHand", "Right Arm" }, { "RightWrist", "RightElbow", "RightShoulder" })
			break
		end
	end

	return hosts
end

local function attachVisuals(entry: TrackedNPC)
	if entry.visuals then
		entry.visuals.destroy()
		entry.visuals = nil
	end
	if not isHostileType(entry.npcType) then
		return
	end
	entry.visuals = EnemyVisuals.attach(entry.model, entry.npcType, resolveHostLimbs(entry))
end

local function unregisterNPC(model: Model)
	local entry = tracked[model]
	if not entry then
		return
	end
	tracked[model] = nil
	if entry.visuals then
		entry.visuals.destroy()
		entry.visuals = nil
	end
	for _, conn in ipairs(entry.connections) do
		conn:Disconnect()
	end
	table.clear(entry.connections)
end

local function rebuildSubModel(entry: TrackedNPC, subModel: Model): boolean
	for i = #entry.subRigs, 1, -1 do
		if entry.subRigs[i].model == subModel then
			table.remove(entry.subRigs, i)
		end
	end
	local rig = buildSubRig(entry.root, subModel)
	if rig then
		table.insert(entry.subRigs, rig)
		return true
	end
	return false
end

local function attachSubModel(entry: TrackedNPC, child: Instance): boolean
	if not child:IsA("Model") then
		return false
	end
	if not entry.watchedSubModels[child] then
		entry.watchedSubModels[child] = true
		local rebuildToken = 0
		table.insert(entry.connections, child.DescendantAdded:Connect(function(desc: Instance)
			if
				desc:IsA("Motor6D")
				or desc:IsA("AnimationConstraint")
				or desc:IsA("Bone")
				or desc:IsA("BasePart")
			then
				rebuildToken += 1
				local myToken = rebuildToken
				task.delay(0.15, function()
					if
						myToken ~= rebuildToken
						or tracked[entry.model] ~= entry
						or not child.Parent
						or not entry.root.Parent
					then
						return
					end
					rebuildSubModel(entry, child)
					attachVisuals(entry)
				end)
			end
		end))
	end
	for _, existing in ipairs(entry.subRigs) do
		if existing.model == child then
			return false
		end
	end
	local rig = buildSubRig(entry.root, child)
	if rig then
		table.insert(entry.subRigs, rig)
		return true
	end
	return false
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
	local npcTypeStr = npcType :: string
	local initialMimicState = model:GetAttribute("MimicState")
	local initialEnemyHp = if typeof(model:GetAttribute("EnemyHealth")) == "number" then model:GetAttribute("EnemyHealth") :: number else nil
	local initialMimicHp = if typeof(model:GetAttribute("MimicHealth")) == "number" then model:GetAttribute("MimicHealth") :: number else nil
	local initialMaxHp = if npcTypeStr == "Mimic" then initialMimicHp else initialEnemyHp
	local entry: TrackedNPC = {
		model = model,
		root = root,
		npcType = npcTypeStr,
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
		flinchDuration = FLINCH_DURATION,
		flinchDirX = -1,
		flinchHeavy = false,
		knockbackZ = 0,
		windupAlpha = 0,
		revealTimer = REVEAL_DURATION,
		defeatAlpha = 0,
		defeatBurstPlayed = false,
		headLookYaw = 0,
		headLookPitch = 0,
		maxHealth = initialMaxHp,
		lastEnemyHealth = initialEnemyHp,
		lastMimicHealth = initialMimicHp,
		lastSurvivorHealth = if typeof(model:GetAttribute("SurvivorHealth")) == "number" then model:GetAttribute("SurvivorHealth") :: number else nil,
		lastMimicState = if typeof(initialMimicState) == "string" then initialMimicState else nil,
		subRigs = {},
		watchedSubModels = {},
		grayboxRig = buildGrayboxRig(model, root),
		visuals = nil,
		connections = {},
	}
	tracked[model] = entry

	for _, child in ipairs(model:GetChildren()) do
		attachSubModel(entry, child)
	end
	attachVisuals(entry)

	table.insert(entry.connections, model.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			task.defer(function()
				if tracked[model] == entry and child.Parent == model then
					if attachSubModel(entry, child) then
						attachVisuals(entry)
					end
				end
			end)
		elseif child:IsA("BasePart") and not entry.grayboxRig then
			task.defer(function()
				if tracked[model] == entry then
					entry.grayboxRig = buildGrayboxRig(model, entry.root)
					if entry.grayboxRig then
						attachVisuals(entry)
					end
				end
			end)
		end
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyAttackSeq"):Connect(function()
		entry.attackTimer = 0
		entry.attackSeqCount += 1
		if entry.visuals then
			entry.visuals.triggerAttackSlash(entry.smoothedRootCF)
		end
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyHealth"):Connect(function()
		local hp = model:GetAttribute("EnemyHealth")
		if typeof(hp) == "number" then
			if not entry.maxHealth or hp > entry.maxHealth then
				entry.maxHealth = hp
			end
			if entry.lastEnemyHealth and hp < entry.lastEnemyHealth then
				entry.hitFlinchTimer = 0
			end
			if hp <= 0 then
				triggerDefeatBurstOnce(entry)
			end
		end
		entry.lastEnemyHealth = if typeof(hp) == "number" then hp else nil
	end))

	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicHealth"):Connect(function()
		local hp = model:GetAttribute("MimicHealth")
		if typeof(hp) == "number" then
			if not entry.maxHealth or hp > entry.maxHealth then
				entry.maxHealth = hp
			end
			if entry.lastMimicHealth and hp < entry.lastMimicHealth then
				entry.hitFlinchTimer = 0
			end
			if hp <= 0 then
				triggerDefeatBurstOnce(entry)
			end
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
			if (prev == "Disguise" or prev == "Suspicious") and (nextState == "Chase" or nextState == "Attack" or nextState == "Search") then
				entry.revealTimer = 0
				if entry.visuals then
					entry.visuals.triggerRevealBurst(entry.smoothedRootCF.Position)
				end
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

local function applyDirectionalFlinch(entry: TrackedNPC, sourcePos: Vector3?, isHeavy: boolean)
	local dirX = -1
	if sourcePos then
		local localHit = entry.smoothedRootCF:PointToObjectSpace(sourcePos)
		if math.abs(localHit.X) > 0.05 then
			dirX = math.clamp(-localHit.X / math.max(math.abs(localHit.X), 0.5), -1, 1)
		elseif (entry.attackSeqCount % 2) == 1 then
			dirX = 1
		end
	end
	entry.flinchDirX = dirX
	entry.flinchHeavy = isHeavy
	entry.flinchDuration = if isHeavy then HEAVY_FLINCH_DURATION else FLINCH_DURATION
	entry.hitFlinchTimer = 0
	entry.knockbackZ = if isHeavy then 0.65 else 0.38
end

local function bindRemotesFolder(remotes: Instance)
	local boundCombat = false
	local boundFirearm = false

	local function tryBind(child: Instance)
		if not boundCombat and child.Name == "CombatVFX" and child:IsA("RemoteEvent") then
			boundCombat = true
			child.OnClientEvent:Connect(function(attacker: unknown, hitPos: unknown, isDefeat: unknown, targetModel: unknown)
				if typeof(targetModel) ~= "Instance" or not targetModel:IsA("Model") then
					return
				end
				local entry = tracked[targetModel]
				if not entry then
					return
				end
				local sourcePos: Vector3? = nil
				if typeof(attacker) == "Instance" and attacker:IsA("Player") and attacker.Character then
					local attackerRoot = attacker.Character:FindFirstChild("HumanoidRootPart")
					if attackerRoot and attackerRoot:IsA("BasePart") then
						sourcePos = attackerRoot.Position
					end
				end
				if not sourcePos and typeof(hitPos) == "Vector3" then
					sourcePos = hitPos
				end
				local comboAttr = if typeof(attacker) == "Instance" then attacker:GetAttribute("FNABKSwingCombo") else nil
				local combo = if typeof(comboAttr) == "number" then comboAttr else 1
				local defeatFlag = isDefeat == true
				applyDirectionalFlinch(entry, sourcePos, combo == 3 or defeatFlag)
				if defeatFlag then
					triggerDefeatBurstOnce(entry)
				end
			end)
		elseif not boundFirearm and child.Name == "FirearmVFX" and child:IsA("RemoteEvent") then
			boundFirearm = true
			child.OnClientEvent:Connect(function(_shooter: unknown, origin: unknown, endPositions: unknown, weaponKind: unknown, hitEnemy: unknown)
				if hitEnemy ~= true or typeof(endPositions) ~= "table" or typeof(origin) ~= "Vector3" then
					return
				end
				local isHeavy = weaponKind == "Shotgun"
				local hitEntries: { [TrackedNPC]: boolean } = {}
				for _, endPos in ipairs(endPositions :: { unknown }) do
					if typeof(endPos) == "Vector3" then
						local bestEntry: TrackedNPC? = nil
						local bestDist = 4.5
						for _, entry in pairs(tracked) do
							if isHostileType(entry.npcType) then
								local d = (entry.smoothedRootCF.Position - endPos).Magnitude
								if d < bestDist then
									bestDist = d
									bestEntry = entry
								end
							end
						end
						if bestEntry and not hitEntries[bestEntry] then
							hitEntries[bestEntry] = true
							applyDirectionalFlinch(bestEntry, origin, isHeavy)
						end
					end
				end
			end)
		end
	end

	for _, child in ipairs(remotes:GetChildren()) do
		tryBind(child)
	end
	remotes.ChildAdded:Connect(tryBind)
end

local existingRemotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
if existingRemotes then
	bindRemotesFolder(existingRemotes)
end
ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
	if child.Name == "FNABKRemotes" then
		bindRemotesFolder(child)
	end
end)

local function updateHeadEyeLock(entry: TrackedNPC, active: boolean, dt: number): (number, number)
	local targetYaw, targetPitch = 0, 0
	if active then
		local bestDist = EYE_LOCK_RANGE
		local bestPos: Vector3? = nil
		local selfPos = entry.smoothedRootCF.Position
		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			if char then
				local hum = char:FindFirstChildOfClass("Humanoid")
				local hrp = char:FindFirstChild("HumanoidRootPart")
				if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
					local d = (hrp.Position - selfPos).Magnitude
					if d <= bestDist then
						bestDist = d
						bestPos = hrp.Position
					end
				end
			end
		end
		if bestPos then
			local rel = entry.smoothedRootCF:PointToObjectSpace(bestPos)
			targetYaw = math.clamp(math.atan2(-rel.X, -rel.Z), math.rad(-45), math.rad(45))
			targetPitch = math.clamp(math.atan2(rel.Y, math.sqrt(rel.X * rel.X + rel.Z * rel.Z)), math.rad(-20), math.rad(20))
		end
	end
	local lookAlpha = AnimationCurves.dampAlpha(8, dt)
	entry.headLookYaw += (targetYaw - entry.headLookYaw) * lookAlpha
	entry.headLookPitch += (targetPitch - entry.headLookPitch) * lookAlpha
	return entry.headLookPitch, entry.headLookYaw
end

type PoseSet = {
	rootOffset: CFrame,
	joints: { [JointRole]: CFrame },
}

local function hasArticulatedLimbs(entry: TrackedNPC): boolean
	if entry.grayboxRig and #entry.grayboxRig.limbs > 0 then
		return true
	end
	for _, rig in ipairs(entry.subRigs) do
		if #rig.nodes > 0 or #rig.boneBindings > 0 then
			return true
		end
	end
	return false
end

local function computePose(entry: TrackedNPC, dt: number, now: number): PoseSet
	local joints: { [JointRole]: CFrame } = {}
	local rootOffset = CFrame.identity

	local moveAlpha = AnimationCurves.clamp01(entry.animSpeed / 12)
	local swing, bob, sway = AnimationCurves.evalStrideWave(entry.stridePhase)
	local breath = math.sin(now * 2.1 + entry.seed)
	local npcType = entry.npcType
	local articulated = hasArticulatedLimbs(entry)
	local bodyScale = if articulated then 0.55 else 1.15
	local strideHop = math.abs(math.sin(entry.stridePhase))

	local attackCoil, attackStrike = 0, 0
	if entry.attackTimer < ATTACK_DURATION then
		local p = AnimationCurves.clamp01(entry.attackTimer / ATTACK_DURATION)
		attackCoil, attackStrike = AnimationCurves.evalAttackLunge(p)
	end

	local flinch = 0
	if entry.hitFlinchTimer < entry.flinchDuration then
		flinch = AnimationCurves.evalHitFlinch(AnimationCurves.clamp01(entry.hitFlinchTimer / entry.flinchDuration))
	end

	local hpRatio = getHpRatio(entry)

	if npcType == "Creature" then
		local state = entry.model:GetAttribute("EnemyState")
		local stunned = state == "Stunned"
		local windup = entry.model:GetAttribute("EnemyWindup") == true
		local targetWindup = if windup then 1 else 0
		entry.windupAlpha += (targetWindup - entry.windupAlpha) * AnimationCurves.dampAlpha(9, dt)
		local wa = entry.windupAlpha

		local tremor = math.sin(now * 38) * math.rad(3.5) * wa
		local crouchDrop = -0.62 * wa
		local isChasing = state == "Chase" or state == "Attack"
		local chasePitch = math.rad((if isChasing then -13 else -6) * moveAlpha * bodyScale)
		local strideRoll = sway * math.rad(9) * moveAlpha * bodyScale
		local strideYaw = swing * math.rad(6) * moveAlpha * bodyScale
		local windupPitch = math.rad(-14 * wa) * bodyScale
		local lungePitch = math.rad(14 * attackCoil - 24 * attackStrike) * bodyScale
		local lungeYaw = math.rad(12 * attackStrike) * bodyScale
		local hopY = (bob * 0.16 + strideHop * 0.22) * moveAlpha

		if stunned then
			local shudder = math.sin(now * 36 + entry.seed) * math.rad(9)
			local shudder2 = math.cos(now * 31 + entry.seed) * math.rad(7)
			rootOffset = CFrame.new(shudder * 0.22, -0.18, 0) * CFrame.Angles(math.rad(10) + shudder * 0.5, shudder2, shudder * 0.8)
		else
			rootOffset = CFrame.new(0, crouchDrop + hopY, 0.25 * attackCoil - 0.55 * attackStrike)
				* CFrame.Angles(chasePitch + windupPitch + lungePitch, strideYaw + lungeYaw + tremor * bodyScale, strideRoll + tremor * 0.8)
		end

		local eyeLockActive = state == "Investigate" or state == "Chase"
		local headPitch, headYaw = updateHeadEyeLock(entry, eyeLockActive and not stunned, dt)

		local waistPitch = math.rad(-18 - 10 * wa + 12 * attackCoil - 22 * attackStrike + breath * 2.2)
		joints.Waist = CFrame.Angles(waistPitch, sway * math.rad(8) * moveAlpha + tremor, sway * math.rad(5) * moveAlpha)
		joints.Neck = CFrame.Angles(math.rad(14 + 14 * wa - 8 * attackCoil + 10 * attackStrike) + headPitch, -sway * math.rad(5) * moveAlpha + headYaw, tremor)

		local armSwing = swing * math.rad(56) * moveAlpha
		local windupArm = math.rad(-32 * wa)
		local slashPitch = math.rad(-25 * attackCoil + 105 * attackStrike)
		joints.LeftShoulder = CFrame.Angles(math.rad(22) + armSwing + windupArm + slashPitch, 0, math.rad(-16 - 20 * wa - 24 * attackCoil + 18 * attackStrike))
		joints.RightShoulder = CFrame.Angles(math.rad(22) - armSwing + windupArm + slashPitch, 0, math.rad(16 + 20 * wa + 24 * attackCoil - 18 * attackStrike))
		joints.LeftElbow = CFrame.Angles(math.rad(38 + 28 * wa + 25 * attackStrike), 0, 0)
		joints.RightElbow = CFrame.Angles(math.rad(38 + 28 * wa + 25 * attackStrike), 0, 0)
		local clawCurl = math.rad(18 + 6 * math.sin(now * 3 + entry.seed) - 36 * wa + 44 * attackStrike)
		joints.LeftWrist = CFrame.Angles(clawCurl, 0, math.rad(-10 * wa))
		joints.RightWrist = CFrame.Angles(clawCurl, 0, math.rad(10 * wa))

		local legSwing = swing * math.rad(56) * moveAlpha
		local legBend = math.max(0, -swing) * math.rad(56) * moveAlpha
		local oppLegBend = math.max(0, swing) * math.rad(56) * moveAlpha
		joints.LeftHip = CFrame.Angles(legSwing + math.rad(24 * wa), 0, 0)
		joints.RightHip = CFrame.Angles(-legSwing + math.rad(24 * wa), 0, 0)
		joints.LeftKnee = CFrame.Angles(-legBend - math.rad(36 * wa), 0, 0)
		joints.RightKnee = CFrame.Angles(-oppLegBend - math.rad(36 * wa), 0, 0)
		joints.LeftAnkle = CFrame.Angles(-swing * math.rad(22) * moveAlpha, 0, 0)
		joints.RightAnkle = CFrame.Angles(swing * math.rad(22) * moveAlpha, 0, 0)
	elseif npcType == "Machine" then
		local state = entry.model:GetAttribute("EnemyState")
		local stunned = state == "Stunned"
		local stomp = strideHop * 0.16 * moveAlpha
		local isChasing = state == "Chase" or state == "Attack"
		local chasePitch = math.rad((if isChasing then -8 else -3) * moveAlpha * bodyScale)
		local strideRoll = sway * math.rad(7) * moveAlpha * bodyScale
		local strideYaw = swing * math.rad(4) * moveAlpha * bodyScale
		local lungePitch = math.rad(8 * attackCoil - 16 * attackStrike) * bodyScale
		if stunned then
			local shudder = math.sin(now * 32 + entry.seed) * math.rad(7)
			rootOffset = CFrame.new(shudder * 0.18, -0.14, 0) * CFrame.Angles(math.rad(6), shudder * 0.7, shudder)
		else
			rootOffset = CFrame.new(0, -stomp, 0.15 * attackCoil - 0.55 * attackStrike)
				* CFrame.Angles(chasePitch + lungePitch, strideYaw, strideRoll)
		end

		local eyeLockActive = state == "Investigate" or state == "Chase"
		local headPitch, headYaw = updateHeadEyeLock(entry, eyeLockActive and not stunned, dt)

		joints.Waist = CFrame.Angles(math.rad(-4 - 16 * attackStrike), sway * math.rad(4) * moveAlpha, sway * math.rad(5) * moveAlpha)
		local radarYaw = if state == "Patrol" then math.sin(now * 1.4 + entry.seed) * math.rad(38) else headYaw
		joints.Neck = CFrame.Angles(math.rad(4 * attackStrike) + headPitch, radarYaw, 0)

		local armDrive = swing * math.rad(36) * moveAlpha
		local strikeArm = math.rad(78 * attackStrike)
		joints.LeftShoulder = CFrame.Angles(armDrive + strikeArm, 0, math.rad(-8))
		joints.RightShoulder = CFrame.Angles(-armDrive + strikeArm, 0, math.rad(8))
		joints.LeftElbow = CFrame.Angles(math.rad(24 + 20 * attackStrike), 0, 0)
		joints.RightElbow = CFrame.Angles(math.rad(24 + 20 * attackStrike), 0, 0)
		joints.LeftWrist = CFrame.Angles(math.rad(12 + 24 * attackStrike), 0, 0)
		joints.RightWrist = CFrame.Angles(math.rad(12 + 24 * attackStrike), 0, 0)

		local legSwing = swing * math.rad(40) * moveAlpha
		joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
		joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
		joints.LeftKnee = CFrame.Angles(-math.max(0, -swing) * math.rad(42) * moveAlpha, 0, 0)
		joints.RightKnee = CFrame.Angles(-math.max(0, swing) * math.rad(42) * moveAlpha, 0, 0)
		joints.LeftAnkle = CFrame.Angles(-swing * math.rad(18) * moveAlpha, 0, 0)
		joints.RightAnkle = CFrame.Angles(swing * math.rad(18) * moveAlpha, 0, 0)
	elseif npcType == "Mimic" then
		local state = entry.model:GetAttribute("MimicState")
		local disguised = state == "Disguise" or state == "Suspicious"
		local stunned = state == "Stunned"
		local defeated = state == "Defeated"

		local targetDefeat = if defeated then 1 else 0
		entry.defeatAlpha += (targetDefeat - entry.defeatAlpha) * AnimationCurves.dampAlpha(8, dt)

		local eyeLockActive = state == "Suspicious" or state == "Chase" or state == "Attack" or state == "Search"
		local headPitch, headYaw = updateHeadEyeLock(entry, eyeLockActive and not stunned and not defeated, dt)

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
			rootOffset = CFrame.new(shudder * 0.25, -0.18, 0) * CFrame.Angles(shudder * 0.4, shudder2 * 0.7, shudder * 0.6)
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

			local isChasing = state == "Chase" or state == "Attack"
			local chasePitch = math.rad((if isChasing then -14 else (if disguised then -2 else -7)) * moveAlpha * bodyScale)
			local strideRoll = sway * math.rad(9.5) * moveAlpha * bodyScale
			local strideYaw = swing * math.rad(7) * moveAlpha * bodyScale
			local lungePitch = math.rad(12 * attackCoil - 22 * attackStrike) * bodyScale
			local hopY = (bob * 0.14 + strideHop * 0.2) * moveAlpha

			rootOffset = CFrame.new(0, hopY, 0.2 * attackCoil - 0.55 * attackStrike)
				* CFrame.Angles(chasePitch + lungePitch + revealPitch * 0.4, strideYaw + slashTwist * 0.35 + twitchYaw * bodyScale, strideRoll + twitchRoll * bodyScale)
			joints.Waist = CFrame.Angles(
				math.rad(hunch + breath * 1.6 - 16 * attackStrike) + revealPitch,
				sway * math.rad(7) * moveAlpha + slashTwist,
				sway * math.rad(4) * moveAlpha
			)
			joints.Neck = CFrame.Angles(math.rad((if disguised then 2 else 12) + 8 * attackStrike) + headPitch, twitchYaw - slashTwist * 0.5 + headYaw, twitchRoll)

			local armSwing = swing * math.rad(58) * moveAlpha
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
			local baseCurl = if disguised then 6 else 22
			joints.LeftWrist = CFrame.Angles(math.rad(baseCurl + 36 * leftSlash * attackStrike), 0, 0)
			joints.RightWrist = CFrame.Angles(math.rad(baseCurl + 36 * rightSlash * attackStrike), 0, 0)

			local legSwing = swing * math.rad(58) * moveAlpha
			joints.LeftHip = CFrame.Angles(legSwing, 0, 0)
			joints.RightHip = CFrame.Angles(-legSwing, 0, 0)
			joints.LeftKnee = CFrame.Angles(-math.max(0, -swing) * math.rad(52) * moveAlpha, 0, 0)
			joints.RightKnee = CFrame.Angles(-math.max(0, swing) * math.rad(52) * moveAlpha, 0, 0)
			joints.LeftAnkle = CFrame.Angles(-swing * math.rad(22) * moveAlpha, 0, 0)
			joints.RightAnkle = CFrame.Angles(swing * math.rad(22) * moveAlpha, 0, 0)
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

	if isHostileType(npcType) and hpRatio < 0.5 and hpRatio > 0 and entry.defeatAlpha <= 0.01 then
		local limpAlpha = AnimationCurves.clamp01((0.5 - hpRatio) / 0.5)
		local limpDip = math.max(0, math.sin(entry.stridePhase)) * 0.18 * limpAlpha * moveAlpha
		rootOffset = rootOffset
			* CFrame.new(0, -limpDip, 0)
			* CFrame.Angles(math.rad(-5 * limpAlpha), 0, math.rad(8 * limpAlpha * math.sin(entry.stridePhase)))
		joints.Waist = (joints.Waist or CFrame.identity) * CFrame.Angles(math.rad(-10 * limpAlpha), 0, math.rad(6 * limpAlpha * math.sin(entry.stridePhase)))
		joints.LeftHip = (joints.LeftHip or CFrame.identity) * CFrame.Angles(math.rad(8 * limpAlpha), 0, 0)
		joints.LeftKnee = (joints.LeftKnee or CFrame.identity) * CFrame.Angles(math.rad(-14 * limpAlpha), 0, 0)
	end

	if math.abs(entry.knockbackZ) > 0.001 then
		rootOffset = rootOffset * CFrame.new(0, 0, entry.knockbackZ)
	end

	if flinch > 0.001 then
		local dir = entry.flinchDirX
		local heavyMult = if entry.flinchHeavy then 1.45 else 1.0
		joints.Waist = (joints.Waist or CFrame.identity) * CFrame.Angles(math.rad(18 * flinch * heavyMult), math.rad(14 * dir * flinch * heavyMult), math.rad(8 * dir * flinch * heavyMult))
		joints.Neck = (joints.Neck or CFrame.identity) * CFrame.Angles(math.rad(-14 * flinch * heavyMult), math.rad(-12 * dir * flinch * heavyMult), math.rad(-6 * dir * flinch))
		joints.LeftShoulder = (joints.LeftShoulder or CFrame.identity) * CFrame.Angles(math.rad(24 * flinch), 0, math.rad(-14 * flinch))
		joints.RightShoulder = (joints.RightShoulder or CFrame.identity) * CFrame.Angles(math.rad(24 * flinch), 0, math.rad(14 * flinch))
		if entry.flinchHeavy then
			rootOffset = rootOffset * CFrame.new(0, -0.22 * flinch, 0)
			joints.LeftHip = (joints.LeftHip or CFrame.identity) * CFrame.Angles(math.rad(22 * flinch), 0, 0)
			joints.RightHip = (joints.RightHip or CFrame.identity) * CFrame.Angles(math.rad(22 * flinch), 0, 0)
			joints.LeftKnee = (joints.LeftKnee or CFrame.identity) * CFrame.Angles(math.rad(-34 * flinch), 0, 0)
			joints.RightKnee = (joints.RightKnee or CFrame.identity) * CFrame.Angles(math.rad(-34 * flinch), 0, 0)
		end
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

	for _, binding in ipairs(rig.boneBindings) do
		if binding.bone.Parent then
			binding.bone.Transform = pose.joints[binding.role] or CFrame.identity
		end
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
		if entry.hitFlinchTimer < entry.flinchDuration then
			entry.hitFlinchTimer += clampedDt
		end
		if entry.revealTimer < REVEAL_DURATION then
			entry.revealTimer += clampedDt
		end
		if math.abs(entry.knockbackZ) > 0.001 then
			entry.knockbackZ += (0 - entry.knockbackZ) * AnimationCurves.dampAlpha(11, clampedDt)
		else
			entry.knockbackZ = 0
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

		if entry.visuals then
			for _, att in ipairs(entry.visuals.attachments) do
				if att.part.Parent and att.host.Parent then
					att.part.CFrame = att.host.CFrame * att.offset
				end
			end
			local stateAttr = if entry.npcType == "Mimic"
				then model:GetAttribute("MimicState")
				else model:GetAttribute("EnemyState")
			local stateStr = if typeof(stateAttr) == "string"
				then stateAttr
				elseif entry.npcType == "Mimic" then "Disguise"
				else "Patrol"
			local hpRatio = getHpRatio(entry)
			local reducedFlash = Players.LocalPlayer ~= nil and Players.LocalPlayer:GetAttribute("FNABKReducedFlash") == true
			entry.visuals.updateState({
				state = stateStr,
				windup = model:GetAttribute("EnemyWindup") == true,
				windupAlpha = entry.windupAlpha,
				attackActive = entry.attackTimer < ATTACK_DURATION,
				hpRatio = hpRatio,
				stunned = stateStr == "Stunned",
				defeated = stateStr == "Defeated" or hpRatio <= 0,
				disguised = entry.npcType == "Mimic" and (stateStr == "Disguise" or stateStr == "Suspicious"),
				reducedFlash = reducedFlash,
				now = now,
				dt = clampedDt,
			})
		end
	end
end)
