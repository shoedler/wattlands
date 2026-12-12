extends GutTest
## MockTrainer's `incline` profile (BRIEF 4.2, 4.6 rule 2): the mock reports a Supported
## Inclination Range like an FTMS trainer's 0x2AD5, and the governor keeps SIM grade inside it.

const Rig := preload("res://tests/governor/gov_rig.gd")
const FTP := 200.0


func _mock(spec: String) -> MockTrainer:
	return autofree(MockTrainer.from_spec(spec, FTP))


func _rig(device: TrainerDevice) -> Rig:
	var params := {
		"ftp_w": FTP,
		"ftp_verified": true,
		"difficulty_pct": 100.0,
		"grade_min_pct": -30.0,
		"grade_max_pct": 30.0,
		"haptic_intensity": 1.0,
	}
	var rig := Rig.new(device, params)
	autofree(rig.gov)
	rig.start([PlanPhase.sim(Wl.WORK, Wl.GRADE_GAME, 600.0)])
	return rig


func test_incline_specs_parse() -> void:
	for spec: String in [
		"incline:min_pct=-10,max_pct=20",
		"erg+incline:min_pct=-5.5,max_pct=12.5",
		"erg+band+incline:max_pct=15,min_pct=0",
	]:
		assert_gt(MockTrainer.parse_spec(spec).size(), 0, spec)
	var comps := MockTrainer.parse_spec("incline:min_pct=-10,max_pct=20")
	assert_eq(comps, [{"name": "incline", "params": {"min_pct": -10.0, "max_pct": 20.0}}])


func test_bad_incline_specs_are_rejected() -> void:
	for spec: String in [
		"incline",
		"incline:min_pct=-10",
		"incline:max_pct=20",
		"incline:min_pct=10,max_pct=10",
		"incline:min_pct=20,max_pct=-10",
		"incline:min_pct=-200,max_pct=20",
		"incline:min_pct=-10,max_pct=101",
		"incline:min_pct=-10,max_pct=20,step_pct=1",
	]:
		assert_eq(MockTrainer.parse_spec(spec), [], '"%s" is invalid' % spec)
		assert_push_error("invalid profile spec", spec)


func test_describe_profiles_names_incline() -> void:
	var d: Dictionary = MockTrainer.describe_profiles()["incline"]
	assert_eq(d["keys"], ["min_pct", "max_pct"])
	assert_eq(d["required"], ["min_pct", "max_pct"])


func test_without_incline_the_mock_reports_no_range() -> void:
	assert_eq(_mock("erg").inclination_range(), {})
	assert_eq(_mock("erg+band").inclination_range(), {})


func test_incline_is_reported_as_the_inclination_range() -> void:
	var m := _mock("erg+incline:min_pct=-5.5,max_pct=12.5")
	assert_eq(m.inclination_range(), {"min_pct": -5.5, "max_pct": 12.5, "step_pct": 0.1})
	var copy := m.inclination_range()
	copy["max_pct"] = 99.0
	assert_eq(float(m.inclination_range()["max_pct"]), 12.5, "a copy")
	var first := _mock("incline:min_pct=-4,max_pct=8+incline:min_pct=-20,max_pct=20")
	assert_eq(float(first.inclination_range()["max_pct"]), 8.0, "the first incline wins")


func test_the_governor_keeps_sim_grade_inside_the_mocks_range() -> void:
	var m := _mock("erg+incline:min_pct=-5,max_pct=12")
	var rig := _rig(m)
	rig.gov.set_course_grade(10.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 10.0, 1e-9, "inside the range")
	rig.gov.set_course_grade(20.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 12.0, 1e-9, "the top of the range")
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_GRADE_LIMIT)
	rig.gov.set_course_grade(-20.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), -5.0, 1e-9, "the bottom of the range")
	assert_has(rig.s()["clamped_by"], Wl.CLAMP_GRADE_LIMIT)


func test_without_incline_only_the_riders_range_limits_grade() -> void:
	var rig := _rig(_mock("erg"))
	rig.gov.set_course_grade(20.0)
	rig.run(2.0)
	assert_almost_eq(float(rig.s()["applied_grade_pct"]), 20.0, 1e-9)
	assert_does_not_have(rig.s()["clamped_by"], Wl.CLAMP_GRADE_LIMIT)
