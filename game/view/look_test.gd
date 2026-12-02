extends Node3D
## Sprint 0 look test (Jira KING-37).
## Purpose: judge the LOOK on a real phone, not the rules.
## Tank, rifleman and helicopter on both sides, firing, at real size (1 unit = 1 pt).
## Numbers come from data/units.json. The fight logic here is throwaway: the real
## rules engine lives in game/rules/ and will replace it.
## Tap anywhere: switch between tilted view and top view.
## Run with "-- --demo" to switch views on its own (used for the recorded video).

const SIDE_COLOR := [Color("3d6fd6"), Color("d4503c")]  # 0 = player (bottom), 1 = enemy (top)
const SIDE_DARK := [Color("29498c"), Color("8c3326")]
const GROUND := Color("a7c47e")
const TILT_DEG := -40.0
const LINEUP := [
	["tank", -70.0], ["tank", 70.0],
	["rifleman", -30.0], ["rifleman", -10.0], ["rifleman", 10.0], ["rifleman", 30.0],
	["helicopter", 0.0],
]

var sheet: Dictionary = {}
var units: Array = []
var fx: Array = []
var cam: Camera3D
var tilted := true
var clock := 0.0
var demo := false
var demo_next_switch := 12.0
var mats: Dictionary = {}
var view_label: Label
var fps_label: Label


func _ready() -> void:
	demo = OS.get_cmdline_user_args().has("--demo")
	sheet = _load_sheet()
	_build_light()
	_build_ground()
	_build_camera()
	_build_hud()
	for side in [0, 1]:
		for entry in LINEUP:
			_spawn(entry[0], side, entry[1])


func _load_sheet() -> Dictionary:
	var f := FileAccess.open("res://data/units.json", FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	return data["kinds"]


# ---------- look ----------

func _mat(color: Color, glow := false) -> StandardMaterial3D:
	var key := color.to_html() + str(glow)
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if glow:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mats[key] = m
	return m


func _box(size: Vector3, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = _mat(color)
	mi.position = pos
	return mi


func _cyl(radius: float, height: float, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 10
	mi.mesh = c
	mi.material_override = _mat(color)
	mi.position = pos
	return mi


func _build_light() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = GROUND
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


func _build_ground() -> void:
	var g := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(900, 1800)
	g.mesh = p
	g.material_override = _mat(GROUND)
	add_child(g)
	# river across the middle, two bridges
	add_child(_box(Vector3(900, 0.4, 34), Color("6fa8c9"), Vector3(0, 0.2, 0)))
	for x in [-110.0, 110.0]:
		add_child(_box(Vector3(46, 1.6, 44), Color("b49a6e"), Vector3(x, 0.8, 0)))
	# the two gold mines, centre of the map
	for pos in [Vector3(-150, 0, 70), Vector3(150, 0, -70)]:
		var mine := _cyl(16, 6, Color("8a7a55"), pos + Vector3(0, 3, 0))
		add_child(mine)
		add_child(_cyl(9, 4, Color("e8c547"), pos + Vector3(0, 8, 0)))
		var ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 38
		tor.outer_radius = 40
		ring.mesh = tor
		ring.material_override = _mat(Color("e8c547"), true)
		ring.position = pos + Vector3(0, 0.6, 0)
		ring.scale = Vector3(1, 0.05, 1)
		add_child(ring)
	# a few rocks and trees for depth
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 26:
		var x := rng.randf_range(-190, 190)
		var z := rng.randf_range(-520, 520)
		if absf(z) < 40 or absf(x) < 60:
			continue
		if rng.randf() < 0.55:
			add_child(_cyl(2, 8, Color("7a5b3a"), Vector3(x, 4, z)))
			var crown := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 9
			cone.height = 18
			cone.radial_segments = 7
			crown.mesh = cone
			crown.material_override = _mat(Color("4f8a4a"))
			crown.position = Vector3(x, 16, z)
			add_child(crown)
		else:
			add_child(_box(Vector3(12, 6, 9), Color("9a9a8e"), Vector3(x, 3, z)))


func _build_camera() -> void:
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = 390.0  # whole map width = phone width in pt
	cam.near = 1.0
	cam.far = 4000.0
	add_child(cam)
	_aim_camera()


func _aim_camera() -> void:
	var deg := TILT_DEG if tilted else -89.9
	cam.rotation_degrees = Vector3(deg, 0, 0)
	cam.position = cam.transform.basis.z * 1200.0
	if view_label:
		view_label.text = "tilted view" if tilted else "top view"


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var title := Label.new()
	title.text = "King of Kings · look test v0.1 · tap to switch view"
	title.position = Vector2(10, 8)
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(1, 1, 1))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("outline_size", 4)
	layer.add_child(title)
	view_label = title.duplicate() as Label
	view_label.position = Vector2(10, 26)
	layer.add_child(view_label)
	fps_label = title.duplicate() as Label
	fps_label.position = Vector2(10, 44)
	layer.add_child(fps_label)
	_aim_camera()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		tilted = not tilted
		_aim_camera()


# ---------- units ----------

func _spawn(kind: String, side: int, x: float) -> void:
	var k: Dictionary = sheet[kind]
	var root := Node3D.new()
	var body := Node3D.new()
	root.add_child(body)
	var turret := Node3D.new()
	var rotor: Node3D = null
	var col: Color = SIDE_COLOR[side]
	var dark: Color = SIDE_DARK[side]
	var size: float = k["size_pt"]["value"]
	var y := 0.0
	var muzzle := Vector3.ZERO
	match kind:
		"tank":
			body.add_child(_box(Vector3(size * 0.66, 9, size), dark, Vector3(0, 4.5, 0)))
			body.add_child(_box(Vector3(size * 0.5, 2, size * 0.9), col, Vector3(0, 9.5, 0)))
			for tx in [-size * 0.36, size * 0.36]:
				body.add_child(_box(Vector3(5, 7, size * 1.02), Color("3a3a3a"), Vector3(tx, 3.5, 0)))
			turret.position = Vector3(0, 11, 0)
			turret.add_child(_box(Vector3(14, 6, 15), col, Vector3(0, 3, 2)))
			var barrel := _cyl(1.6, 20, Color("2d2d2d"), Vector3(0, 3.5, -12))
			barrel.rotation_degrees = Vector3(90, 0, 0)
			turret.add_child(barrel)
			body.add_child(turret)
			muzzle = Vector3(0, 14.5, -size * 0.7)
		"rifleman":
			body.add_child(_cyl(2.6, 8, col, Vector3(0, 4, 0)))
			body.add_child(_cyl(2.2, 3, Color("e9c9a3"), Vector3(0, 9.5, 0)))
			body.add_child(_box(Vector3(1.2, 1.2, 7), Color("2d2d2d"), Vector3(2.4, 6, -3)))
			muzzle = Vector3(2.4, 6, -7)
		"helicopter":
			y = k.get("altitude", 30)
			body.add_child(_box(Vector3(10, 9, size * 0.55), col, Vector3(0, 0, -2)))
			body.add_child(_box(Vector3(3, 3, size * 0.5), dark, Vector3(0, 1, size * 0.4)))
			body.add_child(_box(Vector3(9, 1, 3), dark, Vector3(0, 2, size * 0.62)))
			body.add_child(_box(Vector3(8, 4, 6), Color("bfe3f2"), Vector3(0, 1, -size * 0.3)))
			rotor = Node3D.new()
			rotor.position = Vector3(0, 6.5, -2)
			rotor.add_child(_box(Vector3(size * 1.15, 0.6, 2.6), Color("222222")))
			rotor.add_child(_box(Vector3(2.6, 0.6, size * 1.15), Color("222222")))
			body.add_child(rotor)
			# ground shadow blob so height reads in top view
			var blob := _cyl(9, 0.2, Color(0, 0, 0), Vector3(0, -y + 0.3, 0))
			var bm := StandardMaterial3D.new()
			bm.albedo_color = Color(0, 0, 0, 0.25)
			bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			blob.material_override = bm
			root.add_child(blob)
			muzzle = Vector3(0, -3, -size * 0.45)
	var z := 470.0 if side == 0 else -470.0
	z += (0.0 if kind != "rifleman" else (30.0 if side == 0 else -30.0))
	root.position = Vector3(x, y, z)
	root.rotation_degrees.y = 0.0 if side == 0 else 180.0
	add_child(root)
	units.append({
		"kind": kind, "side": side, "node": root, "turret": turret, "rotor": rotor,
		"muzzle": muzzle, "hp": float(k["hp"]), "cool": randf() * float(k["reload_s"]),
		"home_x": x, "alive": true, "respawn": 0.0,
	})


func _armor_of(u: Dictionary) -> String:
	return sheet[u["kind"]]["armor"]


func _mult(attacker: Dictionary, target: Dictionary) -> float:
	return float(sheet[attacker["kind"]]["vs"].get(_armor_of(target), 0.0))


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


func _nearest_target(u: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for o in units:
		if not o["alive"] or o["side"] == u["side"]:
			continue
		if _mult(u, o) <= 0.0:
			continue
		var d := _flat(o["node"].position).distance_to(_flat(u["node"].position))
		if d < best_d:
			best_d = d
			best = o
	return best


func _process(delta: float) -> void:
	clock += delta
	if demo and clock >= demo_next_switch:
		demo_next_switch += 12.0
		tilted = not tilted
		_aim_camera()
	fps_label.text = "%d fps · %d units" % [Engine.get_frames_per_second(), units.filter(func(u): return u["alive"]).size()]
	for u in units:
		if not u["alive"]:
			u["respawn"] -= delta
			if u["respawn"] <= 0.0:
				_revive(u)
			continue
		_think(u, delta)
	_tick_fx(delta)


func _think(u: Dictionary, delta: float) -> void:
	var k: Dictionary = sheet[u["kind"]]
	var node: Node3D = u["node"]
	if u["rotor"]:
		u["rotor"].rotate_y(delta * 28.0)
	var t := _nearest_target(u)
	u["cool"] -= delta
	if t.is_empty():
		return
	var to := _flat(t["node"].position) - _flat(node.position)
	var dist := to.length()
	var face := atan2(-to.x, -to.z)
	if dist > float(k["range"]) * 0.92:
		# drive toward the target, keeping clear of friends (no overlap)
		var step := to.normalized() * float(k["speed"]) * delta
		var next := node.position + step
		if not _blocked(u, next):
			node.position = next
		node.rotation.y = lerp_angle(node.rotation.y, face, delta * 4.0)
		if u["kind"] == "tank":
			u["turret"].rotation.y = lerp_angle(u["turret"].rotation.y, face - node.rotation.y, delta * 5.0)
	else:
		if u["kind"] == "tank":
			u["turret"].rotation.y = lerp_angle(u["turret"].rotation.y, face - node.rotation.y, delta * 6.0)
		else:
			node.rotation.y = lerp_angle(node.rotation.y, face, delta * 6.0)
		if u["cool"] <= 0.0 and dist <= float(k["range"]):
			u["cool"] = float(k["reload_s"])
			_fire(u, t)


func _blocked(u: Dictionary, next: Vector3) -> bool:
	var me: float = sheet[u["kind"]]["size_pt"]["value"]
	var flies := (sheet[u["kind"]]["traits"] as Array).has("flies")
	for o in units:
		if o == u or not o["alive"]:
			continue
		if (sheet[o["kind"]]["traits"] as Array).has("flies") != flies:
			continue
		var other: float = sheet[o["kind"]]["size_pt"]["value"]
		var gap := (me + other) * 0.45
		var now_d := _flat(u["node"].position).distance_to(_flat(o["node"].position))
		var next_d := _flat(next).distance_to(_flat(o["node"].position))
		if next_d < gap and next_d < now_d:
			return true
	return false


func _fire(u: Dictionary, t: Dictionary) -> void:
	var k: Dictionary = sheet[u["kind"]]
	var from: Vector3 = (u["node"] as Node3D).to_global(u["muzzle"]) if u["kind"] != "tank" else (u["turret"] as Node3D).to_global(Vector3(0, 3.5, -22))
	var tgt: Vector3 = t["node"].position + Vector3(0, 5, 0)
	var dmg := float(k["damage"]) * _mult(u, t)
	_flash(from, 4.5 if k["projectile"] == "shell" else 2.2)
	if k["projectile"] == "shell":
		var s := _cyl(1.8, 1.8, Color("fff1b0"), from)
		s.material_override = _mat(Color("fff1b0"), true)
		add_child(s)
		fx.append({"node": s, "type": "shell", "to": tgt, "target": t, "dmg": dmg, "speed": 320.0})
	else:
		var tr := _tracer(from, tgt + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)))
		fx.append({"node": tr, "type": "fade", "life": 0.06, "max": 0.06})
		_hit(t, dmg, tgt, false)


func _tracer(a: Vector3, b: Vector3) -> MeshInstance3D:
	var ln := a.distance_to(b)
	var mi := _box(Vector3(0.9, 0.9, ln * 0.6), Color("ffe58a"))
	mi.material_override = _mat(Color("ffe58a"), true)
	add_child(mi)
	mi.position = a.lerp(b, 0.55)
	if ln > 0.01:
		mi.look_at(b, Vector3.UP)
	return mi


func _flash(at: Vector3, r: float) -> void:
	var s := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2
	m.radial_segments = 8
	m.rings = 4
	s.mesh = m
	s.material_override = _mat(Color("fff6c8"), true)
	s.position = at
	add_child(s)
	fx.append({"node": s, "type": "pop", "life": 0.08, "max": 0.08})


func _hit(t: Dictionary, dmg: float, at: Vector3, big: bool) -> void:
	if not t["alive"]:
		return
	_flash(at, 3.0 if not big else 7.0)
	if big:
		_dust(at)
	t["hp"] -= dmg
	if t["hp"] <= 0.0:
		_die(t)


func _dust(at: Vector3) -> void:
	for i in 5:
		var d := MeshInstance3D.new()
		var m := SphereMesh.new()
		m.radius = 3.5
		m.height = 7
		m.radial_segments = 6
		m.rings = 3
		d.mesh = m
		d.material_override = _mat(Color("c9b28a"))
		d.position = at + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
		add_child(d)
		fx.append({"node": d, "type": "pop", "life": 0.45, "max": 0.45})


func _die(t: Dictionary) -> void:
	# owner's rule: a dead unit disappears at once. Only a brief blast is left.
	t["alive"] = false
	t["respawn"] = 3.0
	var at: Vector3 = t["node"].position
	t["node"].visible = false
	for r in [10.0, 16.0]:
		var s := MeshInstance3D.new()
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2
		m.radial_segments = 10
		m.rings = 5
		s.mesh = m
		s.material_override = _mat(Color("ff9d3b") if r < 12 else Color("ffd36b"), true)
		s.position = at + Vector3(0, 6, 0)
		add_child(s)
		fx.append({"node": s, "type": "pop", "life": 0.28, "max": 0.28})
	_dust(at)


func _revive(u: Dictionary) -> void:
	var k: Dictionary = sheet[u["kind"]]
	u["alive"] = true
	u["hp"] = float(k["hp"])
	var node: Node3D = u["node"]
	var z := 470.0 if u["side"] == 0 else -470.0
	node.position = Vector3(u["home_x"], node.position.y, z)
	node.rotation_degrees.y = 0.0 if u["side"] == 0 else 180.0
	node.visible = true


func _tick_fx(delta: float) -> void:
	var keep: Array = []
	for e in fx:
		var n: Node3D = e["node"]
		match e["type"]:
			"shell":
				var to: Vector3 = e["to"] - n.position
				var step: float = e["speed"] * delta
				if to.length() <= step:
					_hit(e["target"], e["dmg"], e["to"], true)
					n.queue_free()
					continue
				n.position += to.normalized() * step
				keep.append(e)
			"fade", "pop":
				e["life"] -= delta
				if e["life"] <= 0.0:
					n.queue_free()
					continue
				if e["type"] == "pop":
					var f: float = 1.0 - e["life"] / e["max"]
					n.scale = Vector3.ONE * (0.6 + f * 0.8)
				keep.append(e)
	fx = keep
