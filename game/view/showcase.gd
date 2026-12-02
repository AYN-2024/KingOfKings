extends Node3D
## Model showcase: one unit large on the phone screen, tilted camera, real light and shadow.
## A slow turn to see every side, then each animation played clearly with its name on screen.
## For judging the owner's models; it does not change the in-game unit size.

const Art = preload("res://game/view/art.gd")
## Kinds with the owner's model, in the order the "next" button shows them.
## Each: unit sheet size, camera distance and focus height (pt), title.
const KINDS := {
	"rifleman": [11.0, 46.0, 6.0, "Your rifleman · painted and rigged by us"],
	"tank": [33.0, 205.0, 10.0, "Your tank · painted by us from GPT's model"],
}
static var kind := "rifleman"

## [label, animation, seconds, turn (deg/s), shooting, turret: "front" | "sweep"]
const TANK_SEQUENCE := [
	["Turnaround", "", 8.0, 45.0, false, "front"],
	["Turret turns on its own", "", 5.0, 0.0, false, "sweep"],
	["Fire", "", 4.5, 0.0, true, "front"],
	["Driving, seen turning", "", 6.0, 30.0, false, "front"],
]
const SEQUENCE := [
	["Turnaround", "idle", 8.0, 45.0, false],
	["Idle", "idle", 3.5, 0.0, false],
	["Walk", "walk", 4.5, 0.0, false],
	["Run", "run", 4.0, 0.0, false],
	["Crouch walk", "crouch_walk", 4.0, 0.0, false],
	["Shoot", "idle", 4.0, 0.0, true],
	["Reload", "reload", 2.2, 0.0, false],
	["Walk, seen turning", "walk", 6.0, 30.0, false],
]

var cam: Camera3D
var unit: Node3D
var ap: AnimationPlayer
var muzzle: Node3D
var label: Label
var step := 0
var t := 0.0
var fire_cool := 0.0
var fx: Array = []
var facing := 200.0
var seq: Array = SEQUENCE
var turret: Node3D
var kick := 0.0  # degrees; starts showing his front three-quarter


func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("6f8f4e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.9, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.4
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 120.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 0.6
	add_child(sun)
	add_child(Art.ground(600, 900))
	unit = Node3D.new()
	add_child(unit)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--kind="):
			kind = a.substr(7)
	if not KINDS.has(kind):
		kind = "rifleman"
	seq = TANK_SEQUENCE if kind == "tank" else SEQUENCE
	var model := Art.load_model(kind, 0, KINDS[kind][0])
	if model == null:
		push_error("no model for " + kind)
		return
	unit.add_child(model)
	ap = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap:
		for a in ["idle", "walk", "run", "crouch_walk"]:
			if ap.has_animation(a):
				ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	muzzle = model.find_child("Muzzle", true, false) as Node3D
	turret = model.find_child("Turret", true, false) as Node3D
	if turret and muzzle == null:
		# barrel tip in the turret's own frame (model maker's turret: front +Z, about 1.13 long)
		muzzle = Marker3D.new()
		muzzle.position = Vector3(0, 0.5, 1.15)
		turret.add_child(muzzle)
	cam = Camera3D.new()
	cam.fov = 30.0
	cam.near = 0.5
	cam.far = 600.0
	add_child(cam)
	var layer := CanvasLayer.new()
	add_child(layer)
	label = Label.new()
	label.position = Vector2(0, 690)
	label.size = Vector2(390, 40)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	var title := Label.new()
	title.text = KINDS[kind][3]
	title.position = Vector2(0, 40)
	title.size = Vector2(390, 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("outline_size", 5)
	layer.add_child(title)
	var back := Button.new()
	back.text = "back"
	back.position = Vector2(326, 790)
	back.size = Vector2(54, 34)
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://game/view/match.tscn"))
	layer.add_child(back)
	var nxt := Button.new()
	nxt.text = "next model"
	nxt.position = Vector2(10, 790)
	nxt.size = Vector2(110, 34)
	nxt.pressed.connect(func():
		var ks: Array = KINDS.keys()
		kind = ks[(ks.find(kind) + 1) % ks.size()]
		get_tree().reload_current_scene())
	layer.add_child(nxt)
	_begin()


func _begin() -> void:
	t = 0.0
	var s: Array = seq[step]
	label.text = s[0]
	if ap and ap.has_animation(s[1]):
		ap.play(s[1], 0.25)


func _process(delta: float) -> void:
	if unit == null:
		return
	var s: Array = seq[step]
	t += delta
	facing += float(s[3]) * delta
	if float(s[3]) == 0.0:
		facing = lerpf(facing, 200.0 + 360.0 * floorf(facing / 360.0), minf(1.0, delta * 2.0))
	unit.rotation.y = deg_to_rad(facing)
	if turret:
		var want := 0.0
		if s.size() > 5 and s[5] == "sweep":
			want = sin(t * 1.4) * deg_to_rad(110.0)
		turret.rotation.y = lerp_angle(turret.rotation.y, want, minf(1.0, delta * 5.0))
	if s[4]:
		fire_cool -= delta
		if fire_cool <= 0.0 and t > 0.4:
			fire_cool = 1.1 if turret else 0.22
			_shot()
	if t >= float(s[2]):
		step = (step + 1) % seq.size()
		_begin()
	# camera: tilted down about 28 degrees, close enough that he fills the screen
	var focus := Vector3(0, KINDS[kind][2], 0)
	var dist: float = KINDS[kind][1]
	var tilt := deg_to_rad(28.0)
	cam.position = focus + Vector3(0, sin(tilt), cos(tilt)) * dist
	cam.look_at(focus)
	_tick_fx(delta)
	if turret:
		# recoil: the turret jolts back along its gun and settles
		kick = maxf(0.0, kick - delta * 4.0)
		turret.position.z = -0.12 * kick


func _shot() -> void:
	if ap and ap.has_animation("shoot"):
		ap.stop()
		ap.play("shoot", 0.03)
		ap.queue("idle")
	if muzzle == null:
		return
	var a := muzzle.global_position
	var fwd := -unit.global_transform.basis.z
	if turret:
		fwd = (muzzle.global_position - turret.global_position) * Vector3(1, 0, 1)
		fwd = fwd.normalized()
	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.2 if turret else 0.7
	sm.height = sm.radius * 2.0
	flash.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color("fff1b0")
	flash.material_override = m
	flash.position = a
	add_child(flash)
	fx.append({"n": flash, "life": 0.14 if turret else 0.06})
	if turret:
		kick = 1.0
	var tr := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.15, 0.15, 14)
	tr.mesh = bm
	tr.material_override = m
	tr.position = a + fwd * 9.0
	tr.look_at_from_position(tr.position, a + fwd * 20.0, Vector3.UP)
	add_child(tr)
	fx.append({"n": tr, "life": 0.05})


func _tick_fx(delta: float) -> void:
	var keep: Array = []
	for f in fx:
		f["life"] -= delta
		if f["life"] <= 0.0:
			(f["n"] as Node).queue_free()
		else:
			keep.append(f)
	fx = keep


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and event.position.y < 760:
		step = (step + 1) % seq.size()
		_begin()
