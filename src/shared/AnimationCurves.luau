--!strict
-- Pure Luau procedural animation easing and curve evaluation utilities.
-- Zero Roblox service calls so headless Lune tests can require this module directly.

local AnimationCurves = {}

local DEFAULT_OVERSHOOT = 1.70158

function AnimationCurves.clamp01(x: number): number
	if x ~= x then
		return 0
	end
	if x <= 0 then
		return 0
	elseif x >= 1 then
		return 1
	end
	return x
end

function AnimationCurves.dampAlpha(rate: number, dt: number): number
	if rate ~= rate or rate <= 0 or dt ~= dt or dt <= 0 then
		return 0
	end
	local clampedDt = math.min(dt, 0.1)
	return AnimationCurves.clamp01(1 - math.exp(-clampedDt * rate))
end

function AnimationCurves.easeOutCubic(t: number): number
	local u = 1 - AnimationCurves.clamp01(t)
	return 1 - u * u * u
end

function AnimationCurves.easeOutQuart(t: number): number
	local u = 1 - AnimationCurves.clamp01(t)
	local u2 = u * u
	return 1 - u2 * u2
end

function AnimationCurves.easeInOutSine(t: number): number
	local c = AnimationCurves.clamp01(t)
	return 0.5 * (1 - math.cos(math.pi * c))
end

function AnimationCurves.easeOutBack(t: number, overshoot: number?): number
	local c1 = if overshoot ~= nil and overshoot == overshoot then overshoot else DEFAULT_OVERSHOOT
	local c3 = c1 + 1
	local u = AnimationCurves.clamp01(t) - 1
	return 1 + c3 * (u * u * u) + c1 * (u * u)
end

function AnimationCurves.evalBatonCombo(progress: number): (number, number, number)
	local p = AnimationCurves.clamp01(progress)
	if p <= 0.18 then
		local t = p / 0.18
		return AnimationCurves.easeOutCubic(t), 0, 0
	elseif p <= 0.44 then
		local t = (p - 0.18) / (0.44 - 0.18)
		local windup = 1 - AnimationCurves.easeOutCubic(t)
		local strike = AnimationCurves.easeOutQuart(t)
		local followThrough = 0.35 * AnimationCurves.easeInOutSine(t)
		return windup, strike, followThrough
	else
		local t = (p - 0.44) / (1 - 0.44)
		local strike = 1 - AnimationCurves.easeInOutSine(t)
		-- Smooth bell peaking at 1.0 near p = 0.56 (t ~= 0.2143) then settling to 0 at p = 1.0.
		local peakT = (0.56 - 0.44) / (1 - 0.44)
		local followThrough: number
		if t <= peakT then
			followThrough = 0.35 + 0.65 * AnimationCurves.easeInOutSine(t / peakT)
		else
			followThrough = 1 - AnimationCurves.easeInOutSine((t - peakT) / (1 - peakT))
		end
		return 0, strike, followThrough
	end
end

function AnimationCurves.evalRecoil(progress: number): number
	local p = AnimationCurves.clamp01(progress)
	if p <= 0 or p >= 1 then
		return 0
	end
	if p <= 0.14 then
		return AnimationCurves.easeOutCubic(p / 0.14)
	end
	local t = (p - 0.14) / (1 - 0.14)
	return math.exp(-3.2 * t) * math.cos(t * math.pi * 1.5) * (1 - t)
end

function AnimationCurves.evalReloadPhase(cycleTime: number, duration: number): (number, number, number)
	if cycleTime ~= cycleTime or duration ~= duration or duration <= 0 then
		return 0, 0, 0
	end
	local p = AnimationCurves.clamp01(cycleTime / duration)

	local tiltAlpha: number
	if p < 0.18 then
		tiltAlpha = AnimationCurves.easeInOutSine(p / 0.18)
	elseif p <= 0.82 then
		tiltAlpha = 1
	else
		tiltAlpha = 1 - AnimationCurves.easeInOutSine((p - 0.82) / 0.18)
	end

	local magSwap: number
	if p <= 0.15 or p >= 0.68 then
		magSwap = 0
	elseif p < 0.40 then
		magSwap = AnimationCurves.easeOutCubic((p - 0.15) / 0.25)
	else
		magSwap = 1 - AnimationCurves.easeInOutSine((p - 0.40) / 0.28)
	end

	local rackSnap: number
	if p <= 0.62 or p >= 0.95 then
		rackSnap = 0
	elseif p < 0.76 then
		rackSnap = AnimationCurves.easeOutQuart((p - 0.62) / 0.14)
	else
		rackSnap = 1 - AnimationCurves.easeInOutSine((p - 0.76) / 0.19)
	end

	return tiltAlpha, magSwap, rackSnap
end

function AnimationCurves.evalHitFlinch(progress: number): number
	local p = AnimationCurves.clamp01(progress)
	if p <= 0.18 then
		return AnimationCurves.easeOutQuart(p / 0.18)
	end
	return 1 - AnimationCurves.easeInOutSine((p - 0.18) / (1 - 0.18))
end

function AnimationCurves.evalAttackLunge(progress: number): (number, number)
	local p = AnimationCurves.clamp01(progress)
	if p <= 0.24 then
		return AnimationCurves.easeOutCubic(p / 0.24), 0
	elseif p <= 0.52 then
		local t = (p - 0.24) / (0.52 - 0.24)
		return 1 - AnimationCurves.easeOutCubic(t), AnimationCurves.easeOutQuart(t)
	end
	local t = (p - 0.52) / (1 - 0.52)
	return 0, 1 - AnimationCurves.easeInOutSine(t)
end

function AnimationCurves.evalStrideWave(phase: number): (number, number, number)
	if phase ~= phase then
		return 0, 0, 0
	end
	local swing = math.sin(phase)
	local bob = math.abs(math.cos(phase)) - 0.5
	local sway = math.cos(phase)
	return swing, bob, sway
end

return table.freeze(AnimationCurves)
