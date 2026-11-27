extends RefCounted
## Hex grid: map layout, coordinates, line of sight and pathfinding.
## Hexes are pointy-top, in axial coordinates (q, r). Game logic runs on a flat plane;
## ISO squashes it vertically only when drawing, which gives the isometric look.

const FLOOR := 0
const WALL := 1
const COVER := 2   # low cover: crates. Blocks movement; hides crouching/prone units.
const DOOR := 3    # closed door: blocks movement and sight until a melee unit or a blast smashes it
const RUBBLE := 4  # a smashed door: walkable

const SIZE := 32.0
const ISO := 0.6
const SQRT3 := 1.7320508
const STEP := SIZE * SQRT3   # distance between neighbouring hex centres

const WIDTH := 34
const HEIGHT := 24

const DIRS := [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]

var tiles := {}       # Vector2i -> tile type
var rows := {}        # r -> Array of hexes in that row, left to right (for draw order)
var astar := AStar2D.new()
var ids := {}         # Vector2i -> astar id
var id_to_hex := []
var smashed := []     # door hexes smashed this round


# ---------- coordinates ----------

func offset_to_axial(col: int, row: int) -> Vector2i:
	return Vector2i(col - (row - (row & 1)) / 2, row)


func hex_to_world(h: Vector2i) -> Vector2:
	return Vector2(SIZE * SQRT3 * (h.x + h.y / 2.0), SIZE * 1.5 * h.y)


func world_to_hex(p: Vector2) -> Vector2i:
	var q := (SQRT3 / 3.0 * p.x - p.y / 3.0) / SIZE
	var r := (2.0 / 3.0 * p.y) / SIZE
	return cube_round(q, r)


func cube_round(fq: float, fr: float) -> Vector2i:
	var fs := -fq - fr
	var q := roundf(fq)
	var r := roundf(fr)
	var s := roundf(fs)
	var dq := absf(q - fq)
	var dr := absf(r - fr)
	var ds := absf(s - fs)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(int(q), int(r))


func distance(a: Vector2i, b: Vector2i) -> int:
	var dq := a.x - b.x
	var dr := a.y - b.y
	return (absi(dq) + absi(dr) + absi(dq + dr)) / 2


func line(a: Vector2i, b: Vector2i) -> Array:
	var n := distance(a, b)
	var out := []
	if n == 0:
		out.append(a)
		return out
	var aq := a.x + 1e-6
	var ar := a.y + 2e-6
	var bq := b.x + 1e-6
	var br := b.y + 2e-6
	for i in range(n + 1):
		var t := float(i) / n
		out.append(cube_round(lerpf(aq, bq, t), lerpf(ar, br, t)))
	return out


func hexes_in_range(c: Vector2i, rad: int) -> Array:
	var out := []
	for dq in range(-rad, rad + 1):
		for dr in range(maxi(-rad, -dq - rad), mini(rad, -dq + rad) + 1):
			out.append(c + Vector2i(dq, dr))
	return out


# ---------- tiles ----------

func tile(h: Vector2i) -> int:
	return tiles.get(h, WALL)


func is_passable(h: Vector2i) -> bool:
	var t := tile(h)
	return t == FLOOR or t == RUBBLE


func blocks_sight(h: Vector2i) -> bool:
	var t := tile(h)
	return t == WALL or t == DOOR


## Turn a door into rubble and open it for pathfinding.
func smash(h: Vector2i) -> void:
	if tile(h) != DOOR:
		return
	tiles[h] = RUBBLE
	smashed.append(h)
	var id := id_to_hex.size()
	ids[h] = id
	id_to_hex.append(h)
	astar.add_point(id, hex_to_world(h))
	for d in DIRS:
		var n: Vector2i = h + d
		if ids.has(n):
			astar.connect_points(id, ids[n])


func has_los(a: Vector2i, b: Vector2i) -> bool:
	var l := line(a, b)
	for i in range(1, l.size() - 1):
		if blocks_sight(l[i]):
			return false
	return true


## True when low cover sits right next to the target, between it and the viewer.
func cover_between(a: Vector2i, b: Vector2i) -> bool:
	var l := line(a, b)
	for i in range(1, l.size() - 1):
		if tile(l[i]) == COVER and distance(l[i], b) <= 1:
			return true
	return false


func nearest_passable(h: Vector2i) -> Vector2i:
	if is_passable(h):
		return h
	for rad in range(1, 8):
		for c in hexes_in_range(h, rad):
			if distance(c, h) == rad and is_passable(c):
				return c
	return h


func find_path(from: Vector2i, to: Vector2i) -> Array:
	var a := nearest_passable(from)
	var b := nearest_passable(to)
	if a == b or not ids.has(a) or not ids.has(b):
		return []
	var id_path := astar.get_id_path(ids[a], ids[b])
	var out := []
	for i in range(1, id_path.size()):
		out.append(id_to_hex[id_path[i]])
	return out


# ---------- map layout ----------

func generate() -> void:
	tiles.clear()
	smashed.clear()
	for row in HEIGHT:
		for col in WIDTH:
			var edge := col == 0 or row == 0 or col == WIDTH - 1 or row == HEIGHT - 1
			tiles[offset_to_axial(col, row)] = WALL if edge else FLOOR

	# Buildings: corners in offset coordinates (col, row), plus door gaps.
	# The jail, where the captive is held.
	_building(22, 8, 29, 15, [Vector2i(22, 11), Vector2i(22, 12), Vector2i(25, 15), Vector2i(29, 10)])
	_building(8, 2, 13, 6, [Vector2i(10, 6), Vector2i(13, 4)])
	_building(8, 16, 14, 21, [Vector2i(11, 16), Vector2i(8, 18), Vector2i(14, 19)])
	_building(16, 9, 19, 13, [Vector2i(16, 11), Vector2i(19, 12), Vector2i(17, 9), Vector2i(18, 13)])

	# Closed doors: only melee or explosives get through.
	for c in [Vector2i(29, 10), Vector2i(25, 15), Vector2i(13, 4), Vector2i(8, 18)]:
		_set_offset(c, DOOR)

	# Ruined wall pieces.
	for c in [Vector2i(5, 8), Vector2i(5, 9), Vector2i(5, 10), Vector2i(24, 2), Vector2i(25, 2),
			Vector2i(26, 2), Vector2i(23, 20), Vector2i(24, 20), Vector2i(25, 20)]:
		_set_offset(c, WALL)

	# Low cover.
	for c in [Vector2i(6, 4), Vector2i(7, 4), Vector2i(4, 13), Vector2i(4, 14), Vector2i(15, 3),
			Vector2i(15, 4), Vector2i(20, 5), Vector2i(21, 5), Vector2i(14, 9), Vector2i(14, 10),
			Vector2i(20, 15), Vector2i(21, 15), Vector2i(17, 17), Vector2i(18, 17), Vector2i(26, 5),
			Vector2i(27, 5), Vector2i(31, 13), Vector2i(31, 14), Vector2i(26, 18), Vector2i(27, 18),
			Vector2i(4, 19), Vector2i(5, 19), Vector2i(11, 12), Vector2i(11, 13), Vector2i(19, 20),
			Vector2i(20, 20), Vector2i(30, 6), Vector2i(25, 13)]:
		_set_offset(c, COVER)

	rows.clear()
	for h in tiles:
		if not rows.has(h.y):
			rows[h.y] = []
		rows[h.y].append(h)
	for r in rows:
		rows[r].sort_custom(func(a, b): return a.x < b.x)

	_build_astar()


func _set_offset(o: Vector2i, t: int) -> void:
	tiles[offset_to_axial(o.x, o.y)] = t


func _building(c0: int, r0: int, c1: int, r1: int, doors: Array) -> void:
	for row in range(r0, r1 + 1):
		for col in range(c0, c1 + 1):
			if row == r0 or row == r1 or col == c0 or col == c1:
				var o := Vector2i(col, row)
				if not doors.has(o):
					_set_offset(o, WALL)


func _build_astar() -> void:
	astar.clear()
	ids.clear()
	id_to_hex.clear()
	for h in tiles:
		if is_passable(h):
			var id := id_to_hex.size()
			ids[h] = id
			id_to_hex.append(h)
			astar.add_point(id, hex_to_world(h))
	for h in ids:
		for d in DIRS:
			var n: Vector2i = h + d
			if ids.has(n) and not astar.are_points_connected(ids[h], ids[n]):
				astar.connect_points(ids[h], ids[n])
