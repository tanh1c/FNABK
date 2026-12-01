--!strict
-- World-space enemy & student health bars + floating 3D damage/status popups (Sprint 9).
-- Client-only presentation: reads server-replicated attributes and renders local BillboardGuis.
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))

type EnemyProfile = {
	displayName: string,
	defaultMaxHealth: number,
	accentColor: Color3,
	barColor: Color3,
	iconKind: string,
}

type EnemyPresentationConfigApi = {
	getProfile: (npcType: string) -> EnemyProfile,
	shouldShowHealthBar: (
		npcType: string,
		state: string,
		hp: number,
		maxHp: number,
		distance: number,
		windup: boolean
	) -> boolean,
	resolveStatusBadge: (
		npcType: string,
		state: string,
		hp: number,
		maxHp: number,
		windup: boolean,
		stunRemaining: number
	) -> (string?, string),
	computeHpRatio: (hp: number, maxHp: number) -> number,
}

local EnemyPresentationConfig = (require(
	sharedFolder:WaitForChild("EnemyPresentationConfig")
) :: any) :: EnemyPresentationConfigApi

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local barFolder = playerGui:FindFirstChild("FNABKEnemyHealthBars")
if barFolder then
	barFolder:Destroy()
end
local healthBarFolder = Instance.new("Folder")
healthBarFolder.Name = "FNABKEnemyHealthBars"
healthBarFolder.Parent = playerGui

local VALID_NPC_TYPES: { [string]: boolean } = {
	Mimic = true,
	Student = true,
	Creature = true,
	Machine = true,
}

local BAR_WIDTH = 188
local BAR_HEIGHT = 46
local LAG_FILL_COLOR = Color3.fromRGB(245, 238, 214)
local TRACK_BG_COLOR = Color3.fromRGB(7, 14, 22)
local TEXT_STROKE_COLOR = Color3.fromRGB(6, 12, 18)
local WINDUP_FILL_COLOR = Color3.fromRGB(255, 112, 48)
local NORMAL_HIT_COLOR = Color3.fromRGB(230, 250, 255)
local HEAVY_HIT_COLOR = Color3.fromRGB(255, 204, 72)

local WINDUP_DURATION = 1.0
local STUN_DURATION = 2.2
local LAG_TWEEN_INFO = TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local HIT_POP_TWEEN_INFO = TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POPUP_TWEEN_INFO = TweenInfo.new(0.72, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POPUP_SCALE_INFO = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

type TrackedNpc = {
	model: Model,
	root: BasePart,
	npcType: string,
	profile: EnemyProfile,
	billboard: BillboardGui,
	card: Frame,
	cardScale: UIScale,
	cardStroke: UIStroke,
	badgeFrame: Frame,
	badgeLabel: TextLabel,
	badgeStroke: UIStroke,
	hpFill: Frame,
	lagFill: Frame,
	hpText: TextLabel,
	subBarTrack: Frame,
	subBarFill: Frame,
	connections: { RBXScriptConnection },
	lastHp: number,
	lastState: string,
	lastWindup: boolean,
	windupStartedAt: number,
	eliminatedShown: boolean,
	hitFlashSeq: number,
	lagTween: Tween?,
	popTween: Tween?,
	debugLabelOriginalEnabled: boolean?,
}

local trackedNpcs: { [Model]: TrackedNpc } = {}
local pendingModels: { [Model]: RBXScriptConnection } = {}
local rng = Random.new()

local function isReducedFlash(): boolean
	return localPlayer:GetAttribute("FNABKReducedFlash") == true
end

local function readAttrNumber(instance: Instance, attrName: string, fallback: number): number
	local value = instance:GetAttribute(attrName)
	if typeof(value) == "number" then
		return value
	end
	return fallback
end

local function readAttrString(instance: Instance, attrName: string, fallback: string): string
	local value = instance:GetAttribute(attrName)
	if typeof(value) == "string" then
		return value
	end
	return fallback
end

local function readNpcVitals(model: Model, npcType: string, profile: EnemyProfile): (number, number, string)
	if npcType == "Mimic" then
		local maxHp = math.max(1, readAttrNumber(model, "MimicMaxHealth", profile.defaultMaxHealth))
		local hp = math.clamp(readAttrNumber(model, "MimicHealth", maxHp), 0, maxHp)
		local state = readAttrString(model, "MimicState", "")
		return hp, maxHp, state
	elseif npcType == "Student" then
		local maxHp = math.max(1, readAttrNumber(model, "SurvivorMaxHealth", profile.defaultMaxHealth))
		local hp = math.clamp(readAttrNumber(model, "SurvivorHealth", maxHp), 0, maxHp)
		local state = readAttrString(model, "StudentState", "")
		return hp, maxHp, state
	else
		local maxHp = math.max(1, readAttrNumber(model, "EnemyMaxHealth", profile.defaultMaxHealth))
		local hp = math.clamp(readAttrNumber(model, "EnemyHealth", maxHp), 0, maxHp)
		local state = readAttrString(model, "EnemyState", "")
		return hp, maxHp, state
	end
end

local function resolveToneColor(tone: string): Color3
	if tone == "danger" then
		return UITheme.Colors.Danger
	elseif tone == "warning" then
		return UITheme.Colors.Warning
	elseif tone == "uv" then
		return UITheme.Colors.UVViolet
	elseif tone == "accent" then
		return UITheme.Colors.Accent
	end
	return UITheme.Colors.TextMuted
end

local function spawnPopup(root: BasePart, text: string, kind: "normal" | "heavy" | "uv" | "wrongful")
	local terrain = Workspace.Terrain
	if not terrain then
		return
	end

	local randX = rng:NextNumber(-0.9, 0.9)
	local randY = rng:NextNumber(-0.25, 0.35)
	local randZ = rng:NextNumber(-0.9, 0.9)

	local att = Instance.new("Attachment")
	att.Name = "FNABKDamagePopupAnchor"
	att.WorldPosition = root.Position + Vector3.new(randX, 2.2 + randY, randZ)
	att.Parent = terrain

	local gui = Instance.new("BillboardGui")
	gui.Name = "DamagePopup"
	gui.Adornee = att
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 85
	gui.Size = UDim2.fromOffset(180, 40)
	gui.Parent = att

	local label = Instance.new("TextLabel")
	label.Name = "PopupText"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = UITheme.Font
	label.Text = text
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = TEXT_STROKE_COLOR

	local scale = Instance.new("UIScale")
	scale.Parent = label

	if kind == "heavy" then
		label.TextColor3 = HEAVY_HIT_COLOR
		label.TextSize = 28
		scale.Scale = 1.32
	elseif kind == "uv" then
		label.TextColor3 = UITheme.Colors.UVViolet
		label.TextSize = 24
		scale.Scale = 1.2
	elseif kind == "wrongful" then
		label.TextColor3 = UITheme.Colors.Danger
		label.TextSize = 22
		scale.Scale = 1.15
	else
		label.TextColor3 = NORMAL_HIT_COLOR
		label.TextSize = 22
		scale.Scale = 1.12
	end

	label.Parent = gui

	TweenService:Create(scale, POPUP_SCALE_INFO, { Scale = 1 }):Play()
	TweenService:Create(att, POPUP_TWEEN_INFO, {
		WorldPosition = att.WorldPosition + Vector3.new(0, 2.2, 0),
	}):Play()
	TweenService:Create(label, POPUP_TWEEN_INFO, {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()

	Debris:AddItem(att, 0.78)
end

local function setDebugLabelSuppressed(entry: TrackedNpc, suppress: boolean)
	local debugLabel = entry.model:FindFirstChild("FNABKStudioDebugLabel", true)
	if not debugLabel or not debugLabel:IsA("BillboardGui") then
		return
	end
	if suppress then
		if entry.debugLabelOriginalEnabled == nil then
			entry.debugLabelOriginalEnabled = debugLabel.Enabled
		end
		debugLabel.Enabled = false
	elseif entry.debugLabelOriginalEnabled ~= nil then
		debugLabel.Enabled = entry.debugLabelOriginalEnabled
		entry.debugLabelOriginalEnabled = nil
	end
end

local function refreshEntryVisuals(entry: TrackedNpc)
	local hp, maxHp, state = readNpcVitals(entry.model, entry.npcType, entry.profile)
	local ratio = EnemyPresentationConfig.computeHpRatio(hp, maxHp)
	local windup = entry.model:GetAttribute("EnemyWindup") == true
	local stunnedUntil = readAttrNumber(entry.model, "MimicStunnedUntil", 0)
	local stunRemaining = math.max(0, stunnedUntil - os.clock())

	entry.hpFill.Size = UDim2.fromScale(ratio, 1)
	entry.hpText.Text = string.format("%d / %d", math.floor(hp + 0.5), math.floor(maxHp + 0.5))

	local badgeText, tone = EnemyPresentationConfig.resolveStatusBadge(
		entry.npcType,
		state,
		hp,
		maxHp,
		windup,
		stunRemaining
	)
	local toneColor = resolveToneColor(tone)
	entry.cardStroke.Color = toneColor

	if badgeText and badgeText ~= "" then
		entry.badgeFrame.Visible = true
		entry.badgeLabel.Text = badgeText
		entry.badgeLabel.TextColor3 = toneColor
		entry.badgeStroke.Color = toneColor
	else
		entry.badgeFrame.Visible = false
	end
end

local function onVitalsChanged(entry: TrackedNpc)
	local hp, maxHp, state = readNpcVitals(entry.model, entry.npcType, entry.profile)
	local windup = entry.model:GetAttribute("EnemyWindup") == true

	if windup and not entry.lastWindup then
		entry.windupStartedAt = os.clock()
	end
	entry.lastWindup = windup

	if state == "Stunned" and entry.lastState ~= "Stunned" then
		spawnPopup(entry.root, "UV STUN!", "uv")
	end

	local prevHp = entry.lastHp
	if hp < prevHp then
		local delta = math.floor(prevHp - hp + 0.5)
		local newRatio = EnemyPresentationConfig.computeHpRatio(hp, maxHp)

		if entry.lagTween then
			entry.lagTween:Cancel()
		end
		entry.lagTween = TweenService:Create(entry.lagFill, LAG_TWEEN_INFO, {
			Size = UDim2.fromScale(newRatio, 1),
		})
		if entry.lagTween then
			entry.lagTween:Play()
		end

		entry.hitFlashSeq += 1
		local seq = entry.hitFlashSeq
		entry.hpFill.BackgroundColor3 = Color3.new(1, 1, 1)
		task.delay(0.07, function()
			if trackedNpcs[entry.model] == entry and entry.hitFlashSeq == seq then
				entry.hpFill.BackgroundColor3 = entry.profile.barColor
			end
		end)

		if entry.popTween then
			entry.popTween:Cancel()
		end
		entry.cardScale.Scale = 1.1
		entry.popTween = TweenService:Create(entry.cardScale, HIT_POP_TWEEN_INFO, { Scale = 1 })
		if entry.popTween then
			entry.popTween:Play()
		end

		if hp <= 0 and not entry.eliminatedShown then
			entry.eliminatedShown = true
			if entry.npcType == "Student" then
				if delta > 0 then
					spawnPopup(entry.root, string.format("-%d WRONGFUL", delta), "wrongful")
				end
			else
				spawnPopup(entry.root, "ELIMINATED!", "heavy")
			end
		elseif delta > 0 then
			if entry.npcType == "Student" then
				spawnPopup(entry.root, string.format("-%d WRONGFUL", delta), "wrongful")
			else
				local combo = localPlayer:GetAttribute("FNABKSwingCombo")
				local isHeavy = delta >= 35 or combo == 3
				local text = if isHeavy then string.format("-%d!", delta) else string.format("-%d", delta)
				spawnPopup(entry.root, text, if isHeavy then "heavy" else "normal")
			end
		end
	elseif hp > prevHp then
		local newRatio = EnemyPresentationConfig.computeHpRatio(hp, maxHp)
		if entry.lagTween then
			entry.lagTween:Cancel()
		end
		entry.lagFill.Size = UDim2.fromScale(newRatio, 1)
		if hp > 0 then
			entry.eliminatedShown = false
		end
	end

	if state == "Defeated" and entry.lastState ~= "Defeated" and not entry.eliminatedShown then
		entry.eliminatedShown = true
		if entry.npcType ~= "Student" then
			spawnPopup(entry.root, "ELIMINATED!", "heavy")
		end
	end

	entry.lastHp = hp
	entry.lastState = state
	refreshEntryVisuals(entry)
end

local function createHealthBarGui(model: Model, root: BasePart, profile: EnemyProfile): (
	BillboardGui,
	Frame,
	UIScale,
	UIStroke,
	Frame,
	TextLabel,
	UIStroke,
	Frame,
	Frame,
	TextLabel,
	Frame,
	Frame
)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "EnemyHealthBar_" .. model.Name
	billboard.Adornee = root
	billboard.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.8, 0)
	billboard.MaxDistance = 68
	billboard.AlwaysOnTop = false
	billboard.LightInfluence = 0
	billboard.Enabled = false
	billboard.Parent = healthBarFolder

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = UITheme.Colors.SurfaceDeep
	card.BackgroundTransparency = 0.14
	card.BorderSizePixel = 0
	card.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = profile.accentColor
	cardStroke.Thickness = 1.2
	cardStroke.Transparency = 0.25
	cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	cardStroke.Parent = card

	local cardScale = Instance.new("UIScale")
	cardScale.Scale = 1
	cardScale.Parent = card

	UITheme.addCornerBrackets(card, profile.accentColor, 5)

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 7)
	padding.PaddingRight = UDim.new(0, 7)
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 4)
	padding.Parent = card

	-- Top row: icon + archetype title + right-aligned status pill
	local topRow = Instance.new("Frame")
	topRow.Name = "TopRow"
	topRow.Size = UDim2.new(1, 0, 0, 14)
	topRow.BackgroundTransparency = 1
	topRow.Parent = card

	local icon = UITheme.createIcon(topRow, profile.iconKind, 12, profile.accentColor)
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 0, 0.5, 0)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.Position = UDim2.fromOffset(16, 0)
	titleLabel.Size = UDim2.new(1, -82, 1, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = UITheme.Font
	titleLabel.Text = profile.displayName
	titleLabel.TextColor3 = UITheme.Colors.TextPrimary
	titleLabel.TextSize = 11
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Parent = topRow

	local badgeFrame = Instance.new("Frame")
	badgeFrame.Name = "StatusPill"
	badgeFrame.AnchorPoint = Vector2.new(1, 0.5)
	badgeFrame.Position = UDim2.new(1, 0, 0.5, 0)
	badgeFrame.Size = UDim2.fromOffset(62, 13)
	badgeFrame.BackgroundColor3 = UITheme.Colors.Surface
	badgeFrame.BackgroundTransparency = 0.2
	badgeFrame.BorderSizePixel = 0
	badgeFrame.Visible = false
	badgeFrame.Parent = topRow

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 4)
	badgeCorner.Parent = badgeFrame

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = profile.accentColor
	badgeStroke.Thickness = 1
	badgeStroke.Transparency = 0.35
	badgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	badgeStroke.Parent = badgeFrame

	local badgeLabel = Instance.new("TextLabel")
	badgeLabel.Name = "BadgeText"
	badgeLabel.Size = UDim2.fromScale(1, 1)
	badgeLabel.BackgroundTransparency = 1
	badgeLabel.Font = UITheme.Font
	badgeLabel.Text = ""
	badgeLabel.TextColor3 = UITheme.Colors.TextPrimary
	badgeLabel.TextSize = 9
	badgeLabel.Parent = badgeFrame

	-- Segmented HP Track (12px tall)
	local hpTrack = Instance.new("Frame")
	hpTrack.Name = "HpTrack"
	hpTrack.Position = UDim2.fromOffset(0, 17)
	hpTrack.Size = UDim2.new(1, 0, 0, 12)
	hpTrack.BackgroundColor3 = TRACK_BG_COLOR
	hpTrack.BorderSizePixel = 0
	hpTrack.ClipsDescendants = true
	hpTrack.Parent = card

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 3)
	trackCorner.Parent = hpTrack

	local lagFill = Instance.new("Frame")
	lagFill.Name = "LagFill"
	lagFill.Size = UDim2.fromScale(1, 1)
	lagFill.BackgroundColor3 = LAG_FILL_COLOR
	lagFill.BorderSizePixel = 0
	lagFill.ZIndex = 1
	lagFill.Parent = hpTrack

	local hpFill = Instance.new("Frame")
	hpFill.Name = "HpFill"
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = profile.barColor
	hpFill.BorderSizePixel = 0
	hpFill.ZIndex = 2
	hpFill.Parent = hpTrack

	for i = 1, 4 do
		local divider = Instance.new("Frame")
		divider.Name = "SegmentTick_" .. tostring(i)
		divider.Position = UDim2.fromScale(i * 0.2, 0)
		divider.Size = UDim2.new(0, 1, 1, 0)
		divider.BackgroundColor3 = UITheme.Colors.SurfaceDeep
		divider.BackgroundTransparency = 0.35
		divider.BorderSizePixel = 0
		divider.ZIndex = 3
		divider.Parent = hpTrack
	end

	local hpText = Instance.new("TextLabel")
	hpText.Name = "HpReadout"
	hpText.Size = UDim2.fromScale(1, 1)
	hpText.BackgroundTransparency = 1
	hpText.Font = UITheme.Font
	hpText.Text = ""
	hpText.TextColor3 = UITheme.Colors.TextPrimary
	hpText.TextSize = 10
	hpText.ZIndex = 4
	hpText.Parent = hpTrack

	local hpTextStroke = Instance.new("UIStroke")
	hpTextStroke.Color = TEXT_STROKE_COLOR
	hpTextStroke.Thickness = 1.2
	hpTextStroke.Parent = hpText

	-- Dynamic Context Sub-Bar (4px tall)
	local subBarTrack = Instance.new("Frame")
	subBarTrack.Name = "ContextSubBar"
	subBarTrack.Position = UDim2.fromOffset(0, 32)
	subBarTrack.Size = UDim2.new(1, 0, 0, 4)
	subBarTrack.BackgroundColor3 = TRACK_BG_COLOR
	subBarTrack.BorderSizePixel = 0
	subBarTrack.ClipsDescendants = true
	subBarTrack.Visible = false
	subBarTrack.Parent = card

	local subCorner = Instance.new("UICorner")
	subCorner.CornerRadius = UDim.new(0, 2)
	subCorner.Parent = subBarTrack

	local subBarFill = Instance.new("Frame")
	subBarFill.Name = "Fill"
	subBarFill.Size = UDim2.fromScale(0, 1)
	subBarFill.BackgroundColor3 = WINDUP_FILL_COLOR
	subBarFill.BorderSizePixel = 0
	subBarFill.Parent = subBarTrack

	return billboard, card, cardScale, cardStroke, badgeFrame, badgeLabel, badgeStroke, hpFill, lagFill, hpText, subBarTrack, subBarFill
end

local function untrackNpc(model: Model)
	local pendingConn = pendingModels[model]
	if pendingConn then
		pendingConn:Disconnect()
		pendingModels[model] = nil
	end

	local entry = trackedNpcs[model]
	if not entry then
		return
	end
	trackedNpcs[model] = nil

	setDebugLabelSuppressed(entry, false)
	for _, conn in ipairs(entry.connections) do
		conn:Disconnect()
	end
	if entry.lagTween then
		entry.lagTween:Cancel()
	end
	if entry.popTween then
		entry.popTween:Cancel()
	end
	entry.billboard:Destroy()
end

local function trackNpc(model: Model)
	if trackedNpcs[model] then
		return
	end

	local rawType = model:GetAttribute("NPCType")
	if typeof(rawType) ~= "string" or not VALID_NPC_TYPES[rawType] then
		return
	end

	local root = model.PrimaryPart
	if not root then
		if not pendingModels[model] then
			pendingModels[model] = model:GetPropertyChangedSignal("PrimaryPart"):Connect(function()
				if model.PrimaryPart then
					local conn = pendingModels[model]
					if conn then
						conn:Disconnect()
						pendingModels[model] = nil
					end
					trackNpc(model)
				end
			end)
		end
		return
	end

	local profile = EnemyPresentationConfig.getProfile(rawType)
	local initialHp, initialMaxHp, initialState = readNpcVitals(model, rawType, profile)
	local initialWindup = model:GetAttribute("EnemyWindup") == true

	local billboard, card, cardScale, cardStroke, badgeFrame, badgeLabel, badgeStroke, hpFill, lagFill, hpText, subBarTrack, subBarFill =
		createHealthBarGui(model, root, profile)

	local initialRatio = EnemyPresentationConfig.computeHpRatio(initialHp, initialMaxHp)
	lagFill.Size = UDim2.fromScale(initialRatio, 1)

	local entry: TrackedNpc = {
		model = model,
		root = root,
		npcType = rawType,
		profile = profile,
		billboard = billboard,
		card = card,
		cardScale = cardScale,
		cardStroke = cardStroke,
		badgeFrame = badgeFrame,
		badgeLabel = badgeLabel,
		badgeStroke = badgeStroke,
		hpFill = hpFill,
		lagFill = lagFill,
		hpText = hpText,
		subBarTrack = subBarTrack,
		subBarFill = subBarFill,
		connections = {},
		lastHp = initialHp,
		lastState = initialState,
		lastWindup = initialWindup,
		windupStartedAt = if initialWindup then os.clock() else 0,
		eliminatedShown = initialHp <= 0 or initialState == "Defeated",
		hitFlashSeq = 0,
		lagTween = nil,
		popTween = nil,
		debugLabelOriginalEnabled = nil,
	}

	local function handleChange()
		onVitalsChanged(entry)
	end

	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicMaxHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicState"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("SurvivorHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("SurvivorMaxHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("StudentState"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyMaxHealth"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyState"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("EnemyWindup"):Connect(handleChange))
	table.insert(entry.connections, model:GetAttributeChangedSignal("MimicStunnedUntil"):Connect(handleChange))
	table.insert(entry.connections, model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			untrackNpc(model)
		end
	end))

	trackedNpcs[model] = entry
	refreshEntryVisuals(entry)
end

local function inspectInstance(inst: Instance)
	if inst:IsA("Model") and typeof(inst:GetAttribute("NPCType")) == "string" then
		trackNpc(inst)
	end
end

local function watchGraybox(graybox: Instance)
	for _, desc in ipairs(graybox:GetDescendants()) do
		inspectInstance(desc)
	end
	graybox.DescendantAdded:Connect(inspectInstance)
	graybox.DescendantRemoving:Connect(function(desc: Instance)
		if desc:IsA("Model") then
			untrackNpc(desc)
		end
	end)
end

local existingGraybox = Workspace:FindFirstChild("FNABKGraybox")
if existingGraybox then
	watchGraybox(existingGraybox)
end
Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "FNABKGraybox" then
		watchGraybox(child)
	elseif child.Name == "ListeningCreature" then
		inspectInstance(child)
	end
end)
Workspace.ChildRemoved:Connect(function(child: Instance)
	if child:IsA("Model") then
		untrackNpc(child)
	end
end)

local existingCreature = Workspace:FindFirstChild("ListeningCreature")
if existingCreature then
	inspectInstance(existingCreature)
end

RunService.RenderStepped:Connect(function()
	local camera = Workspace.CurrentCamera
	local origin: Vector3? = if camera then camera.CFrame.Position else nil
	if not origin then
		local char = localPlayer.Character
		local charRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if charRoot and charRoot:IsA("BasePart") then
			origin = charRoot.Position
		end
	end

	local now = os.clock()
	local reducedFlash = isReducedFlash()

	for _, entry in pairs(trackedNpcs) do
		local hp, maxHp, state = readNpcVitals(entry.model, entry.npcType, entry.profile)
		local windup = entry.model:GetAttribute("EnemyWindup") == true
		local distance = if origin then (entry.root.Position - origin).Magnitude else 999
		local visible = EnemyPresentationConfig.shouldShowHealthBar(
			entry.npcType,
			state,
			hp,
			maxHp,
			distance,
			windup
		)

		entry.billboard.Enabled = visible
		setDebugLabelSuppressed(entry, visible)

		if visible then
			-- Context Sub-Bar: windup (0 -> 1 over 1.0s) or UV stun (drains over 2.2s)
			if windup then
				local progress = math.clamp((now - entry.windupStartedAt) / WINDUP_DURATION, 0, 1)
				entry.subBarTrack.Visible = true
				entry.subBarFill.BackgroundColor3 = WINDUP_FILL_COLOR
				entry.subBarFill.Size = UDim2.fromScale(progress, 1)
			elseif state == "Stunned" then
				local stunnedUntil = readAttrNumber(entry.model, "MimicStunnedUntil", 0)
				local remaining = math.clamp((stunnedUntil - now) / STUN_DURATION, 0, 1)
				entry.subBarTrack.Visible = true
				entry.subBarFill.BackgroundColor3 = UITheme.Colors.UVViolet
				entry.subBarFill.Size = UDim2.fromScale(remaining, 1)
			else
				entry.subBarTrack.Visible = false
			end

			-- Gentle pulse on status pill during WINDUP! unless FNABKReducedFlash
			if entry.badgeFrame.Visible and entry.badgeLabel.Text == "WINDUP!" and not reducedFlash then
				local pulse = 0.5 + 0.5 * math.sin(now * 9)
				entry.badgeFrame.BackgroundTransparency = 0.1 + 0.35 * pulse
			else
				entry.badgeFrame.BackgroundTransparency = 0.2
			end
		end
	end
end)
