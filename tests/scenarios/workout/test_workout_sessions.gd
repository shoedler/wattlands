extends "res://tests/scenarios/lib/scenario_test.gd"
## BRIEF 7.4 and 7.5 over every built-in Workout session (owned by qa; a W2 gate: it needs the
## integrated platform, GameSimRunner and Workout). One human slot (SOLO) with one bot, MockTrainer
## `erg` at compliance 1.0 and a verified FTP of 200 W, stepped tick by tick:
## - the compliant rider finishes with time in band >= 90 % and a grade of A or better;
## - every applied ERG target is whole watts and at least the 50 W floor (the trainer limits),
##   and the plan's targets apply from the first phase (no warm-up hold);
## - the VO2 session really rides its 110 % intervals (no duration limit holds it back);
## - the run writes one FIT per human slot that QaFitDecoder decodes with zero errors (CRCs,
##   cycling / virtual_activity), one record per second within 1 %, the FIT1 lap count (one per
##   lap-true phase plus the cool-down) and session totals equal to the recorder's.

const MAX_TICKS := int(3.0 * 3600.0 / 0.05)


func test_every_built_in_session_is_registered() -> void:
	# The GameRegistry autoload, not a private instance: a freed instance would also remove the
	# game translations the autoload registered (see S.ensure_game_strings).
	var reg := S.registry(self)
	assert_not_null(reg, "the GameRegistry autoload")
	if reg == null:
		return
	assert_true(
		reg.has_game(S.WORKOUT), "workout is a valid registered game: %s" % str(reg.invalid_games())
	)
	var m := reg.manifest(S.WORKOUT)
	var contents: Array = m.get("contents", [])
	for id in S.WORKOUT_SESSIONS:
		assert_has(contents, id, "BRIEF 3.7 session %s" % id)
	assert_eq(m.get("e2e_content", ""), "e2e")
	assert_eq(m.get("default_content", ""), "easy_30")
	assert_eq(m.get("zero_input_content", ""), "easy_30")


func test_compliant_rider_finishes_every_session(
	p: Variant = use_parameters(S.WORKOUT_SESSIONS)
) -> void:
	var content := str(p)
	var runner := start_runner(S.flags(content, report_path(content)))
	if runner == null:
		return
	var peer := S.human_peer(runner)
	var rider := human_rider(runner)
	if rider == null:
		return

	var limits: Array[String] = []
	var above_105_s := 0.0
	var plan: Array = []
	var ticks := 0
	while not runner.host.is_finished() and ticks < MAX_TICKS:
		runner.step()
		ticks += 1
		if plan.is_empty() and ticks <= 20:
			plan = S.plan_phases(runner.build_report(), peer)
		var st := rider.governor.status()
		var t := S.platform_t(runner, rider)
		if limits.size() < 20:
			limits.append_array(S.limit_problems(st, t))
		if str(st.get("mode", "")) == Wl.ERG and float(st.get("applied_pct", 0.0)) > 105.0 + S.EPS:
			above_105_s += Wl.SIM_DT
	assert_true(runner.host.is_finished(), "%s finished within %d ticks" % [content, MAX_TICKS])
	assert_false(plan.is_empty(), "%s: the rider's validated plan is in the report" % content)
	assert_eq(limits, [] as Array[String], "%s: trainer limits\n%s" % [content, first(limits)])
	assert_false(rider.governor.status().has("warmup_active"), "no warm-up in the status")
	if content == "vo2":
		assert_gt(
			above_105_s, 150.0, "vo2 really rides its 110 % intervals (a 180 s block above 105 %)"
		)

	var end_reason := runner.run_to_end()
	assert_eq(end_reason, "complete", "%s ends after its cool-down" % content)
	var written := runner.write_report()
	var report := S.read_json(written)
	assert_false(report.is_empty(), "%s: the report was written to %s" % [content, written])
	if report.is_empty():
		return

	var row := S.result_row(report, peer)
	assert_false(row.is_empty(), "%s: a results row for the rider" % content)
	var tib := float(row.get("time_in_band_pct", 0.0))
	assert_gte(tib, 90.0, "%s: time in band %.1f %% >= 90 %%" % [content, tib])
	var grade := str(S.results(report).get("grade", ""))
	assert_true(grade == "S" or grade == "A", "%s: grade %s is A or better" % [content, grade])

	var fits := S.fit_paths(report)
	assert_eq(fits.size(), 1, "%s: one FIT per human slot (none for the bot)" % content)
	var summary: Dictionary = rider.recorder.summary() if rider.recorder != null else {}
	var expected := S.expected_laps(report, peer)
	assert_gt(expected, 1, "%s: laps expected (intervals plus the cool-down)" % content)
	for f in fits:
		assert_true(FileAccess.file_exists(f), "%s exists" % f)
		var problems := S.fit_problems(f, summary, expected)
		assert_eq(problems, [] as Array[String], "%s: FIT\n%s" % [content, first(problems)])
