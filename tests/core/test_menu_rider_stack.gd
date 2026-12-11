extends GutTest
## W2r2: the app's rider between sessions, with the real trainer stack (WlTrainerService,
## LocalRider, SafetyGovernor and its TrainerController, MockTrainer; only the bus is
## injected). Menus ride free at SIM grade 0, wind 0, also right after a session's cool-down
## or an interval cut short by End ride, and the step there is ramped (BRIEF 4.5). There is no
## warm-up: a session's targets apply as planned from its first phase.

const Fakes := preload("res://tests/core/helpers/fakes.gd")
const Util := preload("res://tests/core/helpers/core_test_util.gd")
const DT := Wl.SIM_DT

var _dir: String = ""
var _bus: WlEventBus = null
var _settings: WlSettings = null
var _router: Fakes.FakeInputRouter = null
var _manager: Fakes.FakeConnectionManager = null


func before_each() -> void:
	CmdLine.set_args(PackedStringArray(), true)
	_dir = Paths.make_temp_dir("wattlands_menu_rider_test")
	Paths.set_override(_dir)
	_bus = WlEventBus.new()
	autofree(_bus)
	_settings = WlSettings.new()
	_settings.bus = _bus
	autofree(_settings)
	_settings.load_all()
	_router = Fakes.FakeInputRouter.new()
	autofree(_router)
	_manager = null


func after_each() -> void:
	Paths.set_override("")
	CmdLine.set_args(PackedStringArray(), false)
	Util.remove_tree(_dir)
	await wait_process_frames(1)


func _args(list: Array) -> void:
	var a := PackedStringArray()
	for s: String in list:
		a.append(s)
	CmdLine.set_args(a, true)


## A service whose rider runs the real governor, gestures and cadence estimator.
func _make() -> WlTrainerService:
	var svc := WlTrainerService.new()
	svc.settings = _settings
	svc.bus = _bus
	svc.input_router = _router
	svc.connection_factory = func() -> FtmsConnectionManager:
		_manager = Fakes.FakeConnectionManager.new()
		return _manager
	svc.rider_options_factory = func() -> Dictionary: return {"bus": _bus}
	add_child_autofree(svc)
	return svc


## Menu time: the service ticks its rider.
func _menus(svc: WlTrainerService, seconds: float) -> void:
	for _i in roundi(seconds / DT):
		svc.step()


## Session time: the GameHost ticks the rider (the service doesn't).
func _ride(r: LocalRider, seconds: float) -> void:
	for _i in roundi(seconds / DT):
		r.tick(DT)


## What the app shell does at a session start: the menu rider becomes the session rider on the
## same device (SessionLauncher.build_config), the GameHost takes over ticking and starts phase 0.
func _session(svc: WlTrainerService, phases: Array, rec: RideRecorderApi = null) -> LocalRider:
	var r := svc.local_rider()
	svc.set_external_tick(true)
	var opts := {
		"multiplayer": false,
		"scaling_mode": Wl.FAIR_FTP,
		"bus": _bus,
	}
	if rec != null:
		opts["recorder"] = rec
	r.setup(1, _settings.profile, _settings.profile.to_slot(1, Wl.FAIR_FTP), svc.device(), opts)
	var plan := EffortPlan.of(phases)
	plan.add(PlanPhase.erg(Wl.COOLDOWN, 50.0, 180.0, "Cool-down").with_lap())
	plan.cooldown_appended = true
	r.set_plan(plan)
	r.start_phase(0)
	return r


## Every control response the mock sends (one per write, on the tick after it), with the state
## the write left: [op, commanded_mode, commanded_target_w, commanded_grade_pct, wind, t].
func _watch_writes(m: MockTrainer, out: Array) -> void:
	m.control_response.connect(
		func(op: int, _result: int) -> void:
			out.append(
				[
					op,
					m.commanded_mode,
					m.commanded_target_w,
					m.commanded_grade_pct,
					m.commanded_wind_mps,
					m.platform_time_s()
				]
			)
	)


func _assert_sim_flat(svc: WlTrainerService, why: String) -> void:
	var m := svc.device() as MockTrainer
	assert_eq(m.commanded_mode, Wl.SIM, "the trainer is in SIM (%s)" % why)
	assert_almost_eq(m.commanded_grade_pct, 0.0, 1e-12, "grade 0 (%s)" % why)
	assert_almost_eq(m.commanded_wind_mps, 0.0, 1e-12, "wind 0 (%s)" % why)
	var r := svc.local_rider()
	var st := r.governor.status()
	assert_eq(st["mode"], Wl.SIM)
	assert_eq(st["desired_mode"], Wl.OFF, "nothing planned (%s)" % why)
	assert_eq(int(st["applied_target_w"]), 0)
	var tel := r.telemetry()
	assert_eq(tel.mode, Wl.SIM)
	assert_almost_eq(tel.applied_grade_pct, 0.0, 1e-12)


# --- menus ride SIM flat -------------------------------------------------------------------------


func test_menus_ride_sim_flat_from_the_start() -> void:
	_args(["--mock-trainer=erg"])
	var svc := _make()
	svc.start()
	_menus(svc, 3.0)
	_assert_sim_flat(svc, "menus at launch")
	var m := svc.device() as MockTrainer
	var n := m.command_count
	assert_eq(n, 1, "one write")
	_menus(svc, 20.0)
	assert_eq(m.command_count, n, "nothing more while nothing changes")


func test_end_ride_mid_interval_hands_back_to_sim_flat_through_a_ramp() -> void:
	# A rider at 80% of the ERG target, so the 4.5 step-down has something to step down to.
	_args(["--mock-trainer=erg:compliance=0.8"])
	var svc := _make()
	svc.start()
	_menus(svc, 5.0)
	var r := _session(
		svc, [PlanPhase.erg(Wl.WARMUP, 50.0, 60.0), PlanPhase.erg(Wl.WORK, 80.0, 600.0)]
	)
	_ride(r, 60.0)
	r.start_phase(1)
	_ride(r, 30.0)
	var m := svc.device() as MockTrainer
	assert_eq(m.commanded_mode, Wl.ERG)
	assert_eq(m.commanded_target_w, 160, "80% of 200 W (an unverified FTP is used as given)")
	var writes: Array = []
	_watch_writes(m, writes)
	# End ride mid-interval: the session ends and hands ticking back.
	svc.set_external_tick(false)
	assert_null(r.plan(), "the menu rider has no plan")
	assert_eq(r.telemetry().phase_index, -1)
	_menus(svc, 3.0)
	_assert_sim_flat(svc, "after End ride")
	assert_eq(writes.size(), 2, "the ERG step-down, then SIM flat")
	assert_eq(writes[0][1], Wl.ERG, "step 1 stays in ERG")
	assert_between(
		int(writes[0][2]), 118, 140, "at min(applied target, 3 s power): the rider's ~128 W"
	)
	assert_eq(writes[1][1], Wl.SIM)
	assert_gte(float(writes[1][5]) - float(writes[0][5]), 0.5 - 1e-6, "one write slot apart")
	var n := m.command_count
	_menus(svc, 10.0)
	assert_eq(m.command_count, n, "SIM flat holds")


func test_after_the_cooldown_menus_ride_sim_flat() -> void:
	_args(["--mock-trainer=erg"])
	var svc := _make()
	svc.start()
	var r := _session(svc, [PlanPhase.erg(Wl.WORK, 60.0, 60.0)])
	_ride(r, 60.0)
	r.start_phase(1)
	_ride(r, 30.0)
	var m := svc.device() as MockTrainer
	assert_eq(m.commanded_mode, Wl.ERG)
	assert_eq(m.commanded_target_w, 100, "the cool-down's 50% of 200 W")
	svc.set_external_tick(false)
	_menus(svc, 2.0)
	_assert_sim_flat(svc, "after the cool-down")


func test_while_the_ride_still_records_the_plan_is_dropped_at_once() -> void:
	_args(["--mock-trainer=erg"])
	var svc := _make()
	svc.start()
	var rec := Fakes.FakeRecorder.new()
	var r := _session(svc, [PlanPhase.erg(Wl.WORK, 90.0, 600.0)], rec)
	_ride(r, 40.0)
	var m := svc.device() as MockTrainer
	assert_eq(m.commanded_mode, Wl.ERG)
	svc.set_external_tick(false)
	assert_true(svc.is_menu_reset_pending(), "the ride still has to be saved")
	assert_null(r.plan(), "the session plan is dropped anyway")
	assert_eq(r.recorder, rec, "the ride keeps recording until it's saved")
	_menus(svc, 2.0)
	_assert_sim_flat(svc, "waiting for the ride to be saved")
	assert_true(rec.records.size() > 0)
	r.finish_ride()
	_menus(svc, 1.0)
	assert_false(svc.is_menu_reset_pending())
	_assert_sim_flat(svc, "after the menu reset")


# --- no warm-up ---------------------------------------------------------------------------------


func test_a_session_right_after_the_menus_applies_its_targets_as_planned() -> void:
	_args(["--mock-trainer=erg"])
	var svc := _make()
	svc.start()
	_menus(svc, 20.0)
	var r := _session(svc, [PlanPhase.erg(Wl.WORK, 80.0, 600.0)])
	assert_false(r.governor.status().has("warmup_remaining_s"), "no warm-up in the status")
	_ride(r, 10.0)
	assert_eq(int(r.governor.status()["applied_target_w"]), 160, "80% of 200 W at once")
	assert_does_not_have(r.governor.status()["clamped_by"], Wl.CLAMP_WARMUP)
	svc.set_external_tick(false)
	_menus(svc, 2.0)
	_assert_sim_flat(svc, "after the session")
