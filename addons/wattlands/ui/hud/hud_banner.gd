class_name HudBanner
extends VBoxContainer
## The banner area (BRIEF 3.9, 4.4): the trainer notice and the latest game banner. Pause has
## its own symbol (HudPauseBadge). The trainer notice (set_trainer_notice, 4.4: another app may
## hold control) stays up until cleared, in the smaller size, dark with an orange border. Game
## banners (ctx.hud.banner) show for their `seconds` of the session's platform time (HudLayer
## ticks them); a new one replaces the old. Banners line up on `side` (HudLayer sets it from
## the anchor). Owned by ui-hud.

## Panel margins and border around a banner label.
const PANEL_PAD := 44.0
## Banner text never shrinks below this in a small rect: a banner must read from 3 m, so it
## wraps or overflows the rect instead.
const MIN_FONT_PX := 32
## The smaller trainer notice's floor.
const MIN_SMALL_PX := 28

var font_px: int = WlTheme.BANNER_PX
## Widest a banner may get (HudLayer keeps centre stacks clear of the corners); text wraps
## past it.
var max_width: float = INF
## Which side the banners line up on: -1 left, 0 centre, 1 right.
var side: int = 0
## The game's colors (HudWidget.set_palette): banner_bg, banner_text. Only the game banner
## follows it: the trainer notice keeps its warning colors.
var palette: HudPalette = HudPalette.new()

var _game_left: float = 0.0
var _game_text: String = ""
var _trainer_text: String = ""

var _trainer_panel: PanelContainer = null
var _trainer_label: Label = null
var _game_panel: PanelContainer = null
var _game_label: Label = null


func _init() -> void:
	name = "Banners"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_theme_constant_override("separation", 10)
	_trainer_panel = _panel("Trainer")
	_trainer_label = _trainer_panel.get_child(0) as Label
	_trainer_panel.add_theme_stylebox_override(
		"panel", WlTheme.panel_style(Color(0.08, 0.1, 0.13, 0.94), WlTheme.WARN, 3)
	)
	_game_panel = _panel("Game")
	_game_label = _game_panel.get_child(0) as Label
	_refresh()


## Use `p` for the game banner (null = the kit look).
func set_palette(p: HudPalette) -> void:
	palette = p if p != null else HudPalette.new()
	palette.style_item(_game_panel)
	_refresh()


## Show `text` as the trainer notice until it is cleared ("" clears it). Additive (W4).
func set_trainer_notice(text: String) -> void:
	if text == _trainer_text:
		return
	_trainer_text = text
	_refresh()


## The trainer notice shown ("" if none).
func trainer_text() -> String:
	return _trainer_text


func show_game_banner(text: String, seconds: float = 3.0) -> void:
	_game_text = text
	_game_left = maxf(seconds, 0.1)
	_refresh()


func tick(dt: float) -> void:
	if _game_left > 0.0:
		_game_left -= dt
		if _game_left <= 0.0:
			_game_left = 0.0
			_game_text = ""
			_refresh()


## Line the banners up on `s` (-1 left, 0 centre, 1 right). Additive (W2).
func set_side(s: int) -> void:
	side = clampi(s, -1, 1)
	for p: PanelContainer in [_trainer_panel, _game_panel]:
		p.size_flags_horizontal = HudToasts.side_flags(side)
		(p.get_child(0) as Label).horizontal_alignment = HudToasts.side_alignment(side)


func set_max_width(w: float) -> void:
	max_width = maxf(w, 1.0)
	_refresh()


func game_text() -> String:
	return _game_text


func game_label() -> Label:
	return _game_label


func trainer_label() -> Label:
	return _trainer_label


## Text size for the rect the banners sit in (HudLayer, Rect2i areas).
func fit_to(avail: Vector2) -> void:
	var px := WlTheme.BANNER_PX
	if avail.y > 0.0:
		px = clampi(roundi(avail.y / 4.0), MIN_FONT_PX, WlTheme.BANNER_PX)
	font_px = px
	max_width = avail.x if avail.x > 0.0 else INF
	_refresh()


func _panel(panel_name: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = panel_name
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var l := Label.new()
	l.name = "Text"
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.label_settings = WlTheme.label_settings(font_px, WlTheme.TEXT, true)
	p.add_child(l)
	add_child(p)
	return p


func _refresh() -> void:
	_trainer_panel.visible = not _trainer_text.is_empty()
	_trainer_label.text = _trainer_text
	_trainer_label.label_settings.font_size = _small_px()
	_game_panel.visible = not _game_text.is_empty()
	_game_label.text = _game_text
	_game_label.label_settings.font_size = font_px
	if not palette.style.is_empty():
		palette.style_label(_game_label.label_settings, font_px, true)
	var game_text_color := palette.pick(HudPalette.BANNER_TEXT, WlTheme.TEXT)
	_game_label.label_settings.font_color = game_text_color
	var game_sb := WlTheme.panel_style(
		palette.pick(HudPalette.BANNER_BG, Color(0.08, 0.1, 0.13, 0.94)), game_text_color, 3
	)
	palette.style_panel(game_sb)
	if palette.grid_px() > 0:
		game_sb.set_content_margin_all(3.0 * palette.grid_px())
	_game_panel.add_theme_stylebox_override("panel", game_sb)
	HudPalette.snap_tree(self, palette.grid_px())
	HudWidget.wrap_label(_trainer_label, max_width - PANEL_PAD)
	HudWidget.wrap_label(_game_label, max_width - PANEL_PAD)


## The smaller banner's text size (the trainer notice).
func _small_px() -> int:
	return maxi(MIN_SMALL_PX, roundi(font_px * 0.6))
