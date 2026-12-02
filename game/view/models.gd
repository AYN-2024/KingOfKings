extends RefCounted
## Low-poly flat-colour models built in code, one per kind, at real size (1 unit = 1 pt).
## Placeholders for the art pipeline (Blender script / Tripo3D): same sizes, same pivots.
## Each model faces -Z (up the screen). Returns a Node3D with optional children
## named "Turret" and "Rotor" that the view animates.

const Art = preload("res://game/view/art.gd")
const SIDE := [Color("3d6fd6"), Color("d4503c")]
const DARK := [Color("29498c"), Color("8c3326")]
const SKIN := Color("e9c9a3")
const METAL := Color("2d2d2d")
const TRACK := Color("3a3a3a")

static var _mats: Dictionary = {}


static func mat(color: Color, glow := false) -> StandardMaterial3D:
	var key := color.to_html() + str(glow)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


static func box(size: Vector3, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat(color)
	mi.position = pos
	return mi


static func cyl(r: float, h: float, color: Color, pos := Vector3.ZERO, top := -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r if top < 0.0 else top
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	mi.mesh = c
	mi.material_override = mat(color)
	mi.position = pos
	return mi


static func ball(r: float, color: Color, glow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 8
	s.rings = 4
	mi.mesh = s
	mi.material_override = mat(color, glow)
	return mi


static func ring(r: float, width: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = r - width
	t.outer_radius = r
	t.rings = 24
	t.ring_segments = 4
	mi.mesh = t
	mi.material_override = mat(color, true)
	mi.scale = Vector3(1, 0.06, 1)
	return mi


static func _barrel(ln: float, r: float, pos: Vector3) -> MeshInstance3D:
	var b := cyl(r, ln, METAL, pos)
	b.rotation_degrees = Vector3(90, 0, 0)
	return b


static func build(kind: String, side: int, size: float, altitude := 0.0) -> Node3D:
	var art := Art.load_model(kind, side, size)
	if art:
		return _wrap_art(kind, art, size, altitude)
	var root := Node3D.new()
	var col: Color = SIDE[side]
	var dark: Color = DARK[side]
	match kind:
		"tank", "long_range_tank":
			var long := kind == "long_range_tank"
			root.add_child(box(Vector3(size * 0.62, 8, size), dark, Vector3(0, 4, 0)))
			root.add_child(box(Vector3(size * 0.46, 2, size * 0.86), col, Vector3(0, 9, 0)))
			for x in [-size * 0.34, size * 0.34]:
				root.add_child(box(Vector3(5, 7, size * 1.02), TRACK, Vector3(x, 3.5, 0)))
			var tur := Node3D.new()
			tur.name = "Turret"
			tur.position = Vector3(0, 10, 0 if not long else 4)
			tur.add_child(box(Vector3(13, 6, 14), col, Vector3(0, 3, 2)))
			tur.add_child(_barrel(30.0 if long else 20.0, 1.8 if long else 1.6, Vector3(0, 3.5, -15 if long else -12)))
			root.add_child(tur)
		"humvee":
			root.add_child(box(Vector3(size * 0.6, 7, size), col, Vector3(0, 5, 0)))
			root.add_child(box(Vector3(size * 0.5, 5, size * 0.45), dark, Vector3(0, 11, 2)))
			for x in [-size * 0.3, size * 0.3]:
				for z in [-size * 0.32, size * 0.32]:
					var w := cyl(3.2, 3, TRACK, Vector3(x, 3, z))
					w.rotation_degrees = Vector3(0, 0, 90)
					root.add_child(w)
			var tur := Node3D.new()
			tur.name = "Turret"
			tur.position = Vector3(0, 14, 2)
			tur.add_child(_barrel(9, 0.9, Vector3(0, 1, -5)))
			root.add_child(tur)
		"rifleman", "missile_soldier", "sniper":
			root.add_child(cyl(2.7, 8, col, Vector3(0, 4, 0)))
			root.add_child(cyl(2.3, 3.4, SKIN, Vector3(0, 9.7, 0)))
			if kind == "rifleman":
				root.add_child(box(Vector3(1.2, 1.2, 7), METAL, Vector3(2.4, 6, -3)))
			elif kind == "missile_soldier":
				var tube := _barrel(10, 1.6, Vector3(2.6, 9, -1))
				tube.material_override = mat(Color("5e6b3a"))
				root.add_child(tube)
			else:
				root.add_child(box(Vector3(1, 1, 11), METAL, Vector3(2.4, 6, -5)))
				root.add_child(cyl(2.4, 0.8, dark, Vector3(0, 11.6, 0)))
		"helicopter", "drone":
			var air := Node3D.new()
			air.position = Vector3(0, altitude, 0)
			root.add_child(air)
			if kind == "helicopter":
				air.add_child(box(Vector3(10, 9, size * 0.55), col, Vector3(0, 0, -2)))
				air.add_child(box(Vector3(3, 3, size * 0.5), dark, Vector3(0, 1, size * 0.4)))
				air.add_child(box(Vector3(9, 1, 3), dark, Vector3(0, 2, size * 0.62)))
				air.add_child(box(Vector3(8, 4, 6), Color("bfe3f2"), Vector3(0, 1, -size * 0.3)))
				var rot := Node3D.new()
				rot.name = "Rotor"
				rot.position = Vector3(0, 6.5, -2)
				rot.add_child(box(Vector3(size * 1.15, 0.6, 2.6), Color("222222")))
				rot.add_child(box(Vector3(2.6, 0.6, size * 1.15), Color("222222")))
				air.add_child(rot)
			else:
				air.add_child(box(Vector3(6, 3, 6), col))
				for a in [45.0, -45.0]:
					var arm := box(Vector3(size, 1.2, 1.6), dark)
					arm.rotation_degrees = Vector3(0, a, 0)
					air.add_child(arm)
				var rot := Node3D.new()
				rot.name = "Rotor"
				air.add_child(rot)
				for p in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
					rot.add_child(cyl(3.6, 0.4, Color(0.1, 0.1, 0.1, 0.55), Vector3(p.x, 0, p.y) * size * 0.35 + Vector3(0, 1.4, 0)))
			# ground shadow so height reads from above
			var blob := cyl(size * 0.3, 0.2, Color(0, 0, 0, 0.22), Vector3(0, 0.3, 0))
			root.add_child(blob)
		"base":
			root.add_child(cyl(26, 10, dark, Vector3(0, 5, 0)))
			root.add_child(cyl(18, 10, col, Vector3(0, 15, 0)))
			root.add_child(box(Vector3(4, 22, 4), METAL, Vector3(0, 31, 0)))
			root.add_child(box(Vector3(12, 7, 0.6), col, Vector3(6, 38, 0)))
			var tur := Node3D.new()
			tur.name = "Turret"
			tur.position = Vector3(0, 21, 0)
			tur.add_child(_barrel(16, 1.4, Vector3(0, 1, -9)))
			root.add_child(tur)
	return root


## The owner's model, lifted to flying height for aircraft, with code-spun blades
## (their models come without blades so the spin reads well from above).
static func _wrap_art(kind: String, art: Node3D, size: float, altitude: float) -> Node3D:
	if altitude <= 0.0:
		return art
	var root := Node3D.new()
	art.position.y = altitude
	root.add_child(art)
	var rot := Node3D.new()
	rot.name = "Rotor"
	rot.position = Vector3(0, altitude + size * 0.45, 0)
	var blade := mat(Color(0.12, 0.12, 0.12, 0.6))
	var n := 2 if kind == "helicopter" else 4
	for i in n:
		var b := box(Vector3(size * (1.2 if kind == "helicopter" else 0.35), 0.4, 2.0), Color(0.12, 0.12, 0.12))
		b.material_override = blade
		b.rotation.y = PI * i / n
		if kind != "helicopter":
			b.position = Vector3(cos(TAU * i / n), 0, sin(TAU * i / n)) * size * 0.35
		rot.add_child(b)
	root.add_child(rot)
	root.add_child(cyl(size * 0.3, 0.2, Color(0, 0, 0, 0.22), Vector3(0, 0.3, 0)))
	return root
