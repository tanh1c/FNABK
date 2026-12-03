--!strict
-- Single RunService.PreSimulation pose compositor for all player characters.
-- Evaluates prioritized animation layers, applies upper-body masking and lower-layer
-- suppression, blends joint transforms, and drives local Humanoid.CameraOffset.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimationCurves = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("AnimationCurves"))

export type PoseJoint = Motor6D | AnimationConstraint

export type JointBlend = {
	offset: CFrame,
	mode: ("additive" | "override")?,
	weight: number?,
}

export type LayerOutput = {
	joints: { [string]: JointBlend }?,
	upperBodyMask: number?,
	suppressLowerLayers: number?,
	cameraOffsetY: number?,
	cameraOffsetPriority: number?,
}

export type CharacterContext = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	animator: Animator?,
	rootPart: BasePart?,
	rigType: Enum.HumanoidRigType,
	isLocal: boolean,
	horizontalSpeed: number,
	localVelocity: Vector3,
	yawRate: number,
	grounded: boolean,
	hasActiveAnimTracks: boolean,
	dt: number,
	now: number,
}

export type LayerCallback = (ctx: CharacterContext) -> LayerOutput?

type RegisteredLayer = {
	name: string,
	priority: number,
	callback: LayerCallback,
}

type EvaluatedLayer = {
	layer: RegisteredLayer,
	output: LayerOutput,
}

type CharacterState = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	animator: Animator?,
	rootPart: BasePart?,
	rigType: Enum.HumanoidRigType,
	joints: { [string]: PoseJoint },
	jointCount: number,
	expectedJointCount: number,
	prevYaw: number?,
	yawRate: number,
	descendantConn: RBXScriptConnection,
	lastRescanAt: number,
}

local R15_JOINTS: { [string]: boolean } = {
	Root = true,
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	LeftElbow = true,
	LeftWrist = true,
	RightShoulder = true,
	RightElbow = true,
	RightWrist = true,
	LeftHip = true,
	LeftKnee = true,
	LeftAnkle = true,
	RightHip = true,
	RightKnee = true,
	RightAnkle = true,
}

local R6_JOINTS: { [string]: boolean } = {
	RootJoint = true,
	Neck = true,
	["Left Shoulder"] = true,
	["Right Shoulder"] = true,
	["Left Hip"] = true,
	["Right Hip"] = true,
}

local ARM_JOINTS: { [string]: boolean } = {
	LeftShoulder = true,
	RightShoulder = true,
	LeftElbow = true,
	RightElbow = true,
	LeftWrist = true,
	RightWrist = true,
	["Left Shoulder"] = true,
	["Right Shoulder"] = true,
}

local R15_EXPECTED_COUNT = 15
local R6_EXPECTED_COUNT = 6

local PoseComposer = {}

local layers: { RegisteredLayer } = {}
local trackedCharacters: { [Model]: CharacterState } = {}
local playerConnections: { [Player]: { RBXScriptConnection } } = {}

local function getCanonicalSet(rigType: Enum.HumanoidRigType): ({ [string]: boolean }, number)
	if rigType == Enum.HumanoidRigType.R6 then
		return R6_JOINTS, R6_EXPECTED_COUNT
	end
	return R15_JOINTS, R15_EXPECTED_COUNT
end

local function tryCacheJoint(state: CharacterState, instance: Instance, canonicalSet: { [string]: boolean })
	if not (instance:IsA("Motor6D") or instance:IsA("AnimationConstraint")) then
		return
	end
	if not canonicalSet[instance.Name] then
		return
	end
	if state.joints[instance.Name] == nil then
		state.jointCount += 1
	end
	state.joints[instance.Name] = instance :: PoseJoint
end

local function scanJoints(state: CharacterState)
	local canonicalSet, _ = getCanonicalSet(state.rigType)
	for _, descendant in ipairs(state.character:GetDescendants()) do
		tryCacheJoint(state, descendant, canonicalSet)
	end
end

local function untrackCharacter(character: Model)
	local state = trackedCharacters[character]
	if state == nil then
		return
	end
	trackedCharacters[character] = nil
	state.descendantConn:Disconnect()
	if state.player == Players.LocalPlayer and state.humanoid.Parent ~= nil then
		state.humanoid.CameraOffset = Vector3.zero
	end
end

local function trackCharacter(player: Player, character: Model)
	if trackedCharacters[character] ~= nil then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		local found = character:WaitForChild("Humanoid", 10)
		if found == nil or not found:IsA("Humanoid") then
			return
		end
		humanoid = found
	end
	if character.Parent == nil or player.Character ~= character then
		return
	end

	local rigType = humanoid.RigType
	local canonicalSet, expectedCount = getCanonicalSet(rigType)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	local rootPart = humanoid.RootPart or (character:FindFirstChild("HumanoidRootPart") :: BasePart?)

	local state: CharacterState = {
		player = player,
		character = character,
		humanoid = humanoid,
		animator = animator,
		rootPart = rootPart,
		rigType = rigType,
		joints = {},
		jointCount = 0,
		expectedJointCount = expectedCount,
		prevYaw = nil,
		yawRate = 0,
		descendantConn = nil :: any,
		lastRescanAt = os.clock(),
	}

	state.descendantConn = character.DescendantAdded:Connect(function(descendant: Instance)
		if descendant:IsA("Animator") and state.animator == nil then
			state.animator = descendant
			return
		end
		if descendant:IsA("BasePart") and descendant.Name == "HumanoidRootPart" and state.rootPart == nil then
			state.rootPart = descendant
		end
		tryCacheJoint(state, descendant, canonicalSet)
	end)

	scanJoints(state)
	trackedCharacters[character] = state
end

local function watchPlayer(player: Player)
	if playerConnections[player] ~= nil then
		return
	end

	local addedConn = player.CharacterAdded:Connect(function(character: Model)
		task.spawn(trackCharacter, player, character)
	end)
	local removingConn = player.CharacterRemoving:Connect(function(character: Model)
		untrackCharacter(character)
	end)

	playerConnections[player] = { addedConn, removingConn }

	if player.Character ~= nil then
		task.spawn(trackCharacter, player, player.Character)
	end
end

local function unwatchPlayer(player: Player)
	local conns = playerConnections[player]
	if conns ~= nil then
		playerConnections[player] = nil
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
	end
	for character, state in pairs(trackedCharacters) do
		if state.player == player then
			untrackCharacter(character)
		end
	end
end

function PoseComposer.registerLayer(name: string, priority: number, callback: LayerCallback)
	for i = #layers, 1, -1 do
		if layers[i].name == name then
			table.remove(layers, i)
		end
	end

	local newLayer: RegisteredLayer = {
		name = name,
		priority = priority,
		callback = callback,
	}

	local inserted = false
	for i, existing in ipairs(layers) do
		if priority < existing.priority then
			table.insert(layers, i, newLayer)
			inserted = true
			break
		end
	end
	if not inserted then
		table.insert(layers, newLayer)
	end
end

function PoseComposer.unregisterLayer(name: string)
	for i = #layers, 1, -1 do
		if layers[i].name == name then
			table.remove(layers, i)
		end
	end
end

function PoseComposer.getJoints(character: Model): { [string]: PoseJoint }?
	local state = trackedCharacters[character]
	if state == nil then
		return nil
	end
	if state.jointCount < state.expectedJointCount then
		scanJoints(state)
	end
	return state.joints
end

local function computeCharacterContext(state: CharacterState, dt: number, now: number): CharacterContext
	local humanoid = state.humanoid
	local rootPart = state.rootPart or humanoid.RootPart
	if rootPart == nil then
		local foundRoot = state.character:FindFirstChild("HumanoidRootPart")
		if foundRoot ~= nil and foundRoot:IsA("BasePart") then
			rootPart = foundRoot
			state.rootPart = foundRoot
		end
	else
		state.rootPart = rootPart
	end

	if state.animator == nil or state.animator.Parent == nil then
		state.animator = humanoid:FindFirstChildOfClass("Animator")
	end

	local hasActiveAnimTracks = state.animator ~= nil and #state.animator:GetPlayingAnimationTracks() > 0

	local localVelocity = Vector3.zero
	local horizontalSpeed = 0

	if rootPart ~= nil then
		local velocity = rootPart.AssemblyLinearVelocity
		localVelocity = rootPart.CFrame:VectorToObjectSpace(velocity)
		horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

		local _, yaw, _ = rootPart.CFrame:ToOrientation()
		if state.prevYaw ~= nil then
			local delta = yaw - state.prevYaw
			if delta > math.pi then
				delta -= 2 * math.pi
			elseif delta < -math.pi then
				delta += 2 * math.pi
			end
			local rawRate = if dt > 1e-4 then math.clamp(delta / dt, -6, 6) else 0
			state.yawRate += (rawRate - state.yawRate) * AnimationCurves.dampAlpha(14, dt)
		end
		state.prevYaw = yaw
	else
		state.prevYaw = nil
		state.yawRate = 0
	end

	return {
		player = state.player,
		character = state.character,
		humanoid = humanoid,
		animator = state.animator,
		rootPart = rootPart,
		rigType = state.rigType,
		isLocal = state.player == Players.LocalPlayer,
		horizontalSpeed = horizontalSpeed,
		localVelocity = localVelocity,
		yawRate = state.yawRate,
		grounded = humanoid.FloorMaterial ~= Enum.Material.Air,
		hasActiveAnimTracks = hasActiveAnimTracks,
		dt = dt,
		now = now,
	}
end

local function stepCharacter(state: CharacterState, dt: number, now: number)
	if state.character.Parent == nil or state.humanoid.Parent == nil then
		untrackCharacter(state.character)
		return
	end
	if state.humanoid.Health <= 0 then
		return
	end

	local prunedAny = false
	for name, joint in pairs(state.joints) do
		if joint.Parent == nil then
			state.joints[name] = nil
			state.jointCount = math.max(0, state.jointCount - 1)
			prunedAny = true
		end
	end

	if prunedAny or (state.jointCount < state.expectedJointCount and now - state.lastRescanAt >= 0.25) then
		state.lastRescanAt = now
		scanJoints(state)
	end

	local ctx = computeCharacterContext(state, dt, now)

	-- 1. Evaluate all registered layers in ascending priority order.
	local evaluated: { EvaluatedLayer } = {}
	for _, layer in ipairs(layers) do
		local output = layer.callback(ctx)
		if output ~= nil then
			table.insert(evaluated, { layer = layer, output = output })
		end
	end

	-- 2. Find max suppressLowerLayers and its emitting priority.
	local maxSuppress = 0
	local suppressPriority = -math.huge
	for _, entry in ipairs(evaluated) do
		local s = entry.output.suppressLowerLayers
		if s ~= nil and s > 0.001 then
			local clamped = AnimationCurves.clamp01(s)
			if clamped > maxSuppress or (clamped == maxSuppress and entry.layer.priority > suppressPriority) then
				maxSuppress = clamped
				suppressPriority = entry.layer.priority
			end
		end
	end

	-- 3. Find max upperBodyMask emitted by layers with priority >= 30.
	local maxUpperMask = 0
	for _, entry in ipairs(evaluated) do
		if entry.layer.priority >= 30 then
			local m = entry.output.upperBodyMask
			if m ~= nil and m > 0 then
				local clamped = AnimationCurves.clamp01(m)
				if clamped > maxUpperMask then
					maxUpperMask = clamped
				end
			end
		end
	end

	-- 4. Apply joint blends in priority order.
	for _, entry in ipairs(evaluated) do
		local layerPriority = entry.layer.priority
		local layerWeightScale = 1
		if maxSuppress > 0.001 and layerPriority < suppressPriority then
			layerWeightScale *= (1 - maxSuppress)
		end

		local jointsOut = entry.output.joints
		if layerWeightScale > 0.0001 and jointsOut ~= nil then
			local applyUpperMask = maxUpperMask > 0.001 and layerPriority < 30
			for jointName, blend in pairs(jointsOut) do
				local joint = state.joints[jointName]
				if joint ~= nil then
					local w = if blend.weight ~= nil then AnimationCurves.clamp01(blend.weight) else 1
					w *= layerWeightScale
					if applyUpperMask then
						if ARM_JOINTS[jointName] then
							w *= (1 - maxUpperMask)
						elseif jointName == "Waist" then
							w *= (1 - maxUpperMask * 0.45)
						end
					end

					if w > 0.0001 then
						if blend.mode == "override" then
							joint.Transform = joint.Transform:Lerp(blend.offset, w)
						else
							joint.Transform = joint.Transform * (if w >= 0.999 then blend.offset else CFrame.identity:Lerp(blend.offset, w))
						end
					end
				end
			end
		end
	end

	-- 5. Apply local Humanoid.CameraOffset from highest cameraOffsetPriority layer.
	if ctx.isLocal then
		local bestCamPriority = -math.huge
		local targetCamY = 0
		for _, entry in ipairs(evaluated) do
			local camY = entry.output.cameraOffsetY
			if camY ~= nil then
				local camPri = if entry.output.cameraOffsetPriority ~= nil
					then entry.output.cameraOffsetPriority
					else entry.layer.priority
				if camPri >= bestCamPriority then
					bestCamPriority = camPri
					targetCamY = camY
				end
			end
		end
		local targetOffset = Vector3.new(0, targetCamY, 0)
		state.humanoid.CameraOffset = state.humanoid.CameraOffset:Lerp(targetOffset, AnimationCurves.dampAlpha(14, dt))
	end
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(unwatchPlayer)

RunService.PreSimulation:Connect(function(dt: number)
	local now = os.clock()
	for _, state in pairs(trackedCharacters) do
		stepCharacter(state, dt, now)
	end
end)

return PoseComposer
