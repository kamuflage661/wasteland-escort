extends Node2D
## Wasteland Escort prototype: one hex map, two 5-unit squads, escort mode, AI opponent.
## Rounds swap attacker and defender; first to 2 round wins takes the match.

const HexMap = preload("res://scripts/hex_map.gd")
const Unit = preload("res://scripts/unit.gd")
const Classes = preload("res://scripts/classes.gd")
const SquadAI = preload("res://scripts/ai.gd")

const PLAYER_TEAM := 0
const AI_TEAM := 1
const MATCH_TIME := 1200.0       # 20 minutes
const CLASS_ORDER := ["melee", "shotgun", "pistol", "explosives", "rifle"]
const VISION_HALF := 1.0472      # 60 degrees each side of facing
const AWARE_RADIUS := 2          # hexes a unit notices all around it
const GRAB_TIME := 2.5           # seconds to take the chain
const GRAB_RANGE := 1.5          # hex steps
const CHAIN_LEN := 0.7           # hex steps
const WALL_H := 26.0
const COVER_H := 11.0

const TEAM_COLORS := [Color(0.35, 0.65, 1.0), Color(1.0, 0.4, 0.3)]
const POSTURE_NAMES := ["standing", "crouching", "prone"]
const STANCE_NAMES := ["defend", "patrol", "berserk"]

# Offset coordinates (col, row).
const ATTACK_SPAWN := [Vector2i(2, 9), Vector2i(3, 10), Vector2i(2, 11), Vector2i(3, 12), Vector2i(2, 13)]
const DEFEND_SPAWN := [Vector2i(24, 10), Vector2i(27, 13), Vector2i(21, 11), Vector2i(25, 17), Vector2i(30, 10)]
const CAPTIVE_HOME := Vector2i(26, 11)
const CAR_SPOTS := [Vector2i(2, 2), Vector2i(2, 21), Vector2i(17, 1), Vector2i(17, 22), Vector2i(31, 21)]

var map: HexMap
var ai
var units := []
var captive
var car_hex := Vector2i.ZERO
var time_left := MATCH_TIME
var round_num := 1
var score := [0, 0]
var attacker_team := PLAYER_TEAM
var state := "playing"           # playing, round_over, match_over
var banner_text := ""
var paused := false
var fog_enabled := true
var fog_timer := 0.0
var visible_hexes := {}
var visible_ids := {}
var noises := []
var shots := []
var blasts := []
var events := PackedStringArray()
var selected := []
var dragging := false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var next_id := 1

var camera: Camera2D
var hud_top: Label
var hud_bottom: Label
var banner: Label


# ================= setup =================

func _ready() -> void:
	randomize()
	map = HexMap.new()
	map.generate()
	ai = SquadAI.new(self, AI_TEAM)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_build_hud()
	start_round()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_top = _make_label(16)
	hud_top.position = Vector2(12, 8)
	layer.add_child(hud_top)
	hud_bottom = _make_label(14)
	layer.add_child(hud_bottom)
	banner = _make_label(30)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(banner)


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l


func _oh(o: Vector2i) -> Vector2i:
	return map.offset_to_axial(o.x, o.y)


func start_round() -> void:
	units.clear()
	selected.clear()
	noises.clear()
	shots.clear()
	blasts.clear()
	attacker_team = PLAYER_TEAM if round_num % 2 == 1 else AI_TEAM
	var defender_team: int = 1 - attacker_team
	for i in CLASS_ORDER.size():
		_spawn(attacker_team, CLASS_ORDER[i], _oh(ATTACK_SPAWN[i]), 0.0)
		_spawn(defender_team, CLASS_ORDER[i], _oh(DEFEND_SPAWN[i]), PI)

	captive = Unit.new()
	captive.team = -1
	captive.cls = "captive"
	captive.letter = "C"
	captive.hp = 60.0
	captive.max_hp = 60.0
	captive.home = _oh(CAPTIVE_HOME)
	captive.hex = captive.home
	captive.pos = map.hex_to_world(captive.hex)

	car_hex = _oh(CAR_SPOTS[randi() % CAR_SPOTS.size()])
	time_left = MATCH_TIME
	state = "playing"
	banner_text = ""
	ai.reset()
	_update_fog()
	if attacker_team == PLAYER_TEAM:
		_log("Round %d: you ATTACK. Free the captive and reach the car." % round_num)
		camera.position = iso(map.hex_to_world(_oh(ATTACK_SPAWN[2])))
	else:
		_log("Round %d: you DEFEND. Stop the escape." % round_num)
		camera.position = iso(map.hex_to_world(_oh(DEFEND_SPAWN[0])))


func _spawn(team: int, cls: String, h: Vector2i, facing: float) -> void:
	var c: Dictionary = Classes.CLASSES[cls]
	var u = Unit.new()
	u.id = next_id
	next_id += 1
	u.team = team
	u.cls = cls
	u.letter = c["letter"]
	u.max_hp = c["hp"]
	u.hp = c["hp"]
	u.armor = c["armor"]
	u.speed = c["speed"]
	u.vision = c["vision"]
	u.skill = c["skill"]
	u.weapon = c["weapon"]
	u.ammo = c["weapon"]["ammo"]
	u.hex = h
	u.pos = map.hex_to_world(h)
	u.facing = facing
	u.patrol_a = h
	u.patrol_b = h
	units.append(u)


# ================= helpers =================

func iso(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y * HexMap.ISO)


func unproject(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y / HexMap.ISO)


func dist_hex(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b) / HexMap.STEP


func _speed(u) -> float:
	var s: float = u.speed * [1.0, 0.6, 0.3][u.posture]
	if u.leg_wound:
		s *= 0.6
	if captive != null and captive.holder == u:
		s *= 0.75
	return s


func _alive_count(team: int) -> int:
	var n := 0
	for u in units:
		if u.alive and u.team == team:
			n += 1
	return n


func _name(u) -> String:
	if u == captive:
		return "the captive"
	return ("Your " if u.team == PLAYER_TEAM else "AI ") + u.cls


func _log(text: String) -> void:
	events.append(text)
	while events.size() > 6:
		events.remove_at(0)


func can_grab(u) -> bool:
	return captive.alive and captive.holder == null and dist_hex(u.pos, captive.pos) <= GRAB_RANGE


func start_grab(u) -> void:
	if not can_grab(u):
		return
	u.path.clear()
	u.grab_timer = GRAB_TIME


func _finish_grab(u) -> void:
	if captive.alive and captive.holder == null and dist_hex(u.pos, captive.pos) <= GRAB_RANGE + 0.3:
		captive.holder = u
		_log("%s grabbed the chain" % _name(u))


func spread(goal: Vector2i, n: int) -> Array:
	var out := [goal]
	for rad in range(1, 5):
		for c in map.hexes_in_range(goal, rad):
			if out.size() >= n:
				return out
			if map.distance(c, goal) == rad and map.is_passable(c):
				out.append(c)
	while out.size() < n:
		out.append(goal)
	return out


# ================= main loop =================

func _process(delta: float) -> void:
	_move_camera(delta)
	if state == "playing" and not paused:
		time_left -= delta
		_update_units(delta)
		_update_captive()
		ai.update(delta)
		fog_timer -= delta
		if fog_timer <= 0.0:
			fog_timer = 0.15
			_update_fog()
		_check_win()
		_update_effects(delta)
	_update_hud()
	queue_redraw()


func _update_units(delta: float) -> void:
	for u in units:
		if not u.alive:
			continue
		u.cooldown -= delta
		u.flash -= delta
		u.hit_flash -= delta
		u.heard_timer -= delta
		u.hex = map.world_to_hex(u.pos)

		# Taking the chain takes time and is cancelled by moving.
		if u.grab_timer > 0.0:
			if not u.path.is_empty():
				u.grab_timer = 0.0
			else:
				u.grab_timer -= delta
				if u.grab_timer <= 0.0:
					_finish_grab(u)

		# Look for targets a few times per second.
		u.scan -= delta
		if u.scan <= 0.0 or (u.target != null and not u.target.alive):
			u.scan = 0.2
			u.target = _pick_target(u)

		var w: Dictionary = u.weapon
		var t = u.target
		var in_range := false
		if t != null:
			var d: float = dist_hex(u.pos, t.pos)
			var area: float = w["area"]
			in_range = d <= w["range"] and (area <= 0.0 or d > area + 0.3)
			if u.stance == Unit.Stance.BERSERK and not in_range:
				u.repath -= delta
				if u.repath <= 0.0:
					u.repath = 0.5
					u.path = map.find_path(u.hex, t.hex)
			elif in_range and u.stance != Unit.Stance.DEFEND:
				u.path.clear()   # berserk and patrol units stop to fight
			if in_range:
				u.facing = (t.pos - u.pos).angle()
				if u.cooldown <= 0.0 and u.ammo != 0 and u.grab_timer <= 0.0:
					_fire(u, t)
					if state != "playing":
						return

		# Movement along the path, hex centre to hex centre.
		if not u.path.is_empty():
			var next: Vector2 = map.hex_to_world(u.path[0])
			var to: Vector2 = next - u.pos
			var step: float = _speed(u) * delta
			if to.length() <= step:
				u.pos = next
				u.path.pop_front()
			else:
				u.pos += to.normalized() * step
			if not in_range and to.length() > 0.01:
				u.facing = to.angle()
		elif u.stance == Unit.Stance.PATROL and u.patrol_a != u.patrol_b and not in_range:
			var goal: Vector2i = u.patrol_b
			if map.distance(u.hex, u.patrol_b) < map.distance(u.hex, u.patrol_a):
				goal = u.patrol_a
			u.path = map.find_path(u.hex, goal)


func _pick_target(u):
	var best = null
	var best_d := INF
	for e in units:
		if e.alive and e.team != u.team and _can_see(u, e):
			var d: float = u.pos.distance_squared_to(e.pos)
			if d < best_d:
				best_d = d
				best = e
	return best


func _can_see(v, t) -> bool:
	var d: int = map.distance(v.hex, t.hex)
	var mult: float = [1.0, 0.75, 0.5][t.posture]
	if d > int(v.vision * mult):
		return false
	if d > AWARE_RADIUS:
		var ang: float = (t.pos - v.pos).angle()
		if absf(wrapf(ang - v.facing, -PI, PI)) > VISION_HALF:
			return false
	if not map.has_los(v.hex, t.hex):
		return false
	if t.posture != Unit.Posture.STAND and d > 1 and map.cover_between(v.hex, t.hex):
		return false
	return true


# ================= combat =================

func _fire(u, t) -> void:
	var w: Dictionary = u.weapon
	u.cooldown = w["rate"] * randf_range(0.9, 1.1)
	if u.ammo > 0:
		u.ammo -= 1
	u.flash = 0.08
	var d: float = dist_hex(u.pos, t.pos)
	var chance: float = w["accuracy"] - 0.3 * d / w["range"] + 0.15 * (u.skill - 0.5)
	if t.posture == Unit.Posture.CROUCH:
		chance -= 0.1
	elif t.posture == Unit.Posture.PRONE:
		chance -= 0.2
	if map.cover_between(u.hex, t.hex):
		chance -= 0.2
	if not u.path.is_empty():
		chance -= 0.15
	chance = clampf(chance, 0.05, 0.95)
	_noise(u.pos, w["noise"], u.team)

	if w["area"] > 0.0:
		var land: Vector2 = t.pos
		if randf() > chance:
			land += Vector2.from_angle(randf() * TAU) * randf_range(0.7, 2.0) * HexMap.STEP
		shots.append({"a": u.pos, "b": land, "t": 0.35, "kind": "grenade"})
		_explode(land, w["area"], w["damage"], u)
		return

	if w["melee"]:
		if randf() < chance:
			_hit(t, w["damage"], u, true)
		return

	if randf() < chance:
		var dmg: float = w["damage"]
		if w["falloff"]:
			dmg *= clampf(1.25 - d / w["range"], 0.4, 1.0)
		shots.append({"a": u.pos, "b": t.pos, "t": 0.12, "kind": "hit"})
		_hit(t, dmg, u, true)
	else:
		# A miss can hit someone else near the line of fire: friendly fire, or the captive.
		var end: Vector2 = t.pos + Vector2.from_angle(randf() * TAU) * HexMap.STEP * 0.6
		var stray = _stray_victim(u, t)
		if stray != null:
			end = stray.pos
			if stray.team == u.team:
				_log("Friendly fire! %s hit %s" % [_name(u), _name(stray)])
		shots.append({"a": u.pos, "b": end, "t": 0.12, "kind": "miss"})
		if stray != null:
			_hit(stray, w["damage"], u, false)


func _stray_victim(u, t):
	var candidates: Array = units.duplicate()
	candidates.append(captive)
	for c in candidates:
		if c == u or c == t or not c.alive:
			continue
		var along: Vector2 = Geometry2D.get_closest_point_to_segment(c.pos, u.pos, t.pos)
		if along.distance_to(c.pos) < HexMap.STEP * 0.35 and along.distance_to(u.pos) > HexMap.STEP * 0.5:
			if randf() < 0.5:
				return c
	return null


func _hit(t, dmg: float, shooter, aimed: bool) -> void:
	if not t.alive:
		return
	# Aimed shots: better shooters hit the unarmoured head more often.
	var head: float = 0.05 + (shooter.skill * 0.12 if aimed else 0.0)
	var roll := randf()
	var part := "torso"
	if roll < head:
		part = "head"
		dmg *= 2.0
	elif roll < head + 0.25:
		part = "legs"
		dmg *= 0.8
		t.leg_wound = true
	else:
		dmg = maxf(1.0, dmg - t.armor * 2.0)
	t.hp -= dmg
	t.hit_flash = 0.2
	t.grab_timer = 0.0
	if t.hp <= 0.0:
		_log("%s killed %s (%s)" % [_name(shooter), _name(t), part])
		_kill(t, shooter)
	elif part == "head":
		_log("%s hit %s in the head" % [_name(shooter), _name(t)])


func _kill(t, shooter) -> void:
	t.alive = false
	t.path.clear()
	selected.erase(t)
	if t == captive:
		var loser: int = shooter.team
		var who := "You" if loser == PLAYER_TEAM else "The AI"
		_end_round(1 - loser, "%s killed the captive and lose the round" % who)
		return
	if captive.holder == t:
		captive.holder = null
		_log("The chain holder is down; the captive is loose")


func _explode(p: Vector2, radius: float, dmg: float, shooter) -> void:
	blasts.append({"p": p, "r": radius * HexMap.STEP, "t": 0.5})
	_noise(p, 18, shooter.team)
	var c_hex: Vector2i = map.world_to_hex(p)
	var victims: Array = units.duplicate()
	victims.append(captive)
	for v in victims:
		if not v.alive:
			continue
		var d: float = dist_hex(p, v.pos)
		if d <= radius and map.has_los(c_hex, v.hex):
			_hit(v, dmg * (1.0 - 0.6 * d / radius), shooter, false)


func _noise(p: Vector2, radius_hex: float, team: int) -> void:
	noises.append({"p": p, "t": 1.5, "team": team})
	for v in units:
		if v.alive and v.team != team and v.target == null and dist_hex(p, v.pos) <= radius_hex:
			v.facing = (p - v.pos).angle()
			v.heard_timer = 4.0
			v.heard_pos = p


func _update_captive() -> void:
	if not captive.alive:
		return
	var h = captive.holder
	if h != null and not h.alive:
		captive.holder = null
		h = null
	if h != null:
		var to: Vector2 = h.pos - captive.pos
		var max_len: float = CHAIN_LEN * HexMap.STEP
		if to.length() > max_len:
			captive.pos = h.pos - to.normalized() * max_len
	captive.hex = map.world_to_hex(captive.pos)


func _check_win() -> void:
	if state != "playing":
		return
	var defender: int = 1 - attacker_team
	if time_left <= 0.0:
		_end_round(defender, "Time ran out: the defenders held")
		return
	if _alive_count(attacker_team) == 0:
		_end_round(defender, "All attackers are dead")
		return
	if _alive_count(defender) == 0:
		_end_round(attacker_team, "All defenders are dead")
		return
	var h = captive.holder
	if captive.alive and h != null and h.team == attacker_team:
		if dist_hex(h.pos, map.hex_to_world(car_hex)) <= 1.2:
			_end_round(attacker_team, "The captive escaped by car")


func _end_round(winner: int, reason: String) -> void:
	if state != "playing":
		return
	score[winner] += 1
	var who := "You win" if winner == PLAYER_TEAM else "The AI wins"
	_log(reason)
	if score[winner] >= 2:
		state = "match_over"
		banner_text = "%s\n%s the match %d : %d\nPress Enter for a new match" % [reason, who, score[0], score[1]]
	else:
		state = "round_over"
		banner_text = "%s\n%s round %d   (You %d : %d AI)\nPress Enter for the next round" % [reason, who, round_num, score[0], score[1]]


func _update_fog() -> void:
	visible_hexes.clear()
	visible_ids.clear()
	for u in units:
		if not u.alive or u.team != PLAYER_TEAM:
			continue
		for h in map.hexes_in_range(u.hex, u.vision):
			if visible_hexes.has(h) or not map.tiles.has(h):
				continue
			if map.distance(u.hex, h) > AWARE_RADIUS:
				var ang: float = (map.hex_to_world(h) - u.pos).angle()
				if absf(wrapf(ang - u.facing, -PI, PI)) > VISION_HALF:
					continue
			if map.has_los(u.hex, h):
				visible_hexes[h] = true
	for e in units:
		if not e.alive or e.team == PLAYER_TEAM:
			continue
		for v in units:
			if v.alive and v.team == PLAYER_TEAM and _can_see(v, e):
				visible_ids[e.id] = true
				break


func _update_effects(delta: float) -> void:
	for s in shots:
		s["t"] -= delta
	for n in noises:
		n["t"] -= delta
	for b in blasts:
		b["t"] -= delta
	shots = shots.filter(func(s): return s["t"] > 0.0)
	noises = noises.filter(func(n): return n["t"] > 0.0)
	blasts = blasts.filter(func(b): return b["t"] > 0.0)


# ================= input =================

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				dragging = true
				drag_start = get_global_mouse_position()
				drag_now = drag_start
			elif dragging:
				dragging = false
				drag_now = get_global_mouse_position()
				_finish_select(mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_order_move(unproject(get_global_mouse_position()))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			camera.zoom = (camera.zoom * 1.1).clamp(Vector2(0.4, 0.4), Vector2(2.5, 2.5))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			camera.zoom = (camera.zoom / 1.1).clamp(Vector2(0.4, 0.4), Vector2(2.5, 2.5))
	elif event is InputEventMouseMotion and dragging:
		drag_now = get_global_mouse_position()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			_key(k)


func _finish_select(add: bool) -> void:
	if not add:
		selected.clear()
	var rect := Rect2(drag_start, Vector2.ZERO).expand(drag_now)
	if rect.size.length() < 8.0:
		var best = null
		var best_d: float = 24.0 / camera.zoom.x
		for u in units:
			if u.alive and u.team == PLAYER_TEAM:
				var d: float = (iso(u.pos) - Vector2(0, 12)).distance_to(drag_now)
				if d < best_d:
					best_d = d
					best = u
		if best != null and not selected.has(best):
			selected.append(best)
	else:
		for u in units:
			if u.alive and u.team == PLAYER_TEAM and rect.has_point(iso(u.pos)) and not selected.has(u):
				selected.append(u)


func _order_move(world_p: Vector2) -> void:
	if selected.is_empty() or state != "playing":
		return
	var goal: Vector2i = map.nearest_passable(map.world_to_hex(world_p))
	var spots := spread(goal, selected.size())
	for i in selected.size():
		var u = selected[i]
		u.grab_timer = 0.0
		u.path = map.find_path(u.hex, spots[i])
		u.patrol_a = u.hex
		u.patrol_b = spots[i]


func _key(k: InputEventKey) -> void:
	match k.keycode:
		KEY_X:
			_set_posture(Unit.Posture.STAND)
		KEY_C:
			_set_posture(Unit.Posture.CROUCH)
		KEY_V:
			_set_posture(Unit.Posture.PRONE)
		KEY_D:
			_set_stance(Unit.Stance.DEFEND)
		KEY_P:
			_set_stance(Unit.Stance.PATROL)
		KEY_B:
			_set_stance(Unit.Stance.BERSERK)
		KEY_G:
			for u in selected:
				start_grab(u)
		KEY_S:
			for u in selected:
				u.path.clear()
				u.patrol_a = u.hex
				u.patrol_b = u.hex
		KEY_A:
			if k.ctrl_pressed:
				selected.clear()
				for u in units:
					if u.alive and u.team == PLAYER_TEAM:
						selected.append(u)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			var cls: String = CLASS_ORDER[k.keycode - KEY_1]
			if not k.shift_pressed:
				selected.clear()
			for u in units:
				if u.alive and u.team == PLAYER_TEAM and u.cls == cls and not selected.has(u):
					selected.append(u)
		KEY_F1:
			fog_enabled = not fog_enabled
		KEY_ESCAPE:
			paused = not paused
		KEY_ENTER, KEY_KP_ENTER:
			if state == "round_over":
				round_num += 1
				start_round()
			elif state == "match_over":
				score = [0, 0]
				round_num = 1
				start_round()


func _set_posture(p: int) -> void:
	for u in selected:
		u.posture = p


func _set_stance(s: int) -> void:
	for u in selected:
		u.stance = s


func _move_camera(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	camera.position += dir * 700.0 * delta / camera.zoom.x


# ================= HUD =================

func _update_hud() -> void:
	var t: int = int(maxf(time_left, 0.0))
	var role := "DEFEND: stop the captive escaping until time runs out"
	if attacker_team == PLAYER_TEAM:
		role = "ATTACK: reach the captive, press G to grab her chain, drag her to the car"
	hud_top.text = "Round %d    You %d : %d AI    %02d:%02d%s\n%s\n\n%s" % [
		round_num, score[0], score[1], t / 60, t % 60, "   PAUSED" if paused else "", role, "\n".join(events)]

	var lines := PackedStringArray()
	for u in selected:
		var ammo: String = "inf" if u.ammo < 0 else str(u.ammo)
		var extra := ""
		if u.leg_wound:
			extra += "  LEG WOUND"
		if captive.holder == u:
			extra += "  HOLDS CHAIN"
		if u.grab_timer > 0.0:
			extra += "  grabbing..."
		lines.append("%s (%s)  HP %d/%d  ammo %s  %s  %s%s" % [u.cls, u.weapon["name"], int(u.hp), int(u.max_hp),
			ammo, POSTURE_NAMES[u.posture], STANCE_NAMES[u.stance], extra])
	lines.append("LMB select / drag box   RMB move   1-5 pick class   Ctrl+A all   X/C/V stand/crouch/prone   " +
		"D defend  P patrol  B berserk   G grab chain   S stop   Arrows/wheel camera   F1 fog   Esc pause")
	hud_bottom.text = "\n".join(lines)
	var vp := get_viewport_rect().size
	hud_bottom.position = Vector2(12, vp.y - hud_bottom.size.y - 10)

	banner.text = banner_text
	banner.position = (vp - banner.size) / 2.0


# ================= drawing =================

func _lit(h: Vector2i) -> bool:
	return not fog_enabled or visible_hexes.has(h)


func _captive_visible() -> bool:
	if not fog_enabled or visible_hexes.has(captive.hex):
		return true
	return captive.holder != null and captive.holder.team == PLAYER_TEAM


func _hex_poly(h: Vector2i, lift: float, closed := false) -> PackedVector2Array:
	var c := map.hex_to_world(h)
	var pts := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60.0 * i - 30.0)
		pts.append(iso(c + Vector2(cos(a), sin(a)) * HexMap.SIZE * 1.01) - Vector2(0, lift))
	if closed:
		pts.append(pts[0])
	return pts


func _ellipse(c: Vector2, rx: float, ry: float, closed := false) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	if closed:
		pts.append(pts[0])
	return pts


func _draw() -> void:
	var font := ThemeDB.fallback_font

	# 1. Floor.
	for h in map.tiles:
		if map.tiles[h] != HexMap.FLOOR:
			continue
		var shade := float(absi(h.x * 7 + h.y * 13) % 5) * 0.03
		var col := Color(0.42, 0.38, 0.30).darkened(shade)
		if not _lit(h):
			col = col.darkened(0.62)
		draw_colored_polygon(_hex_poly(h, 0.0), col)
		draw_polyline(_hex_poly(h, 0.0, true), Color(0, 0, 0, 0.22), 1.0)

	# Car spot and captive's home.
	draw_colored_polygon(_hex_poly(car_hex, 0.0), Color(0.2, 0.7, 0.7, 0.35))

	# Vision cones of selected units.
	for u in selected:
		var pts := PackedVector2Array([iso(u.pos)])
		for i in 13:
			var a: float = u.facing - VISION_HALF + i * (2.0 * VISION_HALF / 12.0)
			pts.append(iso(u.pos + Vector2.from_angle(a) * u.vision * HexMap.STEP))
		draw_colored_polygon(pts, Color(1, 1, 0.6, 0.07))

	# 2. Back to front, row by row: walls and cover, then the people standing in that row.
	var by_row := {}
	for u in units:
		_add_row(by_row, u)
	_add_row(by_row, captive)
	for r in range(0, HexMap.HEIGHT):
		for h in map.rows.get(r, []):
			if map.tiles[h] != HexMap.FLOOR:
				_draw_block(h)
		if car_hex.y == r:
			_draw_car(font)
		for e in by_row.get(r, []):
			_draw_unit(e, font)

	# 3. Effects.
	for s in shots:
		var a: Vector2 = s["a"]
		var b: Vector2 = s["b"]
		if not (_lit(map.world_to_hex(a)) or _lit(map.world_to_hex(b))):
			continue
		var col := Color(1, 0.9, 0.4, 0.9)
		if s["kind"] == "grenade":
			col = Color(1, 0.55, 0.1, 0.9)
		elif s["kind"] == "miss":
			col = Color(1, 1, 1, 0.5)
		draw_line(iso(a) - Vector2(0, 14), iso(b) - Vector2(0, 12), col, 1.5)
	for bl in blasts:
		var k: float = 1.0 - bl["t"] / 0.5
		var r: float = bl["r"] * (0.4 + 0.6 * k)
		draw_colored_polygon(_ellipse(iso(bl["p"]), r, r * HexMap.ISO), Color(1, 0.5, 0.1, 0.5 * (1.0 - k)))
	for n in noises:
		if n["team"] == PLAYER_TEAM:
			continue
		var k: float = 1.0 - n["t"] / 1.5
		var r: float = 10.0 + 30.0 * k
		draw_polyline(_ellipse(iso(n["p"]), r, r * HexMap.ISO, true), Color(1, 0.25, 0.2, 0.8 * (1.0 - k)), 2.0)

	# 4. Selection box.
	if dragging:
		var rect := Rect2(drag_start, Vector2.ZERO).expand(drag_now)
		draw_rect(rect, Color(1, 1, 0.3, 0.12))
		draw_rect(rect, Color(1, 1, 0.3, 0.8), false, 1.0)


func _add_row(by_row: Dictionary, e) -> void:
	var r: int = e.hex.y
	if not by_row.has(r):
		by_row[r] = []
	by_row[r].append(e)


func _draw_block(h: Vector2i) -> void:
	var t: int = map.tiles[h]
	var hgt: float = WALL_H if t == HexMap.WALL else COVER_H
	var base := Color(0.55, 0.52, 0.48) if t == HexMap.WALL else Color(0.58, 0.40, 0.22)
	if not _lit(h):
		base = base.darkened(0.6)
	var b := _hex_poly(h, 0.0)
	var top := _hex_poly(h, hgt)
	var shades := [0.45, 0.3, 0.2, 0.4]
	for i in 4:
		var face := PackedVector2Array([b[i], b[i + 1], top[i + 1], top[i]])
		draw_colored_polygon(face, base.darkened(shades[i]))
	draw_colored_polygon(top, base)
	draw_polyline(_hex_poly(h, hgt, true), base.darkened(0.45), 1.0)


func _draw_car(font: Font) -> void:
	var p := iso(map.hex_to_world(car_hex))
	draw_colored_polygon(_ellipse(p + Vector2(0, 2), 26, 9), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(p.x - 24, p.y - 20, 48, 14), Color(0.25, 0.55, 0.55))
	draw_rect(Rect2(p.x - 13, p.y - 29, 26, 10), Color(0.2, 0.45, 0.45))
	draw_circle(p + Vector2(-14, -5), 5, Color(0.1, 0.1, 0.1))
	draw_circle(p + Vector2(14, -5), 5, Color(0.1, 0.1, 0.1))
	draw_string(font, p + Vector2(-13, -34), "CAR", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _draw_unit(u, font: Font) -> void:
	var p := iso(u.pos)
	var is_enemy: bool = u.team >= 0 and u.team != PLAYER_TEAM
	if u == captive:
		if not _captive_visible():
			return
	elif is_enemy and u.alive and fog_enabled and not visible_ids.has(u.id):
		return

	if not u.alive:
		if not is_enemy or _lit(u.hex):
			draw_colored_polygon(_ellipse(p, 13, 5), Color(0.35, 0.05, 0.05, 0.8))
		return

	var col: Color = TEAM_COLORS[u.team] if u.team >= 0 else Color(0.95, 0.9, 0.75)
	if u.hit_flash > 0.0:
		col = Color.WHITE
	draw_colored_polygon(_ellipse(p, 11, 5), Color(0, 0, 0, 0.35))
	if selected.has(u):
		draw_polyline(_ellipse(p, 16, 8, true), Color(1, 1, 0.3), 2.0)

	var hgt: float = [24.0, 15.0, 7.0][u.posture]
	if u.posture == Unit.Posture.PRONE:
		draw_colored_polygon(_ellipse(p - Vector2(0, 4), 13, 5), col)
		draw_circle(p + Vector2(11, -6), 4.5, col)
	else:
		draw_rect(Rect2(p.x - 6, p.y - hgt, 12, hgt), col)
		draw_circle(p - Vector2(0, hgt + 5), 5.5, col)
	draw_string(font, p + Vector2(-4, -hgt * 0.35), u.letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.BLACK)

	# Facing tick and muzzle flash.
	var chest := p - Vector2(0, hgt * 0.6)
	var face_dir := iso(Vector2.from_angle(u.facing))
	draw_line(chest, chest + face_dir * 14.0, col.lightened(0.4), 2.0)
	if u.flash > 0.0:
		draw_circle(chest + face_dir * 17.0, 4.0, Color(1, 0.9, 0.3))

	# Health bar.
	var y := p.y - hgt - 17.0
	draw_rect(Rect2(p.x - 11, y, 22, 3), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(p.x - 11, y, 22.0 * clampf(u.hp / u.max_hp, 0.0, 1.0), 3), Color(0.3, 0.9, 0.3))
	if u.leg_wound:
		draw_circle(p + Vector2(7, -2), 2.5, Color.RED)
	if u.grab_timer > 0.0:
		draw_rect(Rect2(p.x - 11, y - 5, 22.0 * (1.0 - u.grab_timer / GRAB_TIME), 3), Color(1, 0.6, 0.1))

	# The chain.
	if u == captive and u.holder != null:
		draw_line(p - Vector2(0, 10), iso(u.holder.pos) - Vector2(0, 12), Color(0.75, 0.75, 0.75), 1.5)
