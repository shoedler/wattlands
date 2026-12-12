extends GutTest
## Lead-owned checks of the plan shapes and the directive helpers against the brief's safety rules
## (brief 2.3, 2.7, 2.9; BRIEF 4.5; Tank's own effort limits): every plan through the PlanValidator, the segment table,
## the drill, the power bands, the bank clamp, the warm-up boiler, haptic precedence, and the
## content envelope. Builders fix their code when one fails, never this file.

const F := preload("res://tests/games/tank/tank_fakes.gd")

## Brief 2.3 segment table (and 2.9 for the drill): [type, kind, duration_s, min_s, max_s].
const ASHFALL := [
	["hangar", "WARMUP", 180.0, 0.0, 0.0],
	["rollout", "WARMUP", 120.0, 0.0, 0.0],
	["advance", "WORK", 180.0, 90.0, 300.0],
	["gun_line", "WORK", 120.0, 60.0, 180.0],
	["checkpoint", "RECOVERY", 60.0, 0.0, 0.0],
	["advance", "WORK", 180.0, 90.0, 300.0],
	["gun_line", "WORK", 120.0, 60.0, 180.0],
	["checkpoint", "RECOVERY", 60.0, 0.0, 0.0],
	["advance", "WORK", 180.0, 90.0, 300.0],
	["gun_line", "WORK", 120.0, 60.0, 180.0],
	["checkpoint", "RECOVERY", 60.0, 0.0, 0.0],
	["boss", "WORK", 240.0, 120.0, 360.0],
]
const DRILL := [
	["hangar", "WARMUP", 30.0, 0.0, 0.0],
	["skirmish", "WARMUP", 70.0, 0.0, 0.0],
	["checkpoint", "RECOVERY", 30.0, 0.0, 0.0],
]
## v4: SPEC_TANK 3.8.
const AMBUSH := [
	["hangar", "WARMUP", 180.0, 0.0, 0.0],
	["rollout", "WARMUP", 120.0, 0.0, 0.0],
	["advance", "WORK", 120.0, 80.0, 160.0],
	["gun_line", "WORK", 90.0, 60.0, 120.0],
	["checkpoint", "RECOVERY", 60.0, 0.0, 0.0],
	["boss", "WORK", 150.0, 100.0, 190.0],
]


func _plans(content_id: String, crew: int) -> Dictionary:
	var ctx := F.make_ctx(crew, 0, content_id)
	var game: TankGame = autofree(F.make_game(ctx))
	return game.build_effort_plans()


func _content(mission: String = "ashfall_road") -> TankContent:
	return TankFixtures.content(mission)


## Every plan, every crew (v3: no rotation; seat replans are TankSeatPlan's tests): valid, no switch
## warning, the first 300 s within Tank's warm-up, and per rider every ERG <-> SIM switch >= 60 s apart with
## each open phase at its min_s and at its max_s (brief 2.3, BRIEF 4.5).
func test_every_plan_passes_the_validator_with_switches_60_s_apart() -> void:
	for content_id: String in F.manifest()["contents"]:
		for crew in [1, 2, 3, 4]:
			var plans := _plans(content_id, crew)
			for peer: int in plans:
				var at := "%s crew %d peer %d" % [content_id, crew, peer]
				var plan: EffortPlan = plans[peer]
				var v := PlanValidator.validate(plan)
				assert_true(v["ok"], "%s: %s" % [at, v["errors"]])
				assert_eq(v["warnings"], [], at)
				var final := PlanValidator.finalize(plan)
				assert_eq(final.phase(final.size() - 1).kind, Wl.COOLDOWN, at)
				for use_max in [false, true]:
					assert_gte(
						_min_switch_gap(final, use_max),
						60.0,
						"%s (open at %s)" % [at, "max" if use_max else "min"]
					)
				assert_true(_warmup_ok(plan), "%s: first 300 s within the warm-up" % at)


func _min_switch_gap(plan: EffortPlan, use_max: bool) -> float:
	var t := 0.0
	var last_switch := -INF
	var gap := INF
	var mode := ""
	for i in plan.size():
		var ph := plan.phase(i)
		if mode != "" and ph.mode != mode:
			gap = minf(gap, t - last_switch)
			last_switch = t
		mode = ph.mode
		t += (ph.max_s if use_max else ph.min_s) if ph.open_ended else ph.duration_s
	return gap


func _switches(plan: EffortPlan) -> int:
	var n := 0
	for i in range(1, plan.size()):
		if plan.phase(i).mode != plan.phase(i - 1).mode:
			n += 1
	return n


func _warmup_ok(plan: EffortPlan) -> bool:
	var t := 0.0
	for i in plan.size():
		var ph := plan.phase(i)
		if t < 300.0 and ph.mode == Wl.ERG:
			var r := ph.effective_range()
			if ph.target_pct > 65.0 or float(r[1]) > 65.0:
				return false
		t += ph.min_s if ph.open_ended else ph.duration_s
	return true


## Each segment's type, kind, duration_s, min_s and max_s exactly as the brief's table, in the
## mission file and in every rider's plan.
func test_every_segment_matches_the_brief_table() -> void:
	var tables := {"ashfall_road": ASHFALL, "drill": DRILL, "ambush_15": AMBUSH}
	for mission: String in tables:
		var want: Array = tables[mission]
		var segs := _content(mission).segments()
		assert_eq(segs.size(), want.size(), mission)
		for i in want.size():
			var s: Dictionary = segs[i]
			var got := [
				str(s["type"]),
				str(s["kind"]),
				float(s["duration_s"]),
				float(s.get("min_s", 0.0)),
				float(s.get("max_s", 0.0))
			]
			assert_eq(got, want[i], "%s segment %d" % [mission, i])
		for crew in [1, 2, 3]:
			var plans := _plans(mission, crew)
			for peer: int in plans:
				var plan: EffortPlan = plans[peer]
				for i in want.size():
					var ph := plan.phase(i)
					var w: Array = want[i]
					var got := [ph.kind, ph.duration_s, ph.min_s, ph.max_s, ph.lap]
					assert_eq(got, [w[1], w[2], w[3], w[4], true], "%s %d.%d" % [mission, peer, i])


## v4 (SPEC_TANK 3.5): nothing in a plan moves with the difficulty: the plan builder never reads it.
func test_the_plans_are_identical_on_every_difficulty_for_every_content() -> void:
	for content_id: String in F.manifest()["contents"]:
		for crew in [1, 4]:
			var want := {}
			for d: String in [TankIds.DIFF_AUTO, TankIds.DIFF_EASY, TankIds.DIFF_HARD]:
				var ctx := F.make_ctx(crew, 0, content_id)
				ctx.options["difficulty"] = d
				var game: TankGame = autofree(F.make_game(ctx))
				var plans := game.build_effort_plans()
				for peer: int in plans:
					var dump: Dictionary = (plans[peer] as EffortPlan).to_dict()
					if want.has(peer):
						assert_eq(dump, want[peer], "%s crew %d %s" % [content_id, crew, d])
					want[peer] = dump


## v4: every content's table holds the Repairs seat, inside the seat's envelope (ERG 55-70 %, BRIEF
## Tank's 65 % in a warm-up).
func test_every_content_has_a_repairs_plan_on_every_segment() -> void:
	for content_id: String in F.manifest()["contents"]:
		var c := _content(content_id)
		for s: Variant in c.segments():
			var e := c.plan_entry(TankIds.ENGINE_REPAIR, str(s["type"]))
			assert_false(e.is_empty(), "%s %s" % [content_id, s["type"]])
			assert_eq(str(e.get("mode", "")), Wl.ERG, "%s %s" % [content_id, s["type"]])
			var top := float(e.get("target_pct", 0.0))
			top = maxf(top, float(e.get("ramp_to_pct", 0.0)))
			if e.get("range_pct") is Array:
				top = maxf(top, float(e["range_pct"][1]))
			var cap := 70.0 if str(s.get("kind", "")) == Wl.WORK else 65.0
			assert_lte(top, cap, "%s %s" % [content_id, s["type"]])


## v4: Ambush's 15 minutes (SPEC_TANK 3.8): nominal 900 s, 780 s at the min_s, 1010 s at the max_s.
func test_ambush_15_is_fifteen_minutes_and_six_laps() -> void:
	var nominal := 180.0
	var lo := 180.0
	var hi := 180.0
	for w: Array in AMBUSH:
		nominal += float(w[2])
		lo += float(w[3]) if float(w[3]) > 0.0 else float(w[2])
		hi += float(w[4]) if float(w[4]) > 0.0 else float(w[2])
	assert_eq(nominal, 900.0)
	assert_eq(lo, 780.0)
	assert_eq(hi, 1010.0)
	for crew in [1, 2, 3, 4]:
		var plans := _plans("ambush_15", crew)
		for peer: int in plans:
			var plan: EffortPlan = plans[peer]
			var laps := 0
			for i in plan.size():
				if plan.phase(i).lap:
					laps += 1
			assert_eq(
				laps, 6, "crew %d: six segments; the platform's cool-down is the seventh" % crew
			)
			assert_eq(plan.nominal_length_s(), 720.0, "crew %d: 900 s with the cool-down" % crew)


## The drill (brief 2.9): 130 s, at most one ERG <-> SIM switch per rider (the cool-down included),
## dynamo ERG 50% then 55% in [55, 65], every ERG inside the warm-up limit.
func test_the_drill_switches_mode_at_most_once_and_ends_at_130_s() -> void:
	for crew in [1, 2, 3]:
		var plans := _plans("drill", crew)
		for peer: int in plans:
			var plan: EffortPlan = plans[peer]
			var at := "crew %d peer %d" % [crew, peer]
			var total := 0.0
			for i in plan.size():
				total += plan.phase(i).duration_s
				var r := plan.phase(i).effective_range()
				if plan.phase(i).mode == Wl.ERG:
					assert_lte(float(r[1]), 65.0, "%s phase %d" % [at, i])
			assert_eq(total, 130.0, at)
			var final := PlanValidator.finalize(plan)
			assert_lte(_switches(final), 1, at)
			if str(plan.phase(1).meta["engine"]) == TankIds.ENGINE_DYNAMO:
				assert_eq(plan.phase(0).target_pct, 50.0, at)
				assert_eq(plan.phase(1).target_pct, 55.0, at)
				assert_eq(plan.phase(1).effective_range(), [55.0, 65.0], at)


## The power band is the tempo band only for the diesel in WORK SIM phases; every
## WARMUP (the depot, the drill's depot and skirmish), RECOVERY (checkpoints) and ERG phase, and
## the steam engine, clear it.
func test_power_bands_are_cleared_outside_work_sim_drivers() -> void:
	for mission: String in ["ashfall_road", "drill"]:
		var c := _content(mission)
		for crew in [1, 2, 3]:
			var plans := _plans(mission, crew)
			for peer: int in plans:
				var plan: EffortPlan = plans[peer]
				for i in plan.size():
					var ph := plan.phase(i)
					var pb := TankDirector.power_band_pct(c, ph)
					var at := "%s crew %d peer %d phase %d" % [mission, crew, peer, i]
					var drives := str(ph.meta["engine"]) == "diesel"
					if ph.kind == Wl.WORK and ph.mode == Wl.SIM and drives:
						assert_eq(pb, [76.0, 105.0] as Array[float], at)
					else:
						assert_eq(pb, [0.0, 0.0] as Array[float], at)


## Pattern 1: the bank target is clamped to the phase's range before any step limit: a drained
## bank in the drill's skirmish never asks above 65%, a full one never below 55%.
func test_bank_targets_stay_inside_the_phase_range() -> void:
	var drill := _content("drill")
	var skirmish := TankPlanBuilder.phase_for(drill, drill.segment(1), TankIds.ENGINE_DYNAMO, 1)
	var ashfall := _content()
	var advance := TankPlanBuilder.phase_for(ashfall, ashfall.segment(2), TankIds.ENGINE_DYNAMO, 2)
	for bank in range(-10, 111, 5):
		var b := float(bank)
		var s := TankDirector.bank_target_pct(drill, b, skirmish)
		assert_between(s, 55.0, 65.0, "drill skirmish bank %d" % bank)
		var a := TankDirector.bank_target_pct(ashfall, b, advance)
		assert_between(a, 55.0, 100.0, "advance bank %d" % bank)
	assert_eq(TankDirector.bank_target_pct(drill, 0.0, skirmish), 65.0)
	assert_eq(TankDirector.bank_target_pct(ashfall, 0.0, advance), 100.0)
	assert_eq(TankDirector.bank_target_pct(ashfall, 100.0, advance), 55.0)
	assert_almost_eq(TankDirector.bank_target_pct(ashfall, 50.0, advance), 77.5, 1e-6)


## Pattern 3: 3% x min(pressure, 1) in Tank's warm-up (never above +3%), 8% x min(pressure, 1) in
## WORK, each rounded down to the boiler's 4 notches; 0 while loaded or cycling.
func test_the_boiler_grade_never_passes_its_cap() -> void:
	var c := _content()
	assert_eq(TankDirector.boiler_grade_pct(c, 104.0, true, false), 3.0, "depot overshoot")
	assert_eq(TankDirector.boiler_grade_pct(c, 50.0, true, false), 1.5)
	assert_eq(TankDirector.boiler_grade_pct(c, 150.0, false, false), 8.0, "Overpressure")
	assert_eq(TankDirector.boiler_grade_pct(c, 50.0, false, false), 4.0)
	assert_eq(TankDirector.boiler_grade_pct(c, 80.0, false, true), 0.0, "loaded or cycling")
	for p in range(0, 151, 10):
		assert_lte(TankDirector.boiler_grade_pct(c, float(p), true, false), 3.0)


## Pattern 3's notches: the grade steps 0, 2, 4, 6, 8% at 0, 25, 50, 75, 100% pressure and holds
## between them, so each step is a clunk the Loader feels rather than a slope.
func test_the_boiler_grade_comes_in_notches() -> void:
	var c := _content()
	var want := {0: 0.0, 24: 0.0, 25: 2.0, 49: 2.0, 50: 4.0, 74: 4.0, 75: 6.0, 99: 6.0, 100: 8.0}
	for p: int in want:
		assert_almost_eq(
			TankDirector.boiler_grade_pct(c, float(p), false, false), want[p], 1e-9, "%d%%" % p
		)
	assert_almost_eq(TankDirector.boiler_grade_pct(c, 74.0, true, false), 1.5, 1e-9, "warm-up")


## Brief 2.7: a Behemoth main-gun hit is the boss_hit jolt, never also a damage-sized one; one
## crew-wide jolt per tick, the strongest of the tick's hits; a hit on an enemy is no jolt.
func test_haptic_precedence() -> void:
	var c := _content()
	var boss := TankEvents.hit(TankEvents.ON_TANK, 0, 20.0, TankIds.SHELL_BOSS_MAIN, 0.0, 0.0)
	var heavy := TankEvents.hit(TankEvents.ON_TANK, 0, 12.0, TankIds.SHELL_ENEMY, 4.0, 0.0)
	var shell := TankEvents.hit(TankEvents.ON_TANK, 0, 4.0, TankIds.SHELL_ENEMY, 0.0, 0.0)
	var graze := TankEvents.hit(TankEvents.ON_TANK, 0, 1.0, TankIds.SHELL_ENEMY, 0.0, 0.0)
	var dud := TankEvents.hit(TankEvents.ON_TANK, 0, 0.0, TankIds.SHELL_ENEMY, 0.0, 0.0)
	var on_enemy := TankEvents.hit(TankEvents.ON_ENEMY, 7, 50.0, TankIds.SHELL_HEAVY, 0.0, 0.0)
	assert_false(TankEvents.is_tank_hit(boss, 1.0), "the boss gun is not a damage-sized jolt")
	assert_true(TankEvents.is_boss_main_hit(boss))
	assert_true(TankEvents.is_tank_hit(heavy, 8.0), "pre-berm damage counts")
	assert_eq(TankDirector.crew_haptic(c, [heavy, boss]), TankDirector.HAPTIC_BOSS_HIT)
	assert_eq(TankDirector.crew_haptic(c, [boss, heavy]), TankDirector.HAPTIC_BOSS_HIT)
	assert_eq(TankDirector.crew_haptic(c, [shell, heavy, graze]), TankDirector.HAPTIC_HEAVY)
	assert_eq(TankDirector.crew_haptic(c, [graze, shell]), TankDirector.HAPTIC_HIT)
	assert_eq(TankDirector.crew_haptic(c, [graze, on_enemy]), TankDirector.HAPTIC_GRAZE)
	assert_eq(TankDirector.crew_haptic(c, [dud, on_enemy]), TankDirector.HAPTIC_NONE)
	var none: Array[Dictionary] = []
	assert_eq(TankDirector.crew_haptic(c, none), TankDirector.HAPTIC_NONE)


## Tank's effort design: each number that carries a brief 2.3 / 2.7 check, pushed past its bound,
## is named by the validators (tuning moves within it, never past it).
func test_the_validators_hold_the_safety_envelope() -> void:
	var cases: Array = [
		["stations", "boiler.grade_pct", 9, "boiler.grade_pct: must be <= 8"],
		["stations", "boiler.warmup_grade_pct", 3.5, "boiler.warmup_grade_pct: must be <="],
		["stations", "boiler.notches", 0, "boiler.notches"],
		["stations", "boiler.notches", 2.5, "boiler.notches: a whole number"],
		["stations", "boiler.min_interval_s", 0.5, "boiler.min_interval_s"],
		["stations", "terrain.warmup_grade_pct.1", 2.5, "terrain.warmup_grade_pct.1"],
		["stations", "terrain.warmup_grade_pct.0", -1.0, "terrain.warmup_grade_pct.0"],
		["stations", "terrain.send_every_s", 0.25, "terrain.send_every_s"],
		["stations", "haptics.hit.haptic", 2.5, "haptics.hit.haptic: stronger than"],
		["stations", "haptics.heavy_hit.haptic", 13.0, "haptics.boss_hit.haptic: stronger than"],
		["stations", "haptics.boss_hit.duration_s", 9, "haptics.boss_hit.duration_s: 0.5..3"],
		["stations", "haptics.graze.duration_s", 0.25, "haptics.graze.duration_s: 0.5..3"],
		["stations", "haptics.hit.pull_s", 4.0, "haptics.hit.pull_s: 0.5..3"],
		["stations", "haptics.boss_hit.duration_s", 0.75, "boss_hit.duration_s: no shorter"],
		["stations", "haptics.heavy_hit.min_damage", 3, "heavy_hit.min_damage: more than"],
		["stations", "haptics.heavy_hit.pull", 20.0, "haptics.heavy_hit.pull: stronger than"],
		["stations", "haptics.hit.pull", -5.0, "haptics.hit.pull: > 0"],
		["stations", "haptics.graze.pull", 10.0, "haptics.graze: pull and pull_s"],
		["stations", "haptics.boss_hit.pull_s", null, "haptics.boss_hit: pull and pull_s"],
		["stations", "arc.max_step_pts", 12, "arc.max_step_pts"],
		["stations", "arc.substep_s", 0.5, "arc.substep_s"],
		["stations", "arc.substeps", 2, "arc.max_step_pts / arc.substeps"],
		["stations", "arc.base_pct", 45, "arc.base_pct"],
		["stations", "arc.span_pct", 40, "arc: base_pct + span_pct"],
		["stations", "haptics.gap_s", 0.25, "haptics.gap_s"],
		["stations", "bank.max_step_pts", 12, "bank.max_step_pts"],
		["stations", "bank.substep_s", 0.5, "bank.substep_s"],
		["stations", "bank.substeps", 1, "bank.max_step_pts / bank.substeps"],
		["stations", "bank.substeps", 2, "bank.max_step_pts / bank.substeps"],
		["stations", "bank.max_step_pts", 12, "bank.max_step_pts / bank.substeps"],
		["stations", "bank.base_pct", 45, "bank.base_pct"],
		["stations", "bank.span_pct", 50, "base_pct + span_pct"],
		["stations", "bank.clamp_to_range", false, "bank.clamp_to_range"],
		["stations", "plans.checkpoint.target_pct", 55, "plans.checkpoint: must be exactly ERG 50"],
		["stations", "drill_plans.checkpoint.mode", "SIM", "drill_plans.checkpoint: must be"],
		["stations", "drill_plans.dynamo.skirmish.range_pct", [55, 70], "skirmish: warm-up ERG"],
		["tanks", "steam.below_band_cap_pct", 95, "steam.below_band_cap_pct: at most 90"],
		["stations", "plans.dynamo.hangar.ramp_to_pct", 70, "plans.dynamo.hangar: warm-up ERG"],
		["stations", "plans.dynamo.rollout.ramp_to_pct", 70, "plans.dynamo.rollout: warm-up ERG"],
		["stations", "plans.arc.rollout.target_pct", 66, "plans.arc.rollout: warm-up ERG"],
		["stations", "plans.dynamo.boss.range_pct", [55, 105], "plans.dynamo.boss: every ERG"],
		["stations", "plans.steam.gun_line", null, "plans.steam.gun_line: missing"],
		["stations", "drill_plans.diesel.skirmish", null, "drill_plans.diesel.skirmish: missing"],
		["stations", "rotation", {}, "stations.json rotation: retired in v3"],
		["stations", "start_engines.landship", ["diesel", "dynamo", "dynamo", "arc"], "distinct"],
		["tanks", "in_band.sim_ftp_pct", [76, 110], "in_band.sim_ftp_pct: must lie in 50..105"],
		["mission", "segments.3.max_s", 200, "segments[3] max_s: a 90% gun line"],
		["mission", "segments.2.terrain.2", [300, 7], "segments[2] terrain: grade"],
		["mission", "segments.1.terrain.2", [300, 2.5], "segments[1] terrain: grade"],
		[
			"mission",
			"segments.0.drills.2.to_s",
			175,
			"segments[0] drills: a drill ends before the countdown"
		],
		["mission", "segments.0.duration_s", 15, "segments[0]: a hangar lasts at least 20 s"],
	]
	for case: Array in cases:
		var f := TankContent.read_files("ashfall_road")
		_set_path(f[case[0]], str(case[1]), case[2])
		var c := TankContent.from_dicts(f, "ashfall_road")
		assert_false(c.ok(), "%s = %s must be refused" % [case[1], case[2]])
		assert_string_contains("\n".join(c.errors), str(case[3]))


## A number past its bound in the mission and stations together (validate_cross): a gun line
## stretched past 180 s at ERG 90%, a mission segment type the plan table lacks. (v3: the start
## seats are checked in validate_stations: four distinct known seats, in any order.)
func test_the_cross_file_checks_name_what_is_wrong() -> void:
	var order := TankContent.read_files("ashfall_road")
	order["stations"]["start_engines"]["landship"] = ["dynamo", "diesel", "feed", "steam"]
	var ok := TankContent.from_dicts(order, "ashfall_road")
	assert_eq(ok.errors, [] as Array[String], "slots may start on any seats of the tank")
	var g := TankContent.read_files("drill")
	g["mission"]["segments"][1]["type"] = "advance"
	g["mission"]["segments"][1]["kind"] = "WORK"
	g["mission"]["segments"][1]["min_s"] = 35
	g["mission"]["segments"][1]["max_s"] = 70
	var d := TankContent.from_dicts(g, "drill")
	assert_string_contains("\n".join(d.errors), "advance is not in stations.json drill_plans")


## Sets a dotted path (numeric parts index arrays); null erases the key.
func _set_path(d: Variant, path: String, value: Variant) -> void:
	var parts := path.split(".")
	var cur: Variant = d
	for i in parts.size() - 1:
		cur = cur[int(parts[i])] if cur is Array else cur[parts[i]]
	var last := parts[parts.size() - 1]
	if cur is Array:
		cur[int(last)] = value
	elif value == null:
		(cur as Dictionary).erase(last)
	else:
		cur[last] = value
