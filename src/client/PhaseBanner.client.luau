--!strict
-- Sprint 5 cinematic phase transition banner ("Bách Khoa Night Watch").
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local localPlayer = Players.LocalPlayer
local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))

local gui = UITheme.createScreenGui("FNABKPhaseBanner", 15)

local banner = Instance.new("CanvasGroup")
banner.Name = "PhaseBanner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0.20, 0)
banner.Size = UDim2.fromOffset(540, 72)
banner.GroupTransparency = 1
banner.Visible = false
UITheme.stylePanel(banner, UITheme.Colors.Surface)
UITheme.addCornerBrackets(banner, UITheme.Colors.AccentGlow, 10)
banner.Parent = gui

local function createAccentLine(name: string, yScale: number, anchorY: number): Frame
	local line = Instance.new("Frame")
	line.Name = name
	line.AnchorPoint = Vector2.new(0.5, anchorY)
	line.Position = UDim2.new(0.5, 0, yScale, 0)
	line.Size = UDim2.new(1, -28, 0, 2)
	line.BorderSizePixel = 0
	line.BackgroundColor3 = UITheme.Colors.AccentGlow
	line.ZIndex = 5

	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(0.2, 0),
		NumberSequenceKeypoint.new(0.8, 0),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	gradient.Parent = line

	line.Parent = banner
	return line
end

local topLine = createAccentLine("TopAccentLine", 0, 0)
local bottomLine = createAccentLine("BottomAccentLine", 1, 1)

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.BackgroundTransparency = 1
titleLabel.AnchorPoint = Vector2.new(0.5, 0)
titleLabel.Position = UDim2.new(0.5, 0, 0, 12)
titleLabel.Size = UDim2.new(1, -36, 0, 28)
titleLabel.Text = ""
titleLabel.ZIndex = 4
UITheme.styleText(titleLabel, 24, UITheme.Colors.TextPrimary)
titleLabel.Parent = banner

local subtitleLabel = Instance.new("TextLabel")
subtitleLabel.Name = "Subtitle"
subtitleLabel.BackgroundTransparency = 1
subtitleLabel.AnchorPoint = Vector2.new(0.5, 0)
subtitleLabel.Position = UDim2.new(0.5, 0, 0, 42)
subtitleLabel.Size = UDim2.new(1, -40, 0, 18)
subtitleLabel.Text = ""
subtitleLabel.ZIndex = 4
UITheme.styleText(subtitleLabel, 13, UITheme.Colors.TextMuted)
subtitleLabel.Parent = banner

type BannerSpec = {
	title: string,
	subtitle: string,
	color: Color3,
}

local function resolveBannerSpec(phase: string, day: number, isPreview: boolean): BannerSpec?
	if phase == "Night" then
		return {
			title = "NIGHTFALL  —  NIGHT " .. tostring(day),
			subtitle = "Seek shelter. Defend your active base.",
			color = UITheme.Colors.Danger,
		}
	elseif phase == "Day" and (day > 1 or isPreview) then
		local displayDay = if day > 1 then day else 2
		return {
			title = "DAWN  —  DAY " .. tostring(displayDay),
			subtitle = "Night survived. Scavenge supplies & repair rescue stations.",
			color = UITheme.Colors.AccentGlow,
		}
	elseif phase == "SignalGrace" then
		return {
			title = "SIGNAL DEADLINE",
			subtitle = "Transmit the Day 5 rescue signal before time expires.",
			color = UITheme.Colors.Warning,
		}
	elseif phase == "RescueWait" then
		return {
			title = "EXTRACTION INBOUND",
			subtitle = "Proceed to the Sports Field Helipad.",
			color = UITheme.Colors.AccentGlow,
		}
	elseif phase == "Boarding" then
		return {
			title = "HELICOPTER LANDED",
			subtitle = "Board at the Sports Field before departure.",
			color = UITheme.Colors.FoodGreen,
		}
	end
	return nil
end

local activeTween: Tween? = nil
local bannerGeneration = 0

local function cancelActiveTween()
	if activeTween then
		activeTween:Cancel()
		activeTween = nil
	end
end

local function showBanner(spec: BannerSpec)
	bannerGeneration += 1
	local currentGen = bannerGeneration
	cancelActiveTween()

	titleLabel.Text = string.upper(spec.title)
	subtitleLabel.Text = spec.subtitle
	topLine.BackgroundColor3 = spec.color
	bottomLine.BackgroundColor3 = spec.color
	UITheme.setBracketColor(banner, spec.color)

	local panelStroke = banner:FindFirstChild("PanelStroke")
	if panelStroke and panelStroke:IsA("UIStroke") then
		panelStroke.Color = spec.color
	end

	local reducedFlash = localPlayer:GetAttribute("FNABKReducedFlash") == true
	local fadeInTime = if reducedFlash then 0.14 else 0.30
	local holdTime = if reducedFlash then 1.50 else 2.20
	local fadeOutTime = if reducedFlash then 0.20 else 0.45
	local targetAlpha = if reducedFlash then 0.08 else 0

	banner.GroupTransparency = 1
	banner.Visible = true

	local fadeIn = TweenService:Create(
		banner,
		TweenInfo.new(fadeInTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ GroupTransparency = targetAlpha }
	)
	activeTween = fadeIn
	fadeIn:Play()

	fadeIn.Completed:Connect(function(playbackState: Enum.PlaybackState)
		if bannerGeneration ~= currentGen or playbackState ~= Enum.PlaybackState.Completed then
			return
		end
		task.delay(holdTime, function()
			if bannerGeneration ~= currentGen then
				return
			end
			local fadeOut = TweenService:Create(
				banner,
				TweenInfo.new(fadeOutTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ GroupTransparency = 1 }
			)
			activeTween = fadeOut
			fadeOut:Play()
			fadeOut.Completed:Connect(function(outState: Enum.PlaybackState)
				if bannerGeneration == currentGen and outState == Enum.PlaybackState.Completed then
					banner.Visible = false
					activeTween = nil
				end
			end)
		end)
	end)
end

local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local survivalPhase = roundState:WaitForChild("SurvivalPhase") :: StringValue
local survivalDay = roundState:WaitForChild("SurvivalDay") :: IntValue

local lastPhase = survivalPhase.Value
local lastDay = math.max(1, math.floor(survivalDay.Value))

local function onStateChanged()
	local phase = survivalPhase.Value
	local day = math.max(1, math.floor(survivalDay.Value))
	if phase == lastPhase and day == lastDay then
		return
	end
	lastPhase = phase
	lastDay = day

	local spec = resolveBannerSpec(phase, day, false)
	if spec then
		showBanner(spec)
	end
end

survivalPhase.Changed:Connect(onStateChanged)
survivalDay.Changed:Connect(onStateChanged)

localPlayer:GetAttributeChangedSignal("FNABKPreviewPhase"):Connect(function()
	local preview = localPlayer:GetAttribute("FNABKPreviewPhase")
	if typeof(preview) == "string" and preview ~= "" then
		localPlayer:SetAttribute("FNABKPreviewPhase", nil)
		local day = math.max(1, math.floor(survivalDay.Value))
		local spec = resolveBannerSpec(preview, day, true)
		if spec then
			showBanner(spec)
		end
	end
end)
