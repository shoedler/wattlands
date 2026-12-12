extends "res://tests/app/app_test_base.gd"
## BRIEF 4.6.3 on the app's real client path: a panic holds until the rider resumes, also when a
## session starts on top of it. A client rider who panics in the lobby (InputRouter fires panic
## anywhere; TrainerService hands it to the menu rider) and then gets the host's session_start
## launches at once; LocalRider.setup() builds the session's governor on the same trainer. That
## governor stays in panic: no ERG target reaches the trainer, the session screen shows the
## panic overlay with its Resume the trainer item, and resuming enters ERG from the 50 W floor.
## The real GameHosts, the GameRegistry's Workout, real LocalRiders and two real WlNetSessions
## over a LoopbackTransport hub; time is stepped by hand.


func _go_real(f: AppFixture) -> LocalRider:
	var t := f.fake_trainer()
	var old: LocalRider = t.rider
	t.remove_child(old)
	old.free()
	var r := LocalRider.new()
	r.name = "LocalRider"
	t.add_child(r)
	t.rider = r
	f.services.registry = get_tree().root.get_node("GameRegistry") as WlGameRegistry
	f.services.game_host_factory = func() -> GameHost: return GameHost.new()
	return r


func _loop_net(hub: RefCounted, net_name: String) -> WlNetSession:
	var net := WlNetSession.new()
	net.name = net_name
	add_child_autofree(net)
	var t := LoopbackTransport.hub_transport(hub)
	net.use_transport(t)
	if t.get_parent() == null:
		net.add_child(t)
	return net


static func _pump(nets: Array, done: Callable, max_iter: int = 400) -> bool:
	for _k in max_iter:
		for n: Variant in nets:
			(n as WlNetSession).poll()
		if done.call():
			return true
	return false


func test_a_lobby_panic_holds_through_session_start_until_resume() -> void:
	var registry := get_tree().root.get_node("GameRegistry") as WlGameRegistry
	var games := AppLobbyModel.installed_games(registry)
	var hub: RefCounted = LoopbackTransport.create_hub()
	var host_net := _loop_net(hub, "HostNet")
	var host_prof := RiderProfile.new()
	host_prof.display_name = "Host"
	host_prof.ftp_w = 220.0
	host_prof.cp_w = 220.0
	host_prof.ftp_verified = true
	host_prof.created = true
	host_net.set_local_player_info(
		AppLobbyModel.player_info(host_prof, Wl.FAIR_FTP, {}, games, "ready")
	)
	host_net.host_room(8)
	assert_true(
		_pump(
			[host_net], func() -> bool: return host_net.room_code != "" and host_net.local_peer != 0
		),
		"the host has a room"
	)
	host_net.set_game("workout", str(registry.manifest("workout").get("version", "")), "e2e")
	host_net.set_ready(true)
	var prof := fx.give_profile(200.0, "Guest")
	var rider := _go_real(fx)
	var dev: MockTrainer = fx.trainer.device() as MockTrainer
	# The client's menu rider, as TrainerService sets it up on the trainer.
	rider.setup(1, prof, prof.to_slot(1, Wl.FAIR_FTP), dev, {"multiplayer": false})
	for _i in 40:
		rider.tick(Wl.SIM_DT)
	var cnet := _loop_net(hub, "ClientNet")
	fx.services.net = cnet
	cnet.set_local_player_info(
		AppLobbyModel.player_info(fx.settings.profile, Wl.FAIR_FTP, {}, games, "ready")
	)
	cnet.join_room(host_net.room_code)
	assert_true(
		_pump(
			[host_net, cnet],
			func() -> bool: return cnet.local_peer != 0 and host_net.peers().size() == 2
		),
		"the client joined"
	)
	cnet.set_ready(true)
	assert_true(
		_pump([host_net, cnet], func() -> bool: return host_net.all_ready()), "everyone ready"
	)
	# Backspace held in the lobby: TrainerService._on_panic hands it to the menu rider.
	rider.panic()
	assert_true(rider.governor.is_panic(), "precondition: the menu governor is in panic")
	assert_eq(dev.commanded_mode, Wl.SIM, "precondition: the trainer is at SIM flat")
	host_net.mark_started()
	var players := host_net.lobby_slots()
	var mine: PlayerSlot = null
	for p in players:
		if p.peer_id == host_net.local_peer:
			mine = p
	assert_not_null(mine, "the host's slot")
	if mine == null:
		return
	var hbus: WlEventBus = autofree(WlEventBus.new())
	var hdev := MockTrainer.from_spec("erg:compliance=1.0", 220.0)
	var hr := LocalRider.new()
	add_child_autofree(hr)
	hr.add_child(hdev)
	hr.setup(
		mine.peer_id, host_prof, mine, hdev, {"multiplayer": true, "record": false, "bus": hbus}
	)
	var gh := GameHost.new()
	add_child_autofree(gh)
	assert_eq(
		gh.setup(
			{
				"game_id": "workout",
				"content_id": "e2e",
				"seed": 3,
				"role": Wl.HOST,
				"players": players,
				"local_riders": {mine.peer_id: hr},
				"local_peer": mine.peer_id,
				"net": host_net,
				"bus": hbus,
				"registry": registry,
				"options": {},
				"scaling_mode": Wl.FAIR_FTP,
				"headless": true,
				"realtime": false,
				"record_rides": false,
				"report": false,
				"input_router": null
			}
		),
		""
	)
	# Like the lobby screen: the session screen opens in the signal chain of session_start.
	var s := AppSessionScreen.new()
	s.render_headless = true
	var opened := [false]
	cnet.game_message.connect(
		func(_from: int, d: Dictionary) -> void:
			if str(d.get("type", "")) == "session_start" and not opened[0]:
				opened[0] = true
				open_screen(s, {"role": Wl.CLIENT, "session_start": d.duplicate(true)})
	)
	gh.start()
	assert_true(
		_pump([host_net, cnet], func() -> bool: return opened[0]),
		"session_start reached the client"
	)
	if not opened[0]:
		s.free()
		return
	assert_eq(s.error, "", "the client session set up")
	if s.host == null:
		return
	assert_same(s.local_rider(), rider, "the session rides the menu rider, set up again")
	assert_true(rider.governor.is_panic(), "the session's governor is still in panic")
	assert_true(s.panicked, "the session screen shows the panic")
	assert_true(s.overlay.visible, "the panic overlay is up")
	assert_eq(s.overlay_title.text, AppScreen.t("APP_SESSION_PANIC_TITLE"))
	var ids: Array = []
	for item: Dictionary in s.overlay_items():
		ids.append(item["id"])
	assert_true(ids.has("resume_trainer"), "the overlay offers Resume the trainer: %s" % str(ids))
	var erg_steps := 0
	var n := 0
	while s.host.clock.platform_time() < 20.0 and n < 1000:
		gh.step()
		s.host.step()
		if dev.commanded_mode == Wl.ERG:
			erg_steps += 1
		n += 1
	assert_gt(n, 100, "the session ran")
	assert_eq(s.host.local_phase_state().kind, Wl.WARMUP, "in the e2e ramp-in (ERG)")
	assert_eq(erg_steps, 0, "no ERG target reached the trainer before the resume")
	assert_eq(dev.commanded_mode, Wl.SIM)
	assert_almost_eq(dev.commanded_grade_pct, 0.0, 1e-9, "the trainer holds a flat road")
	s.resume_trainer()
	assert_false(s.panicked)
	var entry_w := -1
	for _i in 60:
		gh.step()
		s.host.step()
		if entry_w < 0 and dev.commanded_mode == Wl.ERG:
			entry_w = dev.commanded_target_w
	assert_eq(entry_w, 50, "the resume enters ERG from the floor")
	assert_eq(dev.commanded_mode, Wl.ERG)
	assert_gt(dev.commanded_target_w, 50, "then the planned target")
