extends Node3D
## Soldier look test (owner's choice, 2 Dec 2026: "Yes, with a real rigged model").
## One rigged soldier with blended animations (idle, walk, run, crouch walk, shoot, reload),
## muzzle flash, tracers, ejected casings, and a fence and a crate that break into pieces.
## Seen at real size (11 pt), at the 2.5x zoom limit, and close up. Tap to change the view.
## Uses the owner's Tripo3D rifleman (assets/units/rifleman.glb + rifleman_rifle.glb) when present,
## else the script-made stand-in assets/units/soldier_standin.glb.

const Models = preload("res://game/view/models.gd")
const Art = preload("res://game/view/art.gd")
const GROUND := Color("a7c47e")
const SOLDIER_PT := 11.0  # unit sheet, decided
const GRAVITY := 180.0  # pt/s^2 (about 18 pt per metre)
const VIEWS := [["real size, full view", 390.0], ["2.5x zoom (the limit)", 156.0], ["close up", 70.0]]

var cam: Camera3D
var view_i := 0
var view_t := 0.0
var auto := true
var soldier: Node3D
var tree: AnimationTree
var model_name := ""
var label: Label
var fx: Array = []
var debris: Array = []
var targets: Array = []  # {node, parts:[RigidBody3D], hits, need, pos, broken}
var script_t := 0.0
var step_i := 0
var route: Array = []
var fire_cool := 0.0
var shots_left := 0
var speed := 0.0
var target_speed := 0.0
var crouch := 0.0
var target_crouch := 0.0
var aim_at := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var bob: Node3D  # code motion target when the model has no rig
var muzzle: Node3D
var step_ph := 0.0


func _ready() -> void:
	rng.seed = 5
	_build_world()
	_build_soldier()
	_build_targets()
	_build_hud()
	auto = true
	_plan()


# ---------- world ----------

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = GROUND.darkened(0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.9, 0.9, 1.0)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 1500.0
	sun.shadow_bias = 0.2
	add_child(sun)
	add_child(Art.ground(900, 1800))
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	add_child(floor_body)
	# a tank for scale
	var tank := Models.build("tank", 0, 33.0)
	tank.position = Vector3(-60, 0, 40)
	add_child(tank)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.near = 1.0
	cam.far = 4000.0
	add_child(cam)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	label = Label.new()
	label.position = Vector2(10, 10)
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)
	layer.add_child(label)
	var back := Button.new()
	back.text = "back"
	back.position = Vector2(326, 10)
	back.size = Vector2(54, 30)
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://game/view/match.tscn"))
	layer.add_child(back)


# ---------- soldier ----------

func _build_soldier() -> void:
	soldier = Node3D.new()
	add_child(soldier)
	soldier.position = Vector3(0, 0, 120)
	if Art.has_model("rifleman"):
		# the owner's Tripo3D soldier, through the same path the match uses
		var art := Art.load_model("rifleman", 0, SOLDIER_PT)
		soldier.add_child(art)
		bob = art.get_node_or_null("Fit/Bob")
		muzzle = art.find_child("Muzzle", true, false)
		model_name = "your Tripo3D rifleman, painted and rigged by us"
		var player0: AnimationPlayer = art.find_child("AnimationPlayer", true, false)
		if player0 and player0.get_animation_list().size() > 0:
			_build_tree(player0, art)
			bob = null
		else:
			model_name += " (no rig yet: code motion)"
		return
	var path := "res://assets/units/soldier_standin.glb"
	model_name = "stand-in soldier (script-made)"
	var packed: PackedScene = load(path)
	var model: Node3D = packed.instantiate()
	soldier.add_child(model)
	# scale the model so its footprint is the unit sheet size
	var aabb := _aabb(model)
	var w := maxf(aabb.size.x, aabb.size.z)
	var sc := SOLDIER_PT / maxf(w, 0.001)
	model.scale = Vector3.ONE * sc
	model.position.y = -aabb.position.y * sc
	var player: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	if player:
		_build_tree(player, model)


## Code motion for a model without rig (same as the match): step bob, sway, lean,
## crouch squash, kick back on each shot.
func _code_motion(delta: float) -> void:
	if bob == null:
		return
	var walking := speed > 2.0
	if walking:
		step_ph += speed * delta * 0.55
	var amp := 1.0 if walking else 0.0
	var k := minf(1.0, delta * 10.0)
	bob.position.y = lerpf(bob.position.y, absf(sin(step_ph)) * 0.05 * amp * (1.6 if speed > 30.0 else 1.0), k)
	bob.rotation.z = lerpf(bob.rotation.z, sin(step_ph) * 0.07 * amp, k)
	bob.rotation.x = lerpf(bob.rotation.x, -(0.1 if speed <= 30.0 else 0.2) * amp - 0.12 * crouch, k)
	bob.scale.y = lerpf(bob.scale.y, 1.0 - 0.18 * crouch, k)
	bob.position.z = lerpf(bob.position.z, 0.0, minf(1.0, delta * 14.0))


func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var b: AABB = m.global_transform * m.get_aabb() if m.is_inside_tree() else m.transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _has(player: AnimationPlayer, anim: String) -> bool:
	return player.has_animation(anim)


func _build_tree(player: AnimationPlayer, model: Node3D) -> void:
	for a in ["idle", "walk", "run", "crouch_walk"]:
		if _has(player, a):
			player.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	var bt := AnimationNodeBlendTree.new()
	# standing: idle -> walk -> run by speed (the blend space)
	var stand := AnimationNodeBlendSpace1D.new()
	stand.min_space = 0.0
	stand.max_space = 2.0
	var pts := [["idle", 0.0], ["walk", 1.0], ["run", 2.0]]
	for p in pts:
		if _has(player, p[0]):
			var an := AnimationNodeAnimation.new()
			an.animation = p[0]
			stand.add_blend_point(an, p[1])
	bt.add_node("stand", stand)
	var low := AnimationNodeAnimation.new()
	low.animation = "crouch_walk" if _has(player, "crouch_walk") else ("walk" if _has(player, "walk") else "idle")
	bt.add_node("crouch", low)
	var posture := AnimationNodeBlend2.new()
	bt.add_node("posture", posture)
	bt.connect_node("posture", 0, "stand")
	bt.connect_node("posture", 1, "crouch")
	var last := "posture"
	for one in [["fire", "shoot"], ["reload", "reload"]]:
		if _has(player, one[1]):
			var shot := AnimationNodeAnimation.new()
			shot.animation = one[1]
			bt.add_node(one[0] + "_anim", shot)
			var os := AnimationNodeOneShot.new()
			os.fadein_time = 0.05
			os.fadeout_time = 0.1
			bt.add_node(one[0], os)
			bt.connect_node(one[0], 0, last)
			bt.connect_node(one[0], 1, one[0] + "_anim")
			last = one[0]
	bt.connect_node("output", 0, last)
	tree = AnimationTree.new()
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	tree.tree_root = bt
	tree.active = true


func _param(param: String, value) -> void:
	if tree and tree.get("parameters/" + param) != null:
		tree.set("parameters/" + param, value)


func _fire_oneshot(name: String) -> void:
	if tree:
		tree.set("parameters/%s/request" % name, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


# ---------- targets ----------

func _build_targets() -> void:
	targets.append(_breakable("fence", Vector3(0, 0, 10)))
	targets.append(_breakable("crate", Vector3(70, 0, 60)))


func _breakable(kind: String, at: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var parts: Array = []
	var wood := Color("9a6b3f")
	if kind == "fence":
		for i in 9:
			parts.append(_piece(root, Vector3(1.6, 9, 1.2), Vector3(-12 + i * 3, 4.5, 0), wood.darkened(0.1 * (i % 2))))
		for y in [3.0, 7.0]:
			parts.append(_piece(root, Vector3(28, 1.2, 1.0), Vector3(0, y, 0.9), wood.lightened(0.08)))
	else:
		for x in 2:
			for y in 2:
				for z in 2:
					parts.append(_piece(root, Vector3(5, 5, 5), Vector3(-2.5 + x * 5, 2.5 + y * 5, -2.5 + z * 5), Color("c49a5a").darkened(0.06 * (x + y + z))))
	return {"node": root, "parts": parts, "hits": 0, "need": 6 if kind == "fence" else 8, "pos": at, "broken": false, "kind": kind}


func _piece(root: Node3D, size: Vector3, pos: Vector3, col: Color) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.freeze = true
	rb.position = pos
	rb.gravity_scale = GRAVITY / 9.8
	var mi := Models.box(size, col)
	rb.add_child(mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	rb.add_child(cs)
	root.add_child(rb)
	return rb


func _hit_target(t: Dictionary, from: Vector3) -> void:
	if t["broken"]:
		return
	t["hits"] += 1
	var p: Vector3 = t["pos"] + Vector3(rng.randf_range(-8, 8), rng.randf_range(2, 8), 0)
	_splinters(p, 3)
	if t["hits"] < t["need"]:
		return
	t["broken"] = true
	var push: Vector3 = (t["pos"] - from).normalized()
	for rb in t["parts"]:
		var b: RigidBody3D = rb
		b.freeze = false
		var dir: Vector3 = (push + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.6, 1.4), rng.randf_range(-0.6, 0.6))).normalized()
		b.apply_central_impulse(dir * rng.randf_range(60, 140) * b.mass)
		b.apply_torque_impulse(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 400.0)
		debris.append({"n": b, "t": 0.0})
	_splinters(t["pos"] + Vector3(0, 5, 0), 14)
	_flash(t["pos"] + Vector3(0, 5, 0), 7.0, 0.2, Color("ffd36b"))


func _rebuild_targets() -> void:
	for t in targets:
		(t["node"] as Node3D).queue_free()
	targets = []
	_build_targets()


# ---------- the scripted run (the "demo") ----------

func _plan() -> void:
	route = [
		["idle", Vector3(0, 0, 120), 2.0],
		["walk", Vector3(-40, 0, 90), 0.0],
		["walk", Vector3(-20, 0, 60), 0.0],
		["shoot", 0, 7],  # target index, shots
		["reload", 0, 0],
		["shoot", 0, 6],
		["run", Vector3(40, 0, 130), 0.0],
		["crouch", Vector3(30, 0, 110), 0.0],
		["shoot", 1, 9],
		["reload", 1, 0],
		["idle", Vector3(30, 0, 110), 1.5],
		["walk", Vector3(0, 0, 120), 0.0],
		["reset", 0, 0],
	]
	step_i = 0
	script_t = 0.0


func _process(delta: float) -> void:
	_auto_view(delta)
	_run_script(delta)
	speed = move_toward(speed, target_speed, delta * 60.0)
	crouch = move_toward(crouch, target_crouch, delta * 3.0)
	var gait := 0.0
	if crouch < 0.5:
		gait = clampf(speed / 24.0, 0.0, 1.0) if speed <= 24.0 else 1.0 + clampf((speed - 24.0) / 16.0, 0.0, 1.0)
	_param("stand/blend_position", gait)
	_param("posture/blend_amount", crouch)
	_code_motion(delta)
	_tick_fx(delta)
	label.text = "Soldier look test · %s\nview: %s · speed %d pt/s · tap to change view" % [model_name, VIEWS[view_i][0], int(speed)]


func _run_script(delta: float) -> void:
	if step_i >= route.size():
		return
	var s: Array = route[step_i]
	script_t += delta
	match s[0]:
		"idle":
			target_speed = 0.0
			target_crouch = 0.0
			if script_t >= s[2]:
				_next_step()
		"walk", "run", "crouch":
			target_speed = 24.0 if s[0] == "walk" else (40.0 if s[0] == "run" else 12.0)
			target_crouch = 1.0 if s[0] == "crouch" else 0.0
			var to: Vector3 = s[1] - soldier.position
			to.y = 0
			if to.length() < 1.0:
				_next_step()
			else:
				soldier.rotation.y = lerp_angle(soldier.rotation.y, atan2(-to.x, -to.z), delta * 8.0)
				soldier.position += to.normalized() * minf(speed * delta, to.length())
		"shoot":
			target_speed = 0.0
			var t: Dictionary = targets[s[1]]
			var to: Vector3 = t["pos"] - soldier.position
			soldier.rotation.y = lerp_angle(soldier.rotation.y, atan2(-to.x, -to.z), delta * 10.0)
			if script_t < 0.3:
				return
			if step_i != -1 and not s.has("left"):
				s.append("left")
				shots_left = s[2]
			fire_cool -= delta
			if fire_cool <= 0.0 and shots_left > 0:
				fire_cool = 0.16
				shots_left -= 1
				_shoot(t)
			if shots_left <= 0 and fire_cool <= -0.3:
				_next_step()
		"reload":
			target_speed = 0.0
			if script_t < 0.05:
				_fire_oneshot("reload")
			if script_t >= 1.6:
				_next_step()
		"reset":
			_rebuild_targets()
			_plan()
			for r in route:
				if r.has("left"):
					r.erase("left")


func _next_step() -> void:
	step_i += 1
	script_t = 0.0


func _muzzle() -> Vector3:
	if muzzle:
		return muzzle.global_position
	if soldier.find_child("Weapon", true, false):
		var w := soldier.find_child("Weapon", true, false) as Node3D
		return w.global_transform * Vector3(0, 0.3, 0.5)
	# rifle muzzle in the stand-in's space (Blender (0.12, 0.72, 1.2) -> Godot (0.12, 1.2, -0.72))
	var model: Node3D = soldier.get_child(0)
	return model.global_transform * Vector3(0.12, 1.2, -0.72)


func _shoot(t: Dictionary) -> void:
	_fire_oneshot("fire")
	if bob:
		bob.position.z = 0.06
	var a := _muzzle()
	var b: Vector3 = t["pos"] + Vector3(rng.randf_range(-6, 6), rng.randf_range(2, 7), rng.randf_range(-1, 1))
	_flash(a, 2.2, 0.05, Color("fff6c8"))
	_tracer(a, b)
	_casing(a)
	_hit_target(t, soldier.position)


# ---------- effects ----------

func _flash(at: Vector3, r: float, life: float, col: Color) -> void:
	var s := Models.ball(r, col, true)
	s.position = at
	add_child(s)
	fx.append({"n": s, "kind": "pop", "life": 0.0, "max": life})


func _tracer(a: Vector3, b: Vector3) -> void:
	var ln := a.distance_to(b)
	if ln < 0.5:
		return
	var mi := Models.box(Vector3(0.5, 0.5, ln * 0.5), Color("ffe58a"))
	mi.material_override = Models.mat(Color("ffe58a"), true)
	add_child(mi)
	mi.position = a.lerp(b, 0.6)
	mi.look_at(b, Vector3.UP)
	fx.append({"n": mi, "kind": "fade", "life": 0.0, "max": 0.05})


func _casing(at: Vector3) -> void:
	var c := Models.box(Vector3(0.5, 0.5, 1.1), Color("d9a441"))
	c.position = at
	add_child(c)
	var right := soldier.global_transform.basis.x
	var v := right * rng.randf_range(25, 40) + Vector3(0, rng.randf_range(30, 45), 0) + soldier.global_transform.basis.z * rng.randf_range(0, 10)
	fx.append({"n": c, "kind": "casing", "life": 0.0, "max": 2.5, "v": v, "spin": rng.randf_range(10, 20)})


func _splinters(at: Vector3, n: int) -> void:
	for i in n:
		var c := Models.box(Vector3(0.6, 0.6, rng.randf_range(1.2, 3.0)), Color("b88452"))
		c.position = at
		add_child(c)
		var v := Vector3(rng.randf_range(-40, 40), rng.randf_range(20, 70), rng.randf_range(-40, 40))
		fx.append({"n": c, "kind": "casing", "life": 0.0, "max": 1.6, "v": v, "spin": rng.randf_range(8, 18)})


func _tick_fx(delta: float) -> void:
	var keep: Array = []
	for e in fx:
		var n: Node3D = e["n"]
		e["life"] += delta
		var f: float = e["life"] / e["max"]
		if f >= 1.0:
			n.queue_free()
			continue
		match e["kind"]:
			"pop":
				n.scale = Vector3.ONE * (0.6 + f * 0.8)
			"casing":
				var v: Vector3 = e["v"]
				if n.position.y > 0.3 or v.y > 0.0:
					v.y -= GRAVITY * delta
					n.position += v * delta
					n.rotate_x(e["spin"] * delta)
					if n.position.y <= 0.3 and v.y < 0.0:
						n.position.y = 0.3
						v = Vector3(v.x * 0.3, -v.y * 0.25, v.z * 0.3)
					e["v"] = v
				if f > 0.7:
					n.scale = Vector3.ONE * (1.0 - (f - 0.7) / 0.3)
		keep.append(e)
	fx = keep
	var still: Array = []
	for d in debris:
		d["t"] += delta
		var b: RigidBody3D = d["n"]
		if not is_instance_valid(b):
			continue
		if d["t"] > 3.0:
			var k: float = 1.0 - (d["t"] - 3.0) / 1.0
			if k <= 0.0:
				b.queue_free()
				continue
			(b.get_child(0) as Node3D).scale = Vector3.ONE * k
		still.append(d)
	debris = still


# ---------- camera ----------

func _auto_view(delta: float) -> void:
	if auto:
		view_t += delta
		if view_t > 9.0:
			view_t = 0.0
			view_i = (view_i + 1) % VIEWS.size()
	var width: float = VIEWS[view_i][1]
	cam.size = lerpf(cam.size if cam.size > 1.0 else width, width, minf(1.0, delta * 4.0))
	var tilt := -89.9 if view_i == 0 else (-60.0 if view_i == 1 else -38.0)
	cam.rotation_degrees.x = lerpf(cam.rotation_degrees.x if cam.rotation_degrees.x < 0.0 else tilt, tilt, minf(1.0, delta * 4.0))
	var focus := Vector3(0, 0, 70) if view_i == 0 else soldier.position
	cam.position = focus + cam.transform.basis.z * 800.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		auto = false
		view_i = (view_i + 1) % VIEWS.size()
