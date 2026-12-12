extends "res://tests/governor/gov_test_base.gd"
## W2r2: what a governor does with no phase (menus ride free at SIM grade 0, wind 0), and what
## it takes over from the governor it replaces on the same device (SafetyGovernor
## .adopt_connection, called by LocalRider.setup()): what the controller last wrote to the
## trainer, so the next mode change is ramped (4.5) and the 2 writes per second and the switch
## spacing hold across the hand-over.


## What LocalRider.setup() does on the same device: a fresh governor that adopts the old one's
## trainer connection, configured afterwards; the rig ticks the new governor from now on.
func _next_governor(
	rig: Rig, params: Dictionary = {}, device: TrainerDevice = null
) -> SafetyGovernor:
	var old := rig.gov
	var dev := device if device != null else rig.device
	var g := SafetyGovernor.new()
	autofree(g)
	g.setup(dev)
	g.adopt_connection(old)
	var p := BASE_PARAMS.duplicate()
	p.merge(params, true)
	g.configure(p)
	if rig.device.sample_received.is_connected(old.on_sample):
		rig.device.sample_received.disconnect(old.on_sample)
	if dev != rig.device:
		autofree(dev)
		rig.device = dev
	dev.sample_received.connect(g.on_sample)
	rig.gov = g
	return g


func _stop_pedaling(dev: ScriptedDevice) -> void:
	dev.erg_follow = -1.0
	dev.power_w = 0.0
	dev.cadence_rpm = 0.0


# --- no phase: SIM flat ---------------------------------------------------------------------


func test_no_plan_rides_sim_flat() -> void:
	var rig := make_rig({}, follower())
	var dev: ScriptedDevice = rig.device
	rig.run(2.0)
	assert_eq(dev.writes.size(), 1, "one write")
	assert_eq(dev.writes[0]["op"], "sim")
	assert_almost_eq(float(dev.writes[0]["grade_pct"]), 0.0, 1e-12, "grade 0")
	assert_almost_eq(float(dev.writes[0]["wind_mps"]), 0.0, 1e-12, "wind 0")
	assert_almost_eq(float(dev.writes[0]["crr"]), 0.004, 1e-12)
	assert_almost_eq(float(dev.writes[0]["cw"]), 0.51, 1e-12)
	var s := rig.s()
	assert_eq(s["mode"], Wl.SIM)
	assert_eq(s["desired_mode"], Wl.OFF, "no phase: nothing planned")
	assert_almost_eq(float(s["applied_grade_pct"]), 0.0, 1e-12)
	assert_almost_eq(float(s["wind_mps"]), 0.0, 1e-12)
	assert_eq(int(s["applied_target_w"]), 0)
	assert_eq((s["clamped_by"] as Array).size(), 0)
	rig.run(10.0)
	assert_eq(dev.writes.size(), 1, "no-op writes are skipped")
	assert_eq(rig.gov.shift(1), 12, "no gear shifts without a SIM phase")


## W4 (SAF-6, BRIEF 4.5): the no-phase SIM flat is SIM at the trainer, so the first ERG phase
## after it is a real SIM -> ERG switch and a directive SIM block must wait 30 s after it.
## (W2r2 counted it as no switch; W3 found that let a game switch SIM -> ERG -> SIM within 1 s.)
func test_a_plan_before_its_first_phase_rides_sim_flat_and_entering_erg_is_a_switch() -> void:
	var rig := make_rig({}, follower())
	var dev: ScriptedDevice = rig.device
	rig.gov.set_plan(EffortPlan.of([erg(Wl.WORK, 80.0, 600.0)]))
	rig.run(1.0)
	assert_eq(dev.mode, Wl.SIM)
	assert_almost_eq(dev.grade_pct, 0.0, 1e-12)
	var t_erg := rig.t
	rig.gov.start_phase(0)
	rig.run(1.0)
	var ergs := dev.writes_of("erg")
	assert_eq(ergs.size(), 1, "SIM flat already: straight to the ERG entry")
	assert_lte(int(ergs[0]["w"]), 160, "never above the planned target")
	assert_almost_eq(float(rig.s()["last_switch_t"]), t_erg, 1e-6, "SIM flat -> ERG is a switch")
	var rec := rig.directive({"mode": "SIM", "duration_s": 15.0})
	assert_true(rec["refused"], "a SIM block 1 s after the SIM -> ERG switch is refused")
	assert_eq(rec["reason"], Wl.REFUSE_SWITCH_SPACING)
	assert_push_warning("switch_spacing")
	rig.run(28.0)
	assert_true(
		rig.directive({"mode": "SIM", "duration_s": 15.0})["refused"], "29 s after: still refused"
	)
	rig.run(1.0)
	assert_false(
		rig.directive({"mode": "SIM", "duration_s": 15.0})["refused"],
		"30 s after the switch: accepted"
	)


## SAF-6: a fresh governor whose controller has written nothing knows no previous mode, so its
## first ERG phase is no switch (the rig's sessions start that way).
func test_a_first_erg_phase_before_any_write_is_no_switch() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	assert_almost_eq(float(rig.s()["last_switch_t"]), -1e9, 1e-3)
	rig.run(1.0)
	assert_false(rig.directive({"mode": "SIM", "duration_s": 15.0})["refused"])


## SAF-6: clear_plan() from ERG is an ERG -> SIM switch (the governor rides SIM flat from then).
func test_clear_plan_from_erg_is_a_switch() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	rig.run(40.0)
	var t_clear := rig.t
	rig.gov.clear_plan()
	assert_almost_eq(float(rig.s()["last_switch_t"]), t_clear, 1e-6)


## SAF-6 across sessions (the W3 repro): the menus ride SIM flat, the next governor on the same
## trainer starts an ERG phase (a switch), and a SIM block 1 s later is refused. A switch made
## under the old governor carries over to the next one (adopt_connection) on its own clock.
func test_switch_spacing_holds_across_the_hand_over() -> void:
	var rig := make_rig({}, follower())
	rig.run(5.0)
	var g := _next_governor(rig)
	g.set_plan(plan_with_cooldown([erg(Wl.WARMUP, 50.0, 300.0)]))
	g.start_phase(0)
	rig.run(1.0)
	assert_eq(
		(rig.device as ScriptedDevice).mode, Wl.ERG, "precondition: the session switched to ERG"
	)
	assert_almost_eq(
		float(rig.s()["last_switch_t"]),
		0.0,
		1e-6,
		"the SIM flat -> ERG switch at the new governor's t 0"
	)
	assert_true(
		rig.directive({"mode": "SIM", "duration_s": 15.0})["refused"],
		"SIM -> ERG -> SIM within 1 s is refused"
	)
	assert_push_warning("switch_spacing")
	rig.run(39.0)
	g.clear_plan()
	assert_almost_eq(float(rig.s()["last_switch_t"]), 40.0, 1e-6, "ERG -> SIM flat at t 40")
	var g2 := _next_governor(rig)
	assert_almost_eq(
		float(rig.s()["last_switch_t"]), 0.0, 1e-6, "carried over, at the next governor's t 0"
	)
	g2.set_plan(plan_with_cooldown([erg(Wl.WORK, 70.0, 300.0)]))
	g2.start_phase(0)
	rig.run(1.0)
	assert_true(
		rig.directive({"mode": "SIM", "duration_s": 15.0})["refused"],
		"1 s after the carried switch: refused"
	)
	assert_push_warning("switch_spacing")


func test_clear_plan_ramps_from_erg_to_sim_flat() -> void:
	var dev: ScriptedDevice = follower()
	dev.erg_follow = 0.8
	var rig := make_rig({}, dev)
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	rig.run(30.0)
	assert_eq(dev.target_w, 160)
	var n := dev.writes.size()
	var t0 := rig.t
	rig.gov.clear_plan()
	var s := rig.s()
	assert_eq(int(s["phase_index"]), -1)
	assert_eq(s["desired_mode"], Wl.OFF)
	assert_true(rig.directive({"target_pct": 70.0})["refused"], "no phase: directives are refused")
	rig.run(3.0)
	var after := dev.writes.slice(n)
	assert_eq(after.size(), 2, "the 4.5 step-down, then SIM flat")
	assert_eq(after[0]["op"], "erg")
	assert_eq(int(after[0]["w"]), 128, "min(applied target, 3 s power)")
	assert_eq(after[1]["op"], "sim")
	assert_almost_eq(float(after[1]["grade_pct"]), 0.0, 1e-12)
	assert_almost_eq(float(after[1]["wind_mps"]), 0.0, 1e-12)
	assert_gte(float(after[1]["t"]) - float(after[0]["t"]), 0.5 - 1e-6, "one write slot apart")
	assert_lt(float(after[1]["t"]) - t0, 1.5, "promptly")
	assert_eq(rig.s()["mode"], Wl.SIM)
	assert_eq(dev.mode, Wl.SIM)


func test_clear_plan_ends_a_sim_block() -> void:
	var dev: ScriptedDevice = follower()
	var rig := make_rig({}, dev)
	rig.start([erg(Wl.WORK, 80.0, 600.0).with_range(50.0, 100.0)])
	rig.run(40.0)
	assert_false(rig.directive({"mode": "SIM", "duration_s": 20.0})["refused"])
	rig.run(1.0)
	assert_true(rig.s()["sim_block_active"])
	rig.gov.clear_plan()
	assert_false(rig.s()["sim_block_active"], "every channel cleared")


# --- adopt_connection: guards -------------------------------------------------------------------


func test_adopt_does_nothing_with_null_itself_or_another_device() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 60.0, 600.0)])
	rig.run(20.0)
	var before := rig.s()
	rig.gov.adopt_connection(null)
	rig.gov.adopt_connection(rig.gov)
	assert_eq(rig.s()["mode"], before["mode"])
	assert_eq(rig.s()["applied_target_w"], before["applied_target_w"])
	var lone: SafetyGovernor = autofree(SafetyGovernor.new())
	lone.adopt_connection(rig.gov)
	assert_eq(lone.status()["mode"], Wl.OFF, "not bound to a device: nothing taken over")
	assert_almost_eq(float(lone.status()["last_switch_t"]), -1.0e9, 1.0e3, "no switch known")


# --- adopt_connection: the trainer's written state -------------------------------------------------


func test_the_next_governor_ramps_from_the_trainers_real_state() -> void:
	var dev: ScriptedDevice = follower()
	dev.erg_follow = 0.8
	var rig := make_rig({}, dev)
	rig.start([cooldown()])
	rig.run(30.0)
	assert_eq(dev.target_w, 100, "the cool-down's 50%")
	var n := dev.writes.size()
	var g := _next_governor(rig)
	assert_eq(g.status()["mode"], Wl.ERG, "it knows the trainer is in ERG")
	assert_eq(int(g.status()["applied_target_w"]), 100)
	rig.run(3.0)
	var after := dev.writes.slice(n)
	assert_eq(after.size(), 2, "ERG -> SIM flat is ramped (4.5), not a jump")
	assert_eq(after[0]["op"], "erg")
	assert_eq(int(after[0]["w"]), 80, "max(floor, min(applied, 3 s power))")
	assert_eq(after[1]["op"], "sim")
	assert_almost_eq(float(after[1]["grade_pct"]), 0.0, 1e-12)
	assert_almost_eq(float(after[1]["wind_mps"]), 0.0, 1e-12)


func test_the_write_slot_holds_across_the_hand_over() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	rig.run(30.0)
	var dev: ScriptedDevice = rig.device
	rig.gov.clear_plan()
	var n := dev.writes.size()
	while dev.writes.size() == n:
		rig.step()
	var t_last := float(dev.writes[dev.writes.size() - 1]["t"])
	_next_governor(rig)
	rig.start([erg(Wl.WORK, 70.0, 600.0)])
	rig.run(2.0)
	var later := dev.writes_of("erg", t_last + 1e-6)
	assert_gt(later.size(), 0)
	assert_gte(
		float(later[0]["t"]) - t_last,
		0.5 - 1e-6,
		"no write within 0.5 s of the old governor's last one"
	)
	assert_lte(dev.max_writes_in_window(1.0), 2)


func test_a_shut_down_predecessor_leaves_the_mode_off() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 60.0, 600.0)])
	rig.run(20.0)
	rig.gov.shutdown()
	var g := _next_governor(rig)
	assert_eq(g.status()["mode"], Wl.OFF, "SIM flat then Stop went out")
	assert_false(bool(g.status()["shut_down"]))


# --- adopt_connection: panic -------------------------------------------------------------------


## BRIEF 4.6.3: panic holds until the player resumes. A session starting on the same trainer (a
## client's lobby panic, then session_start) builds a new governor; the panic carries to it, so
## no ERG target goes out until resume(), and resume() enters from the floor as always.
func test_panic_carries_to_the_next_governor_until_resume() -> void:
	var rig := make_rig({}, follower())
	rig.run(5.0)
	rig.gov.emergency_safe()
	var dev: ScriptedDevice = rig.device
	var n := dev.writes.size()
	var g := _next_governor(rig)
	assert_true(g.is_panic(), "the panic carries to the session's governor")
	assert_true(bool(g.status()["panic"]))
	assert_eq(g.status()["clamped_by"], [Wl.CLAMP_PANIC])
	rig.start([erg(Wl.WORK, 100.0, 600.0)])
	rig.run(20.0)
	assert_eq(dev.writes.size(), n, "nothing written: the trainer holds SIM flat")
	assert_eq(dev.mode, Wl.SIM)
	assert_almost_eq(dev.grade_pct, 0.0, 1e-9)
	assert_eq(rig.applied_w(), 0, "no ERG target while the panic holds")
	g.resume()
	rig.step()
	assert_eq(dev.writes[n]["op"], "erg")
	assert_eq(int(dev.writes[n]["w"]), 50, "the resume enters from the floor")
	rig.run(1.0)
	assert_eq(dev.target_w, 200, "then the target")


## The panic carries across every hand-over on the device: menu -> session -> menu -> session.
func test_panic_carries_across_repeated_hand_overs() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 80.0, 600.0)])
	rig.run(10.0)
	rig.gov.emergency_safe()
	var dev: ScriptedDevice = rig.device
	var n := dev.writes.size()
	for i in 3:
		var g := _next_governor(rig)
		assert_true(g.is_panic(), "hand-over %d keeps the panic" % i)
		rig.start([erg(Wl.WORK, 90.0, 600.0)])
		rig.run(5.0)
	assert_eq(dev.writes.size(), n, "no write through the hand-overs")
	assert_eq(dev.mode, Wl.SIM)


## A predecessor shut down in panic (it wrote SIM flat, then Stop) still hands the panic on: the
## next governor puts the trainer at SIM flat at once and holds it there.
func test_panic_carries_from_a_shut_down_predecessor() -> void:
	var rig := make_rig({}, follower())
	rig.start([erg(Wl.WORK, 60.0, 600.0)])
	rig.run(20.0)
	rig.gov.emergency_safe()
	rig.gov.shutdown()
	var dev: ScriptedDevice = rig.device
	var n := dev.writes.size()
	var g := _next_governor(rig)
	assert_true(g.is_panic())
	assert_eq(dev.writes.size(), n + 1, "SIM flat at once")
	assert_eq(dev.writes[n]["op"], "sim")
	assert_almost_eq(float(dev.writes[n]["grade_pct"]), 0.0, 1e-9)
	rig.start([erg(Wl.WORK, 60.0, 600.0)])
	rig.run(10.0)
	assert_eq(dev.writes.size(), n + 1, "and holds it")


## A governor not in panic hands none on, and another device starts without it.
func test_no_panic_carries_without_one_or_to_another_device() -> void:
	var rig := make_rig({}, follower())
	rig.run(2.0)
	assert_false(_next_governor(rig).is_panic())
	rig.gov.emergency_safe()
	var g := _next_governor(rig, {}, follower())
	assert_false(g.is_panic(), "a new device is a new connection")
