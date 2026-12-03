extends RefCounted
## The rules engine. Pure logic on a flat 2D map in pt (x right, y down;
## the player is side 0 at the bottom, the enemy side 1 at the top).
## Fixed step. The view only draws what is here and sends orders in.
## Every rule is one system that runs for every troop (rulebook R1).
## Rule numbers (R2, R3...) point to /mnt/project-files/rules/king-of-kings-rules.md.

const Sheet = preload("res://game/rules/sheet.gd")
const STEP := 1.0 / 30.0
const HALF_W := 185.0
const HALF_H := 350.0
const BASE_Y := 315.0
const SPLASH_PT := 18.0


class Troop:
	var id := 0
	var kind := ""
	var side := 0
	var is_troop := true  # false for the base (not a troop)
	var pos := Vector2.ZERO
	var hp := 0.0
	var alive := true
	var order := "guard"  # guard | move | attack
	var post := Vector2.ZERO  # guard spot (R3)
	var dest := Vector2.ZERO
	var target_id := -1  # tapped enemy (R5)
	var last_shot_at := -1  # who it fired at last
	var cool := 0.0
	var facing := 0.0  # radians, 0 = facing up the screen
	var hold_fire := false  # tests only
	var ammo := -1  # aircraft only (E5); -1 = no limit
	var air := "on"  # aircraft (E5): on | leaving | away | returning
	var away_t := 0.0


class Card:
	var kind := ""
	var ordered := 0
	var built := 0
	var progress := 0.0  # 0..1 for the unit in production
	var open_for := 0.0  # seconds since the first tap
	var window_open := true


class SideState:
	var gold := 0.0
	var set_kinds: Array = []  # the 9 (today 8) chosen for the match
	var hand: Array = []  # Card x4
	var queue: Array = []  # kinds waiting, front = "next"
	var income := 0.0


var sheet: Sheet
var troops: Array = []
var by_id: Dictionary = {}
var sides: Array = []
var mines: Array = []  # {pos, owner (-1 none), progress, toward}
var events: Array = []
var clock := 0.0
var next_id := 1
var cap := 20
var over := false
var winner := -1
var last_fight_pos := Vector2(INF, INF)
var last_fight_t := -1000.0
var production_parallel := true  # R12 "to test": several cards at once vs one at a time


func _init(sheet_in: Sheet = null) -> void:
	sheet = sheet_in if sheet_in else Sheet.new()
	cap = int(sheet.rules["army_cap"]["test_setting"])
	for s in 2:
		var sd := SideState.new()
		sd.gold = sheet.num("start_gold")
		sides.append(sd)
	for p in [Vector2(-115, 0), Vector2(115, 0)]:
		mines.append({"pos": p, "owner": -1, "progress": 0.0, "toward": -1})


# ---------- setup ----------

func add_bases() -> void:
	for s in 2:
		var b := _make("base", s, Vector2(0, BASE_Y if s == 0 else -BASE_Y))
		b.is_troop = false


func deal(side: int, set_kinds: Array) -> void:
	var sd: SideState = sides[side]
	sd.set_kinds = set_kinds.duplicate()
	sd.queue = set_kinds.duplicate()
	sd.hand = []
	var hand_size := int(sheet.num("hand_size"))
	for i in hand_size:
		_draw(side)


func _draw(side: int) -> void:
	var sd: SideState = sides[side]
	if sd.queue.is_empty():
		return
	var c := Card.new()
	c.kind = sd.queue.pop_front()
	sd.hand.append(c)


func spawn(kind: String, side: int, pos: Vector2) -> Troop:
	var t := _make(kind, side, _free_spot(kind, pos, -1))
	events.append({"type": "troop_spawned", "id": t.id, "kind": kind, "side": side})
	return t


func _make(kind: String, side: int, pos: Vector2) -> Troop:
	var t := Troop.new()
	t.id = next_id
	next_id += 1
	t.kind = kind
	t.side = side
	t.pos = pos
	t.post = pos
	t.dest = pos
	t.hp = float(sheet.stat(kind)["hp"])
	if sheet.flies(kind):
		t.ammo = _full_ammo(kind)
	t.facing = 0.0 if side == 0 else PI
	troops.append(t)
	by_id[t.id] = t
	return t


func _full_ammo(kind: String) -> int:
	return int(sheet.stat(kind).get("ammo", {"value": 6})["value"])


## On the field and targetable (an aircraft reloading off screen is not).
func present(t) -> bool:
	return t.alive and t.air != "away"


func get_troop(id: int) -> Troop:
	return by_id.get(id, null)


func alive_troops(side := -1) -> Array:
	return troops.filter(func(t): return t.alive and t.is_troop and (side < 0 or t.side == side))


func base_of(side: int) -> Troop:
	for t in troops:
		if t.kind == "base" and t.side == side:
			return t
	return null


# ---------- orders (contract: docs/contracts.md) ----------

## R6: the selection goes exactly where tapped. One unit lands on the point;
## a group fills the nearest free spots around it (R8).
func order_move(ids: Array, point: Vector2) -> void:
	var spots := _formation(ids, _clamp(point))
	for i in ids.size():
		var t := get_troop(ids[i])
		if t == null or not t.alive:
			continue
		t.order = "move"
		t.dest = spots[i]
		t.target_id = -1


## R5: tap an enemy = the selection acts now. A troop that can't hurt it escorts (E4).
func order_attack(ids: Array, target_id: int) -> void:
	var tgt := get_troop(target_id)
	if tgt == null or not present(tgt):
		return
	for id in ids:
		var t := get_troop(id)
		if t == null or not t.alive or t.side == tgt.side:
			continue
		t.order = "attack"
		t.target_id = target_id


## R12 (changed 2 Dec 2026, owner): every card gives one unit, not more, then the card
## vanishes from the hand. So a tap orders the card's single unit and the card closes.
func card_tap(side: int, slot: int) -> bool:
	var sd: SideState = sides[side]
	if slot >= sd.hand.size():
		return false
	var c: Card = sd.hand[slot]
	if not c.window_open:
		return false
	var cost := float(sheet.stat(c.kind)["cost"])
	if sd.gold < cost:
		return false
	if not _room_for(side, c.kind, 1 + _queued(side)):
		return false
	sd.gold -= cost
	c.ordered = 1
	c.window_open = false  # one unit per card
	events.append({"type": "card_tap", "side": side, "slot": slot})
	return true


## R12 minus (from the multi-unit card): with one unit per card there is never a unit
## outside production, so this refuses. Kept until the owner says what cancel means now.
func card_minus(side: int, slot: int) -> bool:
	var sd: SideState = sides[side]
	if slot >= sd.hand.size():
		return false
	var c: Card = sd.hand[slot]
	if c.ordered - c.built <= 1:
		return false  # never the unit in production (Waiting on you, item 7)
	c.ordered -= 1
	sd.gold += float(sheet.stat(c.kind)["cost"])
	return true


## R12: hold the minus = cancel the rest except the unit in production. Refunds.
func card_cancel(side: int, slot: int) -> void:
	while card_minus(side, slot):
		pass


func _queued(side: int) -> int:
	var n := 0
	for c in sides[side].hand:
		n += c.ordered - c.built
	return n


func _room_for(side: int, kind: String, extra: int) -> bool:
	var army := alive_troops(side).size()
	if army + extra > cap:
		return false  # R13
	var same := alive_troops(side).filter(func(t): return t.kind == kind).size()
	for c in sides[side].hand:
		if c.kind == kind:
			same += c.ordered - c.built
	return same + 1 <= int(sheet.stat(kind)["cap"])


# ---------- the step ----------

func step() -> void:
	if over:
		return
	clock += STEP
	_economy()
	_production()
	for t in troops:
		if t.alive:
			_act(t)
	_crush()
	_mines()
	_deaths()


# R11: gold only. Mines pay; a side with no mine gets more base income (a way back).
func _economy() -> void:
	for s in 2:
		var held := mines.filter(func(m): return m["owner"] == s).size()
		var base := sheet.num("base_income_no_mine") if held == 0 else sheet.num("base_income_with_mine")
		var inc: float = base + held * sheet.mine_num("gold_per_s")
		sides[s].income = inc
		sides[s].gold += inc * STEP


# R12: the card stays until its whole order is out, then leaves; the next one comes in.
func _production() -> void:
	for s in 2:
		var sd: SideState = sides[s]
		var busy := false
		for c in sd.hand.duplicate():
			if c.ordered == 0:
				continue
			c.open_for += STEP
			if busy and not production_parallel:
				continue
			busy = true
			c.progress += STEP / float(sheet.stat(c.kind)["build_s"])
			if c.progress >= 1.0:
				c.progress = 0.0
				c.built += 1
				var b := base_of(s)
				var at := b.pos + Vector2(0, -50 if s == 0 else 50) if b else Vector2(0, BASE_Y - 50 if s == 0 else -BASE_Y + 50)
				spawn(c.kind, s, at)
			if c.built >= c.ordered and not c.window_open:
				sd.hand.erase(c)
				sd.queue.append(c.kind)  # back of the line
				_draw(s)
				events.append({"type": "card_left_hand", "side": s, "kind": c.kind})


func _can_hurt(t: Troop, o: Troop) -> bool:
	return sheet.mult(t.kind, sheet.stat(o.kind)["armor"]) > 0.0


func _range(t: Troop) -> float:
	return float(sheet.stat(t.kind)["range"])


func _in_range(t: Troop, o: Troop) -> bool:
	var d := t.pos.distance_to(o.pos) - sheet.radius(o.kind)
	var mn := float(sheet.stat(t.kind).get("min_range", 0.0))
	return d <= _range(t) and d >= mn


func _nearest_hurtable(t: Troop, within: float) -> Troop:
	var best: Troop = null
	var bd := INF
	for o in troops:
		if not present(o) or o.side == t.side or not _can_hurt(t, o):
			continue
		var d := t.pos.distance_to(o.pos) - sheet.radius(o.kind)
		if d <= within and d < bd:
			bd = d
			best = o
	return best


func _act(t: Troop) -> void:
	var st: Dictionary = sheet.stat(t.kind)
	t.cool -= STEP
	if t.kind == "base":
		var b := _nearest_hurtable(t, _range(t))
		if b:
			_fire(t, b)
		return
	var step_pt := float(st["speed"]) * STEP
	if sheet.flies(t.kind) and _air(t, step_pt):
		return
	match t.order:
		"move":
			# R6: goes exactly there; fires on the move at anything it can hurt (auto-fire)
			var o := _nearest_hurtable(t, _range(t))
			if o and _in_range(t, o):
				_fire(t, o)
			if _move_toward(t, t.dest, step_pt, 0.0):
				t.order = "guard"
				t.post = t.pos
		"attack":
			var tgt := get_troop(t.target_id)
			if tgt == null or not present(tgt):
				t.order = "guard"
				t.post = t.pos
				return
			if _can_hurt(t, tgt):
				if _in_range(t, tgt):
					_face(t, tgt.pos)
					_fire(t, tgt)
				else:
					_move_toward(t, tgt.pos, step_pt, _range(t) * 0.9)
			else:
				# E4: escort. Move with the group and fire at what it can hurt nearby.
				var o := _nearest_hurtable(t, _range(t))
				if o and _in_range(t, o):
					_fire(t, o)
				_move_toward(t, tgt.pos, step_pt, _range(t) * 0.9)
		_:
			# R3 guard mode: act on nearby enemies; step out a little, then come back.
			var guard_step := sheet.num("guard_step_pt")
			var o := _nearest_hurtable(t, _range(t) + guard_step)
			if o and _in_range(t, o):
				_face(t, o.pos)
				_fire(t, o)
			elif o and t.pos.distance_to(t.post) < guard_step:
				_move_toward(t, o.pos, step_pt, _range(t) * 0.9, t.post, guard_step)
			else:
				_move_toward(t, t.post, step_pt, 0.0)


## E5 (decided 2 Dec 2026): aircraft strike and return. They fly in on an order, fire
## until out of ammo, leave the screen from their own edge, reload off screen, then come
## back to their spot. They never guard and never take mines. Anti-air can shoot them down.
## Returns true when this step is fully handled here.
func _air(t: Troop, step_pt: float) -> bool:
	var edge := Vector2(t.pos.x, HALF_H + 80.0 if t.side == 0 else -HALF_H - 80.0)
	match t.air:
		"leaving":
			if _fly(t, edge, step_pt):
				t.air = "away"
				t.away_t = sheet.num("aircraft_reload_off_screen_s")
				events.append({"type": "aircraft_away", "id": t.id})
			return true
		"away":
			t.away_t -= STEP
			if t.away_t <= 0.0:
				t.ammo = _full_ammo(t.kind)
				t.air = "returning"
			return true
		"returning":
			if _fly(t, _free_spot(t.kind, t.post, t.id), step_pt):
				t.air = "on"
				t.order = "guard"
			return true
	if t.ammo == 0:
		t.air = "leaving"
		t.order = "guard"
		return true
	if t.order == "guard":
		return true  # hovers at its spot; does not guard (E5)
	return false


## Straight flight with no map edge; aircraft never overlap each other (R8).
func _fly(t: Troop, goal: Vector2, step_pt: float) -> bool:
	var to := goal - t.pos
	if to.length() <= step_pt:
		t.pos = goal
		return true
	t.facing = atan2(to.x, -to.y)
	t.pos += to.normalized() * step_pt
	return false


func _face(t: Troop, p: Vector2) -> void:
	var d := p - t.pos
	if d.length() > 0.01:
		t.facing = atan2(d.x, -d.y)


func _fire(t: Troop, o: Troop) -> void:
	if t.hold_fire or t.cool > 0.0 or not _in_range(t, o):
		return
	var st: Dictionary = sheet.stat(t.kind)
	t.cool = float(st["reload_s"])
	if t.ammo > 0:
		t.ammo -= 1
	t.last_shot_at = o.id
	_face(t, o.pos)
	_contact(t.pos.lerp(o.pos, 0.5))
	events.append({"type": "shot_fired", "from": t.id, "to": o.id, "projectile": st["projectile"],
		"a": t.pos, "b": o.pos})
	var dmg := float(st["damage"])
	if st.get("splash", false):
		for v in troops:
			if v.alive and v.side == o.side and v.pos.distance_to(o.pos) <= SPLASH_PT + sheet.radius(v.kind):
				_damage(v, dmg * sheet.mult(t.kind, sheet.stat(v.kind)["armor"]), t)
	else:
		_damage(o, dmg * sheet.mult(t.kind, sheet.stat(o.kind)["armor"]), t)


func _damage(o: Troop, amount: float, by: Troop) -> void:
	if amount <= 0.0 or not o.alive:
		return
	o.hp -= amount
	events.append({"type": "hit", "id": o.id, "amount": amount, "by": by.id if by else -1})


# R4: first contact signal, once per new fight.
func _contact(p: Vector2) -> void:
	var quiet := float(sheet.rules["contact_signal"]["quiet_s"]["value"])
	var far := float(sheet.rules["contact_signal"]["new_fight_pt"]["value"])
	if clock - last_fight_t > quiet or p.distance_to(last_fight_pos) > far:
		events.append({"type": "fight_started", "at": p})
		last_fight_pos = p
	last_fight_t = clock


## Moves t toward goal, stopping `stop_at` short. Never overlaps (R8):
## if the straight line is taken it tries to slide around. Returns true on arrival.
func _move_toward(t: Troop, goal: Vector2, step_pt: float, stop_at: float,
		leash_center := Vector2(INF, INF), leash := INF) -> bool:
	var to := goal - t.pos
	var dist := to.length()
	if dist <= maxf(stop_at, 0.01):
		if stop_at == 0.0 and dist > 0.0 and _free(t, goal):
			t.pos = goal
		return true
	var want := minf(step_pt, dist - stop_at)
	var dir := to / dist
	t.facing = atan2(dir.x, -dir.y)
	for ang in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
		var nd := dir.rotated(ang)
		var nxt := _clamp(t.pos + nd * want)
		if leash < INF and nxt.distance_to(leash_center) > leash:
			continue
		if _free(t, nxt):
			t.pos = nxt
			break
	if stop_at == 0.0 and t.pos.distance_to(goal) <= sheet.num("arrival_pt"):
		if _free(t, goal):
			t.pos = goal
		return true
	return false


## R8 no overlaps. E1: aircraft fly over ground units (and never overlap other aircraft).
## R9: a tracked vehicle may drive onto an enemy soldier (it crushes him).
func _free(t: Troop, p: Vector2) -> bool:
	var r := sheet.radius(t.kind)
	var air := sheet.flies(t.kind)
	var tracked := sheet.has_trait(t.kind, "tracked")
	for o in troops:
		if o == t or not o.alive:
			continue
		if sheet.flies(o.kind) != air:
			continue
		if tracked and o.side != t.side and sheet.has_trait(o.kind, "foot"):
			continue
		var gap := r + sheet.radius(o.kind)
		if p.distance_to(o.pos) < gap - 0.01 and p.distance_to(o.pos) < t.pos.distance_to(o.pos):
			return false
	return true


func _clamp(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -HALF_W, HALF_W), clampf(p.y, -HALF_H, HALF_H))


## Free spots for a group around a point: the first unit gets the point itself.
func _formation(ids: Array, point: Vector2) -> Array:
	var spots: Array = []
	var taken: Array = []  # [pos, radius]
	for id in ids:
		var t := get_troop(id)
		if t == null:
			spots.append(point)
			continue
		var r := sheet.radius(t.kind)
		var found := point
		var done := false
		for ring in 12:
			var n := 1 if ring == 0 else 6 * ring
			for k in n:
				var cand := point + Vector2(ring * (r * 2 + 3), 0).rotated(TAU * k / n)
				cand = _clamp(cand)
				var ok := true
				for tk in taken:
					if cand.distance_to(tk[0]) < r + tk[1] + 1.0:
						ok = false
						break
				if ok:
					found = cand
					done = true
					break
			if done:
				break
		taken.append([found, r])
		spots.append(found)
	return spots


func _free_spot(kind: String, p: Vector2, except_id: int) -> Vector2:
	var r := sheet.radius(kind)
	var air := sheet.flies(kind)
	for ring in 14:
		var n := 1 if ring == 0 else 6 * ring
		for k in n:
			var cand := _clamp(p + Vector2(ring * (r * 2 + 3), 0).rotated(TAU * k / n))
			var ok := true
			for o in troops:
				if not o.alive or o.id == except_id or sheet.flies(o.kind) != air:
					continue
				if cand.distance_to(o.pos) < r + sheet.radius(o.kind) + 1.0:
					ok = false
					break
			if ok:
				return cand
	return p


# R9: a tracked vehicle passing over an enemy soldier kills him (E2: aircraft can't be crushed).
func _crush() -> void:
	for t in troops:
		if not t.alive or not sheet.has_trait(t.kind, "tracked"):
			continue
		for o in troops:
			if not o.alive or o.side == t.side or not sheet.has_trait(o.kind, "foot"):
				continue
			if t.pos.distance_to(o.pos) < sheet.radius(t.kind) * 0.8:
				_damage(o, o.hp, t)
				events.append({"type": "crushed", "id": o.id, "by": t.id})


# R2: gold mines.
func _mines() -> void:
	var rad := sheet.mine_num("radius_pt")
	for m in mines:
		var present := [0, 0]
		for t in alive_troops():
			if sheet.flies(t.kind):
				continue  # E5: aircraft don't guard or take mines
			if t.pos.distance_to(m["pos"]) <= rad:
				present[t.side] += 1
		var taker := -1
		if present[0] > 0 and present[1] == 0:
			taker = 0
		elif present[1] > 0 and present[0] == 0:
			taker = 1
		if taker == -1 or taker == m["owner"]:
			# contested (guarded), held, or empty: no progress. Empty stays with its last owner.
			if taker == m["owner"]:
				m["progress"] = 0.0
			continue
		if m["toward"] != taker:
			m["toward"] = taker
			m["progress"] = 0.0
		var need := sheet.mine_num("capture_neutral_s") if m["owner"] == -1 else sheet.mine_num("capture_s")
		m["progress"] += STEP / need
		if m["progress"] >= 1.0:
			m["owner"] = taker
			m["progress"] = 0.0
			events.append({"type": "mine_changed_hands", "mine": mines.find(m), "side": taker})


func _deaths() -> void:
	var rad := sheet.mine_num("radius_pt")
	for t in troops:
		if not t.alive or t.hp > 0.0:
			continue
		# R10: a dead unit vanishes at once.
		t.alive = false
		events.append({"type": "troop_died", "id": t.id, "kind": t.kind, "side": t.side, "at": t.pos})
		if t.kind == "base":
			over = true
			winner = 1 - t.side
			events.append({"type": "match_over", "winner": winner})
			continue
		if sheet.flies(t.kind):
			continue  # E5: aircraft never held a mine
		# R2 add-on: when the last enemy in a mine circle dies, its killers walk in and take it.
		for mi in mines.size():
			var m: Dictionary = mines[mi]
			if t.pos.distance_to(m["pos"]) > rad:
				continue
			var left := alive_troops(t.side).filter(func(o): return not sheet.flies(o.kind) and o.pos.distance_to(m["pos"]) <= rad)
			if not left.is_empty():
				continue
			var fighters: Array = []
			for o in alive_troops(1 - t.side):
				if sheet.flies(o.kind):
					continue  # E5
				if o.last_shot_at == t.id and o.order != "move":
					fighters.append(o.id)
			if not fighters.is_empty():
				order_move(fighters, m["pos"])
				events.append({"type": "survivors_take_mine", "mine": mi, "side": 1 - t.side})
	troops = troops.filter(func(t): return t.alive)


func drain_events() -> Array:
	var e := events
	events = []
	return e
