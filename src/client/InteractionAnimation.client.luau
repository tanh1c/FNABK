--!strict
-- Procedural interaction, weapon stance, crate handling, gadget, healing, and life-state poses
-- layered onto PoseComposer for all players (local and replicated).
local Players = game:GetService("Players")
local PromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local config = require(sharedFolder:WaitForChild("GameConfig"))
if config.enablePrivateCustomAnimations then
	return
end

local AnimationCurves = require(sharedFolder:WaitForChild("AnimationCurves"))
local PoseComposer = require(script.Parent:WaitForChild("PoseComposer"))

type JointBlend = PoseComposer.JointBlend
type CharacterContext = PoseComposer.CharacterContext
type LayerOutput = PoseComposer.LayerOutput

type PlayerAnimState = {
	aimAlpha: number,
	recoilElapsed: number,
	recoilDuration: number,
	reloadElapsed: number,
	wasReloading: boolean,
	carryAlpha: number,
	pushAlpha: number,
	cratePhase: number,
	downedAlpha: number,
	elimAlpha: number,
	uvTimer: number,
	scannerActive: boolean,
	scannerElapsed: number,
	healTimer: number,
	healDuration: number,
	healElapsed: number,
	wasBandaging: boolean,
	promptHoldActive: boolean,
	promptHoldElapsed: number,
	promptKneel: boolean,
	promptTapTimer: number,
	lastPromptTapSeq: number,
}

local UV_DURATION = 0.48
local SCANNER_MAX_DURATION = 3.5
local MEDKIT_DURATION = 0.85
local BANDAGE_DURATION = 3.0
local PROMPT_TAP_DURATION = 0.36
local DEFAULT_RELOAD_DURATION = 1.4

local localPlayer = Players.LocalPlayer
local playerStates: { [Player]: PlayerAnimState } = {}

local function getPlayerState(player: Player): PlayerAnimState
	local existing = playerStates[player]
	if existing then
		return existing
	end
	local tapSeqAttr = player:GetAttribute("FNABKPromptTapSeq")
	local created: PlayerAnimState = {
		aimAlpha = 0,
		recoilElapsed = 1,
		recoilDuration = 0.18,
		reloadElapsed = 0,
		wasReloading = false,
		carryAlpha = 0,
		pushAlpha = 0,
		cratePhase = 0,
		downedAlpha = 0,
		elimAlpha = 0,
		uvTimer = 0,
		scannerActive = false,
		scannerElapsed = 0,
		healTimer = 0,
		healDuration = MEDKIT_DURATION,
		healElapsed = 0,
		wasBandaging = false,
		promptHoldActive = false,
		promptHoldElapsed = 0,
		promptKneel = false,
		promptTapTimer = 0,
		lastPromptTapSeq = if typeof(tapSeqAttr) == "number" then tapSeqAttr else 0,
	}
	playerStates[player] = created
	return created
end

local function resetTransientState(player: Player)
	local state = playerStates[player]
	if state then
		state.aimAlpha = 0
		state.recoilElapsed = state.recoilDuration
		state.reloadElapsed = 0
		state.wasReloading = false
		state.carryAlpha = 0
		state.pushAlpha = 0
		state.cratePhase = 0
		state.downedAlpha = 0
		state.elimAlpha = 0
		state.uvTimer = 0
		state.scannerActive = false
		state.scannerElapsed = 0
		state.healTimer = 0
		state.healElapsed = 0
		state.wasBandaging = false
		state.promptHoldActive = false
		state.promptHoldElapsed = 0
		state.promptKneel = false
		state.promptTapTimer = 0
	end
end

local function watchPlayer(player: Player)
	player.CharacterRemoving:Connect(function()
		resetTransientState(player)
	end)
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	playerStates[player] = nil
end)

local function bindRemote(remote: Instance)
	if not remote:IsA("RemoteEvent") then
		return
	end
	if remote.Name == "FirearmVFX" then
		remote.OnClientEvent:Connect(function(shooter: unknown, _origin: unknown, _ends: unknown, kind: unknown)
			if typeof(shooter) == "Instance" and shooter:IsA("Player") then
				local state = getPlayerState(shooter)
				state.recoilDuration = if kind == "Shotgun" then 0.28 else 0.18
				state.recoilElapsed = 0
			end
		end)
	elseif remote.Name == "PlayerActionVFX" then
		remote.OnClientEvent:Connect(function(actor: unknown, actionKind: unknown)
			if typeof(actor) ~= "Instance" or not actor:IsA("Player") or actor == localPlayer then
				return
			end
			local state = getPlayerState(actor)
			if actionKind == "UV" then
				state.uvTimer = UV_DURATION
			elseif actionKind == "Medkit" then
				state.healDuration = MEDKIT_DURATION
				state.healTimer = MEDKIT_DURATION
				state.healElapsed = 0
			elseif actionKind == "Scanner" then
				state.scannerActive = true
				state.scannerElapsed = 0
			end
		end)
	elseif remote.Name == "UVFeedback" then
		remote.OnClientEvent:Connect(function(code: unknown)
			if code == "UVStunned" or code == "UVMiss" or code == "UVOutOfRange" then
				getPlayerState(localPlayer).uvTimer = UV_DURATION
			end
		end)
	elseif remote.Name == "ScannerFeedback" then
		remote.OnClientEvent:Connect(function(code: unknown)
			local state = getPlayerState(localPlayer)
			if code == "ScanStarted" then
				state.scannerActive = true
				state.scannerElapsed = 0
			elseif
				code == "ScanClear"
				or code == "ScanAnomaly"
				or code == "ScanInterrupted"
				or code == "ScanOutOfRange"
				or code == "ScanBlocked"
			then
				state.scannerActive = false
			end
		end)
	elseif remote.Name == "MedkitFeedback" then
		remote.OnClientEvent:Connect(function(code: unknown)
			if code == "MedkitUsed" then
				local state = getPlayerState(localPlayer)
				state.healDuration = MEDKIT_DURATION
				state.healTimer = MEDKIT_DURATION
				state.healElapsed = 0
			end
		end)
	elseif remote.Name == "ShareFeedback" then
		remote.OnClientEvent:Connect(function(message: unknown)
			local state = getPlayerState(localPlayer)
			if message == "Using bandage (3 seconds)" then
				state.healDuration = BANDAGE_DURATION
				state.healTimer = BANDAGE_DURATION
				state.healElapsed = 0
			elseif message == "Bandage interrupted" or message == "Bandage applied" then
				state.healTimer = 0
			end
		end)
	end
end

local function watchRemotesFolder(folder: Instance)
	for _, child in ipairs(folder:GetChildren()) do
		bindRemote(child)
	end
	folder.ChildAdded:Connect(bindRemote)
end

local existingRemotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
if existingRemotes then
	watchRemotesFolder(existingRemotes)
else
	local remotesConn: RBXScriptConnection? = nil
	remotesConn = ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == "FNABKRemotes" then
			if remotesConn then
				remotesConn:Disconnect()
				remotesConn = nil
			end
			watchRemotesFolder(child)
		end
	end)
end

local function isKneelPrompt(promptName: string): boolean
	return promptName == "FNABKRevivePrompt"
		or promptName == "B4GeneratorPrompt"
		or promptName == "RestorePower"
		or promptName == "BarricadePrompt"
		or string.find(promptName, "Revive", 1, true) ~= nil
		or string.find(promptName, "Repair", 1, true) ~= nil
end

PromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= localPlayer then
		return
	end
	local state = getPlayerState(localPlayer)
	state.promptHoldActive = true
	state.promptHoldElapsed = 0
	state.promptKneel = isKneelPrompt(prompt.Name)
end)

PromptService.PromptButtonHoldEnded:Connect(function(_prompt: ProximityPrompt, who: Player)
	if who ~= localPlayer then
		return
	end
	getPlayerState(localPlayer).promptHoldActive = false
end)

PromptService.PromptTriggered:Connect(function(_prompt: ProximityPrompt, who: Player)
	if who ~= localPlayer then
		return
	end
	local state = getPlayerState(localPlayer)
	state.promptHoldActive = false
	state.promptTapTimer = PROMPT_TAP_DURATION
end)

local function getEquippedFirearm(character: Model): (Tool?, string?)
	local tool = character:FindFirstChildOfClass("Tool")
	if not tool then
		return nil, nil
	end
	if tool.Name == "Pistol" or tool.Name == "Rifle" or tool.Name == "Shotgun" then
		return tool, tool.Name
	end
	return nil, nil
end

-- 1. WeaponStance (priority 30)
PoseComposer.registerLayer("WeaponStance", 30, function(ctx: CharacterContext): LayerOutput?
	local state = getPlayerState(ctx.player)
	local dt = math.min(ctx.dt, 0.1)

	local tool, kind = getEquippedFirearm(ctx.character)
	local targetAim = if kind ~= nil then 1 else 0
	state.aimAlpha += (targetAim - state.aimAlpha) * AnimationCurves.dampAlpha(16, dt)
	if math.abs(targetAim - state.aimAlpha) < 0.005 then
		state.aimAlpha = targetAim
	end

	if state.recoilElapsed < state.recoilDuration then
		state.recoilElapsed = math.min(state.recoilDuration, state.recoilElapsed + dt)
	end

	local reloading = tool ~= nil and tool:GetAttribute("Reloading") == true
	if reloading then
		if not state.wasReloading then
			state.reloadElapsed = 0
		end
		state.reloadElapsed += dt
		state.wasReloading = true
	else
		state.wasReloading = false
		state.reloadElapsed = 0
	end

	local alpha = state.aimAlpha
	if alpha <= 0.001 then
		return nil
	end

	local recoil = if state.recoilElapsed < state.recoilDuration
		then AnimationCurves.evalRecoil(state.recoilElapsed / state.recoilDuration)
		else 0

	local tiltAlpha, magSwap, rackSnap = 0, 0, 0
	if reloading and tool then
		local attrDuration = tool:GetAttribute("ReloadDuration")
		local duration = if typeof(attrDuration) == "number" and attrDuration > 0.2
			then attrDuration
			else DEFAULT_RELOAD_DURATION
		tiltAlpha, magSwap, rackSnap = AnimationCurves.evalReloadPhase(state.reloadElapsed, duration)
	end

	local breath = math.sin(ctx.now * 2.1) * 1.1

	if ctx.rigType == Enum.HumanoidRigType.R6 then
		local pitch = if kind == "Pistol" then 84 else 78
		return {
			upperBodyMask = 0.85 * alpha,
			joints = {
				["Right Shoulder"] = {
					offset = CFrame.Angles(0, 0, math.rad(pitch + recoil * 12 - tiltAlpha * 16)),
					mode = "override",
					weight = alpha,
				},
				["Left Shoulder"] = {
					offset = CFrame.Angles(0, 0, math.rad(-(pitch - 10) - magSwap * 24)),
					mode = "override",
					weight = alpha,
				},
			},
		}
	end

	local isPistol = kind == "Pistol"
	local rShoulderX = (if isPistol then 84 else 78) + breath * 0.6 + recoil * 14 - tiltAlpha * 18 + rackSnap * 5
	local rShoulderY = (if isPistol then 10 else 14) + tiltAlpha * 22
	local rShoulderZ = if isPistol then 4 else 6
	local rElbowX = (if isPistol then 14 else 46) + tiltAlpha * 14

	local lShoulderX = (if isPistol then 74 else 76) + breath * 0.6 + recoil * 12 - magSwap * 32 + rackSnap * 10
	local lShoulderY = (if isPistol then -34 else -36) + magSwap * 16
	local lShoulderZ = if isPistol then -12 else -14
	local lElbowX = (if isPistol then 42 else 56) + magSwap * 35 + rackSnap * 24

	local waistX = (if isPistol then -4 else -5) + breath * 0.4 + recoil * 7 - tiltAlpha * 4
	local waistY = (if isPistol then -14 else -22) + tiltAlpha * 8
	local neckX = (if isPistol then 4 else 5) - recoil * 4
	local neckY = (if isPistol then 14 else 22) - tiltAlpha * 6

	local joints: { [string]: JointBlend } = {
		RightShoulder = {
			offset = CFrame.Angles(math.rad(rShoulderX), math.rad(rShoulderY), math.rad(rShoulderZ)),
			mode = "override",
			weight = alpha,
		},
		RightElbow = {
			offset = CFrame.Angles(math.rad(rElbowX), 0, 0),
			mode = "override",
			weight = alpha,
		},
		RightWrist = {
			offset = CFrame.Angles(math.rad(recoil * 14), 0, 0),
			mode = "override",
			weight = alpha,
		},
		LeftShoulder = {
			offset = CFrame.Angles(math.rad(lShoulderX), math.rad(lShoulderY), math.rad(lShoulderZ)),
			mode = "override",
			weight = alpha,
		},
		LeftElbow = {
			offset = CFrame.Angles(math.rad(lElbowX), 0, 0),
			mode = "override",
			weight = alpha,
		},
		Waist = {
			offset = CFrame.Angles(math.rad(waistX), math.rad(waistY), 0),
			weight = alpha,
		},
		Neck = {
			offset = CFrame.Angles(math.rad(neckX), math.rad(neckY), 0),
			weight = alpha,
		},
	}

	return {
		upperBodyMask = 0.85 * alpha,
		joints = joints,
	}
end)

-- 2. CrateInteraction (priority 36)
PoseComposer.registerLayer("CrateInteraction", 36, function(ctx: CharacterContext): LayerOutput?
	local state = getPlayerState(ctx.player)
	local dt = math.min(ctx.dt, 0.1)

	local carrying = ctx.character:GetAttribute("FNABKCrateCarrying") == true
	local pushing = ctx.character:GetAttribute("FNABKCratePushing") == true

	state.carryAlpha += ((if carrying then 1 else 0) - state.carryAlpha) * AnimationCurves.dampAlpha(14, dt)
	state.pushAlpha += ((if pushing then 1 else 0) - state.pushAlpha) * AnimationCurves.dampAlpha(14, dt)

	local maxAlpha = math.max(state.carryAlpha, state.pushAlpha)
	if maxAlpha <= 0.001 then
		return nil
	end

	if ctx.horizontalSpeed > 0.5 and ctx.grounded then
		state.cratePhase += ctx.horizontalSpeed * 0.9 * dt
	end
	local sway = math.sin(state.cratePhase) * (if ctx.horizontalSpeed > 0.5 then 3 else 0)

	if ctx.rigType == Enum.HumanoidRigType.R6 then
		local shoulderAngle = 58 * state.carryAlpha + 82 * state.pushAlpha
		return {
			upperBodyMask = 0.9 * maxAlpha,
			joints = {
				["Right Shoulder"] = {
					offset = CFrame.Angles(0, 0, math.rad(shoulderAngle)),
					mode = "override",
					weight = maxAlpha,
				},
				["Left Shoulder"] = {
					offset = CFrame.Angles(0, 0, math.rad(-shoulderAngle)),
					mode = "override",
					weight = maxAlpha,
				},
			},
		}
	end

	local cA = state.carryAlpha
	local pA = state.pushAlpha
	local shoulderX = (58 * cA + 82 * pA) / maxAlpha
	local shoulderY = (18 * cA + 8 * pA) / maxAlpha
	local elbowX = (72 * cA + 24 * pA) / maxAlpha
	local waistX = (8 * cA - 18 * pA) / maxAlpha
	local neckX = (-4 * cA + 14 * pA) / maxAlpha

	local joints: { [string]: JointBlend } = {
		RightShoulder = {
			offset = CFrame.Angles(math.rad(shoulderX), math.rad(shoulderY), math.rad(-8 * cA)),
			mode = "override",
			weight = maxAlpha,
		},
		RightElbow = {
			offset = CFrame.Angles(math.rad(elbowX), 0, 0),
			mode = "override",
			weight = maxAlpha,
		},
		LeftShoulder = {
			offset = CFrame.Angles(math.rad(shoulderX), math.rad(-shoulderY), math.rad(8 * cA)),
			mode = "override",
			weight = maxAlpha,
		},
		LeftElbow = {
			offset = CFrame.Angles(math.rad(elbowX), 0, 0),
			mode = "override",
			weight = maxAlpha,
		},
		Waist = {
			offset = CFrame.Angles(math.rad(waistX), math.rad(sway), math.rad(sway * 0.6)),
			weight = maxAlpha,
		},
		Neck = {
			offset = CFrame.Angles(math.rad(neckX), 0, 0),
			weight = maxAlpha,
		},
	}

	return {
		upperBodyMask = 0.9 * maxAlpha,
		joints = joints,
	}
end)

-- 3. ActiveInteraction (priority 42)
PoseComposer.registerLayer("ActiveInteraction", 42, function(ctx: CharacterContext): LayerOutput?
	local state = getPlayerState(ctx.player)
	local dt = math.min(ctx.dt, 0.1)

	if not ctx.isLocal then
		local scanningAttr = ctx.player:GetAttribute("FNABKScanning") == true
		if scanningAttr then
			if not state.scannerActive then
				state.scannerActive = true
				state.scannerElapsed = 0
			end
		else
			state.scannerActive = false
		end

		local bandagingAttr = ctx.player:GetAttribute("FNABKBandaging") == true
		if bandagingAttr then
			if not state.wasBandaging then
				state.healDuration = BANDAGE_DURATION
				state.healTimer = BANDAGE_DURATION
				state.healElapsed = 0
			end
			state.wasBandaging = true
		elseif state.wasBandaging then
			if state.healDuration == BANDAGE_DURATION then
				state.healTimer = 0
			end
			state.wasBandaging = false
		end

		local promptHold = ctx.player:GetAttribute("FNABKPromptHold")
		if promptHold == "Kneel" or promptHold == "Reach" then
			if not state.promptHoldActive then
				state.promptHoldActive = true
				state.promptHoldElapsed = 0
			end
			state.promptKneel = (promptHold == "Kneel")
		else
			state.promptHoldActive = false
		end

		local tapSeq = ctx.player:GetAttribute("FNABKPromptTapSeq")
		if typeof(tapSeq) == "number" and tapSeq ~= state.lastPromptTapSeq then
			state.lastPromptTapSeq = tapSeq
			state.promptHoldActive = false
			state.promptTapTimer = PROMPT_TAP_DURATION
		end
	end

	if state.uvTimer > 0 then
		state.uvTimer = math.max(0, state.uvTimer - dt)
	end
	if state.scannerActive then
		state.scannerElapsed += dt
		if state.scannerElapsed >= SCANNER_MAX_DURATION then
			state.scannerActive = false
		end
	end
	if state.healTimer > 0 then
		state.healTimer = math.max(0, state.healTimer - dt)
		state.healElapsed += dt
	end
	if state.promptHoldActive then
		state.promptHoldElapsed += dt
	end
	if state.promptTapTimer > 0 then
		state.promptTapTimer = math.max(0, state.promptTapTimer - dt)
	end

	local joints: { [string]: JointBlend } = {}
	local activeWeight = 0

	if state.uvTimer > 0 then
		local p = 1 - (state.uvTimer / UV_DURATION)
		local w = math.sin(math.pi * math.clamp(p, 0, 1))
		activeWeight = math.max(activeWeight, w)
		if ctx.rigType == Enum.HumanoidRigType.R15 then
			joints.RightShoulder = {
				offset = CFrame.Angles(math.rad(88), math.rad(6), math.rad(4)),
				mode = "override",
				weight = w,
			}
			joints.RightElbow = {
				offset = CFrame.Angles(math.rad(16), 0, 0),
				mode = "override",
				weight = w,
			}
			joints.Waist = {
				offset = CFrame.Angles(math.rad(-4), math.rad(-8), 0),
				weight = w,
			}
		end
	elseif state.scannerActive then
		activeWeight = 1
		local sweep = math.sin(state.scannerElapsed * 2.6) * 14
		if ctx.rigType == Enum.HumanoidRigType.R15 then
			joints.RightShoulder = {
				offset = CFrame.Angles(math.rad(82), math.rad(8 + sweep), 0),
				mode = "override",
				weight = 1,
			}
			joints.RightElbow = {
				offset = CFrame.Angles(math.rad(38), 0, 0),
				mode = "override",
				weight = 1,
			}
			joints.Neck = {
				offset = CFrame.Angles(0, math.rad(sweep * 0.5), 0),
				weight = 1,
			}
		end
	elseif state.healTimer > 0 then
		local fade = math.clamp(state.healTimer / 0.18, 0, 1)
		activeWeight = fade
		local wrap = math.sin(state.healElapsed * 7.5) * 10
		if ctx.rigType == Enum.HumanoidRigType.R15 then
			joints.Neck = {
				offset = CFrame.Angles(math.rad(-18), 0, 0),
				weight = fade,
			}
			joints.Waist = {
				offset = CFrame.Angles(math.rad(-12), 0, 0),
				weight = fade,
			}
			joints.LeftShoulder = {
				offset = CFrame.Angles(math.rad(52 + wrap), math.rad(36), math.rad(-10)),
				mode = "override",
				weight = fade,
			}
			joints.LeftElbow = {
				offset = CFrame.Angles(math.rad(76 - wrap * 0.6), 0, 0),
				mode = "override",
				weight = fade,
			}
			joints.RightShoulder = {
				offset = CFrame.Angles(math.rad(52 - wrap), math.rad(-36), math.rad(10)),
				mode = "override",
				weight = fade,
			}
			joints.RightElbow = {
				offset = CFrame.Angles(math.rad(76 + wrap * 0.6), 0, 0),
				mode = "override",
				weight = fade,
			}
		end
	elseif state.promptHoldActive then
		activeWeight = 1
		local work = math.sin(state.promptHoldElapsed * 6)
		if ctx.rigType == Enum.HumanoidRigType.R15 then
			if state.promptKneel then
				joints.Root = {
					offset = CFrame.new(0, -0.75, 0),
				}
				joints.LeftHip = {
					offset = CFrame.Angles(math.rad(48), 0, 0),
				}
				joints.RightHip = {
					offset = CFrame.Angles(math.rad(48), 0, 0),
				}
				joints.LeftKnee = {
					offset = CFrame.Angles(math.rad(-76), 0, 0),
				}
				joints.RightKnee = {
					offset = CFrame.Angles(math.rad(-76), 0, 0),
				}
			end
			joints.Waist = {
				offset = CFrame.Angles(math.rad(-26), math.rad(work * 5), 0),
			}
			joints.Neck = {
				offset = CFrame.Angles(math.rad(-10), 0, 0),
			}
			joints.LeftShoulder = {
				offset = CFrame.Angles(math.rad(58 + work * 14), math.rad(14), 0),
				mode = "override",
			}
			joints.LeftElbow = {
				offset = CFrame.Angles(math.rad(52 - work * 12), 0, 0),
				mode = "override",
			}
			joints.RightShoulder = {
				offset = CFrame.Angles(math.rad(58 - work * 14), math.rad(-14), 0),
				mode = "override",
			}
			joints.RightElbow = {
				offset = CFrame.Angles(math.rad(52 + work * 12), 0, 0),
				mode = "override",
			}
		end
	elseif state.promptTapTimer > 0 then
		local p = 1 - (state.promptTapTimer / PROMPT_TAP_DURATION)
		local w = math.sin(math.pi * math.clamp(p, 0, 1))
		activeWeight = w
		if ctx.rigType == Enum.HumanoidRigType.R15 then
			joints.RightShoulder = {
				offset = CFrame.Angles(math.rad(76), math.rad(8), 0),
				mode = "override",
				weight = w,
			}
			joints.RightElbow = {
				offset = CFrame.Angles(math.rad(28), 0, 0),
				mode = "override",
				weight = w,
			}
			joints.Waist = {
				offset = CFrame.Angles(math.rad(-8), math.rad(-6), 0),
				weight = w,
			}
		end
	end

	if activeWeight <= 0.001 then
		return nil
	end

	return {
		upperBodyMask = 0.95 * activeWeight,
		joints = joints,
	}
end)

-- 4. LifeStatePose (priority 60)
PoseComposer.registerLayer("LifeStatePose", 60, function(ctx: CharacterContext): LayerOutput?
	local state = getPlayerState(ctx.player)
	local dt = math.min(ctx.dt, 0.1)

	local eliminated = ctx.player:GetAttribute("FNABKEliminated") == true
		or ctx.character:GetAttribute("FNABKEliminated") == true
	local downed = not eliminated
		and (
			ctx.player:GetAttribute("FNABKDowned") == true
			or ctx.character:GetAttribute("FNABKDowned") == true
		)

	local damp = AnimationCurves.dampAlpha(14, dt)
	state.downedAlpha += ((if downed then 1 else 0) - state.downedAlpha) * damp
	state.elimAlpha += ((if eliminated then 1 else 0) - state.elimAlpha) * damp

	local maxAlpha = math.max(state.downedAlpha, state.elimAlpha)
	if maxAlpha <= 0.001 then
		return nil
	end

	if ctx.rigType == Enum.HumanoidRigType.R6 then
		local isElim = state.elimAlpha >= state.downedAlpha
		local dropY = if isElim then -2.1 else -1.45
		local pitch = if isElim then -76 else 28
		return {
			suppressLowerLayers = maxAlpha,
			joints = {
				RootJoint = {
					offset = CFrame.new(0, dropY, 0) * CFrame.Angles(math.rad(pitch), 0, 0),
					weight = maxAlpha,
				},
			},
			cameraOffsetY = if isElim then -1.85 * state.elimAlpha else -1.45 * state.downedAlpha,
			cameraOffsetPriority = if isElim then 65 else 60,
		}
	end

	if state.elimAlpha >= state.downedAlpha then
		local a = state.elimAlpha
		return {
			suppressLowerLayers = maxAlpha,
			joints = {
				Root = {
					offset = CFrame.new(0, -2.15, 0) * CFrame.Angles(math.rad(-76), 0, math.rad(16)),
					weight = a,
				},
				Waist = {
					offset = CFrame.Angles(math.rad(-8), 0, math.rad(10)),
					weight = a,
				},
				Neck = {
					offset = CFrame.Angles(math.rad(-14), math.rad(16), math.rad(-12)),
					weight = a,
				},
				LeftShoulder = {
					offset = CFrame.Angles(math.rad(18), math.rad(-16), math.rad(-42)),
					mode = "override",
					weight = a,
				},
				LeftElbow = {
					offset = CFrame.Angles(math.rad(18), 0, 0),
					mode = "override",
					weight = a,
				},
				RightShoulder = {
					offset = CFrame.Angles(math.rad(12), math.rad(18), math.rad(46)),
					mode = "override",
					weight = a,
				},
				RightElbow = {
					offset = CFrame.Angles(math.rad(18), 0, 0),
					mode = "override",
					weight = a,
				},
				LeftHip = {
					offset = CFrame.Angles(math.rad(12), 0, math.rad(-14)),
					weight = a,
				},
				RightHip = {
					offset = CFrame.Angles(math.rad(8), 0, math.rad(18)),
					weight = a,
				},
				LeftKnee = {
					offset = CFrame.Angles(math.rad(-16), 0, 0),
					weight = a,
				},
				RightKnee = {
					offset = CFrame.Angles(math.rad(-12), 0, 0),
					weight = a,
				},
			},
			cameraOffsetY = -1.85 * a,
			cameraOffsetPriority = 65,
		}
	end

	local a = state.downedAlpha
	local painBob = math.sin(ctx.now * 3.2) * 2.5
	return {
		suppressLowerLayers = maxAlpha,
		joints = {
			Root = {
				offset = CFrame.new(0, -1.55, 0),
				weight = a,
			},
			Waist = {
				offset = CFrame.Angles(math.rad(-34 + painBob), 0, math.rad(8)),
				weight = a,
			},
			Neck = {
				offset = CFrame.Angles(math.rad(-22 - painBob * 0.5), 0, 0),
				weight = a,
			},
			LeftHip = {
				offset = CFrame.Angles(math.rad(76), 0, 0),
				weight = a,
			},
			RightHip = {
				offset = CFrame.Angles(math.rad(76), 0, 0),
				weight = a,
			},
			LeftKnee = {
				offset = CFrame.Angles(math.rad(-118), 0, 0),
				weight = a,
			},
			RightKnee = {
				offset = CFrame.Angles(math.rad(-118), 0, 0),
				weight = a,
			},
			LeftAnkle = {
				offset = CFrame.Angles(math.rad(40), 0, 0),
				weight = a,
			},
			RightAnkle = {
				offset = CFrame.Angles(math.rad(40), 0, 0),
				weight = a,
			},
			LeftShoulder = {
				offset = CFrame.Angles(math.rad(44), math.rad(32), math.rad(-8)),
				mode = "override",
				weight = a,
			},
			LeftElbow = {
				offset = CFrame.Angles(math.rad(84), 0, 0),
				mode = "override",
				weight = a,
			},
			RightShoulder = {
				offset = CFrame.Angles(math.rad(44), math.rad(-32), math.rad(8)),
				mode = "override",
				weight = a,
			},
			RightElbow = {
				offset = CFrame.Angles(math.rad(84), 0, 0),
				mode = "override",
				weight = a,
			},
		},
		cameraOffsetY = -1.45 * a,
		cameraOffsetPriority = 60,
	}
end)
