extends RefCounted
## The enemy. Same rules as the player (R21): same hand of 4, same costs, same cap,
## same orders. It only decides which card to tap and where to send troops.
## One level for now ("easy"); the levels are not defined yet (rulebook R21).

const World = preload("res://game/rules/world.gd")

var world: World
var side := 1
var rng := RandomNumberGenerator.new()
var next_card := 2.0
var next_orders := 4.0
var attack_at := 12
var second_mine_after := 90.0  # seconds; leaves the player room to take one (comeback)


func _init(w: World, s: int, seed_value := 11) -> void:
	world = w
	side = s
	rng.seed = seed_value


func think() -> void:
	if world.clock >= next_card:
		next_card = world.clock + rng.randf_range(2.5, 4.5)
		_play_card()
	if world.clock >= next_orders:
		next_orders = world.clock + 3.0
		_give_orders()


func _play_card() -> void:
	var sd = world.sides[side]
	var options: Array = []
	for i in sd.hand.size():
		var c = sd.hand[i]
		if c.window_open and sd.gold >= float(world.sheet.stat(c.kind)["cost"]):
			options.append(i)
	if options.is_empty():
		return
	world.card_tap(side, options[rng.randi() % options.size()])


func _give_orders() -> void:
	var idle: Array = []
	for t in world.alive_troops(side):
		if t.order == "guard":
			idle.append(t)
	if idle.is_empty():
		return
	var mine_army := world.alive_troops(side).size()
	if mine_army >= attack_at:
		var target = world.base_of(1 - side)
		# go for the nearest enemy troop first, the base when the way is clear
		var best = null
		var bd := INF
		for o in world.alive_troops(1 - side):
			var d: float = o.pos.distance_to(world.base_of(side).pos) if world.base_of(side) else 0.0
			if d < bd:
				bd = d
				best = o
		if best != null:
			target = best
		if target != null:
			world.order_attack(idle.map(func(t): return t.id), target.id)
		return
	# otherwise hold or take the mines: one at first, the second only later
	var held := world.mines.filter(func(m): return m["owner"] == side).size()
	if held >= 1 and world.clock < second_mine_after:
		return
	for m in world.mines:
		if m["owner"] != side:
			world.order_move(idle.map(func(t): return t.id), m["pos"] + Vector2(rng.randf_range(-20, 20), rng.randf_range(-20, 20)))
			return
