--!strict
-- Local presentation of the server's replicated crouch state for all players.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

type PoseJoint = Motor6D | AnimationConstraint
type CachedJoint = {
	joint: PoseJoint,
	pose: CFrame,
}
type CharacterCache = {
	character: Model,
	humanoid: Humanoid?,
	animator: Animator?,
	joints: { CachedJoint },
	jointsLoaded: boolean,
	runningSound: Sound?,
	baseVolume: number?,
	poseApplied: boolean,
}

local CROUCH_ANIM_IDS: { [string]: boolean } = {
	["rbxassetid://100285511964294"] = true,
	["rbxassetid://134199951542913"] = true,
}

local caches: { [Model]: CharacterCache } = {}

local function collectJoints(character: Model, humanoid: Humanoid): { CachedJoint }
	local rigNames = if humanoid.RigType == Enum.HumanoidRigType.R15
		then { "Waist", "LeftHip", "RightHip" }
		else { "Left Hip", "Right Hip" }
	local wanted: { [string]: boolean } = {}
	for _, name in ipairs(rigNames) do
		wanted[name] = true
	end
	local joints: { CachedJoint } = {}
	for _, descendant in ipairs(character:GetDescendants()) do
		if wanted[descendant.Name] and (descendant:IsA("Motor6D") or descendant:IsA("AnimationConstraint")) then
			local angle = math.rad(if descendant.Name == "Waist" then 20 else -35)
			table.insert(joints, {
				joint = descendant,
				pose = CFrame.Angles(angle, 0, 0),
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
		joints = {},
		jointsLoaded = false,
		runningSound = nil,
		baseVolume = nil,
		poseApplied = false,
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
	if entry.poseApplied then
		for _, item in ipairs(entry.joints) do
			if item.joint.Parent then
				item.joint.Transform = CFrame.identity
			end
		end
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
RunService.PreSimulation:Connect(function()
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
		if crouching and not crouchAnimationPlaying(cache.animator) then
			for _, item in ipairs(cache.joints) do
				if item.joint.Parent then
					-- Override the animation pose only while crouched; the normal Animator
					-- resumes after the state changes. R6 and R15 use different joint names.
					item.joint.Transform = item.pose
				end
			end
			cache.poseApplied = true
		elseif cache.poseApplied then
			for _, item in ipairs(cache.joints) do
				if item.joint.Parent then
					item.joint.Transform = CFrame.identity
				end
			end
			cache.poseApplied = false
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
