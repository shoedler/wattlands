extends GutTest
## TankDirector against brief 2.3 directive patterns 1-7 and 2.7 haptics: every directive's exact
## dictionary, the bank's sub-step slew, the boiler steps, terrain at 2 Hz, the cadence and power
## bands, the haptic rules, end_phase, nothing SIM-only in an ERG phase and nothing in the
## cool-down. Crew 3 on the v3 landship (no rotation): peer 1 drives the diesel, peer 2 the dynamo,
## peer 3 the steam engine in every phase; the solo rider (crew 1) is peer 1 on the diesel. (v3
## retired the Bulwark's hoist pattern and its tests.)

const H := preload("res://tests/games/tank/effort/tank_effort_harness.gd")

## ashfall_road phase indexes.
const HANGAR := 0
const ROLLOUT := 1
const ADV1 := 2
const GUN1 := 3
const CP1 := 4
const BOSS := 11
const COOLDOWN := 12
## 10 / 3: a bank update of <= 10 points in three sub-steps 1 s apart (brief: "<= 3.3% FTP/s").
const BANK_RATE := 10.0 / 3.0


func _h(crew: int = 3, mission: String = "ashfall_road") -> H:
	var h := H.new()
	h.build(crew, mission)
	return h


func _dyn(h: H) -> TankDynamoState:
	return h.state.station(TankIds.ENGINE_DYNAMO) as TankDynamoState


func _steam(h: H) -> TankSteamState:
	return h.state.station(TankIds.ENGINE_STEAM) as TankSteamState


func _hit(dmg: float) -> Dictionary:
	return TankEvents.hit(TankEvents.ON_TANK, 0, dmg, TankIds.SHELL_ENEMY, 0.0, 0.0)


func _boss_hit() -> Dictionary:
	return TankEvents.hit(TankEvents.ON_TANK, 0, 20.0, TankIds.SHELL_BOSS_MAIN, 0.0, 0.0)


func _ev(list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in list:
		out.append(e)
	return out


func _bank_dict(pct: float) -> Dictionary:
	return {"mode": "ERG", "target_pct": pct, "duration_s": 0.0, "reason": "bank", "source": "tank"}


func _grade_dict(grade: float, reason: String) -> Dictionary:
	return {
		"mode": "SIM", "mode_grade": grade, "duration_s": 0.0, "reason": reason, "source": "tank"
	}


func _haptic_dict(haptic: float, duration: float, reason: String) -> Dictionary:
	return {
		"mode": "SIM", "haptic": haptic, "duration_s": duration, "reason": reason, "source": "tank"
	}


## Asserts `got` ([tick, dict] rows) equals `want` ([tick, dict] rows), floats within 1e-6.
func _assert_rows(got: Array, want: Array, at: String) -> void:
	assert_eq(got.size(), want.size(), "%s: %d rows" % [at, want.size()])
	for i in mini(got.size(), want.size()):
		assert_eq(int(got[i][0]), int(want[i][0]), "%s row %d tick" % [at, i])
		var g: Dictionary = got[i][1]
		var w: Dictionary = want[i][1]
		assert_eq(_sorted(g.keys()), _sorted(w.keys()), "%s row %d keys" % [at, i])
		for k: String in w:
			if w[k] is float:
				assert_almost_eq(
					float(g.get(k, NAN)), float(w[k]), 1e-6, "%s row %d %s" % [at, i, k]
				)
			else:
				assert_eq(g.get(k), w[k], "%s row %d %s" % [at, i, k])


func _sorted(a: Array) -> Array:
	var out := a.duplicate()
	out.sort()
	return out


## The rows of `rows` ([tick, ...]) with t0 <= tick < t1.
func _between(rows: Array, t0: int, t1: int) -> Array:
	var out: Array = []
	for r: Array in rows:
		if int(r[0]) >= t0 and int(r[0]) < t1:
			out.append(r)
	return out


## The requests to `peer`.
func _to(h: H, peer: int) -> Array:
	var out: Array = []
	for r: Array in h.requests:
		if int(r[1]) == peer:
			out.append(r)
	return out


## The haptic requests.
func _haptics(h: H) -> Array:
	var out: Array = []
	for r: Array in h.requests:
		if (r[2] as Dictionary).has("haptic"):
			out.append(r)
	return out


# --- Pattern 1: the bank -------------------------------------------------------------------------


## A drained bank in Stage 1's Advance: target 100%, reached from the planned 55% in updates of
## <= 10 points every 5 s, each in three sub-steps 1 s apart.
func test_bank_updates_climb_in_three_sub_steps() -> void:
	var h := _h()
	_dyn(h).bank = 0.0
	h.run_s(ADV1, 30.0)
	var want: Array = []
	var cur := 55.0
	for update in 5:
		var goal := minf(cur + 10.0, 100.0)
		for k in 3:
			var pct := cur + (goal - cur) * float(k + 1) / 3.0 if k < 2 else goal
			want.append([update * 100 + k * 20, _bank_dict(pct)])
		cur = goal
	_assert_rows(h.sent(2, "bank"), want, "bank")
	assert_almost_eq(float(want[-1][1]["target_pct"]), 100.0, 1e-9)
	assert_eq(_to(h, 2).size(), 15)


## A phase the rider enters through the platform's switch ramp (SIM -> ERG: a move to the Gun) keeps
## the entered target for its first full 5 s cycle in ERG (S9), then the bank pattern runs as before.
func test_a_ramped_erg_entry_keeps_its_target_for_a_cycle() -> void:
	var h := _h()
	_dyn(h).bank = 0.0
	h.applied_mode[2] = Wl.SIM
	h.run_s(ADV1, 1.0)
	h.applied_mode.erase(2)
	h.run_s(ADV1, 8.95)
	assert_eq(h.sent(2, "bank"), [], "the first cycle after the ramp keeps the entered target")
	h.run_s(ADV1, 1.0)
	assert_eq(h.sent(2, "bank").size(), 1, "then the bank pattern as before")


## A full bank asks the planned 55% (nothing to send); a refilling bank falls by <= 10 points an
## update too.
func test_bank_falls_in_steps_and_holds_when_full() -> void:
	var h := _h()
	_dyn(h).bank = 100.0
	h.run_s(ADV1, 12.0)
	assert_eq(h.sent(2, "bank"), [], "full bank: the plan's 55% stands")
	_dyn(h).bank = 0.0
	h.run_s(ADV1, 18.0)  # updates at 15, 20, 25 s: up to 85
	_dyn(h).bank = 100.0
	h.clear()
	h.run_s(ADV1, 10.0)
	var rows := h.sent(2, "bank")
	assert_eq(rows.size(), 6)
	assert_almost_eq(float(rows[2][1]["target_pct"]), 75.0, 1e-9, "-10 in the first update")
	assert_almost_eq(float(rows[5][1]["target_pct"]), 65.0, 1e-9, "-10 in the next")


## Sub-step slew math: whatever the bank does, consecutive targets move <= 10/3% FTP and are >= 1 s
## apart (<= 3.3% FTP/s, so <= 30 W/s up to FTP 900 W), each update moves <= 10 points, and every
## target stays inside the phase's range.
func test_bank_slew_is_at_most_a_third_of_ten_points_a_second() -> void:
	var h := _h()
	for i in roundi(240.0 / Wl.SIM_DT):
		_dyn(h).bank = 50.0 + 50.0 * sin(float(i) * Wl.SIM_DT / 9.0)
		h.step(ADV1)
	var rows := h.sent(2, "bank")
	assert_gt(rows.size(), 20)
	var prev_t := -1000
	var prev := 55.0
	for r: Array in rows:
		var pct := float(r[1]["target_pct"])
		assert_between(pct, 55.0, 100.0)
		assert_lte(absf(pct - prev), BANK_RATE + 1e-9)
		assert_gte(int(r[0]) - prev_t, 20, "sub-steps >= 1 s apart")
		assert_lte(absf(pct - prev) / 100.0 * 900.0, 30.0 + 1e-6, "<= 30 W/s at FTP 900")
		prev_t = int(r[0])
		prev = pct
	for u in range(0, h.tick, 100):
		var inside := _between(rows, u, u + 100)
		if inside.size() > 1:
			var first := float(inside[0][1]["target_pct"])
			var last := float(inside[-1][1]["target_pct"])
			assert_lte(absf(last - first), 10.0 * 2.0 / 3.0 + 1e-9, "one update <= 10 points")


## The bank never runs in the depot (the plan's ramp), checkpoints, or for the Drive seat (SIM);
## it runs in the gun line and the boss for the dynamo, and the drill's skirmish clamps it to 65%.
func test_bank_only_in_dynamo_phases_with_a_range() -> void:
	var h := _h()
	_dyn(h).bank = 0.0
	h.run_s(HANGAR, 12.0)
	h.run_s(CP1, 12.0)
	for r: Array in h.requests:
		assert_ne(str(r[2].get("reason")), "bank", "no bank in the depot or a checkpoint")
	h.clear()
	h.run_s(GUN1, 6.0)
	assert_eq(h.sent(1, "bank"), [], "the Drive seat digs in SIM flat")
	assert_eq(h.sent(2, "bank").size(), 4, "the dynamo's gun line: 0, 1, 2 and 5 s")
	var d := _h(2, "drill")
	_dyn(d).bank = 0.0
	d.run_s(0, 10.0)
	assert_eq(d.sent(2, "bank"), [], "drill depot")
	d.run_s(1, 30.0)
	var rows := d.sent(2, "bank")
	assert_gt(rows.size(), 0)
	for r: Array in rows:
		assert_between(float(r[1]["target_pct"]), 55.0, 65.0, "drill skirmish range")
	assert_almost_eq(float(rows[-1][1]["target_pct"]), 65.0, 1e-9)


## A refused bank sub-step does not move the director's idea of the target.
func test_a_refused_bank_step_is_not_counted() -> void:
	var h := _h()
	var refusing := RefusingDirectives.new()
	h.ctx.directives = refusing
	_dyn(h).bank = 0.0
	refusing.refuse_reason = "bank"
	h.run_s(ADV1, 5.0)
	refusing.refuse_reason = ""
	h.run_s(ADV1, 1.0)
	var rows := h.sent(2, "bank")
	assert_eq(rows.size(), 4, "3 refused, then the first sub-step of the next update")
	assert_almost_eq(float(rows[3][1]["target_pct"]), 55.0 + BANK_RATE, 1e-9, "from 55 again")


## S1: a rider on reserve gets no bank update; after it is back the first update is again within
## 10 / 3 points of what its governor holds (a restarted client resumes at the plan's 55%, an
## in-process one at what it held), however far the bank target ran while it was away.
func test_bank_restarts_from_the_held_target_after_a_reserve() -> void:
	for how in ["dropped", "afk"]:
		for held in [55.0, 58.0]:
			var h := _h()
			_dyn(h).bank = 0.0
			h.run_s(ADV1, 10.0)
			h.clear()
			if how == "dropped":
				h.connected[2] = false
			else:
				h.afk[2] = true
			h.run_s(ADV1, 30.0)
			assert_eq(h.sent(2, "bank"), [], "%s: nothing is sent to a rider on reserve" % how)
			if how == "dropped":
				h.connected[2] = true
			else:
				h.afk[2] = false
			h.held_pct[2] = held
			_dyn(h).bank = 50.0  # the goal moves: 77.5%
			h.run_s(ADV1, 30.0)
			var rows := h.sent(2, "bank")
			assert_gt(rows.size(), 3, "%s: the bank follows again" % how)
			var prev: float = held
			for r: Array in rows:
				var pct := float(r[1]["target_pct"])
				assert_lte(absf(pct - prev), BANK_RATE + 1e-9, "%s/%s: from %s" % [how, held, prev])
				prev = pct
			assert_lte(float(rows[0][1]["target_pct"]), held + BANK_RATE + 1e-9)
			assert_almost_eq(prev, 77.5, 1e-9, "and reaches the bank's target")


## The bank restarts from the plan when the returning rider's governor reports no ERG target, and
## else from the applied target as it is: the governor scales nothing for an unverified FTP, so
## nothing is undone (an unverified rider's 65% is 65%, not 76%).
func test_held_pct_falls_back_to_the_plan_and_reads_the_applied_target_as_is() -> void:
	var h := _h()
	var ph: PlanPhase = h.plan(2).phase(ADV1)
	var ri := TankRiderInput.new()
	ri.ftp = 200.0
	ri.ftp_verified = true
	ri.mode = Wl.ERG
	assert_eq(TankDirector.held_pct(ri, ph, 55.0), 55.0, "no target reported: the plan")
	ri.applied_target_w = 130.0  # 65%
	assert_almost_eq(TankDirector.held_pct(ri, ph, 55.0), 65.0, 1e-9)
	ri.ftp_verified = false
	assert_almost_eq(TankDirector.held_pct(ri, ph, 55.0), 65.0, 1e-9, "unverified: the same 65%")
	ri.applied_target_w = 100.0  # 50%: clamped into the phase's range
	assert_almost_eq(TankDirector.held_pct(ri, ph, 55.0), 55.0, 1e-9, "the range's floor")
	ri.mode = Wl.SIM
	assert_eq(TankDirector.held_pct(ri, ph, 55.0), 55.0, "not in ERG: the plan")


# --- Pattern 2: the boiler -----------------------------------------------------------------------


## The boiler in Stage 1's Advance comes in notches of 2% (8% / 4): a notch reached is sent at once
## unless the last rise was under a second ago (then it waits for that second), and the stow lets go
## at once, whatever the interval; the breech cycle holds 0 and the next shell climbs again.
func test_boiler_steps_up_in_notches_and_lets_go_at_once() -> void:
	var h := _h()
	_steam(h).pressure_pct = 30.0
	h.run(ADV1, 5)  # ticks 0..4: 2%
	_steam(h).pressure_pct = 55.0
	h.run(ADV1, 55)  # ticks 5..59: 4%, held back to tick 20 by the 1 s interval
	_steam(h).pressure_pct = 80.0
	h.run(ADV1, 1)  # tick 60: 6%
	_steam(h).loaded = true
	_steam(h).pressure_pct = 0.0
	h.run(ADV1, 1)  # tick 61: the stow, one tick after the last rise
	_assert_rows(
		h.sent(3, "boiler"),
		[
			[0, _grade_dict(2.0, "boiler")],
			[20, _grade_dict(4.0, "boiler")],
			[60, _grade_dict(6.0, "boiler")],
			[61, _grade_dict(0.0, "boiler")]
		],
		"notches up, the stow down"
	)
	h.clear()
	_steam(h).loaded = false
	_steam(h).cycling = true
	_steam(h).pressure_pct = 60.0
	h.run_s(ADV1, 3.0)
	assert_eq(h.sent(3, "boiler"), [], "the breech cycle holds 0")
	_steam(h).cycling = false
	h.run_s(ADV1, 1.0)
	_assert_rows(h.sent(3, "boiler"), [[h.tick - 20, _grade_dict(4.0, "boiler")]], "the next shell")


## S1: the boiler sends nothing to a rider on reserve and restarts from 0 when it is back: a
## restarted client rides mode_grade 0, so the notch the boiler stands at is sent again at once.
func test_boiler_restarts_from_zero_after_a_reserve() -> void:
	var h := _h()
	_steam(h).pressure_pct = 80.0
	h.run_s(ADV1, 2.0)
	_assert_rows(h.sent(3, "boiler"), [[0, _grade_dict(6.0, "boiler")]], "before")
	h.clear()
	h.connected[3] = false
	h.run_s(ADV1, 10.0)
	assert_eq(h.sent(3, "boiler"), [], "nothing to a dropped steam rider")
	h.connected[3] = true
	var back := h.tick
	h.run_s(ADV1, 5.0)
	_assert_rows(h.sent(3, "boiler"), [[back, _grade_dict(6.0, "boiler")]], "back: at once")


## The trickle's share of the pressure never loads the rider: the director's boiler grade follows only what was earned
## in band (TankSteamState.grade_pressure_pct).
func test_the_boiler_grade_ignores_the_below_band_trickle() -> void:
	var h := _h()
	_steam(h).pressure_pct = 80.0
	_steam(h).trickle_pct = 80.0
	h.run_s(ADV1, 10.0)
	assert_eq(h.sent(3, "boiler"), [], "pressure that is all trickle asks for no grade")
	_steam(h).pressure_pct = 80.0
	_steam(h).trickle_pct = 40.0
	h.run_s(ADV1, 20.0)
	var rows := h.sent(3, "boiler")
	assert_gt(rows.size(), 0)
	var top := 0.0
	for r: Array in rows:
		top = maxf(top, float(r[1]["mode_grade"]))
	assert_almost_eq(top, 2.0, 1e-6, "40% earned in band: one notch, 2%")


## Every boiler rise is >= 1 s after the previous send and lands on a notch, whatever the pressure;
## a fall may come sooner (the stow lets go at once).
func test_boiler_spacing_and_notches() -> void:
	var h := _h()
	for i in roundi(120.0 / Wl.SIM_DT):
		var s := _steam(h)
		s.pressure_pct = fmod(float(i) * 0.9, 130.0)
		s.loaded = i % 600 > 520
		h.step(ADV1)
	var rows := h.sent(3, "boiler")
	assert_gt(rows.size(), 10)
	var prev := 0.0
	var prev_t := -1000
	var falls := 0
	for r: Array in rows:
		var g := float(r[1]["mode_grade"])
		assert_between(g, 0.0, 8.0)
		assert_almost_eq(fmod(g, 2.0), 0.0, 1e-9, "a notch of 2%")
		if g > prev:
			assert_gte(int(r[0]) - prev_t, 20, "a rise <= once per second")
		else:
			falls += 1
		prev = g
		prev_t = int(r[0])
	assert_gt(falls, 0, "the stows let go")


## The depot (WARMUP): 3% x min(pressure, 1) in notches of 0.75%, never above +3% even when
## pressure overshoots.
func _boiler(c: TankContent, pressure_pct: float) -> float:
	return TankDirector.boiler_grade_pct(c, pressure_pct, false, false)


## The boiler's notches: a quarter of a shell is the first notch, never a slope between them; a
## full chamber is the whole grade, and a loaded or cycling breech is 0.
func test_the_boiler_grade_at_each_notch_edge() -> void:
	var c := TankFixtures.content("ashfall_road")
	assert_eq(_boiler(c, 0.0), 0.0)
	assert_eq(_boiler(c, 24.9), 0.0, "just under the first notch")
	assert_eq(_boiler(c, 25.0), 2.0)
	assert_eq(_boiler(c, 49.9), 2.0)
	assert_eq(_boiler(c, 50.0), 4.0)
	assert_eq(_boiler(c, 75.0), 6.0)
	assert_eq(_boiler(c, 99.9), 6.0)
	assert_eq(_boiler(c, 100.0), 8.0)
	assert_eq(_boiler(c, 140.0), 8.0, "never past the full grade")
	assert_eq(TankDirector.boiler_grade_pct(c, 75.0, true, false), 2.25, "the warm-up's 3%")
	assert_eq(TankDirector.boiler_grade_pct(c, 75.0, false, true), 0.0, "loaded: let go")


func test_boiler_in_the_depot_stays_within_3_percent() -> void:
	var h := _h()
	_steam(h).pressure_pct = 104.0
	h.run_s(HANGAR, 15.0)
	_assert_rows(h.sent(3, "boiler"), [[0, _grade_dict(3.0, "boiler")]], "the warm-up's top")
	var d := _h(3, "drill")
	_steam(d).pressure_pct = 50.0
	d.run_s(1, 10.0)
	assert_almost_eq(float(d.sent(3, "boiler")[-1][1]["mode_grade"]), 1.5, 1e-9, "drill skirmish")


## No boiler in a checkpoint (ERG 50% for everyone) or for a rider who isn't on steam.
func test_no_boiler_outside_the_steam_riders_sim_phases() -> void:
	var h := _h()
	_steam(h).pressure_pct = 100.0
	h.run_s(CP1, 10.0)
	for r: Array in h.requests:
		assert_ne(str(r[2].get("reason")), "boiler")
	h.run_s(ADV1, 3.0)
	for r: Array in h.requests:
		assert_eq(int(r[1]), 3, "only the steam rider gets the boiler")


# --- Pattern 4: terrain --------------------------------------------------------------------------


## course_grade at 2 Hz in grade_source "game" phases only: the diesel's Advance, its depot (clamped
## to 0..+2%), never the flat boss, the ERG gun line, the dynamo or the steam engine.
func test_terrain_at_2_hz_in_game_phases() -> void:
	var h := _h()
	h.state.hull.distance_m = 190.0
	h.run_s(ADV1, 2.0)
	var want: Array = []
	for k in 4:
		want.append([k * 10, 2.25])
	assert_eq(
		h.grades_of(1), want, "lerp(1.5, 3.0, 0.5) every 0.5 s (stage 1 points 130 m and 250 m)"
	)
	assert_eq(h.grades_of(2), [])
	assert_eq(h.grades_of(3), [])
	h.clear()
	h.run_s(GUN1, 3.0)
	h.run_s(BOSS, 3.0)
	assert_eq(h.grades, [], "no terrain in the ERG gun line or the flat boss")
	h.state.hull.distance_m = 400.0
	h.run_s(ROLLOUT, 1.0)
	assert_eq(h.grades_of(1), [[h.tick - 20, 1.5], [h.tick - 10, 1.5]], "roll-out")
	h.clear()
	h.run_s(HANGAR, 2.0)
	assert_eq(h.grades_of(1), [], "no terrain under the hull on its stand: the hangar rides flat")
	var b := _h(1)
	b.state.hull.distance_m = 1000.0
	b.run_s(ADV1, 1.0)
	assert_eq(b.grades_of(1).size(), 2, "the solo driver's Advance")


func test_terrain_grade_math() -> void:
	var c := TankFixtures.content()
	assert_almost_eq(TankDirector.terrain_grade_pct(c, ADV1, 0.0, false), 0.0, 1e-9)
	assert_almost_eq(TankDirector.terrain_grade_pct(c, ADV1, 250.0, false), 3.0, 1e-9)
	assert_almost_eq(TankDirector.terrain_grade_pct(c, ADV1, 510.0, false), -2.0, 1e-9)
	assert_almost_eq(TankDirector.terrain_grade_pct(c, ADV1, 9999.0, false), 0.0, 1e-9)
	var peak: Array = c.segment(8)["terrain"][2]
	assert_eq(float(peak[1]), 6.0, "stage 3's steepest point, +6%")
	assert_almost_eq(TankDirector.terrain_grade_pct(c, 8, float(peak[0]), false), 6.0, 1e-9)
	assert_almost_eq(TankDirector.terrain_grade_pct(c, ADV1, 250.0, true), 2.0, 1e-9, "warm-up")
	assert_almost_eq(TankDirector.terrain_grade_pct(c, GUN1, 50.0, false), 0.0, 1e-9, "no terrain")
	assert_eq(TankTerrain.grade_at([], 10.0), 0.0)
	assert_eq(TankTerrain.grade_at([[0, -9], [10, 20]], 5.0), 5.5)
	for seg in [1, 2, 5, 8]:
		for m in range(0, 1600, 25):
			var g := TankDirector.terrain_grade_pct(c, seg, float(m), seg == 1)
			assert_between(g, 0.0 if seg == 1 else -3.0, 2.0 if seg == 1 else 6.0)
			assert_eq(g, TankTerrain.for_segment(c, seg, float(m), seg == 1), "one sampler")


# --- Pattern 5: cadence bands; the power band ----------------------------------------------------


## (60, 120) for everyone at each segment start; (50, 120) while the loader's shell is loaded or
## the breech cycles in a WORK phase, back to (60, 120) after; the warm-up keeps (60, 120).
func test_cadence_bands() -> void:
	var h := _h()
	_steam(h).loaded = true
	h.run_s(HANGAR, 2.0)
	for peer in [1, 2, 3]:
		assert_eq(h.bands_of(peer), [[0, 60.0, 120.0]], "depot peer %d" % peer)
	h.clear()
	_steam(h).loaded = false
	h.run_s(ADV1, 1.0)
	_steam(h).loaded = true
	h.run_s(ADV1, 1.0)
	_steam(h).loaded = false
	_steam(h).cycling = true
	h.run_s(ADV1, 1.0)
	_steam(h).cycling = false
	h.run_s(ADV1, 1.0)
	var t0 := h.tick - 80
	assert_eq(
		h.bands_of(3), [[t0, 60.0, 120.0], [t0 + 20, 50.0, 120.0], [t0 + 60, 60.0, 120.0]], "loader"
	)
	assert_eq(h.bands_of(1), [[t0, 60.0, 120.0]])
	h.clear()
	_steam(h).loaded = true
	h.run_s(CP1, 1.0)
	assert_eq(h.bands_of(3), [[h.tick - 20, 60.0, 120.0]], "checkpoint: the steam rider (peer 3)")


## The power band: 76-105% FTP for the diesel in WORK SIM phases, (0, 0) elsewhere,
## once at each segment start.
func test_power_band_at_each_segment_start() -> void:
	var h := _h()
	for index in [HANGAR, ADV1, GUN1, CP1, BOSS]:
		h.hud().power_band_at.clear()
		h.run_s(index, 1.0)
		var rows := h.hud().power_band_at
		assert_eq(rows.size(), 3, "phase %d: one per rider" % index)
		for r: Array in rows:
			var p := h.ctx.player(int(r[1]))
			var ph := h.plan(int(r[1])).phase(index)
			var want := TankDirector.power_band_pct(h.content, ph)
			assert_almost_eq(float(r[2]), want[0] / 100.0 * p.ftp, 1e-6)
			assert_almost_eq(float(r[3]), want[1] / 100.0 * p.ftp, 1e-6)
			var tempo := ph.kind == Wl.WORK and ph.mode == Wl.SIM
			tempo = tempo and str(ph.meta["engine"]) == "diesel"
			assert_eq(float(r[3]) > 0.0, tempo, "phase %d peer %d" % [index, r[1]])


# --- Pattern 7: jolts (brief 2.7) ----------------------------------------------------------------


func _pull_dict(pull: float, duration: float, reason: String) -> Dictionary:
	return {"haptic_pull": pull, "duration_s": duration, "reason": reason, "source": "tank"}


## The haptic pulls.
func _pulls(h: H) -> Array:
	var out: Array = []
	for r: Array in h.requests:
		if (r[2] as Dictionary).has("haptic_pull"):
			out.append(r)
	return out


## A hit is felt by every rider, sized by its damage: a graze (1-2) jolts the SIM riders {SIM, 3%,
## 0.5 s} and pulls nobody; a shell (3-4) is {SIM, 6%, 0.5 s} and {pull 25% FTP, 1 s} for the ERG
## dynamo; a heavy shell (5+) is {SIM, 9%, 1 s} and {pull 40%, 1.5 s}. Each is stronger than the one
## before it, so each cuts in at once; a round with damage 0 (a breakdown, a tow) is no jolt.
func test_a_hit_jolts_every_rider_sized_by_its_damage() -> void:
	var h := _h()
	h.run_s(ADV1, 1.0)
	h.clear()
	h.step(ADV1, _ev([_hit(0.0)]))
	assert_eq(h.requests, [], "no damage, no jolt")
	var t := h.tick
	h.step(ADV1, _ev([_hit(1.0)]))
	h.step(ADV1, _ev([_hit(4.0)]))
	h.step(ADV1, _ev([_hit(12.0)]))
	for peer: int in [1, 3]:
		_assert_rows(h.sent(peer, "graze"), [[t, _haptic_dict(3.0, 0.5, "graze")]], "graze")
		_assert_rows(h.sent(peer, "hit"), [[t + 1, _haptic_dict(6.0, 0.5, "hit")]], "shell")
		_assert_rows(
			h.sent(peer, "heavy_hit"), [[t + 2, _haptic_dict(9.0, 1.0, "heavy_hit")]], "heavy"
		)
	assert_eq(h.sent(2, "graze"), [], "a graze pulls nobody in ERG")
	_assert_rows(h.sent(2, "hit"), [[t + 1, _pull_dict(25.0, 1.0, "hit")]], "the dynamo's pull")
	_assert_rows(
		h.sent(2, "heavy_hit"), [[t + 2, _pull_dict(40.0, 1.5, "heavy_hit")]], "a heavier pull"
	)


## Several hits in one tick are one jolt per rider, the strongest: a graze, a heavy shell and a
## shell together send each SIM rider one heavy_hit and the dynamo one pull.
func test_hits_in_one_tick_are_one_jolt_the_strongest() -> void:
	var h := _h()
	h.run_s(ADV1, 1.0)
	h.clear()
	h.step(ADV1, _ev([_hit(1.0), _hit(9.0), _hit(4.0)]))
	var t := h.tick - 1
	for peer: int in [1, 3]:
		var want := [[t, _haptic_dict(9.0, 1.0, "heavy_hit")]]
		_assert_rows(_jolts_to(_haptics(h), peer), want, "peer %d" % peer)
	assert_eq(_jolts_to(_haptics(h), 2), [], "the ERG dynamo gets no SIM haptic")
	var pull := [[t, _pull_dict(40.0, 1.5, "heavy_hit")]]
	_assert_rows(_jolts_to(_pulls(h), 2), pull, "the dynamo")
	assert_eq(_jolts_to(_pulls(h), 1), [], "no pull for a SIM rider")


## The [tick, dict] rows of `rows` ([tick, peer, dict]) sent to `peer`.
func _jolts_to(rows: Array, peer: int) -> Array:
	var out: Array = []
	for r: Array in rows:
		if int(r[1]) == peer:
			out.append([r[0], r[2]])
	return out


## What each gun's shell feels like at every crew size (the event's damage is after the crew's
## damage scale and rounded, before the difficulty): the light guns, the near threats and the
## Behemoth's secondaries graze (a tankette's round may be nothing for a small crew), a medium is a
## hit, a heavy, a destroyer and the light's flank shot are heavy hits, the Behemoth's main gun is
## its own boss_hit.
func test_every_gun_jolts_by_what_it_is() -> void:
	var c := TankFixtures.content("ashfall_road")
	var types: Dictionary = c.value("enemies", "types", {})
	var want := {
		"light": ["graze"],
		"recon": ["graze"],
		"tankette": ["graze", ""],
		"medium": ["hit"],
		"heavy": ["heavy_hit"],
		"destroyer": ["heavy_hit"],
	}
	assert_eq(_sorted(types.keys()), _sorted(want.keys()), "every enemy kind is judged")
	for crew in range(1, TankIds.MAX_CREW + 1):
		var scale := c.crew_damage_scale(crew)
		var guns := {}
		for id: String in types:
			guns[id] = float((types[id] as Dictionary).get("gun", {}).get("damage", 0.0))
		guns["flank"] = float(c.value("enemies", "types.light.flank.damage", 0.0))
		guns["boss_secondary"] = float(c.value("enemies", "boss.secondary.damage", 0.0))
		want["flank"] = ["heavy_hit"]
		want["boss_secondary"] = ["graze"]
		for id: String in guns:
			var e := _hit(float(guns[id]) * scale)
			var got := TankDirector.haptic_kind(c, e)
			assert_has(want[id], got, "crew %d: %s's %d damage is %s" % [crew, id, e["dmg"], got])
	assert_eq(TankDirector.haptic_kind(c, _boss_hit()), TankDirector.HAPTIC_BOSS_HIT)


## A Behemoth main-gun hit is boss_hit {SIM 12% for 1.5 s; ERG pull 60% for 2 s}, never also a
## damage-sized jolt; an evaded shot (v2 removed the Ram and its haptic) sends nothing.
func test_boss_hit_haptics_and_nothing_for_an_evade() -> void:
	var h := _h()
	h.run_s(BOSS, 1.0)
	h.clear()
	h.step(BOSS, _ev([_hit(12.0), _boss_hit()]))
	var t := h.tick - 1
	_assert_rows(h.sent(1, "boss_hit"), [[t, _haptic_dict(12.0, 1.5, "boss_hit")]], "boss diesel")
	assert_eq(h.sent(1, "heavy_hit"), [])
	# Boss seats (v3, no rotation): peer 1 diesel, peer 2 dynamo (ERG), peer 3 steam.
	_assert_rows(h.sent(2, "boss_hit"), [[t, _pull_dict(60.0, 2.0, "boss_hit")]], "boss dynamo")
	_assert_rows(h.sent(3, "boss_hit"), [[t, _haptic_dict(12.0, 1.5, "boss_hit")]], "boss steam")
	var r := _h()
	r.run_s(ADV1, 1.0)
	r.clear()
	r.step(ADV1, _ev([TankEvents.evade(9, 3, true, 0)]))
	assert_eq(r.requests, [], "an evaded shot is a miss: no jolt")
	r.step(ADV1, _ev([TankEvents.evade(9, 3, false), _hit(10.0)]))
	t = r.tick - 1
	_assert_rows(r.sent(1, "heavy_hit"), [[t, _haptic_dict(9.0, 1.0, "heavy_hit")]], "the driver")
	_assert_rows(r.sent(3, "heavy_hit"), [[t, _haptic_dict(9.0, 1.0, "heavy_hit")]], "the crew")


## After a jolt ends the receiver gets nothing as strong or weaker for haptics.gap_s (1 s), so each
## one lets go before the next; a stronger one cuts in at once. Dropped jolts are never queued.
func test_the_gap_after_a_jolt() -> void:
	var h := _h()
	h.run_s(ADV1, 1.0)
	h.clear()
	var t0 := h.tick
	var at := func(seconds: float, ev: Dictionary) -> void:
		h.run(ADV1, t0 + roundi(seconds / Wl.SIM_DT) - h.tick)
		h.step(ADV1, _ev([ev]))
	h.step(ADV1, _ev([_hit(4.0)]))  # 0 s: a shell, ends at 0.5 s
	at.call(1.45, _hit(4.0))  # inside 0.5 + 1 s: dropped
	at.call(1.5, _hit(4.0))  # sent, ends at 2.0 s
	at.call(1.55, _hit(1.0))  # a graze inside it: dropped
	at.call(1.6, _hit(9.0))  # a heavy shell cuts in, ends at 2.6 s
	at.call(2.65, _hit(4.0))  # weaker, before 3.6 s: dropped
	at.call(3.6, _hit(1.0))  # sent
	var got: Array = []
	for r: Array in _haptics(h):
		if int(r[1]) == 1:
			got.append([int(r[0]) - t0, str(r[2]["reason"])])
	assert_eq(got, [[0, "hit"], [30, "hit"], [32, "heavy_hit"], [72, "graze"]])
	var dyn: Array = []
	for r: Array in _pulls(h):
		dyn.append([int(r[0]) - t0, str(r[2]["reason"])])
	# The dynamo's pulls last longer (1 s, 1.5 s), so its gaps run longer, and a graze pulls nobody.
	assert_eq(dyn, [[0, "hit"], [32, "heavy_hit"]])


## jolt_free: free with nothing before, at once for a stronger kind, and for the same or a weaker
## kind only once the last one has ended and the gap has passed.
func test_jolt_free_lets_a_stronger_jolt_cut_in_and_holds_the_rest_for_the_gap() -> void:
	assert_true(TankDirector.jolt_free({}, 0, 0.0, 1.0), "nothing before")
	var last := {"end": 10.5, "rank": 1}
	assert_false(TankDirector.jolt_free(last, 1, 10.2, 1.0), "the same kind, still on")
	assert_false(TankDirector.jolt_free(last, 0, 11.45, 1.0), "a weaker kind inside the gap")
	assert_true(TankDirector.jolt_free(last, 0, 11.5, 1.0), "the gap has passed")
	assert_true(TankDirector.jolt_free(last, 2, 10.2, 1.0), "a stronger kind cuts in at once")
	assert_true(TankDirector.jolt_free(last, 1, 11.5 - 1.0e-7, 1.0), "float noise at the edge")


## The shipped table as directives: each kind's haptic and pull, exactly, and no pull for a graze.
func test_each_jolt_kind_sends_its_table_row() -> void:
	var c := TankFixtures.content("ashfall_road")
	var want := {
		"graze": [3.0, 0.5, 0.0, 0.0],
		"hit": [6.0, 0.5, 25.0, 1.0],
		"heavy_hit": [9.0, 1.0, 40.0, 1.5],
		"boss_hit": [12.0, 1.5, 60.0, 2.0],
	}
	assert_eq(TankDirector.HAPTIC_KINDS, ["graze", "hit", "heavy_hit", "boss_hit"])
	for kind: String in TankDirector.HAPTIC_KINDS:
		var w: Array = want[kind]
		assert_eq(
			TankDirector.haptic_directive(c, kind),
			_haptic_dict(float(w[0]), float(w[1]), kind),
			kind + " in SIM"
		)
		var pull := TankDirector.pull_directive(c, kind)
		if float(w[2]) == 0.0:
			assert_eq(pull, {}, kind + ": no pull")
		else:
			assert_eq(pull, _pull_dict(float(w[2]), float(w[3]), kind), kind + " in ERG")


## pull_allowed: an ERG WORK phase of the rider's plan with the trainer in ERG, past the first
## 300 s, haptics on and the rider present; anything else is no pull.
func test_a_pull_needs_an_erg_work_phase_a_present_rider_and_haptics_on() -> void:
	var ph := PlanPhase.new()
	ph.mode = Wl.ERG
	var ri := TankRiderInput.new()
	ri.mode = Wl.ERG
	ri.phase_mode = Wl.ERG
	ri.phase_kind = Wl.WORK
	ri.plan_elapsed_s = 400.0
	assert_true(TankDirector.pull_allowed(ri, ph, true), "the Gun in an Advance")
	assert_false(TankDirector.pull_allowed(ri, ph, false), "opted out")
	assert_false(TankDirector.pull_allowed(ri, null, true), "no phase")
	ri.plan_elapsed_s = 200.0
	assert_true(TankDirector.pull_allowed(ri, ph, true), "a plan with a warm-up: no 300 s clock")
	assert_false(TankDirector.pull_allowed(ri, ph, true, false), "no warm-up: the first 300 s")
	ri.plan_elapsed_s = 400.0
	assert_true(TankDirector.pull_allowed(ri, ph, true, false), "no warm-up, past 300 s")
	for kind: String in [Wl.WARMUP, Wl.RECOVERY, Wl.COOLDOWN]:
		ri.phase_kind = kind
		assert_false(TankDirector.pull_allowed(ri, ph, true), kind)
	ri.phase_kind = Wl.WORK
	ri.mode = Wl.SIM
	assert_false(TankDirector.pull_allowed(ri, ph, true), "the trainer still in SIM")
	ri.mode = Wl.ERG
	ri.afk = true
	assert_false(TankDirector.pull_allowed(ri, ph, true), "on reserve")
	ri.afk = false
	ph.mode = Wl.SIM
	ri.phase_mode = Wl.SIM
	ri.mode = Wl.SIM
	assert_false(TankDirector.pull_allowed(ri, ph, true), "a SIM phase gets the haptic instead")
	assert_true(TankDirector.haptic_allowed(ri, ph, true))


## Never in WARMUP kinds (a plan without one: the first 300 s), the cool-down, to an ERG rider, an
## opted-out rider or one on reserve.
## A haptic landing as max_s ends the phase would still pull in the next one, the cool-down at worst.
func test_no_haptic_can_outlast_a_phase_max_s_is_ending() -> void:
	var ri := TankRiderInput.new()
	var ph := PlanPhase.new()
	ph.max_s = 100.0
	ri.phase_elapsed_s = 90.0
	assert_false(TankDirector.haptic_outlasts_phase(ri, ph, 2.0), "ten seconds left")
	ri.phase_elapsed_s = 97.5
	assert_true(TankDirector.haptic_outlasts_phase(ri, ph, 2.0), "2.5 s left: too close")
	ph.max_s = 0.0
	assert_false(
		TankDirector.haptic_outlasts_phase(ri, ph, 2.0), "no max_s: nothing forces its end"
	)
	assert_false(TankDirector.haptic_outlasts_phase(ri, null, 2.0))


## Tank's warm-up is its WARMUP phases. Every plan it builds has them, splits included; only a
## plan without one falls back on the rider's first 300 s, for haptics as for pulls.
func test_the_warm_up_phases_hold_the_jolts_and_the_300_s_clock_only_without_them() -> void:
	var h := _h()
	for peer: int in h.plans:
		assert_true(TankDirector.plan_has_warmup(h.plans[peer]), "peer %d" % peer)
	assert_false(TankDirector.plan_has_warmup(null))
	var bare := EffortPlan.new()
	var work := PlanPhase.new()
	work.kind = Wl.WORK
	bare.phases.append(work)
	assert_false(TankDirector.plan_has_warmup(bare), "WORK only")
	var ri := TankRiderInput.new()
	ri.phase_kind = Wl.WARMUP
	ri.plan_elapsed_s = 400.0
	assert_false(TankDirector.past_warmup(ri, true), "a WARMUP phase, however late")
	ri.phase_kind = Wl.WORK
	ri.plan_elapsed_s = 10.0
	assert_true(TankDirector.past_warmup(ri, true), "after the warm-up phases")
	assert_false(TankDirector.past_warmup(ri, false), "no warm-up phase: the first 300 s")
	ri.plan_elapsed_s = 300.0
	assert_true(TankDirector.past_warmup(ri, false))
	var ph := PlanPhase.new()
	ph.mode = Wl.SIM
	ri.mode = Wl.SIM
	ri.phase_mode = Wl.SIM
	ri.plan_elapsed_s = 10.0
	assert_true(TankDirector.haptic_allowed(ri, ph, true))
	assert_false(TankDirector.haptic_allowed(ri, ph, true, false))


func test_haptic_gates() -> void:
	var events := _ev([_hit(20.0), TankEvents.evade(5, 3, true, 0)])
	var h := _h()
	h.plan_start_s = 400.0
	h.run_s(HANGAR, 1.0)
	h.step(HANGAR, events)
	assert_eq(_haptics(h), [], "WARMUP kind, even past 300 s")
	assert_eq(_pulls(h), [], "no pull in a WARMUP kind")
	var w := _h()
	w.plan_start_s = 120.0
	w.run_s(ADV1, 1.0)
	w.step(ADV1, events)
	assert_eq(_haptics(w).size(), 2, "past the warm-up phases: the driver and the loader")
	assert_eq(_pulls(w).size(), 1, "and the Gun's dynamo, however early on the plan clock")
	var b := _h(1)
	b.run_s(GUN1, 1.0)
	b.step(GUN1, events)
	assert_eq(
		_haptics(b).size(), 1, "v3: Drive digs in SIM flat at a gun line, so the hit reaches it"
	)
	var e := _h()
	e.applied_mode[1] = Wl.ERG
	e.applied_mode[2] = Wl.SIM
	e.ctx.players[2].haptics_on = false
	e.run_s(ADV1, 1.0)
	e.step(ADV1, events)
	assert_eq(_haptics(e), [], "applied ERG (peer 1), opted out (peer 3)")
	assert_eq(_pulls(e), [], "a dynamo still in its ramp from SIM (peer 2)")
	var o := _h()
	o.ctx.players[1].haptics_on = false
	o.run_s(ADV1, 1.0)
	o.step(ADV1, events)
	assert_eq(_pulls(o), [], "an opted-out dynamo gets no pull")
	var cp := _h()
	cp.run_s(CP1, 1.0)
	cp.step(CP1, events)
	assert_eq(cp.requests, [], "a checkpoint (RECOVERY, ERG 50%) is a breather: no jolt")
	var a := _h()
	a.afk[1] = true
	a.afk[2] = true
	a.afk[3] = true
	a.run_s(ADV1, 1.0)
	a.step(ADV1, events)
	assert_eq(_haptics(a), [], "on reserve")
	assert_eq(_pulls(a), [], "no pull on reserve")
	var d := _h(3, "drill")
	d.plan_start_s = 400.0
	for i in 3:
		d.run_s(i, 1.0)
		d.step(i, events)
	assert_eq(_haptics(d), [], "the drill: no haptics")
	assert_eq(_pulls(d), [], "the drill: no pulls")


# --- Pattern 7 and the cool-down -----------------------------------------------------------------


## end_phase for every rider in one step once the objective is done and min_s has passed; once.
func test_end_phase_all_riders_once_after_min_s() -> void:
	var h := _h()
	h.state.seg.objective_done = true
	h.run_s(ADV1, 89.95)
	assert_eq(h.ended, [], "before min_s")
	h.run_s(ADV1, 5.0)
	assert_eq(h.ended, [[1800, 1], [1800, 2], [1800, 3]], "all three at 90 s, one step")
	h.state.seg.objective_done = false
	h.run_s(HANGAR, 5.0)
	h.state.seg.objective_done = true
	h.run_s(HANGAR, 5.0)
	assert_eq(h.ended.size(), 3, "a fixed phase never ends early")


## v3 solo balance (0.3.1: no seat lock): a solo rider the Autopilot seats who wants another seat for
## the next fight segment holds the segment's end ("Regroup") while its minimum stay runs, so it can
## move before the end; it never holds a crew, and stops once the rider sits where it wants.
func test_a_solo_segment_end_waits_for_the_riders_stay() -> void:
	var h := _h(1)
	var r := h.state.riders[0]
	r.engine = TankIds.ENGINE_FEED
	TankAux.of(h.state).seat_since[r.peer] = h.state.t - 10.0
	h.run_s(GUN1, 30.0)
	h.state.seg.objective_done = true
	h.run_s(GUN1, 31.0)
	assert_eq(h.ended, [], "past min_s: the rider wants Drive for the next Advance; its stay runs")
	r.engine = TankIds.ENGINE_DIESEL
	h.run_s(GUN1, 3.0)
	assert_eq(h.ended.size(), 1, "it sits where it wants: the segment ends")
	var crew := _h(2)
	for c in crew.state.riders:
		c.engine = TankIds.ENGINE_FEED
		TankAux.of(crew.state).seat_since[c.peer] = crew.state.t - 10.0
	crew.state.seg.objective_done = true
	crew.run_s(GUN1, 65.0)
	assert_eq(crew.ended.size(), 2, "a crew never waits")


## Pattern 9 (0.3.1): the trainer follows the seat. A same-mode move splits at once; an ERG <-> SIM
## move within 30 s of the rider's last switch waits (mode_wait_s, mode_to) and splits when the 30 s
## are up; while it waits the trainer's SIM load goes flat.
func test_the_trainer_follows_the_seat() -> void:
	var h := _h(2)
	var aux := TankAux.of(h.state)
	var ev: Array[Dictionary] = []
	h.state.t = 100.0
	TankSeats.land(h.state, h.state.rider(2), TankIds.ENGINE_ARC, ev)
	h.run(ADV1, 1)
	var d := h.dirs()
	assert_eq(d.splits.size(), 1, "Gun to Lights, ERG to ERG: at once")
	assert_eq(int(d.splits[0][0]), 2)
	var rest: EffortPlan = d.splits[0][1]
	assert_eq(str(rest.phase(0).meta["engine"]), TankIds.ENGINE_ARC)
	var r1 := h.state.rider(1)
	aux.last_switch_s[1] = 90.0
	TankSeats.land(h.state, r1, TankIds.ENGINE_DYNAMO, ev)
	h.run(ADV1, 1)
	assert_eq(d.splits.size(), 1, "Drive to the Gun 10 s after a switch: it waits")
	assert_almost_eq(r1.mode_wait_s, 20.0, 1e-6)
	assert_eq(r1.mode_to, Wl.ERG)
	h.run(ADV1, 1)
	var flat := d.course_grades.filter(func(g: Array) -> bool: return int(g[0]) == 1)
	assert_eq(float((flat.back() as Array)[1]), 0.0, "Drive's terrain goes flat while it waits")
	h.state.t = 120.0
	h.run(ADV1, 1)
	assert_eq(d.splits.size(), 2, "30 s after the last switch: the split")
	assert_eq(int(d.splits[1][0]), 1)
	assert_eq(str((d.splits[1][1] as EffortPlan).phase(0).meta["engine"]), TankIds.ENGINE_DYNAMO)
	assert_eq([r1.mode_wait_s, r1.mode_to], [0.0, ""])


## The boss waits its `end_hold_s` (the Behemoth's death beat) after the objective is done, so the
## loader's last shell keeps its breech cycle (T3: >= 6 s at grade 0 per shell).
func test_the_boss_holds_a_death_beat_before_end_phase() -> void:
	var h := _h()
	var hold := float(h.content.segment(BOSS).get("end_hold_s", 0.0))
	assert_gte(hold, 6.0, "at least the 6 s breech cycle")
	h.run_s(BOSS, 130.0)
	assert_eq(h.ended, [], "the objective is not done")
	h.state.seg.objective_done = true
	h.run_s(BOSS, hold - 0.5)
	assert_eq(h.ended, [], "the death beat")
	h.run_s(BOSS, 1.0)
	assert_eq(h.ended.size(), 3, "then all three riders in one step")


## S4: the death beat never runs the boss into max_s (an overrun would cost a won mission its
## score): a boss killed with less than the hold left ends at max_s - 0.2 s at the latest.
func test_a_late_boss_kill_ends_before_max_s() -> void:
	var h := _h()
	var max_s := h.plan(1).phase(BOSS).max_s
	h.run_s(BOSS, max_s - 4.0)
	h.state.seg.objective_done = true
	h.run_s(BOSS, 3.9)
	assert_eq(h.ended.size(), 3, "all three riders end in one step")
	var tick_at: int = h.ended[0][0]
	assert_lt(float(tick_at) * Wl.SIM_DT, max_s - 0.05, "before the platform's max_s")
	assert_gt(float(tick_at) * Wl.SIM_DT, max_s - 0.35, "the death beat holds as long as it can")


## RN-5: a refused end_phase is retried on the next tick, never twice for an accepted rider, and a
## rider that keeps being refused is retried at a slow pace (no log flood).
func test_a_refused_end_phase_is_retried() -> void:
	var h := _h()
	var dirs := EndRefusingDirectives.new()
	h.ctx.directives = dirs
	dirs.refuse = {2: 1}
	h.state.seg.objective_done = true
	h.run_s(ADV1, 91.0)
	assert_eq(h.ended, [[1800, 1], [1800, 3], [1801, 2]], "peer 2 is asked again the next tick")
	assert_eq(dirs.calls, [1, 2, 3, 2], "nobody is asked twice once accepted")
	var slow := _h()
	var stuck := EndRefusingDirectives.new()
	slow.ctx.directives = stuck
	stuck.refuse = {2: 1000}
	slow.state.seg.objective_done = true
	slow.run_s(ADV1, 95.0)
	assert_eq(slow.ended.size(), 2, "the others went")
	var asks := stuck.calls.filter(func(p: int) -> bool: return p == 2).size()
	assert_between(asks, 4, 9, "about once a second after the first retry")
	assert_eq(stuck.calls.filter(func(p: int) -> bool: return p == 1).size(), 1)


## Nothing in the cool-down: no request, course grade, band or end_phase, whatever happens.
func test_nothing_is_sent_in_the_cooldown() -> void:
	var h := _h()
	h.run_s(BOSS, 2.0)
	var counts := [h.requests.size(), h.grades.size(), h.bands.size(), h.ended.size()]
	var pb := h.hud().power_band_at.size()
	_dyn(h).bank = 0.0
	_steam(h).pressure_pct = 100.0
	_steam(h).loaded = true
	h.state.seg.objective_done = true
	for i in 400:
		h.step(COOLDOWN, _ev([_hit(30.0), _boss_hit(), TankEvents.evade(3, 3, true, 0)]))
	assert_eq([h.requests.size(), h.grades.size(), h.bands.size(), h.ended.size()], counts)
	assert_eq(h.hud().power_band_at.size(), pb)
	var b := _h(1)
	b.run_s(BOSS, 1.0)
	b.clear()
	b.run_s(COOLDOWN, 10.0)
	assert_eq([b.requests, b.grades, b.bands], [[], [], []])


# --- Whole-plan sweep ----------------------------------------------------------------------------


## Every crew x content through every phase with every pattern busy (a draining and
## refilling bank, an arc load swinging between 0 and 1, full pressure with latches, rolling
## terrain, hits of every size and boss hits every few seconds): every request matches its
## pattern, nothing SIM-only reaches an ERG phase, every ERG target is 50-100% inside the phase's
## range, jolts only past the warm-up phases (300 s nominal) in WORK phases (SIM ones as haptics,
## ERG ones as pulls) and never inside the gap of an equal or stronger one, terrain only in grade_source "game" phases.
func test_every_directive_in_every_phase_matches_its_pattern() -> void:
	for mission: String in ["ashfall_road", "drill"]:
		for crew in [1, 2, 3, 4]:
			var h := _h(crew, mission)
			_sweep(h)
			_check_sweep(h, "%s crew %d" % [mission, crew])


func _sweep(h: H) -> void:
	var n := h.plan(1).size()
	for index in n + 1:
		var ph := h.plan(1).phase(mini(index, n - 1))
		var seconds := minf(ph.duration_s, 40.0) if index < n else 20.0
		for i in roundi(seconds / Wl.SIM_DT):
			var t := float(i) * Wl.SIM_DT
			var dyn := _dyn(h)
			if dyn != null:
				dyn.bank = 0.0 if fmod(t, 30.0) < 15.0 else 100.0
			var arc := h.state.station(TankIds.ENGINE_ARC) as TankArcState
			if arc != null:
				arc.duty = 1.0 if fmod(t, 30.0) < 15.0 else 0.0
			var steam := _steam(h)
			if steam != null:
				steam.pressure_pct = minf(t * 6.0, 150.0)
				steam.loaded = fmod(t, 12.0) > 9.0
			h.state.hull.distance_m = t * 8.0
			var ev: Array[Dictionary] = []
			# Hits of every size every 1.5 s, a boss hit at 17 s and an evaded shot at 34 s: some
			# land, some fall inside the gap of the one before.
			if i % 30 == 0:
				ev.append(_hit([1.0, 4.0, 9.0][(i / 30) % 3]))
			if i == 340:
				ev.append(_boss_hit())
			if i == 680:
				ev.append(TankEvents.evade(4, 3, true, 0))
			h.step(index, ev)


func _check_sweep(h: H, at: String) -> void:
	var keys := {
		"bank": ["mode", "target_pct", "duration_s", "reason", "source"],
		"boiler": ["mode", "mode_grade", "duration_s", "reason", "source"],
		"graze": ["mode", "haptic", "duration_s", "reason", "source"],
		"hit": ["mode", "haptic", "duration_s", "reason", "source"],
		"heavy_hit": ["mode", "haptic", "duration_s", "reason", "source"],
		"boss_hit": ["mode", "haptic", "duration_s", "reason", "source"],
		"arc": ["mode", "target_pct", "duration_s", "reason", "source"],
	}
	var jolts := {}
	var reasons := {}
	for r: Array in h.requests:
		var peer := int(r[1])
		var d: Dictionary = r[2]
		var index := int(r[3])
		var plan := h.plan(peer)
		var where := "%s peer %d phase %d tick %d %s" % [at, peer, index, r[0], d]
		assert_lt(index, plan.size(), where + ": nothing in the cool-down")
		if index >= plan.size():
			continue
		var ph := plan.phase(index)
		var reason := str(d.get("reason", ""))
		reasons[reason] = true
		assert_has(keys, reason, where)
		assert_eq(str(d.get("source")), "tank", where)
		var want_keys: Array = keys.get(reason, [])
		if d.has("haptic_pull"):
			want_keys = ["haptic_pull", "duration_s", "reason", "source"]
		var got_keys := d.keys()
		got_keys.sort()
		want_keys = want_keys.duplicate()
		want_keys.sort()
		assert_eq(got_keys, want_keys, where)
		if d.has("mode_grade") or d.has("haptic"):
			assert_eq(ph.mode, Wl.SIM, where + ": SIM-only directive in an ERG phase")
		if reason != "bank" and reason != "arc" and not d.has("haptic_pull"):
			assert_eq(str(d["mode"]), Wl.SIM, where + ": mode ERG belongs to the bank and arc only")
		if d.has("target_pct"):
			assert_eq(str(d["mode"]), Wl.ERG, where + ": bank and arc say mode ERG (brief 2.3)")
			assert_eq(ph.mode, Wl.ERG, where)
			var engine := str(ph.meta["engine"])
			if reason == "bank":
				assert_true(TankDirector.bank_phase(engine, ph), where)
			else:
				assert_true(TankDirector.arc_phase(engine, ph), where)
			var r2 := ph.effective_range()
			assert_between(float(d["target_pct"]), float(r2[0]), float(r2[1]), where)
			assert_between(float(d["target_pct"]), 50.0, 100.0, where)
		if reason == "boiler":
			assert_eq(str(ph.meta["engine"]), "steam", where)
			var top := 3.0 if ph.kind == Wl.WARMUP else 8.0
			assert_between(float(d["mode_grade"]), 0.0, top, where)
		if d.has("haptic") or d.has("haptic_pull"):
			assert_eq(ph.kind, Wl.WORK, where)
			assert_eq(ph.mode, Wl.SIM if d.has("haptic") else Wl.ERG, where + ": by the mode")
			var want := TankDirector.haptic_directive(h.content, reason)
			if d.has("haptic_pull"):
				want = TankDirector.pull_directive(h.content, reason)
			_assert_rows([[0, d]], [[0, want]], where + ": as the table says")
			var t := float(r[0]) * Wl.SIM_DT
			assert_gte(h.nominal_start(index), 300.0, where + ": past the warm-up phases")
			var rank := TankDirector.HAPTIC_KINDS.find(reason)
			var gap := h.content.num("stations", "haptics.gap_s", 1.0)
			assert_true(TankDirector.jolt_free(jolts.get(peer, {}), rank, t, gap), where + ": gap")
			jolts[peer] = {"end": t + float(d["duration_s"]), "rank": rank}
	for g: Array in h.grades:
		var peer := int(g[1])
		var index := int(g[3])
		var where := "%s course_grade peer %d phase %d" % [at, peer, index]
		assert_lt(index, h.plan(peer).size(), where + ": nothing in the cool-down")
		if index < h.plan(peer).size():
			var ph := h.plan(peer).phase(index)
			assert_eq([ph.mode, ph.grade_source], [Wl.SIM, Wl.GRADE_GAME], where)
			var lo := 0.0 if ph.kind == Wl.WARMUP else -3.0
			var hi := 2.0 if ph.kind == Wl.WARMUP else 6.0
			assert_between(float(g[2]), lo, hi, where)
	for b: Array in h.bands:
		assert_lt(int(b[4]), h.plan(int(b[1])).size(), at + ": no band in the cool-down")
		assert_has([[60.0, 120.0], [50.0, 120.0]], [b[2], b[3]], at)
	if str(h.ctx.content_id) == "ashfall_road":
		for reason: String in ["boiler", "graze", "hit", "heavy_hit", "boss_hit"]:
			if reason != "boiler" or h.ctx.players.size() >= 3:
				assert_true(reasons.has(reason), "%s: the sweep exercised %s" % [at, reason])
		if h.ctx.players.size() >= 2:
			assert_true(reasons.has("bank"), at + ": bank exercised")
		if h.ctx.players.size() == 4:
			assert_true(reasons.has("arc"), at + ": arc exercised")
		assert_false(reasons.has("ram"), at + ": v2 has no Ram haptic")


## A sink that refuses requests with one reason (for the accepted-only bookkeeping).
class RefusingDirectives:
	extends "res://tests/games/tank/tank_fakes.gd".Directives
	var refuse_reason: String = ""

	func request(peer: int, directive: EffortDirective) -> DirectiveResult:
		if directive.reason == refuse_reason:
			requests.append([peer, directive.to_dict()])
			return DirectiveResult.refused("test")
		return super.request(peer, directive)


class EndRefusingDirectives:
	extends "res://tests/games/tank/tank_fakes.gd".Directives
	## peer -> how many end_phase calls to refuse.
	var refuse: Dictionary = {}
	## Every peer end_phase was called for, in order.
	var calls: Array = []

	func end_phase(peer: int) -> bool:
		calls.append(peer)
		if int(refuse.get(peer, 0)) > 0:
			refuse[peer] = int(refuse[peer]) - 1
			return false
		return super.end_phase(peer)
