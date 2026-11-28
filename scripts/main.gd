extends Node2D
## Wasteland Escort: one hex map, two 5-unit squads plus a dog and a cat, escort mode.
## Play against the AI, or online: one player hosts, the other joins by IP.
## The host (or the single-player game) runs the whole simulation; an online client only
## sends orders and draws the snapshots the host sends back.

const HexMap = preload("res://scripts/hex_map.gd")
const Unit = preload("res://scripts/unit.gd")
const Classes = preload("res://scripts/classes.gd")
const SquadAI = preload("res://scripts/ai.gd")
const Anchors = preload("res://assets/anchors.gd")
const Sounds = preload("res://assets/sounds.gd")

const PORT := 7777
const SNAP_INTERVAL := 1.0 / 15.0
const MATCH_TIME := 1200.0       # 20 minutes
const CLASS_ORDER := ["melee", "shotgun", "pistol", "explosives", "rifle"]
const ANIMALS := ["dog", "cat"]  # team 0 has the dog, team 1 the cat
const VISION_HALF := 1.0472      # 60 degrees each side of facing
const AWARE_RADIUS := 2          # hexes a unit notices all around it
const GRAB_TIME := 2.5
const GRAB_RANGE := 1.5          # hex steps
const SMASH_TIME := 2.0
const CHAIN_LEN := 0.7
const BARK_EVERY := 3.0
const REVEAL_TIME := 3.0

const TEAM_COLORS := [Color(0.35, 0.65, 1.0), Color(1.0, 0.4, 0.3)]
const TEAM_NAMES := ["Blue", "Red"]
const POSTURE_NAMES := ["standing", "crouching", "prone"]
const POSTURE_SPRITES := ["stand", "crouch", "prone"]
const STANCE_NAMES := ["defend", "patrol", "berserk"]
const FOG_TINT := Color(0.33, 0.33, 0.38)
const WEAPON_SOUND := {"Pistol": "shot_pistol", "Rifle": "shot_rifle", "Shotgun": "shot_shotgun",
	"Machine gun": "shot_mg", "Grenade launcher": "shot_launcher", "Machete": "swing", "Bite": "bite", "Claws": "swing"}

# Offset coordinates (col, row).
const ATTACK_SPAWN := [Vector2i(2, 9), Vector2i(3, 10), Vector2i(2, 11), Vector2i(3, 12), Vector2i(2, 13), Vector2i(3, 14)]
const DEFEND_SPAWN := [Vector2i(24, 10), Vector2i(27, 13), Vector2i(21, 11), Vector2i(25, 17), Vector2i(30, 10), Vector2i(26, 9)]
const CAPTIVE_HOME := Vector2i(26, 11)
const CAR_SPOTS := [Vector2i(2, 2), Vector2i(2, 21), Vector2i(17, 1), Vector2i(17, 22), Vector2i(31, 21)]
const AMMO_SPOTS := [Vector2i(6, 7), Vector2i(12, 10), Vector2i(19, 6), Vector2i(15, 15), Vector2i(28, 4),
	Vector2i(30, 17), Vector2i(10, 4), Vector2i(11, 19)]
const GUN_SPOTS := [Vector2i(11, 3), Vector2i(17, 11), Vector2i(12, 18), Vector2i(32, 3)]

var map: HexMap
var ai
var ai_blue                       # test mode only: the AI also plays Blue
var mode := "menu"               # menu, ai, host, client
var my_team := 0
var state := "menu"              # menu, waiting, playing, round_over, match_over, disconnected
var units := []
var unit_by_id := {}
var captive
var pickups := []                # {"kind": "ammo" | "machinegun", "hex": Vector2i}
var car_hex := Vector2i.ZERO
var time_left := MATCH_TIME
var round_num := 1
var round_id := 0
var score := [0, 0]
var attacker_team := 0
var last_winner := -1
var last_reason := ""
var paused := false
var fog_enabled := true
var fog_timer := 0.0
var snap_timer := 0.0
var visible_hexes := {}
var visible_ids := {}
var noises := []
var shots := []
var blasts := []
var fx_out := []                 # effects to send to the client with the next snapshot
var events := PackedStringArray()
var selected := []
var dragging := false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var next_id := 1
var tex := {}
var sfx := {}
var music_player: AudioStreamPlayer
var music_on := true
var sfx_on := true
var music_toggle: CheckButton
var sfx_toggle: CheckButton
const SETTINGS_PATH := "user://settings.cfg"
var voice_cooldown := 0.0
var step_timer := 0.0
var prev_state := "menu"
var hurry_said := false
var active_sounds := 0

var camera: Camera2D
var hud_top: Label
var hud_bottom: Label
var banner: Label
var menu: PanelContainer
var ip_edit: LineEdit
var menu_status: Label


# ================= setup =================

func _ready() -> void:
	randomize()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for n in Anchors.ANCHORS:
		tex[n] = load("res://assets/%s.png" % n)
	map = HexMap.new()
	map.generate()
	ai = SquadAI.new(self, 1)
	camera = Camera2D.new()
	camera.zoom = Vector2(1.3, 1.3)
	add_child(camera)
	camera.make_current()
	camera.position = iso(map.hex_to_world(_oh(Vector2i(17, 12))))
	_build_hud()
	_build_menu()
	_load_audio()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# Testing: "godot -- --vs-ai" starts a match at once; add "--ai-both" to let the AI play Blue too.
	var args := OS.get_cmdline_user_args()
	if args.has("--nofog"):
		fog_enabled = false
	if args.has("--vs-ai") or args.has("--ai-both"):
		if args.has("--ai-both"):
			ai_blue = SquadAI.new(self, 0)
		_start_ai()


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Hud"
	add_child(layer)
	hud_top = _make_label(16)
	hud_top.position = Vector2(12, 8)
	layer.add_child(hud_top)
	hud_bottom = _make_label(14)
	layer.add_child(hud_bottom)
	banner = _make_label(30)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(banner)


func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	menu = PanelContainer.new()
	layer.add_child(menu)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	menu.add_child(box)
	var title := _make_label(40)
	title.text = "WASTELAND ESCORT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := _make_label(15)
	sub.text = "Free the captive and reach the car - or stop them."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var b_ai := Button.new()
	b_ai.text = "Play vs AI"
	b_ai.pressed.connect(_start_ai)
	box.add_child(b_ai)
	var b_host := Button.new()
	b_host.text = "Host online game (port %d)" % PORT
	b_host.pressed.connect(_start_host)
	box.add_child(b_host)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "Host's IP address"
	ip_edit.text = "127.0.0.1"
	box.add_child(ip_edit)
	var b_join := Button.new()
	b_join.text = "Join game"
	b_join.pressed.connect(_start_join)
	box.add_child(b_join)
	var audio_row := HBoxContainer.new()
	audio_row.alignment = BoxContainer.ALIGNMENT_CENTER
	music_toggle = CheckButton.new()
	music_toggle.text = "Music"
	music_toggle.toggled.connect(_set_music)
	audio_row.add_child(music_toggle)
	sfx_toggle = CheckButton.new()
	sfx_toggle.text = "Sound effects"
	sfx_toggle.toggled.connect(_set_sfx)
	audio_row.add_child(sfx_toggle)
	box.add_child(audio_row)
	menu_status = _make_label(14)
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	menu_status.custom_minimum_size = Vector2(420, 0)
	box.add_child(menu_status)


func _oh(o: Vector2i) -> Vector2i:
	return map.offset_to_axial(o.x, o.y)


# ================= menu and network =================

func _start_ai() -> void:
	mode = "ai"
	my_team = 0
	menu.hide()
	round_num = 1
	score = [0, 0]
	start_round()


func _start_host() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, 1)
	if err != OK:
		menu_status.text = "Could not open port %d (error %d)." % [PORT, err]
		return
	multiplayer.multiplayer_peer = peer
	mode = "host"
	my_team = 0
	state = "waiting"
	var addrs := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			addrs.append(a)
	menu_status.text = "Waiting for a player to join...\nYour address: %s\n(Over the internet, forward UDP port %d or use a VPN such as Tailscale.)" % [
		", ".join(addrs), PORT]


func _start_join() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip_edit.text.strip_edges(), PORT)
	if err != OK:
		menu_status.text = "Could not start connecting (error %d)." % err
		return
	multiplayer.multiplayer_peer = peer
	mode = "client"
	my_team = 1
	state = "waiting"
	menu_status.text = "Connecting to %s..." % ip_edit.text


func _on_peer_connected(_id: int) -> void:
	if mode == "host" and state == "waiting":
		menu.hide()
		round_num = 1
		score = [0, 0]
		start_round()


func _on_connected() -> void:
	menu.hide()


func _on_connection_failed() -> void:
	multiplayer.multiplayer_peer = null
	mode = "menu"
	state = "menu"
	menu_status.text = "Could not connect. Check the address, and that the host is waiting."


func _on_peer_disconnected(_id: int) -> void:
	if mode == "host":
		state = "disconnected"


func _on_server_disconnected() -> void:
	state = "disconnected"


func _back_to_menu() -> void:
	multiplayer.multiplayer_peer = null
	get_tree().reload_current_scene()


# ================= sound and music =================

func _load_audio() -> void:
	for k in Sounds.SOUNDS:
		var list := []
		for p in Sounds.SOUNDS[k]:
			list.append(load(p))
		sfx[k] = list
	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -9.0
	add_child(music_player)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		music_on = cfg.get_value("audio", "music", true)
		sfx_on = cfg.get_value("audio", "sfx", true)
	music_toggle.set_pressed_no_signal(music_on)
	sfx_toggle.set_pressed_no_signal(sfx_on)
	_play_music("wasteland")


func _set_music(on: bool) -> void:
	music_on = on
	music_toggle.set_pressed_no_signal(on)
	if on:
		music_player.play()
	else:
		music_player.stop()
	_save_settings()


func _set_sfx(on: bool) -> void:
	sfx_on = on
	sfx_toggle.set_pressed_no_signal(on)
	_save_settings()


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music", music_on)
	cfg.set_value("audio", "sfx", sfx_on)
	cfg.save(SETTINGS_PATH)


func _play_music(track: String) -> void:
	var s: AudioStream = load(Sounds.MUSIC[track])
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	if music_player.stream == s and music_player.playing:
		return
	music_player.stream = s
	if music_on:
		music_player.play()


## Play a sound once. With a world position it is placed on the map (quieter far from the camera).
func play(key: String, world_pos = null, vol := 0.0) -> void:
	var list: Array = sfx.get(key, [])
	if not sfx_on or list.is_empty() or active_sounds > 40:
		return
	var p
	if world_pos == null:
		var a := AudioStreamPlayer.new()
		a.stream = list[randi() % list.size()]
		a.volume_db = vol
		p = a
	else:
		var a2 := AudioStreamPlayer2D.new()
		a2.stream = list[randi() % list.size()]
		a2.volume_db = vol
		a2.position = iso(world_pos)
		a2.max_distance = 1800.0
		a2.attenuation = 1.3
		p = a2
	add_child(p)
	active_sounds += 1
	p.finished.connect(func():
		active_sounds -= 1
		p.queue_free())
	p.play()


## A soldier callout, in your squad's voice (Blue male, Red female). Only your own squad's voice plays.
func say(team: int, line: String, force := false) -> void:
	if team != my_team or (voice_cooldown > 0.0 and not force):
		return
	voice_cooldown = 2.5
	play("voice_%s_%s" % ["m" if team == 0 else "f", line], null, 2.0)


## Sound effect from the simulation: played here and sent to an online client.
func _sfx(key: String, pos: Vector2, vol := 0.0) -> void:
	_fx(["sfx", key, pos, vol])


func _voice(team: int, line: String) -> void:
	_fx(["voice", team, line])


func _announce_round() -> void:
	hurry_said = false
	_play_music("tension")
	var tag := "m" if my_team == 0 else "f"
	play("voice_%s_round" % tag, null, 2.0)
	get_tree().create_timer(0.8).timeout.connect(func(): play("voice_%s_%d" % [tag, mini(round_num, 3)], null, 2.0))
	get_tree().create_timer(1.6).timeout.connect(func(): play("voice_%s_go" % tag, null, 2.0))


## Local audio that depends on the game state: round results, the hurry-up call, footsteps.
var _test_wait := 0.0
var _shot_clock := 0.0


## Testing: "-- --shot <seconds> <file.png>" saves a screenshot after that many seconds, then quits.
func _test_screenshot(delta: float) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shot")
	if i < 0 or i + 2 >= args.size():
		return
	_shot_clock += delta
	if args.has("--follow") and captive != null:
		camera.position = iso(captive.pos)
	if _shot_clock >= float(args[i + 1]):
		get_viewport().get_texture().get_image().save_png(args[i + 2])
		get_tree().quit()


func _audio_step(delta: float) -> void:
	if ai_blue != null and (state == "round_over" or state == "match_over"):
		_test_wait += delta
		if _test_wait > 3.0:
			_test_wait = 0.0
			if state == "match_over":
				print("MATCH OVER  Blue %d : %d Red" % [score[0], score[1]])
			_next_round()
	voice_cooldown -= delta
	if state != prev_state:
		if (state == "round_over" or state == "match_over") and prev_state == "playing":
			var won := last_winner == my_team
			_play_music("wasteland")
			play("jingle_win" if won else "jingle_lose", null, -2.0)
			say(my_team, ("mission_completed" if state == "match_over" else "you_win") if won else
				("mission_failed" if state == "match_over" else "you_lose"), true)
		prev_state = state
	if state == "playing" and time_left < 60.0 and not hurry_said:
		hurry_said = true
		say(my_team, "hurry_up", true)
	step_timer -= delta
	if step_timer <= 0.0 and state == "playing":
		step_timer = 0.32
		for u in units:
			if u.alive and u.moving and u.team == my_team and not u.animal:
				play("step", u.pos, -14.0)
				break


# ================= rounds =================

func start_round() -> void:
	map.generate()
	round_id += 1
	units.clear()
	unit_by_id.clear()
	selected.clear()
	noises.clear()
	shots.clear()
	blasts.clear()
	attacker_team = 0 if round_num % 2 == 1 else 1
	var defender_team: int = 1 - attacker_team
	for i in CLASS_ORDER.size():
		_spawn(attacker_team, CLASS_ORDER[i], _oh(ATTACK_SPAWN[i]), 0.0)
		_spawn(defender_team, CLASS_ORDER[i], _oh(DEFEND_SPAWN[i]), PI)
	for team in 2:
		var spot: Vector2i = ATTACK_SPAWN[5] if team == attacker_team else DEFEND_SPAWN[5]
		_spawn(team, ANIMALS[team], _oh(spot), 0.0 if team == attacker_team else PI)

	captive = _make_captive()
	captive.home = _oh(CAPTIVE_HOME)
	captive.hex = captive.home
	captive.pos = map.hex_to_world(captive.hex)
	captive.net_pos = captive.pos

	pickups.clear()
	var spots: Array = AMMO_SPOTS.duplicate()
	spots.shuffle()
	for i in 4:
		pickups.append({"kind": "ammo", "hex": _oh(spots[i])})
	pickups.append({"kind": "machinegun", "hex": _oh(GUN_SPOTS[randi() % GUN_SPOTS.size()])})

	car_hex = _oh(CAR_SPOTS[randi() % CAR_SPOTS.size()])
	time_left = MATCH_TIME
	state = "playing"
	last_winner = -1
	last_reason = ""
	if mode == "ai":
		ai.reset()
		if ai_blue != null:
			ai_blue.reset()
	_log("Round %d: %s attacks, %s defends." % [round_num, TEAM_NAMES[attacker_team], TEAM_NAMES[defender_team]])
	_announce_round()
	_update_fog()
	_focus_camera()


func _focus_camera() -> void:
	var spot: Vector2i = ATTACK_SPAWN[2] if my_team == attacker_team else DEFEND_SPAWN[0]
	camera.position = iso(map.hex_to_world(_oh(spot)))


func _make_captive():
	var c = Unit.new()
	c.team = -1
	c.cls = "captive"
	c.letter = "C"
	c.hp = 60.0
	c.max_hp = 60.0
	return c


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
	u.animal = c.get("animal", false)
	u.weapon = c["weapon"]
	u.ammo = c["weapon"]["ammo"]
	u.max_ammo = u.ammo
	u.hex = h
	u.pos = map.hex_to_world(h)
	u.net_pos = u.pos
	u.facing = facing
	u.patrol_a = h
	u.patrol_b = h
	units.append(u)
	unit_by_id[u.id] = u


func _next_round() -> void:
	if state == "round_over":
		round_num += 1
		start_round()
	elif state == "match_over":
		score = [0, 0]
		round_num = 1
		start_round()


# ================= helpers =================

func iso(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y * HexMap.ISO)


func unproject(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y / HexMap.ISO)


func dist_hex(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b) / HexMap.STEP


func _speed(u) -> float:
	var s: float = u.speed
	if not u.animal:
		s *= [1.0, 0.6, 0.3][u.posture]
	if u.leg_wound:
		s *= 0.6
	if captive != null and captive.holder == u:
		s *= 0.75
	return s


func _alive_humans(team: int) -> int:
	var n := 0
	for u in units:
		if u.alive and u.team == team and not u.animal:
			n += 1
	return n


func _name(u) -> String:
	if u == captive:
		return "the captive"
	if u.team < 0:
		return "someone"
	return "%s %s" % [TEAM_NAMES[u.team], u.cls]


func _log(text: String) -> void:
	if ai_blue != null:
		print("[%05.1f] %s" % [MATCH_TIME - time_left, text])
	events.append(text)
	while events.size() > 6:
		events.remove_at(0)


func can_grab(u) -> bool:
	if u.animal or not captive.alive or captive.holder != null:
		return false
	return dist_hex(u.pos, captive.pos) <= GRAB_RANGE


func start_grab(u) -> void:
	if not can_grab(u):
		return
	u.path.clear()
	u.grab_timer = GRAB_TIME


func _finish_grab(u) -> void:
	if captive.alive and captive.holder == null and dist_hex(u.pos, captive.pos) <= GRAB_RANGE + 0.3:
		captive.holder = u
		_sfx("chain", u.pos)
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


func _fx(f: Array) -> void:
	_add_fx(f)
	if mode == "host":
		fx_out.append(f)


func _add_fx(f: Array) -> void:
	match f[0]:
		"shot":
			shots.append({"a": f[1], "b": f[2], "kind": f[3], "t": 0.35 if f[3] == "grenade" else 0.12})
		"blast":
			blasts.append({"p": f[1], "r": f[2], "t": 0.5})
		"noise":
			noises.append({"p": f[1], "team": f[2], "t": 1.5})
		"sfx":
			play(f[1], f[2], f[3])
		"voice":
			say(f[1], f[2])


# ================= main loop =================

func _process(delta: float) -> void:
	_move_camera(delta)
	var sim := (mode == "ai" or mode == "host") and state == "playing" and not paused
	if sim:
		time_left -= delta
		_update_units(delta)
		_update_captive()
		_update_pickups()
		if mode == "ai":
			ai.update(delta)
			if ai_blue != null:
				ai_blue.update(delta)
		_check_win()
	elif mode == "client":
		_client_step(delta)
	if state != "menu" and state != "waiting" and not paused:
		fog_timer -= delta
		if fog_timer <= 0.0:
			fog_timer = 0.15
			_update_fog()
		_update_effects(delta)
		_animate(delta)
	if mode == "host" and state != "waiting" and state != "disconnected":
		snap_timer -= delta
		if snap_timer <= 0.0:
			snap_timer = SNAP_INTERVAL
			net_state.rpc(_make_snapshot())
			fx_out = []
	_audio_step(delta)
	_test_screenshot(delta)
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
		u.revealed[0] = maxf(0.0, u.revealed[0] - delta)
		u.revealed[1] = maxf(0.0, u.revealed[1] - delta)
		u.hex = map.world_to_hex(u.pos)

		# Taking the chain and smashing doors take time; moving cancels them.
		if u.grab_timer > 0.0:
			if not u.path.is_empty():
				u.grab_timer = 0.0
			else:
				u.grab_timer -= delta
				if u.grab_timer <= 0.0:
					_finish_grab(u)
		if u.smash_timer > 0.0:
			if not u.path.is_empty():
				u.smash_timer = 0.0
			else:
				u.smash_timer -= delta
				if u.smash_timer <= 0.0 and map.tile(u.smash_hex) == HexMap.DOOR:
					map.smash(u.smash_hex)
					_fx(["noise", map.hex_to_world(u.smash_hex), u.team])
					_sfx("door_break", map.hex_to_world(u.smash_hex), 2.0)
					_log("%s smashed a door" % _name(u))

		# Look for targets a few times per second.
		u.scan -= delta
		if u.scan <= 0.0 or (u.target != null and not u.target.alive):
			u.scan = 0.2
			u.target = _pick_target(u)

		var w: Dictionary = u.weapon
		var t = u.target
		var in_range := false
		if t != null:
			if u.cls == "dog":
				_bark(u, delta)
			var d: float = dist_hex(u.pos, t.pos)
			var area: float = w["area"]
			in_range = d <= w["range"] and (area <= 0.0 or (d > area + 0.3 and _blast_is_safe(u, t, area)))
			if u.stance == Unit.Stance.BERSERK and not in_range:
				u.repath -= delta
				if u.repath <= 0.0:
					u.repath = 0.5
					u.path = map.find_path(u.hex, t.hex)
			elif in_range and u.stance != Unit.Stance.DEFEND:
				u.path.clear()   # berserk and patrol units stop to fight
			if in_range:
				u.facing = (t.pos - u.pos).angle()
				if u.cooldown <= 0.0 and u.ammo != 0 and u.grab_timer <= 0.0 and u.smash_timer <= 0.0:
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


## Grenadiers hold fire when the captive or a squadmate stands inside the blast.
func _blast_is_safe(u, t, area: float) -> bool:
	var reach := area + 0.6
	if captive.alive and dist_hex(captive.pos, t.pos) <= reach:
		return false
	for f in units:
		if f.alive and f != u and f.team == u.team and dist_hex(f.pos, t.pos) <= reach:
			return false
	return true


## The dog barks at enemies: its squad sees them for a while, but everyone nearby hears the dog.
func _bark(u, delta: float) -> void:
	u.bark -= delta
	if u.bark > 0.0:
		return
	u.bark = BARK_EVERY
	_noise(u.pos, 10.0, u.team)
	_sfx("bark", u.pos)
	for e in units:
		if e.alive and e.team != u.team and _can_see(u, e):
			e.revealed[u.team] = REVEAL_TIME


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
	var mult: float = 1.0
	if t.cls == "cat":
		mult = 0.5
	elif not t.animal:
		mult = [1.0, 0.75, 0.5][t.posture]
	if d > int(v.vision * mult):
		return false
	if d > AWARE_RADIUS and not v.animal:
		var ang: float = (t.pos - v.pos).angle()
		if absf(wrapf(ang - v.facing, -PI, PI)) > VISION_HALF:
			return false
	if not map.has_los(v.hex, t.hex):
		return false
	var low: bool = t.cls == "cat" or (not t.animal and t.posture != Unit.Posture.STAND)
	if low and d > 1 and map.cover_between(v.hex, t.hex):
		return false
	return true


func _update_pickups() -> void:
	for u in units:
		if not u.alive or u.animal or u.max_ammo < 0 or u.ammo >= u.max_ammo:
			continue
		for p in pickups:
			if p["kind"] == "ammo" and dist_hex(u.pos, map.hex_to_world(p["hex"])) < 0.6:
				u.ammo = u.max_ammo
				pickups.erase(p)
				_sfx("ammo", u.pos)
				_log("%s picked up ammo" % _name(u))
				break


func _try_pickup(u) -> void:
	if u.animal:
		return
	for p in pickups:
		if p["kind"] == "machinegun" and dist_hex(u.pos, map.hex_to_world(p["hex"])) <= 1.1:
			u.weapon = Classes.MACHINEGUN
			u.ammo = Classes.MACHINEGUN["ammo"]
			u.max_ammo = u.ammo
			pickups.erase(p)
			_sfx("gun_pickup", u.pos)
			_log("%s picked up the machine gun" % _name(u))
			return


func _try_smash(u) -> void:
	if u.cls != "melee":
		return
	for h in map.hexes_in_range(u.hex, 1):
		if map.tile(h) == HexMap.DOOR:
			u.path.clear()
			u.smash_hex = h
			u.smash_timer = SMASH_TIME
			_fx(["noise", u.pos, u.team])
			_sfx("smash", map.hex_to_world(h))
			var hpos: Vector2 = map.hex_to_world(h)
			get_tree().create_timer(1.0).timeout.connect(func():
				if u.smash_timer > 0.0:
					_sfx("smash", hpos))
			return


# ================= combat =================

func _fire(u, t) -> void:
	var w: Dictionary = u.weapon
	u.cooldown = w["rate"] * randf_range(0.9, 1.1)
	if u.ammo > 0:
		u.ammo -= 1
	u.flash = 0.08
	_sfx(WEAPON_SOUND.get(w["name"], "shot_rifle"), u.pos, -4.0 if w["melee"] else 0.0)
	var d: float = dist_hex(u.pos, t.pos)
	var chance: float = w["accuracy"] - 0.3 * d / w["range"] + 0.15 * (u.skill - 0.5)
	if t.cls == "cat":
		chance -= 0.15
	elif not t.animal and t.posture == Unit.Posture.CROUCH:
		chance -= 0.1
	elif not t.animal and t.posture == Unit.Posture.PRONE:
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
		_fx(["shot", u.pos, land, "grenade"])
		_voice(u.team, "fire_in_the_hole")
		_explode(land, w["area"], w["damage"], u)
		return

	if w["melee"]:
		if randf() < chance:
			_sfx("hit_melee", t.pos, -3.0)
			_hit(t, w["damage"], u, true)
		return

	if randf() < chance:
		var dmg: float = w["damage"]
		if w["falloff"]:
			dmg *= clampf(1.25 - d / w["range"], 0.4, 1.0)
		_fx(["shot", u.pos, t.pos, "hit"])
		_hit(t, dmg, u, true)
	else:
		# A miss can hit someone else near the line of fire: friendly fire, or the captive.
		var end: Vector2 = t.pos + Vector2.from_angle(randf() * TAU) * HexMap.STEP * 0.6
		var stray = _stray_victim(u, t)
		if stray != null:
			end = stray.pos
			if stray.team == u.team:
				_log("Friendly fire! %s hit %s" % [_name(u), _name(stray)])
		_fx(["shot", u.pos, end, "miss"])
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
			if randf() < 0.25:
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
	t.smash_timer = 0.0
	if t.cls == "cat":
		_sfx("meow", t.pos, -4.0)
	if t.hp <= 0.0:
		_log("%s killed %s (%s)" % [_name(shooter), _name(t), part])
		if t != captive and shooter.team >= 0 and shooter.team != t.team:
			_voice(shooter.team, "target_destroyed")
		_kill(t, shooter)
		return
	if t.team >= 0 and not t.animal and t.hp < t.max_hp * 0.5 and randf() < 0.35:
		_voice(t.team, "medic")
	if part == "head":
		_log("%s hit %s in the head" % [_name(shooter), _name(t)])


func _kill(t, shooter) -> void:
	t.alive = false
	t.path.clear()
	selected.erase(t)
	if t == captive:
		var loser: int = shooter.team
		_end_round(1 - loser, "%s killed the captive and loses the round" % TEAM_NAMES[loser])
		return
	if captive.holder == t:
		captive.holder = null
		_log("The chain holder is down; the captive is loose")


func _explode(p: Vector2, radius: float, dmg: float, shooter) -> void:
	_fx(["blast", p, radius * HexMap.STEP])
	_sfx("explosion", p, 3.0)
	_noise(p, 18.0, shooter.team)
	var c_hex: Vector2i = map.world_to_hex(p)
	for h in map.hexes_in_range(c_hex, int(ceil(radius))):
		if map.tile(h) == HexMap.DOOR and dist_hex(p, map.hex_to_world(h)) <= radius:
			map.smash(h)
			_log("A blast blew a door open")
	var victims: Array = units.duplicate()
	victims.append(captive)
	for v in victims:
		if not v.alive:
			continue
		var d: float = dist_hex(p, v.pos)
		if d <= radius and map.has_los(c_hex, v.hex):
			_hit(v, dmg * (1.0 - 0.6 * d / radius), shooter, false)


func _noise(p: Vector2, radius_hex: float, team: int) -> void:
	if radius_hex <= 0.0:
		return
	_fx(["noise", p, team])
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
	captive.hit_flash -= get_process_delta_time()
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
	if _alive_humans(attacker_team) == 0:
		_end_round(defender, "All attackers are dead")
		return
	if _alive_humans(defender) == 0:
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
	last_winner = winner
	last_reason = reason
	_log(reason)
	state = "match_over" if score[winner] >= 2 else "round_over"


func _update_fog() -> void:
	visible_hexes.clear()
	visible_ids.clear()
	for u in units:
		if not u.alive or u.team != my_team:
			continue
		for h in map.hexes_in_range(u.hex, u.vision):
			if visible_hexes.has(h) or not map.tiles.has(h):
				continue
			if map.distance(u.hex, h) > AWARE_RADIUS and not u.animal:
				var ang: float = (map.hex_to_world(h) - u.pos).angle()
				if absf(wrapf(ang - u.facing, -PI, PI)) > VISION_HALF:
					continue
			if map.has_los(u.hex, h):
				visible_hexes[h] = true
	for e in units:
		if not e.alive or e.team == my_team:
			continue
		if e.revealed[my_team] > 0.0:
			visible_ids[e.id] = true
			continue
		for v in units:
			if v.alive and v.team == my_team and _can_see(v, e):
				visible_ids[e.id] = true
				break


## Walk cycles: a unit that moved since last frame steps through 4 walk frames.
func _animate(delta: float) -> void:
	var all: Array = units.duplicate()
	if captive != null:
		all.append(captive)
	for u in all:
		var step: Vector2 = u.pos - u.last_pos
		u.moving = u.alive and step.length() > 0.05
		if u.moving:
			u.anim += delta * 8.0
			if u == captive:
				u.facing = step.angle()
		u.last_pos = u.pos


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


# ================= orders =================
# Every player command goes through issue(): applied directly when we run the game,
# sent to the host when we are an online client.

func issue(cmd: Dictionary) -> void:
	if mode == "client":
		net_order.rpc_id(1, cmd)
	elif mode == "ai" or mode == "host":
		apply_order(my_team, cmd)
	# Local feedback for the player who gave the order.
	var c: String = cmd.get("cmd", "")
	if c == "move" and randf() < 0.4:
		say(my_team, "go_go_go")
	elif c == "posture" and cmd.get("v", 0) == Unit.Posture.PRONE:
		say(my_team, "get_down")
	elif c != "next":
		play("click", null, -8.0)


@rpc("any_peer", "call_remote", "reliable")
func net_order(cmd: Dictionary) -> void:
	if mode == "host":
		apply_order(1, cmd)


func apply_order(team: int, cmd: Dictionary) -> void:
	var c: String = cmd.get("cmd", "")
	if c == "next":
		_next_round()
		return
	if state != "playing":
		return
	var us := []
	for id in cmd.get("ids", []):
		var u = unit_by_id.get(id)
		if u != null and u.alive and u.team == team:
			us.append(u)
	match c:
		"move":
			var goal: Vector2i = map.nearest_passable(cmd["hex"])
			var spots := spread(goal, us.size())
			for i in us.size():
				var u = us[i]
				u.grab_timer = 0.0
				u.smash_timer = 0.0
				u.path = map.find_path(u.hex, spots[i])
				u.patrol_a = u.hex
				u.patrol_b = spots[i]
		"posture":
			for u in us:
				if not u.animal:
					u.posture = cmd["v"]
		"stance":
			for u in us:
				u.stance = cmd["v"]
		"grab":
			for u in us:
				start_grab(u)
		"stop":
			for u in us:
				u.path.clear()
				u.patrol_a = u.hex
				u.patrol_b = u.hex
		"pickup":
			for u in us:
				_try_pickup(u)
		"smash":
			for u in us:
				_try_smash(u)


func _selected_ids() -> Array:
	var ids := []
	for u in selected:
		ids.append(u.id)
	return ids


# ================= online snapshots =================

func _make_snapshot() -> Dictionary:
	var us := []
	for u in units:
		us.append([u.id, u.team, u.cls, u.pos, u.facing, u.hp, u.posture, u.stance, u.alive, u.ammo,
			u.grab_timer, u.leg_wound, u.flash > 0.0, u.weapon["name"], u.hit_flash > 0.0,
			u.smash_timer, u.revealed[1] > 0.0])
	var holder_id: int = -1
	if captive.holder != null:
		holder_id = captive.holder.id
	var picks := []
	for p in pickups:
		picks.append([p["kind"], p["hex"]])
	return {"rid": round_id, "t": time_left, "round": round_num, "score": score, "att": attacker_team,
		"state": state, "win": last_winner, "why": last_reason, "car": car_hex, "u": us,
		"cap": [captive.pos, captive.hp, captive.alive, holder_id, captive.hit_flash > 0.0],
		"pick": picks, "doors": map.smashed, "fx": fx_out, "ev": events}


@rpc("authority", "call_remote", "unreliable_ordered")
func net_state(s: Dictionary) -> void:
	if mode != "client" or state == "disconnected":
		return
	if s["rid"] != round_id:
		round_id = s["rid"]
		map.generate()
		units.clear()
		unit_by_id.clear()
		selected.clear()
		shots.clear()
		blasts.clear()
		noises.clear()
		captive = _make_captive()
		captive.pos = s["cap"][0]
		attacker_team = s["att"]
		round_num = s["round"]
		_focus_camera()
		_announce_round()
	time_left = s["t"]
	round_num = s["round"]
	score = s["score"]
	attacker_team = s["att"]
	state = s["state"]
	last_winner = s["win"]
	last_reason = s["why"]
	car_hex = s["car"]
	for row in s["u"]:
		var u = unit_by_id.get(row[0])
		if u == null:
			u = Unit.new()
			u.id = row[0]
			u.team = row[1]
			u.cls = row[2]
			var c: Dictionary = Classes.CLASSES[u.cls]
			u.vision = c["vision"]
			u.max_hp = c["hp"]
			u.letter = c["letter"]
			u.animal = c.get("animal", false)
			u.pos = row[3]
			unit_by_id[u.id] = u
			units.append(u)
		u.net_pos = row[3]
		u.facing = row[4]
		u.hp = row[5]
		u.posture = row[6]
		u.stance = row[7]
		u.alive = row[8]
		u.ammo = row[9]
		u.grab_timer = row[10]
		u.leg_wound = row[11]
		if row[12]:
			u.flash = 0.08
		u.weapon = {"name": row[13]}
		if row[14]:
			u.hit_flash = 0.15
		u.smash_timer = row[15]
		if row[16]:
			u.revealed[1] = REVEAL_TIME
		if not u.alive:
			selected.erase(u)
	var cap: Array = s["cap"]
	captive.net_pos = cap[0]
	captive.hp = cap[1]
	captive.alive = cap[2]
	captive.holder = unit_by_id.get(cap[3])
	if cap[4]:
		captive.hit_flash = 0.15
	pickups.clear()
	for p in s["pick"]:
		pickups.append({"kind": p[0], "hex": p[1]})
	for h in s["doors"]:
		map.smash(h)
	for f in s["fx"]:
		_add_fx(f)
	events = s["ev"]


## Online client: glide units toward the host's latest positions.
func _client_step(delta: float) -> void:
	var k := minf(1.0, delta * 12.0)
	var all: Array = units.duplicate()
	if captive != null:
		all.append(captive)
	for u in all:
		if u.pos.distance_to(u.net_pos) > HexMap.STEP * 3.0:
			u.pos = u.net_pos
		else:
			u.pos = u.pos.lerp(u.net_pos, k)
		u.hex = map.world_to_hex(u.pos)
		u.flash -= delta
		u.hit_flash -= delta
		u.revealed[1] = maxf(0.0, u.revealed[1] - delta)


# ================= input =================

func _unhandled_input(event: InputEvent) -> void:
	if state == "menu" or state == "waiting":
		return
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
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and not selected.is_empty():
			var h: Vector2i = map.world_to_hex(unproject(get_global_mouse_position()))
			issue({"cmd": "move", "ids": _selected_ids(), "hex": h})
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			camera.zoom = (camera.zoom * 1.1).clamp(Vector2(0.5, 0.5), Vector2(3.0, 3.0))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			camera.zoom = (camera.zoom / 1.1).clamp(Vector2(0.5, 0.5), Vector2(3.0, 3.0))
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
		var best_d: float = 26.0 / camera.zoom.x
		for u in units:
			if u.alive and u.team == my_team:
				var d: float = (iso(u.pos) - Vector2(0, 16)).distance_to(drag_now)
				if d < best_d:
					best_d = d
					best = u
		if best != null and not selected.has(best):
			selected.append(best)
			play("select", null, -10.0)
	else:
		for u in units:
			if u.alive and u.team == my_team and rect.has_point(iso(u.pos)) and not selected.has(u):
				selected.append(u)


func _key(k: InputEventKey) -> void:
	var ids := _selected_ids()
	match k.keycode:
		KEY_X:
			issue({"cmd": "posture", "ids": ids, "v": Unit.Posture.STAND})
		KEY_C:
			issue({"cmd": "posture", "ids": ids, "v": Unit.Posture.CROUCH})
		KEY_V:
			issue({"cmd": "posture", "ids": ids, "v": Unit.Posture.PRONE})
		KEY_D:
			issue({"cmd": "stance", "ids": ids, "v": Unit.Stance.DEFEND})
		KEY_P:
			issue({"cmd": "stance", "ids": ids, "v": Unit.Stance.PATROL})
		KEY_B:
			issue({"cmd": "stance", "ids": ids, "v": Unit.Stance.BERSERK})
		KEY_G:
			issue({"cmd": "grab", "ids": ids})
		KEY_S:
			issue({"cmd": "stop", "ids": ids})
		KEY_E:
			issue({"cmd": "pickup", "ids": ids})
		KEY_F:
			issue({"cmd": "smash", "ids": ids})
		KEY_A:
			if k.ctrl_pressed:
				selected.clear()
				for u in units:
					if u.alive and u.team == my_team:
						selected.append(u)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			var idx: int = k.keycode - KEY_1
			var cls: String = ANIMALS[my_team] if idx == 5 else CLASS_ORDER[idx]
			if not k.shift_pressed:
				selected.clear()
			for u in units:
				if u.alive and u.team == my_team and u.cls == cls and not selected.has(u):
					selected.append(u)
		KEY_M:
			_set_music(not music_on)
		KEY_N:
			_set_sfx(not sfx_on)
		KEY_F1:
			if mode == "ai":
				fog_enabled = not fog_enabled
		KEY_ESCAPE:
			if mode == "ai" and state == "playing":
				paused = not paused
		KEY_ENTER, KEY_KP_ENTER:
			if state == "disconnected":
				_back_to_menu()
			elif state == "round_over" or state == "match_over":
				issue({"cmd": "next"})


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

func _them() -> String:
	return "AI" if mode == "ai" else "Opponent"


func _banner() -> String:
	match state:
		"waiting":
			return "" if menu.visible else "Waiting for the host to start..."
		"disconnected":
			return "Your opponent left.\nPress Enter for the menu"
		"round_over", "match_over":
			var who := "You win" if last_winner == my_team else "%s wins" % _them()
			var line := "%s round %d   (You %d : %d %s)" % [who, round_num, score[my_team], score[1 - my_team], _them()]
			if state == "match_over":
				line = "%s the match %d : %d" % [who, score[my_team], score[1 - my_team]]
				return "%s\n%s\nPress Enter for a new match" % [last_reason, line]
			return "%s\n%s\nPress Enter for the next round" % [last_reason, line]
	return "PAUSED" if paused else ""


func _update_hud() -> void:
	var vp := get_viewport_rect().size
	if menu.visible:
		menu.position = (vp - menu.size) / 2.0
	if state == "menu" or (state == "waiting" and menu.visible):
		hud_top.text = ""
		hud_bottom.text = ""
		banner.text = ""
		return

	var t: int = int(maxf(time_left, 0.0))
	var role := "DEFEND: stop the captive escaping until time runs out"
	if attacker_team == my_team:
		role = "ATTACK: reach the captive, press G to grab her chain, drag her to the car"
	hud_top.text = "Round %d    You %d : %d %s    %02d:%02d    You are %s\n%s\n\n%s" % [
		round_num, score[my_team], score[1 - my_team], _them(), t / 60, t % 60,
		TEAM_NAMES[my_team].to_upper(), role, "\n".join(events)]

	var lines := PackedStringArray()
	for u in selected:
		var ammo: String = "-" if u.ammo < 0 else str(u.ammo)
		var extra := ""
		if u.leg_wound:
			extra += "  LEG WOUND"
		if captive != null and captive.holder == u:
			extra += "  HOLDS CHAIN"
		if u.grab_timer > 0.0:
			extra += "  grabbing..."
		if u.smash_timer > 0.0:
			extra += "  smashing..."
		var posture: String = "" if u.animal else POSTURE_NAMES[u.posture] + "  "
		lines.append("%s (%s)  HP %d/%d  ammo %s  %s%s%s" % [u.cls, u.weapon["name"], int(u.hp), int(u.max_hp),
			ammo, posture, STANCE_NAMES[u.stance], extra])
	lines.append("LMB select/drag   RMB move   1-5 classes, 6 animal   Ctrl+A all   X/C/V stand/crouch/prone   " +
		"D/P/B defend/patrol/berserk   G grab chain   E pick up gun   F smash door   S stop   Arrows/wheel camera   M music   N sounds")
	hud_bottom.text = "\n".join(lines)
	hud_bottom.position = Vector2(12, vp.y - hud_bottom.size.y - 10)
	banner.text = _banner()
	banner.position = (vp - banner.size) / 2.0


# ================= drawing =================

func _lit(h: Vector2i) -> bool:
	return not fog_enabled or visible_hexes.has(h)


func _captive_visible() -> bool:
	if not fog_enabled or visible_hexes.has(captive.hex):
		return true
	return captive.holder != null and captive.holder.team == my_team


func _sprite(n: String, p: Vector2, flip := false, mod := Color.WHITE) -> void:
	var t: Texture2D = tex[n]
	var a: Vector2 = Anchors.ANCHORS[n]
	if flip:
		draw_set_transform(p.round(), 0.0, Vector2(-1, 1))
		draw_texture(t, -a, mod)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_texture(t, (p - a).round(), mod)


func _ellipse(c: Vector2, rx: float, ry: float, closed := false) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	if closed:
		pts.append(pts[0])
	return pts


func _draw() -> void:
	# 1. Ground.
	for h in map.tiles:
		var t: int = map.tiles[h]
		if t == HexMap.FLOOR or t == HexMap.RUBBLE or t == HexMap.COVER:
			var n := "rubble" if t == HexMap.RUBBLE else "floor_%d" % (absi(h.x * 7 + h.y * 13) % 4)
			_sprite(n, iso(map.hex_to_world(h)), false, Color.WHITE if _lit(h) else FOG_TINT)
	if captive == null:
		# Menu or waiting: just the map, no units.
		for r in range(0, HexMap.HEIGHT):
			for h in map.rows.get(r, []):
				_draw_block(h)
		return

	# Car hex glow and vision cones of selected units.
	var car_p := iso(map.hex_to_world(car_hex))
	draw_colored_polygon(_ellipse(car_p, 30, 18), Color(0.2, 0.8, 0.8, 0.18))
	for u in selected:
		var pts := PackedVector2Array([iso(u.pos)])
		if u.animal:
			pts = _ellipse(iso(u.pos), u.vision * HexMap.STEP, u.vision * HexMap.STEP * HexMap.ISO)
		else:
			for i in 13:
				var a: float = u.facing - VISION_HALF + i * (2.0 * VISION_HALF / 12.0)
				pts.append(iso(u.pos + Vector2.from_angle(a) * u.vision * HexMap.STEP))
		draw_colored_polygon(pts, Color(1, 1, 0.6, 0.06))

	# 2. Back to front, row by row: walls, crates and doors, then what stands in that row.
	var by_row := {}
	for u in units:
		_add_row(by_row, u.hex.y, u)
	_add_row(by_row, captive.hex.y, captive)
	for p in pickups:
		_add_row(by_row, p["hex"].y, p)
	for r in range(0, HexMap.HEIGHT):
		for h in map.rows.get(r, []):
			_draw_block(h)
		if car_hex.y == r:
			_sprite("car", car_p)
		for e in by_row.get(r, []):
			if e is Dictionary:
				if _lit(e["hex"]):
					_sprite(e["kind"], iso(map.hex_to_world(e["hex"])))
			else:
				_draw_unit(e)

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
		draw_line(iso(a) - Vector2(0, 26), iso(b) - Vector2(0, 22), col, 1.5)
	for bl in blasts:
		var k: float = 1.0 - bl["t"] / 0.5
		var r: float = bl["r"] * (0.4 + 0.6 * k)
		draw_colored_polygon(_ellipse(iso(bl["p"]), r, r * HexMap.ISO), Color(1, 0.5, 0.1, 0.55 * (1.0 - k)))
	for n in noises:
		if n["team"] == my_team:
			continue
		var k: float = 1.0 - n["t"] / 1.5
		var r: float = 10.0 + 30.0 * k
		draw_polyline(_ellipse(iso(n["p"]), r, r * HexMap.ISO, true), Color(1, 0.25, 0.2, 0.8 * (1.0 - k)), 2.0)

	# 4. Selection box.
	if dragging:
		var rect := Rect2(drag_start, Vector2.ZERO).expand(drag_now)
		draw_rect(rect, Color(1, 1, 0.3, 0.12))
		draw_rect(rect, Color(1, 1, 0.3, 0.8), false, 1.0)


func _draw_block(h: Vector2i) -> void:
	var t: int = map.tiles[h]
	if t != HexMap.WALL and t != HexMap.COVER and t != HexMap.DOOR:
		return
	var n := "wall"
	if t == HexMap.DOOR:
		n = "door"
	elif t == HexMap.COVER:
		n = "barrel" if absi(h.x * 5 + h.y * 3) % 3 == 0 else "crate"
	_sprite(n, iso(map.hex_to_world(h)), false, Color.WHITE if _lit(h) else FOG_TINT)


func _add_row(by_row: Dictionary, r: int, e) -> void:
	if not by_row.has(r):
		by_row[r] = []
	by_row[r].append(e)


## Sprite k faces angle k * 45 degrees; 0 = screen right, 2 = toward the viewer.
func _dir(facing: float) -> int:
	return int(round(wrapf(facing, 0.0, TAU) / (PI / 4.0))) % 8


func _walk_pose(u) -> String:
	return "walk%d" % (int(u.anim) % 4) if u.moving else "stand"


func _unit_sprite(u) -> String:
	var d := _dir(u.facing)
	if u == captive:
		return "captive_%s_%d" % [_walk_pose(u), d]
	if u.animal:
		return "%s_%d" % [u.cls, d]
	var pose: String = POSTURE_SPRITES[u.posture]
	if not u.alive:
		pose = "prone"
	elif u.posture == Unit.Posture.STAND:
		pose = _walk_pose(u)
	return "%s_%d_%s_%d" % [u.cls, u.team, pose, d]


func _draw_unit(u) -> void:
	var p := iso(u.pos)
	var is_enemy: bool = u.team >= 0 and u.team != my_team
	if u == captive:
		if not _captive_visible():
			return
	elif is_enemy and u.alive and fog_enabled and not visible_ids.has(u.id):
		return

	if not u.alive:
		if not is_enemy or _lit(u.hex):
			_sprite("blood", p)
			_sprite(_unit_sprite(u), p, false, Color(0.45, 0.38, 0.36))
		return

	var col: Color = TEAM_COLORS[u.team] if u.team >= 0 else Color(0.95, 0.9, 0.75)
	draw_colored_polygon(_ellipse(p, 12, 5), Color(0, 0, 0, 0.35))
	draw_polyline(_ellipse(p, 12, 5, true), Color(col, 0.7), 1.5)
	if selected.has(u):
		draw_polyline(_ellipse(p, 17, 8, true), Color(1, 1, 0.3), 2.0)

	var mod := Color(1, 0.45, 0.45) if u.hit_flash > 0.0 else Color.WHITE
	_sprite(_unit_sprite(u), p, false, mod)

	var hgt: float = 52.0
	if u.animal:
		hgt = 24.0
	elif u != captive:
		hgt = [54.0, 44.0, 16.0][u.posture]
	if u.flash > 0.0:
		var muzzle: Vector2 = p + iso(Vector2.from_angle(u.facing)) * 22.0 - Vector2(0, hgt * 0.42)
		draw_circle(muzzle, 3.5, Color(1, 0.9, 0.3))

	# Health and progress bars.
	var y := p.y - hgt - 10.0
	draw_rect(Rect2(p.x - 11, y, 22, 3), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(p.x - 11, y, 22.0 * clampf(u.hp / u.max_hp, 0.0, 1.0), 3), Color(0.3, 0.9, 0.3))
	if u.leg_wound:
		draw_circle(p + Vector2(9, -3), 2.5, Color.RED)
	if u.grab_timer > 0.0:
		draw_rect(Rect2(p.x - 11, y - 5, 22.0 * (1.0 - u.grab_timer / GRAB_TIME), 3), Color(1, 0.6, 0.1))
	if u.smash_timer > 0.0:
		draw_rect(Rect2(p.x - 11, y - 5, 22.0 * (1.0 - u.smash_timer / SMASH_TIME), 3), Color(0.9, 0.9, 0.9))

	# The chain.
	if u == captive and u.holder != null:
		draw_line(p - Vector2(0, 20), iso(u.holder.pos) - Vector2(0, 18), Color(0.75, 0.75, 0.78), 1.5)
