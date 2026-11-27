extends RefCounted
## Simple opponent for testing. It only uses orders a player could give:
## move, posture, stance and grab chain.

const Unit = preload("res://scripts/unit.gd")
const HexMap = preload("res://scripts/hex_map.gd")

var game
var team := 1
var think := 0.0


func _init(g, t: int) -> void:
	game = g
	team = t


func reset() -> void:
	think = 0.0
	var defending: bool = game.attacker_team != team
	for u in _mine():
		if u.animal:
			u.posture = Unit.Posture.STAND
			u.stance = Unit.Stance.BERSERK if u.cls == "dog" else Unit.Stance.DEFEND
			continue
		if defending:
			u.posture = Unit.Posture.CROUCH
			u.stance = Unit.Stance.BERSERK if u.cls == "melee" else Unit.Stance.DEFEND
			if u.cls == "pistol":
				u.posture = Unit.Posture.STAND
				u.stance = Unit.Stance.PATROL
				u.patrol_a = u.hex
				u.patrol_b = game.map.offset_to_axial(18, 15)
		else:
			u.posture = Unit.Posture.STAND
			if u.cls == "melee" or u.cls == "shotgun":
				u.stance = Unit.Stance.BERSERK
			else:
				u.stance = Unit.Stance.DEFEND


func update(delta: float) -> void:
	think -= delta
	if think > 0.0:
		return
	think = 0.5
	if game.attacker_team == team:
		_attack()
	else:
		_defend()


func _mine() -> Array:
	return game.units.filter(func(u): return u.alive and u.team == team)


func _humans() -> Array:
	return game.units.filter(func(u): return u.alive and u.team == team and not u.animal)


func _closest(arr: Array, p: Vector2):
	var best = null
	var best_d := INF
	for u in arr:
		var d: float = u.pos.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = u
	return best


func _go(u, h: Vector2i) -> void:
	u.path = game.map.find_path(u.hex, h)


## Move toward a goal, but stop and crouch when an enemy is in sight.
func _advance(u, goal: Vector2i, keep: int, slot: int) -> void:
	if u.target != null:
		if u.stance != Unit.Stance.BERSERK:
			u.path.clear()
			u.posture = Unit.Posture.CROUCH
		return
	u.posture = Unit.Posture.STAND
	if game.map.distance(u.hex, goal) > keep and u.path.is_empty():
		var d: Vector2i = HexMap.DIRS[slot % 6]
		_go(u, game.map.nearest_passable(goal + d * keep))


func _attack() -> void:
	var cap = game.captive
	var mine := _mine()
	if mine.is_empty() or not cap.alive:
		return
	var holder = cap.holder
	if holder != null and holder.team == team:
		# Drag her to the car; the rest of the squad escorts.
		holder.stance = Unit.Stance.DEFEND
		holder.posture = Unit.Posture.STAND
		if holder.path.is_empty():
			_go(holder, game.car_hex)
		var i := 0
		for u in mine:
			if u != holder:
				_advance(u, holder.hex, 2, i)
				i += 1
	elif holder == null:
		var grabber = _closest(_humans(), cap.pos)
		if grabber == null:
			return
		if game.can_grab(grabber):
			if grabber.grab_timer <= 0.0:
				game.start_grab(grabber)
		else:
			grabber.posture = Unit.Posture.STAND
			_go(grabber, cap.hex)
		var i := 0
		for u in mine:
			if u != grabber:
				_advance(u, cap.hex, 3, i)
				i += 1
	else:
		# A defender holds her: hunt the holder.
		for u in mine:
			u.stance = Unit.Stance.BERSERK
			u.posture = Unit.Posture.STAND
			if u.target == null:
				_go(u, holder.hex)


func _defend() -> void:
	var cap = game.captive
	var mine := _mine()
	if mine.is_empty() or not cap.alive:
		return
	var holder = cap.holder
	if holder != null and holder.team != team:
		# The attackers have her: everyone hunts the holder.
		for u in mine:
			u.stance = Unit.Stance.BERSERK
			u.posture = Unit.Posture.STAND
			if u.target == null:
				_go(u, holder.hex)
		return
	if holder == null and game.map.distance(cap.hex, cap.home) > 1:
		# She is loose outside the jail: grab her and drag her back.
		var g = _closest(_humans(), cap.pos)
		if g == null:
			return
		if game.can_grab(g):
			if g.grab_timer <= 0.0:
				game.start_grab(g)
		else:
			_go(g, cap.hex)
		return
	if holder != null and holder.team == team:
		if game.map.distance(holder.hex, cap.home) > 1 and holder.path.is_empty():
			_go(holder, cap.home)
