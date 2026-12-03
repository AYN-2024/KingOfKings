extends Node3D
## The match screen: draws the rules world (game/rules/world.gd) and sends orders in.
## Portrait, one finger (R7). Top view first (R19); the tilt is a small toggle.

const World = preload("res://game/rules/world.gd")
const Bot = preload("res://game/rules/bot.gd")
const Models = preload("res://game/view/models.gd")
const Art = preload("res://game/view/art.gd")
const CardView = preload("res://game/view/card_view.gd")

const GROUND := Color("a7c47e")
const TILT_DEG := -40.0
const HUD_PX := 150.0  # cards + numbers line, in pt at 390 wide
const TAP_MIN_PX := 16.0
const DRAG_PX := 12.0

var world: World
var bot: Bot
var bot0: Bot  # only with "-- --autoplay": the player side plays itself (for recordings)
var cam: Camera3D
var tilted := false
var speed := 1.0
var acc := 0.0
var nodes: Dictionary = {}  # troop id -> Node3D
var bars: Dictionary = {}  # troop id -> Node3D (hp bar)
var selected: Array = []
var sel_rings: Dictionary = {}
var mine_rings: Array = []
var mine_fill: Array = []
var mine_models: Array = []  # the owner's gold_mine.glb per mine, or null
var fx: Array = []
var hud: CanvasLayer
var numbers: Label
var cards_box: HBoxContainer
var card_views: Array = []
var next_label: Label
var x_button: Button
var rect: ColorRect
var over_panel: Control
var over_label: Label
var again_btn: Button
var touch_start := Vector2.ZERO
var touching := false
var dragging := false
var test_mode := false  # tests drive the world themselves


func _ready() -> void:
	if world == null:
		world = World.new()
		world.add_bases()
		var set_kinds := world.sheet.troop_kinds()
		world.deal(0, set_kinds)
		var enemy_set := set_kinds.duplicate()
		enemy_set.reverse()
		world.deal(1, enemy_set)
		bot = Bot.new(world, 1)
		if OS.get_cmdline_user_args().has("--autoplay"):
			bot0 = Bot.new(world, 0, 23)
	_build_scene()
	_build_hud()


func _build_scene() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = GROUND.darkened(0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.9, 0.9, 1.0)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 2500.0
	sun.shadow_bias = 0.5
	add_child(sun)
	add_child(Art.ground(World.HALF_W * 2 + 60, World.HALF_H * 2 + 400))
	# a faint centre line so each half reads
	add_child(Models.box(Vector3(World.HALF_W * 2, 0.2, 1.5), GROUND.darkened(0.12), Vector3(0, 0.1, 0)))
	var rad := world.sheet.mine_num("radius_pt")
	for m in world.mines:
		var at := Vector3(m["pos"].x, 0, m["pos"].y)
		var mine_art := Art.load_model("gold_mine", 2, rad * 0.7)
		if mine_art:
			mine_art.position = at
			add_child(mine_art)
		else:
			add_child(Models.cyl(14, 6, Color("8a7a55"), at + Vector3(0, 3, 0)))
			add_child(Models.cyl(8, 4, Color("e8c547"), at + Vector3(0, 8, 0)))
		mine_models.append(mine_art)
		var r := Models.ring(rad, 2.0, Color("e8c547"))
		r.position = at + Vector3(0, 0.6, 0)
		add_child(r)
		mine_rings.append(r)
		var f := Models.ring(rad - 3.0, 3.0, Color(1, 1, 1))
		f.position = at + Vector3(0, 0.7, 0)
		f.visible = false
		add_child(f)
		mine_fill.append(f)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = 390.0
	cam.near = 1.0
	cam.far = 4000.0
	add_child(cam)
	_aim_camera()


func _aim_camera() -> void:
	var deg := TILT_DEG if tilted else -89.9
	cam.rotation_degrees = Vector3(deg, 0, 0)
	# keep the field above the cards: shift the look point down by half the HUD
	var shift := HUD_PX * 0.5 / maxf(sin(deg_to_rad(-deg)), 0.2)
	cam.position = Vector3(0, 0, shift) + cam.transform.basis.z * 1200.0


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -HUD_PX
	bottom.add_theme_constant_override("separation", 4)
	root.add_child(bottom)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.12, 0.1, 0.85)
	bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bg.offset_top = -HUD_PX
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)
	root.move_child(bg, 0)
	bg.gui_input.connect(_on_hud_input)
	# R17: all numbers in one line right above the cards
	numbers = Label.new()
	numbers.add_theme_font_size_override("font_size", 12)
	numbers.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	numbers.custom_minimum_size = Vector2(0, 20)
	bottom.add_child(numbers)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(row)
	cards_box = HBoxContainer.new()
	cards_box.add_theme_constant_override("separation", 5)
	row.add_child(cards_box)
	for i in int(world.sheet.num("hand_size")):
		var cv: CardView = CardView.new()
		cv.slot = i
		cv.custom_minimum_size = Vector2(76, 112)
		cv.tapped.connect(_on_card_tap)
		cv.minus.connect(_on_card_minus)
		cv.cancel.connect(_on_card_cancel)
		cards_box.add_child(cv)
		card_views.append(cv)
	next_label = Label.new()
	next_label.custom_minimum_size = Vector2(40, 112)
	next_label.add_theme_font_size_override("font_size", 10)
	next_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	next_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	row.add_child(next_label)
	x_button = Button.new()
	x_button.text = "×"
	x_button.add_theme_font_size_override("font_size", 20)
	x_button.position = Vector2(340, 10)
	x_button.size = Vector2(40, 40)
	x_button.visible = false
	x_button.pressed.connect(_clear_selection)
	root.add_child(x_button)
	var view_btn := Button.new()
	view_btn.text = "tilt"
	view_btn.add_theme_font_size_override("font_size", 11)
	view_btn.position = Vector2(8, 10)
	view_btn.size = Vector2(44, 28)
	view_btn.modulate = Color(1, 1, 1, 0.6)
	view_btn.pressed.connect(func():
		tilted = not tilted
		view_btn.text = "top" if tilted else "tilt"
		_aim_camera())
	root.add_child(view_btn)
	var look_btn := Button.new()
	look_btn.text = "soldier"
	look_btn.add_theme_font_size_override("font_size", 11)
	look_btn.position = Vector2(56, 10)
	look_btn.size = Vector2(58, 28)
	look_btn.modulate = Color(1, 1, 1, 0.6)
	look_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://game/view/soldier_test.tscn"))
	root.add_child(look_btn)
	var show_btn := Button.new()
	show_btn.text = "model"
	show_btn.add_theme_font_size_override("font_size", 11)
	show_btn.position = Vector2(118, 10)
	show_btn.size = Vector2(54, 28)
	show_btn.modulate = Color(1, 1, 1, 0.6)
	show_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://game/view/showcase.tscn"))
	root.add_child(show_btn)
	rect = ColorRect.new()
	rect.color = Color(1, 1, 1, 0.15)
	rect.visible = false
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rect)
	# end screen: centred text and a real button, live only after a short pause
	over_panel = ColorRect.new()
	(over_panel as ColorRect).color = Color(0, 0, 0, 0.45)
	over_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	over_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	over_panel.visible = false
	root.add_child(over_panel)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	over_panel.add_child(box)
	over_label = Label.new()
	over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_label.add_theme_font_size_override("font_size", 30)
	over_label.add_theme_color_override("font_outline_color", Color.BLACK)
	over_label.add_theme_constant_override("outline_size", 8)
	box.add_child(over_label)
	again_btn = Button.new()
	again_btn.text = "Play again"
	again_btn.add_theme_font_size_override("font_size", 18)
	again_btn.custom_minimum_size = Vector2(170, 52)
	again_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	again_btn.disabled = true
	again_btn.pressed.connect(func(): get_tree().reload_current_scene())
	box.add_child(again_btn)


# ---------- loop ----------

func _process(delta: float) -> void:
	if test_mode:
		return  # the test runner steps and draws
	acc += delta * speed
	var n := 0
	while acc >= World.STEP and n < 8:
		acc -= World.STEP
		n += 1
		if bot:
			bot.think()
		if bot0:
			bot0.think()
		world.step()
	sync(delta)


## Draws the world as it is now. Tests call this too.
func sync(delta: float) -> void:
	for e in world.drain_events():
		_on_event(e)
	var seen := {}
	for t in world.troops:
		if not t.alive:
			continue
		seen[t.id] = true
		var n: Node3D = nodes.get(t.id)
		if n == null:
			n = _make_node(t)
		var np := Vector3(t.pos.x, 0, t.pos.y)
		var moved := np.distance_to(n.position)
		n.position = np
		n.visible = t.air != "away"  # E5: reloading off screen
		n.rotation.y = lerp_angle(n.rotation.y, -t.facing, minf(1.0, delta * 12.0))
		if world.sheet.has_trait(t.kind, "foot"):
			_step_motion(n, moved, delta)
		_aim_turret(n, t, delta)
		var rot := n.find_child("Rotor", true, false)
		if rot:
			(rot as Node3D).rotate_y(delta * 30.0)
		_update_bar(t)
	for id in nodes.keys():
		if not seen.has(id):
			# R10: gone at once
			nodes[id].queue_free()
			nodes.erase(id)
			if bars.has(id):
				bars[id].queue_free()
				bars.erase(id)
			selected.erase(id)
	_update_selection_rings()
	_update_mines()
	_update_hud()
	_tick_fx(delta)


## The turret looks at what the unit last fired on while it is in sight, else turns
## back to the front. View only: the rules still decide who is shot.
func _aim_turret(n: Node3D, t, delta: float) -> void:
	if not n.has_meta("turret"):
		n.set_meta("turret", n.find_child("Turret", true, false) if n.find_child("Turret", true, false) else false)
	var tur = n.get_meta("turret")
	if not (tur is Node3D):
		return
	var want := 0.0
	var o = world.get_troop(t.last_shot_at) if t.last_shot_at >= 0 else null
	if o and o.alive and o.pos.distance_to(t.pos) <= world._range(t) * 1.3:
		var d: Vector2 = o.pos - t.pos
		want = -(atan2(d.x, -d.y) - t.facing)
	(tur as Node3D).rotation.y = lerp_angle((tur as Node3D).rotation.y, want, minf(1.0, delta * 6.0))


## Code motion for a model that came without a rig: a step bob, a sway and a forward
## lean while walking, a kick back when it fires. In model units (body height about 1).
## Replaced by the model's own walk once a rigged export arrives.
func _step_motion(n: Node3D, moved: float, delta: float) -> void:
	var walking := moved / maxf(delta, 0.0001) > 2.0
	var ap := _anim_player(n)
	if ap:
		# the rigged model's own animations (walk while moving, a shot plays out when still)
		var want := "walk" if walking else "idle"
		if ap.current_animation == "shoot" and ap.is_playing() and not walking:
			return
		if ap.current_animation != want and ap.has_animation(want):
			ap.play(want, 0.15)
		return
	var bob := n.get_node_or_null("Fit/Bob") as Node3D
	if bob == null:
		return
	var ph: float = n.get_meta("ph", 0.0)
	if walking:
		ph += moved * 0.55  # about one stride per 6 pt
	n.set_meta("ph", ph)
	var k := minf(1.0, delta * 10.0)
	var amp := 1.0 if walking else 0.0
	bob.position.y = lerpf(bob.position.y, absf(sin(ph)) * 0.05 * amp, k)
	bob.rotation.z = lerpf(bob.rotation.z, sin(ph) * 0.07 * amp, k)
	bob.rotation.x = lerpf(bob.rotation.x, -0.1 * amp, k)
	bob.position.z = lerpf(bob.position.z, 0.0, minf(1.0, delta * 14.0))


func _anim_player(n: Node3D) -> AnimationPlayer:
	if not n.has_meta("ap"):
		var found := n.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if found:
			for a in ["idle", "walk", "run", "crouch_walk"]:
				if found.has_animation(a):
					found.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		n.set_meta("ap", found if found else false)  # false: none (a null meta is erased)
	var ap = n.get_meta("ap")
	return ap if ap is AnimationPlayer else null


func _kick(id: int) -> void:
	var n: Node3D = nodes.get(id)
	if n:
		var ap := _anim_player(n)
		if ap:
			if ap.current_animation != "walk" and ap.has_animation("shoot"):
				ap.play("shoot", 0.05)
				ap.queue("idle")
			return
		var bob := n.get_node_or_null("Fit/Bob") as Node3D
		if bob:
			bob.position.z = 0.06


func _make_node(t) -> Node3D:
	var size := world.sheet.radius(t.kind) * 2.0
	var alt := float(world.sheet.stat(t.kind).get("altitude", 0.0))
	var n := Models.build(t.kind, t.side, size, alt)
	n.position = Vector3(t.pos.x, 0, t.pos.y)
	n.rotation.y = -t.facing
	add_child(n)
	nodes[t.id] = n
	return n


func _height(t) -> float:
	return float(world.sheet.stat(t.kind).get("altitude", 0.0))


func _update_bar(t) -> void:
	var mx := float(world.sheet.stat(t.kind)["hp"])
	if t.hp >= mx:
		if bars.has(t.id):
			bars[t.id].visible = false
		return
	var b: Node3D = bars.get(t.id)
	if b == null:
		b = Node3D.new()
		var back := Models.box(Vector3(1, 0.5, 2.2), Color(0, 0, 0, 0.6))
		back.name = "Back"
		b.add_child(back)
		var fill := Models.box(Vector3(1, 0.6, 2.2), Color("7be07b"))
		fill.name = "Fill"
		b.add_child(fill)
		add_child(b)
		bars[t.id] = b
	b.visible = true
	var w := maxf(world.sheet.radius(t.kind) * 2.0, 14.0)
	var r := clampf(t.hp / mx, 0.0, 1.0)
	b.position = Vector3(t.pos.x, _height(t) + 24.0, t.pos.y - world.sheet.radius(t.kind) - 6.0)
	var back_n: MeshInstance3D = b.get_node("Back")
	back_n.scale = Vector3(w, 1, 1)
	var fill_n: MeshInstance3D = b.get_node("Fill")
	fill_n.scale = Vector3(w * r, 1, 1)
	fill_n.position.x = -w * (1.0 - r) * 0.5


func _update_selection_rings() -> void:
	for id in sel_rings.keys():
		if not selected.has(id):
			sel_rings[id].queue_free()
			sel_rings.erase(id)
	for id in selected:
		var t = world.get_troop(id)
		if t == null or not t.alive:
			continue
		var r: Node3D = sel_rings.get(id)
		if r == null:
			r = Art.dashed_ring(world.sheet.radius(t.kind) + 4.0)
			add_child(r)
			sel_rings[id] = r
		r.position = Vector3(t.pos.x, 0.8, t.pos.y)
	x_button.visible = not selected.is_empty()


func _update_mines() -> void:
	for i in world.mines.size():
		var m: Dictionary = world.mines[i]
		var c := Color("e8c547")
		if m["owner"] >= 0:
			c = Models.SIDE[m["owner"]]
		mine_rings[i].material_override = Models.mat(c, true)
		if mine_models[i]:
			Art.set_team(mine_models[i], 2 if m["owner"] < 0 else m["owner"])
		var f: MeshInstance3D = mine_fill[i]
		f.visible = m["progress"] > 0.0
		if f.visible:
			f.material_override = Models.mat(Models.SIDE[m["toward"]], true)
			var s: float = 0.2 + 0.8 * m["progress"]
			f.scale = Vector3(s, 0.06, s)


func _update_hud() -> void:
	var sd = world.sides[0]
	var held := [0, 0]
	for m in world.mines:
		if m["owner"] >= 0:
			held[m["owner"]] += 1
	var secs := int(world.clock)
	numbers.text = "Gold %d  +%d/s   Army %d/%d   Enemy %d   Mines %d-%d   %d:%02d" % [
		int(sd.gold), int(sd.income), world.alive_troops(0).size(), world.cap,
		world.alive_troops(1).size(), held[0], held[1], secs / 60, secs % 60]
	for i in card_views.size():
		var cv: CardView = card_views[i]
		if i < sd.hand.size():
			var c = sd.hand[i]
			var st: Dictionary = world.sheet.stat(c.kind)
			var can: bool = c.window_open and sd.gold >= float(st["cost"])
			cv.show_card(st["card"], int(st["cost"]), c.ordered, c.built, c.progress, can, Models.SIDE[0])
		else:
			cv.show_empty()
	next_label.text = "next\n" + (world.sheet.stat(sd.queue[0])["card"] if not sd.queue.is_empty() else "-")
	if world.over and not over_panel.visible:
		over_panel.visible = true
		over_label.text = "You won" if world.winner == 0 else "You lost"
		get_tree().create_timer(1.2).timeout.connect(func(): again_btn.disabled = false)


# ---------- effects ----------

func _on_event(e: Dictionary) -> void:
	match e["type"]:
		"shot_fired":
			_kick(e["from"])
			var t = world.get_troop(e["from"])
			var a := Vector3(e["a"].x, (_height(t) if t else 0.0) + 7.0, e["a"].y)
			var o = world.get_troop(e["to"])
			var b := Vector3(e["b"].x, (_height(o) if o else 0.0) + 5.0, e["b"].y)
			_flash(a, 4.0 if e["projectile"] != "bullet" else 2.0, 0.07)
			if e["projectile"] == "bullet":
				_tracer(a, b)
				_flash(b, 2.2, 0.06)
			else:
				var s := Models.ball(1.8 if e["projectile"] == "shell" else 1.4, Color("fff1b0"), true)
				s.position = a
				add_child(s)
				fx.append({"n": s, "kind": "fly", "a": a, "b": b, "life": 0.0, "max": a.distance_to(b) / 320.0})
		"troop_died":
			var at := Vector3(e["at"].x, 6.0, e["at"].y)
			for r in [9.0, 15.0]:
				_flash(at, r, 0.3, Color("ff9d3b") if r < 10.0 else Color("ffd36b"))
		"fight_started":
			# R4: a light ring closes in from off-screen, then the lock-on marker stays.
			# Subtle: a thin ring with its own mesh so only the radius shrinks, never the line.
			var p := Vector3(e["at"].x, 1.0, e["at"].y)
			var r := MeshInstance3D.new()
			var tor := TorusMesh.new()
			tor.rings = 48
			tor.ring_segments = 3
			r.mesh = tor
			r.material_override = Models.mat(Color(1, 1, 1, 0.45), true)
			r.scale = Vector3(1, 0.06, 1)
			r.position = p
			add_child(r)
			fx.append({"n": r, "kind": "lockon", "life": 0.0, "max": 1.6, "mesh": tor})


func _flash(at: Vector3, r: float, life: float, col := Color("fff6c8")) -> void:
	var s := Models.ball(r, col, true)
	s.position = at
	add_child(s)
	fx.append({"n": s, "kind": "pop", "life": 0.0, "max": life})


func _tracer(a: Vector3, b: Vector3) -> void:
	var ln := a.distance_to(b)
	if ln < 0.5:
		return
	var mi := Models.box(Vector3(0.9, 0.9, ln * 0.6), Color("ffe58a"))
	mi.material_override = Models.mat(Color("ffe58a"), true)
	add_child(mi)
	mi.position = a.lerp(b, 0.55)
	mi.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.FORWARD)
	fx.append({"n": mi, "kind": "pop", "life": 0.0, "max": 0.06, "noscale": true})


func _tick_fx(delta: float) -> void:
	var keep: Array = []
	for e in fx:
		var n: Node3D = e["n"]
		e["life"] += delta
		var f: float = e["life"] / maxf(e["max"], 0.001)
		if f >= 1.0:
			if e["kind"] == "fly":
				_flash(e["b"], 4.5, 0.12)
			n.queue_free()
			continue
		match e["kind"]:
			"fly":
				n.position = (e["a"] as Vector3).lerp(e["b"], f)
			"pop":
				if not e.get("noscale", false):
					n.scale = Vector3.ONE * (0.6 + f * 0.8)
			"lockon":
				var close: float = 0.55 / e["max"]
				var rad: float = 12.0
				if f < close:
					rad = 240.0 * (1.0 - f / close) + 12.0
				var tor: TorusMesh = e["mesh"]
				tor.outer_radius = rad
				tor.inner_radius = rad - 1.2
		keep.append(e)
	fx = keep


# ---------- input (R7: one finger) ----------

func _unhandled_input(event: InputEvent) -> void:
	if world.over:
		return  # only the Play again button restarts
	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.y > get_viewport().get_visible_rect().size.y - HUD_PX:
				return  # the cards area is not the battlefield
			touching = true
			dragging = false
			touch_start = event.position
		elif touching:
			touching = false
			if dragging:
				_rect_select(touch_start, event.position)
				rect.visible = false
			else:
				tap_at(event.position)
	elif event is InputEventScreenDrag and touching:
		if not dragging and event.position.distance_to(touch_start) > DRAG_PX:
			dragging = true
		if dragging:
			var a := touch_start
			var b: Vector2 = event.position
			rect.position = Vector2(minf(a.x, b.x), minf(a.y, b.y))
			rect.size = (a - b).abs()
			rect.visible = true


func _screen_of(t) -> Vector2:
	return cam.unproject_position(Vector3(t.pos.x, _height(t) * 0.5, t.pos.y))


func _px_per_pt() -> float:
	return get_viewport().get_visible_rect().size.x / 390.0


func troop_at_screen(p: Vector2):
	var best = null
	var bd := INF
	for t in world.troops:
		if not world.present(t):
			continue
		var r := maxf(world.sheet.radius(t.kind) * _px_per_pt() + 4.0, TAP_MIN_PX)
		var d := _screen_of(t).distance_to(p)
		if d <= r and d < bd:
			bd = d
			best = t
	return best


func ground_at_screen(p: Vector2) -> Vector2:
	var o := cam.project_ray_origin(p)
	var n := cam.project_ray_normal(p)
	if absf(n.y) < 0.0001:
		return Vector2(o.x, o.z)
	var k := -o.y / n.y
	var hit := o + n * k
	return Vector2(hit.x, hit.z)


## R5/R6/R7: tap own unit = select it (trial); tap enemy = act now; tap ground = go there.
func tap_at(p: Vector2) -> void:
	var t = troop_at_screen(p)
	if t != null and t.side == 0 and t.is_troop:
		selected = [t.id]
		return
	if selected.is_empty():
		return
	if t != null and t.side == 1:
		world.order_attack(selected, t.id)
	else:
		world.order_move(selected, ground_at_screen(p))
	_clear_selection()  # one order per selection


func _rect_select(a: Vector2, b: Vector2) -> void:
	var r := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (a - b).abs())
	selected = []
	for t in world.alive_troops(0):
		if world.present(t) and r.has_point(_screen_of(t)):
			selected.append(t.id)


func _on_hud_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		_clear_selection()


func _clear_selection() -> void:
	selected = []


func _on_card_tap(slot: int) -> void:
	_clear_selection()  # R7: touching outside the battlefield deselects
	world.card_tap(0, slot)


func _on_card_minus(slot: int) -> void:
	_clear_selection()
	world.card_minus(0, slot)


func _on_card_cancel(slot: int) -> void:
	_clear_selection()
	world.card_cancel(0, slot)
