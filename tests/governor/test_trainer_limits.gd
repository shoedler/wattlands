extends "res://tests/governor/gov_test_base.gd"
## BRIEF 4.6 "Trainer limits": what the governor still guards (the 50 W ERG floor, the trainer's
## own maximum, SIM grade inside the trainer's inclination range or the FTMS encoding range) and
## what it no longer touches (FTP-based caps, slew, the unverified factor, haptic caps, warm-up,
## rescue, coasting's load drop).


func test_the_floor_is_50_w_whatever_the_ftp() -> void:
	var rig := make_rig({"ftp_w": 400.0}, follower())
	rig.start([erg(Wl.WORK, 20.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 80, "20% of 400 W is 80 W: no 30% FTP floor any more")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_FLOOR)
	var low := make_rig({"ftp_w": 100.0}, follower())
	low.start([erg(Wl.WORK, 30.0, 600.0)])
	low.run(5.0)
	assert_eq(low.applied_w(), 50, "30% of 100 W is 30 W; the floor is 50 W")
	assert_has(low.s()["clamped_by"], Wl.CLAMP_FLOOR)


func test_the_floor_is_whole_watts() -> void:
	var rig := make_rig({"ftp_w": 201.0}, follower())
	rig.start([erg(Wl.WORK, 75.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 150, "150.75 W rounds down")
	assert_eq(typeof(rig.s()["applied_target_w"]), TYPE_INT)


func test_no_ftp_based_ceiling() -> void:
	var rig := make_rig({"ftp_w": 300.0}, follower())
	rig.start([erg(Wl.WORK, 200.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 600, "200% FTP applies: no 150% cap")
	assert_eq(rig.s()["clamped_by"], [])


func test_no_absolute_1000_w_ceiling() -> void:
	var rig := make_rig({"ftp_w": 400.0}, follower())
	rig.start([erg(Wl.WORK, 400.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 1600, "1600 W on a 1800 W trainer: no 1000 W cap")


func test_the_trainer_max_is_the_ceiling() -> void:
	var dev: ScriptedDevice = follower()
	dev.max_power_w = 800
	var rig := make_rig({"ftp_w": 400.0}, dev)
	rig.start([erg(Wl.WORK, 300.0, 600.0)])
	rig.run(5.0)
	assert_eq(
		rig.applied_w(), 800, "1200 W asked, the trainer's Supported Power Range ends at 800 W"
	)
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_CEILING)
	assert_eq(dev.target_w, 800, "never written above the trainer max")


func test_a_configured_trainer_max_is_the_ceiling() -> void:
	var rig := make_rig({"ftp_w": 400.0, "trainer_max_w": 700.0}, follower())
	rig.start([erg(Wl.WORK, 300.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 700)


func test_a_step_up_applies_at_once() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower())
	rig.start([erg(Wl.WORK, 50.0, 30.0), erg(Wl.WORK, 200.0, 600.0)])
	rig.run(10.0)
	assert_eq(rig.applied_w(), 100)
	var dev: ScriptedDevice = rig.device
	rig.gov.start_phase(1)
	rig.step()
	assert_eq(rig.applied_w(), 400, "100 W -> 400 W in one tick: no slew")
	rig.run(0.5)
	assert_eq(dev.target_w, 400, "written in the next write slot")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_SLEW)


func test_a_step_down_applies_at_once() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower())
	rig.start([erg(Wl.WORK, 200.0, 30.0), erg(Wl.WORK, 50.0, 600.0)])
	rig.run(10.0)
	rig.gov.start_phase(1)
	rig.step()
	assert_eq(rig.applied_w(), 100)


func test_a_directive_step_applies_at_once() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower())
	var ph := erg(Wl.WORK, 50.0, 600.0)
	ph.range_pct = [50.0, 200.0]
	rig.start([ph])
	rig.run(10.0)
	var rec := rig.directive({"target_pct": 200.0})
	assert_false(rec["refused"])
	assert_eq(int(rec["applied"]["target_w"]), 400)
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_SLEW)
	rig.step()
	assert_eq(rig.applied_w(), 400)


func test_an_unverified_ftp_applies_as_given() -> void:
	var rig := make_rig({"ftp_w": 200.0, "ftp_verified": false}, follower())
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 200, "no 0.85 factor")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_UNVERIFIED)
	assert_false(rig.s()["ftp_verified"], "still reported")


func test_no_warm_up() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower())
	rig.start([erg(Wl.WORK, 120.0, 600.0)])
	rig.run(5.0)
	assert_eq(rig.applied_w(), 240, "120% from the first minute: no 65% warm-up cap")
	assert_false(rig.s().has("warmup_active"))


func test_no_duration_limits() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower())
	rig.start([erg(Wl.WORK, 130.0, 900.0)])
	rig.run(600.0)
	assert_eq(rig.applied_w(), 260, "10 min at 130%: no 120% latch, no long-phase cap")
	assert_eq(rig.s()["clamped_by"], [])


func test_a_low_cadence_changes_no_load() -> void:
	var rig := make_rig({"ftp_w": 200.0}, follower(30.0))
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(30.0)
	assert_eq(rig.applied_w(), 200, "30 rpm at 100% FTP: no rescue")
	assert_false(rig.s().has("rescue"))


func test_coasting_changes_no_load() -> void:
	var dev: ScriptedDevice = follower()
	var rig := make_rig({"ftp_w": 200.0, "multiplayer": true}, dev)
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	dev.erg_follow = -1.0
	dev.power_w = 0.0
	dev.cadence_rpm = 0.0
	rig.run(6.0)
	assert_true(rig.s()["coasting"])
	assert_eq(rig.applied_w(), 200, "coasting keeps the target")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_COASTING)


func test_sim_grade_has_no_fixed_cap() -> void:
	var rig := make_rig({"ftp_w": 200.0, "difficulty_pct": 100.0, "grade_max_pct": 30.0})
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.gov.set_course_grade(25.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 25.0, 1e-9, "no -10..+16 total clamp")
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_GRADE_LIMIT)


func test_sim_grade_stays_inside_a_reported_inclination_range() -> void:
	var dev: ScriptedDevice = ScriptedDevice.new()
	dev.incline = {"min_pct": -5.0, "max_pct": 12.0}
	var rig := make_rig(
		{
			"ftp_w": 200.0,
			"difficulty_pct": 100.0,
			"grade_min_pct": -30.0,
			"grade_max_pct": 30.0,
			"haptic_intensity": 1.0
		},
		dev
	)
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.gov.set_course_grade(10.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 10.0, 1e-9)
	var rec := rig.directive({"mode": "SIM", "haptic": 8.0, "duration_s": 5.0})
	assert_almost_eq(float(rec["applied"]["grade_pct"]), 12.0, 1e-9, "10 + 8 limited to 12")
	assert_has(rec["clamped_by"], Wl.CLAMP_GRADE_LIMIT)
	rig.run(1.0)
	assert_almost_eq(dev.grade_pct, 12.0, 1e-9, "the trainer never gets more than it reports")
	rig.gov.set_course_grade(-20.0)
	rig.run(7.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), -5.0, 1e-9, "the bottom of the range")


func test_sim_grade_stays_inside_the_encoding_range() -> void:
	var rig := make_rig({"ftp_w": 200.0, "difficulty_pct": 100.0, "grade_max_pct": 327.67})
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.gov.set_course_grade(400.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 327.67, 1e-9)


func test_the_riders_grade_range_limits_the_base_and_haptics_add_on_top() -> void:
	var rig := make_rig(
		{"ftp_w": 200.0, "difficulty_pct": 100.0, "grade_max_pct": 10.0, "haptic_intensity": 1.0}
	)
	rig.start([sim(Wl.GRADE_GAME, 600.0)])
	rig.gov.set_course_grade(14.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 10.0, 1e-9, "the rider's own range")
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_GRADE_RANGE)
	rig.directive({"mode": "SIM", "haptic": 8.0, "duration_s": 12.0})
	rig.step()
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 18.0, 1e-9, "the haptic on top")


func test_a_haptic_arrives_as_asked() -> void:
	var dev: ScriptedDevice = ScriptedDevice.new()
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0}, dev)
	rig.start([sim(Wl.GRADE_FLAT, 600.0)])
	rig.run(2.0)
	var t0 := rig.t
	var rec := rig.directive({"mode": "SIM", "haptic": 8.0, "duration_s": 12.0})
	assert_false(rec["refused"])
	assert_almost_eq(float(rec["applied"]["haptic_pct"]), 8.0, 1e-9, "no +3% cap")
	assert_almost_eq(float(rec["applied"]["haptic_s"]), 12.0, 1e-9, "no 8 s cap")
	assert_does_not_have(rec["clamped_by"], Wl.CLAMP_HAPTIC)
	rig.run(1.0)
	assert_almost_eq(dev.grade_pct, 8.0, 1e-9, "the trainer gets +8%")
	var ended := rig.run_until(func() -> bool: return not bool(rig.s()["haptic_active"]), 20.0)
	assert_time(ended, t0 + 12.0, "it lasts the 12 s asked")


func test_haptics_have_no_cooldown() -> void:
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0})
	rig.start([sim(Wl.GRADE_FLAT, 600.0)])
	rig.run(2.0)
	rig.directive({"mode": "SIM", "haptic": 2.0, "duration_s": 1.0})
	rig.run(1.5)
	var rec := rig.directive({"mode": "SIM", "haptic": 4.0, "duration_s": 1.0})
	assert_false(rec["refused"], "0.5 s after the last one: no 15 s cooldown")
	assert_eq(rec["dropped"], [])


func test_haptic_wind_arrives_as_asked() -> void:
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0})
	rig.start([sim(Wl.GRADE_FLAT, 600.0)])
	rig.run(2.0)
	var rec := rig.directive({"mode": "SIM", "haptic_wind": 12.0, "duration_s": 5.0})
	assert_almost_eq(float(rec["applied"]["haptic_wind_mps"]), 12.0, 1e-9, "no wind bound")


func test_a_haptic_pull_arrives_as_asked() -> void:
	var dev: ScriptedDevice = follower()
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0}, dev)
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	var t0 := rig.t
	var rec := rig.directive({"haptic_pull": 80.0, "duration_s": 5.0})
	assert_false(rec["refused"])
	assert_eq(int(rec["applied"]["haptic_pull_w"]), 160, "+80% FTP: no +50% cap")
	assert_eq(int(rec["applied"]["target_with_pull_w"]), 360)
	rig.step()
	assert_eq(rig.applied_w(), 360)
	var ended := rig.run_until(func() -> bool: return not bool(rig.s()["haptic_pull_active"]), 10.0)
	assert_time(ended, t0 + 5.0, "it lasts the 5 s asked: no 3 s cap")
	rig.step()
	assert_eq(rig.applied_w(), 200)


func test_a_haptic_pull_is_limited_by_the_trainer_max() -> void:
	var dev: ScriptedDevice = follower()
	dev.max_power_w = 300
	var rig := make_rig({"ftp_w": 200.0, "haptic_intensity": 1.0}, dev)
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(5.0)
	var rec := rig.directive({"haptic_pull": 100.0, "duration_s": 5.0})
	assert_eq(int(rec["applied"]["target_with_pull_w"]), 300)
	assert_has(rec["clamped_by"], Wl.CLAMP_CEILING)
	rig.run(1.0)
	assert_eq(dev.target_w, 300)


func test_directives_are_validated_locally() -> void:
	var rig := make_rig({"ftp_w": 200.0})
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(2.0)
	for bad: Dictionary in [
		{"haptic_pull": -10.0},
		{"haptic_pull": 0.0},
		{"target_pct": INF},
		{"target_pct": 100.0, "duration_s": -1.0},
		{"mode": "WARP"},
		{"target_pct": 100.0, "target_w": 200.0},
	]:
		var rec := rig.directive(bad)
		assert_true(rec["refused"], "refused: %s" % str(bad))
		assert_eq(rec["reason"], Wl.REFUSE_BAD_FIELDS, str(bad))


func test_sim_factors_must_be_positive_and_apply_as_given() -> void:
	var rig := make_rig({"ftp_w": 200.0, "crr": 0.004, "cw": 0.5})
	rig.start([sim(Wl.GRADE_FLAT, 600.0)])
	rig.run(2.0)
	for bad: Dictionary in [{"crr": 0.0}, {"cw": -1.0}, {"crr": NAN, "cw": INF}]:
		var rec := rig.directive(bad)
		assert_true(rec["refused"], "refused: %s" % str(bad))
	var ok := rig.directive({"crr": 2.0, "cw": 0.25, "duration_s": 5.0})
	assert_false(ok["refused"])
	assert_almost_eq(float(ok["applied"]["crr_factor"]), 2.0, 1e-9, "no [0.5, 1.0] bound")
	assert_does_not_have(ok["clamped_by"], Wl.CLAMP_FACTOR)
	rig.step()
	assert_almost_eq(float(rig.s()["crr"]), 0.008, 1e-9)
	assert_almost_eq(float(rig.s()["cw"]), 0.125, 1e-9)
