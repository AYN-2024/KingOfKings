extends Control
## One card (R12). The whole card is the button and the loader: full colour = available,
## faint and filling while its units build. A small minus at the top left:
## tap removes one unit, hold cancels the rest except the unit in production. No countdown.

signal tapped(slot: int)
signal minus(slot: int)
signal cancel(slot: int)

const HOLD_S := 0.5
const MINUS := Rect2(2, 2, 24, 24)

var slot := 0
var title := ""
var cost := 0
var ordered := 0
var built := 0
var progress := 0.0
var available := false
var color := Color.WHITE
var empty := true
var _minus_down := -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func show_card(t: String, c: int, o: int, b: int, p: float, avail: bool, col: Color) -> void:
	empty = false
	title = t
	cost = c
	ordered = o
	built = b
	progress = p
	available = avail
	color = col
	queue_redraw()


func show_empty() -> void:
	empty = true
	queue_redraw()


func _process(delta: float) -> void:
	if _minus_down >= 0.0:
		_minus_down += delta
		if _minus_down >= HOLD_S:
			_minus_down = -1.0
			cancel.emit(slot)


func _gui_input(event: InputEvent) -> void:
	if empty or not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var on_minus := ordered - built > 1 and MINUS.grow(4).has_point(event.position)
	if event.pressed:
		if on_minus:
			_minus_down = 0.0
		else:
			tapped.emit(slot)
	elif _minus_down >= 0.0:
		_minus_down = -1.0
		minus.emit(slot)
	accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if empty:
		draw_rect(r, Color(1, 1, 1, 0.08))
		return
	var busy := ordered > built
	var base := color if available and not busy else Color(color, 0.35)
	draw_rect(r, base)
	if busy:
		# the loader: fills from the bottom as the unit in production builds
		var h := size.y * clampf(progress, 0.0, 1.0)
		draw_rect(Rect2(0, size.y - h, size.x, h), Color(color, 0.85))
	draw_rect(r, Color(1, 1, 1, 0.5), false, 1.5)
	var font := get_theme_default_font()
	var fs := 14
	while fs > 8 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 8:
		fs -= 1
	draw_string(font, Vector2(4, size.y * 0.55), title, HORIZONTAL_ALIGNMENT_CENTER, size.x - 8, fs, Color.WHITE)
	draw_string(font, Vector2(6, size.y - 8), "%d" % cost, HORIZONTAL_ALIGNMENT_CENTER, size.x - 12, 12, Color("ffe58a"))
	if busy:
		draw_string(font, Vector2(6, 20), "×%d" % (ordered - built), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 12, 14, Color.WHITE)
	if ordered - built > 1:
		draw_rect(MINUS, Color(0, 0, 0, 0.55))
		draw_rect(Rect2(MINUS.position + Vector2(6, 11), Vector2(12, 2.5)), Color.WHITE)
