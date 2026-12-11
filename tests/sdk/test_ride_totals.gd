extends GutTest
## RideTotals (GAME_SDK 10.5): the local rider's work, kcal (24 % gross efficiency) and elapsed
## ride time, kept by the GameHost on every role from game ticks of running time only, and handed
## to the HUD.

const Kit := preload("res://tests/sdk/helpers/session_kit.gd")

var _root: Node = null
var _tmp: Array[String] = []


func before_each() -> void:
	_root = Node.new()
	add_child_autofree(_root)


func after_each() -> void:
	for d in _tmp:
		Kit.remove_tree(d)
	_tmp.clear()


func test_work_and_elapsed_add_up_per_tick() -> void:
	var t := RideTotals.new()
	for i in 1200:
		t.add_tick(250.0)
	assert_almost_eq(t.kj(), 15.0, 1e-6, "250 W for 60 s")
	assert_almost_eq(t.elapsed_s, 60.0, 1e-6)
	assert_eq(t.ticks, 1200)
	assert_eq(t.elapsed_text(), "1:00", "1200 steps of 0.05 s read a full minute")
	assert_eq(t.kcal(), 15, "15 kJ / (4.184 x 0.24) = 14.94 kcal")
	t.add_tick(-80.0)
	t.add_tick(NAN)
	assert_almost_eq(t.kj(), 15.0, 1e-6, "negative or unknown power adds no work")
	assert_eq(t.ticks, 1202, "but the time still counts")
	t.add_tick(300.0, 0.0)
	assert_eq(t.ticks, 1202, "a zero step adds nothing")
	t.reset()
	assert_eq(t.to_dict(), {"kj": 0.0, "kcal": 0, "elapsed_s": 0.0})


func test_kcal_at_24_percent_gross_efficiency() -> void:
	assert_eq(RideTotals.kcal_from_kj(0.0), 0)
	assert_eq(RideTotals.kcal_from_kj(-5.0), 0)
	assert_eq(RideTotals.kcal_from_kj(INF), 0)
	assert_eq(RideTotals.kcal_from_kj(1004.16), 1000, "kJ / 1.00416")
	assert_eq(RideTotals.kcal_from_kj(600.0), 598, "an hour at about 167 W")
	assert_almost_eq(RideTotals.kcal_exact(4.184 * 0.24), 1.0, 1e-9)


func test_elapsed_reads_whole_seconds_counted_up() -> void:
	assert_eq(RideTotals.clock_text(0.0), "0:00")
	assert_eq(RideTotals.clock_text(59.95), "0:59", "never rounds a second up early")
	assert_eq(RideTotals.clock_text(605.0), "10:05")
	assert_eq(RideTotals.clock_text(3725.0), "1:02:05")
	assert_eq(RideTotals.clock_text(-3.0), "0:00")


func test_solo_counts_running_ticks_and_matches_the_results_kj() -> void:
	var b := Kit.solo(_root, "tiny")
	_tmp.append(str(b["tmp"]))
	var host: GameHost = b["host"]
	var rider: LocalRider = b["riders"][1]
	rider.set("follow_target", false)
	rider.set("power_w", 200.0)
	Kit.step(b, 5)
	assert_eq(host.ride_totals().ticks, 0, "nothing before the start")
	host.start()
	Kit.step(b, 200)
	var t := host.ride_totals()
	assert_same(t, host.ride_totals(1), "0 is this machine's rider")
	assert_almost_eq(t.elapsed_s, 10.0, 1e-6, "200 running ticks")
	assert_almost_eq(t.kj(), 2.0, 1e-6, "200 W for 10 s")
	assert_almost_eq(t.kj(), host.ctx.stats.kj(1), 1e-9, "the results row's kJ")
	host.pause("user")
	Kit.step(b, 100)
	assert_almost_eq(t.elapsed_s, 10.0, 1e-6, "paused time does not count")
	assert_almost_eq(t.kj(), 2.0, 1e-6, "nor does its work")
	host.resume()
	Kit.step(b, 20)
	assert_almost_eq(t.elapsed_s, 11.0, 1e-6, "it counts on after the pause")
	var rep := host.report_data()
	assert_almost_eq(float(rep["ride_totals"]["1"]["kj"]), 2.2, 1e-6, "in the report")


func test_a_client_keeps_its_own_riders_totals() -> void:
	var b := Kit.multi(_root, 2, "tiny")
	_tmp.append(str(b["tmp"]))
	assert_eq(b["err"], "")
	var riders: Dictionary = b["riders"]
	for peer: int in [1, 2]:
		(riders[peer] as LocalRider).set("follow_target", false)
	(riders[1] as LocalRider).set("power_w", 200.0)
	(riders[2] as LocalRider).set("power_w", 100.0)
	Kit.start(b)
	Kit.step(b, 400)
	var host: GameHost = b["host"]
	var client: GameHost = (b["clients"] as Array)[0]
	assert_eq(client.state, "running")
	var mine := client.ride_totals()
	assert_gt(mine.ticks, 300, "the client counts from its session start")
	assert_almost_eq(mine.kj(), mine.elapsed_s * 0.1, 1e-6, "its own 100 W, not the host's")
	assert_almost_eq(host.ride_totals().kj(), host.ride_totals().elapsed_s * 0.2, 1e-6)
	assert_true(
		absf(mine.elapsed_s - host.ride_totals().elapsed_s) <= 1.0,
		"host %.2f s, client %.2f s" % [host.ride_totals().elapsed_s, mine.elapsed_s]
	)
