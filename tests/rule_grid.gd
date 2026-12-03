extends Node
## Rule grid (rulebook R1, R16): every rule row runs on every troop kind, on the field,
## where you can watch it. Never headless. A kind with no result for a row fails.
## Run with "-- --ci" to quit at the end with exit code 1 on any failure.

const World = preload("res://game/rules/world.gd")
const Sheet = preload("res://game/rules/sheet.gd")
const Match = preload("res://game/view/match.gd")

const STEPS_PER_FRAME := 3  # 3x speed; still watchable

var sheet := Sheet.new()
var queue: Array = []  # [row, kind, setup Callable, check Callable, limit_s]
var results: Array = []  # [row, kind, verdict]
var cur: Dictionary = {}
var view: Node3D
var world: World
var label: Label
var ci := false
var done_t := -1.0
var pending: Array = []  # events kept for the view to draw


func _ready() -> void:
	ci = OS.get_cmdline_user_args().has("--ci")
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	label = Label.new()
	label.position = Vector2(8, 44)
	label.size = Vector2(374, 80)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)
	layer.add_child(label)
	for kind in sheet.troop_kinds():
		_add("R6 goes exactly where tapped", kind, _setup_tap_ground, _check_tap_ground, 30.0)
		_add("R5 tap enemy attacks at once", kind, _setup_tap_enemy, _check_tap_enemy, 12.0)
		_add("R3 guard step and return", kind, _setup_guard, _check_guard, 18.0)
		_add("R22 counters (damage share)", kind, _setup_counters, _check_counters, 30.0)
		_add("R2 takes an empty mine", kind, _setup_mine_empty, _check_mine_mine, 20.0)
		_add("R2 survivors take the mine", kind, _setup_survivors, _check_mine_mine, 30.0)
		_add("R8 no overlap", kind, _setup_overlap, _check_overlap, 8.0)
		_add("R9 tracked vehicle crushes soldier", kind, _setup_crush, _check_crush, 10.0)
		_add("R10 dies and vanishes", kind, _setup_die, _check_die, 2.0)
		_add("R12 card gives one unit, then vanishes", kind, _setup_card, _check_card, 40.0)
		_add("E5 aircraft strike and return", kind, _setup_strike, _check_strike, 40.0)
	_add("R11 a way back: no mine pays more", "both sides", _setup_way_back, _check_way_back, 1.0)
	_add("R4 first contact signal", "any", _setup_contact, _check_contact, 6.0)
	_next()


func _add(row: String, kind: String, setup: Callable, check: Callable, limit: float) -> void:
	queue.append([row, kind, setup, check, limit])


func _next() -> void:
	pending = []
	if view:
		view.queue_free()
		view = null
	if queue.is_empty():
		_finish()
		return
	var q: Array = queue.pop_front()
	cur = {"row": q[0], "kind": q[1], "check": q[3], "limit": q[4], "t": 0.0, "ctx": {}}
	world = World.new(sheet)
	view = Match.new()
	view.world = world
	view.test_mode = true
	add_child(view)
	var why: String = q[2].call(q[1], cur["ctx"])
	if why != "":
		_record(why)  # n/a rows say why
		call_deferred("_next")


func _process(delta: float) -> void:
	if done_t >= 0.0:
		done_t += delta
		if ci and done_t > 4.0:
			get_tree().quit(1 if _failed() > 0 else 0)
		return
	if cur.is_empty() or view == null:
		return
	label.text = "%s\n%s   (%d left)" % [cur["row"], cur["kind"], queue.size()]
	for i in STEPS_PER_FRAME:
		world.step()
		cur["t"] += World.STEP
		var ev: Array = world.drain_events()
		pending.append_array(ev)
		cur["ctx"]["events"] = cur["ctx"].get("events", []) + ev
		var v: String = cur["check"].call(cur["kind"], cur["ctx"])
		if v != "":
			_draw_view(delta)
			_record(v)
			_next()
			return
		if cur["t"] > cur["limit"]:
			_draw_view(delta)
			_record("FAIL: did not happen within %d s" % int(cur["limit"]))
			_next()
			return
	_draw_view(delta)


func _draw_view(delta: float) -> void:
	world.events = pending + world.events
	pending = []
	view.sync(delta)


func _record(verdict: String) -> void:
	results.append([cur["row"], cur["kind"], verdict])
	print("RESULT | %s | %s | %s" % [cur["row"], cur["kind"], verdict])
	cur = {}


func _failed() -> int:
	return results.filter(func(r): return r[2].begins_with("FAIL")).size()


func _finish() -> void:
	done_t = 0.0
	var passed := results.filter(func(r): return r[2] == "PASS").size()
	var na := results.filter(func(r): return r[2].begins_with("n/a")).size()
	var skipped := results.filter(func(r): return r[2].begins_with("skipped")).size()
	var lines: Array = ["Rule grid: %d pass, %d fail, %d not this kind's rule, %d skipped by your exceptions" % [passed, _failed(), na, skipped]]
	for r in results:
		if r[2].begins_with("FAIL"):
			lines.append("FAIL %s · %s · %s" % [r[0], r[1], r[2].substr(6)])
	label.text = "\n".join(lines)
	label.size = Vector2(374, 760)
	label.add_theme_font_size_override("font_size", 11)
	var f := FileAccess.open("user://rule_grid_results.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(results))
	print("SUMMARY | pass %d | fail %d | n/a %d | skipped by exception %d" % [passed, _failed(), na, skipped])


# ---------- helpers ----------

func _st(kind: String) -> Dictionary:
	return sheet.stat(kind)


## The first kind (or the base) this kind can hurt, preferring the same layer.
func _victim_for(kind: String) -> String:
	var order := ["rifleman", "humvee", "tank", "helicopter", "drone", "missile_soldier", "long_range_tank", "sniper"]
	var air := sheet.flies(kind)
	for k in order:
		if sheet.mult(kind, _st(k)["armor"]) > 0.0 and sheet.flies(k) == air:
			return k
	for k in order:
		if sheet.mult(kind, _st(k)["armor"]) > 0.0:
			return k
	return ""


func _dummy(kind: String, side: int, pos: Vector2, hp := -1.0):
	var d = world.spawn(kind, side, pos)
	d.hold_fire = true
	if hp > 0.0:
		d.hp = hp
	return d


func _arrived(t) -> bool:
	return t.order == "guard"


# ---------- R6 ----------

func _setup_tap_ground(kind: String, ctx: Dictionary) -> String:
	var t = world.spawn(kind, 0, Vector2(0, 120))
	ctx["id"] = t.id
	ctx["moves"] = [Vector2(20, 0), Vector2(0, -36), Vector2(-28, 10), Vector2(10, 24)]
	ctx["i"] = 0
	ctx["goal"] = t.pos + ctx["moves"][0]
	world.order_move([t.id], ctx["goal"])
	return ""


func _check_tap_ground(_kind: String, ctx: Dictionary) -> String:
	var t = world.get_troop(ctx["id"])
	if not _arrived(t):
		return ""
	var err: float = t.pos.distance_to(ctx["goal"])
	if err > float(sheet.rules["arrival_pt"]["pass_mark"]):
		return "FAIL: landed %.1f pt off" % err
	ctx["i"] += 1
	if ctx["i"] >= ctx["moves"].size():
		return "PASS"
	ctx["goal"] = t.pos + ctx["moves"][ctx["i"]]
	world.order_move([t.id], ctx["goal"])
	return ""


# ---------- R5 ----------

func _setup_tap_enemy(kind: String, ctx: Dictionary) -> String:
	var v := _victim_for(kind)
	if v == "":
		return "FAIL: this kind can hurt nothing"
	var t = world.spawn(kind, 0, Vector2(0, 180))
	var d = _dummy(v, 1, Vector2(0, 180 - float(_st(kind)["range"]) - 70.0), 100000.0)
	ctx["id"] = t.id
	ctx["dummy"] = d.id
	world.order_attack([t.id], d.id)
	return ""


func _check_tap_enemy(_kind: String, ctx: Dictionary) -> String:
	for e in ctx.get("events", []):
		if e["type"] == "hit" and e["by"] == ctx["id"] and e["id"] == ctx["dummy"]:
			return "PASS"
	return ""


# ---------- R3 ----------

func _setup_guard(kind: String, ctx: Dictionary) -> String:
	if sheet.flies(kind):
		return "skipped by your exception E5"
	var v := _victim_for(kind)
	var t = world.spawn(kind, 0, Vector2(0, 150))
	var gap := float(_st(kind)["range"]) + 20.0 + sheet.radius(v)
	var d = _dummy(v, 1, Vector2(0, 150 - gap), 1.0)
	ctx["id"] = t.id
	ctx["dummy"] = d.id
	ctx["post"] = t.pos
	return ""


func _check_guard(_kind: String, ctx: Dictionary) -> String:
	var d = world.get_troop(ctx["dummy"])
	var t = world.get_troop(ctx["id"])
	if d.alive:
		return ""
	if t.pos.distance_to(ctx["post"]) <= 4.0:
		return "PASS"
	return ""


# ---------- R22 ----------

func _setup_counters(kind: String, ctx: Dictionary) -> String:
	var t = world.spawn(kind, 0, Vector2(0, 200))
	t.hold_fire = false
	ctx["id"] = t.id
	ctx["targets"] = []
	var xs := [-150.0, -75.0, 0.0, 75.0, 150.0]
	var reps := ["rifleman", "humvee", "tank", "helicopter", "base"]
	for i in reps.size():
		var tk: String = reps[i]
		var dist := float(_st(kind)["range"]) * 0.7 + float(_st(kind).get("min_range", 0.0))
		var p := Vector2(xs[i] * 0.4, 200 - dist)
		var d
		if tk == "base":
			d = world._make("base", 1, Vector2(xs[i] * 0.4, 200 - dist))
			d.is_troop = false
		else:
			d = _dummy(tk, 1, p, 100000.0)
		d.hold_fire = true
		d.alive = false  # wakes one at a time
		ctx["targets"].append(d.id)
	ctx["i"] = -1
	ctx["seen"] = []
	return ""


func _check_counters(kind: String, ctx: Dictionary) -> String:
	var i: int = ctx["i"]
	if i >= 0:
		var tid: int = ctx["targets"][i]
		var d = world.get_troop(tid)
		var armor: String = _st(d.kind)["armor"]
		var want := float(_st(kind)["damage"]) * sheet.mult(kind, armor)
		for e in ctx.get("events", []):
			if e["type"] == "hit" and e["by"] == ctx["id"] and e["id"] == tid:
				if absf(e["amount"] - want) > 0.01:
					return "FAIL: vs %s hit %.2f, table says %.2f" % [armor, e["amount"], want]
				ctx["seen"].append(armor)
				ctx["advance"] = true
				break
		ctx["wait"] = ctx.get("wait", 0.0) + World.STEP
		if want == 0.0 and ctx["wait"] > 3.0:
			ctx["seen"].append(armor + " (can't, as the table says)")
			ctx["advance"] = true
		elif want > 0.0 and ctx["wait"] > float(_st(kind)["reload_s"]) + 4.0:
			return "FAIL: never fired at %s" % armor
	if i < 0 or ctx.get("advance", false):
		if i >= 0:
			var old = world.get_troop(ctx["targets"][i])
			old.alive = false
			world.troops.erase(old)
		ctx["advance"] = false
		ctx["wait"] = 0.0
		ctx["events"] = []
		i += 1
		ctx["i"] = i
		if i >= ctx["targets"].size():
			return "PASS"
		var nd = world.get_troop(ctx["targets"][i])
		nd.alive = true
		if not world.troops.has(nd):
			world.troops.append(nd)
		var me = world.get_troop(ctx["id"])
		me.ammo = -1  # the table, not the ammo, is under test here
		world.order_attack([ctx["id"]], nd.id)
	return ""


# ---------- R2 ----------

func _setup_mine_empty(kind: String, ctx: Dictionary) -> String:
	if sheet.flies(kind):
		return "skipped by your exception E5"
	var m: Vector2 = world.mines[0]["pos"]
	var t = world.spawn(kind, 0, m + Vector2(0, 140))
	world.order_move([t.id], m)
	return ""


func _check_mine_mine(_kind: String, _ctx: Dictionary) -> String:
	return "PASS" if world.mines[0]["owner"] == 0 else ""


func _setup_survivors(kind: String, ctx: Dictionary) -> String:
	if sheet.flies(kind):
		return "skipped by your exception E5"
	var v := _victim_for(kind)
	var m: Vector2 = world.mines[0]["pos"]
	world.mines[0]["owner"] = 1
	_dummy(v, 1, m, 1.0)
	var rad := sheet.mine_num("radius_pt")
	var dist := maxf(rad + 12.0, float(_st(kind).get("min_range", 0.0)) + 10.0)
	dist = minf(dist, float(_st(kind)["range"]) - 2.0)
	world.spawn(kind, 0, m + Vector2(0, dist + sheet.radius(v)))
	return ""


# ---------- R8 ----------

func _setup_overlap(kind: String, ctx: Dictionary) -> String:
	var ids: Array = []
	for i in 3:
		ids.append(world.spawn(kind, 0, Vector2(-60 + i * 60, 200)).id)
	world.order_move(ids, Vector2(0, 60))
	ctx["ids"] = ids
	return ""


func _check_overlap(_kind: String, ctx: Dictionary) -> String:
	var ts: Array = world.alive_troops()
	for a in ts:
		for b in ts:
			if a.id < b.id and sheet.flies(a.kind) == sheet.flies(b.kind):
				var gap: float = sheet.radius(a.kind) + sheet.radius(b.kind) - 1.0
				if a.pos.distance_to(b.pos) < gap:
					return "FAIL: two units overlapped (%.1f pt apart)" % a.pos.distance_to(b.pos)
	if ts.all(func(t): return t.order == "guard") and cur["t"] > 3.0:
		return "PASS"
	return ""


# ---------- R9 ----------

func _setup_crush(kind: String, ctx: Dictionary) -> String:
	if not sheet.has_trait(kind, "tracked"):
		return "n/a: the rule is for tracked vehicles"
	var t = world.spawn(kind, 0, Vector2(0, 150))
	t.hold_fire = true
	var s = _dummy("rifleman", 1, Vector2(0, 80))
	ctx["soldier"] = s.id
	world.order_move([t.id], Vector2(0, 0))
	return ""


func _check_crush(_kind: String, ctx: Dictionary) -> String:
	for e in ctx.get("events", []):
		if e["type"] == "crushed" and e["id"] == ctx["soldier"]:
			return "PASS"
	return ""


# ---------- R10 ----------

func _setup_die(kind: String, ctx: Dictionary) -> String:
	var t = world.spawn(kind, 0, Vector2(0, 100))
	ctx["id"] = t.id
	ctx["frames"] = 0
	return ""


func _check_die(_kind: String, ctx: Dictionary) -> String:
	ctx["frames"] += 1
	var t = world.get_troop(ctx["id"])
	if ctx["frames"] == 15:
		t.hp = 0.0
	if ctx["frames"] > 16:
		if t.alive or world.troops.has(t):
			return "FAIL: still on the field"
		view.sync(0.0)
		if view.nodes.has(ctx["id"]):
			return "FAIL: its model stayed on screen"
		return "PASS"
	return ""


# ---------- R12 ----------

func _setup_card(kind: String, ctx: Dictionary) -> String:
	world.add_bases()
	world.deal(0, [kind])
	var cost := float(_st(kind)["cost"])
	world.sides[0].gold = cost * 3.0
	ctx["stage"] = 0
	return ""


## R12 (owner, 2 Dec 2026): every card gives one unit, not more, and the card vanishes.
func _check_card(kind: String, ctx: Dictionary) -> String:
	var sd = world.sides[0]
	match ctx["stage"]:
		0:
			if not world.card_tap(0, 0):
				return "FAIL: the tap was refused"
			if world.card_tap(0, 0):
				return "FAIL: a second tap ordered a second unit"
			ctx["first_card"] = sd.hand[0]
			ctx["stage"] = 1
		1:
			if sd.hand.has(ctx["first_card"]):
				return ""
			var made := world.alive_troops(0).filter(func(t): return t.kind == kind).size()
			return "PASS" if made == 1 else "FAIL: card left with %d units made, wanted 1" % made
	return ""


# ---------- E5 ----------

func _setup_strike(kind: String, ctx: Dictionary) -> String:
	if not sheet.flies(kind):
		return "n/a: the exception is for aircraft"
	var t = world.spawn(kind, 0, Vector2(0, 200))
	var v := _victim_for(kind)
	var d = _dummy(v if v != "" else "tank", 1, Vector2(0, -60), 100000.0)
	ctx["id"] = t.id
	ctx["spot"] = t.pos
	ctx["stage"] = 0
	world.order_attack([t.id], d.id)
	return ""


func _check_strike(_kind: String, ctx: Dictionary) -> String:
	var t = world.get_troop(ctx["id"])
	match ctx["stage"]:
		0:
			if t.air == "leaving":
				if t.ammo != 0:
					return "FAIL: left with ammo left"
				ctx["stage"] = 1
		1:
			if t.air == "away":
				ctx["stage"] = 2
		2:
			if t.air == "on":
				var err: float = t.pos.distance_to(ctx["spot"])
				return "PASS" if err <= 4.0 else "FAIL: came back %.1f pt from its spot" % err
	return ""


# ---------- R11 ----------

func _setup_way_back(_kind: String, ctx: Dictionary) -> String:
	world.mines[0]["owner"] = 0
	return ""


func _check_way_back(_kind: String, _ctx: Dictionary) -> String:
	var base0: float = world.sides[0].income - sheet.mine_num("gold_per_s")
	var base1: float = world.sides[1].income
	return "PASS" if base1 > base0 else "FAIL: base income %.1f (no mine) vs %.1f (one mine)" % [base1, base0]


# ---------- R4 ----------

func _setup_contact(_kind: String, ctx: Dictionary) -> String:
	world.spawn("rifleman", 0, Vector2(0, 100))
	_dummy("rifleman", 1, Vector2(0, 40), 100000.0)
	return ""


func _check_contact(_kind: String, ctx: Dictionary) -> String:
	if cur["t"] < 5.0:
		return ""
	var n := 0
	for e in ctx.get("events", []):
		if e["type"] == "fight_started":
			n += 1
	return "PASS" if n == 1 else "FAIL: marker shown %d times" % n
