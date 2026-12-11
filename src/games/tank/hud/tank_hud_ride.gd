class_name TankHudRide
extends TankHudCtl
## The ride plate, a slim brass nameplate on top of "My numbers" (222 x 16 art px; TankHud.LAYOUT
## "ride"), in missions and in free roam alike: the ride's elapsed time at the left and its kcal at
## the right, from the platform's RideTotals (GAME_SDK 10.5). It shows nothing before the HUD sends
## them.

const W := 222
const H := 16

var m: Dictionary = {}


func refresh() -> void:
	m = face(game, totals)


## {elapsed, kcal}: the plate's texts ({} without totals).
static func face(p_game: TankGame, t: RideTotals) -> Dictionary:
	if t == null:
		return {}
	return {
		"elapsed": TankHud.tx(p_game, "TANK_HUD_ELAPSED", [t.elapsed_text()]),
		"kcal": TankHud.tx(p_game, "TANK_HUD_KCAL", [t.kcal()]),
	}


func paint() -> void:
	if m.is_empty():
		return
	D.plate(self, Rect2(0, 0, W, H))
	D.tall(self, 8, 3, str(m["elapsed"]), D.TEXT)
	D.tall_r(self, W - 8, 3, str(m["kcal"]), D.NUM)
