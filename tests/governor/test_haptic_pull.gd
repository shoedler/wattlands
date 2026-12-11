extends "res://tests/governor/gov_test_base.gd"
## BRIEF 4.6.6 haptic pull: `haptic_pull` % FTP x the rider's haptic intensity on top of the
## ERG target for the duration asked (0: until the phase ends), then back at once. The target
## with the pull stays inside [50 W, trainer max]. ERG only (never a mode switch); off in panic,
## while paused and for opted-out riders. No cap on its size or length and no cooldown.

const PULL := SafetyGovernor.CLAMP_PULL


## A rider at 100% FTP (200 W, steady) in a 290 s ERG phase.
func _erg_rig(params: Dictionary = {}, pct: float = 100.0, dur: float = 290.0) -> Rig:
	var p := {"haptic_intensity": 1.0}
	p.merge(params, true)
	var rig := make_rig(p, follower())
	rig.start([erg(Wl.WORK, pct, dur)])
	rig.run(15.0)
	return rig


func _pull(rig: Rig, pct: float, dur: float = 2.0) -> Dictionary:
	return rig.directive({"haptic_pull": pct, "duration_s": dur, "reason": "tug"})


func test_pull_adds_pct_ftp_at_once() -> void:
	var rig := _erg_rig()
	assert_eq(rig.applied_w(), 200)
	var rec := _pull(rig, 20.0)
	assert_false(rec["refused"])
	assert_eq(int(rec["applied"]["haptic_pull_w"]), 40)
	assert_almost_eq(float(rec["applied"]["haptic_pull_pct"]), 20.0, 1e-9)
	assert_eq(int(rec["applied"]["target_with_pull_w"]), 240)
	assert_eq(rec["clamped_by"], [] as Array[String], "nothing bites at full intensity")
	rig.step()
	assert_eq(rig.applied_w(), 240, "+40 W in one tick: exempt from the 30 W/s slew")
	assert_true(rig.s()["haptic_pull_active"])
	assert_eq(int(rig.s()["haptic_pull_w"]), 40)
	assert_has(rig.s()["clamped_by"], PULL, "the trace and telemetry see the pull")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_SLEW)
	assert_eq(int(rig.s()["governed_target_w"]), 200, "the governed target stays the plan's")


func test_intensity_scales_the_pull() -> void:
	var rig := _erg_rig({"haptic_intensity": 0.5})
	var rec := _pull(rig, 20.0)
	assert_eq(int(rec["applied"]["haptic_pull_w"]), 20)
	assert_has(rec["clamped_by"], Wl.CLAMP_HAPTIC_INTENSITY)
	rig.step()
	assert_eq(rig.applied_w(), 220)


func test_the_trainer_max_limits_the_pull() -> void:
	var rig := _erg_rig({"trainer_max_w": 260.0}, 120.0)
	assert_eq(rig.applied_w(), 240)
	var rec := _pull(rig, 50.0)
	assert_eq(int(rec["applied"]["target_with_pull_w"]), 260, "the trainer's max")
	assert_eq(int(rec["applied"]["haptic_pull_w"]), 20)
	assert_has(rec["clamped_by"], Wl.CLAMP_CEILING)
	rig.step()
	assert_eq(rig.applied_w(), 260)
	var rig2 := make_rig({"ftp_w": 900.0, "haptic_intensity": 1.0}, follower())
	rig2.start([erg(Wl.WORK, 100.0, 290.0)])
	rig2.run(40.0)
	var rec2 := _pull(rig2, 50.0)
	assert_eq(int(rec2["applied"]["target_with_pull_w"]), 1350, "no 1000 W cap")
	rig2.step()
	assert_eq(rig2.applied_w(), 1350)


func test_lasts_as_asked_then_back_at_once() -> void:
	var rig := _erg_rig()
	var t0 := rig.t
	var rec := _pull(rig, 20.0, 10.0)
	assert_almost_eq(float(rec["applied"]["haptic_pull_s"]), 10.0, 1e-9)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC)
	var ended := rig.run_until(func() -> bool: return rig.applied_w() == 200, 15.0)
	assert_time(ended, t0 + 10.0, "back to the target at 10 s, in one tick")
	assert_false(rig.s()["haptic_pull_active"])
	var rig3 := _erg_rig()
	var t3 := rig3.t
	_pull(rig3, 20.0, 1.0)
	var ended3 := rig3.run_until(func() -> bool: return rig3.applied_w() == 200, 6.0)
	assert_time(ended3, t3 + 1.0, "a shorter duration_s ends sooner")


func test_duration_0_lasts_until_the_phase_ends() -> void:
	var rig := make_rig({"haptic_intensity": 1.0}, follower())
	rig.start([erg(Wl.WORK, 100.0, 60.0), erg(Wl.WORK, 100.0, 60.0)])
	rig.run(15.0)
	_pull(rig, 20.0, 0.0)
	rig.run(30.0)
	assert_eq(rig.applied_w(), 240, "still on 30 s later")
	rig.gov.start_phase(1)
	rig.step()
	assert_eq(rig.applied_w(), 200, "the next phase ends it")


## Ticks the trainer holds a target above 200 W (only a pull can put it there) while `rig`
## runs `seconds`.
func _trainer_pull_s(rig: Rig, seconds: float) -> float:
	var dev: ScriptedDevice = rig.device
	var held := 0
	for i in roundi(seconds / DT):
		rig.step()
		if dev.mode == Wl.ERG and dev.target_w > 200:
			held += 1
	return held * DT


func test_trainer_holds_the_pull_as_long_as_asked() -> void:
	for start_delay: float in [0.0, 0.1, 0.25, 0.45]:
		var rig := _erg_rig()
		rig.run(start_delay)
		_pull(rig, 20.0, 3.0)
		var held := _trainer_pull_s(rig, 6.0)
		assert_gt(held, 2.4, "steady target: the pull reached the trainer")
		assert_lte(held, 3.0 + 1e-6, "steady target: the trainer holds it no longer than 3 s")
		assert_lte((rig.device as ScriptedDevice).max_writes_in_window(1.0), 2)
	for start_delay: float in [0.0, 0.1, 0.25, 0.45]:
		# A step up just before the pull: the drop-back still comes by 3 s.
		var rig := make_rig({"haptic_intensity": 1.0}, follower())
		rig.start([erg(Wl.WORK, 50.0, 60.0), erg(Wl.WORK, 100.0, 60.0)])
		rig.run(20.0)
		rig.gov.start_phase(1)
		rig.run(0.2 + start_delay)
		_pull(rig, 50.0, 3.0)
		var held := _trainer_pull_s(rig, 6.0)
		assert_gt(held, 2.4, "after a step: the pull reached the trainer")
		assert_lte(held, 3.0 + 1e-6, "after a step: the trainer holds it no longer than 3 s")
		assert_lte((rig.device as ScriptedDevice).max_writes_in_window(1.0), 2)


func test_no_cooldown() -> void:
	var rig := _erg_rig()
	assert_false(_pull(rig, 20.0, 1.0)["refused"])
	rig.run(1.5)
	var again := _pull(rig, 30.0, 1.0)
	assert_false(again["refused"], "right after the end")
	rig.step()
	assert_eq(rig.applied_w(), 260)
	var during := _pull(rig, 10.0, 1.0)
	assert_false(during["refused"], "a new pull replaces a running one")
	rig.step()
	assert_eq(rig.applied_w(), 220)


func test_erg_only() -> void:
	var rig := make_rig({"haptic_intensity": 1.0}, follower())
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.run(5.0)
	var rec := _pull(rig, 20.0)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], SafetyGovernor.REFUSE_PULL_SIM)
	var mixed := rig.directive({"mode_grade": 2.0, "haptic_pull": 20.0, "duration_s": 2.0})
	assert_false(mixed["refused"], "the other channels still apply")
	assert_eq(
		mixed["dropped"], [{"channel": "haptic_pull", "reason": SafetyGovernor.REFUSE_PULL_SIM}]
	)
	assert_eq(rig.s()["mode"], Wl.SIM, "never a mode switch")


func test_switch_to_sim_ends_the_pull() -> void:
	var rig := make_rig({"haptic_intensity": 1.0}, follower())
	rig.start([erg(Wl.WORK, 100.0, 60.0), sim(Wl.GRADE_FLAT, 60.0)])
	rig.run(40.0)
	_pull(rig, 20.0, 3.0)
	rig.step()
	assert_eq(rig.applied_w(), 240)
	rig.gov.start_phase(1)
	rig.step()
	assert_false(rig.s()["haptic_pull_active"])


func test_off_for_opted_out_riders() -> void:
	var rig := _erg_rig({"haptics_on": false})
	var rec := _pull(rig, 20.0)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], Wl.REFUSE_HAPTIC_OFF)
	var rig2 := _erg_rig()
	_pull(rig2, 20.0, 3.0)
	rig2.step()
	assert_eq(rig2.applied_w(), 240)
	rig2.gov.configure({"haptics_on": false})
	rig2.step()
	assert_eq(rig2.applied_w(), 200, "opting out ends a running pull at once")


func test_on_while_coasting() -> void:
	var rig := _erg_rig()
	var dev: ScriptedDevice = rig.device
	dev.erg_follow = -1.0
	dev.power_w = 0.0
	dev.cadence_rpm = 0.0
	rig.run(5.0)
	assert_true(rig.s()["coasting"])
	var rec := _pull(rig, 20.0)
	assert_false(rec["refused"], "coasting changes no load and stops no pull")
	rig.step()
	assert_eq(rig.applied_w(), 240)


func test_off_in_panic_and_pause() -> void:
	var rig := _erg_rig()
	_pull(rig, 20.0, 3.0)
	rig.step()
	assert_eq(rig.applied_w(), 240)
	rig.gov.emergency_safe()
	assert_false(rig.s()["haptic_pull_active"])
	var rec := _pull(rig, 20.0)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], SafetyGovernor.REFUSE_PULL_UNSAFE)
	var rig2 := _erg_rig()
	_pull(rig2, 20.0, 3.0)
	rig2.step()
	rig2.gov.set_game_paused(true)
	rig2.step()
	assert_false(rig2.s()["haptic_pull_active"], "pause ends the pull")
	assert_eq(_pull(rig2, 20.0)["reason"], SafetyGovernor.REFUSE_PULL_UNSAFE)


func test_bad_pull_is_refused() -> void:
	var rig := _erg_rig()
	var rec := _pull(rig, -10.0)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], Wl.REFUSE_BAD_FIELDS)
	assert_true(_pull(rig, 0.0)["refused"])
