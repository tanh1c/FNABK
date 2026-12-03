--!strict
-- Local presentation of locomotion polish and replicated stealth crouch for all players.
-- Layers onto PoseComposer so animations blend cleanly without fighting Animator or weapon stances.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local config = require(sharedFolder:WaitForChild("GameConfig"))
local AnimationCurves = require(sharedFolder:WaitForChild("AnimationCurves"))
local PoseComposer = require(script.Parent:WaitForChild("PoseComposer"))

type JointBlend = PoseComposer.JointBlend
type CharacterContext = PoseComposer.CharacterContext
type LayerOutput = PoseComposer.LayerOutput

type MotionState = {
	character: Model,
	humanoid: Humanoid?,
	stateConn: RBXScriptConnection?,
	wasAirborne: boolean,
	wasGrounded: boolean,
	landTimer: number,
	sprintAlpha: number,
	sprintPhase: number,
	walkAlpha: number,
	walkPhase: number,
	fallbackAlpha: number,
	leanRoll: number,
	crouchAlpha: number,
	crouchPhase: number,
	crouchMoveAlpha: number,
	runningSound: Sound?,
	baseVolume: number?,
}

local CROUCH_ANIM_IDS: { [string]: boolean } = {
	["rbxassetid://100285511964294"] = true,
	["rbxassetid://134199951542913"] = true,
}

local LAND_DURATION = 0.24

local states: { [Model]: MotionState } = {}

local function clearState(character: Model)
	local state = states[character]
	if not state then
		return
	end
	if state.stateConn then
		state.stateConn:Disconnect()
		state.stateConn = nil
	end
	states[character] = nil
end

local function bindHumanoidState(state: MotionState, humanoid: Humanoid)
	if state.humanoid == humanoid and state.stateConn then
		return
	end
	if state.stateConn then
		state.stateConn:Disconnect()
		state.stateConn = nil
	end
	state.humanoid = humanoid
	state.wasAirborne = humanoid:GetState() == Enum.HumanoidStateType.Freefall
	state.stateConn = humanoid.StateChanged:Connect(function(_oldState: Enum.HumanoidStateType, newState: Enum.HumanoidStateType)
		if newState == Enum.HumanoidStateType.Freefall then
			state.wasAirborne = true
		elseif newState == Enum.HumanoidStateType.Landed then
			if state.wasAirborne then
				state.landTimer = LAND_DURATION
			end
			state.wasAirborne = false
		elseif newState ~= Enum.HumanoidStateType.Jumping then
			state.wasAirborne = false
		end
	end)
end

local function getState(character: Model, humanoid: Humanoid): MotionState
	local existing = states[character]
	if existing then
		if existing.humanoid ~= humanoid then
			bindHumanoidState(existing, humanoid)
		end
		return existing
	end
	local created: MotionState = {
		character = character,
		humanoid = nil,
		stateConn = nil,
		wasAirborne = false,
		wasGrounded = humanoid.FloorMaterial ~= Enum.Material.Air,
		landTimer = 0,
		sprintAlpha = 0,
		sprintPhase = 0,
		walkAlpha = 0,
		walkPhase = 0,
		fallbackAlpha = 0,
		leanRoll = 0,
		crouchAlpha = 0,
		crouchPhase = 0,
		crouchMoveAlpha = 0,
		runningSound = nil,
		baseVolume = nil,
	}
	states[character] = created
	bindHumanoidState(created, humanoid)
	return created
end

local function watchPlayer(player: Player)
	player.CharacterRemoving:Connect(clearState)
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	if player.Character then
		clearState(player.Character)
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

local function refreshRunningSound(state: MotionState, character: Model)
	if state.runningSound and state.runningSound.Parent then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local sound = if root then root:FindFirstChild("Running") else nil
	if sound and sound:IsA("Sound") then
		state.runningSound = sound
		state.baseVolume = sound.Volume
	else
		state.runningSound = nil
		state.baseVolume = nil
	end
end

local function evalLandingWeight(remaining: number): number
	if remaining <= 0 then
		return 0
	end
	local p = 1 - math.clamp(remaining / LAND_DURATION, 0, 1)
	if p < 0.28 then
		return AnimationCurves.easeOutQuart(p / 0.28)
	end
	local rebound = (p - 0.28) / 0.72
	return 1 - AnimationCurves.easeInOutSine(rebound)
end

PoseComposer.registerLayer("LocomotionPolish", 10, function(ctx: CharacterContext): LayerOutput?
	if config.enablePrivateCustomAnimations then
		return nil
	end
	if ctx.player:GetAttribute("FNABKCrouching") == true then
		return nil
	end

	local state = getState(ctx.character, ctx.humanoid)
	local dt = math.min(ctx.dt, 0.1)

	if not state.wasGrounded and ctx.grounded then
		state.landTimer = LAND_DURATION
	end
	state.wasGrounded = ctx.grounded

	if state.landTimer > 0 then
		state.landTimer = math.max(0, state.landTimer - dt)
	end
	local landWeight = evalLandingWeight(state.landTimer)

	local isMovingGrounded = ctx.horizontalSpeed > 0.8 and ctx.grounded
	local isSprinting = ctx.humanoid.WalkSpeed > config.walkSpeed + 1
		and ctx.horizontalSpeed > 11
		and ctx.grounded
	local targetSprint = if isSprinting then 1 else 0
	state.sprintAlpha += (targetSprint - state.sprintAlpha) * AnimationCurves.dampAlpha(10, dt)
	if state.sprintAlpha < 0.005 and targetSprint == 0 then
		state.sprintAlpha = 0
	end
	if state.sprintAlpha > 0.01 then
		state.sprintPhase += math.max(ctx.horizontalSpeed, 8) * 0.85 * dt
	end

	local targetWalk = if isMovingGrounded and not isSprinting then 1 else 0
	state.walkAlpha += (targetWalk - state.walkAlpha) * AnimationCurves.dampAlpha(12, dt)
	if state.walkAlpha < 0.005 and targetWalk == 0 then
		state.walkAlpha = 0
	end

	local targetFallback = if isMovingGrounded and not ctx.hasActiveAnimTracks then 1 else 0
	state.fallbackAlpha += (targetFallback - state.fallbackAlpha) * AnimationCurves.dampAlpha(14, dt)
	if state.fallbackAlpha < 0.005 and targetFallback == 0 then
		state.fallbackAlpha = 0
	end

	if state.walkAlpha > 0.01 or state.fallbackAlpha > 0.01 then
		state.walkPhase += math.max(ctx.horizontalSpeed, 4) * 0.95 * dt
	end
	local walkSwing, walkBob, walkSway = AnimationCurves.evalStrideWave(state.walkPhase)

	local turnRoll = math.clamp(ctx.yawRate * 1.4 - ctx.localVelocity.X * 0.24, -6, 6)
	state.leanRoll += (turnRoll - state.leanRoll) * AnimationCurves.dampAlpha(12, dt)

	local idleAlpha = if ctx.horizontalSpeed < 0.8 and ctx.grounded then 1 else 0

	if
		idleAlpha == 0
		and state.sprintAlpha == 0
		and state.walkAlpha == 0
		and state.fallbackAlpha == 0
		and math.abs(state.leanRoll) < 0.15
		and landWeight <= 0.001
	then
		return nil
	end

	if ctx.rigType == Enum.HumanoidRigType.R6 then
		if
			landWeight <= 0.001
			and math.abs(state.leanRoll) < 0.2
			and state.sprintAlpha <= 0.01
			and state.walkAlpha <= 0.01
			and state.fallbackAlpha <= 0.01
		then
			return nil
		end
		local r6Joints: { [string]: JointBlend } = {
			RootJoint = {
				offset = CFrame.new(0, -0.32 * landWeight + walkBob * 0.12 * state.walkAlpha, 0)
					* CFrame.Angles(
						math.rad(-10 * state.sprintAlpha - 8 * landWeight - 2.5 * state.walkAlpha),
						math.rad(walkSway * 2.5 * state.walkAlpha),
						math.rad(state.leanRoll * 0.8 + walkSwing * 1.5 * state.walkAlpha)
					),
			},
		}
		if state.fallbackAlpha > 0.01 then
			local strideScale = math.clamp(ctx.horizontalSpeed / 14, 0.6, 1.35)
			local fbSwing = walkSwing * state.fallbackAlpha * strideScale
			r6Joints["Left Hip"] = {
				offset = CFrame.Angles(0, 0, math.rad(34 * fbSwing)),
			}
			r6Joints["Right Hip"] = {
				offset = CFrame.Angles(0, 0, math.rad(34 * fbSwing)),
			}
			r6Joints["Left Shoulder"] = {
				offset = CFrame.Angles(0, 0, math.rad(-26 * fbSwing)),
			}
			r6Joints["Right Shoulder"] = {
				offset = CFrame.Angles(0, 0, math.rad(-26 * fbSwing)),
			}
		end
		return { joints = r6Joints }
	end

	local joints: { [string]: JointBlend } = {}

	local breath = if idleAlpha > 0 then math.sin(ctx.now * 1.8) else 0
	local sprintSwing = if state.sprintAlpha > 0.01 then math.sin(state.sprintPhase) * state.sprintAlpha else 0
	local sprintTwist = if state.sprintAlpha > 0.01 then math.cos(state.sprintPhase) * 4.5 * state.sprintAlpha else 0

	local walkWeight = state.walkAlpha
	local walkTwist = walkSway * 5.0 * walkWeight
	local walkRoll = walkSwing * 2.2 * walkWeight
	local walkPitch = (-3.5 + walkBob * 2.0) * walkWeight

	local waistPitch = 1.6 * breath * idleAlpha - 13 * state.sprintAlpha - 10 * landWeight + walkPitch
	local waistRoll = state.leanRoll + walkRoll
	local waistYaw = sprintTwist + walkTwist
	local neckPitch = -0.8 * breath * idleAlpha + 11 * state.sprintAlpha + 6 * landWeight - walkPitch * 0.5
	local neckRoll = -(state.leanRoll + walkRoll) * (4 / 6)
	local neckYaw = -(sprintTwist * 0.6 + walkTwist * 0.55)

	joints.Waist = {
		offset = CFrame.Angles(math.rad(waistPitch), math.rad(waistYaw), math.rad(waistRoll)),
	}
	joints.Neck = {
		offset = CFrame.Angles(math.rad(neckPitch), math.rad(neckYaw), math.rad(neckRoll)),
	}

	local fb = state.fallbackAlpha
	local strideScale = math.clamp(ctx.horizontalSpeed / 14, 0.6, 1.35)
	local fbSwing = walkSwing * fb * strideScale

	local shoulderIdle = 1.2 * breath * idleAlpha
	local walkArmAccent = 8 * walkSwing * walkWeight
	local leftArmDrive = 14 * sprintSwing + walkArmAccent - 26 * fbSwing
	local rightArmDrive = -14 * sprintSwing - walkArmAccent + 26 * fbSwing
	if idleAlpha > 0 or state.sprintAlpha > 0.01 or walkWeight > 0.01 or fb > 0.01 then
		joints.LeftShoulder = {
			offset = CFrame.Angles(
				math.rad(shoulderIdle + leftArmDrive),
				0,
				math.rad(-1.2 * breath * idleAlpha)
			),
		}
		joints.RightShoulder = {
			offset = CFrame.Angles(
				math.rad(shoulderIdle + rightArmDrive),
				0,
				math.rad(1.2 * breath * idleAlpha)
			),
		}
	end
	if state.sprintAlpha > 0.01 or fb > 0.01 then
		local elbowDrive = 12 * state.sprintAlpha + 16 * fb
		local leftFbElbow = math.max(0, -walkSwing) * 14 * fb
		local rightFbElbow = math.max(0, walkSwing) * 14 * fb
		joints.LeftElbow = {
			offset = CFrame.Angles(math.rad(elbowDrive + math.max(0, sprintSwing) * 8 + leftFbElbow), 0, 0),
		}
		joints.RightElbow = {
			offset = CFrame.Angles(math.rad(elbowDrive + math.max(0, -sprintSwing) * 8 + rightFbElbow), 0, 0),
		}
	end

	local rootY = -0.35 * landWeight + walkBob * 0.14 * walkWeight
	if math.abs(rootY) > 0.001 then
		joints.Root = {
			offset = CFrame.new(0, rootY, 0),
		}
	end

	if landWeight > 0.001 or fb > 0.01 then
		local leftHipPitch = 22 * landWeight + 34 * fbSwing
		local rightHipPitch = 22 * landWeight - 34 * fbSwing
		local leftKneePitch = -36 * landWeight - math.max(0, -walkSwing) * 42 * fb * strideScale - 8 * fb
		local rightKneePitch = -36 * landWeight - math.max(0, walkSwing) * 42 * fb * strideScale - 8 * fb
		local leftAnklePitch = 14 * landWeight - (34 * fbSwing) * 0.25
		local rightAnklePitch = 14 * landWeight + (34 * fbSwing) * 0.25

		joints.LeftHip = {
			offset = CFrame.Angles(math.rad(leftHipPitch), 0, 0),
		}
		joints.RightHip = {
			offset = CFrame.Angles(math.rad(rightHipPitch), 0, 0),
		}
		joints.LeftKnee = {
			offset = CFrame.Angles(math.rad(leftKneePitch), 0, 0),
		}
		joints.RightKnee = {
			offset = CFrame.Angles(math.rad(rightKneePitch), 0, 0),
		}
		joints.LeftAnkle = {
			offset = CFrame.Angles(math.rad(leftAnklePitch), 0, 0),
		}
		joints.RightAnkle = {
			offset = CFrame.Angles(math.rad(rightAnklePitch), 0, 0),
		}
	end

	return { joints = joints }
end)

PoseComposer.registerLayer("StealthCrouch", 20, function(ctx: CharacterContext): LayerOutput?
	local state = getState(ctx.character, ctx.humanoid)
	local dt = math.min(ctx.dt, 0.1)

	local crouching = ctx.player:GetAttribute("FNABKCrouching") == true
	refreshRunningSound(state, ctx.character)
	if state.runningSound and state.runningSound.Parent and state.baseVolume ~= nil then
		state.runningSound.Volume = state.baseVolume * (if crouching then 0.25 else 1)
	end

	local customAnimActive = crouchAnimationPlaying(ctx.animator)
	local targetAlpha = if crouching and not customAnimActive then 1 else 0
	state.crouchAlpha += (targetAlpha - state.crouchAlpha) * AnimationCurves.dampAlpha(16, dt)
	if math.abs(targetAlpha - state.crouchAlpha) < 0.005 then
		state.crouchAlpha = targetAlpha
	end

	local alpha = state.crouchAlpha
	if alpha <= 0.001 then
		return nil
	end

	local moving = crouching and ctx.horizontalSpeed > 0.6 and ctx.grounded
	local targetMove = if moving then 1 else 0
	state.crouchMoveAlpha += (targetMove - state.crouchMoveAlpha) * AnimationCurves.dampAlpha(12, dt)
	if state.crouchMoveAlpha > 0.01 then
		state.crouchPhase += ctx.horizontalSpeed * 1.15 * dt
	end

	local moveWeight = state.crouchMoveAlpha
	local swing, bob, sway = AnimationCurves.evalStrideWave(state.crouchPhase)
	local bobOffset = bob * 0.18 * moveWeight -- ±0.09 studs

	if ctx.rigType == Enum.HumanoidRigType.R6 then
		return {
			joints = {
				RootJoint = {
					offset = CFrame.new(0, -0.95 + bobOffset * 0.8, 0) * CFrame.Angles(math.rad(22), 0, 0),
					weight = alpha,
				},
				["Left Hip"] = {
					offset = CFrame.Angles(0, 0, math.rad(-55)),
					weight = alpha,
				},
				["Right Hip"] = {
					offset = CFrame.Angles(0, 0, math.rad(55)),
					weight = alpha,
				},
			},
			cameraOffsetY = -1.05 * alpha,
			cameraOffsetPriority = 20,
		}
	end

	local stillBreath = (1 - moveWeight) * math.sin(ctx.now * 1.8) * 1.2
	local waistRoll = sway * 4 * moveWeight
	local waistTwist = -swing * 6 * moveWeight
	local legFlex = swing * 8 * moveWeight

	local joints: { [string]: JointBlend } = {
		Root = {
			offset = CFrame.new(0, -1.05 + bobOffset, 0),
			weight = alpha,
		},
		Waist = {
			offset = CFrame.Angles(math.rad(-30 + stillBreath), math.rad(waistTwist), math.rad(waistRoll)),
			weight = alpha,
		},
		Neck = {
			offset = CFrame.Angles(math.rad(22 - stillBreath * 0.5), math.rad(-waistTwist * 0.4), math.rad(-waistRoll * 0.6)),
			weight = alpha,
		},
		LeftHip = {
			offset = CFrame.Angles(math.rad(68 + legFlex), 0, 0),
			weight = alpha,
		},
		RightHip = {
			offset = CFrame.Angles(math.rad(68 - legFlex), 0, 0),
			weight = alpha,
		},
		LeftKnee = {
			offset = CFrame.Angles(math.rad(-102 - legFlex), 0, 0),
			weight = alpha,
		},
		RightKnee = {
			offset = CFrame.Angles(math.rad(-102 + legFlex), 0, 0),
			weight = alpha,
		},
		LeftAnkle = {
			offset = CFrame.Angles(math.rad(34 + legFlex * 0.5), 0, 0),
			weight = alpha,
		},
		RightAnkle = {
			offset = CFrame.Angles(math.rad(34 - legFlex * 0.5), 0, 0),
			weight = alpha,
		},
		LeftShoulder = {
			offset = CFrame.Angles(math.rad(14), 0, 0),
			weight = alpha,
		},
		RightShoulder = {
			offset = CFrame.Angles(math.rad(14), 0, 0),
			weight = alpha,
		},
	}

	return {
		joints = joints,
		cameraOffsetY = -1.05 * alpha,
		cameraOffsetPriority = 20,
	}
end)
