--!strict
-- SURV-12 client performance & telemetry overlay (F3 toggle, Shift+F3 15s benchmark).
-- Zero-cost when hidden and not benchmarking; all telemetry is local-only.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))

local RING_SIZE = 120
local UI_REFRESH_INTERVAL = 0.25
local ENEMY_SCAN_INTERVAL = 0.5
local BENCHMARK_DURATION = 15

local COLOR_GOOD = Color3.fromRGB(140, 220, 180)
local ENEMY_NAMES: { [string]: boolean } = {
	Mimic = true,
	ListeningCreature = true,
	PatrolMachine = true,
	AmbushCreature = true,
}

local gui = UITheme.createScreenGui("FNABKPerfOverlay", 25)

local panel = Instance.new("Frame")
panel.Name = "PerfCard"
panel.AnchorPoint = Vector2.new(1, 0)
panel.Position = UDim2.new(1, -12, 0, 170)
panel.Size = UDim2.fromOffset(252, 184)
panel.Visible = false
UITheme.stylePanel(panel, UITheme.Colors.Surface, 8)
UITheme.addCornerBrackets(panel, UITheme.Colors.Accent, 7)
panel.Parent = gui

local headerLabel = Instance.new("TextLabel")
headerLabel.Name = "Header"
headerLabel.Position = UDim2.fromOffset(0, 0)
headerLabel.Size = UDim2.new(1, -88, 0, 22)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "PERF [F3]"
headerLabel.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(headerLabel, 13, UITheme.Colors.AccentGlow)
headerLabel.Parent = panel

local benchButton = UITheme.createButton(
	panel,
	"BenchButton",
	"BENCH 15s",
	UDim2.fromOffset(82, 22),
	UDim2.new(1, 0, 0, 0),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)
UITheme.styleText(benchButton, 11, UITheme.Colors.TextPrimary)

local function makeRow(name: string, yOffset: number, height: number, maxSize: number, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = UDim2.fromOffset(0, yOffset)
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Text = "--"
	label.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(label, maxSize, color)
	label.Parent = panel
	return label
end

local fpsLabel = makeRow("LiveFPS", 26, 22, 16, COLOR_GOOD)
local statsLabel = makeRow("RollingStats", 50, 18, 12, UITheme.Colors.TextPrimary)
local worldLabel = makeRow("WorldCounts", 72, 18, 12, UITheme.Colors.TextMuted)
local memLabel = makeRow("MemoryUsage", 94, 18, 12, UITheme.Colors.TextMuted)
local roundLabel = makeRow("RoundInfo", 116, 18, 12, UITheme.Colors.TextMuted)
local benchLabel = makeRow("BenchStatus", 138, 28, 11, UITheme.Colors.Accent)
benchLabel.Text = "Shift+F3: 15s SURV-12 benchmark"

local ringSamples: { number } = table.create(RING_SIZE, 0)
local ringIndex = 0
local ringCount = 0

local uiTimer = 0
local enemyTimer = ENEMY_SCAN_INTERVAL
local cachedEnemies = 0
local lastLiveDt = 1 / 60

local benchActive = false
local benchElapsed = 0
local benchSamples: { number } = {}

local function getFpsColor(fps: number): Color3
	if fps >= 45 then
		return COLOR_GOOD
	elseif fps >= 30 then
		return UITheme.Colors.Warning
	end
	return UITheme.Colors.Danger
end

local function computeMetrics(samples: { number }, count: number): (number, number, number, number)
	if count <= 0 then
		return 0, 0, 0, 0
	end
	local sorted = table.create(count, 0)
	local sumDt = 0
	for i = 1, count do
		local dt = samples[i]
		sorted[i] = dt
		sumDt += dt
	end
	table.sort(sorted)

	local avgFps = if sumDt > 0 then count / sumDt else 0
	local p95Idx = math.clamp(math.ceil(count * 0.95), 1, count)
	local p95Dt = sorted[p95Idx]
	local maxDt = sorted[count]
	local p5Fps = if p95Dt > 0 then 1 / p95Dt else 0
	local minFps = if maxDt > 0 then 1 / maxDt else 0
	local maxFrameMs = maxDt * 1000
	return avgFps, p5Fps, minFps, maxFrameMs
end

local ENEMY_TYPES: { [string]: boolean } = {
	Mimic = true,
	Creature = true,
	Machine = true,
}

local function countEnemiesInContainer(container: Instance?): number
	if not container then
		return 0
	end
	local count = 0
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Model") then
			local npcType = child:GetAttribute("NPCType")
			local isEnemy = (typeof(npcType) == "string" and ENEMY_TYPES[npcType] == true)
				or ENEMY_NAMES[child.Name] == true
			if isEnemy then
				local enemyState = child:GetAttribute("EnemyState")
				local mimicState = child:GetAttribute("MimicState")
				if enemyState ~= "Defeated" and mimicState ~= "Defeated" then
					count += 1
				end
			end
		end
	end
	return count
end

local function countActiveEnemies(): number
	local total = 0
	local graybox = Workspace:FindFirstChild("FNABKGraybox")
	if graybox then
		total += countEnemiesInContainer(graybox)
		total += countEnemiesInContainer(graybox:FindFirstChild("WaveAttackers"))
	end
	local waveTest = Workspace:FindFirstChild("WaveTest")
	if waveTest then
		total += countEnemiesInContainer(waveTest:FindFirstChild("WaveAttackers"))
	end
	return total
end

local function countFxParts(): number
	local total = 0
	local enemyFx = Workspace:FindFirstChild("FNABKClientEnemyFX")
	if enemyFx then
		total += #enemyFx:GetChildren()
	end
	local vfx = Workspace:FindFirstChild("FNABKVFX")
	if vfx then
		total += #vfx:GetChildren()
	end
	return total
end

local function getMemoryMb(): number
	local ok, result = pcall(function()
		return Stats:GetTotalMemoryUsageMb()
	end)
	if ok and typeof(result) == "number" then
		return result
	end
	return 0
end

local function getDayPhaseString(): string
	local roundState = ReplicatedStorage:FindFirstChild("FNABKRoundState")
	if not roundState then
		return "Lobby"
	end
	local dayVal = roundState:FindFirstChild("SurvivalDay")
	local phaseVal = roundState:FindFirstChild("SurvivalPhase")
	local dayNum = if dayVal and dayVal:IsA("IntValue") then dayVal.Value else 1
	local phaseName = if phaseVal and phaseVal:IsA("StringValue") then phaseVal.Value else "Unknown"
	return string.format("D%d/%s", dayNum, phaseName)
end

local function startBenchmark()
	panel.Visible = true
	benchActive = true
	benchElapsed = 0
	table.clear(benchSamples)
	benchButton.Text = string.format("%ds...", BENCHMARK_DURATION)
	benchLabel.TextColor3 = UITheme.Colors.Warning
	benchLabel.Text = string.format("Benchmarking: %ds left", BENCHMARK_DURATION)
end

local function finishBenchmark()
	benchActive = false
	benchButton.Text = "BENCH 15s"

	local avgFps, p5Fps, minFps, maxFrameMs = computeMetrics(benchSamples, #benchSamples)
	local memMb = getMemoryMb()
	local enemies = countActiveEnemies()
	local players = #Players:GetPlayers()
	local phase = getDayPhaseString()
	local targetPass = avgFps >= 30 and p5Fps >= 24

	print(
		string.format(
			"[FNABK][Perf][SURV-12] 15s Benchmark | Players=%d Phase=%s Enemies=%d | Avg=%.1f FPS | P5=%.1f FPS | Min=%.1f FPS | MaxFrame=%.1f ms | Mem=%.1f MB | Target>=30FPS=%s",
			players,
			phase,
			enemies,
			avgFps,
			p5Fps,
			minFps,
			maxFrameMs,
			memMb,
			if targetPass then "PASS" else "FAIL"
		)
	)

	benchLabel.TextColor3 = if targetPass then COLOR_GOOD else UITheme.Colors.Danger
	benchLabel.Text = string.format(
		"SURV-12 %s | Avg %.1f P5 %.1f",
		if targetPass then "PASS" else "FAIL",
		avgFps,
		p5Fps
	)
end

benchButton.Activated:Connect(startBenchmark)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F3 then
		local shiftHeld = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		if shiftHeld then
			startBenchmark()
		else
			panel.Visible = not panel.Visible
			if panel.Visible then
				uiTimer = UI_REFRESH_INTERVAL
				enemyTimer = ENEMY_SCAN_INTERVAL
			end
		end
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	if not panel.Visible and not benchActive then
		return
	end

	local clampedDt = math.max(dt, 0.0001)
	lastLiveDt = clampedDt

	ringIndex = (ringIndex % RING_SIZE) + 1
	ringSamples[ringIndex] = clampedDt
	if ringCount < RING_SIZE then
		ringCount += 1
	end

	if benchActive then
		table.insert(benchSamples, clampedDt)
		benchElapsed += dt
		if benchElapsed >= BENCHMARK_DURATION then
			finishBenchmark()
		end
	end

	if not panel.Visible then
		return
	end

	enemyTimer += dt
	if enemyTimer >= ENEMY_SCAN_INTERVAL then
		enemyTimer = 0
		cachedEnemies = countActiveEnemies()
	end

	uiTimer += dt
	if uiTimer < UI_REFRESH_INTERVAL then
		return
	end
	uiTimer = 0

	local liveFps = 1 / lastLiveDt
	fpsLabel.TextColor3 = getFpsColor(liveFps)
	fpsLabel.Text = string.format("FPS: %.0f  (%.1f ms)", liveFps, lastLiveDt * 1000)

	local avgFps, p5Fps, minFps = computeMetrics(ringSamples, ringCount)
	statsLabel.Text = string.format("Avg %.0f  |  P5 %.0f  |  Min %.0f", avgFps, p5Fps, minFps)

	local fxCount = countFxParts()
	worldLabel.Text = string.format("Enemies: %d  |  FX Parts: %d", cachedEnemies, fxCount)

	local memMb = getMemoryMb()
	memLabel.Text = string.format("Client Mem: %.1f MB", memMb)

	local phaseStr = getDayPhaseString()
	local playerCount = #Players:GetPlayers()
	roundLabel.Text = string.format("Phase: %s  |  Players: %d", phaseStr, playerCount)

	if benchActive then
		local remaining = math.max(0, math.ceil(BENCHMARK_DURATION - benchElapsed))
		benchButton.Text = string.format("%ds...", remaining)
		benchLabel.Text = string.format("Benchmarking: %ds left", remaining)
	end
end)
