class_name RideTotals
extends RefCounted
## One local rider's running totals for the HUD (GAME_SDK 10.5): the work done, the kcal it stands
## for and the session's elapsed ride time. The GameHost keeps one per local rider and adds every
## game tick of the session's running time (the cool-down included) to it, on every role: the host
## and SOLO from the frame's measured power, a client from its own rider's telemetry. Paused time
## never counts, since the game clock stops then; a rider who stops pedaling while the others ride
## on keeps the clock running and adds no work. Pure: time is the caller's fixed steps, never the
## wall clock.
##
## Work: kJ = sum of measured power x dt / 1000 (negative power counts as 0), the same sum
## SessionStatsTracker keeps for the results rows. kcal: the food energy that work took at the
## usual 24 % gross efficiency, kcal = kJ / (4.184 x 0.24), about one kcal per kJ, shown as a
## whole number (kcal_from_kj). The results screen and the FIT file use the same conversion.
##
## A view only reads it: the HudLayer hands the local rider's to every game Control that defines
## set_ride_totals(totals: RideTotals), as it does with set_telemetry.

## Gross efficiency: the share of food energy a rider's legs turn into work at the cranks.
const GROSS_EFFICIENCY := 0.24
## Joules in one kcal, divided by 1000 (kJ per kcal).
const KJ_PER_KCAL := 4.184

## Work so far in joules.
var work_j: float = 0.0
## Ride time so far in game seconds.
var elapsed_s: float = 0.0
## Game ticks added so far.
var ticks: int = 0


## One game tick of `dt` seconds at `power_w` watts.
func add_tick(power_w: float, dt: float = Wl.SIM_DT) -> void:
	if dt <= 0.0:
		return
	var p := power_w if is_finite(power_w) else 0.0
	work_j += maxf(p, 0.0) * dt
	elapsed_s += dt
	ticks += 1


## Work so far in kJ.
func kj() -> float:
	return work_j / 1000.0


## kcal so far, a whole number (see the class doc).
func kcal() -> int:
	return kcal_from_kj(kj())


## The elapsed ride time as m:ss, or h:mm:ss from an hour on.
func elapsed_text() -> String:
	return clock_text(elapsed_s)


func reset() -> void:
	work_j = 0.0
	elapsed_s = 0.0
	ticks = 0


## {kj, kcal, elapsed_s} (reports and tests).
func to_dict() -> Dictionary:
	return {"kj": kj(), "kcal": kcal(), "elapsed_s": elapsed_s}


## The kcal `kj` of work stands for, unrounded.
static func kcal_exact(kj_value: float) -> float:
	return maxf(kj_value, 0.0) / (KJ_PER_KCAL * GROSS_EFFICIENCY)


## The kcal `kj` of work stands for, rounded to a whole number (0 for none).
static func kcal_from_kj(kj_value: float) -> int:
	if not is_finite(kj_value):
		return 0
	return roundi(kcal_exact(kj_value))


## A time counted up: whole seconds passed, as m:ss, or h:mm:ss from an hour on.
static func clock_text(seconds: float) -> String:
	var s := maxi(0, floori(seconds + 1e-6)) if is_finite(seconds) else 0
	var h := s / 3600
	var m := (s % 3600) / 60
	var sec := s % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, sec]
	return "%d:%02d" % [m, sec]
