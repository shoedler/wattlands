extends "res://tests/governor/gov_test_base.gd"
## BRIEF 4.6 precedence: panic overrides everything; otherwise the applied ERG target is the plan
## or directive target plus any haptic pull, limited to [50 W, trainer max]. Pause holds the floor
## (ERG) or SIM flat.


func test_the_floor_beats_a_low_target() -> void:
	var rig := make_rig({"ftp_w": 60.0}, follower())
	rig.start([erg(Wl.WORK, 50.0, 600.0)])
	rig.run(10.0)
	assert_eq(rig.applied_w(), 50, "50% of 60 W is 30 W; the floor is 50 W")
	assert_eq(rig.s()["clamped_by"], [Wl.CLAMP_FLOOR])


func test_the_floor_beats_a_trainer_max_below_it() -> void:
	var dev: ScriptedDevice = follower()
	dev.max_power_w = 40
	var rig := make_rig({"ftp_w": 200.0}, dev)
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 50)
	var cb: Array = rig.s()["clamped_by"]
	assert_eq(cb[cb.size() - 1], Wl.CLAMP_FLOOR, "the floor applies after the ceiling")


func test_target_plus_pull_is_limited_together() -> void:
	var dev: ScriptedDevice = follower()
	dev.max_power_w = 500
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0}, dev)
	var ph := erg(Wl.WORK, 100.0, 600.0)
	ph.range_pct = [20.0, 300.0]
	rig.start([ph])
	rig.run(5.0)
	rig.directive({"target_pct": 20.0})
	var rec := rig.directive({"haptic_pull": 15.0, "duration_s": 5.0})
	assert_eq(int(rec["applied"]["target_with_pull_w"]), 70, "40 W + 30 W pull: the sum counts")
	rig.directive({"target_pct": 220.0})
	var top := rig.directive({"haptic_pull": 50.0, "duration_s": 5.0})
	assert_eq(int(top["applied"]["target_with_pull_w"]), 500, "440 W + 100 W pull, trainer max 500")


func test_pause_holds_the_floor_and_drops_the_pull() -> void:
	var rig := make_rig({"ftp_w": 300.0, "haptic_intensity": 1.0}, follower())
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	rig.directive({"haptic_pull": 20.0, "duration_s": 0.0})
	rig.gov.set_game_paused(true)
	rig.step()
	assert_eq(rig.applied_w(), 50)
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_PAUSE)
	assert_false(rig.s()["haptic_pull_active"])
	rig.gov.set_game_paused(false)
	rig.step()
	assert_eq(rig.applied_w(), 300, "back at once")


func test_panic_beats_everything() -> void:
	var rig := make_rig({"ftp_w": 300.0, "haptic_intensity": 1.0}, follower())
	rig.start([erg(Wl.WORK, 150.0, 600.0)])
	rig.run(10.0)
	rig.directive({"haptic_pull": 40.0, "duration_s": 0.0})
	rig.gov.emergency_safe()
	rig.run(1.0)
	assert_eq(rig.s()["clamped_by"], [Wl.CLAMP_PANIC])
	assert_eq(rig.s()["mode"], Wl.SIM)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 0.0, 1e-9)
	assert_false(rig.s()["haptic_pull_active"], "panic ends the pull")
	var late := rig.directive({"haptic_pull": 40.0, "duration_s": 3.0})
	assert_true(late["refused"], "no pull while safe")
