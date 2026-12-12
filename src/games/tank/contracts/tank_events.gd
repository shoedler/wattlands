class_name TankEvents
extends RefCounted
## Game events (brief 2.6; G0 contract). The rules return them from TankRules.step; the module
## sends each with send_event (host), raises the host's own effects where it sends them, and
## clients apply them in apply_event in the host's order. Every number is an int (declared in
## INT_FIELDS, returned by int_fields()). Never name an event "snapshot" or "wl.*".
##
##   segment    {i: the segment's index (the plan phase index of the unsplit plans; v3), sg: seg
##               code, st: stage}                                          the group entered a segment
##   rotation   reserved (v3 retired rotation: seat choice replaces it): never emitted, kept in TYPES
##              and INT_FIELDS so the name stays taken on the wire
##   shot       {s: slot or -1 (enemy), sh: shell type, id: shell id, src: enemy id or 0,
##               e: enemy code or 0, rng_m: v4 far shells: the range in metres (ours: where it
##               lands, theirs: the shooter's range), 0 on a near shell; a far shell also carries
##               flight_s: seconds of flight, a float to 0.01 s (FLOAT_FIELDS)}
##   hit        {on: ON_*, id: target id (0 the tank), dmg: the round's damage before the berm
##               (rounded), sh: shell type, b: the part the berm absorbed (rounded), x: world x px,
##               v4: range in m for a far hit on an enemy or the boss};
##               a tank hit by the Behemoth's main gun has sh SHELL_BOSS_MAIN
##   kill       {id, e: enemy code (BOSS_CODE for the Behemoth), by: BY_*, s: credited slot or -1}
##   ram, dodge reserved (v1's Ram and boss dodge; v2 removed both, brief 2.4): never emitted, kept
##              in TYPES and INT_FIELDS so their names stay taken on the wire
##   breakdown  {}                                                        the hull hit 0 HP
##   repaired   {hp}                                                      back to 40 HP
##   overrun    {sg: seg code, st: stage}                                 the previous segment hit max_s
##   boss_phase {p: TankIds.BOSS_*}
## Additive (G0): latch {s, sh: shell type} for sound and view (v3: the Loader stowed a shell of
## that type in the ready rack); lever {s, lv} is reserved (v3
## retired the Bulwark's gearbox): never emitted, kept so the name stays taken on the wire.
## Additive (v2, brief 2.4, 2.6, 2.10):
##   evade      {id: the shooter's id (an enemy, or the Behemoth's turret part id), e: enemy code
##               (BOSS_CODE for the Behemoth's main gun), ok: 1 the shot missed (a rider held the
##               sprint rule inside the telegraph) / 0 it was not evaded, s: the slot whose surge
##               made it miss (the lowest such slot; -1 when not evaded)}: every telegraphed shot
##               that resolves (the shot event follows it in the same tick)
##   turn       {s: the slot that turned or -1 (Autopilot at a map end), dir: the new travel
##               direction TankIds.DIR_*}                         free roam: the tank turns round
##   time_up    {p: patrols raised before it}                  free roam: min_s reached, no new patrols
## Additive (v3, brief "Seat choice and switching"):
##   seat       {s: slot, from: the engine code of the seat left, to: the engine code of the seat
##               taken}                                         a rider moved seats (arrived)
## Additive (v4):
##   tank_lost  {n: losses so far, sg: seg code, st: stage}        the hull hit 0 HP on Normal or Hard
##   stage_restart {sg, st, hp}                       the tow ended, the world is set up again
##   ambush     {id, e}                               a near threat burst from the bushes
##   escaped    {id, e}                               it got away (no reward, no penalty)
##   splash     {r: metres from the hull, sh, f: 1 ours / 0 theirs}      a far shell hit nothing
## v4 semantics (R): a telegraphed far shot's evade event comes at impact, after its shot; every
## telegraphed shot that lands raises one. hit's dmg stays before difficulty (haptics read it).
##
## Semantics the jolts depend on (brief 2.7; the director reads them this way):
## - An evaded shot misses: no `hit` event, so no jolt.
## - During a breakdown or a tow (damage ignored) a round that lands still emits `hit` with dmg 0:
##   no jolt.
## - A hit the berm absorbs keeps its pre-berm dmg (b says how much the berm took): it is felt by
##   what hit the tank, not by what got through.
## - A Behemoth main-gun hit is `hit` with sh SHELL_BOSS_MAIN: is_boss_main_hit, never is_tank_hit,
##   so it sends the boss_hit jolt and none of the damage-sized ones.
## - At most one jolt per receiver per tick, the strongest of the tick's hits (crew-wide;
##   TankDirector.crew_haptic picks it); one that is no stronger than the receiver's last and comes
##   inside its gap is dropped, never queued.

const SEGMENT := "segment"
## Reserved (v3 retired rotation; never emitted).
const ROTATION := "rotation"
const SHOT := "shot"
const HIT := "hit"
const KILL := "kill"
## Reserved (v1; never emitted in v2).
const RAM := "ram"
## Reserved (v1; never emitted in v2).
const DODGE := "dodge"
const BREAKDOWN := "breakdown"
const REPAIRED := "repaired"
const OVERRUN := "overrun"
const BOSS_PHASE := "boss_phase"
const LATCH := "latch"
## Reserved (v3 retired the Bulwark's gearbox; never emitted).
const LEVER := "lever"
const EVADE := "evade"
const TURN := "turn"
const TIME_UP := "time_up"
## v3: a rider moved seats.
const SEAT := "seat"
## v4: {n: losses so far, sg: seg code, st: stage}.
const TANK_LOST := "tank_lost"
## v4: {sg, st, hp}: the tow ended, the world is set up again.
const STAGE_RESTART := "stage_restart"
## v4: {id, e}: a near threat burst from the bushes.
const AMBUSH := "ambush"
## v4: {id, e}: it got away (no reward, no penalty).
const ESCAPED := "escaped"
## v4: {r: metres from the hull, sh, f: 1 ours / 0 theirs}: a shell hit nothing.
const SPLASH := "splash"
const TYPES: Array[String] = [
	SEGMENT,
	ROTATION,
	SHOT,
	HIT,
	KILL,
	RAM,
	DODGE,
	BREAKDOWN,
	REPAIRED,
	OVERRUN,
	BOSS_PHASE,
	LATCH,
	LEVER,
	EVADE,
	TURN,
	TIME_UP,
	SEAT,
	TANK_LOST,
	STAGE_RESTART,
	AMBUSH,
	ESCAPED,
	SPLASH
]

## hit "on"
const ON_TANK := 0
const ON_ENEMY := 1
const ON_BOSS := 2
const ON_OBSTACLE := 3
## kill "by" (1 was v1's Ram: reserved, never used in v2)
const BY_SHELL := 0
const BY_BARRAGE := 2
## v2: a bow-gun burst (brief 2.4 Gun).
const BY_BOW := 3

## int_fields() entries for every event type (the snapshot's are TankSnapshotSchema.INT_PATHS).
const INT_FIELDS := {
	SEGMENT: ["i", "sg", "st"],
	ROTATION: ["r[][]"],
	SHOT: ["s", "sh", "id", "src", "e", "rng_m"],
	HIT: ["on", "id", "dmg", "sh", "b", "x"],
	KILL: ["id", "e", "by", "s"],
	RAM: ["s", "ok", "id"],
	DODGE: ["s"],
	BREAKDOWN: [],
	REPAIRED: ["hp"],
	OVERRUN: ["sg", "st"],
	BOSS_PHASE: ["p"],
	LATCH: ["s", "sh"],
	LEVER: ["s", "lv"],
	EVADE: ["id", "e", "ok", "s"],
	TURN: ["s", "dir"],
	TIME_UP: ["p"],
	SEAT: ["s", "from", "to"],
	TANK_LOST: ["n", "sg", "st"],
	STAGE_RESTART: ["sg", "st", "hp"],
	AMBUSH: ["id", "e"],
	ESCAPED: ["id", "e"],
	SPLASH: ["r", "sh", "f"],
}
## v4: the one event number that is not an int: seconds of flight, rounded to 0.01 s (whole seconds
## would lose what the incoming whistle's pitch needs). Only on far shots.
const FLOAT_FIELDS := {SHOT: ["flight_s"]}


## "" when `event` has a known type, every declared number (an Array or an Array of Arrays where
## the path says so) and, on a far shot, a numeric flight_s; else the problem. A client runs it
## before it reads an event.
static func check(event: Dictionary) -> String:
	var type := str(event.get("type", ""))
	if not INT_FIELDS.has(type):
		return "unknown type %s" % type
	var problem := WireRead.int_path_problem(event, INT_FIELDS[type])
	if problem != "":
		return "%s: %s" % [type, problem]
	if event.has("flight_s") and not WireRead.is_number(event["flight_s"]):
		return "%s: flight_s is not a number" % type
	return ""


static func segment(index: int, seg: String, stage: int) -> Dictionary:
	return {"type": SEGMENT, "i": index, "sg": TankIds.seg_code(seg), "st": stage}


## `flight_s` > 0 marks a far shell (v4): only then does the event carry flight_s.
static func shot(
	slot: int,
	shell: int,
	shell_id: int,
	src: int = 0,
	enemy_code: int = 0,
	flight_s: float = 0.0,
	rng_m: float = 0.0
) -> Dictionary:
	var e := {
		"type": SHOT,
		"s": slot,
		"sh": shell,
		"id": shell_id,
		"src": src,
		"e": enemy_code,
		"rng_m": roundi(rng_m)
	}
	if flight_s > 0.0:
		e["flight_s"] = roundf(flight_s * 100.0) / 100.0
	return e


static func hit(
	on: int, target_id: int, dmg: float, shell: int, berm: float, x: float
) -> Dictionary:
	return {
		"type": HIT,
		"on": on,
		"id": target_id,
		"dmg": roundi(dmg),
		"sh": shell,
		"b": roundi(berm),
		"x": roundi(x)
	}


static func kill(target_id: int, code: int, by: int, slot: int) -> Dictionary:
	return {"type": KILL, "id": target_id, "e": code, "by": by, "s": slot}


static func breakdown() -> Dictionary:
	return {"type": BREAKDOWN}


static func repaired(hp: float) -> Dictionary:
	return {"type": REPAIRED, "hp": roundi(hp)}


static func overrun(seg: String, stage: int) -> Dictionary:
	return {"type": OVERRUN, "sg": TankIds.seg_code(seg), "st": stage}


static func boss_phase(phase: int) -> Dictionary:
	return {"type": BOSS_PHASE, "p": phase}


static func latch(slot: int, shell: int) -> Dictionary:
	return {"type": LATCH, "s": slot, "sh": shell}


## v3: the rider in `slot` moved from seat `from_engine` to `to_engine` (TankIds engine ids; the
## event carries their codes).
static func seat(slot: int, from_engine: String, to_engine: String) -> Dictionary:
	return {
		"type": SEAT,
		"s": slot,
		"from": TankIds.engine_code(from_engine),
		"to": TankIds.engine_code(to_engine)
	}


## A telegraphed shot resolved: `ok` true when the crew's surge made it miss; `slot` the rider
## whose surge did it (-1 when not evaded).
static func evade(shooter_id: int, code: int, ok: bool, slot: int = -1) -> Dictionary:
	return {"type": EVADE, "id": shooter_id, "e": code, "ok": int(ok), "s": slot if ok else -1}


## The tank turned round (free roam); `dir` is the new TankIds.DIR_*.
static func turn(slot: int, dir: int) -> Dictionary:
	return {"type": TURN, "s": slot, "dir": dir}


## Free roam's time up; `patrols`: how many patrols came before it (none come after: the results'
## TANK_TEAM_PATROLS equals it).
static func time_up(patrols: int = 0) -> Dictionary:
	return {"type": TIME_UP, "p": patrols}


## v4: the crew lost the tank (`n` losses so far) on stage `stage` of segment `seg`.
static func tank_lost(n: int, seg: String, stage: int) -> Dictionary:
	return {"type": TANK_LOST, "n": n, "sg": TankIds.seg_code(seg), "st": stage}


## v4: the tow ended; the stage starts over with the hull at `hp`.
static func stage_restart(seg: String, stage: int, hp: float) -> Dictionary:
	return {"type": STAGE_RESTART, "sg": TankIds.seg_code(seg), "st": stage, "hp": roundi(hp)}


## v4: enemy `id` of code `code` burst from the bushes.
static func ambush(id: int, code: int) -> Dictionary:
	return {"type": AMBUSH, "id": id, "e": code}


## v4: near threat `id` got away.
static func escaped(id: int, code: int) -> Dictionary:
	return {"type": ESCAPED, "id": id, "e": code}


## v4: far shell `shell` (a type) landed `range_m` from the hull and hit nothing.
static func splash(range_m: float, shell: int, friendly: bool) -> Dictionary:
	return {"type": SPLASH, "r": roundi(range_m), "sh": shell, "f": int(friendly)}


## True for a hit on the tank of at least `min_damage` (brief 2.7, the jolt sized by the damage):
## the round's damage, before the berm absorbed any. A Behemoth main-gun hit is excluded: it is
## is_boss_main_hit (its own, larger jolt).
static func is_tank_hit(e: Dictionary, min_damage: float) -> bool:
	return (
		str(e.get("type", "")) == HIT
		and int(e.get("on", -1)) == ON_TANK
		and int(e.get("sh", 0)) != TankIds.SHELL_BOSS_MAIN
		and float(e.get("dmg", 0)) >= min_damage
	)


## True for a hit on the tank by the Behemoth's main gun (the boss_hit haptic).
static func is_boss_main_hit(e: Dictionary) -> bool:
	return (
		str(e.get("type", "")) == HIT
		and int(e.get("on", -1)) == ON_TANK
		and int(e.get("sh", 0)) == TankIds.SHELL_BOSS_MAIN
	)
