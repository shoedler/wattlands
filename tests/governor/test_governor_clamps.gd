extends GutTest
## GovernorClamps (BRIEF 4.6): the ERG floor 50 W, the trainer's maximum (its Supported Power
## Range) rounded down, whole-watt targets, and the SIM grade limits (the trainer's inclination
## range inside the FTMS encoding range).


func test_constants() -> void:
	assert_eq(GovernorClamps.FLOOR_W, 50)
	assert_eq(GovernorClamps.KICKR_MAX_W, 1800)
	assert_eq(GovernorClamps.GRADE_ENCODE_MIN, -327.68)
	assert_eq(GovernorClamps.GRADE_ENCODE_MAX, 327.67)


func test_the_floor_is_a_flat_50_w() -> void:
	assert_eq(GovernorClamps.floor_w(), 50)


func test_the_ceiling_is_the_trainer_max_rounded_down() -> void:
	assert_eq(GovernorClamps.ceiling_w(), 1800, "the KICKR CORE by default")
	assert_eq(GovernorClamps.ceiling_w(800.0), 800)
	assert_eq(GovernorClamps.ceiling_w(2500.0), 2500, "no 1000 W cap any more")
	assert_eq(GovernorClamps.ceiling_w(799.5), 799, "rounded down")
	assert_eq(GovernorClamps.ceiling_w(0.0), 1800, "unknown trainer max")
	assert_eq(GovernorClamps.ceiling_w(-1.0), 1800, "unknown trainer max")
	assert_eq(GovernorClamps.ceiling_w(INF), 1800, "a max that is not finite is unknown")


func test_pct_conversions() -> void:
	assert_almost_eq(GovernorClamps.pct_to_w(75.0, 240.0), 180.0, 1e-9)
	assert_almost_eq(GovernorClamps.w_to_pct(180.0, 240.0), 75.0, 1e-9)
	assert_eq(GovernorClamps.w_to_pct(100.0, 0.0), 10000.0, "FTP floored at 1")


func test_whole_w_rounds_down() -> void:
	assert_eq(GovernorClamps.whole_w(150.99), 150)
	assert_eq(GovernorClamps.whole_w(150.0), 150)
	assert_eq(GovernorClamps.whole_w(149.9999999999), 150, "float noise just under a whole watt")


func test_ftp_range() -> void:
	assert_true(GovernorClamps.ftp_in_range(30.0))
	assert_true(GovernorClamps.ftp_in_range(2000.0))
	assert_false(GovernorClamps.ftp_in_range(29.9))
	assert_false(GovernorClamps.ftp_in_range(NAN))


func test_clamp_inside_the_limits() -> void:
	var r := GovernorClamps.clamp_absolute(200.0)
	assert_eq(r["w"], 200)
	assert_eq((r["clamped_by"] as Array).size(), 0)


func test_clamp_far_above_ftp_is_not_capped_below_the_trainer_max() -> void:
	var r := GovernorClamps.clamp_absolute(1200.0, 1800.0)
	assert_eq(r["w"], 1200, "1200 W on a 1800 W trainer stays")
	assert_eq((r["clamped_by"] as Array).size(), 0)


func test_clamp_to_the_trainer_max() -> void:
	var r := GovernorClamps.clamp_absolute(1900.0, 1800.0)
	assert_eq(r["w"], 1800)
	assert_eq(r["clamped_by"], [Wl.CLAMP_CEILING])
	var low := GovernorClamps.clamp_absolute(900.0, 800.0)
	assert_eq(low["w"], 800)


func test_clamp_to_the_floor() -> void:
	var r := GovernorClamps.clamp_absolute(30.0)
	assert_eq(r["w"], 50)
	assert_eq(r["clamped_by"], [Wl.CLAMP_FLOOR])
	assert_eq(GovernorClamps.clamp_absolute(50.0)["clamped_by"], [], "exactly 50 W is no clamp")


func test_the_floor_wins_over_a_trainer_max_below_it() -> void:
	var r := GovernorClamps.clamp_absolute(200.0, 40.0)
	assert_eq(r["w"], 50)
	assert_eq(r["clamped_by"], [Wl.CLAMP_CEILING, Wl.CLAMP_FLOOR])


func test_grade_limits_without_an_inclination_range_are_the_encoding_range() -> void:
	assert_eq(GovernorClamps.grade_limits(), [-327.68, 327.67])
	assert_eq(GovernorClamps.grade_limits({}), [-327.68, 327.67])
	assert_eq(GovernorClamps.grade_limits({"min_pct": 5.0}), [-327.68, 327.67], "half a range")


func test_grade_limits_follow_a_reported_inclination_range() -> void:
	assert_eq(GovernorClamps.grade_limits({"min_pct": -10.0, "max_pct": 20.0}), [-10.0, 20.0])
	assert_eq(
		GovernorClamps.grade_limits({"min_pct": -400.0, "max_pct": 400.0}),
		[-327.68, 327.67],
		"never outside what the trainer can be sent"
	)
	assert_eq(
		GovernorClamps.grade_limits({"min_pct": 10.0, "max_pct": -10.0}),
		[-327.68, 327.67],
		"an inverted range is ignored"
	)
	assert_eq(
		GovernorClamps.grade_limits({"min_pct": NAN, "max_pct": 10.0}),
		[-327.68, 327.67],
		"a range that is not finite is ignored"
	)
