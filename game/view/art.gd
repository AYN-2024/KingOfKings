extends RefCounted
## The owner's art drops in here (direction: their "King of Kings unit design" sheet,
## 2 Dec 2026: chunky textured low-poly, blue with yellow accents, dirt-and-grass ground,
## dashed glowing selection rings, enemy in red).
##
## A unit kind uses assets/units/<kind>.glb when present (tank: tank_hull.glb +
## tank_turret.glb also works). The model is fitted to the unit sheet size, so any
## export scale is fine. Kinds without a file keep the code-made placeholder.
## One model serves both sides: the team shader turns the blue parts red for the enemy
## and leaves yellow and the rest alone.

const TEAM_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool has_tex = true;
uniform int team = 0; // 0 player (blue as painted), 1 enemy (blue -> red), 2 nobody (blue -> grey)
uniform float roughness_v = 0.85;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
void fragment() {
	vec3 col = albedo_color.rgb;
	if (has_tex) { col *= texture(albedo_tex, UV).rgb; }
	if (team != 0) {
		vec3 hsv = rgb2hsv(col);
		// blue family (hue about 0.55 to 0.75), saturated enough to be team paint
		float blue = smoothstep(0.50, 0.56, hsv.x) * (1.0 - smoothstep(0.74, 0.80, hsv.x)) * smoothstep(0.18, 0.32, hsv.y);
		vec3 swap = team == 1 ? hsv2rgb(vec3(0.0, hsv.y, hsv.z)) : vec3(hsv.z * 0.8);
		col = mix(col, swap, blue);
	}
	ALBEDO = col;
	ROUGHNESS = roughness_v;
}
"""

const FRONT_IS_PLUS_Z := true
const HOLD_LENGTH := 0.62  # weapon length / body height, for a model without rig
## Untextured exports get flat paint by part (team blue swaps to red for the enemy).
const PAINT := {"team": Color("3d6fd6"), "metal": Color("34373a")}

static var _shader: Shader
static var _cache: Dictionary = {}
static var _ground: Texture2D


static func model_path(kind: String) -> String:
	return "res://assets/units/%s.glb" % kind


## Two-piece kinds (names agreed with the art brief, 2 Dec 2026): the second piece turns.
const PIECES := {
	"tank": ["tank_hull", "tank_turret"],
	"long_range_tank": ["long_range_tank_hull", "long_range_tank_turret"],
	"humvee": ["humvee_body", "humvee_gun"],
}
## Soldiers come empty-handed in A-pose; the weapon is its own file, put in the right hand.
const WEAPONS := {
	"rifleman": "rifleman_rifle",
	"missile_soldier": "missile_soldier_launcher",
}


static func _has(name: String) -> bool:
	return ResourceLoader.exists(model_path(name))


static func has_model(kind: String) -> bool:
	return _has(kind) or (PIECES.has(kind) and _has(PIECES[kind][0]))


## Loads the owner's model for a kind (or "gold_mine", "base"), fitted so its footprint
## is `size` pt, on the ground, facing -Z. team: 0 player, 1 enemy, 2 nobody.
## Returns null when there is no file.
static func load_model(kind: String, team: int, size: float) -> Node3D:
	var root := Node3D.new()
	# root > Fit (scaled to the unit sheet) > Bob (free for code motion) > parts
	var fit := Node3D.new()
	fit.name = "Fit"
	root.add_child(fit)
	var bob := Node3D.new()
	bob.name = "Bob"
	fit.add_child(bob)
	if PIECES.has(kind) and _has(PIECES[kind][0]):
		var hull := _inst(PIECES[kind][0])
		bob.add_child(hull)
		if _has(PIECES[kind][1]):
			var tur := Node3D.new()
			tur.name = "Turret"
			# the model maker's socket on the hull (same front, identity fit): the turret
			# turns about its own Y there. Without a socket it sits at the hull origin.
			var socket := hull.find_child("TurretSocket", true, false) as Node3D
			if socket:
				socket.add_child(tur)
				tur.add_child(_scene(PIECES[kind][1]))
			else:
				tur.add_child(_inst(PIECES[kind][1]))
				bob.add_child(tur)
	elif _has(kind):
		var body := _inst(kind)
		body.set_meta("paint", "team")
		bob.add_child(body)
		if WEAPONS.has(kind) and _has(WEAPONS[kind]) and body.find_child("Weapon", true, false) == null:
			var weapon := _inst(WEAPONS[kind])
			weapon.set_meta("paint", "metal")
			_arm(body, weapon)
	else:
		return null
	_fit(root, size)
	_team(root, team, kind)
	return root


## Puts a weapon in the right hand bone (any bone whose name says hand and right).
## A model with no skeleton (a Tripo export without rig) holds it at the chest instead,
## pointing forward and sized to the body: a stand-in until the rigged export comes.
static func _arm(body: Node3D, weapon: Node3D) -> void:
	weapon.name = "Weapon"
	var skel: Skeleton3D = null
	for n in body.find_children("*", "Skeleton3D", true, false):
		skel = n
		break
	if skel:
		for i in skel.get_bone_count():
			var bn := skel.get_bone_name(i).to_lower()
			if bn.contains("hand") and (bn.contains("right") or bn.ends_with("r") or bn.contains("_r") or bn.contains(".r")):
				var att := BoneAttachment3D.new()
				att.bone_name = skel.get_bone_name(i)
				skel.add_child(att)
				att.add_child(weapon)
				return
	# no rig: place it in the Bob frame (facing -Z, right is +X)
	var bob := body.get_parent() as Node3D
	var bb: AABB = body.transform * _box(body, body)
	var wb: AABB = weapon.transform * _box(weapon, weapon)
	var h := bb.size.y
	var k := HOLD_LENGTH * h / maxf(maxf(wb.size.z, wb.size.x), 0.0001)
	weapon.scale *= k
	var c := wb.get_center() * k
	var at := Vector3(bb.get_center().x + h * 0.10, bb.position.y + h * 0.47, bb.get_center().z - h * 0.16)
	weapon.position = at - c
	bob.add_child(weapon)
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = at + Vector3(0, 0, -wb.size.z * k * 0.5)
	bob.add_child(muzzle)


static func _box(n: Node3D, top: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var t := Transform3D()
		var x: Node = m
		while x != top and x is Node3D:
			t = (x as Node3D).transform * t
			x = x.get_parent()
		var b: AABB = t * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


static func _scene(name: String) -> Node3D:
	if not _cache.has(name):
		_cache[name] = load(model_path(name))
	return (_cache[name] as PackedScene).instantiate()


## Tripo (and glTF in general) puts the front at +Z; the game faces -Z.
static func _inst(name: String) -> Node3D:
	var holder := Node3D.new()
	holder.name = name
	holder.add_child(_scene(name))
	if FRONT_IS_PLUS_Z:
		holder.rotation.y = PI
	return holder


static func _fit(root: Node3D, size: float) -> void:
	var box := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var t := Transform3D()
		var n: Node = m
		while n != root and n is Node3D:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		var b: AABB = t * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var foot := maxf(box.size.x, box.size.z)
	var k := size / maxf(foot, 0.0001)
	for c in root.get_children():
		var c3 := c as Node3D
		c3.scale *= k
		c3.position = (c3.position - Vector3(box.get_center().x, box.position.y, box.get_center().z)) * k


## Every surface gets the team shader with its own texture and colour.
static func set_team(root: Node3D, team: int) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for i in (m.mesh.get_surface_count() if m.mesh else 0):
			var sm := m.get_surface_override_material(i) as ShaderMaterial
			if sm:
				sm.set_shader_parameter("team", team)


## A surface whose material is named "paint" is painted per pixel by
## assets/units/<kind>_paint.gdshader (clean edges, made by our rig script).
static func _paint_shader(kind: String) -> Shader:
	var path := "res://assets/units/%s_paint.gdshader" % kind
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]


static func _team(root: Node3D, side: int, kind := "") -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = TEAM_SHADER
	var painter := _paint_shader(kind) if kind != "" else null
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.get_active_material(i)
			var sm := ShaderMaterial.new()
			if painter and src and src.resource_name == "paint":
				sm.shader = painter
				sm.set_shader_parameter("team", side)
				m.set_surface_override_material(i, sm)
				continue
			sm.shader = _shader
			sm.set_shader_parameter("team", side)
			var paint := _paint_of(m)
			var bare := src == null or (src is BaseMaterial3D and (src as BaseMaterial3D).albedo_texture == null and (src as BaseMaterial3D).albedo_color.v > 0.97 and (src as BaseMaterial3D).albedo_color.s < 0.03)
			if bare and paint != "":
				sm.set_shader_parameter("albedo_color", PAINT[paint])
				sm.set_shader_parameter("has_tex", false)
				sm.set_shader_parameter("roughness_v", 0.8)
			elif src is BaseMaterial3D:
				var bm := src as BaseMaterial3D
				sm.set_shader_parameter("albedo_color", bm.albedo_color)
				sm.set_shader_parameter("has_tex", bm.albedo_texture != null)
				if bm.albedo_texture:
					sm.set_shader_parameter("albedo_tex", bm.albedo_texture)
				sm.set_shader_parameter("roughness_v", bm.roughness)
			m.set_surface_override_material(i, sm)


static func _paint_of(n: Node) -> String:
	while n:
		if n.has_meta("paint"):
			return str(n.get_meta("paint"))
		n = n.get_parent()
	return ""


# ---------- selection ring: dashed and glowing, like the sheet ----------

static func dashed_ring(r: float, col := Color("4fb4ff")) -> Node3D:
	var root := Node3D.new()
	var dashes := 12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = col
	var arc := TAU * r / dashes * 0.62
	for i in dashes:
		var d := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(arc, 0.3, maxf(1.4, r * 0.12))
		d.mesh = b
		d.material_override = mat
		var a := TAU * i / dashes
		d.position = Vector3(cos(a) * r, 0.4, sin(a) * r)
		d.rotation.y = -a + PI / 2.0
		root.add_child(d)
	var glow := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.1
	disc.radial_segments = 32
	glow.mesh = disc
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(col, 0.12)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.material_override = gm
	glow.position.y = 0.2
	root.add_child(glow)
	return root


# ---------- ground: dirt and grass, painted by noise ----------

static func ground_texture() -> Texture2D:
	if _ground:
		return _ground
	# one painted sheet stretched over the whole field: no tiling seams
	var w := 256
	var h := 640
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var big := FastNoiseLite.new()
	big.seed = 3
	big.frequency = 0.012
	big.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = 9
	fine.frequency = 0.15
	var dirt := Color("8d6e4a")
	var dirt2 := Color("7f6343")
	var grass := Color("7f9c4c")
	var grass2 := Color("718f42")
	for y in h:
		for x in w:
			var g := big.get_noise_2d(x, y) * 0.5 + 0.5
			var f := fine.get_noise_2d(x, y) * 0.5 + 0.5
			var d := dirt.lerp(dirt2, f)
			var gr := grass.lerp(grass2, f)
			var t := smoothstep(0.42, 0.68, g)
			img.set_pixel(x, y, d.lerp(gr, t))
	img.generate_mipmaps()
	_ground = ImageTexture.create_from_image(img)
	return _ground


## A ground plane plus rocks and grass tufts, for a field of w x h pt.
static func ground(w: float, h: float, seed_value := 4) -> Node3D:
	var root := Node3D.new()
	var g := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(w, h)
	g.mesh = p
	var m := StandardMaterial3D.new()
	m.albedo_texture = ground_texture()
	m.roughness = 1.0
	g.material_override = m
	root.add_child(g)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color("8d8a80")
	rock.roughness = 0.95
	var tuft := StandardMaterial3D.new()
	tuft.albedo_color = Color("5f8f34")
	for i in int(w * h / 9000.0):
		var at := Vector3(rng.randf_range(-w / 2, w / 2), 0, rng.randf_range(-h / 2, h / 2))
		if rng.randf() < 0.35:
			var r := MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = rng.randf_range(2.5, 6.0)
			s.height = s.radius * 1.2
			s.radial_segments = 6
			s.rings = 3
			r.mesh = s
			r.material_override = rock
			r.position = at
			r.rotation.y = rng.randf() * TAU
			root.add_child(r)
		else:
			for k in 3:
				var b := MeshInstance3D.new()
				var c := CylinderMesh.new()
				c.top_radius = 0.0
				c.bottom_radius = 0.9
				c.height = rng.randf_range(3.0, 5.5)
				c.radial_segments = 4
				b.mesh = c
				b.material_override = tuft
				b.position = at + Vector3(rng.randf_range(-2, 2), c.height / 2.0, rng.randf_range(-2, 2))
				b.rotation = Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
				root.add_child(b)
	return root
