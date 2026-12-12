extends GutTest
## The boat physics inside the rules: a hooked fish tows the boat (tension from size, stamina,
## strain, runs and slack), every run steps to its peak with a haptic pull and raises F_SURGE, the
## reel-in progress follows the line, and the snapshot carries heave, planing, tow, prop depth
## and reel-in.

const H := preload("res://tests/games/fishing/rules/fishing_rules_harness.gd")
const S := preload("res://src/games/fishing/contracts/fishing_snapshot_schema.gd")


func _fight(species: String, runs: int, kg: float = -1.0) -> H:
	var probe := H.new()
	probe.content = H.load_content("base_60")
	var one: Array[FishingPlanSlot] = [H.make_slot(probe.content, species, 0, 220.0, runs, kg)]
	var h := H.new()
	h.setup("base_60", 1, 5, [one])
	h.follow_band[0] = true
	assert_true(h.run_to_action(0, FishingConst.A_FIGHT, 1200.0), "the fight starts")
	return h


## The runs' haptic pulls (the Troll's strike is a pull too, but not a run's).
func _pulls(h: H) -> Array:
	var out := []
	for d: Array in h.directives:
		var dd: Dictionary = d[2]
		if dd.has("haptic_pull") and dd.get("reason") != "strike":
			out.append(d)
	return out


## Steps until the first run starts; returns its time (-1 none within max_s).
func _to_first_run(h: H, max_s: float) -> float:
	var l := h.rider()
	var t_end := h.state.t + max_s
	while l.action == FishingConst.A_FIGHT and h.state.t < t_end:
		h.step()
		if l.fish.run_active:
			return h.state.t
	return -1.0


func test_a_run_steps_to_its_peak_with_a_pull_sized_by_the_fish_and_shows_the_surge() -> void:
	var h := _fight("tuna", 3, 60.0)
	var l := h.rider()
	assert_eq(_pulls(h).size(), 0, "no pull before the run")
	var t := _to_first_run(h, 600.0)
	assert_gt(t, 0.0, "the tuna runs")
	assert_true(l.surging)
	var row: Array = FishingSnapshot.encode(h.state)["R"][0]
	assert_true(int(row[S.R_FLAGS]) & S.F_SURGE != 0, "F_SURGE on")
	var size := sqrt(60.0 / 200.0)
	assert_almost_eq(l.tow_n, FishingConst.TOW_MAX_N * size, 1e-3, "the line snaps taut")
	h.run(0.5)
	var pulls := _pulls(h)
	assert_eq(pulls.size(), 1, "one request as the run starts")
	var d: Dictionary = pulls[0][2]
	assert_lte(float(pulls[0][0]) - t, 0.5 + 1e-6, "at once")
	assert_eq(int(pulls[0][1]), h.players[0].peer_id)
	assert_eq(str(d["mode"]), "ERG")
	assert_eq(str(d["reason"]), "run")
	assert_almost_eq(
		float(d["target_pct"]), l.slots[0].run_peak_pct(0), 1e-6, "straight to the peak"
	)
	assert_almost_eq(float(d["haptic_pull"]), 34.0, 1e-6, "60 kg: 34 % FTP")
	assert_almost_eq(
		float(pulls[0][0]) + float(d["duration_s"]),
		l.fish.run_end_t,
		0.051,
		"the pull and the peak let go together at the run's end"
	)
	var dir := EffortDirective.from_dict(d)
	assert_almost_eq(dir.haptic_pull, 34.0, 1e-6, "a valid EffortDirective field")
	h.run(FishingConst.SURGE_S)
	assert_false(l.surging, "the surge cue lasts 2 s")
	row = FishingSnapshot.encode(h.state)["R"][0]
	assert_eq(int(row[S.R_FLAGS]) & S.F_SURGE, 0)
	assert_lt(l.tow_n, FishingConst.TOW_MAX_N * size, "back to the run's pull")


func test_every_run_carries_one_pull_for_its_whole_length() -> void:
	var h := _fight("tuna", 3, 60.0)
	var l := h.rider()
	while l.action == FishingConst.A_FIGHT and h.state.t < 3000.0:
		h.step()
	var pulls := _pulls(h)
	var runs := h.events_of(FishingEvents.RUN)
	assert_gt(runs.size(), 0)
	assert_eq(pulls.size(), runs.size(), "one pull per run")
	for k in pulls.size():
		var d: Dictionary = pulls[k][2]
		var run_s := float(runs[k]["ms"]) / 1000.0
		assert_between(float(d["duration_s"]), run_s - 0.55, run_s + 1e-6, "the run's length")


func test_the_pull_grows_with_the_fish_and_opted_out_riders_get_none() -> void:
	assert_almost_eq(FishingFight.run_pull_pct(1.0), 20.0, 1e-6, "the smallest: 20 %")
	assert_almost_eq(FishingFight.run_pull_pct(13.0), 23.7, 1e-6, "a 13 kg mahi")
	assert_almost_eq(FishingFight.run_pull_pct(200.0), 50.0, 1e-6, "size 1: 50 %")
	assert_almost_eq(FishingFight.run_pull_pct(400.0), 50.0, 1e-6, "and no more")
	var h := _fight("mahi", 2, 12.0)
	var t := _to_first_run(h, 600.0)
	assert_gt(t, 0.0, "the mahi runs")
	assert_true(h.rider().surging, "every run surges")
	h.run(0.5)
	assert_almost_eq(float(_pulls(h)[0][2]["haptic_pull"]), FishingFight.run_pull_pct(12.0), 1e-6)
	var off := _fight("tuna", 3, 60.0)
	off.rider().haptics_on = false
	assert_gt(_to_first_run(off, 600.0), 0.0)
	assert_true(off.rider().surging, "the cue still shows")
	off.run(0.5)
	assert_eq(_pulls(off).size(), 0, "opted out: no pull")
	var runs := off.directives.filter(func(x: Array) -> bool: return x[2]["reason"] == "run")
	assert_eq(runs.size(), 1, "the run's peak still goes out")


func test_the_fish_tows_the_boat_toward_it_during_the_fight() -> void:
	var h := _fight("tuna", 0, 60.0)
	var l := h.rider()
	h.run(2.0)
	var x0 := l.x_m
	var top_v := 0.0
	var top_tow := 0.0
	for i in 600:
		h.step()
		top_v = maxf(top_v, absf(l.v_mps))
		top_tow = maxf(top_tow, l.tow_n)
	gut.p("towed %.1f m in 30 s, top %.2f m/s, tension up to %.0f N" % [x0 - l.x_m, top_v, top_tow])
	assert_gt(top_tow, 0.0)
	assert_lte(top_tow, FishingConst.TOW_MAX_N)
	assert_lt(l.x_m, x0, "toward the fish behind the stern")
	assert_lt(top_v, 1.5, "slowly")
	assert_gt(l.prop_depth_m, FishingConst.PROP_REST_M, "the stern pulled down")
	l.fish.off_line = true
	l.fish.replace_at_t = h.state.t + FishingConst.REPLACEMENT_DELAY_S
	h.step()
	assert_eq(l.tow_n, 0.0, "no fish on the line, no tension")


func test_reel_in_progress_follows_the_line_to_the_boat() -> void:
	var h := _fight("tuna", 0, 60.0)
	var l := h.rider()
	var lo := 1.0
	var hi := 0.0
	while l.action == FishingConst.A_FIGHT and h.state.t < 3000.0:
		h.step()
		var full := Vector2(maxf(l.fish.d_max, l.fish.d), l.fish.hook_depth_m).length()
		assert_almost_eq(l.reel, 1.0 - l.line_m() / full, 1e-6)
		lo = minf(lo, l.reel)
		hi = maxf(hi, l.reel)
	assert_eq(l.action, FishingConst.A_LAND, "fought to the landing")
	gut.p("reel-in over the fight: %.2f .. %.2f" % [lo, hi])
	assert_gt(hi, 0.7, "near the boat at the end of the fight")
	var row: Array = FishingSnapshot.encode(h.state)["R"][0]
	assert_eq(int(row[S.R_REEL]), S.u8(l.reel), "R_REEL")
	assert_eq(int(row[S.R_LINE_DM]), roundi(l.line_m() * 10.0), "the distance number")
	while l.action == FishingConst.A_LAND and h.state.t < 3000.0:
		h.step()
		if l.fish.d <= 0.0 and l.fish.z <= 0.0:
			break
	assert_almost_eq(l.reel, 1.0, 1e-6, "aboard: all reeled in")
	assert_eq(l.tow_n, 0.0)


func test_the_snapshot_carries_the_hull_and_a_client_gets_it_back() -> void:
	var h := H.new()
	h.setup("roam_30", 1, 3)
	h.drive_w[0] = 300.0
	h.run(30.0)
	var l := h.rider()
	assert_true(l.planing, "300 W planes in the drive-out")
	var snap := FishingSnapshot.encode(h.state)
	var row: Array = snap["R"][0]
	assert_eq(row.size(), S.R_COLUMNS)
	assert_eq(int(row[S.R_HEAVE_CM]), roundi(l.heave_m * 100.0))
	assert_eq(int(row[S.R_PLANE]), 255)
	assert_eq(int(row[S.R_TOW]), 0)
	assert_eq(int(row[S.R_PROP_CM]), roundi(l.prop_depth_m * 100.0))
	assert_gte(int(row[S.R_PROP_CM]), roundi(FishingConst.PROP_MIN_M * 100.0))
	assert_eq(int(row[S.R_REEL]), 0, "no fish on")
	var other := H.new()
	other.setup("roam_30", 1, 3)
	var c := other.rider()
	FishingSnapshot.apply(other.state, JSON.parse_string(JSON.stringify(snap)))
	assert_almost_eq(c.heave_m, l.heave_m, 0.006)
	assert_almost_eq(c.plane, 1.0, 1e-6)
	assert_true(c.planing)
	assert_almost_eq(c.prop_depth_m, l.prop_depth_m, 0.006)
	assert_eq(c.tow_n, 0.0)
	assert_eq(c.reel, 0.0)
