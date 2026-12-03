--!strict
-- Visual response to client-predicted / server-confirmed baton actions and replicated health changes.
-- Registers BatonCombat and HitFlinch layers on PoseComposer when custom Roblox AnimationTracks are disabled.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local config = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("GameConfig"))
local AnimationCurves = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("AnimationCurves"))
local PoseComposer = require(script.Parent:WaitForChild("PoseComposer"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local feedback = remotes:WaitForChild("AttackFeedback") :: RemoteEvent

type JointPoseMap = { [string]: CFrame }

type PlayerCombatState = {
	stanceAlpha: number,
	swingActive: boolean,
	swingElapsed: number,
	comboStep: number,
	swingSeq: number,
	strikeEmitted: boolean,
	lastSwingAt: number,
	lastSwingEndAt: number,
	hitstopUntil: number,
	prevComboStep: number,
	prevSwingProgress: number,
	crossfadeRemaining: number,
	flinchElapsed: number,
	flinchActive: boolean,
}

local PREDICTED_SWING_COOLDOWN = 0.40
local SWING_DURATION = 0.38
local COMBO_RESET_SECONDS = 1.8
local CROSSFADE_DURATION = 0.07
local FLINCH_DURATION = 0.24
local HITSTOP_HIT = 0.055
local HITSTOP_DEFEATED = 0.095

local tracks: { [string]: AnimationTrack } = {}
local localConnections: { RBXScriptConnection } = {}
local remoteConnections: { [Player]: { RBXScriptConnection } } = {}
local playerStates: { [Player]: PlayerCombatState } = {}

local attackIndex, hitIndex = 0, 0
local lastPredictedSwing = -math.huge

local function getOrCreateState(targetPlayer: Player): PlayerCombatState
	local state = playerStates[targetPlayer]
	if state then
		return state
	end
	state = {
		stanceAlpha = 0,
		swingActive = false,
		swingElapsed = 0,
		comboStep = 0,
		swingSeq = 0,
		strikeEmitted = false,
		lastSwingAt = -math.huge,
		lastSwingEndAt = -math.huge,
		hitstopUntil = 0,
		prevComboStep = 1,
		prevSwingProgress = 0,
		crossfadeRemaining = 0,
		flinchElapsed = 0,
		flinchActive = false,
	}
	playerStates[targetPlayer] = state
	return state
end

local function isHoldingBaton(targetPlayer: Player, character: Model): boolean
	if targetPlayer:GetAttribute("FNABKDowned") == true or targetPlayer:GetAttribute("FNABKEliminated") == true then
		return false
	end
	local baton = character:FindFirstChild("Baton")
	return baton ~= nil and baton:IsA("Tool")
end

local function equippedBaton(): boolean
	local character = player.Character
	if not character then
		return false
	end
	return isHoldingBaton(player, character)
end

local function triggerStateSwing(targetPlayer: Player, isLocal: boolean, forcedComboStep: number?)
	local state = getOrCreateState(targetPlayer)
	local now = os.clock()

	-- Capture outgoing swing pose for seamless combo cross-fading when chaining hits.
	if state.swingActive or (now - state.lastSwingEndAt) <= 0.08 then
		state.prevComboStep = math.max(1, state.comboStep)
		state.prevSwingProgress = math.clamp(state.swingElapsed / SWING_DURATION, 0, 1)
		state.crossfadeRemaining = CROSSFADE_DURATION
	else
		state.crossfadeRemaining = 0
	end

	if typeof(forcedComboStep) == "number" and forcedComboStep >= 1 and forcedComboStep <= 3 then
		state.comboStep = math.floor(forcedComboStep)
	elseif now - state.lastSwingAt > COMBO_RESET_SECONDS then
		state.comboStep = 1
	else
		state.comboStep = (state.comboStep % 3) + 1
	end
	state.lastSwingAt = now
	state.swingSeq += 1
	state.strikeEmitted = false
	state.swingActive = true
	state.swingElapsed = 0

	if isLocal then
		player:SetAttribute("FNABKSwingCombo", state.comboStep)
		player:SetAttribute("FNABKSwingSeq", state.swingSeq)
	end
end

local function startSwing()
	if not config.enablePrivateCustomAnimations then
		triggerStateSwing(player, true)
		return
	end
	attackIndex = attackIndex % 2 + 1
	local track = tracks["attack" .. attackIndex]
	if track then
		track:Play(0.1)
	end
end

-- Evaluate full-body kinetic chain for 3-hit martial Baton combo.
local function evalComboPose(step: number, progress: number, isR15: boolean): JointPoseMap
	local wind, strike, follow = AnimationCurves.evalBatonCombo(progress)

	if not isR15 then
		local poses: JointPoseMap = {}
		poses.HumanoidRootPart = CFrame.new(0, -0.06 * strike, 0.10 * wind - 0.30 * strike)
		if step == 1 then
			poses.RootJoint = CFrame.Angles(0, math.rad(-20 * wind + 28 * strike + 6 * follow), 0)
			poses["Right Shoulder"] = CFrame.Angles(
				math.rad(-28 * wind + 14 * strike),
				math.rad(-26 * wind + 46 * strike),
				math.rad(78 * strike - 22 * wind + 10 * follow)
			)
			poses["Left Shoulder"] = CFrame.Angles(math.rad(14 * wind - 18 * strike), 0, math.rad(-22 * strike))
		elseif step == 2 then
			poses.RootJoint = CFrame.Angles(0, math.rad(22 * wind - 30 * strike - 6 * follow), 0)
			poses["Right Shoulder"] = CFrame.Angles(
				math.rad(16 * wind - 10 * strike),
				math.rad(42 * wind - 56 * strike),
				math.rad(68 * strike + 10 * follow)
			)
			poses["Left Shoulder"] = CFrame.Angles(math.rad(-14 * wind + 18 * strike), 0, math.rad(18 * strike))
		else
			poses.RootJoint = CFrame.Angles(math.rad(14 * wind - 26 * strike - 8 * follow), 0, 0)
			poses["Right Shoulder"] = CFrame.Angles(
				math.rad(18 * wind - 12 * strike),
				0,
				math.rad(128 * wind - 38 * strike - 12 * follow)
			)
			poses["Left Shoulder"] = CFrame.Angles(math.rad(24 * wind - 24 * strike), 0, math.rad(-18 * strike))
		end
		return poses
	end

	local rootCF = CFrame.new(0, -0.08 * strike, 0.12 * wind - 0.36 * strike)
	local waistPitch, waistYaw, waistRoll = 0, 0, 0
	local rShoulderCF = CFrame.identity
	local rElbowCF = CFrame.identity
	local rWristCF = CFrame.identity
	local lShoulderCF = CFrame.identity
	local lElbowCF = CFrame.identity

	if step == 1 then
		-- Step 1: explosive right diagonal slash
		waistPitch = -5 * wind - 12 * strike - 3 * follow
		waistYaw = -24 * wind + 34 * strike + 8 * follow
		waistRoll = 7 * strike

		rShoulderCF = CFrame.Angles(
			math.rad(48 * wind - 36 * strike - 10 * follow),
			math.rad(-22 * wind + 44 * strike + 10 * follow),
			math.rad(28 * wind - 38 * strike)
		)
		rElbowCF = CFrame.Angles(math.rad(24 * wind - 20 * strike + 8 * follow), 0, 0)
		rWristCF = CFrame.Angles(math.rad(18 * wind - 38 * strike - 8 * follow), 0, math.rad(-12 * strike))

		lShoulderCF = CFrame.Angles(
			math.rad(12 * wind - 30 * strike - 6 * follow),
			math.rad(10 * wind - 18 * strike),
			math.rad(-10 * wind - 18 * strike)
		)
		lElbowCF = CFrame.Angles(math.rad(-10 * wind + 18 * strike), 0, 0)
	elseif step == 2 then
		-- Step 2: snappy left-to-right cross backhand
		waistPitch = -4 * wind - 10 * strike - 3 * follow
		waistYaw = 28 * wind - 36 * strike - 8 * follow
		waistRoll = -7 * strike

		rShoulderCF = CFrame.Angles(
			math.rad(22 * wind + 18 * strike),
			math.rad(46 * wind - 60 * strike - 10 * follow),
			math.rad(-22 * wind + 36 * strike + 8 * follow)
		)
		rElbowCF = CFrame.Angles(math.rad(26 * wind - 22 * strike + 10 * follow), 0, 0)
		rWristCF = CFrame.Angles(math.rad(16 * wind - 38 * strike - 8 * follow), math.rad(12 * strike), 0)

		lShoulderCF = CFrame.Angles(
			math.rad(-16 * wind + 24 * strike),
			math.rad(-16 * wind + 20 * strike),
			math.rad(10 * wind - 22 * strike)
		)
		lElbowCF = CFrame.Angles(math.rad(16 * wind - 14 * strike), 0, 0)
	else
		-- Step 3: heavy overhead rising-and-slamming finisher with follow-through
		waistPitch = 14 * wind - 28 * strike - 8 * follow
		waistYaw = 8 * wind - 14 * strike
		waistRoll = 5 * strike

		rShoulderCF = CFrame.Angles(
			math.rad(96 * wind - 62 * strike - 16 * follow),
			math.rad(-8 * strike),
			math.rad(12 * wind - 18 * strike)
		)
		rElbowCF = CFrame.Angles(math.rad(22 * wind - 24 * strike + 10 * follow), 0, 0)
		rWristCF = CFrame.Angles(math.rad(24 * wind - 38 * strike - 12 * follow), 0, 0)

		lShoulderCF = CFrame.Angles(
			math.rad(42 * wind - 44 * strike - 10 * follow),
			math.rad(-12 * wind + 16 * strike),
			math.rad(-12 * wind - 16 * strike)
		)
		lElbowCF = CFrame.Angles(math.rad(14 * wind - 18 * strike), 0, 0)
	end

	-- Neck counter-rotates ~75% of Waist pitch/yaw so gaze stays locked forward.
	local neckCF = CFrame.Angles(math.rad(-waistPitch * 0.75), math.rad(-waistYaw * 0.75), 0)
	local waistCF = CFrame.Angles(math.rad(waistPitch), math.rad(waistYaw), math.rad(waistRoll))

	return {
		Root = rootCF,
		Waist = waistCF,
		Neck = neckCF,
		RightShoulder = rShoulderCF,
		RightElbow = rElbowCF,
		RightWrist = rWristCF,
		LeftShoulder = lShoulderCF,
		LeftElbow = lElbowCF,
	}
end

local function lerpPoseMaps(fromPoses: JointPoseMap, toPoses: JointPoseMap, alpha: number): JointPoseMap
	local blended: JointPoseMap = {}
	for jointName, toCF in pairs(toPoses) do
		local fromCF = fromPoses[jointName] or CFrame.identity
		blended[jointName] = fromCF:Lerp(toCF, alpha)
	end
	for jointName, fromCF in pairs(fromPoses) do
		if not toPoses[jointName] then
			blended[jointName] = fromCF:Lerp(CFrame.identity, alpha)
		end
	end
	return blended
end

local function bindPlayerFlinch(targetPlayer: Player, character: Model)
	local list = remoteConnections[targetPlayer]
	if list then
		for _, conn in ipairs(list) do
			conn:Disconnect()
		end
		table.clear(list)
	else
		list = {}
		remoteConnections[targetPlayer] = list
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

	local state = getOrCreateState(targetPlayer)
	state.flinchActive = false
	state.flinchElapsed = 0

	local lastHealth = humanoid.Health
	table.insert(list, humanoid.HealthChanged:Connect(function(value: number)
		if
			value < lastHealth
			and value > 0
			and targetPlayer:GetAttribute("FNABKDowned") ~= true
			and targetPlayer:GetAttribute("FNABKEliminated") ~= true
		then
			state.flinchActive = true
			state.flinchElapsed = 0
		end
		lastHealth = value
	end))
end

local function setup(character: Model)
	for _, connection in ipairs(localConnections) do
		connection:Disconnect()
	end
	table.clear(localConnections)
	for _, track in pairs(tracks) do
		track:Stop()
		track:Destroy()
	end
	table.clear(tracks)

	local localState = getOrCreateState(player)
	localState.swingActive = false
	localState.swingElapsed = 0
	localState.strikeEmitted = false
	localState.stanceAlpha = 0
	localState.crossfadeRemaining = 0
	localState.flinchActive = false
	localState.flinchElapsed = 0

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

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
	table.insert(localConnections, humanoid.HealthChanged:Connect(function(value: number)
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
				localState.flinchActive = true
				localState.flinchElapsed = 0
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
	table.insert(localConnections, player:GetAttributeChangedSignal("FNABKEliminated"):Connect(updateElimination))
	updateElimination()
end

if not config.enablePrivateCustomAnimations then
	PoseComposer.registerLayer("BatonCombat", 40, function(ctx)
		local state = getOrCreateState(ctx.player)
		local holding = isHoldingBaton(ctx.player, ctx.character)
		local targetStance = if holding then 1 else 0
		state.stanceAlpha += (targetStance - state.stanceAlpha) * AnimationCurves.dampAlpha(14, ctx.dt)
		if math.abs(targetStance - state.stanceAlpha) < 0.005 then
			state.stanceAlpha = targetStance
		end

		if state.stanceAlpha <= 0.001 and not state.swingActive then
			return nil
		end

		local isR15 = ctx.rigType == Enum.HumanoidRigType.R15
		local joints: { [string]: PoseComposer.JointBlend } = {}
		local breath = math.sin(ctx.now * 2.4)

		-- 1. Athletic Baton Ready Guard Stance (override arms to eliminate stiff toolnone straight arm).
		if state.stanceAlpha > 0.001 then
			if isR15 then
				joints.RightShoulder = {
					offset = CFrame.Angles(math.rad(52 + 1.5 * breath), math.rad(18), math.rad(16)),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints.RightElbow = {
					offset = CFrame.Angles(math.rad(68 + 1.2 * breath), 0, 0),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints.RightWrist = {
					offset = CFrame.Angles(math.rad(-12), 0, math.rad(8)),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints.LeftShoulder = {
					offset = CFrame.Angles(math.rad(38 + 1.5 * breath), math.rad(-24), math.rad(-14)),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints.LeftElbow = {
					offset = CFrame.Angles(math.rad(78), 0, 0),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints.Waist = {
					offset = CFrame.Angles(math.rad(-7 + 0.8 * breath), math.rad(-16), 0),
					mode = "additive",
					weight = state.stanceAlpha,
				}
				joints.Neck = {
					offset = CFrame.Angles(math.rad(6 - 0.5 * breath), math.rad(16), 0),
					mode = "additive",
					weight = state.stanceAlpha,
				}
			else
				joints["Right Shoulder"] = {
					offset = CFrame.Angles(math.rad(14), math.rad(12), math.rad(44 + 2 * breath)),
					mode = "override",
					weight = state.stanceAlpha,
				}
				joints["Left Shoulder"] = {
					offset = CFrame.Angles(math.rad(12), math.rad(-16), math.rad(-26 - 1.5 * breath)),
					mode = "override",
					weight = state.stanceAlpha,
				}
			end
		end

		-- 2. 3-Hit Martial Baton Combo + Hitstop + Crossfade
		if state.swingActive then
			local inHitstop = ctx.now < state.hitstopUntil
			if not inHitstop then
				state.swingElapsed += math.min(ctx.dt, 0.06)
			end

			if state.swingElapsed >= SWING_DURATION then
				state.swingActive = false
				state.swingElapsed = 0
				state.lastSwingEndAt = ctx.now
				state.crossfadeRemaining = 0
			else
				local progress = state.swingElapsed / SWING_DURATION
				if not state.strikeEmitted and progress >= 0.18 then
					state.strikeEmitted = true
					ctx.player:SetAttribute("FNABKClientSwingCombo", state.comboStep)
					ctx.player:SetAttribute("FNABKClientSwingStrikeSeq", state.swingSeq)
					if ctx.player == player then
						player:SetAttribute("FNABKSwingStrikeSeq", state.swingSeq)
					end
				end
				local comboPoses = evalComboPose(state.comboStep, progress, isR15)

				if state.crossfadeRemaining > 0 then
					state.crossfadeRemaining = math.max(0, state.crossfadeRemaining - ctx.dt)
					local fadeAlpha = 1 - (state.crossfadeRemaining / CROSSFADE_DURATION)
					local prevPoses = evalComboPose(state.prevComboStep, state.prevSwingProgress, isR15)
					comboPoses = lerpPoseMaps(prevPoses, comboPoses, fadeAlpha)
				end

				-- Micro impact shudder on confirmed hitstop (skipped when ReducedFlash is enabled).
				if inHitstop and isR15 and ctx.player:GetAttribute("FNABKReducedFlash") ~= true then
					local shudder = math.sin(ctx.now * 140) * math.rad(2)
					if comboPoses.RightWrist then
						comboPoses.RightWrist = comboPoses.RightWrist * CFrame.Angles(shudder, 0, shudder * 0.7)
					end
					if comboPoses.RightElbow then
						comboPoses.RightElbow = comboPoses.RightElbow * CFrame.Angles(shudder * 0.8, 0, 0)
					end
				end

				for jointName, offset in pairs(comboPoses) do
					local existing = joints[jointName]
					if existing and existing.mode == "override" then
						-- Apply combo motion on top of the override guard pose.
						existing.offset = existing.offset * offset
					elseif existing then
						existing.offset = existing.offset * offset
						existing.weight = math.max(existing.weight or 1, 1)
					else
						joints[jointName] = { offset = offset, mode = "additive", weight = 1 }
					end
				end
			end
		end

		return {
			joints = joints,
			upperBodyMask = math.max(state.stanceAlpha * 0.75, if state.swingActive then 1.0 else 0),
		}
	end)

	PoseComposer.registerLayer("HitFlinch", 50, function(ctx)
		local state = playerStates[ctx.player]
		if not state or not state.flinchActive then
			return nil
		end

		state.flinchElapsed += math.min(ctx.dt, 0.06)
		if state.flinchElapsed >= FLINCH_DURATION then
			state.flinchActive = false
			state.flinchElapsed = 0
			return nil
		end

		local alpha = AnimationCurves.evalHitFlinch(state.flinchElapsed / FLINCH_DURATION)
		if alpha <= 0.001 then
			return nil
		end

		if ctx.rigType == Enum.HumanoidRigType.R15 then
			return {
				joints = {
					Waist = {
						offset = CFrame.Angles(math.rad(20 * alpha), math.rad(-12 * alpha), math.rad(-6 * alpha)),
						mode = "additive",
						weight = 1,
					},
					Neck = {
						offset = CFrame.Angles(math.rad(-16 * alpha), math.rad(8 * alpha), 0),
						mode = "additive",
						weight = 1,
					},
					RightShoulder = {
						offset = CFrame.Angles(math.rad(18 * alpha), math.rad(14 * alpha), math.rad(14 * alpha)),
						mode = "additive",
						weight = 1,
					},
					RightElbow = {
						offset = CFrame.Angles(math.rad(22 * alpha), 0, 0),
						mode = "additive",
						weight = 1,
					},
					LeftShoulder = {
						offset = CFrame.Angles(math.rad(22 * alpha), math.rad(-14 * alpha), math.rad(-16 * alpha)),
						mode = "additive",
						weight = 1,
					},
					LeftElbow = {
						offset = CFrame.Angles(math.rad(26 * alpha), 0, 0),
						mode = "additive",
						weight = 1,
					},
				},
			}
		end

		return {
			joints = {
				RootJoint = {
					offset = CFrame.Angles(math.rad(18 * alpha), math.rad(-10 * alpha), 0),
					mode = "additive",
					weight = 1,
				},
				Neck = {
					offset = CFrame.Angles(math.rad(-14 * alpha), math.rad(8 * alpha), 0),
					mode = "additive",
					weight = 1,
				},
				["Right Shoulder"] = {
					offset = CFrame.Angles(math.rad(14 * alpha), 0, math.rad(16 * alpha)),
					mode = "additive",
					weight = 1,
				},
				["Left Shoulder"] = {
					offset = CFrame.Angles(math.rad(14 * alpha), 0, math.rad(-16 * alpha)),
					mode = "additive",
					weight = 1,
				},
			},
		}
	end)

	local function watchRemotePlayer(otherPlayer: Player)
		if otherPlayer == player then
			return
		end
		getOrCreateState(otherPlayer)
		otherPlayer.CharacterAdded:Connect(function(char)
			bindPlayerFlinch(otherPlayer, char)
		end)
		if otherPlayer.Character then
			bindPlayerFlinch(otherPlayer, otherPlayer.Character)
		end
	end

	for _, other in ipairs(Players:GetPlayers()) do
		watchRemotePlayer(other)
	end
	Players.PlayerAdded:Connect(watchRemotePlayer)
	Players.PlayerRemoving:Connect(function(removed: Player)
		local list = remoteConnections[removed]
		if list then
			for _, conn in ipairs(list) do
				conn:Disconnect()
			end
			remoteConnections[removed] = nil
		end
		playerStates[removed] = nil
	end)

	local function bindBatonSwing(remote: Instance)
		if not remote:IsA("RemoteEvent") then
			return
		end
		remote.OnClientEvent:Connect(function(attacker: unknown, comboStep: unknown)
			if typeof(attacker) ~= "Instance" or not attacker:IsA("Player") or attacker == player then
				return
			end
			local forcedStep = if typeof(comboStep) == "number" then comboStep else nil
			triggerStateSwing(attacker, false, forcedStep)
		end)
	end

	local function bindCombatVfx(remote: Instance)
		if not remote:IsA("RemoteEvent") then
			return
		end
		remote.OnClientEvent:Connect(function(attacker: unknown, _hitPos: unknown, isDefeated: unknown, _target: unknown, comboStep: unknown)
			if typeof(attacker) ~= "Instance" or not attacker:IsA("Player") or attacker == player then
				return
			end
			local state = getOrCreateState(attacker)
			local now = os.clock()
			if now - state.lastSwingAt > 0.25 then
				local forcedStep = if typeof(comboStep) == "number" then comboStep else nil
				triggerStateSwing(attacker, false, forcedStep)
			end
			state.hitstopUntil = now + (if isDefeated == true then HITSTOP_DEFEATED else HITSTOP_HIT)
		end)
	end

	local existingCombatVfx = remotes:FindFirstChild("CombatVFX")
	if existingCombatVfx then
		bindCombatVfx(existingCombatVfx)
	end
	local existingBatonSwing = remotes:FindFirstChild("BatonSwing")
	if existingBatonSwing then
		bindBatonSwing(existingBatonSwing)
	end
	if not existingCombatVfx or not existingBatonSwing then
		remotes.ChildAdded:Connect(function(child)
			if child.Name == "CombatVFX" then
				bindCombatVfx(child)
			elseif child.Name == "BatonSwing" then
				bindBatonSwing(child)
			end
		end)
	end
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
		if not config.enablePrivateCustomAnimations then
			local localState = playerStates[player]
			if localState and localState.swingActive then
				localState.hitstopUntil = os.clock() + (if code == "Defeated" then HITSTOP_DEFEATED else HITSTOP_HIT)
			end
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
