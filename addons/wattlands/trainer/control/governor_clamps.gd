class_name GovernorClamps
extends RefCounted
## The trainer limits (BRIEF 4.6) as pure functions; the SafetyGovernor builds on these.
##   floor   = 50 W.
##   ceiling = the trainer's Supported Power Range max, rounded DOWN.
##   grade   = the trainer's Supported Inclination Range when it reports one, else the FTMS
##             encoding range of the Indoor Bike Simulation grade (sint16, 0.01 %).
## Applied ERG targets are whole watts: the target is rounded down, and limits compare that
## whole-watt value, so a target exactly at a limit is not "clamped".

const FLOOR_W := 50
const KICKR_MAX_W := 1800
## What Set Indoor Bike Simulation can encode for grade (sint16 in 0.01 % steps).
const GRADE_ENCODE_MIN := -327.68
const GRADE_ENCODE_MAX := 327.67
## The FTP range a governor accepts: the same 30-2000 W Settings clamps a profile into
## (WlSettings.PROFILE_RANGES), so a value from elsewhere (a host's session_start, a
## hand-edited file) can never set a rider's watt basis outside what the rider could enter.
const FTP_MIN_W := 30.0
const FTP_MAX_W := 2000.0


## True when `ftp_w` is a finite FTP inside FTP_MIN_W..FTP_MAX_W.
static func ftp_in_range(ftp_w: float) -> bool:
	return is_finite(ftp_w) and ftp_w >= FTP_MIN_W and ftp_w <= FTP_MAX_W


static func pct_to_w(pct: float, ftp_w: float) -> float:
	return pct * ftp_w / 100.0


static func w_to_pct(w: float, ftp_w: float) -> float:
	return 100.0 * w / maxf(ftp_w, 1.0)


## The ERG floor: 50 W.
static func floor_w() -> int:
	return FLOOR_W


## The trainer maximum, rounded down. trainer_max_w <= 0 (or not finite) means unknown: the
## KICKR CORE's 1800 W.
static func ceiling_w(trainer_max_w: float = KICKR_MAX_W) -> int:
	var c := (
		trainer_max_w if trainer_max_w > 0.0 and is_finite(trainer_max_w) else float(KICKR_MAX_W)
	)
	return int(floor(c + 1e-9))


## [min, max] SIM grade in %: `inclination_range` ({min_pct, max_pct}, TrainerDevice) inside the
## FTMS encoding range, or the encoding range alone when the trainer reports none.
static func grade_limits(inclination_range: Dictionary = {}) -> Array[float]:
	var lo := GRADE_ENCODE_MIN
	var hi := GRADE_ENCODE_MAX
	if inclination_range.has("min_pct") and inclination_range.has("max_pct"):
		var a := float(inclination_range["min_pct"])
		var b := float(inclination_range["max_pct"])
		if is_finite(a) and is_finite(b) and a <= b:
			lo = clampf(a, GRADE_ENCODE_MIN, GRADE_ENCODE_MAX)
			hi = clampf(b, GRADE_ENCODE_MIN, GRADE_ENCODE_MAX)
	var out: Array[float] = [lo, hi]
	return out


## Whole-watt value of a target (rounded down).
static func whole_w(w: float) -> int:
	return int(floor(w + 1e-9))


## The ERG limits alone: {"w": int, "clamped_by": Array[String]} with Wl.CLAMP_CEILING and/or
## Wl.CLAMP_FLOOR. The floor wins over the ceiling (a trainer reporting a maximum below 50 W).
static func clamp_absolute(target_w: float, trainer_max_w: float = KICKR_MAX_W) -> Dictionary:
	var clamped_by: Array[String] = []
	var w := whole_w(target_w)
	var ceil_w := ceiling_w(trainer_max_w)
	if w > ceil_w:
		w = ceil_w
		clamped_by.append(Wl.CLAMP_CEILING)
	if w < FLOOR_W:
		w = FLOOR_W
		clamped_by.append(Wl.CLAMP_FLOOR)
	return {"w": w, "clamped_by": clamped_by}
