extends GutTest
## .zwo content (BRIEF 3.7): zwo_sample imports content/workout/zwo/sample.zwo through the
## platform's ZwoImport, "zwo:<path>" imports any file as written, and the importer's
## changes (only the 30 s ERG/SIM switch spacing) and warnings show in session_preview().
## Most tests inject a parser with ZwoImport's result shape; the last ones and
## tests/games/workout/integration/ run the real importer.

const U := preload("res://tests/games/workout/workout_test_util.gd")
const SAMPLE := "res://content/workout/zwo/sample.zwo"
const CLAMPS: Array[String] = [
	"Block 7 (Steady 160%): 20 s to 30 s, ERG and SIM switches at least 30 s apart",
]
const WARNINGS: Array[String] = ["Block 9: <MaxEffort> is not supported and was skipped"]

var _paths: Array[String] = []
var _tr: Translation = null


func before_all() -> void:
	_tr = U.register_strings()


func after_all() -> void:
	U.unregister_strings(_tr)


func before_each() -> void:
	_paths.clear()
	WorkoutSession.zwo_parser = _fake_parser


func after_each() -> void:
	WorkoutSession.zwo_parser = Callable()


## What ZwoImport.parse_zwo_file returns for the sample (as written, the burst stretched to
## 30 s, no cool-down appended), including an imported Cooldown block and two FreeRides.
func _fake_parser(path: String) -> Dictionary:
	_paths.append(path)
	var phases: Array = [
		PlanPhase.erg(Wl.WARMUP, 50.0, 300.0, "").with_ramp(70.0),
		PlanPhase.erg(Wl.WORK, 75.0, 180.0, ""),
	]
	for i in 3:
		phases.append(PlanPhase.erg(Wl.WORK, 110.0, 60.0, ""))
		phases.append(PlanPhase.erg(Wl.RECOVERY, 55.0, 120.0, ""))
	phases.append(PlanPhase.erg(Wl.WORK, 60.0, 180.0, "").with_ramp(85.0))
	phases.append(PlanPhase.erg(Wl.WORK, 110.0, 420.0, ""))
	phases.append(PlanPhase.sim(Wl.WORK, Wl.GRADE_FLAT, 60.0, ""))
	phases.append(PlanPhase.erg(Wl.WORK, 160.0, 30.0, "").to_dict())
	phases.append(PlanPhase.sim(Wl.WORK, Wl.GRADE_FLAT, 60.0, ""))
	phases.append(PlanPhase.erg(Wl.COOLDOWN, 60.0, 120.0, "").with_ramp(45.0))
	return {
		"ok": true,
		"name": "Sample builds",
		"description": "",
		"phases": phases,
		"blocks": [],
		"clamps": CLAMPS.duplicate(),
		"warnings": WARNINGS.duplicate(),
		"error": ""
	}


func test_zwo_sample_imports_through_the_parser() -> void:
	var g := U.game("zwo_sample", U.players(1, 1))
	autofree(g)
	assert_eq(_paths, ["res://content/workout/zwo/sample.zwo"])
	var s := g.session
	assert_not_null(s)
	assert_eq(s.source, "zwo")
	assert_eq(s.label, "WORKOUT_CONTENT_ZWO_SAMPLE", "the session file's own label")
	assert_eq(s.phases.size(), 14)
	for p in s.phases:
		assert_true(p.lap, "every phase is a lap")
		assert_ne(p.label.strip_edges(), "", "every phase has a label")
		assert_ne(p.kind, Wl.COOLDOWN, "the platform appends the cool-down")
	assert_eq(s.phases[0].label, "Block 1")
	assert_eq(s.phases[10].kind, Wl.FREE, "FreeRide rides as a FREE phase (SIM flat)")
	assert_eq(s.phases[10].mode, Wl.SIM)
	assert_eq(s.phases[12].kind, Wl.FREE)
	assert_eq(s.phases[13].kind, Wl.RECOVERY, "an imported cool-down block becomes RECOVERY")
	assert_eq(s.phases[0].ramp_to_pct, 70.0, "the warm-up ends where the file says")
	assert_eq(s.phases[11].target_pct, 160.0, "dictionaries are accepted too, as written")
	assert_eq(s.clamps, CLAMPS)
	assert_eq(s.warnings, WARNINGS)
	var plans := g.build_effort_plans()
	assert_eq(plans.size(), 2)
	assert_eq((plans[-1] as EffortPlan).size(), 14)


func test_preview_lists_the_importers_changes_and_warnings() -> void:
	var g := WorkoutGame.new()
	autofree(g)
	var pv := g.session_preview("zwo_sample")
	assert_eq(pv["title"], "Sample builds")
	var lines: Array = pv["lines"]
	assert_eq(lines.size(), 14 + CLAMPS.size() + WARNINGS.size())
	var text := "\n".join(PackedStringArray(lines))
	for c in CLAMPS:
		assert_string_contains(text, c)
	assert_string_contains(text, "Changed: Block 7 (Steady 160%): 20 s to 30 s")
	assert_string_contains(text, "Skipped: Block 9: <MaxEffort>")
	assert_false(text.contains("Clamped"), "nothing is clamped to a limit any more")
	assert_almost_eq(float(pv["total_s"]), 1890.0 + 180.0, 0.001)


func test_zwo_path_content_id() -> void:
	var abs_path := ProjectSettings.globalize_path(SAMPLE)
	var id := "zwo:" + abs_path
	var g := U.game(id, U.players(1))
	autofree(g)
	assert_eq(_paths, [abs_path], "the parser gets the path after zwo:")
	assert_not_null(g.session)
	assert_eq(g.session.id, id)
	assert_eq(g.session.label, "WORKOUT_CONTENT_ZWO")
	assert_eq(g.session.zwo_path, abs_path)
	assert_eq(g.build_effort_plans().size(), 1)
	assert_false(g.session_preview(id).is_empty())


func test_missing_zwo_file() -> void:
	assert_null(WorkoutSession.load_id("zwo:C:/no/such/file.zwo"))
	assert_push_error("not found")
	assert_true(_paths.is_empty(), "the parser never runs for a missing file")


func test_a_client_without_the_file_only_warns() -> void:
	var g := U.game("zwo:C:/no/such/file.zwo", U.players(2), Wl.CLIENT, 2)
	autofree(g)
	assert_null(g.session)
	assert_push_warning("not found here")
	assert_eq(g.state.phases.size(), 0, "the timeline arrives with the snapshots")


func test_parser_failure_is_an_error() -> void:
	WorkoutSession.zwo_parser = func(_p: String) -> Dictionary:
		return {"ok": false, "error": "bad xml"}
	assert_null(WorkoutSession.load_id("zwo_sample"))
	assert_push_error("bad xml")


## No 150 % cap any more: an imported block keeps what its file asks for.
func test_imported_blocks_above_150_percent_are_kept() -> void:
	WorkoutSession.zwo_parser = func(_p: String) -> Dictionary:
		return {
			"ok": true,
			"phases": [PlanPhase.erg(Wl.WORK, 180.0, 30.0, "x")],
			"clamps": [],
			"warnings": []
		}
	var s := WorkoutSession.load_id("zwo_sample")
	assert_not_null(s)
	if s != null:
		assert_eq(s.phases[0].target_pct, 180.0)


## A block below the trainer's floor (a Power="0" rest, a ramp down to 0) plays as written: Workout
## raises nothing and lists nothing; the governor holds the 50 W floor while it plays.
func test_a_zero_power_block_plays_as_written() -> void:
	WorkoutSession.zwo_parser = func(_p: String) -> Dictionary:
		return {
			"ok": true,
			"name": "Zero",
			"phases":
			[
				PlanPhase.erg(Wl.WARMUP, 50.0, 300.0, "").with_ramp(65.0),
				PlanPhase.erg(Wl.WORK, 90.0, 120.0, ""),
				PlanPhase.erg(Wl.RECOVERY, 0.0, 60.0, ""),
				PlanPhase.erg(Wl.RECOVERY, 40.0, 60.0, "").with_ramp(0.0),
				PlanPhase.erg(Wl.WORK, 90.0, 120.0, "")
			],
			"clamps": [],
			"warnings": []
		}
	var s := WorkoutSession.load_id("zwo_sample")
	assert_not_null(s, "the .zwo with a 0-power block loads")
	if s == null:
		return
	assert_eq(s.phases[2].target_pct, 0.0, "Power=0 stays 0% FTP")
	assert_eq([s.phases[3].target_pct, s.phases[3].ramp_to_pct], [40.0, 0.0], "a ramp to 0 too")
	assert_eq(s.phases[1].target_pct, 90.0)
	assert_eq(s.clamps.size(), 0, "nothing raised, nothing listed: %s" % str(s.clamps))
	var v := PlanValidator.validate(s.build_plan())
	assert_true(v["ok"], str(v["errors"]))


## The same through the real importer and a real file: Power="0" loads as written.
func test_a_real_zwo_with_a_zero_power_block_loads() -> void:
	WorkoutSession.zwo_parser = Callable()
	var path := Paths.make_temp_dir("wo5").path_join("zero.zwo")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(
		(
			"<workout_file><name>Z</name><sportType>bike</sportType><workout>"
			+ '<Warmup Duration="300" PowerLow="0.5" PowerHigh="0.65"/>'
			+ '<SteadyState Duration="120" Power="0.9"/><SteadyState Duration="60" Power="0"/>'
			+ '<SteadyState Duration="120" Power="0.9"/></workout></workout_file>'
		)
	)
	f.close()
	var s := WorkoutSession.from_zwo("zwo:" + path, path)
	assert_not_null(s, "imported, not rejected")
	if s != null:
		var zero := s.phases.filter(
			func(p: PlanPhase) -> bool: return p.mode == Wl.ERG and p.target_pct == 0.0
		)
		assert_eq(zero.size(), 1, "the 0 W block keeps its 0% FTP")
		assert_eq(s.clamps.size(), 0, "and nothing is listed: %s" % str(s.clamps))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())


## Low and high blocks keep their labels and ranges, which are also the banner and the FIT lap
## name: "Steady 0%" stays "Steady 0%", a ramp down to 0 stays a ramp, a 160% block stays 160%.
func test_low_and_high_blocks_keep_their_labels_and_ranges() -> void:
	WorkoutSession.zwo_parser = Callable()
	var path := Paths.make_temp_dir("wo5r2").path_join("floor.zwo")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(
		(
			"<workout_file><name>Z</name><sportType>bike</sportType><workout>"
			+ '<Warmup Duration="300" PowerLow="0.5" PowerHigh="0.65"/>'
			+ '<SteadyState Duration="60" Power="0"/>'
			+ '<Ramp Duration="120" PowerLow="0.0" PowerHigh="0.2"/>'
			+ '<Cooldown Duration="120" PowerLow="0.4" PowerHigh="0.0"/>'
			+ '<SteadyState Duration="30" Power="1.6"/></workout></workout_file>'
		)
	)
	f.close()
	var s := WorkoutSession.from_zwo("zwo:" + path, path)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())
	assert_not_null(s)
	if s == null:
		return
	var strings := GameStrings.new()
	assert_eq(s.phases[1].label, "Steady 0%")
	assert_eq(s.phases[2].label, "Ramp 0-20%")
	assert_eq([s.phases[2].target_pct, s.phases[2].ramp_to_pct], [0.0, 20.0])
	assert_eq(s.phases[3].label, "Cool-down ramp 40-0%")
	assert_eq([s.phases[3].target_pct, s.phases[3].ramp_to_pct], [40.0, 0.0])
	assert_eq(s.phases[4].label, "Steady 160%")
	assert_eq(s.phases[4].target_pct, 160.0)
	assert_eq(s.clamps.size(), 0, str(s.clamps))
	var lines: Array = s.preview()["lines"]
	assert_has(lines, "1:00  Steady 0%  0% FTP")
	assert_has(lines, "2:00  Ramp 0-20%  0 -> 20% FTP")
	assert_has(lines, "2:00  Cool-down ramp 40-0%  40 -> 0% FTP")
	assert_has(lines, "0:30  Steady 160%  160% FTP")
	var st := WorkoutState.create(s, U.players(1))
	var banner := WorkoutHud.interval_banner(st, 1, strings)
	assert_eq(
		strings.t(str(banner["key"]), banner["args"]),
		"Steady 0%: 0% FTP for 1:00",
		"the in-ride banner says what the file says"
	)
	var plan := s.build_plan()
	assert_eq(plan.phase(1).label, "Steady 0%", "the plan (and so the FIT lap) keeps the label")
	assert_true(PlanValidator.validate(plan)["ok"])
