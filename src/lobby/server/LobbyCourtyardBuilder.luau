--!strict
-- Procedural, zero-upload native Part/Model builder for the HCMUT Gate 1 Night Watch Lobby Courtyard.
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local LobbyCourtyardBuilder = {}

export type PadRefs = {
	index: number,
	model: Model,
	platform: Part,
	ring: Part,
	prompt: ProximityPrompt,
	titleLabel: TextLabel,
	statusLabel: TextLabel,
}

export type CourtyardResult = {
	root: Model,
	pads: { PadRefs },
}

local COLORS = {
	Asphalt = Color3.fromRGB(28, 34, 42),
	Curb = Color3.fromRGB(58, 68, 82),
	Pillar = Color3.fromRGB(40, 52, 68),
	ArchBeam = Color3.fromRGB(24, 34, 48),
	AccentTeal = Color3.fromRGB(34, 193, 168),
	AccentGlow = Color3.fromRGB(96, 232, 208),
	WarmLamp = Color3.fromRGB(245, 210, 145),
	TextPrimary = Color3.fromRGB(241, 245, 247),
	TextMuted = Color3.fromRGB(198, 222, 218),
	SurfaceDeep = Color3.fromRGB(11, 22, 34),
}

local function makePart(props: {
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	canCollide: boolean?,
	parent: Instance,
}): Part
	local part = Instance.new("Part")
	part.Name = props.name
	part.Size = props.size
	part.CFrame = props.cframe
	part.Color = props.color
	part.Material = props.material or Enum.Material.SmoothPlastic
	part.Transparency = props.transparency or 0
	part.Anchored = true
	part.CanCollide = if props.canCollide ~= nil then props.canCollide else true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = props.parent
	return part
end

local function configureNightWatchLighting()
	Lighting.ClockTime = 20.5
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(96, 118, 146)
	Lighting.OutdoorAmbient = Color3.fromRGB(114, 138, 168)
	Lighting.FogColor = Color3.fromRGB(18, 30, 44)
	Lighting.FogStart = 140
	Lighting.FogEnd = 420
end

local function createSurfaceSign(
	parent: BasePart,
	face: Enum.NormalId,
	titleText: string,
	subtitleText: string,
	titleColor: Color3
)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 32
	gui.Parent = parent

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = COLORS.SurfaceDeep
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(0.94, 0.56)
	title.Position = UDim2.fromScale(0.03, 0.06)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.Text = titleText
	title.TextColor3 = titleColor
	title.TextScaled = true
	title.Parent = bg

	local subtitle = Instance.new("TextLabel")
	subtitle.Size = UDim2.fromScale(0.94, 0.30)
	subtitle.Position = UDim2.fromScale(0.03, 0.64)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Enum.Font.GothamMedium
	subtitle.Text = subtitleText
	subtitle.TextColor3 = COLORS.TextMuted
	subtitle.TextScaled = true
	subtitle.Parent = bg
end

local function buildGateArch(root: Model)
	local arch = Instance.new("Model")
	arch.Name = "Gate1Arch"
	arch.Parent = root

	local leftPillar = makePart({
		name = "LeftPillar",
		size = Vector3.new(4, 18, 4),
		cframe = CFrame.new(-16, 9, -42),
		color = COLORS.Pillar,
		material = Enum.Material.Concrete,
		parent = arch,
	})
	local rightPillar = makePart({
		name = "RightPillar",
		size = Vector3.new(4, 18, 4),
		cframe = CFrame.new(16, 9, -42),
		color = COLORS.Pillar,
		material = Enum.Material.Concrete,
		parent = arch,
	})
	makePart({
		name = "HeaderBeam",
		size = Vector3.new(38, 4, 4.5),
		cframe = CFrame.new(0, 19, -42),
		color = COLORS.ArchBeam,
		material = Enum.Material.Metal,
		parent = arch,
	})
	makePart({
		name = "AccentStrip",
		size = Vector3.new(36, 0.5, 4.7),
		cframe = CFrame.new(0, 16.9, -42),
		color = COLORS.AccentTeal,
		material = Enum.Material.Neon,
		parent = arch,
	})

	local signBoard = makePart({
		name = "GateSignBoard",
		size = Vector3.new(26, 3.2, 0.6),
		cframe = CFrame.new(0, 19.1, -39.6),
		color = COLORS.SurfaceDeep,
		material = Enum.Material.SmoothPlastic,
		parent = arch,
	})
	createSurfaceSign(
		signBoard,
		Enum.NormalId.Front,
		"HCMUT GATE 1 — NIGHT WATCH",
		"SQUAD STAGING COURTYARD",
		COLORS.AccentGlow
	)

	for _, pillar in ipairs({ leftPillar, rightPillar }) do
		local light = Instance.new("PointLight")
		light.Color = COLORS.WarmLamp
		light.Brightness = 1.4
		light.Range = 36
		light.Parent = pillar
	end
end

local function buildBriefingBoard(root: Model)
	local boardModel = Instance.new("Model")
	boardModel.Name = "BriefingBoard"
	boardModel.Parent = root

	makePart({
		name = "LeftPost",
		size = Vector3.new(0.8, 7, 0.8),
		cframe = CFrame.new(-26, 3.5, -14) * CFrame.Angles(0, math.rad(35), 0),
		color = COLORS.Curb,
		material = Enum.Material.Metal,
		parent = boardModel,
	})
	makePart({
		name = "RightPost",
		size = Vector3.new(0.8, 7, 0.8),
		cframe = CFrame.new(-20.5, 3.5, -17.8) * CFrame.Angles(0, math.rad(35), 0),
		color = COLORS.Curb,
		material = Enum.Material.Metal,
		parent = boardModel,
	})
	local panel = makePart({
		name = "DisplayPanel",
		size = Vector3.new(10, 5.5, 0.6),
		cframe = CFrame.new(-23.25, 5.2, -15.9) * CFrame.Angles(0, math.rad(35), 0),
		color = COLORS.SurfaceDeep,
		material = Enum.Material.SmoothPlastic,
		parent = boardModel,
	})
	createSurfaceSign(
		panel,
		Enum.NormalId.Front,
		"MISSION BRIEFING",
		"FORM A 1-4 PLAYER SQUAD AT THE PADS OR PRESS [L]",
		COLORS.TextPrimary
	)
end

local function buildSpawnPads(root: Model)
	local spawnsFolder = Instance.new("Folder")
	spawnsFolder.Name = "SpawnPads"
	spawnsFolder.Parent = root

	local spawnPositions = {
		Vector3.new(-15, 0.5, 24),
		Vector3.new(-5, 0.5, 24),
		Vector3.new(5, 0.5, 24),
		Vector3.new(15, 0.5, 24),
		Vector3.new(-10, 0.5, 34),
		Vector3.new(10, 0.5, 34),
	}

	for index, pos in ipairs(spawnPositions) do
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "CourtyardSpawn" .. tostring(index)
		spawn.Size = Vector3.new(6, 1, 6)
		spawn.Position = pos
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Color = COLORS.Curb
		spawn.Material = Enum.Material.Concrete
		spawn.TopSurface = Enum.SurfaceType.Smooth
		spawn.Parent = spawnsFolder
	end
end

local function buildLampPosts(root: Model)
	local lampsFolder = Instance.new("Folder")
	lampsFolder.Name = "LampPosts"
	lampsFolder.Parent = root

	local positions = {
		Vector3.new(-32, 0, -24),
		Vector3.new(32, 0, -24),
		Vector3.new(-32, 0, 12),
		Vector3.new(32, 0, 12),
	}
	for index, basePos in ipairs(positions) do
		makePart({
			name = "LampPole_" .. tostring(index),
			size = Vector3.new(0.7, 12, 0.7),
			cframe = CFrame.new(basePos + Vector3.new(0, 6, 0)),
			color = COLORS.Curb,
			material = Enum.Material.Metal,
			parent = lampsFolder,
		})
		local head = makePart({
			name = "LampHead_" .. tostring(index),
			size = Vector3.new(1.8, 0.6, 1.8),
			cframe = CFrame.new(basePos + Vector3.new(0, 12.2, 0)),
			color = COLORS.WarmLamp,
			material = Enum.Material.Neon,
			parent = lampsFolder,
		})
		local light = Instance.new("PointLight")
		light.Color = COLORS.WarmLamp
		light.Brightness = 1.2
		light.Range = 34
		light.Parent = head
	end
end

local function createPadBillboard(adornPart: BasePart, padIndex: number): (TextLabel, TextLabel)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "PadStatusBillboard"
	billboard.Adornee = adornPart
	billboard.Size = UDim2.fromOffset(220, 74)
	billboard.StudsOffset = Vector3.new(0, 4.8, 0)
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 75
	billboard.Parent = adornPart

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = COLORS.SurfaceDeep
	frame.BackgroundTransparency = 0.15
	frame.BorderSizePixel = 0
	frame.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.AccentTeal
	stroke.Thickness = 1.5
	stroke.Transparency = 0.25
	stroke.Parent = frame

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Size = UDim2.fromScale(0.92, 0.48)
	titleLabel.Position = UDim2.fromScale(0.04, 0.06)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.Text = "DEPARTURE PAD " .. tostring(padIndex)
	titleLabel.TextColor3 = COLORS.AccentGlow
	titleLabel.TextScaled = true
	titleLabel.Parent = frame

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusLabel"
	statusLabel.Size = UDim2.fromScale(0.92, 0.38)
	statusLabel.Position = UDim2.fromScale(0.04, 0.56)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.GothamMedium
	statusLabel.Text = "OPEN (0/4)"
	statusLabel.TextColor3 = COLORS.TextPrimary
	statusLabel.TextScaled = true
	statusLabel.Parent = frame

	return titleLabel, statusLabel
end

local function buildSquadPad(padsFolder: Folder, padIndex: number, totalPads: number): PadRefs
	local spacing = 15
	local startX = -((totalPads - 1) * spacing) / 2
	local x = startX + (padIndex - 1) * spacing
	local z = -12

	local padModel = Instance.new("Model")
	padModel.Name = "Pad" .. tostring(padIndex)
	padModel.Parent = padsFolder

	local platform = makePart({
		name = "Platform",
		size = Vector3.new(9, 0.6, 9),
		cframe = CFrame.new(x, 0.3, z),
		color = COLORS.ArchBeam,
		material = Enum.Material.SmoothPlastic,
		parent = padModel,
	})

	local ring = makePart({
		name = "GlowRing",
		size = Vector3.new(8.2, 0.2, 8.2),
		cframe = CFrame.new(x, 0.62, z),
		color = COLORS.AccentTeal,
		material = Enum.Material.Neon,
		canCollide = false,
		parent = padModel,
	})

	local light = Instance.new("PointLight")
	light.Name = "PadLight"
	light.Color = COLORS.AccentTeal
	light.Brightness = 1.3
	light.Range = 18
	light.Parent = ring

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SquadPadPrompt"
	prompt.ActionText = "Join / Leave Squad Pad"
	prompt.ObjectText = "Departure Pad " .. tostring(padIndex)
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = platform

	local titleLabel, statusLabel = createPadBillboard(platform, padIndex)

	return {
		index = padIndex,
		model = padModel,
		platform = platform,
		ring = ring,
		prompt = prompt,
		titleLabel = titleLabel,
		statusLabel = statusLabel,
	}
end

local function collectExistingPads(root: Model, padCount: number): { PadRefs }
	local pads: { PadRefs } = {}
	local padsFolder = root:FindFirstChild("SquadPads")
	if not padsFolder then
		return pads
	end
	for i = 1, padCount do
		local padModel = padsFolder:FindFirstChild("Pad" .. tostring(i))
		if padModel and padModel:IsA("Model") then
			local platform = padModel:FindFirstChild("Platform")
			local ring = padModel:FindFirstChild("GlowRing")
			if platform and platform:IsA("Part") and ring and ring:IsA("Part") then
				local prompt = platform:FindFirstChild("SquadPadPrompt")
				local billboard = platform:FindFirstChild("PadStatusBillboard")
				local frame = if billboard then billboard:FindFirstChildOfClass("Frame") else nil
				local titleLabel = if frame then frame:FindFirstChild("TitleLabel") else nil
				local statusLabel = if frame then frame:FindFirstChild("StatusLabel") else nil
				if
					prompt
					and prompt:IsA("ProximityPrompt")
					and titleLabel
					and titleLabel:IsA("TextLabel")
					and statusLabel
					and statusLabel:IsA("TextLabel")
				then
					table.insert(pads, {
						index = i,
						model = padModel,
						platform = platform,
						ring = ring,
						prompt = prompt,
						titleLabel = titleLabel,
						statusLabel = statusLabel,
					})
				end
			end
		end
	end
	return pads
end

function LobbyCourtyardBuilder.Build(padCount: number?): CourtyardResult
	local count = math.max(1, padCount or 4)
	configureNightWatchLighting()

	local existing = Workspace:FindFirstChild("FNABK_LobbyCourtyard")
	if existing and existing:IsA("Model") then
		local existingPads = collectExistingPads(existing, count)
		if #existingPads == count then
			return {
				root = existing,
				pads = existingPads,
			}
		end
	end

	local root = Instance.new("Model")
	root.Name = "FNABK_LobbyCourtyard"
	root.Parent = Workspace

	-- Asphalt plaza + perimeter curbs
	makePart({
		name = "AsphaltPlaza",
		size = Vector3.new(96, 2, 96),
		cframe = CFrame.new(0, -1, 0),
		color = COLORS.Asphalt,
		material = Enum.Material.Asphalt,
		parent = root,
	})
	makePart({
		name = "NorthCurb",
		size = Vector3.new(96, 1.5, 2),
		cframe = CFrame.new(0, 0.75, -47),
		color = COLORS.Curb,
		material = Enum.Material.Concrete,
		parent = root,
	})
	makePart({
		name = "SouthCurb",
		size = Vector3.new(96, 1.5, 2),
		cframe = CFrame.new(0, 0.75, 47),
		color = COLORS.Curb,
		material = Enum.Material.Concrete,
		parent = root,
	})
	makePart({
		name = "WestCurb",
		size = Vector3.new(2, 1.5, 92),
		cframe = CFrame.new(-47, 0.75, 0),
		color = COLORS.Curb,
		material = Enum.Material.Concrete,
		parent = root,
	})
	makePart({
		name = "EastCurb",
		size = Vector3.new(2, 1.5, 92),
		cframe = CFrame.new(47, 0.75, 0),
		color = COLORS.Curb,
		material = Enum.Material.Concrete,
		parent = root,
	})

	buildGateArch(root)
	buildBriefingBoard(root)
	buildSpawnPads(root)
	buildLampPosts(root)

	local padsFolder = Instance.new("Folder")
	padsFolder.Name = "SquadPads"
	padsFolder.Parent = root

	local pads: { PadRefs } = {}
	for i = 1, count do
		table.insert(pads, buildSquadPad(padsFolder, i, count))
	end

	return {
		root = root,
		pads = pads,
	}
end

return LobbyCourtyardBuilder
