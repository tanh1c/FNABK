local Curves = require(game.ReplicatedStorage.FNABKShared.AnimationCurves)

local function isFinite(n: number): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function approx(a: number, b: number, eps: number?): boolean
	local tol = eps or 1e-4
	return isFinite(a) and math.abs(a - b) <= tol
end

-- clamp01
assert(Curves.clamp01(-1) == 0)
assert(Curves.clamp01(0) == 0)
assert(Curves.clamp01(0.42) == 0.42)
assert(Curves.clamp01(1) == 1)
assert(Curves.clamp01(2.5) == 1)
assert(Curves.clamp01(0 / 0) == 0)

-- dampAlpha
for _, rate in { -5, 0, 1, 10, 60, 0 / 0 } do
	for _, dt in { -1, 0, 1 / 60, 0.05, 0.5, 10, 0 / 0 } do
		local a = Curves.dampAlpha(rate, dt)
		assert(isFinite(a) and a >= 0 and a <= 1, "dampAlpha out of [0, 1]")
	end
end
assert(Curves.dampAlpha(10, 0) == 0)
assert(Curves.dampAlpha(10, 0.05) > 0 and Curves.dampAlpha(10, 0.05) < 1)

-- Basic easings
for _, fn in { Curves.easeOutCubic, Curves.easeOutQuart, Curves.easeInOutSine, Curves.easeOutBack } do
	assert(approx(fn(0), 0), "easing at 0 must be 0")
	assert(approx(fn(1), 1), "easing at 1 must be 1")
	for i = 0, 20 do
		local v = fn(i / 20)
		assert(isFinite(v), "easing must return finite")
	end
end
assert(Curves.easeOutBack(0.5) > 1, "easeOutBack should overshoot past 1 mid-curve")

-- evalBatonCombo
do
	local w0, s0, f0 = Curves.evalBatonCombo(0)
	assert(approx(w0, 0) and approx(s0, 0) and approx(f0, 0))

	local w18, s18, f18 = Curves.evalBatonCombo(0.18)
	assert(approx(w18, 1) and approx(s18, 0) and approx(f18, 0))

	local w44, s44, f44 = Curves.evalBatonCombo(0.44)
	assert(approx(w44, 0) and approx(s44, 1) and approx(f44, 0.35))

	local w56, s56, f56 = Curves.evalBatonCombo(0.56)
	assert(approx(w56, 0) and s56 > 0.5 and approx(f56, 1.0, 0.05))

	local w1, s1, f1 = Curves.evalBatonCombo(1)
	assert(approx(w1, 0) and approx(s1, 0) and approx(f1, 0))

	for i = 0, 40 do
		local w, s, f = Curves.evalBatonCombo(i / 40)
		assert(isFinite(w) and isFinite(s) and isFinite(f))
	end
end

-- evalRecoil
do
	assert(approx(Curves.evalRecoil(0), 0))
	local peak = Curves.evalRecoil(0.14)
	assert(peak > 0.7 and approx(peak, 1.0))
	assert(approx(Curves.evalRecoil(1), 0))
	for i = 0, 40 do
		assert(isFinite(Curves.evalRecoil(i / 40)))
	end
end

-- evalReloadPhase
do
	local t0, m0, r0 = Curves.evalReloadPhase(0, 2.0)
	assert(approx(t0, 0) and approx(m0, 0) and approx(r0, 0))

	local tiltMid, magMid, rackMid = Curves.evalReloadPhase(0.8, 2.0) -- p = 0.40
	assert(tiltMid > 0.5 and magMid > 0.5 and approx(rackMid, 0))

	local tiltLate, magLate, rackLate = Curves.evalReloadPhase(1.52, 2.0) -- p = 0.76
	assert(tiltLate > 0.5 and approx(magLate, 0) and rackLate > 0.5)

	local t1, m1, r1 = Curves.evalReloadPhase(2.0, 2.0)
	assert(approx(t1, 0) and approx(m1, 0) and approx(r1, 0))

	local tz, mz, rz = Curves.evalReloadPhase(1, 0)
	assert(tz == 0 and mz == 0 and rz == 0)

	for i = 0, 40 do
		local t, m, r = Curves.evalReloadPhase(i / 40, 1)
		assert(isFinite(t) and t >= 0 and t <= 1)
		assert(isFinite(m) and m >= 0 and m <= 1)
		assert(isFinite(r) and r >= 0 and r <= 1)
	end
end

-- evalHitFlinch
do
	assert(approx(Curves.evalHitFlinch(0), 0))
	assert(approx(Curves.evalHitFlinch(0.18), 1))
	assert(approx(Curves.evalHitFlinch(1), 0))
	for i = 0, 20 do
		local v = Curves.evalHitFlinch(i / 20)
		assert(isFinite(v) and v >= 0 and v <= 1)
	end
end

-- evalAttackLunge
do
	local c0, s0 = Curves.evalAttackLunge(0)
	assert(approx(c0, 0) and approx(s0, 0))

	local c24, s24 = Curves.evalAttackLunge(0.24)
	assert(approx(c24, 1) and approx(s24, 0))

	local c52, s52 = Curves.evalAttackLunge(0.52)
	assert(approx(c52, 0) and approx(s52, 1))

	local c1, s1 = Curves.evalAttackLunge(1)
	assert(approx(c1, 0) and approx(s1, 0))

	for i = 0, 20 do
		local c, s = Curves.evalAttackLunge(i / 20)
		assert(isFinite(c) and isFinite(s))
	end
end

-- evalStrideWave
do
	local sw0, b0, sy0 = Curves.evalStrideWave(0)
	assert(approx(sw0, 0) and approx(b0, 0.5) and approx(sy0, 1))

	local swHalf, bHalf, syHalf = Curves.evalStrideWave(math.pi * 0.5)
	assert(approx(swHalf, 1) and approx(bHalf, -0.5) and approx(syHalf, 0))

	local swNan, bNan, syNan = Curves.evalStrideWave(0 / 0)
	assert(swNan == 0 and bNan == 0 and syNan == 0)
end

print("AnimationCurves checks passed")
