--!strict
-- Client-side atmospheric lighting transitions across Day / Dusk / Night / Dawn.
-- Reads server-owned SurvivalPhase and Lighting.ClockTime; never toggles GlobalShadows.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

type MoodPreset = {
	brightness: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	density: number,
	haze: number,
	atmoColor: Color3,
	atmoDecay: Color3,
	tint: Color3,
	saturation: number,
	contrast: number,
	ccBrightness: number,
}

local DAWN: MoodPreset = {
	brightness = 2.0,
	ambient = Color3.fromRGB(58, 66, 82),
	outdoorAmbient = Color3.fromRGB(98, 106, 120),
	density = 0.34,
	haze = 1.6,
	atmoColor = Color3.fromRGB(210, 195, 175),
	atmoDecay = Color3.fromRGB(135, 125, 130),
	tint = Color3.fromRGB(252, 244, 232),
	saturation = -0.05,
	contrast = 0.04,
	ccBrightness = 0.0,
}

local DAY: MoodPreset = {
	brightness = 2.55,
	ambient = Color3.fromRGB(75, 86, 98),
	outdoorAmbient = Color3.fromRGB(125, 136, 146),
	density = 0.24,
	haze = 0.8,
	atmoColor = Color3.fromRGB(200, 215, 225),
	atmoDecay = Color3.fromRGB(115, 135, 155),
	tint = Color3.fromRGB(255, 255, 255),
	saturation = 0.0,
	contrast = 0.02,
	ccBrightness = 0.02,
}

local DUSK: MoodPreset = {
	brightness = 1.35,
	ambient = Color3.fromRGB(44, 42, 62),
	outdoorAmbient = Color3.fromRGB(78, 70, 88),
	density = 0.38,
	haze = 2.0,
	atmoColor = Color3.fromRGB(185, 135, 118),
	atmoDecay = Color3.fromRGB(95, 72, 92),
	tint = Color3.fromRGB(245, 222, 208),
	saturation = -0.1,
	contrast = 0.08,
	ccBrightness = -0.02,
}

local NIGHT: MoodPreset = {
	brightness = 0.65,
	ambient = Color3.fromRGB(24, 34, 52),
	outdoorAmbient = Color3.fromRGB(38, 52, 74),
	density = 0.46,
	haze = 2.6,
	atmoColor = Color3.fromRGB(45, 64, 92),
	atmoDecay = Color3.fromRGB(20, 30, 48),
	tint = Color3.fromRGB(210, 226, 248),
	saturation = -0.18,
	contrast = 0.12,
	ccBrightness = -0.05,
}

local function lerpNumber(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function blendPresets(a: MoodPreset, b: MoodPreset, alpha: number): MoodPreset
	local t = math.clamp(alpha, 0, 1)
	return {
		brightness = lerpNumber(a.brightness, b.brightness, t),
		ambient = a.ambient:Lerp(b.ambient, t),
		outdoorAmbient = a.outdoorAmbient:Lerp(b.outdoorAmbient, t),
		density = lerpNumber(a.density, b.density, t),
		haze = lerpNumber(a.haze, b.haze, t),
		atmoColor = a.atmoColor:Lerp(b.atmoColor, t),
		atmoDecay = a.atmoDecay:Lerp(b.atmoDecay, t),
		tint = a.tint:Lerp(b.tint, t),
		saturation = lerpNumber(a.saturation, b.saturation, t),
		contrast = lerpNumber(a.contrast, b.contrast, t),
		ccBrightness = lerpNumber(a.ccBrightness, b.ccBrightness, t),
	}
end

local function targetMood(phase: string, clockTime: number): MoodPreset
	if phase == "RescueWait" or phase == "Boarding" then
		return DAWN
	elseif phase == "SignalGrace" then
		return blendPresets(DAWN, DUSK, 0.35)
	end

	local hour = clockTime % 24
	if hour >= 5 and hour < 7.5 then
		return blendPresets(NIGHT, DAWN, (hour - 5) / 2.5)
	elseif hour >= 7.5 and hour < 9.5 then
		return blendPresets(DAWN, DAY, (hour - 7.5) / 2.0)
	elseif hour >= 9.5 and hour < 16.0 then
		return DAY
	elseif hour >= 16.0 and hour < 18.0 then
		return blendPresets(DAY, DUSK, (hour - 16.0) / 2.0)
	elseif hour >= 18.0 and hour < 20.0 then
		return blendPresets(DUSK, NIGHT, (hour - 18.0) / 2.0)
	else
		return NIGHT
	end
end

local function ensureAtmosphere(): Atmosphere
	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if existing then
		return existing
	end
	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Name = "FNABKAtmosphere"
	atmosphere.Offset = 0.25
	atmosphere.Parent = Lighting
	return atmosphere
end

local function ensureColorCorrection(): ColorCorrectionEffect
	local named = Lighting:FindFirstChild("FNABKCampusGrade") or Lighting:FindFirstChild("FNABKColorCorrection")
	if named and named:IsA("ColorCorrectionEffect") then
		named.Enabled = true
		return named
	end
	local existing = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	if existing then
		existing.Enabled = true
		return existing
	end
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "FNABKColorCorrection"
	cc.Enabled = true
	cc.Parent = Lighting
	return cc
end

local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local survivalPhase = roundState:WaitForChild("SurvivalPhase") :: StringValue
local atmosphere = ensureAtmosphere()
local colorCorrection = ensureColorCorrection()

local function applyInstant(mood: MoodPreset)
	Lighting.Brightness = mood.brightness
	Lighting.Ambient = mood.ambient
	Lighting.OutdoorAmbient = mood.outdoorAmbient
	atmosphere.Density = mood.density
	atmosphere.Haze = mood.haze
	atmosphere.Color = mood.atmoColor
	atmosphere.Decay = mood.atmoDecay
	colorCorrection.TintColor = mood.tint
	colorCorrection.Saturation = mood.saturation
	colorCorrection.Contrast = mood.contrast
	colorCorrection.Brightness = mood.ccBrightness
end

local current: MoodPreset = targetMood(survivalPhase.Value, Lighting.ClockTime)
applyInstant(current)

RunService.Heartbeat:Connect(function(dt: number)
	local desired = targetMood(survivalPhase.Value, Lighting.ClockTime)
	local alpha = 1 - math.exp(-math.min(dt, 0.25) * 2.5)
	current = blendPresets(current, desired, alpha)
	applyInstant(current)
end)
