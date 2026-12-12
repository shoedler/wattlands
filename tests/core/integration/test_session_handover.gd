extends "res://tests/governor/gov_test_base.gd"
## W4: what a rider carries from one session to the next on the same trainer connection, with
## a real LocalRider and SafetyGovernor (LocalRider.setup() builds a new governor per session
## and for the menu reset; SafetyGovernor.adopt_connection hands over the connection state).
##   - SAF-6 (BRIEF 4.5): the menus' SIM flat into a session's first ERG phase is a switch, so a
##     directive SIM block needs 30 s after it.
## Adapted from the W3 proofs in build/w3/safety/test_w3_safety_governor.gd.


func _profile(ftp: float = 200.0) -> RiderProfile:
	var p := RiderProfile.new()
	p.ftp_w = ftp
	p.cp_w = ftp
	p.ftp_verified = true
	return p


func _setup(r: LocalRider, dev: TrainerDevice) -> void:
	var p := _profile()
	r.setup(1, p, p.to_slot(1, Wl.FAIR_FTP), dev, {"multiplayer": false})


func _rider_on(dev: TrainerDevice) -> LocalRider:
	var r := LocalRider.new()
	add_child_autofree(r)
	_setup(r, dev)
	return r


func _tick(r: LocalRider, seconds: float) -> void:
	for i in roundi(seconds / DT):
		r.tick(DT)


## SAF-6, the W3 repro (test_a_sim_block_right_after_the_menu_to_erg_switch_is_refused) with a
## LocalRider: the menus leave the trainer at SIM flat, the session's first phase is ERG, and a
## directive SIM block 1 s later is refused for the 30 s spacing (was: SIM -> ERG -> SIM in 1 s).
func test_a_sim_block_right_after_the_menu_to_erg_switch_is_refused() -> void:
	var dev: ScriptedDevice = follower()
	autofree(dev)
	var r := _rider_on(dev)
	_tick(r, 5.0)
	assert_eq(dev.mode, Wl.SIM, "precondition: the menus left the trainer at SIM flat")
	_setup(r, dev)
	r.set_plan(plan_with_cooldown([erg(Wl.WARMUP, 50.0, 300.0)]))
	r.start_phase(0)
	_tick(r, 1.0)
	assert_eq(dev.mode, Wl.ERG, "precondition: the session switched the trainer to ERG")
	var d := EffortDirective.from_dict({"mode": Wl.SIM, "duration_s": 15.0})
	var rec := r.apply_directive(d)
	assert_true(
		bool(rec["refused"]),
		"a SIM block 1 s after the SIM -> ERG switch is refused; got %s" % str(rec)
	)
	assert_eq(str(rec["reason"]), Wl.REFUSE_SWITCH_SPACING)
	assert_push_warning("switch_spacing")
	_tick(r, 2.0)
	var ops: Array = []
	for w: Dictionary in dev.writes:
		ops.append(str(w["op"]))
	assert_eq(ops.back(), "erg", "the trainer stays in ERG: %s" % str(ops))
	_tick(r, 27.0)
	assert_false(
		bool(r.apply_directive(d)["refused"]), "30 s after the switch the block is accepted"
	)


## BRIEF 4.6.3, with a real LocalRider: a panic in the menus (a client in the lobby) holds
## through LocalRider.setup() for the session on the same trainer, so the session's first ERG
## phase writes no target until the rider resumes; the resume enters from the floor.
func test_a_menu_panic_holds_into_the_session_until_resume() -> void:
	var dev: ScriptedDevice = follower()
	autofree(dev)
	var r := _rider_on(dev)
	_tick(r, 3.0)
	r.panic()
	var n := dev.writes.size()
	_setup(r, dev)
	assert_true(r.governor.is_panic(), "the session's governor is in panic")
	r.set_plan(plan_with_cooldown([erg(Wl.WARMUP, 60.0, 300.0)]))
	r.start_phase(0)
	_tick(r, 20.0)
	assert_eq(dev.writes.size(), n, "no write: the trainer holds SIM flat")
	assert_eq(dev.mode, Wl.SIM)
	assert_almost_eq(dev.grade_pct, 0.0, 1e-9)
	r.resume()
	_tick(r, 0.05)
	assert_eq(dev.writes[n]["op"], "erg")
	assert_eq(int(dev.writes[n]["w"]), 50, "the resume enters from the floor")
	_tick(r, 1.0)
	assert_eq(dev.target_w, 120, "then the target")


## A panic in a session holds through the hand-over to the menus and into the next session.
func test_a_session_panic_holds_through_the_next_hand_overs() -> void:
	var dev: ScriptedDevice = follower()
	autofree(dev)
	var r := _rider_on(dev)
	_setup(r, dev)
	r.set_plan(plan_with_cooldown([erg(Wl.WORK, 80.0, 300.0)]))
	r.start_phase(0)
	_tick(r, 10.0)
	r.panic()
	var n := dev.writes.size()
	_setup(r, dev)
	_tick(r, 5.0)
	_setup(r, dev)
	r.set_plan(plan_with_cooldown([erg(Wl.WORK, 80.0, 300.0)]))
	r.start_phase(0)
	_tick(r, 10.0)
	assert_true(r.governor.is_panic(), "still in panic two hand-overs later")
	assert_eq(dev.writes.size(), n, "nothing written since the panic")


func after_each() -> void:
	# Let the governors LocalRider.setup() replaced (queue_free) go before GUT counts orphans.
	await wait_process_frames(1)
