extends "res://tests/governor/gov_test_base.gd"
## BRIEF 4.6.6 haptics: the haptic grade and wind x the rider's intensity, for the duration
## asked (0: until the phase or block ends), on top of the base grade and limited only by the
## trainer's grade limits; no size or length cap and no cooldown. Haptics are dropped (and
## logged) for ERG riders (never a mode switch) and opted-out riders. A haptic is its own
## channel: a 1.5 s haptic over a held mode_grade leaves the grade in place (BRIEF 7.1).


func _sim_rig(params: Dictionary = {}) -> Rig:
	var rig := make_rig(params, follower())
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.run(2.0)
	return rig


func test_intensity_scales_the_haptic() -> void:
	var rig := _sim_rig({"haptic_intensity": 0.7})
	var rec := rig.directive(
		{"mode": "SIM", "haptic": 2.0, "duration_s": 1.5, "reason": "hit", "source": "tank"}
	)
	assert_false(rec["refused"])
	assert_almost_eq(float(rec["applied"]["haptic_pct"]), 1.4, 1e-9)
	assert_has(rec["clamped_by"], Wl.CLAMP_HAPTIC_INTENSITY)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC, "intensity is not the +3% bound")
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 1.4, 1e-9)
	assert_true(rig.s()["haptic_active"])


func test_no_size_bound() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	var rec := rig.directive({"mode": "SIM", "haptic": 5.0, "duration_s": 2.0})
	assert_almost_eq(float(rec["applied"]["haptic_pct"]), 5.0, 1e-9)
	assert_eq(rec["clamped_by"], [], "full intensity changes nothing")
	var rig2 := _sim_rig({"haptic_intensity": 0.7})
	var rec2 := rig2.directive({"mode": "SIM", "haptic": 5.0, "duration_s": 2.0})
	assert_almost_eq(float(rec2["applied"]["haptic_pct"]), 3.5, 1e-9, "only the intensity scales")
	assert_eq(rec2["clamped_by"], [Wl.CLAMP_HAPTIC_INTENSITY])


func test_lasts_as_asked() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	var t0 := rig.t
	var rec := rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 20.0})
	assert_almost_eq(float(rec["applied"]["haptic_s"]), 20.0, 1e-9)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC)
	var ended := rig.run_until(func() -> bool: return not bool(rig.s()["haptic_active"]), 25.0)
	assert_time(ended, t0 + 20.0, "ends at 20 s")


func test_pause_holds_the_grade_flat() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0, "difficulty_pct": 100.0})
	rig.gov.set_course_grade(4.0)
	rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 6.0})
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 6.0, 1e-9)
	rig.gov.set_game_paused(true)
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 0.0, 1e-9, "flat while paused")
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_PAUSE)


func test_no_cooldown() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	assert_false(rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 2.0})["refused"])
	var during := rig.directive({"mode": "SIM", "haptic": 4.0, "duration_s": 2.0})
	assert_false(during["refused"], "a new haptic replaces a running one")
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 4.0, 1e-9)
	rig.run(2.0)
	assert_false(rig.s()["haptic_active"])
	assert_false(
		rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 2.0})["refused"],
		"right after the end"
	)


func test_dropped_for_an_erg_rider_never_a_mode_switch() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	rig.run(40.0)
	var dev: ScriptedDevice = rig.device
	var n := dev.writes.size()
	var rec := rig.directive(
		{"mode": "SIM", "haptic": 2.0, "duration_s": 1.5, "reason": "hit", "source": "tank"}
	)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], Wl.REFUSE_HAPTIC_ERG)
	rig.run(5.0)
	assert_eq(rig.s()["mode"], Wl.ERG)
	assert_false(rig.s()["sim_block_active"])
	assert_eq(dev.writes_of("sim").size(), 0, "never a mode switch")
	assert_eq(dev.writes.size(), n)
	var rec2 := rig.directive({"mode": "SIM", "duration_s": 20.0, "haptic": 2.0})
	assert_true(rec2["refused"], "not even with a valid block length")
	assert_eq(rec2["reason"], Wl.REFUSE_HAPTIC_ERG)


func test_opting_out_ends_a_running_haptic() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	assert_false(rig.directive({"mode": "SIM", "haptic": 3.0, "duration_s": 5.0})["refused"])
	rig.run(1.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 3.0, 1e-9)
	rig.gov.configure({"haptics_on": false})
	rig.step()
	assert_false(rig.s()["haptic_active"])
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 0.0, 1e-9, "the haptic is gone at once")


func test_haptic_for_an_erg_rider_with_other_channels_is_refused_whole() -> void:
	# Never a mode switch: even a valid ERG target in the same request is refused, so a
	# game's haptic can never open a SIM block or move an ERG rider's target by accident.
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 70.0, 600.0).with_range(60.0, 90.0)])
	rig.run(10.0)
	var rec := rig.directive({"target_pct": 80.0, "haptic": 2.0, "duration_s": 3.0})
	assert_true(rec["refused"])
	assert_eq(rec["reason"], Wl.REFUSE_HAPTIC_ERG)
	rig.run(2.0)
	assert_eq(int(rig.s()["governed_target_w"]), 140, "the plan's 70% stands")


func test_dropped_for_an_opted_out_rider() -> void:
	var rig := _sim_rig({"haptics_on": false})
	var rec := rig.directive(
		{"mode": "SIM", "haptic": 3.0, "duration_s": 5.0, "reason": "last_run", "source": "fishing"}
	)
	assert_true(rec["refused"])
	assert_eq(rec["reason"], Wl.REFUSE_HAPTIC_OFF)
	rig.step()
	assert_false(rig.s()["haptic_active"])


func test_dropped_haptic_keeps_the_rest_of_the_request() -> void:
	var rig := _sim_rig({"haptics_on": false})
	var rec := rig.directive({"mode": "SIM", "mode_grade": 4.0, "haptic": 2.0, "duration_s": 0.0})
	assert_false(rec["refused"])
	assert_eq(rec["dropped"], [{"channel": "haptic", "reason": Wl.REFUSE_HAPTIC_OFF}])
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 2.0, 1e-9, "the mode grade applies")


func test_haptic_over_a_held_mode_grade_leaves_the_grade() -> void:
	var rig := _sim_rig({"haptic_intensity": 0.7})
	assert_false(
		(
			rig
			. directive({"mode": "SIM", "mode_grade": 4.0, "duration_s": 0.0, "reason": "boiler"})["refused"]
		)
	)
	rig.run(1.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 2.0, 1e-9)
	var t0 := rig.t
	assert_false(
		rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 1.5, "reason": "hit"})["refused"]
	)
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 3.4, 1e-9, "2% + 1.4% haptic")
	rig.run_until(func() -> bool: return rig.t >= t0 + 1.5 - 1e-6, 3.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 2.0, 1e-9, "only the haptic expired")
	assert_almost_eq(float(rig.s()["mode_grade_pct"]), 4.0, 1e-9)


func test_wind_is_not_bounded() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	var rec := rig.directive({"mode": "SIM", "haptic_wind": 10.0, "duration_s": 3.0})
	assert_false(rec["refused"])
	assert_almost_eq(float(rec["applied"]["haptic_wind_mps"]), 10.0, 1e-9)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC)


func test_grade_and_wind_apply_together() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	var rec := rig.directive({"mode": "SIM", "haptic": 3.0, "haptic_wind": 5.0, "duration_s": 3.0})
	assert_almost_eq(float(rec["applied"]["haptic_pct"]), 3.0, 1e-9)
	assert_almost_eq(float(rec["applied"]["haptic_wind_mps"]), 5.0, 1e-9, "no shared budget")


func test_small_wind_passes_unbounded() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0})
	var rec := rig.directive({"mode": "SIM", "haptic_wind": 0.5, "duration_s": 3.0})
	assert_almost_eq(float(rec["applied"]["haptic_wind_mps"]), 0.5, 1e-9)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC)
	rig.run(1.0)
	var dev: ScriptedDevice = rig.device
	assert_almost_eq(dev.wind_mps, 0.5, 1e-9, "sent as SIM wind")


func test_haptic_during_a_sim_block() -> void:
	var rig := make_rig({"haptic_intensity": 1.0}, follower())
	rig.start([erg(Wl.WORK, 65.0, 600.0)])
	rig.run(40.0)
	assert_false(rig.directive({"mode": "SIM", "duration_s": 30.0})["refused"])
	var rec := rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 2.0})
	assert_false(rec["refused"], "a rider in a SIM block rides SIM")
	assert_eq(rec["applied"]["mode"], "SIM", "mode SIM confirms the running block")


func test_stacks_on_the_base_grade_past_the_riders_range() -> void:
	var rig := _sim_rig({"haptic_intensity": 1.0, "grade_max_pct": 16.0, "difficulty_pct": 100.0})
	rig.directive({"mode": "SIM", "mode_grade": 15.0, "duration_s": 0.0})
	var rec := rig.directive({"mode": "SIM", "haptic": 3.0, "duration_s": 2.0})
	assert_almost_eq(float(rec["applied"]["grade_pct"]), 18.0, 1e-9, "no fixed +16% total")
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_GRADE_LIMIT)
