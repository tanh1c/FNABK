--!strict
-- Local presentation of the server's replicated crouch state for all players.
-- Supports both modern R15 AnimationConstraint rigs and legacy Motor6D R15/R6 rigs.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

type PoseJoint = Motor6D | AnimationConstraint
type CachedJoint = {
	joint: PoseJoint,
	offset: CFrame,
}
type CharacterCache = {
	character: Model,
	humanoid: Humanoid?,
	animator: Animator?,
	rigType: Enum.HumanoidRigType?,
	joints: { CachedJoint },
	jointsLoaded: boolean,
	runningSound: Sound?,
	baseVolume: number?,
	crouchAlpha: number,
	cameraAdjusted: boolean,
}

local CROUCH_ANIM_IDS: { [string]: boolean } = {
	["rbxassetid://100285511964294"] = true,
	["rbxassetid://134199951542913"] = true,
}

local localPlayer = Players.LocalPlayer
local caches: { [Model]: CharacterCache } = {}

local R15_OFFSETS: { [string]: CFrame } = {
	Root = CFrame.new(0, -1.05, 0),
	Waist = CFrame.Angles(math.rad(-32), 0, 0),
	Neck = CFrame.Angles(math.rad(24), 0, 0),
	LeftHip = CFrame.Angles(math.rad(68), 0, 0),
	RightHip = CFrame.Angles(math.rad(68), 0, 0),
	LeftKnee = CFrame.Angles(math.rad(-102), 0, 0),
	RightKnee = CFrame.Angles(math.rad(-102), 0, 0),
	LeftAnkle = CFrame.Angles(math.rad(34), 0, 0),
	RightAnkle = CFrame.Angles(math.rad(34), 0, 0),
	LeftShoulder = CFrame.Angles(math.rad(14), 0, 0),
	RightShoulder = CFrame.Angles(math.rad(14), 0, 0),
}

local R6_OFFSETS: { [string]: CFrame } = {
	RootJoint = CFrame.new(0, -0.95, 0) * CFrame.Angles(math.rad(22), 0, 0),
	["Left Hip"] = CFrame.Angles(0, 0, math.rad(-55)),
	["Right Hip"] = CFrame.Angles(0, 0, math.rad(55)),
}

local function collectJoints(character: Model, humanoid: Humanoid): { CachedJoint }
	local tableMap = if humanoid.RigType == Enum.HumanoidRigType.R15 then R15_OFFSETS else R6_OFFSETS
	local joints: { CachedJoint } = {}
	for _, descendant in ipairs(character:GetDescendants()) do
		local offset = tableMap[descendant.Name]
		if offset and (descendant:IsA("Motor6D") or descendant:IsA("AnimationConstraint")) then
			table.insert(joints, {
				joint = descendant,
				offset = offset,
			})
		end
	end
	return joints
end

local function refreshCache(cache: CharacterCache)
	local character = cache.character
	if not cache.humanoid or not cache.humanoid.Parent then
		cache.humanoid = character:FindFirstChildOfClass("Humanoid")
		cache.animator = nil
		cache.jointsLoaded = false
	end
	local humanoid = cache.humanoid
	if humanoid then
		cache.rigType = humanoid.RigType
		if not cache.animator or not cache.animator.Parent then
			cache.animator = humanoid:FindFirstChildOfClass("Animator")
		end
		if not cache.jointsLoaded then
			local torso = character:FindFirstChild(
				if humanoid.RigType == Enum.HumanoidRigType.R15 then "LowerTorso" else "Torso"
			)
			if torso then
				cache.joints = collectJoints(character, humanoid)
				cache.jointsLoaded = #cache.joints > 0
			end
		end
	end
	if not cache.runningSound or not cache.runningSound.Parent then
		local root = character:FindFirstChild("HumanoidRootPart")
		local sound = root and root:FindFirstChild("Running")
		if sound and sound:IsA("Sound") then
			cache.runningSound = sound
			cache.baseVolume = sound.Volume
		else
			cache.runningSound = nil
			cache.baseVolume = nil
		end
	end
end

local function getCache(character: Model): CharacterCache
	local existing = caches[character]
	if existing then
		return existing
	end
	local entry: CharacterCache = {
		character = character,
		humanoid = nil,
		animator = nil,
		rigType = nil,
		joints = {},
		jointsLoaded = false,
		runningSound = nil,
		baseVolume = nil,
		crouchAlpha = 0,
		cameraAdjusted = false,
	}
	caches[character] = entry
	refreshCache(entry)
	return entry
end

local function clearCache(character: Model)
	local entry = caches[character]
	if not entry then
		return
	end
	if entry.cameraAdjusted and entry.humanoid and entry.humanoid.Parent then
		entry.humanoid.CameraOffset = Vector3.zero
	end
	caches[character] = nil
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		getCache(character)
	end)
	player.CharacterRemoving:Connect(clearCache)
	if player.Character then
		getCache(player.Character)
	end
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	if player.Character then
		clearCache(player.Character)
	end
end)

local function crouchAnimationPlaying(animator: Animator?): boolean
	if not animator or not animator.Parent then
		return false
	end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local animation = track.Animation
		if animation and CROUCH_ANIM_IDS[animation.AnimationId] then
			return true
		end
	end
	return false
end

-- Apply after Animator evaluation and before the physics joint transform batch.
RunService.PreSimulation:Connect(function(dt: number)
	local step = math.min(dt, 0.1)
	local blendRate = 1 - math.exp(-step * 18)

	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if not character then
			continue
		end
		local cache = getCache(character)
		if not cache.humanoid or not cache.humanoid.Parent or not cache.jointsLoaded or not cache.runningSound or not cache.runningSound.Parent then
			refreshCache(cache)
		end

		local crouching = player:GetAttribute("FNABKCrouching") == true
		local customAnimActive = crouchAnimationPlaying(cache.animator)
		local targetAlpha = if crouching and not customAnimActive then 1 else 0
		cache.crouchAlpha += (targetAlpha - cache.crouchAlpha) * blendRate
		if math.abs(targetAlpha - cache.crouchAlpha) < 0.005 then
			cache.crouchAlpha = targetAlpha
		end

		local alpha = cache.crouchAlpha
		if alpha > 0.001 then
			for _, item in ipairs(cache.joints) do
				if item.joint.Parent then
					local scaled = CFrame.identity:Lerp(item.offset, alpha)
					-- Multiply onto Animator output so idle/walk animations blend naturally with stealth crouch.
					item.joint.Transform = item.joint.Transform * scaled
				end
			end
		end

		if player == localPlayer and cache.humanoid and cache.humanoid.Parent then
			if alpha > 0.001 then
				cache.humanoid.CameraOffset = Vector3.new(0, -1.05 * alpha, 0)
				cache.cameraAdjusted = true
			elseif cache.cameraAdjusted then
				cache.humanoid.CameraOffset = Vector3.zero
				cache.cameraAdjusted = false
			end
		end

		local sound = cache.runningSound
		if sound and sound.Parent and cache.baseVolume ~= nil then
			sound.Volume = cache.baseVolume * (if crouching then 0.25 else 1)
		end
	end

	for character in pairs(caches) do
		if not character.Parent then
			caches[character] = nil
		end
	end
end)
