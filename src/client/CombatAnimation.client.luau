--!strict
-- Visual response to client-predicted / server-confirmed baton actions and replicated health changes.
-- Supports both modern R15 AnimationConstraint rigs and legacy Motor6D R15/R6 rigs.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local config = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("GameConfig"))
local player = Players.LocalPlayer
local feedback = ReplicatedStorage:WaitForChild("FNABKRemotes"):WaitForChild("AttackFeedback") :: RemoteEvent

type PoseJoint = Motor6D | AnimationConstraint
type RigJoints = {
	rigType: Enum.HumanoidRigType,
	waist: PoseJoint?,
	neck: PoseJoint?,
	rightShoulder: PoseJoint?,
	rightElbow: PoseJoint?,
	leftShoulder: PoseJoint?,
}

local tracks: { [string]: AnimationTrack } = {}
local connections: { RBXScriptConnection } = {}
local rigJoints: RigJoints? = nil
local attackIndex, hitIndex = 0, 0

local lastPredictedSwing = -math.huge
local PREDICTED_SWING_COOLDOWN = 0.42
local SWING_DURATION = 0.36
local COMBO_RESET_SECONDS = 1.8

local stanceAlpha = 0
local swingActive = false
local swingElapsed = 0
local comboStep = 0
local swingSeq = 0
local lastSwingAt = -math.huge
local hitstopUntil = 0
local flinchUntil = 0
local FLINCH_DURATION = 0.20

local function equippedBaton(): boolean
	local character = player.Character
	local baton = character and character:FindFirstChild("Baton")
	return baton ~= nil and baton:IsA("Tool")
end

local function findJoint(character: Model, names: { string }): PoseJoint?
	local wanted: { [string]: boolean } = {}
	for _, n in ipairs(names) do
		wanted[n] = true
	end
	for _, desc in ipairs(character:GetDescendants()) do
		if wanted[desc.Name] and (desc:IsA("Motor6D") or desc:IsA("AnimationConstraint")) then
			return desc
		end
	end
	return nil
end

local function cacheRigJoints(character: Model, humanoid: Humanoid): RigJoints
	local rigType = humanoid.RigType
	return {
		rigType = rigType,
		waist = findJoint(character, if rigType == Enum.HumanoidRigType.R15 then { "Waist" } else { "RootJoint" }),
		neck = findJoint(character, { "Neck" }),
		rightShoulder = findJoint(character, { "RightShoulder", "Right Shoulder" }),
		rightElbow = findJoint(character, { "RightElbow" }),
		leftShoulder = findJoint(character, { "LeftShoulder", "Left Shoulder" }),
	}
end

local function applyPose(joint: PoseJoint?, offset: CFrame)
	if joint and joint.Parent then
		joint.Transform = joint.Transform * offset
	end
end

local function startSwing()
	if not config.enablePrivateCustomAnimations then
		local now = os.clock()
		if now - lastSwingAt > COMBO_RESET_SECONDS then
			comboStep = 1
		else
			comboStep = (comboStep % 3) + 1
		end
		lastSwingAt = now
		swingSeq += 1
		swingActive = true
		swingElapsed = 0
		player:SetAttribute("FNABKSwingCombo", comboStep)
		player:SetAttribute("FNABKSwingSeq", swingSeq)
		return
	end
	attackIndex = attackIndex % 2 + 1
	local track = tracks["attack" .. attackIndex]
	if track then
		track:Play(0.1)
	end
end

-- Compute normalized windup -> explosive strike -> recovery curve for 3-hit martial combo.
local function evalComboPose(step: number, progress: number, isR15: boolean): (CFrame, CFrame, CFrame)
	-- Strike curve: 0..0.22 windup (-0.35 -> 0), 0.22..0.48 strike (0 -> 1), 0.48..1.0 recover (1 -> 0)
	local p = math.clamp(progress, 0, 1)
	local wind = 0
	local strike = 0
	if p < 0.22 then
		wind = math.sin((p / 0.22) * math.pi * 0.5)
	elseif p < 0.48 then
		local t = (p - 0.22) / 0.26
		wind = 1 - t
		strike = math.sin(t * math.pi * 0.5)
	else
		local t = (p - 0.48) / 0.52
		strike = 1 - (t * t)
	end

	if not isR15 then
		if step == 1 then
			return CFrame.Angles(0, math.rad(-18 * wind + 26 * strike), 0),
				CFrame.Angles(math.rad(-25 * wind), math.rad(-25 * wind + 45 * strike), math.rad(75 * strike - 20 * wind)),
				CFrame.identity
		elseif step == 2 then
			return CFrame.Angles(0, math.rad(20 * wind - 28 * strike), 0),
				CFrame.Angles(math.rad(15 * wind), math.rad(40 * wind - 55 * strike), math.rad(65 * strike)),
				CFrame.identity
		else
			return CFrame.Angles(math.rad(12 * wind - 24 * strike), 0, 0),
				CFrame.Angles(0, 0, math.rad(125 * wind - 35 * strike)),
				CFrame.identity
		end
	end

	if step == 1 then
		-- Right diagonal slash
		local waistCF = CFrame.Angles(math.rad(-6 * wind - 12 * strike), math.rad(-24 * wind + 34 * strike), math.rad(8 * strike))
		local shoulderCF = CFrame.Angles(math.rad(55 * wind - 40 * strike), math.rad(-20 * wind + 45 * strike), math.rad(30 * wind - 40 * strike))
		local elbowCF = CFrame.Angles(math.rad(35 * wind - 15 * strike), 0, 0)
		return waistCF, shoulderCF, elbowCF
	elseif step == 2 then
		-- Left-to-right backhand cross sweep
		local waistCF = CFrame.Angles(math.rad(-4 * wind - 10 * strike), math.rad(28 * wind - 36 * strike), math.rad(-8 * strike))
		local shoulderCF = CFrame.Angles(math.rad(25 * wind + 20 * strike), math.rad(48 * wind - 62 * strike), math.rad(-24 * wind + 36 * strike))
		local elbowCF = CFrame.Angles(math.rad(42 * wind - 22 * strike), 0, 0)
		return waistCF, shoulderCF, elbowCF
	else
		-- Overhead heavy slam
		local waistCF = CFrame.Angles(math.rad(14 * wind - 28 * strike), 0, 0)
		local shoulderCF = CFrame.Angles(math.rad(110 * wind - 52 * strike), math.rad(-8 * strike), math.rad(10 * wind - 16 * strike))
		local elbowCF = CFrame.Angles(math.rad(24 * wind - 20 * strike), 0, 0)
		return waistCF, shoulderCF, elbowCF
	end
end

RunService.PreSimulation:Connect(function(dt: number)
	if config.enablePrivateCustomAnimations then
		return
	end
	local character = player.Character
	if not character then
		rigJoints = nil
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	if not rigJoints or not rigJoints.rightShoulder or not rigJoints.rightShoulder.Parent then
		rigJoints = cacheRigJoints(character, humanoid)
	end
	local joints = rigJoints
	if not joints then
		return
	end

	local now = os.clock()
	local holdingBaton = equippedBaton()
		and player:GetAttribute("FNABKDowned") ~= true
		and player:GetAttribute("FNABKEliminated") ~= true

	local targetStance = if holdingBaton then 1 else 0
	stanceAlpha += (targetStance - stanceAlpha) * (1 - math.exp(-math.min(dt, 0.1) * 14))
	if math.abs(targetStance - stanceAlpha) < 0.005 then
		stanceAlpha = targetStance
	end

	local isR15 = joints.rigType == Enum.HumanoidRigType.R15

	-- 1. Combat ready guard stance while holding Baton
	if stanceAlpha > 0.001 then
		if isR15 then
			applyPose(joints.waist, CFrame.identity:Lerp(CFrame.Angles(math.rad(-8), math.rad(-18), 0), stanceAlpha))
			applyPose(joints.rightShoulder, CFrame.identity:Lerp(CFrame.Angles(math.rad(48), math.rad(16), math.rad(14)), stanceAlpha))
			applyPose(joints.rightElbow, CFrame.identity:Lerp(CFrame.Angles(math.rad(58), 0, 0), stanceAlpha))
			applyPose(joints.leftShoulder, CFrame.identity:Lerp(CFrame.Angles(math.rad(28), math.rad(-18), math.rad(-14)), stanceAlpha))
		else
			applyPose(joints.rightShoulder, CFrame.identity:Lerp(CFrame.Angles(0, 0, math.rad(35)), stanceAlpha))
		end
	end

	-- 2. UBG-style 3-hit Baton combo with micro hitstop freeze on impact
	if swingActive then
		if now >= hitstopUntil then
			swingElapsed += math.min(dt, 0.06)
		end
		if swingElapsed >= SWING_DURATION then
			swingActive = false
			swingElapsed = 0
		else
			local waistCF, shoulderCF, elbowCF = evalComboPose(comboStep, swingElapsed / SWING_DURATION, isR15)
			applyPose(joints.waist, waistCF)
			applyPose(joints.rightShoulder, shoulderCF)
			if isR15 then
				applyPose(joints.rightElbow, elbowCF)
			end
		end
	end

	-- 3. Player hit recoil flinch
	if now < flinchUntil then
		local flinchAlpha = math.sin(math.clamp((flinchUntil - now) / FLINCH_DURATION, 0, 1) * math.pi)
		applyPose(joints.waist, CFrame.Angles(math.rad(22 * flinchAlpha), math.rad(-10 * flinchAlpha), 0))
		applyPose(joints.neck, CFrame.Angles(math.rad(-16 * flinchAlpha), 0, 0))
	end
end)

local function setup(character: Model)
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, track in pairs(tracks) do
		track:Stop()
		track:Destroy()
	end
	table.clear(tracks)
	rigJoints = nil
	swingActive = false
	stanceAlpha = 0

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	rigJoints = cacheRigJoints(character, humanoid)

	local animator = humanoid:WaitForChild("Animator", 10)
	if not animator or not animator:IsA("Animator") or player.Character ~= character then
		return
	end
	if config.enablePrivateCustomAnimations then
		local ids: { [string]: string } = if humanoid.RigType == Enum.HumanoidRigType.R6
			then {
				attack1 = "128366585935025",
				attack2 = "76772591818471",
				hit1 = "98905496439577",
				hit2 = "95766708417439",
			}
			else {
				attack1 = "79233365540309",
				attack2 = "91071199232918",
				hit1 = "103237702294782",
				hit2 = "123815350770080",
			}
		if humanoid.RigType == Enum.HumanoidRigType.R15 then
			ids.death = "114004512189159"
		end
		for name, id in pairs(ids) do
			local animation = Instance.new("Animation")
			animation.AnimationId = "rbxassetid://" .. id
			local track = animator:LoadAnimation(animation)
			track.Priority = Enum.AnimationPriority.Action2
			track.Looped = false
			tracks[name] = track
		end
	end

	local health = humanoid.Health
	table.insert(connections, humanoid.HealthChanged:Connect(function(value: number)
		if
			value < health
			and value > 0
			and player:GetAttribute("FNABKDowned") ~= true
			and player:GetAttribute("FNABKEliminated") ~= true
		then
			if config.enablePrivateCustomAnimations then
				hitIndex = hitIndex % 2 + 1
				local hitTrack = tracks["hit" .. hitIndex]
				if hitTrack then
					hitTrack:Play(0.1)
				end
			else
				flinchUntil = os.clock() + FLINCH_DURATION
			end
		end
		health = value
	end))

	local function updateElimination()
		local track = tracks.death
		if not track then
			return
		end
		if player:GetAttribute("FNABKEliminated") ~= true then
			track:Stop(0.1)
			track:AdjustSpeed(1)
			return
		end
		track.Priority = Enum.AnimationPriority.Action3
		track:Play(0.1)
		task.spawn(function()
			local deadline = os.clock() + 5
			while player.Character == character and track.IsPlaying and track.Length == 0 and os.clock() < deadline do
				task.wait(0.05)
			end
			if player.Character ~= character or not track.IsPlaying or track.Length == 0 then
				return
			end
			task.wait(math.max(0, track.Length - track.TimePosition - 0.05))
			if
				player.Character == character
				and player:GetAttribute("FNABKEliminated") == true
				and track.IsPlaying
			then
				track:AdjustSpeed(0)
			end
		end)
	end
	table.insert(connections, player:GetAttributeChangedSignal("FNABKEliminated"):Connect(updateElimination))
	updateElimination()
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if
		not equippedBaton()
		or player:GetAttribute("FNABKDowned") == true
		or player:GetAttribute("FNABKEliminated") == true
	then
		return
	end
	local now = os.clock()
	if now - lastPredictedSwing < PREDICTED_SWING_COOLDOWN then
		return
	end
	lastPredictedSwing = now
	startSwing()
end)

feedback.OnClientEvent:Connect(function(code: string)
	if code == "Hit" or code == "Defeated" then
		if not config.enablePrivateCustomAnimations and swingActive then
			hitstopUntil = os.clock() + (if code == "Defeated" then 0.09 else 0.05)
		end
	end
	if
		code ~= "Hit"
		and code ~= "FriendlyHit"
		and code ~= "Defeated"
		and code ~= "WrongfulHit"
		and code ~= "Miss"
		and code ~= "OutOfRange"
		and code ~= "Blocked"
	then
		return
	end
	-- Avoid double-playing after a client-predicted swing or playing melee swing on firearm hits.
	if not equippedBaton() or os.clock() - lastPredictedSwing < 0.45 then
		return
	end
	startSwing()
end)

player.CharacterAdded:Connect(setup)
if player.Character then
	task.spawn(setup, player.Character)
end
